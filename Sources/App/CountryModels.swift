import CoreLocation
import Foundation

/// Operational mode controlling GPS spoofing, WireGuard VPN, or both together.
enum OperationMode: String, CaseIterable, Identifiable, Codable {
    case combined
    case gpsOnly
    case vpnOnly

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .combined: return "globe.badge.chevron.backward"
        case .gpsOnly: return "location.north.circle.fill"
        case .vpnOnly: return "shield.lefthalf.filled"
        }
    }

    var localizationKey: String {
        switch self {
        case .combined: return "settings.mode.combined"
        case .gpsOnly: return "settings.mode.gps_only"
        case .vpnOnly: return "settings.mode.vpn_only"
        }
    }
}

/// Quick-select country card storing flagship GPS coordinates and a WireGuard slot ID.
struct CountryPreset: Identifiable, Codable, Hashable {
    let id: String          // ISO 3166-1 alpha-2 code (also WireGuard config slot key)
    let flag: String
    let englishName: String
    let arabicName: String
    let cityEnglish: String
    let cityArabic: String
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    func name(isArabic: Bool) -> String {
        isArabic ? arabicName : englishName
    }

    func city(isArabic: Bool) -> String {
        isArabic ? cityArabic : cityEnglish
    }

    static let presets: [CountryPreset] = [
        CountryPreset(
            id: "GB",
            flag: "🇬🇧",
            englishName: "United Kingdom",
            arabicName: "المملكة المتحدة",
            cityEnglish: "London",
            cityArabic: "لندن",
            latitude: 51.5074,
            longitude: -0.1278
        ),
        CountryPreset(
            id: "US",
            flag: "🇺🇸",
            englishName: "United States",
            arabicName: "الولايات المتحدة",
            cityEnglish: "New York",
            cityArabic: "نيويورك",
            latitude: 40.7128,
            longitude: -74.0060
        ),
        CountryPreset(
            id: "AE",
            flag: "🇦🇪",
            englishName: "UAE",
            arabicName: "الإمارات",
            cityEnglish: "Dubai",
            cityArabic: "دبي",
            latitude: 25.2048,
            longitude: 55.2708
        ),
        CountryPreset(
            id: "DE",
            flag: "🇩🇪",
            englishName: "Germany",
            arabicName: "ألمانيا",
            cityEnglish: "Frankfurt",
            cityArabic: "فرانكفورت",
            latitude: 50.1109,
            longitude: 8.6821
        ),
        CountryPreset(
            id: "JP",
            flag: "🇯🇵",
            englishName: "Japan",
            arabicName: "اليابان",
            cityEnglish: "Tokyo",
            cityArabic: "طوكيو",
            latitude: 35.6762,
            longitude: 139.6503
        ),
        CountryPreset(
            id: "TR",
            flag: "🇹🇷",
            englishName: "Turkey",
            arabicName: "تركيا",
            cityEnglish: "Istanbul",
            cityArabic: "إسطنبول",
            latitude: 41.0082,
            longitude: 28.9784
        ),
        CountryPreset(
            id: "SA",
            flag: "🇸🇦",
            englishName: "Saudi Arabia",
            arabicName: "السعودية",
            cityEnglish: "Riyadh",
            cityArabic: "الرياض",
            latitude: 24.7136,
            longitude: 46.6753
        ),
        CountryPreset(
            id: "FR",
            flag: "🇫🇷",
            englishName: "France",
            arabicName: "فرنسا",
            cityEnglish: "Paris",
            cityArabic: "باريس",
            latitude: 48.8566,
            longitude: 2.3522
        ),
        CountryPreset(
            id: "SG",
            flag: "🇸🇬",
            englishName: "Singapore",
            arabicName: "سنغافورة",
            cityEnglish: "Singapore",
            cityArabic: "سنغافورة",
            latitude: 1.3521,
            longitude: 103.8198
        ),
        CountryPreset(
            id: "CA",
            flag: "🇨🇦",
            englishName: "Canada",
            arabicName: "كندا",
            cityEnglish: "Toronto",
            cityArabic: "تورونتو",
            latitude: 43.6532,
            longitude: -79.3832
        )
    ]
}

/// User-bookmarked favorite map coordinate.
struct FavoriteLocation: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var subtitle: String
    var latitude: Double
    var longitude: Double
    var countryCode: String?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        subtitle: String = "",
        latitude: Double,
        longitude: Double,
        countryCode: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.latitude = latitude
        self.longitude = longitude
        self.countryCode = countryCode
        self.createdAt = createdAt
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
