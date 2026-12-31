import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 3-Stage Welcome, Setup Checklist, and On-Device 6-Digit PIN Remote Pairing Wizard.
struct OnboardingView: View {
    @EnvironmentObject private var l10n: LocalizationController
    @EnvironmentObject private var locationSpoofer: LocationSpoofer
    @EnvironmentObject private var favoritesStore: FavoritesStore

    let onComplete: () -> Void
    var isPresentedAsSheet: Bool = false
    var initialStep: Int = 0

    @State private var step: Int = 0
    @State private var showPairingImporter = false
    @State private var statusBanner: String?
    @State private var copiedPIN = false

    init(
        onComplete: @escaping () -> Void,
        isPresentedAsSheet: Bool = false,
        initialStep: Int = 0
    ) {
        self.onComplete = onComplete
        self.isPresentedAsSheet = isPresentedAsSheet
        self.initialStep = initialStep
        _step = State(initialValue: initialStep)
    }

    var body: some View {
        ZStack {
            switch step {
            case 0:
                welcomeHeroStep
                    .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .leading)))
            case 1:
                setupChecklistStep
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
            default:
                threeStepPinPairingView
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .opacity))
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.85), value: step)
        .onAppear {
            locationSpoofer.requestNotificationPermission()
        }
        .onChange(of: locationSpoofer.remotePairingSucceeded) { succeeded in
            if succeeded {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onComplete()
            }
        }
        .onDisappear {
            locationSpoofer.cancelOnDeviceRemotePairing()
        }
        .fileImporter(
            isPresented: $showPairingImporter,
            allowedContentTypes: [.data, .propertyList, .xml, .item],
            allowsMultipleSelection: false
        ) { result in
            handlePairingImport(result)
        }
        .alert(l10n.tr("app.name"), isPresented: Binding(
            get: { statusBanner != nil },
            set: { if !$0 { statusBanner = nil } }
        )) {
            Button(l10n.tr("common.ok"), role: .cancel) { statusBanner = nil }
        } message: {
            Text(statusBanner ?? "")
        }
    }

    // MARK: - Step 0: Bold Two-Tone Hero Screen

    private var welcomeHeroStep: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    HStack(spacing: 8) {
                        Image(systemName: "location.north.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(DoomTheme.obsidian)
                            .frame(width: 32, height: 32)
                            .background(DoomTheme.lime, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        Text("DoomGPS")
                            .font(.system(size: 18, weight: .black))
                            .foregroundStyle(Color(hex: 0x0F172A))
                    }

                    Spacer()

                    Button {
                        withAnimation { l10n.toggleLanguage() }
                    } label: {
                        Text(l10n.isArabic ? "English" : "العربية")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color(hex: 0x0F172A))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.black.opacity(0.06), in: Capsule())
                    }

                    if isPresentedAsSheet {
                        Button { onComplete() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Color(hex: 0x0F172A))
                                .frame(width: 32, height: 32)
                                .background(Color.black.opacity(0.07), in: Circle())
                        }
                    }
                }
                .padding(.top, 14)

                Spacer()

                VStack(alignment: .leading, spacing: 14) {
                    Text(l10n.tr("onboard.hero_title"))
                        .font(.system(size: 38, weight: .black))
                        .foregroundStyle(Color(hex: 0x0A0E14))
                        .lineSpacing(4)

                    Text(l10n.tr("onboard.hero_subtitle"))
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color(hex: 0x475569))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(hex: 0xF5F7FA).ignoresSafeArea(edges: .top))

            VStack(alignment: .leading, spacing: 20) {
                Text(l10n.tr("onboard.before_title"))
                    .font(.system(size: 20, weight: .heavy))
                    .foregroundStyle(DoomTheme.textPrimary)

                VStack(alignment: .leading, spacing: 14) {
                    bulletRow(icon: "iphone", text: l10n.tr("onboard.bullet_1"))
                    bulletRow(icon: "wifi", text: l10n.tr("onboard.bullet_2"))
                    bulletRow(icon: "arrow.uturn.backward", text: l10n.tr("onboard.bullet_3"))
                }

                Spacer(minLength: 8)

                VStack(spacing: 10) {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        step = 1
                    } label: {
                        Text(l10n.tr("onboard.start_button"))
                            .font(.system(size: 17, weight: .heavy))
                            .foregroundStyle(DoomTheme.obsidian)
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .background(DoomTheme.limeButtonGradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: DoomTheme.lime.opacity(0.45), radius: 14, x: 0, y: 6)
                    }

                    Button {
                        onComplete()
                    } label: {
                        Text(l10n.tr("common.skip"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DoomTheme.textSecondary)
                            .padding(.vertical, 6)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .frame(height: 365)
            .background(DoomTheme.obsidian.ignoresSafeArea(edges: .bottom))
        }
    }

    private func bulletRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(DoomTheme.lime)
                .frame(width: 30, height: 30)
                .background(DoomTheme.lime.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            Text(text)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(DoomTheme.textPrimary.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Step 1: Setup Checklist ("بقيت خطوة")

    private var setupChecklistStep: some View {
        ZStack {
            DoomTheme.obsidian.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    if initialStep == 0 {
                        Button { step = 0 } label: {
                            Image(systemName: l10n.isArabic ? "chevron.right" : "chevron.left")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(DoomTheme.textPrimary)
                                .frame(width: 38, height: 38)
                                .background(DoomTheme.elevatedSlate, in: Circle())
                        }
                    }

                    Spacer()

                    Button { onComplete() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(DoomTheme.textSecondary)
                            .frame(width: 38, height: 38)
                            .background(DoomTheme.elevatedSlate, in: Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(l10n.tr("onboard.step_title"))
                            .font(.system(size: 32, weight: .black))
                            .foregroundStyle(DoomTheme.textPrimary)
                            .padding(.top, 8)

                        VStack(spacing: 0) {
                            checklistRow(
                                title: l10n.tr("onboard.step_wifi"),
                                subtitle: nil,
                                badge: l10n.tr("onboard.step_wifi_done"),
                                badgeColor: DoomTheme.lime
                            )
                            Divider().background(Color.white.opacity(0.08))

                            checklistRow(
                                title: l10n.tr("onboard.step_dev"),
                                subtitle: l10n.tr("onboard.step_dev_sub"),
                                badge: l10n.tr("onboard.step_dev_status"),
                                badgeColor: DoomTheme.amber,
                                actionTitle: l10n.tr("onboard.open_settings"),
                                action: { openSystemSettings() }
                            )
                            Divider().background(Color.white.opacity(0.08))

                            checklistRow(
                                title: l10n.tr("onboard.step_pair"),
                                subtitle: l10n.tr("onboard.step_pair_sub"),
                                badge: locationSpoofer.hasPairingFile
                                    ? l10n.tr("onboard.step_wifi_done")
                                    : l10n.tr("onboard.step_pair_now"),
                                badgeColor: locationSpoofer.hasPairingFile ? DoomTheme.lime : DoomTheme.cyan
                            )
                            Divider().background(Color.white.opacity(0.08))

                            checklistRow(
                                title: l10n.tr("onboard.step_vpn"),
                                subtitle: l10n.tr("onboard.step_vpn_sub"),
                                badge: favoritesStore.configuredCountryCount > 0
                                    ? "\(favoritesStore.configuredCountryCount)"
                                    : l10n.tr("onboard.step_vpn_next"),
                                badgeColor: favoritesStore.configuredCountryCount > 0 ? DoomTheme.lime : DoomTheme.textSecondary
                            )
                        }
                        .padding(.horizontal, 16)
                        .doomGlassCard(cornerRadius: 22)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }

                // Bottom Action Buttons (Get 6-Digit PIN OR Import Existing Pairing File)
                VStack(spacing: 10) {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        step = 2
                        locationSpoofer.startOnDeviceRemotePairing()
                    } label: {
                        Label(l10n.tr("onboard.btn_get_pin"), systemImage: "dot.radiowaves.left.and.right")
                            .font(.system(size: 16.5, weight: .heavy))
                            .foregroundStyle(DoomTheme.obsidian)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(DoomTheme.limeButtonGradient, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                            .shadow(color: DoomTheme.lime.opacity(0.42), radius: 14, x: 0, y: 5)
                    }

                    HStack(spacing: 10) {
                        Button {
                            showPairingImporter = true
                        } label: {
                            Text(l10n.tr("onboard.btn_import"))
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(DoomTheme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(DoomTheme.elevatedSlate, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                                }
                        }

                        Button {
                            let found = locationSpoofer.scanDocumentsFolderForPairingFile()
                            statusBanner = found
                                ? l10n.tr("settings.pairing.scan_found")
                                : l10n.tr("settings.pairing.scan_none")
                            if found { onComplete() }
                        } label: {
                            Text(l10n.tr("onboard.btn_scan"))
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(DoomTheme.cyan)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(DoomTheme.elevatedSlate, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .strokeBorder(DoomTheme.cyan.opacity(0.35), lineWidth: 1)
                                }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
        }
    }

    // MARK: - Step 2: 3-Step Guided Pairing & Live 6-Digit PIN Screen

    private var threeStepPinPairingView: some View {
        ZStack {
            DoomTheme.obsidian.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Button {
                        locationSpoofer.cancelOnDeviceRemotePairing()
                        step = 1
                    } label: {
                        Image(systemName: l10n.isArabic ? "chevron.right" : "chevron.left")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(DoomTheme.textPrimary)
                            .frame(width: 38, height: 38)
                            .background(DoomTheme.elevatedSlate, in: Circle())
                    }

                    Spacer()

                    Button {
                        locationSpoofer.cancelOnDeviceRemotePairing()
                        onComplete()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(DoomTheme.textSecondary)
                            .frame(width: 38, height: 38)
                            .background(DoomTheme.elevatedSlate, in: Circle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                ScrollView {
                    VStack(spacing: 22) {
                        Text(l10n.tr("pair.pin_title"))
                            .font(.system(size: 28, weight: .black))
                            .foregroundStyle(DoomTheme.textPrimary)
                            .multilineTextAlignment(.center)
                            .padding(.top, 6)

                        // Live 6-Digit PIN Box (or Broadcasting Status)
                        VStack(spacing: 8) {
                            if let pin = locationSpoofer.livePairingPIN {
                                Text(pin)
                                    .font(.system(size: 46, weight: .black, design: .rounded))
                                    .tracking(4)
                                    .foregroundStyle(DoomTheme.lime)
                                    .shadow(color: DoomTheme.lime.opacity(0.45), radius: 14)
                            } else {
                                HStack(spacing: 10) {
                                    ProgressView()
                                        .tint(DoomTheme.lime)
                                    Text(l10n.tr("pair.broadcasting"))
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(DoomTheme.lime)
                                }
                                .padding(.vertical, 12)
                            }

                            if let err = locationSpoofer.remotePairingError {
                                Text(err)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(DoomTheme.coral)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .padding(.horizontal, 16)
                        .doomGlassCard(cornerRadius: 22, borderColor: DoomTheme.lime.opacity(0.45))

                        // Notification Notice Banner
                        HStack(spacing: 10) {
                            Image(systemName: "bell.badge.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(DoomTheme.lime)
                            Text(l10n.tr("pair.notif_hint"))
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(DoomTheme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .background(DoomTheme.lime.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(DoomTheme.lime.opacity(0.45), lineWidth: 1)
                        }

                        // 3 Clear Step-by-Step Instructions
                        VStack(alignment: .leading, spacing: 0) {
                            guidedStepRow(
                                number: "1",
                                title: l10n.tr("pair.guide_1_title"),
                                detail: l10n.tr("pair.guide_1_desc")
                            )
                            Divider().background(Color.white.opacity(0.08))

                            guidedStepRow(
                                number: "2",
                                title: l10n.tr("pair.guide_2_title"),
                                detail: l10n.tr("pair.guide_2_desc")
                            )
                            Divider().background(Color.white.opacity(0.08))

                            guidedStepRow(
                                number: "3",
                                title: l10n.tr("pair.guide_3_title"),
                                detail: l10n.tr("pair.guide_3_desc")
                            )
                        }
                        .padding(.horizontal, 16)
                        .doomGlassCard(cornerRadius: 22)

                        // Waiting indicator
                        if locationSpoofer.isRemotePairingActive {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .scaleEffect(0.85)
                                    .tint(DoomTheme.textSecondary)
                                Text(l10n.tr("pair.waiting"))
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(DoomTheme.textSecondary)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }

                // Bottom Controls
                VStack(spacing: 10) {
                    Button {
                        openSystemSettings()
                    } label: {
                        Label(l10n.tr("onboard.open_settings"), systemImage: "gearshape.fill")
                            .font(.system(size: 16.5, weight: .heavy))
                            .foregroundStyle(DoomTheme.obsidian)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(DoomTheme.limeButtonGradient, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                    }

                    HStack(spacing: 10) {
                        Button {
                            if let pin = locationSpoofer.livePairingPIN {
                                UIPasteboard.general.string = pin.replacingOccurrences(of: " ", with: "")
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                                copiedPIN = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    copiedPIN = false
                                }
                            } else {
                                locationSpoofer.startOnDeviceRemotePairing()
                            }
                        } label: {
                            Text(copiedPIN ? l10n.tr("pair.copied") : (locationSpoofer.livePairingPIN != nil ? l10n.tr("pair.copy_pin") : l10n.tr("pair.retry")))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(DoomTheme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(DoomTheme.elevatedSlate, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                                }
                        }

                        Button {
                            showPairingImporter = true
                        } label: {
                            Text(l10n.tr("onboard.btn_import"))
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(DoomTheme.lime)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(DoomTheme.lime.opacity(0.14), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
        }
    }

    private func guidedStepRow(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 15, weight: .black, design: .rounded))
                .foregroundStyle(DoomTheme.obsidian)
                .frame(width: 28, height: 28)
                .background(DoomTheme.lime, in: Circle())
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(DoomTheme.textPrimary)
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(DoomTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 14)
    }

    private func checklistRow(
        title: String,
        subtitle: String?,
        badge: String,
        badgeColor: Color,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(DoomTheme.textPrimary)
                Spacer()
                Text(badge)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(badgeColor.opacity(0.14), in: Capsule())
            }

            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(DoomTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(DoomTheme.lime)
                        .underline()
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 14)
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    private func handlePairingImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                try locationSpoofer.importPairingFile(from: url)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onComplete()
            } catch {
                statusBanner = error.localizedDescription
            }
        case .failure(let error):
            statusBanner = error.localizedDescription
        }
    }
}
