import Foundation
import Network
import NetworkExtension
import os
import WireGuardKit

enum DoomTunnelError: LocalizedError {
    case missingProtocolConfiguration
    case missingWireGuardConfig
    case invalidWireGuardConfig(String)
    case couldNotDetermineFileDescriptor
    case dnsResolutionFailure(String)
    case couldNotSetNetworkSettings(String)
    case couldNotStartBackend(Int32)

    var errorDescription: String? {
        switch self {
        case .missingProtocolConfiguration:
            return "Missing NETunnelProviderProtocol configuration."
        case .missingWireGuardConfig:
            return "No WireGuard configuration was provided to the tunnel extension."
        case .invalidWireGuardConfig(let reason):
            return "Invalid WireGuard configuration: \(reason)"
        case .couldNotDetermineFileDescriptor:
            return "Could not determine utun file descriptor."
        case .dnsResolutionFailure(let hosts):
            return "DNS resolution failed for: \(hosts)"
        case .couldNotSetNetworkSettings(let reason):
            return "Failed to apply tunnel network settings: \(reason)"
        case .couldNotStartBackend(let code):
            return "WireGuard backend failed to start (code \(code))."
        }
    }
}

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let logger = Logger(subsystem: AppConstants.tunnelBundleID, category: "PacketTunnel")

    private var shouldExcludeLocalLoopback = true
    private var customExcludedIP: String?
    private var activeCountryCode: String?
    private var isLocalLoopbackMode = false

    private lazy var adapter: WireGuardAdapter = {
        WireGuardAdapter(with: self) { [weak self] logLevel, message in
            guard let self else { return }
            switch logLevel {
            case .verbose:
                self.logger.debug("WG: \(message, privacy: .public)")
            case .error:
                self.logger.error("WG: \(message, privacy: .public)")
            }
        }
    }()

    // MARK: - Tunnel Lifecycle

    override func startTunnel(
        options: [String: NSObject]?,
        completionHandler: @escaping (Error?) -> Void
    ) {
        logger.info("Starting DoomLocation WireGuard tunnel")

        guard let proto = protocolConfiguration as? NETunnelProviderProtocol,
              let providerConfig = proto.providerConfiguration else {
            completionHandler(DoomTunnelError.missingProtocolConfiguration)
            return
        }

        isLocalLoopbackMode = (providerConfig[AppConstants.TunnelConfigKey.isLocalLoopbackOnly] as? Bool) ?? false
        if isLocalLoopbackMode {
            startLocalLoopbackTunnel(completionHandler: completionHandler)
            return
        }

        guard let rawWgConfig = providerConfig[AppConstants.TunnelConfigKey.wgQuickConfig] as? String,
              !rawWgConfig.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completionHandler(DoomTunnelError.missingWireGuardConfig)
            return
        }

        shouldExcludeLocalLoopback = (providerConfig[AppConstants.TunnelConfigKey.excludeLocalLoopback] as? Bool) ?? true
        customExcludedIP = providerConfig[AppConstants.TunnelConfigKey.customExcludedIP] as? String
        activeCountryCode = providerConfig[AppConstants.TunnelConfigKey.countryCode] as? String
        let tunnelName = (providerConfig[AppConstants.TunnelConfigKey.countryName] as? String) ?? "DoomLocation"

        let tunnelConfiguration: TunnelConfiguration
        do {
            let parsed = try WireGuardConfigParser.parse(rawWgConfig, name: tunnelName)
            tunnelConfiguration = try parsed.toWireGuardTunnelConfiguration()
        } catch {
            logger.error("Failed to parse WireGuard config: \(error.localizedDescription, privacy: .public)")
            completionHandler(DoomTunnelError.invalidWireGuardConfig(error.localizedDescription))
            return
        }

        adapter.start(tunnelConfiguration: tunnelConfiguration) { [weak self] adapterError in
            guard let self else { return }

            guard let adapterError else {
                let ifName = self.adapter.interfaceName ?? "utun"
                self.logger.info("WireGuard tunnel started on interface \(ifName, privacy: .public)")
                completionHandler(nil)
                return
            }

            switch adapterError {
            case .cannotLocateTunnelFileDescriptor:
                self.logger.error("Could not locate tunnel file descriptor")
                completionHandler(DoomTunnelError.couldNotDetermineFileDescriptor)

            case .dnsResolution(let dnsErrors):
                let hosts = dnsErrors.map(\.address).joined(separator: ", ")
                self.logger.error("DNS resolution failed for: \(hosts, privacy: .public)")
                completionHandler(DoomTunnelError.dnsResolutionFailure(hosts))

            case .setNetworkSettings(let error):
                self.logger.error("setTunnelNetworkSettings failed: \(error.localizedDescription, privacy: .public)")
                completionHandler(DoomTunnelError.couldNotSetNetworkSettings(error.localizedDescription))

            case .startWireGuardBackend(let code):
                self.logger.error("WireGuard backend start error: \(code)")
                completionHandler(DoomTunnelError.couldNotStartBackend(code))

            case .invalidState:
                self.logger.error("WireGuardAdapter invalid state")
                completionHandler(DoomTunnelError.couldNotStartBackend(-1))
            }
        }
    }

    override func stopTunnel(
        with reason: NEProviderStopReason,
        completionHandler: @escaping () -> Void
    ) {
        logger.info("Stopping DoomLocation tunnel (reason: \(reason.rawValue))")
        if isLocalLoopbackMode {
            isLocalLoopbackMode = false
            completionHandler()
            return
        }
        adapter.stop { [weak self] error in
            if let error {
                self?.logger.error("Error stopping WireGuard adapter: \(error.localizedDescription, privacy: .public)")
            }
            completionHandler()
        }
    }

    /// Lightweight local loopback tunnel (10.7.0.1) so on-device RSD/lockdown traffic
    /// works even without an external WireGuard server or Wi-Fi hairpinning.
    private func startLocalLoopbackTunnel(completionHandler: @escaping (Error?) -> Void) {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "10.7.0.1")
        let ipv4 = NEIPv4Settings(addresses: ["10.7.0.1"], subnetMasks: ["255.255.255.0"])
        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: "10.7.0.1", subnetMask: "255.255.255.255")]
        settings.ipv4Settings = ipv4
        settings.mtu = 1500

        super.setTunnelNetworkSettings(settings) { [weak self] error in
            if let error {
                self?.logger.error("Local loopback tunnel settings failed: \(error.localizedDescription, privacy: .public)")
                completionHandler(error)
                return
            }
            self?.logger.info("Local loopback tunnel active on 10.7.0.1")
            completionHandler(nil)
            self?.drainLoopbackPackets()
        }
    }

    private func drainLoopbackPackets() {
        packetFlow.readPackets { [weak self] _, _ in
            guard let self, self.isLocalLoopbackMode else { return }
            self.drainLoopbackPackets()
        }
    }

    // MARK: - Split-Tunneling / Local RSD & DVT Route Exclusions

    /// Intercepts `WireGuardAdapter`'s network settings so local loopback, LAN, and Apple
    /// CoreDevice RSD/DVT subnets are excluded from the WireGuard tunnel when enabled.
    override func setTunnelNetworkSettings(
        _ tunnelNetworkSettings: NETunnelNetworkSettings?,
        completionHandler: ((Error?) -> Void)? = nil
    ) {
        guard shouldExcludeLocalLoopback,
              let packetSettings = tunnelNetworkSettings as? NEPacketTunnelNetworkSettings else {
            super.setTunnelNetworkSettings(tunnelNetworkSettings, completionHandler: completionHandler)
            return
        }

        if let ipv4 = packetSettings.ipv4Settings {
            var excluded = ipv4.excludedRoutes ?? []
            excluded.append(contentsOf: [
                NEIPv4Route(destinationAddress: "127.0.0.0", subnetMask: "255.0.0.0"),
                NEIPv4Route(destinationAddress: "10.7.0.0", subnetMask: "255.255.0.0"),
                NEIPv4Route(destinationAddress: "169.254.0.0", subnetMask: "255.255.0.0"),
                NEIPv4Route(destinationAddress: "192.168.0.0", subnetMask: "255.255.0.0")
            ])
            if let customIP = customExcludedIP?.trimmingCharacters(in: .whitespacesAndNewlines),
               !customIP.isEmpty,
               IPv4Address(customIP) != nil {
                excluded.append(NEIPv4Route(destinationAddress: customIP, subnetMask: "255.255.255.255"))
            }
            ipv4.excludedRoutes = excluded
        }

        if let ipv6 = packetSettings.ipv6Settings {
            var excluded6 = ipv6.excludedRoutes ?? []
            excluded6.append(contentsOf: [
                NEIPv6Route(destinationAddress: "::1", networkPrefixLength: NSNumber(value: 128)),
                NEIPv6Route(destinationAddress: "fe80::", networkPrefixLength: NSNumber(value: 10)),
                NEIPv6Route(destinationAddress: "fc00::", networkPrefixLength: NSNumber(value: 7))
            ])
            ipv6.excludedRoutes = excluded6
        }

        logger.info("Applied local RSD/DVT split-tunnel route exclusions")
        super.setTunnelNetworkSettings(packetSettings, completionHandler: completionHandler)
    }

    // MARK: - App <-> Extension IPC

    override func handleAppMessage(
        _ messageData: Data,
        completionHandler: ((Data?) -> Void)? = nil
    ) {
        guard let completionHandler else { return }
        guard let opcodeByte = messageData.first,
              let opcode = AppConstants.TunnelIPC(rawValue: opcodeByte) else {
            completionHandler(nil)
            return
        }

        switch opcode {
        case .getRuntimeConfiguration:
            adapter.getRuntimeConfiguration { settings in
                completionHandler(settings?.data(using: .utf8))
            }

        case .getTunnelStatus:
            let payload: [String: Any] = [
                "interface": adapter.interfaceName ?? "",
                "countryCode": activeCountryCode ?? "",
                "excludeLocalLoopback": shouldExcludeLocalLoopback
            ]
            let data = try? JSONSerialization.data(withJSONObject: payload)
            completionHandler(data)
        }
    }
}

// MARK: - ParsedWireGuardConfig -> WireGuardKit.TunnelConfiguration Bridge

private extension ParsedWireGuardConfig {
    func toWireGuardTunnelConfiguration() throws -> TunnelConfiguration {
        guard let privKey = PrivateKey(base64Key: interface.privateKey) else {
            throw WireGuardConfigParseError.invalidPrivateKey
        }

        var interfaceConfig = InterfaceConfiguration(privateKey: privKey)
        interfaceConfig.addresses = interface.addresses.compactMap { IPAddressRange(from: $0) }
        interfaceConfig.dns = interface.dns.compactMap { DNSServer(from: $0) }
        interfaceConfig.dnsSearch = interface.dnsSearch
        interfaceConfig.listenPort = interface.listenPort
        interfaceConfig.mtu = interface.mtu

        var peerConfigs: [PeerConfiguration] = []
        for peer in peers {
            guard let pubKey = PublicKey(base64Key: peer.publicKey) else {
                throw WireGuardConfigParseError.invalidPeerPublicKey
            }
            var peerConfig = PeerConfiguration(publicKey: pubKey)
            if let pskRaw = peer.presharedKey {
                guard let psk = PreSharedKey(base64Key: pskRaw) else {
                    throw WireGuardConfigParseError.invalidPresharedKey
                }
                peerConfig.preSharedKey = psk
            }
            peerConfig.allowedIPs = peer.allowedIPs.compactMap { IPAddressRange(from: $0) }
            if let endpointRaw = peer.endpoint {
                peerConfig.endpoint = Endpoint(from: endpointRaw)
            }
            peerConfig.persistentKeepAlive = peer.persistentKeepalive
            peerConfigs.append(peerConfig)
        }

        return TunnelConfiguration(
            name: name ?? "DoomLocation",
            interface: interfaceConfig,
            peers: peerConfigs
        )
    }
}
