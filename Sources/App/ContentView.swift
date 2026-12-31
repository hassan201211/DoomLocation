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
        case .favorites: return "star.fill"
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

// MARK: - Main Screen with Floating Bottom Tab Dock

struct ContentView: View {
    @EnvironmentObject private var l10n: LocalizationController
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var favoritesStore: FavoritesStore
    @EnvironmentObject private var vpnManager: VPNManager
    @EnvironmentObject private var locationSpoofer: LocationSpoofer

    @State private var activeTab: DoomTab = .map
    @State private var selectedCountry: CountryPreset = CountryPreset.presets[0]
    @State private var targetCoordinate: CLLocationCoordinate2D = CountryPreset.presets[0].coordinate
    @State private var mapRecenterToken = UUID()
    @State private var selectedPlaceLabel: String = "London, United Kingdom"

    // Search state
    @State private var searchText = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var isSearching = false
    @State private var showSearchDropdown = false
    @FocusState private var isSearchFocused: Bool

    // Draggable bottom card state
    @State private var isCardExpanded = true
    @GestureState private var dragTranslation: CGFloat = 0

    // Alerts & Importers
    @State private var showSaveFavoriteAlert = false
    @State private var newFavoriteName = ""
    @State private var showPairingImporter = false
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
            DoomTheme.obsidian.ignoresSafeArea()

            // Active Tab Content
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
                    .padding(.bottom, 82)
                case .vpn:
                    WireGuardConfigView(initialCountry: selectedCountry, isEmbeddedInTab: true)
                        .padding(.bottom, 82)
                case .settings:
                    SettingsView(
                        selectedCountry: $selectedCountry,
                        isEmbeddedInTab: true,
                        onOpenWireGuard: {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                                activeTab = .vpn
                            }
                        }
                    )
                    .padding(.bottom, 82)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Persistent Sleek Floating Bottom Tab Bar
            bottomTabDock
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
        }
        .background(DoomTheme.obsidian)
        .onAppear {
            restoreLastCountry()
        }
        .fileImporter(
            isPresented: $showPairingImporter,
            allowedContentTypes: [.data, .propertyList, .xml, .item],
            allowsMultipleSelection: false
        ) { result in
            handlePairingImport(result)
        }
        .alert(l10n.tr("favorites.add_title"), isPresented: $showSaveFavoriteAlert) {
            TextField(l10n.tr("favorites.name_placeholder"), text: $newFavoriteName)
            Button(l10n.tr("common.save")) {
                favoritesStore.addFavorite(
                    name: newFavoriteName.isEmpty ? selectedPlaceLabel : newFavoriteName,
                    subtitle: formattedCoordinates(targetCoordinate),
                    coordinate: targetCoordinate,
                    countryCode: selectedCountry.id
                )
                newFavoriteName = ""
            }
            Button(l10n.tr("common.cancel"), role: .cancel) {
                newFavoriteName = ""
            }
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

    // MARK: - Tab 1: Full-Screen Map & Control Deck

    private var mapTabContent: some View {
        ZStack {
            // 1. Full-screen dark interactive MapKit canvas
            InteractiveDarkMapView(
                selectedCoordinate: $targetCoordinate,
                isSpoofingActive: locationSpoofer.isSpoofing,
                recenterToken: mapRecenterToken,
                onTapCoordinate: { coord in
                    handleManualCoordinatePick(coord)
                }
            )
            .ignoresSafeArea()

            // Subtle vignette top & bottom for glass contrast
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [DoomTheme.obsidian.opacity(0.75), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 150)

                Spacer()

                LinearGradient(
                    colors: [Color.clear, DoomTheme.obsidian.opacity(0.90)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 240)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // 2. Floating Map Controls
            VStack(spacing: 8) {
                topSearchBar
                topStatusPill
                liveTelemetryCountersBar

                if showSearchDropdown && !searchResults.isEmpty {
                    searchResultsOverlay
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                Spacer()

                HStack {
                    Spacer()
                    floatingMapActions
                }

                bottomControlCard
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 82)
        }
    }

    // MARK: - Live Telemetry Counters ("عدادات")

    private var liveTelemetryCountersBar: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            HStack(spacing: 8) {
                counterChip(
                    icon: "timer",
                    title: l10n.tr("counter.session"),
                    value: sessionDurationString(now: context.date),
                    accent: isSessionActive ? DoomTheme.lime : DoomTheme.textSecondary
                )

                counterChip(
                    icon: "location.north.line.fill",
                    title: l10n.tr("counter.jumps"),
                    value: "\(locationSpoofer.totalSpoofCount)",
                    accent: DoomTheme.cyan
                )

                counterChip(
                    icon: "shield.checkered",
                    title: l10n.tr("counter.vpn_slots"),
                    value: "\(favoritesStore.configuredCountryCount)/\(CountryPreset.presets.count)",
                    accent: favoritesStore.configuredCountryCount > 0 ? DoomTheme.lime : DoomTheme.textSecondary
                )

                counterChip(
                    icon: "star.fill",
                    title: l10n.tr("counter.saved"),
                    value: "\(favoritesStore.favorites.count)",
                    accent: DoomTheme.amber
                )
            }
        }
    }

    private func counterChip(icon: String, title: String, value: String, accent: Color) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(accent)
                Text(value)
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(DoomTheme.textPrimary)
                    .lineLimit(1)
            }
            Text(title)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(DoomTheme.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .doomGlassCard(cornerRadius: 12)
    }

    private func sessionDurationString(now: Date) -> String {
        guard let start = locationSpoofer.spoofStartedAt, locationSpoofer.isSpoofing else {
            return "00:00"
        }
        let elapsed = max(0, Int(now.timeIntervalSince(start)))
        let hours = elapsed / 3600
        let mins = (elapsed % 3600) / 60
        let secs = elapsed % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }

    // MARK: - Floating Bottom 4-Tab Dock

    private var bottomTabDock: some View {
        HStack(spacing: 6) {
            ForEach(DoomTab.allCases) { tab in
                let isSelected = activeTab == tab
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                        activeTab = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 17, weight: isSelected ? .bold : .semibold))
                                .foregroundStyle(isSelected ? DoomTheme.obsidian : DoomTheme.textSecondary)

                            if tab == .settings && !locationSpoofer.hasPairingFile {
                                Circle()
                                    .fill(DoomTheme.amber)
                                    .frame(width: 7, height: 7)
                                    .offset(x: 4, y: -2)
                            }
                        }

                        Text(l10n.tr(tab.titleKey))
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(isSelected ? DoomTheme.obsidian : DoomTheme.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(DoomTheme.lime)
                                .shadow(color: DoomTheme.lime.opacity(0.45), radius: 10, x: 0, y: 3)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .doomGlassCard(cornerRadius: 22, borderColor: Color.white.opacity(0.14))
    }

    // MARK: - Top Floating Search Bar

    private var topSearchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: isSearching ? "hourglass" : "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DoomTheme.lime)

                TextField(l10n.tr("search.placeholder"), text: $searchText)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(DoomTheme.textPrimary)
                    .focused($isSearchFocused)
                    .submitLabel(.search)
                    .onSubmit { performSearch() }
                    .onChange(of: searchText) { newValue in
                        if newValue.trimmingCharacters(in: .whitespaces).isEmpty {
                            withAnimation(.easeOut(duration: 0.2)) {
                                searchResults = []
                                showSearchDropdown = false
                            }
                        } else if newValue.count >= 2 {
                            performSearch()
                        }
                    }

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        searchResults = []
                        showSearchDropdown = false
                        isSearchFocused = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(DoomTheme.textSecondary)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .doomGlassCard(cornerRadius: 16)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showPairingImporter = true
            } label: {
                Image(systemName: locationSpoofer.hasPairingFile ? "key.fill" : "doc.badge.plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(locationSpoofer.hasPairingFile ? DoomTheme.lime : DoomTheme.amber)
                    .frame(width: 44, height: 44)
                    .doomGlassCard(cornerRadius: 16)
            }
            .accessibilityLabel(l10n.tr("action.import_pairing"))
        }
    }

    // MARK: - Top Live Status Pill

    private var topStatusPill: some View {
        HStack(spacing: 10) {
            statusSegment(
                value: vpnStatusLabel,
                dotColor: vpnStatusColor
            )
            dividerDot
            statusSegment(
                value: locationSpoofer.isSpoofing ? l10n.tr("status.gps_active") : l10n.tr("status.gps_real"),
                dotColor: locationSpoofer.isSpoofing ? DoomTheme.lime : DoomTheme.textSecondary
            )
            dividerDot
            statusSegment(
                value: locationSpoofer.hasPairingFile ? l10n.tr("common.loaded") : l10n.tr("common.missing"),
                dotColor: locationSpoofer.hasPairingFile ? DoomTheme.lime : DoomTheme.amber
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .doomGlassCard(
            cornerRadius: 999,
            borderColor: isSessionActive ? DoomTheme.borderActive : DoomTheme.borderSubtle
        )
    }

    private func statusSegment(value: String, dotColor: Color) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
                .shadow(color: dotColor.opacity(0.8), radius: 4)

            Text(value)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(DoomTheme.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private var dividerDot: some View {
        Rectangle()
            .fill(Color.white.opacity(0.12))
            .frame(width: 1, height: 13)
    }

    private var vpnStatusLabel: String {
        switch vpnManager.status {
        case .connected:
            if let ip = vpnManager.publicIP {
                if let code = vpnManager.activeCountryCode,
                   let preset = CountryPreset.presets.first(where: { $0.id == code }) {
                    return "\(preset.flag) \(ip)"
                }
                return ip
            }
            if let code = vpnManager.activeCountryCode,
               let preset = CountryPreset.presets.first(where: { $0.id == code }) {
                return "\(preset.flag) \(code)"
            }
            return l10n.tr("status.vpn_connected")
        case .connecting, .reasserting:
            return l10n.tr("status.vpn_connecting")
        default:
            return l10n.tr("status.vpn_disconnected")
        }
    }

    private var vpnStatusColor: Color {
        switch vpnManager.status {
        case .connected: return DoomTheme.lime
        case .connecting, .reasserting: return DoomTheme.amber
        default: return DoomTheme.textSecondary
        }
    }

    // MARK: - Search Dropdown

    private var searchResultsOverlay: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(searchResults.prefix(6).enumerated()), id: \.offset) { idx, item in
                    Button {
                        selectSearchResult(item)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "mappin.circle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(DoomTheme.lime)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name ?? "")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(DoomTheme.textPrimary)
                                    .lineLimit(1)

                                if let subtitle = formatPlacemark(item.placemark), !subtitle.isEmpty {
                                    Text(subtitle)
                                        .font(.system(size: 12))
                                        .foregroundStyle(DoomTheme.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Image(systemName: "arrow.up.forward")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DoomTheme.textSecondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }

                    if idx < min(searchResults.count, 6) - 1 {
                        Divider().background(Color.white.opacity(0.08))
                    }
                }
            }
        }
        .frame(maxHeight: 220)
        .doomGlassCard(cornerRadius: 18)
    }

    // MARK: - Floating Right Map Actions

    private var floatingMapActions: some View {
        VStack(spacing: 8) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                newFavoriteName = selectedPlaceLabel
                showSaveFavoriteAlert = true
            } label: {
                Image(systemName: "star.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DoomTheme.amber)
                    .frame(width: 42, height: 42)
                    .doomGlassCard(cornerRadius: 13)
            }
            .accessibilityLabel(l10n.tr("action.save_favorite"))

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                mapRecenterToken = UUID()
            } label: {
                Image(systemName: "scope")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(DoomTheme.lime)
                    .frame(width: 42, height: 42)
                    .doomGlassCard(cornerRadius: 13)
            }
            .accessibilityLabel(l10n.tr("action.recenter"))
        }
    }

    // MARK: - Bottom Draggable Control Card

    private var bottomControlCard: some View {
        VStack(spacing: 12) {
            VStack(spacing: 8) {
                Capsule()
                    .fill(Color.white.opacity(0.25))
                    .frame(width: 40, height: 4)
                    .padding(.top, 2)

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selectedPlaceLabel)
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(DoomTheme.textPrimary)
                            .lineLimit(1)
                        Text(formattedCoordinates(targetCoordinate))
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(DoomTheme.lime)
                    }

                    Spacer()

                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            cycleOperationMode()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: settings.operationMode.symbolName)
                                .font(.system(size: 11, weight: .bold))
                            Text(shortModeLabel)
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(DoomTheme.obsidian)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(DoomTheme.lime, in: Capsule())
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                    isCardExpanded.toggle()
                }
            }

            if isCardExpanded {
                countryCarousel
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            primaryToggleButton
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .doomGlassCard(
            cornerRadius: 24,
            borderColor: isSessionActive ? DoomTheme.borderActive : DoomTheme.borderSubtle,
            lineWidth: isSessionActive ? 1.4 : 1
        )
        .offset(y: max(-16, min(36, dragTranslation * 0.25)))
        .gesture(
            DragGesture(minimumDistance: 12)
                .updating($dragTranslation) { value, state, _ in
                    state = value.translation.height
                }
                .onEnded { value in
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                        if value.translation.height > 40 {
                            isCardExpanded = false
                        } else if value.translation.height < -30 {
                            isCardExpanded = true
                        }
                    }
                }
        )
    }

    private var shortModeLabel: String {
        switch settings.operationMode {
        case .combined: return "VPN + GPS"
        case .gpsOnly: return "GPS"
        case .vpnOnly: return "VPN"
        }
    }

    // MARK: - Country Carousel

    private var countryCarousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                ForEach(CountryPreset.presets) { country in
                    let isSelected = country.id == selectedCountry.id
                    let hasWG = favoritesStore.hasConfig(for: country.id)

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        selectCountry(country)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(country.flag)
                                    .font(.system(size: 19))
                                Spacer()
                                Circle()
                                    .fill(hasWG ? DoomTheme.lime : Color.white.opacity(0.18))
                                    .frame(width: 7, height: 7)
                                    .shadow(color: hasWG ? DoomTheme.lime.opacity(0.7) : .clear, radius: 3)
                            }

                            Text(country.city(isArabic: l10n.isArabic))
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(DoomTheme.textPrimary)
                                .lineLimit(1)

                            Text(hasWG ? l10n.tr("countries.wg_ready") : l10n.tr("countries.gps_only"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(hasWG ? DoomTheme.lime : DoomTheme.textSecondary)
                        }
                        .padding(10)
                        .frame(width: 98, alignment: .leading)
                        .background {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(isSelected ? DoomTheme.lime.opacity(0.14) : DoomTheme.elevatedSlate.opacity(0.75))
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(
                                    isSelected ? DoomTheme.lime : Color.white.opacity(0.08),
                                    lineWidth: isSelected ? 1.5 : 1
                                )
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 1)
        }
    }

    // MARK: - Primary Glowing Toggle Button

    private var primaryToggleButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            Task { await handlePrimaryToggle() }
        } label: {
            HStack(spacing: 10) {
                if isPrimaryBusy || locationSpoofer.isBusy || vpnManager.isTransitioning {
                    ProgressView()
                        .tint(isSessionActive ? .white : DoomTheme.obsidian)
                } else {
                    Image(systemName: isSessionActive ? "stop.circle.fill" : "bolt.fill")
                        .font(.system(size: 17, weight: .bold))
                }

                Text(primaryButtonTitle)
                    .font(.system(size: 15.5, weight: .heavy))
            }
            .foregroundStyle(isSessionActive ? Color.white : DoomTheme.obsidian)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isSessionActive ? DoomTheme.stopButtonGradient : DoomTheme.limeButtonGradient)
            }
            .shadow(
                color: (isSessionActive ? DoomTheme.coral : DoomTheme.lime).opacity(0.42),
                radius: 14,
                x: 0,
                y: 5
            )
        }
        .disabled(isPrimaryBusy)
        .scaleEffect(isPrimaryBusy ? 0.98 : 1.0)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: isSessionActive)
    }

    private var primaryButtonTitle: String {
        if isPrimaryBusy {
            return l10n.tr("action.connecting")
        }
        if isSessionActive {
            return l10n.tr("action.stop_restore")
        }
        switch settings.operationMode {
        case .combined: return l10n.tr("action.start_combined")
        case .gpsOnly: return l10n.tr("action.start_gps")
        case .vpnOnly: return l10n.tr("action.start_vpn")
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
        selectedPlaceLabel = "\(country.flag) \(country.city(isArabic: l10n.isArabic)), \(country.name(isArabic: l10n.isArabic))"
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
        isSearchFocused = false
        showSearchDropdown = false

        let location = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        CLGeocoder().reverseGeocodeLocation(location) { placemarks, _ in
            guard let place = placemarks?.first else { return }
            let parts = [place.locality, place.country].compactMap { $0 }
            if !parts.isEmpty {
                DispatchQueue.main.async {
                    selectedPlaceLabel = parts.joined(separator: ", ")
                }
            }
        }
    }

    private func cycleOperationMode() {
        let all = OperationMode.allCases
        guard let idx = all.firstIndex(of: settings.operationMode) else { return }
        settings.operationMode = all[(idx + 1) % all.count]
    }

    private func handlePrimaryToggle() async {
        isPrimaryBusy = true
        defer { isPrimaryBusy = false }

        if isSessionActive {
            if vpnManager.isActiveOrConnecting {
                vpnManager.disconnect()
            }
            if locationSpoofer.isSpoofing {
                do {
                    try await locationSpoofer.clearLocation()
                } catch {
                    alertMessage = error.localizedDescription
                }
            }
            return
        }

        switch settings.operationMode {
        case .gpsOnly:
            await startGPSOnly()
        case .vpnOnly:
            await startVPNOnly()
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
                try await locationSpoofer.setLocation(
                    lat: targetCoordinate.latitude,
                    lon: targetCoordinate.longitude
                )
                try await vpnManager.connect(
                    configText: wgConfig,
                    country: selectedCountry,
                    excludeLocalLoopback: settings.excludeLocalLoopback,
                    customDeviceIP: locationSpoofer.targetDeviceIP
                )
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }

    private func startGPSOnly() async {
        guard locationSpoofer.hasPairingFile else {
            alertMessage = l10n.tr("error.no_pairing")
            return
        }
        do {
            try await locationSpoofer.setLocation(
                lat: targetCoordinate.latitude,
                lon: targetCoordinate.longitude
            )
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func startVPNOnly() async {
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
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func handlePairingImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                try locationSpoofer.importPairingFile(from: url)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                alertMessage = error.localizedDescription
            }
        case .failure(let error):
            alertMessage = error.localizedDescription
        }
    }

    private func performSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        isSearching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query

        let search = MKLocalSearch(request: request)
        search.start { response, _ in
            DispatchQueue.main.async {
                self.isSearching = false
                self.searchResults = response?.mapItems ?? []
                withAnimation(.easeOut(duration: 0.2)) {
                    self.showSearchDropdown = !self.searchResults.isEmpty
                }
            }
        }
    }

    private func selectSearchResult(_ item: MKMapItem) {
        let coord = item.placemark.coordinate
        targetCoordinate = coord
        selectedPlaceLabel = item.name ?? formatPlacemark(item.placemark) ?? formattedCoordinates(coord)
        searchText = selectedPlaceLabel
        showSearchDropdown = false
        isSearchFocused = false
        mapRecenterToken = UUID()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func formatPlacemark(_ placemark: MKPlacemark) -> String? {
        [placemark.locality, placemark.administrativeArea, placemark.country]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    private func formattedCoordinates(_ coord: CLLocationCoordinate2D) -> String {
        String(format: "%.5f°, %.5f°", coord.latitude, coord.longitude)
    }
}

// MARK: - Tab 2: Dedicated Favorites Tab (with Manual Coordinates Entry)

private struct FavoritesTabView: View {
    @EnvironmentObject private var l10n: LocalizationController
    @EnvironmentObject private var favoritesStore: FavoritesStore

    let currentCoordinate: CLLocationCoordinate2D
    let currentPlaceLabel: String
    let currentCountryCode: String
    let onSelect: (FavoriteLocation) -> Void

    @State private var showAddManualSheet = false
    @State private var manualName = ""
    @State private var manualLat = ""
    @State private var manualLon = ""

    var body: some View {
        NavigationStack {
            ZStack {
                DoomTheme.obsidian.ignoresSafeArea()

                VStack(spacing: 14) {
                    // Quick Save Current Map Pin Banner
                    Button {
                        favoritesStore.addFavorite(
                            name: currentPlaceLabel,
                            subtitle: String(format: "%.5f°, %.5f°", currentCoordinate.latitude, currentCoordinate.longitude),
                            coordinate: currentCoordinate,
                            countryCode: currentCountryCode
                        )
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(DoomTheme.obsidian)
                                .frame(width: 38, height: 38)
                                .background(DoomTheme.lime, in: RoundedRectangle(cornerRadius: 12))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(l10n.tr("action.save_favorite"))
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(DoomTheme.textPrimary)
                                Text(currentPlaceLabel)
                                    .font(.system(size: 12))
                                    .foregroundStyle(DoomTheme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(DoomTheme.lime)
                        }
                        .padding(14)
                        .doomGlassCard(cornerRadius: 18, borderColor: DoomTheme.lime.opacity(0.35))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    if favoritesStore.favorites.isEmpty {
                        Spacer()
                        VStack(spacing: 14) {
                            Image(systemName: "star.slash.fill")
                                .font(.system(size: 46))
                                .foregroundStyle(DoomTheme.lime.opacity(0.7))

                            Text(l10n.tr("favorites.empty_title"))
                                .font(.title3.bold())
                                .foregroundStyle(DoomTheme.textPrimary)

                            Text(l10n.tr("favorites.empty_subtitle"))
                                .font(.subheadline)
                                .foregroundStyle(DoomTheme.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                        }
                        Spacer()
                    } else {
                        List {
                            ForEach(favoritesStore.favorites) { fav in
                                Button {
                                    onSelect(fav)
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "mappin.circle.fill")
                                            .font(.system(size: 20, weight: .semibold))
                                            .foregroundStyle(DoomTheme.lime)
                                            .frame(width: 38, height: 38)
                                            .background(DoomTheme.lime.opacity(0.14), in: RoundedRectangle(cornerRadius: 11))

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(fav.name)
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundStyle(DoomTheme.textPrimary)

                                            Text(String(format: "%.5f°, %.5f°", fav.latitude, fav.longitude))
                                                .font(.system(size: 12, design: .monospaced))
                                                .foregroundStyle(DoomTheme.textSecondary)
                                        }

                                        Spacer()

                                        Text(l10n.tr("favorites.jump_to"))
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(DoomTheme.obsidian)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(DoomTheme.lime, in: Capsule())
                                    }
                                    .padding(.vertical, 4)
                                }
                                .listRowBackground(DoomTheme.deepSlate)
                            }
                            .onDelete(perform: favoritesStore.removeFavorites)
                        }
                        .scrollContentBackground(.hidden)
                    }
                }
            }
            .navigationTitle(l10n.tr("favorites.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        manualName = ""
                        manualLat = String(format: "%.5f", currentCoordinate.latitude)
                        manualLon = String(format: "%.5f", currentCoordinate.longitude)
                        showAddManualSheet = true
                    } label: {
                        Label(l10n.tr("favorites.add_manual"), systemImage: "plus")
                            .foregroundStyle(DoomTheme.lime)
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
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .background(DoomTheme.obsidian)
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
                                        countryCode: currentCountryCode
                                    )
                                    showAddManualSheet = false
                                }
                            }
                            .foregroundStyle(DoomTheme.lime)
                        }
                    }
                }
                .preferredColorScheme(.dark)
            }
        }
    }
}

// MARK: - Interactive Dark MKMapView (iOS 16+ & iOS 17+ Compatible)

struct InteractiveDarkMapView: UIViewRepresentable {
    @Binding var selectedCoordinate: CLLocationCoordinate2D
    let isSpoofingActive: Bool
    let recenterToken: UUID
    let onTapCoordinate: (CLLocationCoordinate2D) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.overrideUserInterfaceStyle = .dark
        mapView.showsCompass = false
        mapView.showsScale = false
        mapView.pointOfInterestFilter = .excludingAll

        let config = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
        config.showsTraffic = false
        mapView.preferredConfiguration = config

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleMapTap(_:)))
        mapView.addGestureRecognizer(tap)

        let annotation = MKPointAnnotation()
        annotation.coordinate = selectedCoordinate
        mapView.addAnnotation(annotation)
        context.coordinator.pinAnnotation = annotation

        let region = MKCoordinateRegion(
            center: selectedCoordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
        )
        mapView.setRegion(region, animated: false)
        context.coordinator.lastRecenterToken = recenterToken
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.parent = self

        if let pin = context.coordinator.pinAnnotation {
            let deltaLat = abs(pin.coordinate.latitude - selectedCoordinate.latitude)
            let deltaLon = abs(pin.coordinate.longitude - selectedCoordinate.longitude)
            if deltaLat > 0.000001 || deltaLon > 0.000001 {
                UIView.animate(withDuration: 0.25) {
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
                span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
            )
            mapView.setRegion(region, animated: true)
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: InteractiveDarkMapView
        var pinAnnotation: MKPointAnnotation?
        var lastRecenterToken: UUID?

        init(_ parent: InteractiveDarkMapView) {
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

/// Custom Locanger-style glowing lime radar pin annotation.
final class PulsingPinAnnotationView: MKAnnotationView {
    private let pulseLayer = CAShapeLayer()
    private let coreView = UIView()
    private let innerDot = UIView()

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
        let limeUI = UIColor(red: 0.639, green: 0.902, blue: 0.208, alpha: 1.0)

        let ringRect = bounds.insetBy(dx: 8, dy: 8)
        pulseLayer.path = UIBezierPath(ovalIn: ringRect).cgPath
        pulseLayer.fillColor = limeUI.withAlphaComponent(0.28).cgColor
        pulseLayer.strokeColor = limeUI.withAlphaComponent(0.85).cgColor
        pulseLayer.lineWidth = 1.5
        pulseLayer.frame = bounds
        layer.addSublayer(pulseLayer)

        coreView.frame = CGRect(x: 17, y: 17, width: 22, height: 22)
        coreView.backgroundColor = limeUI
        coreView.layer.cornerRadius = 11
        coreView.layer.borderColor = UIColor(red: 0.043, green: 0.059, blue: 0.090, alpha: 1.0).cgColor
        coreView.layer.borderWidth = 3
        coreView.layer.shadowColor = limeUI.cgColor
        coreView.layer.shadowRadius = 10
        coreView.layer.shadowOpacity = 0.85
        coreView.layer.shadowOffset = .zero
        addSubview(coreView)

        innerDot.frame = CGRect(x: 24, y: 24, width: 8, height: 8)
        innerDot.backgroundColor = UIColor(red: 0.043, green: 0.059, blue: 0.090, alpha: 1.0)
        innerDot.layer.cornerRadius = 4
        addSubview(innerDot)

        startPulseAnimation(duration: 2.0)
    }

    func setActive(_ active: Bool) {
        let limeUI = UIColor(red: 0.639, green: 0.902, blue: 0.208, alpha: 1.0)
        let cyanUI = UIColor(red: 0.220, green: 0.741, blue: 0.973, alpha: 1.0)
        let color = active ? limeUI : cyanUI

        pulseLayer.fillColor = color.withAlphaComponent(active ? 0.34 : 0.22).cgColor
        pulseLayer.strokeColor = color.withAlphaComponent(0.9).cgColor
        coreView.backgroundColor = color
        coreView.layer.shadowColor = color.cgColor
        startPulseAnimation(duration: active ? 1.35 : 2.2)
    }

    private func startPulseAnimation(duration: CFTimeInterval) {
        pulseLayer.removeAllAnimations()

        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.55
        scale.toValue = 1.45

        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = 0.95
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
