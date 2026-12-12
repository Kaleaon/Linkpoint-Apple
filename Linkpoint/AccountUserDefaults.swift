import Foundation

/// Stateless helper for per-account `UserDefaults` persistence.
///
/// Keys follow the verbatim `"linkpoint.<domain>.\(gridKey):\(name)"` format
/// without normalizing, lowercasing, or sanitizing `gridKey` or `name`,
/// preserving full on-disk compatibility with existing preference stores.
enum AccountUserDefaults {
    /// Build the per-account `UserDefaults` key for a preference domain.
    static func key(domain: String, gridKey: String, name: String) -> String {
        "linkpoint.\(domain).\(gridKey):\(name)"
    }

    /// Decode a JSON-encoded preference value for an account, returning
    /// `defaultValue` when the key is missing or the stored payload is corrupt.
    static func loadJSON<T: Decodable>(
        _ type: T.Type,
        domain: String,
        gridKey: String,
        name: String,
        defaultValue: T,
        defaults: UserDefaults = .standard
    ) -> T {
        let storageKey = key(domain: domain, gridKey: gridKey, name: name)
        guard
            let data = defaults.data(forKey: storageKey),
            let stored = try? JSONDecoder().decode(T.self, from: data)
        else {
            return defaultValue
        }
        return stored
    }

    /// Encode and persist a JSON preference value for an account.
    static func saveJSON<T: Encodable>(
        _ value: T,
        domain: String,
        gridKey: String,
        name: String,
        defaults: UserDefaults = .standard
    ) {
        let storageKey = key(domain: domain, gridKey: gridKey, name: name)
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: storageKey)
    }

    /// Read a stored string preference value for an account, or `nil` if absent.
    static func loadString(
        domain: String,
        gridKey: String,
        name: String,
        defaults: UserDefaults = .standard
    ) -> String? {
        defaults.string(forKey: key(domain: domain, gridKey: gridKey, name: name))
    }

    /// Persist a string preference value for an account.
    static func saveString(
        _ value: String,
        domain: String,
        gridKey: String,
        name: String,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(value, forKey: key(domain: domain, gridKey: gridKey, name: name))
    }
}
