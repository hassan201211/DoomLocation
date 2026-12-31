import CoreLocation
import MapKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Root Tabs

enum DoomTab: Int, CaseIterable, Identifiable {
    case map = 0
    case favorites = 1
    case vpn = 2
    case settings = 3

    var id: Int { rawValue }

    var icon: String {
        switch self {
        case .map: return "map.fill"
        case .favorites: return "bookmark.fill"
        case .vpn: return "shield.lefthalf.filled"
        case .settings: return "gearshape.fill"
        }
    }

    var titleKey: String {
        switch self {
        case .map: return "tab.map"
        case .favorites: return "tab.favorites"
        case .vpn: return "tab.vpn"
        case .settings: return "tab.settings"
        }
    }
}

// MARK: - Main Screen (Locanger PRO + iOS 26 Liquid Glass)

struct ContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var l10n: LocalizationController
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var favoritesStore: FavoritesStore
    @EnvironmentObject private var vpnManager: VPNManager
    @EnvironmentObject private var locationSpoofer: LocationSpoofer

    @State private var activeTab: DoomTab = .map
    @State private var selectedCountry: CountryPreset = CountryPreset.presets[0]
    @State private var targetCoordinate: CLLocationCoordinate2D = CountryPreset.presets[0].coordinate
    @State private var mapRecenterToken = UUID()
    @State private var selectedPlaceLabel: String = "بر دبي، دبي، الإمارات..."

    // Overlays & Sheets
    @State private var showSearchSheet = false
    @State private var showOnboardingSheet = false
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
        ZStack(alignment: .bottom) {
            DoomTheme.pageBackground(colorScheme).ignoresSafeArea()

            // Active Tab View
            Group {
                switch activeTab {
                case .map:
                    mapTabContent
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
                case .vpn:
                    WireGuardConfigView(initialCountry: selectedCountry, isEmbeddedInTab: true)
                        .padding(.bottom, 86)
                case .settings:
                    SettingsView(
                        selectedCountry: $selectedCountry,
                        isEmbeddedInTab: true,
                        onOpenWireGuard: {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                                activeTab = .vpn
                            }
                        },
                        onOpenOnboarding: {
                            showOnboardingSheet = true
                        }
                    )
                    .padding(.bottom, 86)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Liquid Glass Bottom Navigation Capsule + Separate Circular Search Button
            bottomLiquidDock
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .onAppear {
            restoreLastCountry()
        }
        .sheet(isPresented: $showSearchSheet) {
            SearchDestinationsSheet(
                onSelectCoordinate: { title, coord, countryCode in
                    targetCoordinate = coord
                    selectedPlaceLabel = title
                    if let code = countryCode,
                       let preset = CountryPreset.presets.first(where: { $0.id == code }) {
                        selectedCountry = preset
                    }
                    mapRecenterToken = UUID()
                    showSearchSheet = false
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                        activeTab = .map
                    }
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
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

    // MARK: - Tab 1: Full-Screen Edge-to-Edge Map

    private var mapTabContent: some View {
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
                // 1. Top Floating Liquid Glass Status Pill (Locanger exact style)
                topLiquidStatusPill
                    .padding(.top, 6)

                Spacer()

                // 2. Floating Side Map Buttons + Optional On-Screen Joystick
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

                // 3. Locanger-Style Liquid Glass Location Control Card
                bottomLocationCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 86)
        }
    }

    // MARK: - Top Floating Liquid Glass Status Bar

    private var topLiquidStatusPill: some View {
        HStack(spacing: 10) {
            // Live Status Dot + Title
            HStack(spacing: 8) {
                Circle()
                    .fill(locationSpoofer.isSpoofing ? DoomTheme.lime : DoomTheme.secondaryText(colorScheme))
                    .frame(width: 9, height: 9)
                    .shadow(color: locationSpoofer.isSpoofing ? DoomTheme.lime.opacity(0.85) : .clear, radius: 5)

                Text(locationSpoofer.isSpoofing
                     ? l10n.tr("status.spoofed_location")
                     : l10n.tr("status.real_location"))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(DoomTheme.primaryText(colorScheme))
                    .lineLimit(1)

                if vpnManager.isConnected {
                    Text(vpnManager.activeCountryCode ?? "VPN")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(DoomTheme.obsidian)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(DoomTheme.lime, in: Capsule())
                }
            }

            Spacer()

            // Pair / Connected Pill Button
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showOnboardingSheet = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: locationSpoofer.hasPairingFile ? "antenna.radiowaves.left.and.right" : "dot.radiowaves.left.and.right")
                        .font(.system(size: 12, weight: .bold))
                    Text(locationSpoofer.hasPairingFile ? l10n.tr("status.paired_badge") : l10n.tr("status.pair_badge"))
                        .font(.system(size: 13, weight: .bold))
                }
                .foregroundStyle(locationSpoofer.hasPairingFile ? DoomTheme.limeDeep : Color(hex: 0xD97706))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    (locationSpoofer.hasPairingFile ? DoomTheme.lime : DoomTheme.amber).opacity(0.18),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .doomGlassCard(cornerRadius: 999)
    }

    // MARK: - 3 Circular Glass Side Buttons (Joystick / Map Style / Recenter)

    private var floatingCircularMapControls: some View {
        VStack(spacing: 10) {
            circularGlassButton(
                icon: "dpad.fill",
                isHighlighted: showJoystick
            ) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                    showJoystick.toggle()
                    if showJoystick && settings.movementMode == .fixed {
                        settings.movementMode = .walk
                    }
                }
            }

            circularGlassButton(
                icon: settings.mapStyle.icon,
                isHighlighted: settings.mapStyle != .standard
            ) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                let styles = DoomMapStyle.allCases
                if let idx = styles.firstIndex(of: settings.mapStyle) {
                    settings.mapStyle = styles[(idx + 1) % styles.count]
                }
            }

            circularGlassButton(
                icon: "location.fill",
                isHighlighted: false
            ) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                mapRecenterToken = UUID()
            }
        }
    }

    private func circularGlassButton(
        icon: String,
        isHighlighted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let rim = LinearGradient(
            colors: colorScheme == .dark
                ? [Color.white.opacity(0.38), Color.white.opacity(0.08), Color.white.opacity(0.2)]
                : [Color.white.opacity(0.95), Color.white.opacity(0.4), Color.white.opacity(0.75)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        return Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isHighlighted ? DoomTheme.obsidian : DoomTheme.primaryText(colorScheme))
                .frame(width: 46, height: 46)
                .background {
                    if isHighlighted {
                        Circle().fill(DoomTheme.lime)
                    } else {
                        Circle()
                            .fill(.ultraThinMaterial)
                            .overlay {
                                Circle().fill(
                                    colorScheme == .dark
                                        ? Color(hex: 0x0B1220).opacity(0.20)
                                        : Color.white.opacity(0.35)
                                )
                            }
                    }
                }
                .overlay {
                    Circle().strokeBorder(rim, lineWidth: 1.15)
                }
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.12), radius: 12, x: 0, y: 5)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bottom Liquid Glass Location Card (Locanger Exact Layout)

    private var bottomLocationCard: some View {
        VStack(spacing: 14) {
            // Header Row: Pin Icon + Place Name & Accuracy + Favorite Star
            HStack(spacing: 12) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(DoomTheme.limeDeep)
                    .frame(width: 42, height: 42)
                    .background(DoomTheme.lime.opacity(0.20), in: Circle())

                VStack(alignment: .leading, spacing: 3) {
                    Text(selectedPlaceLabel)
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(DoomTheme.primaryText(colorScheme))
                        .lineLimit(1)

                    Text("\(l10n.tr(settings.movementMode.subtitleKey)) • \(l10n.tr("map.accuracy_label", Int(settings.gpsAccuracyMeters)))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    newFavoriteName = selectedPlaceLabel
                    showSaveFavoriteAlert = true
                } label: {
                    Image(systemName: "star.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(DoomTheme.amber)
                        .frame(width: 38, height: 38)
                        .background(DoomTheme.amber.opacity(0.18), in: Circle())
                }
                .buttonStyle(.plain)
            }

            // 5 Movement Mode Pills Row (Fixed / Walk / Bike / Car / Flight)
            HStack(spacing: 6) {
                ForEach(MovementMode.allCases) { mode in
                    let isSelected = settings.movementMode == mode
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            settings.movementMode = mode
                            if mode != .fixed { showJoystick = true }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: mode.icon)
                                .font(.system(size: 11, weight: .bold))
                            Text(l10n.tr(mode.titleKey))
                                .font(.system(size: 11.5, weight: .bold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? DoomTheme.obsidian : DoomTheme.primaryText(colorScheme))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .padding(.horizontal, 4)
                        .background {
                            if isSelected {
                                Capsule().fill(DoomTheme.lime)
                            } else {
                                Capsule().fill(
                                    colorScheme == .dark
                                        ? Color.white.opacity(0.08)
                                        : Color.black.opacity(0.06)
                                )
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            // Full-Width Vibrant Lime Primary Pill Button
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                Task { await handlePrimaryToggle() }
            } label: {
                HStack(spacing: 8) {
                    if isPrimaryBusy || locationSpoofer.isBusy || vpnManager.isTransitioning {
                        ProgressView()
                            .tint(isSessionActive ? .white : DoomTheme.obsidian)
                    } else {
                        Image(systemName: isSessionActive ? "stop.circle.fill" : "pin.fill")
                            .font(.system(size: 16, weight: .bold))
                    }

                    Text(primaryButtonTitle)
                        .font(.system(size: 16.5, weight: .heavy))
                }
                .foregroundStyle(isSessionActive ? Color.white : DoomTheme.obsidian)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background {
                    Capsule()
                        .fill(isSessionActive ? DoomTheme.stopButtonGradient : DoomTheme.limeButtonGradient)
                }
                .shadow(
                    color: (isSessionActive ? DoomTheme.coral : DoomTheme.lime).opacity(0.42),
                    radius: 14,
                    x: 0,
                    y: 6
                )
            }
            .disabled(isPrimaryBusy)
        }
        .padding(16)
        .doomGlassCard(
            cornerRadius: 28,
            borderColor: isSessionActive ? DoomTheme.lime.opacity(0.65) : nil,
            lineWidth: isSessionActive ? 1.4 : 1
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

    // MARK: - Bottom Liquid Glass Floating Tab Capsule + Circular Search Button

    private var bottomLiquidDock: some View {
        HStack(spacing: 10) {
            // Main Capsule with 4 Tabs
            HStack(spacing: 4) {
                ForEach(DoomTab.allCases) { tab in
                    let isSelected = activeTab == tab
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                            activeTab = tab
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(isSelected ? DoomTheme.lime : DoomTheme.primaryText(colorScheme))

                            Text(l10n.tr(tab.titleKey))
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(isSelected ? DoomTheme.lime : DoomTheme.secondaryText(colorScheme))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(
                                        colorScheme == .dark
                                            ? Color.white.opacity(0.10)
                                            : Color.black.opacity(0.07)
                                    )
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(5)
            .doomGlassCard(cornerRadius: 999)

            // Separate Circular Liquid Glass Search Button (exact Locanger style!)
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showSearchSheet = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(DoomTheme.primaryText(colorScheme))
                    .frame(width: 58, height: 58)
                    .background {
                        Circle()
                            .fill(.ultraThinMaterial)
                            .overlay {
                                Circle().fill(
                                    colorScheme == .dark
                                        ? Color(hex: 0x0B1220).opacity(0.22)
                                        : Color.white.opacity(0.36)
                                )
                            }
                    }
                    .overlay {
                        Circle().strokeBorder(
                            LinearGradient(
                                colors: colorScheme == .dark
                                    ? [Color.white.opacity(0.38), Color.white.opacity(0.08), Color.white.opacity(0.20)]
                                    : [Color.white.opacity(0.95), Color.white.opacity(0.40), Color.white.opacity(0.75)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.15
                        )
                    }
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.12), radius: 16, x: 0, y: 8)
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
                alertMessage = l10n.tr("error.no_pairing")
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
                alertMessage = l10n.tr("error.no_pairing")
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
                .fill(.ultraThinMaterial)
                .overlay {
                    Circle().fill(
                        colorScheme == .dark ? Color(hex: 0x101722).opacity(0.68) : Color.white.opacity(0.7)
                    )
                }
                .overlay {
                    Circle().strokeBorder(DoomTheme.lime.opacity(0.55), lineWidth: 1.5)
                }
                .frame(width: 108, height: 108)

            // Directional tick markers
            VStack {
                Image(systemName: "chevron.up").font(.system(size: 10, weight: .bold))
                Spacer()
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(DoomTheme.secondaryText(colorScheme))
            .frame(height: 86)

            HStack {
                Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(DoomTheme.secondaryText(colorScheme))
            .frame(width: 86)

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

// MARK: - Search & Popular World Destinations Sheet (Locanger Video 2 Exact Style)

private struct SearchDestinationsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var l10n: LocalizationController

    let onSelectCoordinate: (String, CLLocationCoordinate2D, String?) -> Void

    @State private var query = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var isSearching = false

    var body: some View {
        NavigationStack {
            ZStack {
                DoomTheme.pageBackground(colorScheme).ignoresSafeArea()

                VStack(spacing: 0) {
                    // Search Input Bar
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
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(DoomTheme.elevatedBackground(colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 10)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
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
                                Text(l10n.tr("search.popular_title"))
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                                    .padding(.horizontal, 4)
                                    .padding(.top, 4)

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
                        .padding(.bottom, 24)
                    }
                }
            }
            .navigationTitle(l10n.tr("search.popular_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(l10n.tr("common.close")) { dismiss() }
                        .foregroundStyle(DoomTheme.lime)
                }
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
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.4), lineWidth: 1)
        }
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

// MARK: - Tab 2: Favorites Tab (Locanger Exact Filter Chips + Teleport Cards)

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
                    // Category Filter Pills Row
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
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.4), lineWidth: 1)
                                    }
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

// MARK: - Adaptive Interactive MapKit Canvas (Supports Dark/Light & Map Styles)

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
            let cfg = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .default)
            mapView.preferredConfiguration = cfg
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

/// Custom glowing radar pin annotation (blue when previewing, neon lime when actively spoofing).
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
