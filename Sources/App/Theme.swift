import SwiftUI

/// Locanger-inspired ultra-modern dark design system for DoomLocation.
enum DoomTheme {
    // MARK: - Core Palette
    static let obsidian = Color(hex: 0x0B0F17)
    static let deepSlate = Color(hex: 0x111827)
    static let elevatedSlate = Color(hex: 0x182235)
    static let lime = Color(hex: 0xA3E635)
    static let limeDeep = Color(hex: 0x65A30D)
    static let coral = Color(hex: 0xFB7185)
    static let coralDeep = Color(hex: 0xE11D48)
    static let amber = Color(hex: 0xFBBF24)
    static let cyan = Color(hex: 0x38BDF8)

    static let textPrimary = Color(hex: 0xF8FAFC)
    static let textSecondary = Color(hex: 0x94A3B8)
    static let borderSubtle = Color.white.opacity(0.11)
    static let borderActive = lime.opacity(0.55)

    // MARK: - Gradients
    static let limeButtonGradient = LinearGradient(
        colors: [Color(hex: 0xBEF264), Color(hex: 0xA3E635), Color(hex: 0x84CC16)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let stopButtonGradient = LinearGradient(
        colors: [Color(hex: 0xFB7185), Color(hex: 0xF43F5E), Color(hex: 0xE11D48)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let cardGlassGradient = LinearGradient(
        colors: [
            Color(hex: 0x151E2E).opacity(0.82),
            Color(hex: 0x0B0F17).opacity(0.90)
        ],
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

struct GlassSurfaceModifier: ViewModifier {
    var cornerRadius: CGFloat = 22
    var borderColor: Color = DoomTheme.borderSubtle
    var lineWidth: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(DoomTheme.cardGlassGradient)
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: lineWidth)
            }
            .shadow(color: Color.black.opacity(0.45), radius: 18, x: 0, y: 10)
    }
}

extension View {
    func doomGlassCard(
        cornerRadius: CGFloat = 22,
        borderColor: Color = DoomTheme.borderSubtle,
        lineWidth: CGFloat = 1
    ) -> some View {
        modifier(GlassSurfaceModifier(cornerRadius: cornerRadius, borderColor: borderColor, lineWidth: lineWidth))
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
