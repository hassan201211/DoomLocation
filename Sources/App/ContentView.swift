import CoreLocation
import MapKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Root Navigation Tabs (Supports Native iOS 26 Liquid Glass TabView + Search Role)

enum DoomTab: Int, CaseIterable, Identifiable, Hashable {
    case map = 0
    case favorites = 1
    case settings = 2
    case search = 3

    var id: Int { rawValue }

    static var mainTabs: [DoomTab] { [.map, .favorites, .settings] }

    var icon: String {
        switch self {
        case .map: return "map.fill"
        case .favorites: return "bookmark.fill"
        case .settings: return "gearshape.fill"
        case .search: return "magnifyingglass"
        }
    }

    var titleKey: String {
        switch self {
        case .map: return "tab.map"
        case .favorites: return "tab.favorites"
        case .settings: return "tab.settings"
        case .search: return "search.popular_title"
        }
    }
}

// MARK: - Real Device GPS Tracker (Centers Map on User's Real Location on Launch)

final class RealLocationTracker: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var currentLocation: CLLocationCoordinate2D?
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined

    private let manager = CLLocationManager()
    private var didInitialCenter = false
    var onInitialFix: ((CLLocationCoordinate2D) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        authorizationStatus = manager.authorizationStatus
    }

    func requestAccessAndLocate() {
        let status = manager.authorizationStatus
        authorizationStatus = status
        switch status {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
        default:
            break
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async {
            self.authorizationStatus = manager.authorizationStatus
            if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
                manager.startUpdatingLocation()
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        let coord = latest.coordinate
        DispatchQueue.main.async {
            self.currentLocation = coord
            if !self.didInitialCenter {
                self.didInitialCenter = true
                self.onInitialFix?(coord)
            }
        }
    }
}

// MARK: - Main Screen (Locanger PRO + Native iOS 26 Liquid Glass)

struct ContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var l10n: LocalizationController
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var favoritesStore: FavoritesStore
    @EnvironmentObject private var vpnManager: VPNManager
    @EnvironmentObject private var locationSpoofer: LocationSpoofer

    @StateObject private var realLocation = RealLocationTracker()
    @Namespace private var tabGlassNamespace

    @State private var activeTab: DoomTab = .map
    @State private var selectedCountry: CountryPreset = CountryPreset.presets[0]
    @State private var targetCoordinate: CLLocationCoordinate2D = CountryPreset.presets[0].coordinate
    @State private var mapRecenterToken = UUID()
    @State private var selectedPlaceLabel: String = "الموقع الحقيقي"
    @State private var isBottomCardExpanded = true
    @GestureState private var bottomCardDragOffset: CGFloat = 0

    // Sheets & Overlays
    @State private var showSearchSheet = false
    @State private var showOnboardingSheet = false
    @State private var showWireGuardSheet = false
    @State private var showJoystick = false
    @State private var showSaveFavoriteAlert = false
    @State private var newFavoriteName = ""
    @State private var alertMessage: String?
    @State private var isPrimaryBusy = false

    private var isSessionActive: Bool {
        switch settings.operationMode {
        case .combined:
            return locationSpoofer.isSpoofing || vpnManager.isActiveOrConnecting
        case .gpsOnly:
            return locationSpoofer.isSpoofing
        case .vpnOnly:
            return vpnManager.isActiveOrConnecting
        }
    }

    var body: some View {
        rootNavigationContainer
        .onAppear {
            restoreLastCountry()
            realLocation.onInitialFix = { realCoord in
                targetCoordinate = realCoord
                mapRecenterToken = UUID()
                reverseGeocode(realCoord)
            }
            realLocation.requestAccessAndLocate()
        }
        .sheet(isPresented: $showSearchSheet) {
            SearchDestinationsSheet(
                onSelectCoordinate: { title, coord, countryCode in
                    handleSelectedDestination(title: title, coord: coord, countryCode: countryCode)
                    showSearchSheet = false
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showWireGuardSheet) {
            WireGuardConfigView(initialCountry: selectedCountry, isEmbeddedInTab: false)
        }
        .fullScreenCover(isPresented: $showOnboardingSheet) {
            OnboardingView(
                onComplete: { showOnboardingSheet = false },
                isPresentedAsSheet: true,
                initialStep: 1
            )
        }
        .alert(l10n.tr("favorites.add_title"), isPresented: $showSaveFavoriteAlert) {
            TextField(l10n.tr("favorites.name_placeholder"), text: $newFavoriteName)
            Button(l10n.tr("common.save")) {
                favoritesStore.addFavorite(
                    name: newFavoriteName.isEmpty ? selectedPlaceLabel : newFavoriteName,
                    subtitle: formattedCoordinates(targetCoordinate),
                    coordinate: targetCoordinate,
                    countryCode: selectedCountry.id,
                    category: .landmarks
                )
                newFavoriteName = ""
            }
            Button(l10n.tr("common.cancel"), role: .cancel) { newFavoriteName = "" }
        }
        .alert(l10n.tr("common.error"), isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button(l10n.tr("common.ok"), role: .cancel) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    /// Uses Apple's real native iOS 26 Liquid Glass `TabView` (with interactive finger-draggable
    /// refractive magnifying loupe & circular `.search` tab) on iOS 26+, and custom glass dock on iOS 16–18.
    @ViewBuilder
    private var rootNavigationContainer: some View {
        #if swift(>=6.2)
        if #available(iOS 26.0, *) {
            TabView(selection: $activeTab) {
                Tab(l10n.tr("tab.map"), systemImage: "map.fill", value: DoomTab.map) {
                    mapTabContent(usesNativeTabBar: true)
                }

                Tab(l10n.tr("tab.favorites"), systemImage: "bookmark.fill", value: DoomTab.favorites) {
                    FavoritesTabView(
                        currentCoordinate: targetCoordinate,
                        currentPlaceLabel: selectedPlaceLabel,
                        currentCountryCode: selectedCountry.id,
                        onSelect: { favorite in
                            selectFavorite(favorite)
                            activeTab = .map
                        }
                    )
                }

                Tab(l10n.tr("tab.settings"), systemImage: "gearshape.fill", value: DoomTab.settings) {
                    SettingsView(
                        selectedCountry: $selectedCountry,
                        isEmbeddedInTab: true,
                        onOpenWireGuard: { showWireGuardSheet = true },
                        onOpenOnboarding: { showOnboardingSheet = true }
                    )
                }

                Tab(value: DoomTab.search, role: .search) {
                    NativeSearchDestinationsTab(
                        onSelectCoordinate: { title, coord, countryCode in
                            handleSelectedDestination(title: title, coord: coord, countryCode: countryCode)
                        }
                    )
                }
            }
            .tint(DoomTheme.lime)
        } else {
            legacyGlassDockContainer
        }
        #else
        legacyGlassDockContainer
        #endif
    }

    private var legacyGlassDockContainer: some View {
        ZStack(alignment: .bottom) {
            DoomTheme.pageBackground(colorScheme).ignoresSafeArea()

            Group {
                switch activeTab {
                case .map, .search:
                    mapTabContent(usesNativeTabBar: false)
                case .favorites:
                    FavoritesTabView(
                        currentCoordinate: targetCoordinate,
                        currentPlaceLabel: selectedPlaceLabel,
                        currentCountryCode: selectedCountry.id,
                        onSelect: { favorite in
                            selectFavorite(favorite)
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                                activeTab = .map
                            }
                        }
                    )
                    .padding(.bottom, 86)
                case .settings:
                    SettingsView(
                        selectedCountry: $selectedCountry,
                        isEmbeddedInTab: true,
                        onOpenWireGuard: { showWireGuardSheet = true },
                        onOpenOnboarding: { showOnboardingSheet = true }
                    )
                    .padding(.bottom, 86)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            bottomLiquidDock
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
    }

    private func handleSelectedDestination(title: String, coord: CLLocationCoordinate2D, countryCode: String?) {
        targetCoordinate = coord
        selectedPlaceLabel = title
        if let code = countryCode,
           let preset = CountryPreset.presets.first(where: { $0.id == code }) {
            selectedCountry = preset
        }
        mapRecenterToken = UUID()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
            activeTab = .map
        }
    }

    // MARK: - Tab 1: Full-Screen Edge-to-Edge Map

    private func mapTabContent(usesNativeTabBar: Bool) -> some View {
        ZStack {
            InteractiveMapCanvas(
                selectedCoordinate: $targetCoordinate,
                isSpoofingActive: locationSpoofer.isSpoofing,
                mapStyle: settings.mapStyle,
                appearance: settings.appearance,
                recenterToken: mapRecenterToken,
                onTapCoordinate: { coord in
                    handleManualCoordinatePick(coord)
                }
            )
            .ignoresSafeArea()

            VStack(spacing: 12) {
                topLiquidStatusPill
                    .padding(.top, 6)

                Spacer()

                HStack(alignment: .bottom) {
                    if showJoystick {
                        VirtualJoystickPad(
                            movementMode: settings.movementMode,
                            onMoveDelta: { dLat, dLon in
                                applyJoystickStep(dLat: dLat, dLon: dLon)
                            }
                        )
                        .transition(.scale.combined(with: .opacity))
                    }

                    Spacer()

                    floatingCircularMapControls
                }

                bottomLocationCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, usesNativeTabBar ? 12 : 88)
        }
    }

    // MARK: - Top Floating DoomGPS Brand Status Bar

    private var topLiquidStatusPill: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(DoomTheme.limeButtonGradient)
                        .frame(width: 28, height: 28)
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 13, weight: .black))
                        .foregroundStyle(DoomTheme.obsidian)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("DoomGPS")
                        .font(.system(size: 13, weight: .black))
                        .foregroundStyle(DoomTheme.primaryText(colorScheme))
                    HStack(spacing: 5) {
                        Circle()
                            .fill(locationSpoofer.isSpoofing ? DoomTheme.lime : DoomTheme.secondaryText(colorScheme))
                            .frame(width: 6.5, height: 6.5)
                        Text(locationSpoofer.isSpoofing
                             ? l10n.tr("status.spoofed_location")
                             : l10n.tr("status.real_location"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showOnboardingSheet = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: locationSpoofer.hasPairingFile ? "checkmark.seal.fill" : "dot.radiowaves.left.and.right")
                        .font(.system(size: 12, weight: .bold))
                    Text(locationSpoofer.hasPairingFile ? l10n.tr("common.loaded") : l10n.tr("status.pair_badge"))
                        .font(.system(size: 12.5, weight: .heavy))
                }
                .foregroundStyle(locationSpoofer.hasPairingFile ? DoomTheme.obsidian : DoomTheme.amber)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background {
                    if locationSpoofer.hasPairingFile {
                        Capsule().fill(DoomTheme.limeButtonGradient)
                    } else {
                        Capsule().fill(DoomTheme.amber.opacity(0.18))
                    }
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .doomGlassCard(cornerRadius: 22)
    }

    // MARK: - 3 Circular Glass Side Buttons

    private var floatingCircularMapControls: some View {
        VStack(spacing: 10) {
            circularGlassButton(icon: "dpad.fill", isHighlighted: showJoystick) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                    showJoystick.toggle()
                    if showJoystick && settings.movementMode == .fixed {
                        settings.movementMode = .walk
                    }
                }
            }

            circularGlassButton(icon: settings.mapStyle.icon, isHighlighted: settings.mapStyle != .standard) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                let styles = DoomMapStyle.allCases
                if let idx = styles.firstIndex(of: settings.mapStyle) {
                    settings.mapStyle = styles[(idx + 1) % styles.count]
                }
            }

            circularGlassButton(icon: "location.fill", isHighlighted: false) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                if let myReal = realLocation.currentLocation {
                    targetCoordinate = myReal
                    reverseGeocode(myReal)
                } else {
                    realLocation.requestAccessAndLocate()
                }
                mapRecenterToken = UUID()
            }
        }
    }

    private func circularGlassButton(
        icon: String,
        isHighlighted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isHighlighted ? DoomTheme.obsidian : DoomTheme.primaryText(colorScheme))
                .frame(width: 46, height: 46)
                .doomCircularGlass(isHighlighted: isHighlighted)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Unique DoomGPS Fluid Draggable Liquid Glass Card

    private var bottomLocationCard: some View {
        VStack(spacing: 12) {
            // Sleek drag handle
            Capsule()
                .fill(DoomTheme.secondaryText(colorScheme).opacity(0.42))
                .frame(width: 38, height: 4)
                .onTapGesture {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                        isBottomCardExpanded.toggle()
                    }
                }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(selectedPlaceLabel)
                        .font(.system(size: 17, weight: .black))
                        .foregroundStyle(DoomTheme.primaryText(colorScheme))
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(formattedCoordinates(targetCoordinate))
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(DoomTheme.lime)

                        Text("• ±\(Int(settings.gpsAccuracyMeters))m")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                    }
                }

                Spacer(minLength: 4)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    newFavoriteName = selectedPlaceLabel
                    showSaveFavoriteAlert = true
                } label: {
                    Image(systemName: "star.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(DoomTheme.amber)
                        .frame(width: 36, height: 36)
                        .background(DoomTheme.amber.opacity(0.16), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if isBottomCardExpanded {
                // One-Tap Quick Country Jump Strip
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(CountryPreset.presets) { country in
                            let isSelected = country.id == selectedCountry.id
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                selectCountry(country)
                            } label: {
                                HStack(spacing: 5) {
                                    Text(country.flag)
                                        .font(.system(size: 14))
                                    Text(country.city(isArabic: l10n.isArabic))
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundStyle(isSelected ? DoomTheme.obsidian : DoomTheme.primaryText(colorScheme))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background {
                                    if isSelected {
                                        Capsule().fill(DoomTheme.limeButtonGradient)
                                    } else {
                                        Capsule().fill(
                                            colorScheme == .dark
                                                ? Color.white.opacity(0.09)
                                                : Color.black.opacity(0.06)
                                        )
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))

                // 5 Movement Mode Pills Row
                HStack(spacing: 5) {
                    ForEach(MovementMode.allCases) { mode in
                        let isSelected = settings.movementMode == mode
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                settings.movementMode = mode
                                if mode != .fixed { showJoystick = true }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: mode.icon)
                                    .font(.system(size: 10.5, weight: .bold))
                                Text(l10n.tr(mode.titleKey))
                                    .font(.system(size: 11, weight: .bold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isSelected ? DoomTheme.obsidian : DoomTheme.primaryText(colorScheme))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 3)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(DoomTheme.limeButtonGradient)
                                } else {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(
                                            colorScheme == .dark
                                                ? Color.white.opacity(0.08)
                                                : Color.black.opacity(0.05)
                                        )
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            // Primary Signature Emerald-Cyan CTA Button
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                Task { await handlePrimaryToggle() }
            } label: {
                HStack(spacing: 8) {
                    if isPrimaryBusy || locationSpoofer.isBusy || vpnManager.isTransitioning {
                        ProgressView()
                            .tint(isSessionActive ? .white : DoomTheme.obsidian)
                    } else {
                        Image(systemName: isSessionActive ? "stop.circle.fill" : "bolt.fill")
                            .font(.system(size: 16, weight: .black))
                    }

                    Text(primaryButtonTitle)
                        .font(.system(size: 16.5, weight: .black))
                }
                .foregroundStyle(isSessionActive ? Color.white : DoomTheme.obsidian)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(isSessionActive ? DoomTheme.stopButtonGradient : DoomTheme.limeButtonGradient)
                }
                .shadow(
                    color: (isSessionActive ? DoomTheme.coral : DoomTheme.lime).opacity(0.45),
                    radius: 14,
                    x: 0,
                    y: 6
                )
            }
            .disabled(isPrimaryBusy)
        }
        .padding(14)
        .doomGlassCard(
            cornerRadius: 26,
            borderColor: isSessionActive ? DoomTheme.lime.opacity(0.70) : nil,
            lineWidth: isSessionActive ? 1.5 : 1.0,
            interactive: true
        )
        .offset(y: max(-14, min(28, bottomCardDragOffset * 0.25)))
        .gesture(
            DragGesture(minimumDistance: 10)
                .updating($bottomCardDragOffset) { value, state, _ in
                    state = value.translation.height
                }
                .onEnded { value in
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                        if value.translation.height > 36 {
                            isBottomCardExpanded = false
                        } else if value.translation.height < -28 {
                            isBottomCardExpanded = true
                        }
                    }
                }
        )
    }

    private var primaryButtonTitle: String {
        if isPrimaryBusy { return l10n.tr("action.connecting") }
        if isSessionActive { return l10n.tr("action.stop_restore") }
        switch settings.operationMode {
        case .combined: return l10n.tr("action.set_location_vpn")
        case .gpsOnly: return l10n.tr("action.set_location")
        case .vpnOnly: return l10n.tr("action.start_vpn")
        }
    }

    // MARK: - Native Fluid Morphing Liquid Glass 3-Tab Capsule + Circular Search Button

    private var bottomLiquidDock: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(DoomTab.mainTabs) { tab in
                    let isSelected = activeTab == tab
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                            activeTab = tab
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(isSelected ? DoomTheme.lime : DoomTheme.primaryText(colorScheme))

                            Text(l10n.tr(tab.titleKey))
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(isSelected ? DoomTheme.lime : DoomTheme.primaryText(colorScheme).opacity(0.8))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(
                                        colorScheme == .dark
                                            ? Color.white.opacity(0.16)
                                            : Color.black.opacity(0.08)
                                    )
                                    .matchedGeometryEffect(id: "doomActiveTabGlass", in: tabGlassNamespace)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(5)
            .doomGlassCard(cornerRadius: 999, interactive: true)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showSearchSheet = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(DoomTheme.primaryText(colorScheme))
                    .frame(width: 60, height: 60)
                    .doomCircularGlass()
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Actions & Business Logic

    private func restoreLastCountry() {
        if let savedCode = AppConstants.sharedDefaults.string(forKey: AppConstants.StorageKey.lastCountryCode),
           let preset = CountryPreset.presets.first(where: { $0.id == savedCode }) {
            selectCountry(preset)
        } else {
            selectCountry(CountryPreset.presets[0])
        }
    }

    private func selectCountry(_ country: CountryPreset) {
        selectedCountry = country
        targetCoordinate = country.coordinate
        selectedPlaceLabel = "\(country.city(isArabic: l10n.isArabic))، \(country.name(isArabic: l10n.isArabic))"
        mapRecenterToken = UUID()
        AppConstants.sharedDefaults.set(country.id, forKey: AppConstants.StorageKey.lastCountryCode)
    }

    private func selectFavorite(_ favorite: FavoriteLocation) {
        targetCoordinate = favorite.coordinate
        selectedPlaceLabel = favorite.name
        if let code = favorite.countryCode,
           let preset = CountryPreset.presets.first(where: { $0.id == code }) {
            selectedCountry = preset
        }
        mapRecenterToken = UUID()
    }

    private func handleManualCoordinatePick(_ coord: CLLocationCoordinate2D) {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        targetCoordinate = coord
        selectedPlaceLabel = formattedCoordinates(coord)
        reverseGeocode(coord)
    }

    private func reverseGeocode(_ coord: CLLocationCoordinate2D) {
        let location = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        CLGeocoder().reverseGeocodeLocation(location) { placemarks, _ in
            guard let place = placemarks?.first else { return }
            let parts = [place.subLocality, place.locality, place.country].compactMap { $0 }
            if !parts.isEmpty {
                DispatchQueue.main.async {
                    selectedPlaceLabel = parts.joined(separator: ", ")
                }
            }
        }
    }

    private func applyJoystickStep(dLat: Double, dLon: Double) {
        var nextLat = max(-89.9, min(89.9, targetCoordinate.latitude + dLat))
        var nextLon = max(-179.9, min(179.9, targetCoordinate.longitude + dLon))
        if settings.smartRandomDrift {
            nextLat += Double.random(in: -0.000012...0.000012)
            nextLon += Double.random(in: -0.000012...0.000012)
        }
        targetCoordinate = CLLocationCoordinate2D(latitude: nextLat, longitude: nextLon)
        if locationSpoofer.isSpoofing {
            Task {
                try? await locationSpoofer.setLocation(lat: nextLat, lon: nextLon)
            }
        }
    }

    private func handlePrimaryToggle() async {
        isPrimaryBusy = true
        defer { isPrimaryBusy = false }

        if isSessionActive {
            if vpnManager.isActiveOrConnecting { vpnManager.disconnect() }
            if locationSpoofer.isSpoofing {
                do { try await locationSpoofer.clearLocation() }
                catch { alertMessage = error.localizedDescription }
            }
            return
        }

        var spoofLat = targetCoordinate.latitude
        var spoofLon = targetCoordinate.longitude
        if settings.smartRandomDrift {
            spoofLat += Double.random(in: -0.00002...0.00002)
            spoofLon += Double.random(in: -0.00002...0.00002)
        }

        switch settings.operationMode {
        case .gpsOnly:
            guard locationSpoofer.hasPairingFile else {
                showOnboardingSheet = true
                return
            }
            do { try await locationSpoofer.setLocation(lat: spoofLat, lon: spoofLon) }
            catch { alertMessage = error.localizedDescription }

        case .vpnOnly:
            guard let wgConfig = favoritesStore.config(for: selectedCountry.id) else {
                alertMessage = l10n.tr("error.no_wg_config", selectedCountry.name(isArabic: l10n.isArabic))
                return
            }
            do {
                try await vpnManager.connect(
                    configText: wgConfig,
                    country: selectedCountry,
                    excludeLocalLoopback: settings.excludeLocalLoopback,
                    customDeviceIP: locationSpoofer.targetDeviceIP
                )
            } catch { alertMessage = error.localizedDescription }

        case .combined:
            guard locationSpoofer.hasPairingFile else {
                showOnboardingSheet = true
                return
            }
            guard let wgConfig = favoritesStore.config(for: selectedCountry.id) else {
                alertMessage = l10n.tr("error.no_wg_config", selectedCountry.name(isArabic: l10n.isArabic))
                return
            }
            do {
                try await locationSpoofer.setLocation(lat: spoofLat, lon: spoofLon)
                try await vpnManager.connect(
                    configText: wgConfig,
                    country: selectedCountry,
                    excludeLocalLoopback: settings.excludeLocalLoopback,
                    customDeviceIP: locationSpoofer.targetDeviceIP
                )
            } catch { alertMessage = error.localizedDescription }
        }
    }

    private func formattedCoordinates(_ coord: CLLocationCoordinate2D) -> String {
        String(format: "%.5f°, %.5f°", coord.latitude, coord.longitude)
    }
}

// MARK: - On-Screen Virtual Joystick Pad

private struct VirtualJoystickPad: View {
    @Environment(\.colorScheme) private var colorScheme
    let movementMode: MovementMode
    let onMoveDelta: (Double, Double) -> Void

    @State private var knobOffset: CGSize = .zero
    @State private var moveTimer: Timer?

    private let maxRadius: CGFloat = 34

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.clear)
                .frame(width: 108, height: 108)
                .doomCircularGlass()

            VStack {
                Image(systemName: "chevron.up").font(.system(size: 10, weight: .bold))
                Spacer()
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(DoomTheme.secondaryText(colorScheme))
            .frame(height: 84)

            HStack {
                Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(DoomTheme.secondaryText(colorScheme))
            .frame(width: 84)

            Circle()
                .fill(DoomTheme.limeButtonGradient)
                .frame(width: 40, height: 40)
                .shadow(color: DoomTheme.lime.opacity(0.55), radius: 8)
                .offset(knobOffset)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let dx = value.translation.width
                            let dy = value.translation.height
                            let dist = hypot(dx, dy)
                            if dist <= maxRadius {
                                knobOffset = CGSize(width: dx, height: dy)
                            } else {
                                let scale = maxRadius / dist
                                knobOffset = CGSize(width: dx * scale, height: dy * scale)
                            }
                            startTimerIfNeeded()
                        }
                        .onEnded { _ in
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                                knobOffset = .zero
                            }
                            stopTimer()
                        }
                )
        }
        .onDisappear { stopTimer() }
    }

    private func startTimerIfNeeded() {
        guard moveTimer == nil else { return }
        moveTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            let nx = Double(knobOffset.width / maxRadius)
            let ny = Double(-knobOffset.height / maxRadius)
            guard abs(nx) > 0.08 || abs(ny) > 0.08 else { return }
            let speed = max(movementMode.metersPerSecond, 2.0) * 0.25
            let dLat = (ny * speed) / 111_111.0
            let dLon = (nx * speed) / 111_111.0
            onMoveDelta(dLat, dLon)
        }
    }

    private func stopTimer() {
        moveTimer?.invalidate()
        moveTimer = nil
    }
}

// MARK: - Native iOS 26 Search Tab (Morphs Circular Search Icon into Floating Liquid Glass Search Bar)

private struct NativeSearchDestinationsTab: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var l10n: LocalizationController

    let onSelectCoordinate: (String, CLLocationCoordinate2D, String?) -> Void

    @State private var query = ""
    @State private var searchResults: [MKMapItem] = []

    var body: some View {
        NavigationStack {
            ZStack {
                DoomTheme.pageBackground(colorScheme).ignoresSafeArea()

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if !searchResults.isEmpty {
                            ForEach(Array(searchResults.prefix(12).enumerated()), id: \.offset) { _, item in
                                Button {
                                    let name = item.name ?? formatPlacemark(item.placemark)
                                    onSelectCoordinate(name, item.placemark.coordinate, item.placemark.isoCountryCode)
                                } label: {
                                    rowCard(
                                        icon: "mappin.circle.fill",
                                        title: item.name ?? "",
                                        subtitle: formatPlacemark(item.placemark)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            ForEach(PopularLandmark.items) { lm in
                                Button {
                                    onSelectCoordinate(lm.title(isArabic: l10n.isArabic), lm.coordinate, lm.countryCode)
                                } label: {
                                    rowCard(
                                        icon: lm.icon,
                                        title: lm.title(isArabic: l10n.isArabic),
                                        subtitle: lm.subtitle(isArabic: l10n.isArabic)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
            .navigationTitle(l10n.tr("search.popular_title"))
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $query, prompt: l10n.tr("search.placeholder"))
            .onChange(of: query) { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    searchResults = []
                } else if trimmed.count >= 2 {
                    let req = MKLocalSearch.Request()
                    req.naturalLanguageQuery = trimmed
                    MKLocalSearch(request: req).start { resp, _ in
                        DispatchQueue.main.async {
                            searchResults = resp?.mapItems ?? []
                        }
                    }
                }
            }
        }
    }

    private func rowCard(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DoomTheme.lime)
                .frame(width: 40, height: 40)
                .background(DoomTheme.lime.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(DoomTheme.primaryText(colorScheme))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 4) {
                Text(l10n.tr("search.teleport"))
                    .font(.system(size: 13, weight: .bold))
                Image(systemName: l10n.isArabic ? "chevron.left" : "chevron.right")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(DoomTheme.lime)
        }
        .padding(12)
        .background(DoomTheme.cardBackground(colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func formatPlacemark(_ pm: MKPlacemark) -> String {
        [pm.locality, pm.administrativeArea, pm.country].compactMap { $0 }.joined(separator: ", ")
    }
}

// MARK: - Search & Popular World Destinations Sheet (Fallback for iOS 16-18)

private struct SearchDestinationsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var l10n: LocalizationController

    let onSelectCoordinate: (String, CLLocationCoordinate2D, String?) -> Void

    @State private var query = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var isSearching = false

    var body: some View {
        ZStack {
            DoomTheme.pageBackground(colorScheme).ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        Text(l10n.tr("search.popular_title"))
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                            .padding(.top, 14)
                            .padding(.horizontal, 4)

                        if !searchResults.isEmpty {
                            ForEach(Array(searchResults.prefix(10).enumerated()), id: \.offset) { _, item in
                                Button {
                                    let name = item.name ?? formatPlacemark(item.placemark)
                                    onSelectCoordinate(name, item.placemark.coordinate, item.placemark.isoCountryCode)
                                } label: {
                                    destinationRow(
                                        icon: "mappin.circle.fill",
                                        title: item.name ?? "",
                                        subtitle: formatPlacemark(item.placemark)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            ForEach(PopularLandmark.items) { lm in
                                Button {
                                    onSelectCoordinate(lm.title(isArabic: l10n.isArabic), lm.coordinate, lm.countryCode)
                                } label: {
                                    destinationRow(
                                        icon: lm.icon,
                                        title: lm.title(isArabic: l10n.isArabic),
                                        subtitle: lm.subtitle(isArabic: l10n.isArabic)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }

                // Bottom-Docked Liquid Glass Search Pill + Circular Close Button
                HStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: isSearching ? "hourglass" : "magnifyingglass")
                            .foregroundStyle(DoomTheme.lime)

                        TextField(l10n.tr("search.placeholder"), text: $query)
                            .foregroundStyle(DoomTheme.primaryText(colorScheme))
                            .submitLabel(.search)
                            .onSubmit { runSearch() }
                            .onChange(of: query) { newValue in
                                if newValue.trimmingCharacters(in: .whitespaces).isEmpty {
                                    searchResults = []
                                } else if newValue.count >= 2 {
                                    runSearch()
                                }
                            }

                        if !query.isEmpty {
                            Button {
                                query = ""
                                searchResults = []
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .doomGlassCard(cornerRadius: 999)

                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(DoomTheme.primaryText(colorScheme))
                            .frame(width: 48, height: 48)
                            .doomCircularGlass()
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
    }

    private func destinationRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DoomTheme.lime)
                .frame(width: 40, height: 40)
                .background(DoomTheme.lime.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(DoomTheme.primaryText(colorScheme))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 4) {
                Text(l10n.tr("search.teleport"))
                    .font(.system(size: 13, weight: .bold))
                Image(systemName: l10n.isArabic ? "chevron.left" : "chevron.right")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(DoomTheme.lime)
        }
        .padding(12)
        .background(DoomTheme.cardBackground(colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func runSearch() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        isSearching = true
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = q
        MKLocalSearch(request: req).start { resp, _ in
            DispatchQueue.main.async {
                isSearching = false
                searchResults = resp?.mapItems ?? []
            }
        }
    }

    private func formatPlacemark(_ pm: MKPlacemark) -> String {
        [pm.locality, pm.administrativeArea, pm.country].compactMap { $0 }.joined(separator: ", ")
    }
}

// MARK: - Tab 2: Favorites Tab (Locanger Exact Style)

private struct FavoritesTabView: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var l10n: LocalizationController
    @EnvironmentObject private var favoritesStore: FavoritesStore

    let currentCoordinate: CLLocationCoordinate2D
    let currentPlaceLabel: String
    let currentCountryCode: String
    let onSelect: (FavoriteLocation) -> Void

    @State private var selectedCategory: FavoriteCategory = .all
    @State private var showAddManualSheet = false
    @State private var manualName = ""
    @State private var manualLat = ""
    @State private var manualLon = ""
    @State private var manualCategory: FavoriteCategory = .landmarks

    private var filteredFavorites: [FavoriteLocation] {
        if selectedCategory == .all { return favoritesStore.favorites }
        return favoritesStore.favorites.filter { $0.category == selectedCategory }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DoomTheme.pageBackground(colorScheme).ignoresSafeArea()

                VStack(spacing: 14) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(FavoriteCategory.allCases) { cat in
                                let active = selectedCategory == cat
                                Button {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                        selectedCategory = cat
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: cat.icon)
                                            .font(.system(size: 12, weight: .bold))
                                        Text(l10n.tr(cat.titleKey))
                                            .font(.system(size: 13, weight: .bold))
                                    }
                                    .foregroundStyle(active ? DoomTheme.obsidian : DoomTheme.primaryText(colorScheme))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(
                                        active ? DoomTheme.lime : DoomTheme.elevatedBackground(colorScheme),
                                        in: Capsule()
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .padding(.top, 6)

                    if filteredFavorites.isEmpty {
                        Spacer()
                        VStack(spacing: 12) {
                            Image(systemName: "bookmark.slash.fill")
                                .font(.system(size: 44))
                                .foregroundStyle(DoomTheme.lime.opacity(0.7))
                            Text(l10n.tr("favorites.empty_title"))
                                .font(.title3.bold())
                                .foregroundStyle(DoomTheme.primaryText(colorScheme))
                            Text(l10n.tr("favorites.empty_subtitle"))
                                .font(.subheadline)
                                .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                        }
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 10) {
                                ForEach(filteredFavorites) { fav in
                                    HStack(spacing: 12) {
                                        Image(systemName: fav.category.icon)
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundStyle(DoomTheme.lime)
                                            .frame(width: 42, height: 42)
                                            .background(DoomTheme.lime.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(fav.name)
                                                .font(.system(size: 15.5, weight: .bold))
                                                .foregroundStyle(DoomTheme.primaryText(colorScheme))
                                                .lineLimit(1)

                                            if !fav.subtitle.isEmpty {
                                                Text(fav.subtitle)
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                                                    .lineLimit(1)
                                            }

                                            Text(String(format: "%.5f, %.5f", fav.latitude, fav.longitude))
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                                        }

                                        Spacer()

                                        Button {
                                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                            onSelect(fav)
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "bolt.fill")
                                                    .font(.system(size: 11, weight: .bold))
                                                Text(l10n.tr("favorites.teleport"))
                                                    .font(.system(size: 12.5, weight: .heavy))
                                            }
                                            .foregroundStyle(DoomTheme.lime)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(DoomTheme.lime.opacity(0.16), in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(14)
                                    .background(DoomTheme.cardBackground(colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .contextMenu {
                                        Button(role: .destructive) {
                                            favoritesStore.removeFavorite(id: fav.id)
                                        } label: {
                                            Label(l10n.tr("common.delete"), systemImage: "trash")
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 16)
                        }
                    }
                }
            }
            .navigationTitle(l10n.tr("favorites.title"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        manualName = currentPlaceLabel
                        manualLat = String(format: "%.5f", currentCoordinate.latitude)
                        manualLon = String(format: "%.5f", currentCoordinate.longitude)
                        showAddManualSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(DoomTheme.obsidian)
                            .frame(width: 32, height: 32)
                            .background(DoomTheme.lime, in: Circle())
                    }
                }
            }
            .sheet(isPresented: $showAddManualSheet) {
                NavigationStack {
                    Form {
                        Section {
                            TextField(l10n.tr("favorites.name_placeholder"), text: $manualName)
                            TextField(l10n.tr("favorites.lat_placeholder"), text: $manualLat)
                                .keyboardType(.numbersAndPunctuation)
                            TextField(l10n.tr("favorites.lon_placeholder"), text: $manualLon)
                                .keyboardType(.numbersAndPunctuation)
                            Picker("", selection: $manualCategory) {
                                Text(l10n.tr("fav.cat.landmarks")).tag(FavoriteCategory.landmarks)
                                Text(l10n.tr("fav.cat.gaming")).tag(FavoriteCategory.gaming)
                                Text(l10n.tr("fav.cat.travel")).tag(FavoriteCategory.travel)
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    .navigationTitle(l10n.tr("favorites.add_manual"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(l10n.tr("common.cancel")) { showAddManualSheet = false }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(l10n.tr("common.save")) {
                                if let lat = Double(manualLat.replacingOccurrences(of: ",", with: ".")),
                                   let lon = Double(manualLon.replacingOccurrences(of: ",", with: ".")),
                                   (-90...90).contains(lat), (-180...180).contains(lon) {
                                    let label = manualName.trimmingCharacters(in: .whitespacesAndNewlines)
                                    favoritesStore.addFavorite(
                                        name: label.isEmpty ? String(format: "%.4f, %.4f", lat, lon) : label,
                                        subtitle: String(format: "%.5f°, %.5f°", lat, lon),
                                        coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                                        countryCode: currentCountryCode,
                                        category: manualCategory
                                    )
                                    showAddManualSheet = false
                                }
                            }
                            .foregroundStyle(DoomTheme.lime)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Adaptive Interactive MapKit Canvas

struct InteractiveMapCanvas: UIViewRepresentable {
    @Binding var selectedCoordinate: CLLocationCoordinate2D
    let isSpoofingActive: Bool
    let mapStyle: DoomMapStyle
    let appearance: AppAppearance
    let recenterToken: UUID
    let onTapCoordinate: (CLLocationCoordinate2D) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.showsCompass = false
        mapView.showsScale = false
        applyStyle(to: mapView)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleMapTap(_:)))
        mapView.addGestureRecognizer(tap)

        let annotation = MKPointAnnotation()
        annotation.coordinate = selectedCoordinate
        mapView.addAnnotation(annotation)
        context.coordinator.pinAnnotation = annotation

        let region = MKCoordinateRegion(
            center: selectedCoordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.045, longitudeDelta: 0.045)
        )
        mapView.setRegion(region, animated: false)
        context.coordinator.lastRecenterToken = recenterToken
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.parent = self
        applyStyle(to: mapView)

        if let pin = context.coordinator.pinAnnotation {
            let deltaLat = abs(pin.coordinate.latitude - selectedCoordinate.latitude)
            let deltaLon = abs(pin.coordinate.longitude - selectedCoordinate.longitude)
            if deltaLat > 0.000001 || deltaLon > 0.000001 {
                UIView.animate(withDuration: 0.22) {
                    pin.coordinate = selectedCoordinate
                }
            }
            if let view = mapView.view(for: pin) as? PulsingPinAnnotationView {
                view.setActive(isSpoofingActive)
            }
        }

        if context.coordinator.lastRecenterToken != recenterToken {
            context.coordinator.lastRecenterToken = recenterToken
            let region = MKCoordinateRegion(
                center: selectedCoordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.045, longitudeDelta: 0.045)
            )
            mapView.setRegion(region, animated: true)
        }
    }

    private func applyStyle(to mapView: MKMapView) {
        switch appearance {
        case .dark: mapView.overrideUserInterfaceStyle = .dark
        case .light: mapView.overrideUserInterfaceStyle = .light
        case .system: mapView.overrideUserInterfaceStyle = .unspecified
        }

        switch mapStyle {
        case .standard:
            mapView.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .default)
        case .satellite:
            mapView.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        case .hybrid:
            mapView.preferredConfiguration = MKHybridMapConfiguration(elevationStyle: .realistic)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: InteractiveMapCanvas
        var pinAnnotation: MKPointAnnotation?
        var lastRecenterToken: UUID?

        init(_ parent: InteractiveMapCanvas) {
            self.parent = parent
        }

        @objc func handleMapTap(_ gesture: UITapGestureRecognizer) {
            guard let mapView = gesture.view as? MKMapView else { return }
            let point = gesture.location(in: mapView)
            let coord = mapView.convert(point, toCoordinateFrom: mapView)
            parent.onTapCoordinate(coord)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is MKUserLocation { return nil }
            let reuseID = "DoomPulsingPin"
            let view = (mapView.dequeueReusableAnnotationView(withIdentifier: reuseID) as? PulsingPinAnnotationView)
                ?? PulsingPinAnnotationView(annotation: annotation, reuseIdentifier: reuseID)
            view.annotation = annotation
            view.setActive(parent.isSpoofingActive)
            return view
        }
    }
}

final class PulsingPinAnnotationView: MKAnnotationView {
    private let pulseLayer = CAShapeLayer()
    private let coreView = UIView()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 56, height: 56)
        centerOffset = .zero
        canShowCallout = false
        setupLayers()
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayers() {
        let ringRect = bounds.insetBy(dx: 8, dy: 8)
        pulseLayer.path = UIBezierPath(ovalIn: ringRect).cgPath
        pulseLayer.lineWidth = 1.5
        pulseLayer.frame = bounds
        layer.addSublayer(pulseLayer)

        coreView.frame = CGRect(x: 18, y: 18, width: 20, height: 20)
        coreView.layer.cornerRadius = 10
        coreView.layer.borderColor = UIColor.white.cgColor
        coreView.layer.borderWidth = 3.5
        coreView.layer.shadowRadius = 10
        coreView.layer.shadowOpacity = 0.85
        coreView.layer.shadowOffset = .zero
        addSubview(coreView)

        setActive(false)
    }

    func setActive(_ active: Bool) {
        let limeUI = UIColor(red: 0.608, green: 0.910, blue: 0.192, alpha: 1.0)
        let blueUI = UIColor(red: 0.086, green: 0.486, blue: 1.0, alpha: 1.0)
        let color = active ? limeUI : blueUI

        pulseLayer.fillColor = color.withAlphaComponent(0.26).cgColor
        pulseLayer.strokeColor = color.withAlphaComponent(0.85).cgColor
        coreView.backgroundColor = color
        coreView.layer.shadowColor = color.cgColor
        startPulseAnimation(duration: active ? 1.4 : 2.1)
    }

    private func startPulseAnimation(duration: CFTimeInterval) {
        pulseLayer.removeAllAnimations()
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.55
        scale.toValue = 1.50
        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = 0.9
        opacity.toValue = 0.0
        let group = CAAnimationGroup()
        group.animations = [scale, opacity]
        group.duration = duration
        group.repeatCount = .infinity
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        group.isRemovedOnCompletion = false
        pulseLayer.add(group, forKey: "doomRadarPulse")
    }
}
