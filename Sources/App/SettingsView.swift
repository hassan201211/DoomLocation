import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Ultra-clean Apple/Locanger PRO Settings View — refined compact rows, Doom Developer & Store (@doom_plass),
/// Remote Pairing, Anti-Ban GPS Accuracy, Altitude, Motion Simulation, and Appearance.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var l10n: LocalizationController
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var favoritesStore: FavoritesStore
    @EnvironmentObject private var vpnManager: VPNManager
    @EnvironmentObject private var locationSpoofer: LocationSpoofer

    @Binding var selectedCountry: CountryPreset
    var isEmbeddedInTab: Bool = false
    let onOpenWireGuard: () -> Void
    let onOpenOnboarding: () -> Void

    @State private var showPairingImporter = false
    @State private var infoMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                DoomTheme.pageBackground(colorScheme).ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        proBannerCard
                        developerAndStoreSection
                        pairingAndTunnelSection
                        gpsProAccuracySection
                        motionSimulationSection
                        appearanceAndLanguageSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 20)
                }
            }
            .navigationTitle(l10n.tr("settings.title"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if !isEmbeddedInTab {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(l10n.tr("common.done")) { dismiss() }
                            .foregroundStyle(DoomTheme.lime)
                    }
                }
            }
            .fileImporter(
                isPresented: $showPairingImporter,
                allowedContentTypes: [.data, .propertyList, .xml, .item],
                allowsMultipleSelection: false
            ) { result in
                handlePairingImport(result)
            }
            .alert(l10n.tr("app.name"), isPresented: Binding(
                get: { infoMessage != nil },
                set: { if !$0 { infoMessage = nil } }
            )) {
                Button(l10n.tr("common.ok"), role: .cancel) { infoMessage = nil }
            } message: {
                Text(infoMessage ?? "")
            }
        }
    }

    // MARK: - 1. PRO DoomGPS Banner Card

    private var proBannerCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(DoomTheme.limeButtonGradient)
                    .frame(width: 54, height: 54)
                    .shadow(color: DoomTheme.lime.opacity(0.42), radius: 10, x: 0, y: 4)

                Image(systemName: "location.north.circle.fill")
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(DoomTheme.obsidian)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text("DoomGPS")
                        .font(.system(size: 20, weight: .black))
                        .foregroundStyle(DoomTheme.primaryText(colorScheme))

                    Text("PRO")
                        .font(.system(size: 10.5, weight: .black))
                        .foregroundStyle(DoomTheme.obsidian)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(DoomTheme.lime, in: Capsule())
                }

                Text(l10n.tr("app.pro_subtitle"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(DoomTheme.secondaryText(colorScheme))

                Text("v1.7.0 • Build 8")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DoomTheme.secondaryText(colorScheme).opacity(0.75))
            }

            Spacer()
        }
        .padding(16)
        .background(DoomTheme.cardBackground(colorScheme), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: - 2. Developer & Store Section (@doom_plass)

    private var developerAndStoreSection: some View {
        cleanGroupedCard(title: l10n.tr("settings.section.developer")) {
            Button { openTelegramDeveloper() } label: {
                HStack(spacing: 13) {
                    Image("DoomDevAvatar")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(Circle())
                        .overlay {
                            Circle().strokeBorder(DoomTheme.lime.opacity(0.65), lineWidth: 1.4)
                        }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.tr("settings.dev.name"))
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(DoomTheme.primaryText(colorScheme))

                        Text("@doom_plass")
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                    }

                    Spacer()

                    Image(systemName: l10n.isArabic ? "chevron.left" : "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)

            Divider().opacity(0.18).padding(.vertical, 6)

            Button { openTelegramDeveloper() } label: {
                HStack(spacing: 13) {
                    Image("DoomStoreIcon")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.tr("settings.store.title"))
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(DoomTheme.primaryText(colorScheme))

                        Text(l10n.tr("settings.store.subtitle"))
                            .font(.system(size: 12))
                            .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                    }

                    Spacer()

                    Image(systemName: "arrow.up.right.square.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(DoomTheme.lime)
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 3. Compact Pairing & Tunnel Section (Exact Locanger Clean List)

    private var pairingAndTunnelSection: some View {
        cleanGroupedCard(title: l10n.tr("settings.section.pairing")) {
            // Live Pairing Status Row
            HStack(spacing: 12) {
                Image(systemName: locationSpoofer.hasPairingFile ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(locationSpoofer.hasPairingFile ? DoomTheme.lime : DoomTheme.amber)
                    .frame(width: 30)

                VStack(alignment: .leading, spacing: 2) {
                    Text(locationSpoofer.hasPairingFile
                         ? l10n.tr("settings.pairing.ready")
                         : l10n.tr("settings.pairing.missing"))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(DoomTheme.primaryText(colorScheme))

                    Text(locationSpoofer.pairingFileName ?? l10n.tr("settings.pairing.tap_to_pair"))
                        .font(.system(size: 12))
                        .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                }
                Spacer()
            }
            .padding(.vertical, 6)

            Divider().opacity(0.18).padding(.vertical, 5)

            // Remote Pairing (6-Digit Code Wizard)
            settingsActionRow(
                icon: "arrow.triangle.2.circlepath",
                iconColor: DoomTheme.lime,
                title: l10n.tr("settings.pairing.open_wizard")
            ) {
                onOpenOnboarding()
            }

            Divider().opacity(0.18).padding(.vertical, 5)

            // Import existing pairing file (compact row)
            settingsActionRow(
                icon: "doc.badge.plus",
                iconColor: DoomTheme.cyan,
                title: l10n.tr("settings.pairing.replace")
            ) {
                showPairingImporter = true
            }

            Divider().opacity(0.18).padding(.vertical, 5)

            // Internal VPN Tunnel toggle (starts Local Loopback 10.7.0.1 or WireGuard)
            Toggle(isOn: Binding(
                get: { vpnManager.isActiveOrConnecting },
                set: { enabled in
                    Task {
                        if enabled {
                            if let wg = favoritesStore.config(for: selectedCountry.id) {
                                try? await vpnManager.connect(
                                    configText: wg,
                                    country: selectedCountry,
                                    excludeLocalLoopback: settings.excludeLocalLoopback,
                                    customDeviceIP: locationSpoofer.targetDeviceIP
                                )
                            } else {
                                try? await vpnManager.connectLocalLoopback()
                            }
                        } else {
                            vpnManager.disconnect()
                        }
                    }
                }
            )) {
                HStack(spacing: 12) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(DoomTheme.lime)
                        .frame(width: 30)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.tr("settings.tunnel.toggle_title"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(DoomTheme.primaryText(colorScheme))

                        Text(vpnManager.isConnected
                             ? "\(l10n.tr("status.vpn_connected")) (\(vpnManager.activeEndpointHost ?? "10.7.0.1"))"
                             : l10n.tr("settings.wireguard.configured_count", favoritesStore.configuredCountryCount, CountryPreset.presets.count))
                            .font(.system(size: 11.5))
                            .foregroundStyle(vpnManager.isConnected ? DoomTheme.lime : DoomTheme.secondaryText(colorScheme))
                    }
                }
            }
            .tint(DoomTheme.lime)
            .padding(.vertical, 4)

            Divider().opacity(0.18).padding(.vertical, 5)

            // Manage WireGuard configs sheet
            settingsActionRow(
                icon: "network",
                iconColor: DoomTheme.lime,
                title: l10n.tr("settings.wireguard.manage_all")
            ) {
                onOpenWireGuard()
            }
        }
    }

    // MARK: - 4. GPS Accuracy, Altitude & Anti-Ban

    private var gpsProAccuracySection: some View {
        cleanGroupedCard(title: l10n.tr("settings.section.gps_pro")) {
            Toggle(isOn: $settings.smartRandomDrift) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(l10n.tr("settings.drift.title"))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(DoomTheme.primaryText(colorScheme))
                        Text("Anti-Ban")
                            .font(.system(size: 10, weight: .black))
                            .foregroundStyle(DoomTheme.obsidian)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(DoomTheme.amber, in: Capsule())
                    }
                    Text(l10n.tr("settings.drift.subtitle"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                }
            }
            .tint(DoomTheme.lime)
            .padding(.vertical, 4)

            Divider().opacity(0.18).padding(.vertical, 8)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(l10n.tr("settings.altitude.title"))
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(DoomTheme.primaryText(colorScheme))
                    Spacer()
                    Text("\(Int(settings.simulatedAltitude))m")
                        .font(.system(size: 14, weight: .heavy, design: .monospaced))
                        .foregroundStyle(DoomTheme.lime)
                }
                Text(l10n.tr("settings.altitude.subtitle"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                Slider(value: $settings.simulatedAltitude, in: 0...500, step: 5)
                    .tint(DoomTheme.lime)
            }

            Divider().opacity(0.18).padding(.vertical, 8)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(l10n.tr("settings.accuracy.title"))
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(DoomTheme.primaryText(colorScheme))
                    if settings.gpsAccuracyMeters <= 25 {
                        Text(l10n.tr("settings.accuracy.optimal"))
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(DoomTheme.lime)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(DoomTheme.lime.opacity(0.16), in: Capsule())
                    }
                    Spacer()
                    Text("±\(Int(settings.gpsAccuracyMeters))m")
                        .font(.system(size: 14, weight: .heavy, design: .monospaced))
                        .foregroundStyle(DoomTheme.lime)
                }
                Slider(value: $settings.gpsAccuracyMeters, in: 3...50, step: 1)
                    .tint(DoomTheme.lime)
                Text(l10n.tr("settings.accuracy.subtitle"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(DoomTheme.secondaryText(colorScheme))
            }
        }
    }

    // MARK: - 5. Motion Simulation

    private var motionSimulationSection: some View {
        cleanGroupedCard(title: l10n.tr("settings.section.motion")) {
            HStack {
                Text(l10n.tr("settings.motion.default_speed"))
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(DoomTheme.primaryText(colorScheme))
                Spacer()
                Menu {
                    ForEach(MovementMode.allCases) { mode in
                        Button {
                            settings.movementMode = mode
                        } label: {
                            Label(l10n.tr(mode.titleKey), systemImage: mode.icon)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: settings.movementMode.icon)
                        Text(l10n.tr(settings.movementMode.titleKey))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10))
                    }
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(DoomTheme.lime)
                }
            }
            .padding(.vertical, 4)

            Divider().opacity(0.18).padding(.vertical, 6)

            Toggle(isOn: $settings.naturalAcceleration) {
                Text(l10n.tr("settings.motion.accel"))
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(DoomTheme.primaryText(colorScheme))
            }
            .tint(DoomTheme.lime)
            .padding(.vertical, 2)

            Divider().opacity(0.18).padding(.vertical, 6)

            Toggle(isOn: $settings.trafficLightStops) {
                Text(l10n.tr("settings.motion.stops"))
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(DoomTheme.primaryText(colorScheme))
            }
            .tint(DoomTheme.lime)
            .padding(.vertical, 2)
        }
    }

    // MARK: - 6. Theme & Language

    private var appearanceAndLanguageSection: some View {
        cleanGroupedCard(title: l10n.tr("settings.section.appearance")) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.tr("settings.theme.title"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DoomTheme.secondaryText(colorScheme))

                    Picker("", selection: $settings.appearance) {
                        Text(l10n.tr("settings.theme.dark")).tag(AppAppearance.dark)
                        Text(l10n.tr("settings.theme.light")).tag(AppAppearance.light)
                        Text(l10n.tr("settings.theme.system")).tag(AppAppearance.system)
                    }
                    .pickerStyle(.segmented)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.tr("settings.language.title"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DoomTheme.secondaryText(colorScheme))

                    Picker("", selection: $l10n.language) {
                        Text(l10n.tr("settings.language.system")).tag(AppLanguage.system)
                        Text(l10n.tr("settings.language.en")).tag(AppLanguage.english)
                        Text(l10n.tr("settings.language.ar")).tag(AppLanguage.arabic)
                    }
                    .pickerStyle(.segmented)
                }

                if locationSpoofer.hasPairingFile {
                    Divider().opacity(0.18)
                    Button(role: .destructive) {
                        locationSpoofer.deletePairingFile()
                    } label: {
                        HStack {
                            Image(systemName: "trash.fill")
                            Text(l10n.tr("settings.pairing.delete"))
                                .font(.system(size: 14, weight: .semibold))
                            Spacer()
                        }
                        .foregroundStyle(DoomTheme.coral)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Helpers

    private func cleanGroupedCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                .padding(.horizontal, 6)

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(16)
            .background(DoomTheme.cardBackground(colorScheme), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func settingsActionRow(
        icon: String,
        iconColor: Color,
        title: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(iconColor)
                    .frame(width: 30)

                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DoomTheme.primaryText(colorScheme))

                Spacer()

                Image(systemName: l10n.isArabic ? "chevron.left" : "chevron.right")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(DoomTheme.secondaryText(colorScheme).opacity(0.7))
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }

    private func openTelegramDeveloper() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if let tgURL = URL(string: "tg://resolve?domain=doom_plass"),
           UIApplication.shared.canOpenURL(tgURL) {
            UIApplication.shared.open(tgURL)
        } else if let webURL = URL(string: "https://t.me/doom_plass") {
            UIApplication.shared.open(webURL)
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
                infoMessage = error.localizedDescription
            }
        case .failure(let error):
            infoMessage = error.localizedDescription
        }
    }
}
