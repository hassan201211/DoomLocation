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

/// Locanger-style Movement Simulation Modes (Fixed / Walk / Bike / Car / Flight).
enum MovementMode: String, CaseIterable, Identifiable, Codable {
    case fixed
    case walk
    case bike
    case car
    case flight

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .fixed: return "pin.fill"
        case .walk: return "figure.walk"
        case .bike: return "bicycle"
        case .car: return "car.fill"
        case .flight: return "airplane"
        }
    }

    var titleKey: String {
        switch self {
        case .fixed: return "move.fixed"
        case .walk: return "move.walk"
        case .bike: return "move.bike"
        case .car: return "move.car"
        case .flight: return "move.flight"
        }
    }

    var subtitleKey: String {
        switch self {
        case .fixed: return "move.fixed_desc"
        case .walk: return "move.walk_desc"
        case .bike: return "move.bike_desc"
        case .car: return "move.car_desc"
        case .flight: return "move.flight_desc"
        }
    }

    /// Approximate speed in meters per second used by the on-screen Joystick.
    var metersPerSecond: Double {
        switch self {
        case .fixed: return 0.0
        case .walk: return 1.5      // ~5.4 km/h
        case .bike: return 5.5      // ~20 km/h
        case .car: return 18.0      // ~65 km/h
        case .flight: return 220.0  // ~800 km/h
        }
    }
}

/// Map visual layer style.
enum DoomMapStyle: String, CaseIterable, Identifiable, Codable {
    case standard
    case satellite
    case hybrid

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .standard: return "map.style.standard"
        case .satellite: return "map.style.satellite"
        case .hybrid: return "map.style.hybrid"
        }
    }

    var icon: String {
        switch self {
        case .standard: return "map"
        case .satellite: return "globe.europe.africa.fill"
        case .hybrid: return "square.3.layers.3d"
        }
    }
}

/// Category tags for Favorites (matching Locanger's filter bar).
enum FavoriteCategory: String, CaseIterable, Identifiable, Codable {
    case all
    case landmarks
    case gaming
    case travel

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .landmarks: return "building.columns.fill"
        case .gaming: return "gamecontroller.fill"
        case .travel: return "airplane"
        }
    }

    var titleKey: String {
        switch self {
        case .all: return "fav.cat.all"
        case .landmarks: return "fav.cat.landmarks"
        case .gaming: return "fav.cat.gaming"
        case .travel: return "fav.cat.travel"
        }
    }
}

/// Quick-select country card storing flagship GPS coordinates and a WireGuard slot ID.
struct CountryPreset: Identifiable, Codable, Hashable {
    let id: String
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
        CountryPreset(id: "AE", flag: "🇦🇪", englishName: "UAE", arabicName: "الإمارات", cityEnglish: "Dubai", cityArabic: "دبي", latitude: 25.1972, longitude: 55.2744),
        CountryPreset(id: "IQ", flag: "🇮🇶", englishName: "Iraq", arabicName: "العراق", cityEnglish: "Baghdad", cityArabic: "بغداد", latitude: 33.3279, longitude: 44.4106),
        CountryPreset(id: "SA", flag: "🇸🇦", englishName: "Saudi Arabia", arabicName: "السعودية", cityEnglish: "Makkah", cityArabic: "مكة المكرمة", latitude: 21.4225, longitude: 39.8262),
        CountryPreset(id: "GB", flag: "🇬🇧", englishName: "United Kingdom", arabicName: "المملكة المتحدة", cityEnglish: "London", cityArabic: "لندن", latitude: 51.5007, longitude: -0.1246),
        CountryPreset(id: "US", flag: "🇺🇸", englishName: "United States", arabicName: "الولايات المتحدة", cityEnglish: "New York", cityArabic: "نيويورك", latitude: 40.7580, longitude: -73.9855),
        CountryPreset(id: "DE", flag: "🇩🇪", englishName: "Germany", arabicName: "ألمانيا", cityEnglish: "Frankfurt", cityArabic: "فرانكفورت", latitude: 50.1109, longitude: 8.6821),
        CountryPreset(id: "JP", flag: "🇯🇵", englishName: "Japan", arabicName: "اليابان", cityEnglish: "Tokyo", cityArabic: "طوكيو", latitude: 35.6595, longitude: 139.7004),
        CountryPreset(id: "TR", flag: "🇹🇷", englishName: "Turkey", arabicName: "تركيا", cityEnglish: "Istanbul", cityArabic: "إسطنبول", latitude: 41.0082, longitude: 28.9784),
        CountryPreset(id: "FR", flag: "🇫🇷", englishName: "France", arabicName: "فرنسا", cityEnglish: "Paris", cityArabic: "باريس", latitude: 48.8584, longitude: 2.2945),
        CountryPreset(id: "IT", flag: "🇮🇹", englishName: "Italy", arabicName: "إيطاليا", cityEnglish: "Rome", cityArabic: "روما", latitude: 41.8902, longitude: 12.4922)
    ]
}

/// Popular landmarks shown in Search sheet & default Favorites.
struct PopularLandmark: Identifiable, Hashable {
    let id: String
    let arabicName: String
    let englishName: String
    let arabicSubtitle: String
    let englishSubtitle: String
    let icon: String
    let latitude: Double
    let longitude: Double
    let countryCode: String
    let category: FavoriteCategory

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    func title(isArabic: Bool) -> String { isArabic ? arabicName : englishName }
    func subtitle(isArabic: Bool) -> String { isArabic ? arabicSubtitle : englishSubtitle }

    static let items: [PopularLandmark] = [
        PopularLandmark(id: "burj", arabicName: "برج خليفة", englishName: "Burj Khalifa", arabicSubtitle: "دبي، الإمارات العربية المتحدة", englishSubtitle: "Dubai, UAE", icon: "building.2.fill", latitude: 25.1972, longitude: 55.2744, countryCode: "AE", category: .landmarks),
        PopularLandmark(id: "tahrir", arabicName: "ساحة التحرير", englishName: "Tahrir Square", arabicSubtitle: "بغداد، العراق", englishSubtitle: "Baghdad, Iraq", icon: "flag.fill", latitude: 33.3279, longitude: 44.4106, countryCode: "IQ", category: .landmarks),
        PopularLandmark(id: "haram", arabicName: "المسجد الحرام", englishName: "Masjid al-Haram", arabicSubtitle: "مكة المكرمة، السعودية", englishSubtitle: "Makkah, Saudi Arabia", icon: "moon.stars.fill", latitude: 21.4225, longitude: 39.8262, countryCode: "SA", category: .landmarks),
        PopularLandmark(id: "eiffel", arabicName: "برج إيفل", englishName: "Eiffel Tower", arabicSubtitle: "باريس، فرنسا", englishSubtitle: "Paris, France", icon: "sparkles", latitude: 48.8584, longitude: 2.2945, countryCode: "FR", category: .travel),
        PopularLandmark(id: "times", arabicName: "تايمز سكوير", englishName: "Times Square", arabicSubtitle: "نيويورك، أمريكا", englishSubtitle: "New York, USA", icon: "theatermasks.fill", latitude: 40.7580, longitude: -73.9855, countryCode: "US", category: .gaming),
        PopularLandmark(id: "shibuya", arabicName: "شيبويا كروسينغ", englishName: "Shibuya Crossing", arabicSubtitle: "طوكيو، اليابان", englishSubtitle: "Tokyo, Japan", icon: "figure.walk", latitude: 35.6595, longitude: 139.7004, countryCode: "JP", category: .gaming),
        PopularLandmark(id: "bigben", arabicName: "ساعة بيغ بن", englishName: "Big Ben", arabicSubtitle: "لندن، بريطانيا", englishSubtitle: "London, UK", icon: "clock.fill", latitude: 51.5007, longitude: -0.1246, countryCode: "GB", category: .travel),
        PopularLandmark(id: "colosseum", arabicName: "الكولوسيوم", englishName: "Colosseum", arabicSubtitle: "روما، إيطاليا", englishSubtitle: "Rome, Italy", icon: "building.columns.fill", latitude: 41.8902, longitude: 12.4922, countryCode: "IT", category: .landmarks)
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
    var category: FavoriteCategory
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        subtitle: String = "",
        latitude: Double,
        longitude: Double,
        countryCode: String? = nil,
        category: FavoriteCategory = .landmarks,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.latitude = latitude
        self.longitude = longitude
        self.countryCode = countryCode
        self.category = category
        self.createdAt = createdAt
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
