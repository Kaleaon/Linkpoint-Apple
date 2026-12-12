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

/// Protocol for per-account `Codable` preferences persisted as JSON in `UserDefaults`.
///
/// Conforming types declare `prefsDomain` and `default`, and optionally override
/// `normalizedForPersistence()` (e.g. returning `clamped()`) so values are normalized
/// symmetrically on both `load` and `save`.
protocol AccountJSONPreferences: Codable {
    /// Preference domain segment in `"linkpoint.<prefsDomain>.<gridKey>:<name>"`.
    static var prefsDomain: String { get }

    /// Default value returned when no preference is stored or stored data is corrupt.
    static var `default`: Self { get }

    /// Normalize or clamp values before saving and after loading.
    /// Defaults to returning `self` unchanged.
    func normalizedForPersistence() -> Self
}

extension AccountJSONPreferences {
    func normalizedForPersistence() -> Self {
        self
    }

    /// One key per account: `"linkpoint.<prefsDomain>.<gridKey>:<name>"`.
    static func prefsKey(gridKey: String, name: String) -> String {
        AccountUserDefaults.key(domain: prefsDomain, gridKey: gridKey, name: name)
    }

    /// Load the stored preferences for an account, or `default` when nothing
    /// was stored or stored data is corrupt, normalized via `normalizedForPersistence()`.
    static func load(
        gridKey: String,
        name: String,
        defaults: UserDefaults = .standard
    ) -> Self {
        AccountUserDefaults.loadJSON(
            Self.self,
            domain: prefsDomain,
            gridKey: gridKey,
            name: name,
            defaultValue: .default,
            defaults: defaults
        ).normalizedForPersistence()
    }

    /// Normalize via `normalizedForPersistence()` and persist these preferences
    /// for an account.
    func save(
        gridKey: String,
        name: String,
        defaults: UserDefaults = .standard
    ) {
        AccountUserDefaults.saveJSON(
            normalizedForPersistence(),
            domain: Self.prefsDomain,
            gridKey: gridKey,
            name: name,
            defaults: defaults
        )
    }
}
