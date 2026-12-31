import CoreLocation
import Foundation

/// Persists favorite coordinates and per-country WireGuard `.conf` profiles.
@MainActor
final class FavoritesStore: ObservableObject {
    @Published private(set) var favorites: [FavoriteLocation] = []
    @Published private(set) var wireGuardConfigs: [String: String] = [:]

    private let defaults = AppConstants.sharedDefaults
    private let seededKey = "doom.favorites.seeded.v2"

    init() {
        loadFavorites()
        if favorites.isEmpty && !defaults.bool(forKey: seededKey) {
            seedDefaultFavorites()
            defaults.set(true, forKey: seededKey)
        }
        loadWireGuardConfigs()
        scanDocumentsForWireGuardConfigs()
    }

    private func seedDefaultFavorites() {
        let isArabic = Locale.preferredLanguages.first?.hasPrefix("ar") == true
        let starters = PopularLandmark.items.prefix(5).map { lm in
            FavoriteLocation(
                name: lm.title(isArabic: isArabic),
                subtitle: lm.subtitle(isArabic: isArabic),
                latitude: lm.latitude,
                longitude: lm.longitude,
                countryCode: lm.countryCode,
                category: lm.category
            )
        }
        favorites = starters
        persistFavorites()
    }

    // MARK: - Favorites

    func addFavorite(
        name: String,
        subtitle: String = "",
        coordinate: CLLocationCoordinate2D,
        countryCode: String? = nil,
        category: FavoriteCategory = .landmarks
    ) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let entry = FavoriteLocation(
            name: trimmed,
            subtitle: subtitle,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            countryCode: countryCode,
            category: category
        )
        favorites.insert(entry, at: 0)
        persistFavorites()
    }

    func removeFavorite(id: UUID) {
        favorites.removeAll { $0.id == id }
        persistFavorites()
    }

    func removeFavorites(at offsets: IndexSet) {
        favorites.remove(atOffsets: offsets)
        persistFavorites()
    }

    private func loadFavorites() {
        guard let data = defaults.data(forKey: AppConstants.StorageKey.favorites),
              let decoded = try? JSONDecoder().decode([FavoriteLocation].self, from: data) else {
            favorites = []
            return
        }
        favorites = decoded
    }

    private func persistFavorites() {
        if let encoded = try? JSONEncoder().encode(favorites) {
            defaults.set(encoded, forKey: AppConstants.StorageKey.favorites)
        }
    }

    // MARK: - WireGuard Configs Per Country

    @discardableResult
    func scanDocumentsForWireGuardConfigs() -> Int {
        guard let docsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let files = try? FileManager.default.contentsOfDirectory(
                at: docsURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
              ) else {
            return 0
        }

        let aliases: [String: String] = [
            "uk": "GB", "gb": "GB", "london": "GB",
            "us": "US", "usa": "US", "ny": "US",
            "ae": "AE", "uae": "AE", "dubai": "AE",
            "iq": "IQ", "iraq": "IQ", "baghdad": "IQ",
            "de": "DE", "germany": "DE",
            "jp": "JP", "japan": "JP",
            "tr": "TR", "turkey": "TR",
            "sa": "SA", "ksa": "SA",
            "fr": "FR", "france": "FR",
            "it": "IT", "italy": "IT"
        ]

        var importedCount = 0
        for file in files where file.pathExtension.lowercased() == "conf" {
            let base = file.deletingPathExtension().lastPathComponent.lowercased()
            let code = aliases[base] ?? CountryPreset.presets.first(where: { $0.id.lowercased() == base })?.id
            guard let targetCode = code, !hasConfig(for: targetCode),
                  let text = try? String(contentsOf: file, encoding: .utf8) else {
                continue
            }
            if (try? saveConfig(text, for: targetCode)) != nil {
                importedCount += 1
            }
        }
        return importedCount
    }

    func config(for countryCode: String) -> String? {
        wireGuardConfigs[countryCode]
    }

    func parsedConfig(for countryCode: String) -> ParsedWireGuardConfig? {
        guard let raw = wireGuardConfigs[countryCode] else { return nil }
        return try? WireGuardConfigParser.parse(raw, name: countryCode)
    }

    func hasConfig(for countryCode: String) -> Bool {
        guard let raw = wireGuardConfigs[countryCode] else { return false }
        return !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var configuredCountryCount: Int {
        CountryPreset.presets.filter { hasConfig(for: $0.id) }.count
    }

    func saveConfig(_ configText: String, for countryCode: String) throws {
        let trimmed = configText.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try WireGuardConfigParser.parse(trimmed, name: countryCode)
        wireGuardConfigs[countryCode] = trimmed
        persistWireGuardConfigs()
    }

    func deleteConfig(for countryCode: String) {
        wireGuardConfigs.removeValue(forKey: countryCode)
        persistWireGuardConfigs()
    }

    private func loadWireGuardConfigs() {
        guard let dict = defaults.dictionary(forKey: AppConstants.StorageKey.wireGuardConfigs) as? [String: String] else {
            wireGuardConfigs = [:]
            return
        }
        wireGuardConfigs = dict
    }

    private func persistWireGuardConfigs() {
        defaults.set(wireGuardConfigs, forKey: AppConstants.StorageKey.wireGuardConfigs)
    }
}
