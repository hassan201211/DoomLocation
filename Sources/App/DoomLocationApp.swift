import SwiftUI

/// Global persisted user preferences shared across all views.
@MainActor
final class AppSettingsStore: ObservableObject {
    @Published var operationMode: OperationMode {
        didSet { defaults.set(operationMode.rawValue, forKey: AppConstants.StorageKey.operationMode) }
    }

    @Published var excludeLocalLoopback: Bool {
        didSet { defaults.set(excludeLocalLoopback, forKey: AppConstants.StorageKey.excludeLocalLoopback) }
    }

    @Published var appearance: AppAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: "doom.appearance.v2") }
    }

    @Published var movementMode: MovementMode {
        didSet { defaults.set(movementMode.rawValue, forKey: "doom.movementMode.v2") }
    }

    @Published var mapStyle: DoomMapStyle {
        didSet { defaults.set(mapStyle.rawValue, forKey: "doom.mapStyle.v2") }
    }

    @Published var smartRandomDrift: Bool {
        didSet { defaults.set(smartRandomDrift, forKey: "doom.smartDrift.v2") }
    }

    @Published var simulatedAltitude: Double {
        didSet { defaults.set(simulatedAltitude, forKey: "doom.altitude.v2") }
    }

    @Published var gpsAccuracyMeters: Double {
        didSet { defaults.set(gpsAccuracyMeters, forKey: "doom.accuracy.v2") }
    }

    @Published var naturalAcceleration: Bool {
        didSet { defaults.set(naturalAcceleration, forKey: "doom.naturalAccel.v2") }
    }

    @Published var trafficLightStops: Bool {
        didSet { defaults.set(trafficLightStops, forKey: "doom.trafficStops.v2") }
    }

    @Published var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: "doom.onboarded.v2") }
    }

    private let defaults = AppConstants.sharedDefaults

    init() {
        let savedMode = defaults.string(forKey: AppConstants.StorageKey.operationMode) ?? OperationMode.gpsOnly.rawValue
        self.operationMode = OperationMode(rawValue: savedMode) ?? .gpsOnly

        if defaults.object(forKey: AppConstants.StorageKey.excludeLocalLoopback) == nil {
            self.excludeLocalLoopback = true
        } else {
            self.excludeLocalLoopback = defaults.bool(forKey: AppConstants.StorageKey.excludeLocalLoopback)
        }

        let savedAppearance = defaults.string(forKey: "doom.appearance.v2") ?? AppAppearance.dark.rawValue
        self.appearance = AppAppearance(rawValue: savedAppearance) ?? .dark

        let savedMove = defaults.string(forKey: "doom.movementMode.v2") ?? MovementMode.fixed.rawValue
        self.movementMode = MovementMode(rawValue: savedMove) ?? .fixed

        let savedMapStyle = defaults.string(forKey: "doom.mapStyle.v2") ?? DoomMapStyle.standard.rawValue
        self.mapStyle = DoomMapStyle(rawValue: savedMapStyle) ?? .standard

        if defaults.object(forKey: "doom.smartDrift.v2") == nil {
            self.smartRandomDrift = true
        } else {
            self.smartRandomDrift = defaults.bool(forKey: "doom.smartDrift.v2")
        }

        let savedAlt = defaults.double(forKey: "doom.altitude.v2")
        self.simulatedAltitude = savedAlt > 0 ? savedAlt : 35.0

        let savedAcc = defaults.double(forKey: "doom.accuracy.v2")
        self.gpsAccuracyMeters = savedAcc > 0 ? savedAcc : 5.0

        if defaults.object(forKey: "doom.naturalAccel.v2") == nil {
            self.naturalAcceleration = true
        } else {
            self.naturalAcceleration = defaults.bool(forKey: "doom.naturalAccel.v2")
        }

        self.trafficLightStops = defaults.bool(forKey: "doom.trafficStops.v2")
        self.hasCompletedOnboarding = defaults.bool(forKey: "doom.onboarded.v2")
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
            RootContainerView()
                .environmentObject(l10n)
                .environmentObject(settings)
                .environmentObject(favoritesStore)
                .environmentObject(vpnManager)
                .environmentObject(locationSpoofer)
                .preferredColorScheme(settings.appearance.colorScheme)
                .environment(\.layoutDirection, l10n.layoutDirection)
                .environment(\.locale, l10n.language.locale)
                .tint(DoomTheme.lime)
        }
    }
}

private struct RootContainerView: View {
    @EnvironmentObject private var settings: AppSettingsStore

    var body: some View {
        ZStack {
            if settings.hasCompletedOnboarding {
                ContentView()
                    .transition(.opacity)
            } else {
                OnboardingView(onComplete: {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                        settings.hasCompletedOnboarding = true
                    }
                })
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: settings.hasCompletedOnboarding)
    }
}
