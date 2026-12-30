import SwiftUI

/// Global persisted user preferences shared across views.
@MainActor
final class AppSettingsStore: ObservableObject {
    @Published var operationMode: OperationMode {
        didSet {
            AppConstants.sharedDefaults.set(operationMode.rawValue, forKey: AppConstants.StorageKey.operationMode)
        }
    }

    @Published var excludeLocalLoopback: Bool {
        didSet {
            AppConstants.sharedDefaults.set(excludeLocalLoopback, forKey: AppConstants.StorageKey.excludeLocalLoopback)
        }
    }

    init() {
        let defaults = AppConstants.sharedDefaults
        let savedMode = defaults.string(forKey: AppConstants.StorageKey.operationMode) ?? OperationMode.combined.rawValue
        self.operationMode = OperationMode(rawValue: savedMode) ?? .combined

        if defaults.object(forKey: AppConstants.StorageKey.excludeLocalLoopback) == nil {
            self.excludeLocalLoopback = true
        } else {
            self.excludeLocalLoopback = defaults.bool(forKey: AppConstants.StorageKey.excludeLocalLoopback)
        }
    }
}

@main
struct DoomLocationApp: App {
    @StateObject private var l10n = LocalizationController()
    @StateObject private var settings = AppSettingsStore()
    @StateObject private var favoritesStore = FavoritesStore()
    @StateObject private var vpnManager = VPNManager()
    @StateObject private var locationSpoofer = LocationSpoofer()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(l10n)
                .environmentObject(settings)
                .environmentObject(favoritesStore)
                .environmentObject(vpnManager)
                .environmentObject(locationSpoofer)
                .preferredColorScheme(.dark)
                .environment(\.layoutDirection, l10n.layoutDirection)
                .environment(\.locale, l10n.language.locale)
                .tint(DoomTheme.lime)
        }
    }
}
