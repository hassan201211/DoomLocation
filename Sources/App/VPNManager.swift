import Foundation
import NetworkExtension

/// Manages the `NETunnelProviderManager` lifecycle for `DoomTunnelExtension` (WireGuardKit).
@MainActor
final class VPNManager: ObservableObject {
    @Published private(set) var status: NEVPNStatus = .disconnected
    @Published private(set) var activeCountryCode: String?
    @Published private(set) var activeEndpointHost: String?
    @Published private(set) var publicIP: String?
    @Published private(set) var lastError: String?
    @Published private(set) var isTransitioning = false

    private var tunnelManager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?

    var isConnected: Bool {
        status == .connected
    }

    var isActiveOrConnecting: Bool {
        status == .connected || status == .connecting || status == .reasserting
    }

    init() {
        observeVPNStatus()
        Task {
            await loadOrCreateManager()
        }
    }

    deinit {
        if let observer = statusObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - Lifecycle

    func loadOrCreateManager() async {
        do {
            let managers = try await NETunnelProviderManager.loadAllFromPreferences()
            if let existing = managers.first(where: {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == AppConstants.tunnelBundleID
            }) {
                tunnelManager = existing
            } else {
                let manager = NETunnelProviderManager()
                manager.localizedDescription = "DoomLocation WireGuard"
                tunnelManager = manager
            }
            syncFromManager()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func connect(
        configText: String,
        country: CountryPreset,
        excludeLocalLoopback: Bool,
        customDeviceIP: String
    ) async throws {
        lastError = nil
        isTransitioning = true
        defer { isTransitioning = false }

        let parsed = try WireGuardConfigParser.parse(configText, name: country.englishName)

        if tunnelManager == nil {
            await loadOrCreateManager()
        }
        guard let manager = tunnelManager else {
            throw VPNManagerError.managerUnavailable
        }

        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = AppConstants.tunnelBundleID
        proto.serverAddress = parsed.primaryEndpointHost ?? "WireGuard"
        proto.providerConfiguration = [
            AppConstants.TunnelConfigKey.wgQuickConfig: configText,
            AppConstants.TunnelConfigKey.countryCode: country.id,
            AppConstants.TunnelConfigKey.countryName: country.englishName,
            AppConstants.TunnelConfigKey.excludeLocalLoopback: excludeLocalLoopback,
            AppConstants.TunnelConfigKey.customExcludedIP: customDeviceIP
        ]

        manager.protocolConfiguration = proto
        manager.localizedDescription = "DoomLocation • \(country.englishName)"
        manager.isEnabled = true

        try await manager.saveToPreferences()
        try await manager.loadFromPreferences()

        guard let session = manager.connection as? NETunnelProviderSession else {
            throw VPNManagerError.sessionUnavailable
        }

        try session.startTunnel(options: nil)
        activeCountryCode = country.id
        activeEndpointHost = parsed.primaryEndpointHost
        status = manager.connection.status
    }

    func connectLocalLoopback() async throws {
        lastError = nil
        isTransitioning = true
        defer { isTransitioning = false }

        if tunnelManager == nil {
            await loadOrCreateManager()
        }
        guard let manager = tunnelManager else {
            throw VPNManagerError.managerUnavailable
        }

        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = AppConstants.tunnelBundleID
        proto.serverAddress = "10.7.0.1"
        proto.providerConfiguration = [
            AppConstants.TunnelConfigKey.isLocalLoopbackOnly: true,
            AppConstants.TunnelConfigKey.countryCode: "LOCAL",
            AppConstants.TunnelConfigKey.countryName: "DoomGPS Local Tunnel"
        ]

        manager.protocolConfiguration = proto
        manager.localizedDescription = "DoomGPS Local Tunnel"
        manager.isEnabled = true

        try await manager.saveToPreferences()
        try await manager.loadFromPreferences()

        guard let session = manager.connection as? NETunnelProviderSession else {
            throw VPNManagerError.sessionUnavailable
        }

        try session.startTunnel(options: nil)
        activeCountryCode = "LOCAL"
        activeEndpointHost = "10.7.0.1"
        status = manager.connection.status
    }

    func disconnect() {
        lastError = nil
        tunnelManager?.connection.stopVPNTunnel()
        status = tunnelManager?.connection.status ?? .disconnected
        if status == .disconnected {
            activeCountryCode = nil
            activeEndpointHost = nil
            publicIP = nil
        }
    }

    func refreshPublicIP() async {
        guard let url = URL(string: "https://api.ipify.org?format=text") else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            if let ip = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !ip.isEmpty {
                publicIP = ip
            }
        } catch {
            // Non-fatal: offline or DNS transition right after tunnel state change.
        }
    }

    // MARK: - Observation

    private func observeVPNStatus() {
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncFromManager()
            }
        }
    }

    private func syncFromManager() {
        guard let manager = tunnelManager else { return }
        status = manager.connection.status

        if let proto = manager.protocolConfiguration as? NETunnelProviderProtocol,
           let config = proto.providerConfiguration {
            activeCountryCode = config[AppConstants.TunnelConfigKey.countryCode] as? String
            activeEndpointHost = proto.serverAddress
        }

        switch status {
        case .connected:
            Task { await refreshPublicIP() }
        case .disconnected, .invalid:
            publicIP = nil
        default:
            break
        }
    }
}

enum VPNManagerError: LocalizedError {
    case managerUnavailable
    case sessionUnavailable

    var errorDescription: String? {
        switch self {
        case .managerUnavailable:
            return "Unable to initialize NETunnelProviderManager."
        case .sessionUnavailable:
            return "Unable to access NETunnelProviderSession."
        }
    }
}
