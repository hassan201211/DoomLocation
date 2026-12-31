import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Locanger PRO-inspired Settings View (Pairing, Anti-Ban GPS Accuracy, Altitude, Motion, WireGuard, Theme & Language).
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var l10n: LocalizationController
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var favoritesStore: FavoritesStore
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
                        pairingSection
                        gpsProAccuracySection
                        motionSimulationSection
                        operationAndWireGuardSection
                        appearanceAndLanguageSection
                    }
                    .padding(16)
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

    // MARK: - PRO Banner Card (Locanger Style)

    private var proBannerCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(DoomTheme.limeButtonGradient)
                    .frame(width: 56, height: 56)
                    .shadow(color: DoomTheme.lime.opacity(0.45), radius: 10, x: 0, y: 4)

                Image(systemName: "location.north.circle.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(DoomTheme.obsidian)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text("DoomGPS")
                        .font(.system(size: 20, weight: .black))
                        .foregroundStyle(DoomTheme.primaryText(colorScheme))

                    Text("PRO")
                        .font(.system(size: 11, weight: .black))
                        .foregroundStyle(DoomTheme.obsidian)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(DoomTheme.lime, in: Capsule())
                }

                Text(l10n.tr("app.pro_subtitle"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(DoomTheme.secondaryText(colorScheme))

                Text("v1.4.0 • iOS 16–26")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(DoomTheme.secondaryText(colorScheme).opacity(0.8))
            }

            Spacer()
        }
        .padding(16)
        .background(DoomTheme.cardBackground(colorScheme), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(DoomTheme.lime.opacity(0.32), lineWidth: 1)
        }
    }

    // MARK: - Developer & App Store Section (@doom_plass)

    private var developerAndStoreSection: some View {
        sectionContainer(title: l10n.tr("settings.section.developer"), icon: "star.circle.fill") {
            VStack(spacing: 0) {
                // Developer Row: Doom (@doom_plass)
                Button {
                    openTelegramDeveloper()
                } label: {
                    HStack(spacing: 13) {
                        Image("DoomDevAvatar")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 48, height: 48)
                            .clipShape(Circle())
                            .overlay {
                                Circle().strokeBorder(DoomTheme.lime.opacity(0.65), lineWidth: 1.5)
                            }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(l10n.tr("settings.dev.name"))
                                .font(.system(size: 15.5, weight: .heavy))
                                .foregroundStyle(DoomTheme.primaryText(colorScheme))

                            HStack(spacing: 5) {
                                Image(systemName: "paperplane.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(DoomTheme.cyan)
                                Text("@doom_plass")
                                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(DoomTheme.cyan)
                            }
                        }

                        Spacer()

                        Image(systemName: l10n.isArabic ? "chevron.left" : "chevron.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                    }
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)

                Divider().opacity(0.2).padding(.vertical, 8)

                // Store Row: Doom Plus Store (AppStar style icon -> @doom_plass)
                Button {
                    openTelegramDeveloper()
                } label: {
                    HStack(spacing: 13) {
                        Image("DoomStoreIcon")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(DoomTheme.lime.opacity(0.55), lineWidth: 1.2)
                            }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(l10n.tr("settings.store.title"))
                                .font(.system(size: 15.5, weight: .heavy))
                                .foregroundStyle(DoomTheme.primaryText(colorScheme))

                            Text(l10n.tr("settings.store.subtitle"))
                                .font(.system(size: 12))
                                .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                        }

                        Spacer()

                        Image(systemName: "arrow.up.right.square.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(DoomTheme.lime)
                    }
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
        }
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

    // MARK: - Section 1: Pairing & Tunnel

    private var pairingSection: some View {
        sectionContainer(title: l10n.tr("settings.section.pairing"), icon: "antenna.radiowaves.left.and.right") {
            VStack(spacing: 12) {
                // Status row
                HStack(spacing: 12) {
                    Image(systemName: locationSpoofer.hasPairingFile ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(locationSpoofer.hasPairingFile ? DoomTheme.lime : DoomTheme.amber)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(locationSpoofer.hasPairingFile
                             ? l10n.tr("settings.pairing.ready")
                             : l10n.tr("settings.pairing.missing"))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(DoomTheme.primaryText(colorScheme))

                        if let name = locationSpoofer.pairingFileName {
                            Text("\(name) • \(ByteCountFormatter.string(fromByteCount: locationSpoofer.pairingFileSizeBytes, countStyle: .file))")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                        }
                    }
                    Spacer()
                }

                // Launch Setup Wizard button
                Button {
                    onOpenOnboarding()
                } label: {
                    HStack {
                        Label(l10n.tr("settings.pairing.open_wizard"), systemImage: "sparkles")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(DoomTheme.primaryText(colorScheme))
                        Spacer()
                        Image(systemName: l10n.isArabic ? "chevron.left" : "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                    }
                    .padding(12)
                    .background(DoomTheme.elevatedBackground(colorScheme), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.plain)

                HStack(spacing: 10) {
                    Button {
                        showPairingImporter = true
                    } label: {
                        Label(l10n.tr("settings.pairing.replace"), systemImage: "folder.badge.plus")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(DoomTheme.obsidian)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(DoomTheme.lime, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if locationSpoofer.hasPairingFile {
                        Button(role: .destructive) {
                            locationSpoofer.deletePairingFile()
                        } label: {
                            Image(systemName: "trash.fill")
                                .foregroundStyle(DoomTheme.coral)
                                .frame(width: 44, height: 40)
                                .background(DoomTheme.coral.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }

                Button {
                    let found = locationSpoofer.scanDocumentsFolderForPairingFile()
                    infoMessage = found
                        ? l10n.tr("settings.pairing.scan_found")
                        : l10n.tr("settings.pairing.scan_none")
                } label: {
                    Label(l10n.tr("action.scan_files"), systemImage: "arrow.triangle.2.circlepath.doc.on.clipboard")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(DoomTheme.cyan)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(DoomTheme.cyan.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Divider().opacity(0.2)

                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.tr("settings.pairing.device_ip"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(DoomTheme.primaryText(colorScheme))

                    HStack(spacing: 6) {
                        TextField("10.7.0.1", text: $locationSpoofer.targetDeviceIP)
                            .font(.system(size: 13.5, design: .monospaced))
                            .keyboardType(.numbersAndPunctuation)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .background(DoomTheme.elevatedBackground(colorScheme), in: RoundedRectangle(cornerRadius: 10))

                        Button("10.7.0.1") { locationSpoofer.targetDeviceIP = "10.7.0.1" }
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                            .background(DoomTheme.lime.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(DoomTheme.limeDeep)

                        Button("127.0.0.1") { locationSpoofer.targetDeviceIP = "127.0.0.1" }
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                            .background(DoomTheme.cyan.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(DoomTheme.cyan)
                    }

                    Text(l10n.tr("settings.pairing.device_ip_hint"))
                        .font(.system(size: 11))
                        .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                }
            }
        }
    }

    // MARK: - Section 2: GPS Accuracy, Altitude & Anti-Ban (Locanger Video 2 Exact Controls)

    private var gpsProAccuracySection: some View {
        sectionContainer(title: l10n.tr("settings.section.gps_pro"), icon: "waveform.path.ecg") {
            VStack(spacing: 16) {
                // Smart Random Drift (Anti-Ban)
                Toggle(isOn: $settings.smartRandomDrift) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(l10n.tr("settings.drift.title"))
                                .font(.system(size: 14.5, weight: .bold))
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

                Divider().opacity(0.2)

                // Altitude Simulation Slider
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(l10n.tr("settings.altitude.title"))
                            .font(.system(size: 14, weight: .bold))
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

                Divider().opacity(0.2)

                // GPS Accuracy Slider
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(l10n.tr("settings.accuracy.title"))
                            .font(.system(size: 14, weight: .bold))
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
    }

    // MARK: - Section 3: Motion Simulation

    private var motionSimulationSection: some View {
        sectionContainer(title: l10n.tr("settings.section.motion"), icon: "figure.walk.motion") {
            VStack(spacing: 12) {
                Toggle(isOn: $settings.naturalAcceleration) {
                    Text(l10n.tr("settings.motion.accel"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DoomTheme.primaryText(colorScheme))
                }
                .tint(DoomTheme.lime)

                Divider().opacity(0.2)

                Toggle(isOn: $settings.trafficLightStops) {
                    Text(l10n.tr("settings.motion.stops"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DoomTheme.primaryText(colorScheme))
                }
                .tint(DoomTheme.lime)
            }
        }
    }

    // MARK: - Section 4: Operation Mode & WireGuard VPN

    private var operationAndWireGuardSection: some View {
        sectionContainer(title: l10n.tr("settings.section.wireguard"), icon: "shield.lefthalf.filled") {
            VStack(spacing: 12) {
                Picker("", selection: $settings.operationMode) {
                    Text(l10n.tr("settings.mode.gps_only")).tag(OperationMode.gpsOnly)
                    Text(l10n.tr("settings.mode.combined")).tag(OperationMode.combined)
                    Text(l10n.tr("settings.mode.vpn_only")).tag(OperationMode.vpnOnly)
                }
                .pickerStyle(.segmented)

                Toggle(isOn: $settings.excludeLocalLoopback) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.tr("settings.routing.exclude_local"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(DoomTheme.primaryText(colorScheme))
                        Text(l10n.tr("settings.routing.exclude_local_desc"))
                            .font(.system(size: 11))
                            .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                    }
                }
                .tint(DoomTheme.lime)

                Button {
                    onOpenWireGuard()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l10n.tr("settings.wireguard.manage_all"))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(DoomTheme.primaryText(colorScheme))
                            Text(l10n.tr("settings.wireguard.configured_count",
                                         favoritesStore.configuredCountryCount,
                                         CountryPreset.presets.count))
                                .font(.system(size: 11.5))
                                .foregroundStyle(DoomTheme.secondaryText(colorScheme))
                        }
                        Spacer()
                        Image(systemName: l10n.isArabic ? "chevron.left" : "chevron.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DoomTheme.lime)
                    }
                    .padding(12)
                    .background(DoomTheme.elevatedBackground(colorScheme), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Section 5: Theme (Dark / Light / Auto) & Language

    private var appearanceAndLanguageSection: some View {
        sectionContainer(title: l10n.tr("settings.section.appearance"), icon: "paintbrush.fill") {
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
            }
        }
    }

    // MARK: - Helpers

    private func sectionContainer<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DoomTheme.lime)
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DoomTheme.secondaryText(colorScheme))
            }

            content()
        }
        .padding(16)
        .background(DoomTheme.cardBackground(colorScheme), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.45), lineWidth: 1)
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
