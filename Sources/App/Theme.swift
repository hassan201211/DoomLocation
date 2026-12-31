import SwiftUI

// MARK: - App Appearance Mode (Dark / Light / System)

enum AppAppearance: String, CaseIterable, Identifiable {
    case dark
    case light
    case system

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

// MARK: - Locanger-PRO + iOS 26 Liquid Glass Theme

enum DoomTheme {
    // Primary Brand Colors
    static let obsidian = Color(hex: 0x0A0E14)
    static let deepSlate = Color(hex: 0x121822)
    static let elevatedSlate = Color(hex: 0x1A2232)

    // Vibrant Locanger Neon Lime Accent
    static let lime = Color(hex: 0x9BE831)
    static let limeBright = Color(hex: 0xB8F552)
    static let limeDeep = Color(hex: 0x6EB814)

    // Semantic Accents
    static let coral = Color(hex: 0xFB5B47)
    static let coralDeep = Color(hex: 0xE03B2C)
    static let amber = Color(hex: 0xF5A623)
    static let cyan = Color(hex: 0x38BDF8)

    static let textPrimary = Color(hex: 0xF8FAFC)
    static let textSecondary = Color(hex: 0x94A3B8)
    static let borderSubtle = Color.white.opacity(0.14)
    static let borderActive = lime.opacity(0.65)

    // Adaptive Colors (work cleanly in both Dark and Light mode)
    static func pageBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? obsidian : Color(hex: 0xF4F6F9)
    }

    static func cardBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x141B26).opacity(0.86) : Color.white.opacity(0.88)
    }

    static func elevatedBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x1C2536) : Color(hex: 0xE9EEF5)
    }

    static func primaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xF8FAFC) : Color(hex: 0x0F172A)
    }

    static func secondaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x94A3B8) : Color(hex: 0x64748B)
    }

    static func glassBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.16) : Color.white.opacity(0.85)
    }

    // Gradients
    static let limeButtonGradient = LinearGradient(
        colors: [Color(hex: 0xA8F03A), Color(hex: 0x8EE022)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let stopButtonGradient = LinearGradient(
        colors: [Color(hex: 0xFF6B57), Color(hex: 0xE53935)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let onboardingCoralGradient = LinearGradient(
        colors: [Color(hex: 0xFF644E), Color(hex: 0xE84C38)],
        startPoint: .leading,
        endPoint: .trailing
    )
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

/// Crystal-clear iOS 26 Liquid Glass floating surface modifier (adapts seamlessly to Dark & Light).
struct LiquidGlassModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 24
    var borderColor: Color? = nil
    var lineWidth: CGFloat = 1.15

    func body(content: Content) -> some View {
        let specularGradient = LinearGradient(
            colors: colorScheme == .dark
                ? [Color.white.opacity(0.36), Color.white.opacity(0.07), Color.white.opacity(0.18)]
                : [Color.white.opacity(0.95), Color.white.opacity(0.38), Color.white.opacity(0.75)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: colorScheme == .dark
                                        ? [Color.white.opacity(0.09), Color(hex: 0x0B1220).opacity(0.24)]
                                        : [Color.white.opacity(0.42), Color.white.opacity(0.18)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
            }
            .overlay {
                if let borderColor {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: lineWidth)
                } else {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(specularGradient, lineWidth: lineWidth)
                }
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.12),
                radius: 20,
                x: 0,
                y: 8
            )
    }
}

extension View {
    func doomGlassCard(
        cornerRadius: CGFloat = 24,
        borderColor: Color? = nil,
        lineWidth: CGFloat = 1
    ) -> some View {
        modifier(LiquidGlassModifier(cornerRadius: cornerRadius, borderColor: borderColor, lineWidth: lineWidth))
    }
}

// MARK: - Live Localization & RTL Helper

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english = "en"
    case arabic = "ar"

    var id: String { rawValue }

    var locale: Locale {
        switch self {
        case .system: return .autoupdatingCurrent
        case .english: return Locale(identifier: "en")
        case .arabic: return Locale(identifier: "ar")
        }
    }

    var isRTL: Bool {
        switch self {
        case .arabic:
            return true
        case .english:
            return false
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.hasPrefix("ar")
        }
    }

    var layoutDirection: LayoutDirection {
        isRTL ? .rightToLeft : .leftToRight
    }
}

final class LocalizationController: ObservableObject {
    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: AppConstants.StorageKey.appLanguage)
        }
    }

    init() {
        let saved = UserDefaults.standard.string(forKey: AppConstants.StorageKey.appLanguage) ?? AppLanguage.system.rawValue
        self.language = AppLanguage(rawValue: saved) ?? .system
    }

    var isArabic: Bool {
        language.isRTL
    }

    var layoutDirection: LayoutDirection {
        language.layoutDirection
    }

    func toggleLanguage() {
        language = isArabic ? .english : .arabic
    }

    func tr(_ key: String) -> String {
        let langCode: String
        switch language {
        case .system:
            langCode = (Locale.preferredLanguages.first?.hasPrefix("ar") == true) ? "ar" : "en"
        case .english:
            langCode = "en"
        case .arabic:
            langCode = "ar"
        }

        if let path = Bundle.main.path(forResource: langCode, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle.localizedString(forKey: key, value: nil, table: nil)
        }
        return NSLocalizedString(key, comment: "")
    }

    func tr(_ key: String, _ args: CVarArg...) -> String {
        let format = tr(key)
        return String(format: format, locale: language.locale, arguments: args)
    }
}
