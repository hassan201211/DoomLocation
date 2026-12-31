import Foundation

/// Shared constants across the DoomLocation main app and DoomTunnelExtension.
/// Values are resolved dynamically from Info.plist so customizing `project.yml`
/// updates both targets automatically.
enum AppConstants {
    static var appGroupID: String {
        if let value = Bundle.main.object(forInfoDictionaryKey: "DoomAppGroupID") as? String,
           !value.isEmpty,
           !value.contains("$(") {
            return value
        }
        return "group.com.doom.locationvpn"
    }

    static var tunnelBundleID: String {
        if let value = Bundle.main.object(forInfoDictionaryKey: "DoomTunnelBundleID") as? String,
           !value.isEmpty,
           !value.contains("$(") {
            return value
        }
        return "com.doom.locationvpn.tunnel"
    }

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    /// Keys passed inside `NETunnelProviderProtocol.providerConfiguration`.
    enum TunnelConfigKey {
        static let wgQuickConfig = "wgQuickConfig"
        static let countryCode = "countryCode"
        static let countryName = "countryName"
        static let excludeLocalLoopback = "excludeLocalLoopback"
        static let customExcludedIP = "customExcludedIP"
        static let isLocalLoopbackOnly = "isLocalLoopbackOnly"
    }

    /// Keys persisted in `UserDefaults`.
    enum StorageKey {
        static let favorites = "doom.favorites.v1"
        static let wireGuardConfigs = "doom.wg.configs.v1"
        static let operationMode = "doom.operationMode.v1"
        static let excludeLocalLoopback = "doom.excludeLocalLoopback.v1"
        static let targetDeviceIP = "doom.targetDeviceIP.v1"
        static let appLanguage = "doom.appLanguage.v1"
        static let lastCountryCode = "doom.lastCountryCode.v1"
        static let pairingFileMetaName = "doom.pairing.name.v1"
        static let pairingFileMetaDate = "doom.pairing.date.v1"
    }

    /// Single-byte IPC message opcodes sent via `NETunnelProviderSession.sendProviderMessage`.
    enum TunnelIPC: UInt8 {
        case getRuntimeConfiguration = 0
        case getTunnelStatus = 1
    }

    static let defaultLockdownIP = "10.7.0.1"
    static let lockdownPort: UInt16 = 62078
}
