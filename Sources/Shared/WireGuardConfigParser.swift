import Darwin
import Foundation

/// Pure-Swift WireGuard `wg-quick` `.conf` parser & validator shared between
/// the main app (validation/UI) and the Network Extension (`PacketTunnelProvider`).
struct ParsedWireGuardConfig: Equatable {
    struct InterfaceSection: Equatable {
        var privateKey: String
        var addresses: [String]
        var dns: [String]
        var dnsSearch: [String]
        var listenPort: UInt16?
        var mtu: UInt16?
    }

    struct PeerSection: Equatable {
        var publicKey: String
        var presharedKey: String?
        var allowedIPs: [String]
        var endpoint: String?
        var persistentKeepalive: UInt16?
    }

    var name: String?
    var interface: InterfaceSection
    var peers: [PeerSection]

    /// Extracts the primary peer endpoint host (without port) for display.
    var primaryEndpointHost: String? {
        guard let endpoint = peers.first?.endpoint else { return nil }
        if endpoint.hasPrefix("["), let closing = endpoint.firstIndex(of: "]") {
            return String(endpoint[endpoint.index(after: endpoint.startIndex)..<closing])
        }
        if let colon = endpoint.lastIndex(of: ":") {
            return String(endpoint[..<colon])
        }
        return endpoint
    }

    var primaryInterfaceAddress: String? {
        interface.addresses.first
    }
}

enum WireGuardConfigParseError: LocalizedError, Equatable {
    case emptyConfiguration
    case missingInterfaceSection
    case missingPrivateKey
    case invalidPrivateKey
    case missingPeers
    case missingPeerPublicKey
    case invalidPeerPublicKey
    case invalidPresharedKey
    case invalidLine(Int, String)
    case invalidNumber(String, String)

    var errorDescription: String? {
        switch self {
        case .emptyConfiguration:
            return "Configuration is empty."
        case .missingInterfaceSection:
            return "Missing [Interface] section."
        case .missingPrivateKey:
            return "[Interface] is missing PrivateKey."
        case .invalidPrivateKey:
            return "PrivateKey must be a valid 32-byte Base64 WireGuard key."
        case .missingPeers:
            return "Configuration must contain at least one [Peer] section."
        case .missingPeerPublicKey:
            return "[Peer] is missing PublicKey."
        case .invalidPeerPublicKey:
            return "Peer PublicKey must be a valid 32-byte Base64 WireGuard key."
        case .invalidPresharedKey:
            return "Peer PresharedKey must be a valid 32-byte Base64 WireGuard key."
        case .invalidLine(let line, let content):
            return "Malformed line \(line): \(content)"
        case .invalidNumber(let key, let value):
            return "Invalid numeric value '\(value)' for \(key)."
        }
    }
}

enum WireGuardConfigParser {
    private enum Section {
        case none
        case interface
        case peer
    }

    static func parse(_ rawConfig: String, name: String? = nil) throws -> ParsedWireGuardConfig {
        let trimmedAll = rawConfig.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAll.isEmpty else {
            throw WireGuardConfigParseError.emptyConfiguration
        }

        var currentSection: Section = .none
        var sawInterface = false

        var privateKey: String?
        var addresses: [String] = []
        var dns: [String] = []
        var dnsSearch: [String] = []
        var listenPort: UInt16?
        var mtu: UInt16?

        var peers: [ParsedWireGuardConfig.PeerSection] = []
        var currentPeerPublicKey: String?
        var currentPeerPresharedKey: String?
        var currentPeerAllowedIPs: [String] = []
        var currentPeerEndpoint: String?
        var currentPeerKeepalive: UInt16?

        func flushCurrentPeer() throws {
            guard currentSection == .peer else { return }
            guard let pubKey = currentPeerPublicKey else {
                throw WireGuardConfigParseError.missingPeerPublicKey
            }
            guard isValidBase64Key(pubKey) else {
                throw WireGuardConfigParseError.invalidPeerPublicKey
            }
            if let psk = currentPeerPresharedKey, !isValidBase64Key(psk) {
                throw WireGuardConfigParseError.invalidPresharedKey
            }
            let effectiveAllowed = currentPeerAllowedIPs.isEmpty ? ["0.0.0.0/0", "::/0"] : currentPeerAllowedIPs
            peers.append(
                ParsedWireGuardConfig.PeerSection(
                    publicKey: pubKey,
                    presharedKey: currentPeerPresharedKey,
                    allowedIPs: effectiveAllowed,
                    endpoint: currentPeerEndpoint,
                    persistentKeepalive: currentPeerKeepalive
                )
            )
            currentPeerPublicKey = nil
            currentPeerPresharedKey = nil
            currentPeerAllowedIPs = []
            currentPeerEndpoint = nil
            currentPeerKeepalive = nil
        }

        let lines = rawConfig.components(separatedBy: .newlines)
        for (idx, rawLine) in lines.enumerated() {
            let lineNo = idx + 1
            // Strip inline comments starting with # or ;
            let withoutHash = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? rawLine
            let cleaned = (withoutHash.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? withoutHash)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if cleaned.isEmpty { continue }

            let lowered = cleaned.lowercased()
            if lowered == "[interface]" {
                if currentSection == .peer { try flushCurrentPeer() }
                currentSection = .interface
                sawInterface = true
                continue
            }
            if lowered == "[peer]" {
                if currentSection == .peer { try flushCurrentPeer() }
                currentSection = .peer
                continue
            }

            guard let eqIndex = cleaned.firstIndex(of: "=") else {
                throw WireGuardConfigParseError.invalidLine(lineNo, cleaned)
            }

            let key = cleaned[..<eqIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let value = cleaned[cleaned.index(after: eqIndex)...].trimmingCharacters(in: .whitespaces)

            switch currentSection {
            case .none:
                throw WireGuardConfigParseError.invalidLine(lineNo, cleaned)

            case .interface:
                switch key {
                case "privatekey":
                    privateKey = value
                case "address":
                    addresses.append(contentsOf: splitCSV(value))
                case "dns":
                    for entry in splitCSV(value) {
                        if looksLikeIP(entry) {
                            dns.append(entry)
                        } else {
                            dnsSearch.append(entry)
                        }
                    }
                case "listenport":
                    guard let port = UInt16(value) else {
                        throw WireGuardConfigParseError.invalidNumber("ListenPort", value)
                    }
                    listenPort = port
                case "mtu":
                    guard let parsedMtu = UInt16(value) else {
                        throw WireGuardConfigParseError.invalidNumber("MTU", value)
                    }
                    mtu = parsedMtu
                default:
                    // Ignore optional wg-quick hooks (PreUp, PostUp, Table, SaveConfig, etc.)
                    break
                }

            case .peer:
                switch key {
                case "publickey":
                    currentPeerPublicKey = value
                case "presharedkey":
                    currentPeerPresharedKey = value
                case "allowedips":
                    currentPeerAllowedIPs.append(contentsOf: splitCSV(value))
                case "endpoint":
                    currentPeerEndpoint = value
                case "persistentkeepalive":
                    if value.lowercased() == "off" || value == "0" {
                        currentPeerKeepalive = nil
                    } else {
                        guard let keepAlive = UInt16(value) else {
                            throw WireGuardConfigParseError.invalidNumber("PersistentKeepalive", value)
                        }
                        currentPeerKeepalive = keepAlive
                    }
                default:
                    break
                }
            }
        }

        if currentSection == .peer {
            try flushCurrentPeer()
        }

        guard sawInterface else {
            throw WireGuardConfigParseError.missingInterfaceSection
        }
        guard let privKey = privateKey else {
            throw WireGuardConfigParseError.missingPrivateKey
        }
        guard isValidBase64Key(privKey) else {
            throw WireGuardConfigParseError.invalidPrivateKey
        }
        guard !peers.isEmpty else {
            throw WireGuardConfigParseError.missingPeers
        }

        let interfaceSection = ParsedWireGuardConfig.InterfaceSection(
            privateKey: privKey,
            addresses: addresses,
            dns: dns,
            dnsSearch: dnsSearch,
            listenPort: listenPort,
            mtu: mtu
        )

        return ParsedWireGuardConfig(
            name: name,
            interface: interfaceSection,
            peers: peers
        )
    }

    static func isValidBase64Key(_ key: String) -> Bool {
        guard let data = Data(base64Encoded: key), data.count == 32 else {
            return false
        }
        return true
    }

    private static func splitCSV(_ value: String) -> [String] {
        value
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func looksLikeIP(_ entry: String) -> Bool {
        var addr4 = in_addr()
        if entry.withCString({ inet_pton(AF_INET, $0, &addr4) }) == 1 {
            return true
        }
        var addr6 = in6_addr()
        if entry.withCString({ inet_pton(AF_INET6, $0, &addr6) }) == 1 {
            return true
        }
        return false
    }
}
