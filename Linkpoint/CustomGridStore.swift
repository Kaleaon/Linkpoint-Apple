// Linkpoint for iOS — persistent custom OpenSim grid registry.
//
// Stores user-added OpenSim grids under unique `custom:<id>` keys so custom
// grids survive app relaunch, saved-profile switching, and session reconnect
// without ever falling back to Second Life Agni. Never stores passwords or
// credentials.

import Foundation

/// One persisted custom OpenSim grid entry.
/// NEVER stores passwords or session credentials.
public struct CustomGridRecord: Codable, Equatable, Identifiable {
    public static let keyPrefix = "custom:"

    public let key: String
    public let label: String
    public let loginUrl: String
    public let allowInsecureHTTP: Bool

    public var id: String { key }

    private enum CodingKeys: String, CodingKey {
        case key, label, loginUrl, allowInsecureHTTP
    }

    public init(
        key: String,
        label: String,
        loginUrl: String,
        allowInsecureHTTP: Bool = false
    ) {
        self.key = key
        self.label = label
        self.loginUrl = loginUrl
        self.allowInsecureHTTP = allowInsecureHTTP
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        label = try container.decode(String.self, forKey: .label)
        loginUrl = try container.decode(String.self, forKey: .loginUrl)
        allowInsecureHTTP = try container.decodeIfPresent(Bool.self, forKey: .allowInsecureHTTP) ?? false
    }

    /// True when `key` is a unique custom grid key (`custom:<non-empty-id>`).
    public static func isCustomGridKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(keyPrefix) else { return false }
        return trimmed.count > keyPrefix.count
    }

    /// Generates a unique `custom:<id>` key.
    public static func makeKey(id: String = UUID().uuidString.lowercased()) -> String {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = trimmed.isEmpty ? UUID().uuidString.lowercased() : trimmed
        return "\(keyPrefix)\(suffix)"
    }

    /// Normalizes a login URL string for storage and deduplication:
    /// trims whitespace and lowercases scheme and host when parseable.
    public static func normalizeLoginURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        guard var components = URLComponents(string: trimmed) else {
            return trimmed
        }
        if let scheme = components.scheme {
            components.scheme = scheme.lowercased()
        }
        if let host = components.host {
            components.host = host.lowercased()
        }
        return components.string ?? trimmed
    }

    /// Derives a readable fallback label from a custom login URL when
    /// migrating legacy profiles that only stored `customUrl`.
    public static func derivedLabel(fromLoginURL rawUrl: String) -> String {
        let normalized = normalizeLoginURL(rawUrl)
        if let host = URLComponents(string: normalized)?.host, !host.isEmpty {
            return host
        }
        return normalized
    }
}

/// Resolved grid target for manual reconnect and background auto-relogin.
/// Pure Swift so reconnect fail-closed routing is directly unit-tested in
/// `LinkpointCore` without requiring `linkpoint_base`.
public struct ReconnectGridTarget: Equatable {
    public let key: String
    public let label: String
    public let loginUrl: String
    public let allowInsecureHTTP: Bool

    public init(
        key: String,
        label: String,
        loginUrl: String,
        allowInsecureHTTP: Bool
    ) {
        self.key = key
        self.label = label
        self.loginUrl = loginUrl
        self.allowInsecureHTTP = allowInsecureHTTP
    }
}

/// UserDefaults-backed registry of user-added custom OpenSim grids.
/// Takes an injectable `UserDefaults` (default `.standard`) for isolated unit
/// tests. Never persists passwords or credentials.
public enum CustomGridStore {
    public static let defaultsKey = "linkpoint.customGrids"

    /// Loads persisted custom grids. Fail-open on corrupt data (returns `[]`),
    /// dropping malformed entries and deduplicating by `key`.
    public static func load(from defaults: UserDefaults = .standard) -> [CustomGridRecord] {
        guard
            let data = defaults.data(forKey: defaultsKey),
            let decoded = try? JSONDecoder().decode([CustomGridRecord].self, from: data)
        else {
            return []
        }
        var seenKeys = Set<String>()
        var result: [CustomGridRecord] = []
        for item in decoded {
            let key = item.key.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedUrl = CustomGridRecord.normalizeLoginURL(item.loginUrl)
            guard CustomGridRecord.isCustomGridKey(key),
                  !label.isEmpty,
                  !normalizedUrl.isEmpty,
                  !seenKeys.contains(key)
            else {
                continue
            }
            seenKeys.insert(key)
            result.append(CustomGridRecord(
                key: key,
                label: label,
                loginUrl: normalizedUrl,
                allowInsecureHTTP: item.allowInsecureHTTP
            ))
        }
        return result
    }

    /// Persists the custom grid list to `UserDefaults`.
    public static func save(_ records: [CustomGridRecord], to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    /// Inserts or updates a custom grid record.
    ///
    /// - If `key` is provided and valid, updates the matching key in place (or appends).
    /// - Otherwise, if an existing record has the same normalized `loginUrl`,
    ///   updates it while preserving its unique `key` (keeping ToS acceptance
    ///   and MFA hashes intact).
    /// - Otherwise creates a new record with a fresh `custom:<uuid>` key.
    @discardableResult
    public static func upsert(
        label: String,
        loginUrl: String,
        allowInsecureHTTP: Bool = false,
        key: String? = nil,
        in defaults: UserDefaults = .standard
    ) -> CustomGridRecord? {
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedUrl = CustomGridRecord.normalizeLoginURL(loginUrl)
        guard !trimmedLabel.isEmpty, !normalizedUrl.isEmpty else { return nil }

        var records = load(from: defaults)
        if let explicitKey = key?.trimmingCharacters(in: .whitespacesAndNewlines),
           CustomGridRecord.isCustomGridKey(explicitKey) {
            let record = CustomGridRecord(
                key: explicitKey,
                label: trimmedLabel,
                loginUrl: normalizedUrl,
                allowInsecureHTTP: allowInsecureHTTP
            )
            if let index = records.firstIndex(where: { $0.key == explicitKey }) {
                records[index] = record
            } else {
                records.append(record)
            }
            save(records, to: defaults)
            return record
        }

        if let index = records.firstIndex(where: {
            $0.loginUrl.caseInsensitiveCompare(normalizedUrl) == .orderedSame
        }) {
            let existing = records[index]
            let updated = CustomGridRecord(
                key: existing.key,
                label: trimmedLabel,
                loginUrl: normalizedUrl,
                allowInsecureHTTP: allowInsecureHTTP
            )
            records[index] = updated
            save(records, to: defaults)
            return updated
        }

        let created = CustomGridRecord(
            key: CustomGridRecord.makeKey(),
            label: trimmedLabel,
            loginUrl: normalizedUrl,
            allowInsecureHTTP: allowInsecureHTTP
        )
        records.append(created)
        save(records, to: defaults)
        return created
    }

    /// Looks up a custom grid record by its unique `custom:<id>` key.
    public static func record(forKey key: String, in defaults: UserDefaults = .standard) -> CustomGridRecord? {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CustomGridRecord.isCustomGridKey(trimmed) else { return nil }
        return load(from: defaults).first { $0.key == trimmed }
    }

    /// Looks up a custom grid record by normalized login URL.
    public static func record(forLoginURL loginUrl: String, in defaults: UserDefaults = .standard) -> CustomGridRecord? {
        let normalized = CustomGridRecord.normalizeLoginURL(loginUrl)
        guard !normalized.isEmpty else { return nil }
        return load(from: defaults).first {
            $0.loginUrl.caseInsensitiveCompare(normalized) == .orderedSame
        }
    }

    /// Updates the stored `allowInsecureHTTP` consent flag for an existing custom grid.
    @discardableResult
    public static func setAllowInsecureHTTP(
        _ allow: Bool,
        forKey key: String,
        in defaults: UserDefaults = .standard
    ) -> CustomGridRecord? {
        var records = load(from: defaults)
        guard let index = records.firstIndex(where: { $0.key == key }) else { return nil }
        let existing = records[index]
        let updated = CustomGridRecord(
            key: existing.key,
            label: existing.label,
            loginUrl: existing.loginUrl,
            allowInsecureHTTP: allow
        )
        records[index] = updated
        save(records, to: defaults)
        return updated
    }

    /// Removes the custom grid with `key` and returns the remaining records.
    @discardableResult
    public static func remove(key: String, from defaults: UserDefaults = .standard) -> [CustomGridRecord] {
        let remaining = load(from: defaults).filter { $0.key != key }
        save(remaining, to: defaults)
        return remaining
    }

    /// Migrates a legacy `LoginProfile` whose `gridKey` is `"custom"` and whose
    /// `customUrl` is non-empty into `CustomGridStore`, returning the updated
    /// profile keyed by the persisted `custom:<id>` key.
    static func migrateLegacyCustomProfile(
        _ profile: LoginProfile,
        in defaults: UserDefaults = .standard
    ) -> LoginProfile {
        guard profile.gridKey == "custom" else { return profile }
        let normalizedUrl = CustomGridRecord.normalizeLoginURL(profile.customUrl)
        guard !normalizedUrl.isEmpty else { return profile }

        let trimmedLabel = profile.customGridLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = record(forLoginURL: normalizedUrl, in: defaults) {
            return LoginProfile(
                name: profile.name,
                gridKey: existing.key,
                customUrl: existing.loginUrl,
                customGridLabel: trimmedLabel,
                start: profile.start,
                lastLoginMs: profile.lastLoginMs
            )
        }

        let label = trimmedLabel.isEmpty
            ? CustomGridRecord.derivedLabel(fromLoginURL: normalizedUrl)
            : trimmedLabel
        guard let created = upsert(
            label: label,
            loginUrl: normalizedUrl,
            allowInsecureHTTP: false,
            in: defaults
        ) else {
            return profile
        }
        return LoginProfile(
            name: profile.name,
            gridKey: created.key,
            customUrl: created.loginUrl,
            customGridLabel: trimmedLabel,
            start: profile.start,
            lastLoginMs: profile.lastLoginMs
        )
    }

    /// Resolves a user-facing grid label for a saved `LoginProfile`, checking
    /// `CustomGridStore`, then built-in grids, then `profile.customGridLabel` / `profile.customUrl`.
    static func displayLabel(
        forProfile profile: LoginProfile,
        builtInLabel: (String) -> String?,
        in defaults: UserDefaults = .standard
    ) -> String {
        if let custom = record(forKey: profile.gridKey, in: defaults) {
            return custom.label
        }
        if let builtIn = builtInLabel(profile.gridKey), !builtIn.isEmpty {
            return builtIn
        }
        let trimmedLabel = profile.customGridLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedUrl = CustomGridRecord.normalizeLoginURL(profile.customUrl)
        if !normalizedUrl.isEmpty {
            if let matched = record(forLoginURL: normalizedUrl, in: defaults) {
                return matched.label
            }
            return trimmedLabel.isEmpty
                ? CustomGridRecord.derivedLabel(fromLoginURL: normalizedUrl)
                : trimmedLabel
        }
        if !trimmedLabel.isEmpty {
            return trimmedLabel
        }
        return profile.gridKey
    }

    /// Resolves the exact grid target for manual reconnect or auto-relogin.
    /// Fails closed (returns `nil`) if `loginUrl` is empty and the grid key
    /// cannot be strictly resolved — never falls back to Agni.
    public static func resolveReconnectTarget(
        gridKey: String,
        retainedLabel: String,
        retainedLoginUrl: String,
        retainedAllowInsecureHTTP: Bool,
        builtInLookup: (String) -> (label: String, loginUrl: String)?,
        in defaults: UserDefaults = .standard
    ) -> ReconnectGridTarget? {
        let trimmedKey = gridKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { return nil }

        let trimmedUrl = retainedLoginUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLabel = retainedLabel.trimmingCharacters(in: .whitespacesAndNewlines)

        if !trimmedUrl.isEmpty {
            let customRecord = record(forKey: trimmedKey, in: defaults)
            let resolvedLabel: String
            if !trimmedLabel.isEmpty {
                resolvedLabel = trimmedLabel
            } else if let customRecord {
                resolvedLabel = customRecord.label
            } else if let builtIn = builtInLookup(trimmedKey), !builtIn.label.isEmpty {
                resolvedLabel = builtIn.label
            } else {
                resolvedLabel = CustomGridRecord.derivedLabel(fromLoginURL: trimmedUrl)
            }
            return ReconnectGridTarget(
                key: trimmedKey,
                label: resolvedLabel,
                loginUrl: trimmedUrl,
                allowInsecureHTTP: retainedAllowInsecureHTTP || (customRecord?.allowInsecureHTTP ?? false)
            )
        }

        if CustomGridRecord.isCustomGridKey(trimmedKey) {
            guard let customRecord = record(forKey: trimmedKey, in: defaults),
                  !customRecord.loginUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                return nil
            }
            return ReconnectGridTarget(
                key: customRecord.key,
                label: trimmedLabel.isEmpty ? customRecord.label : trimmedLabel,
                loginUrl: customRecord.loginUrl,
                allowInsecureHTTP: retainedAllowInsecureHTTP || customRecord.allowInsecureHTTP
            )
        }

        guard let builtIn = builtInLookup(trimmedKey) else { return nil }
        let builtInUrl = builtIn.loginUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !builtInUrl.isEmpty else { return nil }
        return ReconnectGridTarget(
            key: trimmedKey,
            label: trimmedLabel.isEmpty ? builtIn.label : trimmedLabel,
            loginUrl: builtInUrl,
            allowInsecureHTTP: retainedAllowInsecureHTTP
        )
    }
}
