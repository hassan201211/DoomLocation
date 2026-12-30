import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Per-country WireGuard `.conf` importer, editor, and real-time validator.
struct WireGuardConfigView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var l10n: LocalizationController
    @EnvironmentObject private var favoritesStore: FavoritesStore

    @State private var selectedCountry: CountryPreset
    @State private var editorText: String = ""
    @State private var showFileImporter = false
    @State private var errorMessage: String?
    @State private var savedBannerVisible = false

    init(initialCountry: CountryPreset = CountryPreset.presets[0]) {
        _selectedCountry = State(initialValue: initialCountry)
    }

    private var validationResult: Result<ParsedWireGuardConfig, Error>? {
        let trimmed = editorText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            return .success(try WireGuardConfigParser.parse(trimmed, name: selectedCountry.englishName))
        } catch {
            return .failure(error)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DoomTheme.obsidian.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // Country Selector Strip
                        countryPickerStrip

                        // Selected Country Summary Header
                        selectedCountryCard

                        // Quick Import / Paste Buttons
                        HStack(spacing: 10) {
                            Button {
                                showFileImporter = true
                            } label: {
                                Label(l10n.tr("wg.import_file"), systemImage: "doc.badge.plus")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(DoomTheme.obsidian)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(DoomTheme.lime, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }

                            Button {
                                if let pasted = UIPasteboard.general.string, !pasted.isEmpty {
                                    editorText = pasted
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                }
                            } label: {
                                Label(l10n.tr("wg.paste_clipboard"), systemImage: "doc.on.clipboard")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(DoomTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(DoomTheme.elevatedSlate, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
                                    }
                            }
                        }

                        // Live Validation Status Pill
                        validationStatusView

                        // Monospace Config TextEditor
                        ZStack(alignment: .topLeading) {
                            if editorText.isEmpty {
                                Text(l10n.tr("wg.placeholder"))
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .foregroundStyle(DoomTheme.textSecondary.opacity(0.5))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 16)
                            }

                            TextEditor(text: $editorText)
                                .font(.system(size: 12.5, design: .monospaced))
                                .foregroundStyle(DoomTheme.textPrimary)
                                .scrollContentBackground(.hidden)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .frame(minHeight: 240)
                                .padding(10)
                        }
                        .background(DoomTheme.deepSlate, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(editorBorderColor, lineWidth: 1.2)
                        }

                        // Save & Clear Buttons
                        HStack(spacing: 12) {
                            if favoritesStore.hasConfig(for: selectedCountry.id) {
                                Button(role: .destructive) {
                                    favoritesStore.deleteConfig(for: selectedCountry.id)
                                    editorText = ""
                                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                                } label: {
                                    Label(l10n.tr("wg.clear_config"), systemImage: "trash")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(DoomTheme.coral)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 14)
                                        .background(DoomTheme.coral.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                            }

                            Button {
                                saveCurrentConfig()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: savedBannerVisible ? "checkmark.circle.fill" : "square.and.arrow.down.fill")
                                    Text(l10n.tr("common.save"))
                                }
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(DoomTheme.obsidian)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(DoomTheme.limeButtonGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .disabled(editorText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(l10n.tr("wg.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(l10n.tr("common.done")) { dismiss() }
                        .foregroundStyle(DoomTheme.lime)
                }
            }
            .onAppear {
                loadEditor(for: selectedCountry)
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.plainText, .data, .item],
                allowsMultipleSelection: false
            ) { result in
                handleFileImport(result)
            }
            .alert(l10n.tr("common.error"), isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button(l10n.tr("common.ok"), role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Subviews

    private var countryPickerStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CountryPreset.presets) { country in
                    let isSelected = country.id == selectedCountry.id
                    let configured = favoritesStore.hasConfig(for: country.id)

                    Button {
                        selectedCountry = country
                        loadEditor(for: country)
                    } label: {
                        HStack(spacing: 6) {
                            Text(country.flag)
                            Text(country.id)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(isSelected ? DoomTheme.obsidian : DoomTheme.textPrimary)

                            if configured {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(isSelected ? DoomTheme.obsidian : DoomTheme.lime)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            isSelected ? DoomTheme.lime : DoomTheme.elevatedSlate,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var selectedCountryCard: some View {
        HStack(spacing: 12) {
            Text(selectedCountry.flag)
                .font(.system(size: 32))

            VStack(alignment: .leading, spacing: 2) {
                Text(selectedCountry.name(isArabic: l10n.isArabic))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(DoomTheme.textPrimary)

                if let parsed = favoritesStore.parsedConfig(for: selectedCountry.id),
                   let host = parsed.primaryEndpointHost {
                    Text("\(l10n.tr("wg.endpoint")): \(host)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(DoomTheme.lime)
                } else {
                    Text(l10n.tr("wg.no_config"))
                        .font(.system(size: 12))
                        .foregroundStyle(DoomTheme.textSecondary)
                }
            }
            Spacer()
        }
        .padding(14)
        .doomGlassCard(cornerRadius: 18)
    }

    @ViewBuilder
    private var validationStatusView: some View {
        if let result = validationResult {
            switch result {
            case .success(let parsed):
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.shield.fill")
                        .foregroundStyle(DoomTheme.lime)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.tr("wg.valid"))
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(DoomTheme.lime)
                        if let host = parsed.primaryEndpointHost {
                            Text("\(l10n.tr("wg.endpoint")): \(host)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(DoomTheme.textSecondary)
                        }
                    }
                    Spacer()
                }
                .padding(11)
                .background(DoomTheme.lime.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            case .failure(let error):
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(DoomTheme.coral)
                    Text(error.localizedDescription)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DoomTheme.coral)
                    Spacer()
                }
                .padding(11)
                .background(DoomTheme.coral.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private var editorBorderColor: Color {
        guard let result = validationResult else { return Color.white.opacity(0.1) }
        switch result {
        case .success: return DoomTheme.lime.opacity(0.6)
        case .failure: return DoomTheme.coral.opacity(0.7)
        }
    }

    // MARK: - Helpers

    private func loadEditor(for country: CountryPreset) {
        editorText = favoritesStore.config(for: country.id) ?? ""
        savedBannerVisible = false
    }

    private func saveCurrentConfig() {
        do {
            try favoritesStore.saveConfig(editorText, for: selectedCountry.id)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation { savedBannerVisible = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                withAnimation { savedBannerVisible = false }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let text = try String(contentsOf: url, encoding: .utf8)
                editorText = text
            } catch {
                errorMessage = error.localizedDescription
            }
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }
}
