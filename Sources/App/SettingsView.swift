import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings view (supports both standalone sheet and embedded bottom tab).
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var l10n: LocalizationController
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var favoritesStore: FavoritesStore
    @EnvironmentObject private var locationSpoofer: LocationSpoofer

    @Binding var selectedCountry: CountryPreset
    var isEmbeddedInTab: Bool = false
    let onOpenWireGuard: () -> Void

    @State private var showPairingImporter = false
    @State private var infoMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                DoomTheme.obsidian.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        operationModeSection
                        pairingFileSection
                        wireGuardSection
                        splitTunnelRoutingSection
                        languageSection
                    }
                    .padding(16)
                }
            }
            .navigationTitle(l10n.tr("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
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
        .preferredColorScheme(.dark)
    }

    // MARK: - Section 1: Operation Mode

    private var operationModeSection: some View {
        sectionContainer(title: l10n.tr("settings.section.mode"), icon: "dial.high.fill") {
            VStack(spacing: 8) {
                ForEach(OperationMode.allCases) { mode in
                    let selected = settings.operationMode == mode
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            settings.operationMode = mode
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: mode.symbolName)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(selected ? DoomTheme.obsidian : DoomTheme.lime)
                                .frame(width: 34, height: 34)
                                .background(
                                    selected ? DoomTheme.lime : DoomTheme.lime.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )

                            Text(l10n.tr(mode.localizationKey))
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(DoomTheme.textPrimary)

                            Spacer()

                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 19))
                                .foregroundStyle(selected ? DoomTheme.lime : DoomTheme.textSecondary.opacity(0.5))
                        }
                        .padding(11)
                        .background(
                            selected ? DoomTheme.lime.opacity(0.10) : DoomTheme.elevatedSlate.opacity(0.65),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(selected ? DoomTheme.lime.opacity(0.6) : Color.white.opacity(0.06), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Section 2: Pairing File Manager + Auto-Scan

    private var pairingFileSection: some View {
        sectionContainer(title: l10n.tr("settings.section.pairing"), icon: "key.radiowaves.forward.fill") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: locationSpoofer.hasPairingFile ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(locationSpoofer.hasPairingFile ? DoomTheme.lime : DoomTheme.amber)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(locationSpoofer.hasPairingFile
                             ? l10n.tr("settings.pairing.status_loaded")
                             : l10n.tr("settings.pairing.status_missing"))
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(DoomTheme.textPrimary)

                        if let name = locationSpoofer.pairingFileName {
                            Text("\(name) • \(ByteCountFormatter.string(fromByteCount: locationSpoofer.pairingFileSizeBytes, countStyle: .file))")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(DoomTheme.textSecondary)
                        }
                    }
                    Spacer()
                }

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
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(DoomTheme.coral)
                                .frame(width: 44, height: 40)
                                .background(DoomTheme.coral.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .accessibilityLabel(l10n.tr("settings.pairing.delete"))
                    }
                }

                // Auto-scan Files app folder button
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
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(DoomTheme.cyan.opacity(0.35), lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)

                // Friendly guide explaining how to get the iPhone pairing file
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: "questionmark.circle.fill")
                            .foregroundStyle(DoomTheme.cyan)
                        Text(l10n.tr("settings.pairing.how_title"))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(DoomTheme.cyan)
                    }
                    Text(l10n.tr("settings.pairing.how_body"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(DoomTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(11)
                .background(DoomTheme.elevatedSlate.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Divider().background(Color.white.opacity(0.08))

                VStack(alignment: .leading, spacing: 6) {
                    Text(l10n.tr("settings.pairing.device_ip"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(DoomTheme.textPrimary)

                    HStack(spacing: 8) {
                        TextField("10.7.0.1", text: $locationSpoofer.targetDeviceIP)
                            .font(.system(size: 14, design: .monospaced))
                            .keyboardType(.numbersAndPunctuation)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(DoomTheme.obsidian, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
                            }

                        Button("10.7.0.1") { locationSpoofer.targetDeviceIP = "10.7.0.1" }
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 8)
                            .background(DoomTheme.elevatedSlate, in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(DoomTheme.lime)

                        Button("127.0.0.1") { locationSpoofer.targetDeviceIP = "127.0.0.1" }
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 8)
                            .background(DoomTheme.elevatedSlate, in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(DoomTheme.cyan)
                    }

                    Text(l10n.tr("settings.pairing.device_ip_hint"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(DoomTheme.textSecondary)
                }
            }
        }
    }

    // MARK: - Section 3: WireGuard Profiles

    private var wireGuardSection: some View {
        sectionContainer(title: l10n.tr("settings.section.wireguard"), icon: "network.badge.shield.half.filled") {
            VStack(spacing: 10) {
                HStack {
                    Text(l10n.tr("settings.wireguard.configured_count",
                                 favoritesStore.configuredCountryCount,
                                 CountryPreset.presets.count))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DoomTheme.textSecondary)
                    Spacer()
                }

                Button {
                    onOpenWireGuard()
                } label: {
                    HStack {
                        Label(l10n.tr("settings.wireguard.manage_all"), systemImage: "doc.text.magnifyingglass")
                            .font(.system(size: 14, weight: .bold))
                        Spacer()
                        Image(systemName: "chevron.forward")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(DoomTheme.textPrimary)
                    .padding(13)
                    .background(DoomTheme.elevatedSlate, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(DoomTheme.lime.opacity(0.35), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Section 4: iOS Single-VPN & Split-Tunneling Guidance

    private var splitTunnelRoutingSection: some View {
        sectionContainer(title: l10n.tr("settings.section.routing"), icon: "arrow.triangle.branch") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $settings.excludeLocalLoopback) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(l10n.tr("settings.routing.exclude_local"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DoomTheme.textPrimary)
                        Text(l10n.tr("settings.routing.exclude_local_desc"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(DoomTheme.textSecondary)
                    }
                }
                .tint(DoomTheme.lime)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(DoomTheme.amber)
                        Text(l10n.tr("settings.routing.guide_title"))
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(DoomTheme.amber)
                    }

                    Text(l10n.tr("settings.routing.guide_body"))
                        .font(.system(size: 12))
                        .foregroundStyle(DoomTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .background(DoomTheme.amber.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(DoomTheme.amber.opacity(0.28), lineWidth: 1)
                }
            }
        }
    }

    // MARK: - Section 5: Language & RTL

    private var languageSection: some View {
        sectionContainer(title: l10n.tr("settings.section.language"), icon: "character.bubble.fill") {
            Picker("", selection: $l10n.language) {
                Text(l10n.tr("settings.language.system")).tag(AppLanguage.system)
                Text(l10n.tr("settings.language.en")).tag(AppLanguage.english)
                Text(l10n.tr("settings.language.ar")).tag(AppLanguage.arabic)
            }
            .pickerStyle(.segmented)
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
                    .foregroundStyle(DoomTheme.textSecondary)
                    .textCase(.uppercase)
            }

            content()
        }
        .padding(16)
        .doomGlassCard(cornerRadius: 22)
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
