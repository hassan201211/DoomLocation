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

// MARK: - DoomGPS PRO + True iOS 26 Liquid Glass Theme

enum DoomTheme {
    // Core Surfaces
    static let obsidian = Color(hex: 0x090C11)
    static let deepSlate = Color(hex: 0x131720)
    static let elevatedSlate = Color(hex: 0x1B212E)

    // DoomGPS Signature Cyber Emerald-Mint + Electric Cyan Accent
    static let lime = Color(hex: 0x00E896)
    static let limeBright = Color(hex: 0x34F5B2)
    static let limeDeep = Color(hex: 0x059669)

    // Semantic Accents
    static let coral = Color(hex: 0xFB5B47)
    static let coralDeep = Color(hex: 0xE03B2C)
    static let amber = Color(hex: 0xF5A623)
    static let cyan = Color(hex: 0x38BDF8)

    static let textPrimary = Color(hex: 0xF8FAFC)
    static let textSecondary = Color(hex: 0x94A3B8)
    static let borderSubtle = Color.white.opacity(0.12)
    static let borderActive = lime.opacity(0.65)

    // Adaptive Colors (Dark + Light)
    static func pageBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x080B10) : Color(hex: 0xF2F4F8)
    }

    static func cardBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x141922) : Color.white
    }

    static func elevatedBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x1D2432) : Color(hex: 0xE8EDF4)
    }

    static func primaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0xF8FAFC) : Color(hex: 0x0F172A)
    }

    static func secondaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: 0x8E9BB0) : Color(hex: 0x64748B)
    }

    static func glassBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.22) : Color.white.opacity(0.90)
    }

    // DoomGPS Signature Emerald-to-Cyan Gradients
    static let limeButtonGradient = LinearGradient(
        colors: [Color(hex: 0x00F5A0), Color(hex: 0x00D9F5)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let stopButtonGradient = LinearGradient(
        colors: [Color(hex: 0xFF6B57), Color(hex: 0xE53935)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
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

/// True Apple iOS 26 Liquid Glass modifier using native `.glassEffect()` on iOS 26+
/// and crystal-clear specular `.ultraThinMaterial` fallback on iOS 16–18.
struct LiquidGlassModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 24
    var borderColor: Color? = nil
    var lineWidth: CGFloat = 1.0
    var interactive: Bool = false

    func body(content: Content) -> some View {
        #if swift(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(
                    interactive ? .regular.interactive() : .regular,
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
                .overlay {
                    if let borderColor {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(borderColor, lineWidth: lineWidth)
                    }
                }
        } else {
            fallbackGlass(content)
        }
        #else
        fallbackGlass(content)
        #endif
    }

    private func fallbackGlass(_ content: Content) -> some View {
        let rim = LinearGradient(
            colors: colorScheme == .dark
                ? [Color.white.opacity(0.38), Color.white.opacity(0.06), Color.white.opacity(0.20)]
                : [Color.white.opacity(0.95), Color.white.opacity(0.35), Color.white.opacity(0.75)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        return content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(
                                colorScheme == .dark
                                    ? Color(hex: 0x0B1220).opacity(0.18)
                                    : Color.white.opacity(0.28)
                            )
                    }
            }
            .overlay {
                if let borderColor {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: lineWidth)
                } else {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(rim, lineWidth: lineWidth)
                }
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.30 : 0.12),
                radius: 18,
                x: 0,
                y: 8
            )
    }
}

/// Circular iOS 26 Liquid Glass modifier for floating side buttons & Search button.
struct CircularLiquidGlassModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var isHighlighted: Bool = false

    func body(content: Content) -> some View {
        if isHighlighted {
            content
                .background(Circle().fill(DoomTheme.lime))
                .shadow(color: DoomTheme.lime.opacity(0.45), radius: 10, x: 0, y: 4)
        } else {
            #if swift(>=6.2)
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(.regular.interactive(), in: Circle())
            } else {
                fallbackCircle(content)
            }
            #else
            fallbackCircle(content)
            #endif
        }
    }

    private func fallbackCircle(_ content: Content) -> some View {
        let rim = LinearGradient(
            colors: colorScheme == .dark
                ? [Color.white.opacity(0.40), Color.white.opacity(0.08), Color.white.opacity(0.22)]
                : [Color.white.opacity(0.95), Color.white.opacity(0.38), Color.white.opacity(0.75)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        return content
            .background {
                Circle()
                    .fill(.ultraThinMaterial)
                    .overlay {
                        Circle().fill(
                            colorScheme == .dark
                                ? Color(hex: 0x0B1220).opacity(0.18)
                                : Color.white.opacity(0.30)
                        )
                    }
            }
            .overlay {
                Circle().strokeBorder(rim, lineWidth: 1.1)
            }
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.12), radius: 12, x: 0, y: 5)
    }
}

extension View {
    func doomGlassCard(
        cornerRadius: CGFloat = 24,
        borderColor: Color? = nil,
        lineWidth: CGFloat = 1.0,
        interactive: Bool = false
    ) -> some View {
        modifier(LiquidGlassModifier(cornerRadius: cornerRadius, borderColor: borderColor, lineWidth: lineWidth, interactive: interactive))
    }

    func doomCircularGlass(isHighlighted: Bool = false) -> some View {
        modifier(CircularLiquidGlassModifier(isHighlighted: isHighlighted))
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
