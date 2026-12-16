// Linkpoint for iOS — persistent custom OpenSim grid registry & local login gate.
//
// Stores user-added OpenSim grids under unique `custom:<id>` keys so custom
// grids survive app relaunch, saved-profile switching, and session reconnect
// without ever falling back to Second Life Agni. Never stores passwords or
// credentials.

import Foundation

/// Backwards-compatible alias for `CustomGridRecord`.
public typealias CustomGrid = CustomGridRecord

/// One persisted custom OpenSim grid entry.
/// NEVER stores passwords or session credentials.
public struct CustomGridRecord: Codable, Equatable, Identifiable {
    public static let keyPrefix = "custom:"

    public let key: String
    public let label: String
    public let loginUrl: String
    public let allowInsecureHTTP: Bool
    public let buyCurrencyUrl: String?

    public var id: String { key }

    private enum CodingKeys: String, CodingKey {
        case key, label, loginUrl, allowInsecureHTTP, buyCurrencyUrl
    }

    public init(
        key: String,
        label: String,
        loginUrl: String,
        allowInsecureHTTP: Bool = false,
        buyCurrencyUrl: String? = nil
    ) {
        self.key = key
        self.label = label
        self.loginUrl = loginUrl
        self.allowInsecureHTTP = allowInsecureHTTP
        self.buyCurrencyUrl = Self.normalizeBuyCurrencyURL(buyCurrencyUrl)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        label = try container.decode(String.self, forKey: .label)
        loginUrl = try container.decode(String.self, forKey: .loginUrl)
        allowInsecureHTTP = try container.decodeIfPresent(Bool.self, forKey: .allowInsecureHTTP) ?? false
        buyCurrencyUrl = Self.normalizeBuyCurrencyURL(
            try container.decodeIfPresent(String.self, forKey: .buyCurrencyUrl)
        )
    }

    /// Trims optional buy-currency URL storage; returns `nil` when blank.
    public static func normalizeBuyCurrencyURL(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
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
    public static let legacyCustomKey = "custom"

    /// True when `key` is a unique persisted custom grid key (`custom:<id>`).
    public static func isPersistedCustomKey(_ key: String) -> Bool {
        CustomGridRecord.isCustomGridKey(key)
    }

    /// True when `key` is either the legacy `"custom"` key or a unique `custom:<id>` key.
    public static func isCustomKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed == legacyCustomKey || CustomGridRecord.isCustomGridKey(trimmed)
    }

    /// Derives a fallback display label from a login URL.
    public static func fallbackLabel(forLoginUrl rawUrl: String) -> String {
        CustomGridRecord.derivedLabel(fromLoginURL: rawUrl)
    }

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
                allowInsecureHTTP: item.allowInsecureHTTP,
                buyCurrencyUrl: item.buyCurrencyUrl
            ))
        }
        return result
    }

    /// Persists the custom grid list to `UserDefaults`.
    public static func save(_ records: [CustomGridRecord], to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    /// Convenience alias for `upsert(label:loginUrl:allowInsecureHTTP:buyCurrencyUrl:key:in:)`.
    @discardableResult
    public static func add(
        label: String,
        loginUrl: String,
        key: String? = nil,
        allowInsecureHTTP: Bool = false,
        buyCurrencyUrl: String? = nil,
        to defaults: UserDefaults = .standard
    ) -> CustomGridRecord? {
        upsert(
            label: label,
            loginUrl: loginUrl,
            allowInsecureHTTP: allowInsecureHTTP,
            buyCurrencyUrl: buyCurrencyUrl,
            key: key,
            in: defaults
        )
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
        buyCurrencyUrl: String? = nil,
        key: String? = nil,
        in defaults: UserDefaults = .standard
    ) -> CustomGridRecord? {
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedUrl = CustomGridRecord.normalizeLoginURL(loginUrl)
        let normalizedBuyCurrencyUrl = CustomGridRecord.normalizeBuyCurrencyURL(buyCurrencyUrl)
        guard !trimmedLabel.isEmpty, !normalizedUrl.isEmpty else { return nil }

        var records = load(from: defaults)
        if let explicitKey = key?.trimmingCharacters(in: .whitespacesAndNewlines),
           CustomGridRecord.isCustomGridKey(explicitKey) {
            let existingBuyCurrencyUrl = records.first(where: { $0.key == explicitKey })?.buyCurrencyUrl
            let record = CustomGridRecord(
                key: explicitKey,
                label: trimmedLabel,
                loginUrl: normalizedUrl,
                allowInsecureHTTP: allowInsecureHTTP,
                buyCurrencyUrl: normalizedBuyCurrencyUrl ?? existingBuyCurrencyUrl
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
                allowInsecureHTTP: allowInsecureHTTP,
                buyCurrencyUrl: normalizedBuyCurrencyUrl ?? existing.buyCurrencyUrl
            )
            records[index] = updated
            save(records, to: defaults)
            return updated
        }

        let created = CustomGridRecord(
            key: CustomGridRecord.makeKey(),
            label: trimmedLabel,
            loginUrl: normalizedUrl,
            allowInsecureHTTP: allowInsecureHTTP,
            buyCurrencyUrl: normalizedBuyCurrencyUrl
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

    /// Convenience alias for `record(forKey:in:)`.
    public static func grid(forKey key: String, in defaults: UserDefaults = .standard) -> CustomGridRecord? {
        record(forKey: key, in: defaults)
    }

    /// Looks up a custom grid record by normalized login URL.
    public static func record(forLoginURL loginUrl: String, in defaults: UserDefaults = .standard) -> CustomGridRecord? {
        let normalized = CustomGridRecord.normalizeLoginURL(loginUrl)
        guard !normalized.isEmpty else { return nil }
        return load(from: defaults).first {
            $0.loginUrl.caseInsensitiveCompare(normalized) == .orderedSame
        }
    }

    /// Convenience alias for `record(forLoginURL:in:)`.
    public static func grid(forLoginUrl loginUrl: String, in defaults: UserDefaults = .standard) -> CustomGridRecord? {
        record(forLoginURL: loginUrl, in: defaults)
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
            allowInsecureHTTP: allow,
            buyCurrencyUrl: existing.buyCurrencyUrl
        )
        records[index] = updated
        save(records, to: defaults)
        return updated
    }

    /// Built-in grid currency portal URLs. OpenSim and test grids intentionally
    /// have no entry so they never fall back to Second Life's LindeX portal.
    public static let builtInBuyCurrencyURLs: [String: String] = [
        "agni": "https://secondlife.com/my/lindex/buy.php",
    ]

    /// Resolves the raw `buyCurrencyUrl` configured for `gridKey`:
    /// - Custom grid keys (`custom:<id>`) read the persisted `CustomGridRecord.buyCurrencyUrl`.
    /// - Built-in grids consult `builtInBuyCurrencyURLs` (e.g. Second Life Agni).
    /// - Never falls back to Second Life's portal on OpenSim or unconfigured custom grids.
    public static func buyCurrencyURL(
        forGridKey gridKey: String,
        in defaults: UserDefaults = .standard
    ) -> String? {
        let trimmed = gridKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if CustomGridRecord.isCustomGridKey(trimmed) {
            return record(forKey: trimmed, in: defaults)?.buyCurrencyUrl
        }
        return builtInBuyCurrencyURLs[trimmed.lowercased()]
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

/// Pure-Swift grid descriptor shared by `LinkpointCore` tests and `SessionBridge`.
struct ResolvedGridDescriptor: Equatable {
    let key: String
    let label: String
    let loginUrl: String
    let origin: LocalSimulatorAutoStartPolicy.GridOrigin
}

/// Pure-Swift grid resolution across built-in grids and `CustomGridStore`,
/// with explicit `LocalSimulatorAutoStartPolicy.GridOrigin` tagging.
enum GridRegistry {
    static var builtInGrids: [ResolvedGridDescriptor] {
        var all = [
            ResolvedGridDescriptor(
                key: "agni",
                label: "Second Life (Main Grid - Agni)",
                loginUrl: "https://login.agni.lindenlab.com/cgi-bin/login.cgi",
                origin: .builtIn
            ),
            ResolvedGridDescriptor(
                key: "aditi",
                label: "Second Life Beta (Aditi)",
                loginUrl: "https://login.aditi.lindenlab.com/cgi-bin/login.cgi",
                origin: .builtIn
            ),
            ResolvedGridDescriptor(
                key: "osgrid",
                label: "OSgrid (OpenSim)",
                loginUrl: "https://login.osgrid.org/",
                origin: .builtIn
            ),
            ResolvedGridDescriptor(
                key: "kitely",
                label: "Kitely (OpenSim)",
                loginUrl: "https://login.kitely.com/",
                origin: .builtIn
            ),
            ResolvedGridDescriptor(
                key: LocalRegion.gridKey,
                label: LocalRegion.gridLabel,
                loginUrl: LocalRegion.localLoginURL,
                origin: .builtIn
            ),
        ]
        #if DEBUG
            all.append(
                ResolvedGridDescriptor(
                    key: "opensim-local",
                    label: "Local OpenSim (development)",
                    loginUrl: "http://127.0.0.1:9000/",
                    origin: .builtIn
                )
            )
        #endif
        return all
    }

    static func migratedGridKey(_ key: String) -> String {
        key == LocalRegion.legacyMockKey ? LocalRegion.gridKey : key
    }

    /// Returns `.builtIn` only when `key` matches a built-in grid key; every
    /// user-added or unknown grid resolves as `.custom`.
    static func gridOrigin(forKey key: String) -> LocalSimulatorAutoStartPolicy.GridOrigin {
        let migrated = migratedGridKey(key)
        return builtInGrids.contains { $0.key == migrated } ? .builtIn : .custom
    }

    /// Returns `.builtIn` only when both `key` and `loginUrl` match a built-in
    /// grid definition, preventing a custom grid that reuses `"local"` from
    /// inheriting built-in local privileges.
    static func gridOrigin(forKey key: String, loginUrl: String) -> LocalSimulatorAutoStartPolicy.GridOrigin {
        let migrated = migratedGridKey(key)
        let trimmedUrl = loginUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        return builtInGrids.contains { $0.key == migrated && $0.loginUrl == trimmedUrl }
            ? .builtIn
            : .custom
    }

    /// Resolves `gridKey` across built-in grids and `CustomGridStore`,
    /// optionally using `fallbackCustomUrl` when a saved profile or reconnect
    /// context carries a custom URI not yet in the store. Fails open to Agni.
    static func resolve(
        gridKey: String,
        fallbackCustomUrl: String? = nil,
        fallbackLabel: String? = nil,
        in defaults: UserDefaults = .standard
    ) -> ResolvedGridDescriptor {
        let migrated = migratedGridKey(gridKey)
        if let builtIn = builtInGrids.first(where: { $0.key == migrated }) {
            return builtIn
        }
        if let custom = CustomGridStore.record(forKey: migrated, in: defaults) {
            return ResolvedGridDescriptor(
                key: custom.key,
                label: custom.label,
                loginUrl: custom.loginUrl,
                origin: .custom
            )
        }
        if let rawFallback = fallbackCustomUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawFallback.isEmpty {
            if let matched = CustomGridStore.record(forLoginURL: rawFallback, in: defaults) {
                return ResolvedGridDescriptor(
                    key: matched.key,
                    label: matched.label,
                    loginUrl: matched.loginUrl,
                    origin: .custom
                )
            }
            let trimmedLabel = fallbackLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let label = trimmedLabel.isEmpty ? CustomGridRecord.derivedLabel(fromLoginURL: rawFallback) : trimmedLabel
            return ResolvedGridDescriptor(
                key: CustomGridRecord.isCustomGridKey(migrated) ? migrated : CustomGridStore.legacyCustomKey,
                label: label,
                loginUrl: rawFallback,
                origin: .custom
            )
        }
        return builtInGrids[0]
    }
}

/// Pure-Swift backstop validation for `SessionBridge.login` and
/// `SessionBridge.reconnectSession`, consulting `LocalSimulatorAutoStartPolicy`
/// and `LoginTransportSecurity`.
enum SessionLoginGate {
    enum LoginDecision: Equatable {
        case allow
        case reject(message: String)
    }

    enum ReconnectDecision: Equatable {
        case allow(effectivePassword: String)
        case needsPassword
        case reject(message: String)
    }

    static func validateLogin(
        gridKey: String,
        gridLabel: String,
        loginUrl: String,
        origin: LocalSimulatorAutoStartPolicy.GridOrigin,
        password: String,
        tosAccepted: Bool,
        allowInsecureHTTP: Bool = false
    ) -> LoginDecision {
        if !LocalSimulatorAutoStartPolicy.isPasswordOptional(gridKey: gridKey, origin: origin),
           password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .reject(message: "Please enter your password before logging in.")
        }
        if LocalSimulatorAutoStartPolicy.requiresTermsAcceptance(gridKey: gridKey, origin: origin),
           !tosAccepted {
            return .reject(
                message: "Please read and accept \(gridLabel)'s Terms of Service on the login screen before logging in."
            )
        }
        let transportGridKey = origin == .builtIn ? gridKey : CustomGridStore.legacyCustomKey
        if let failureMessage = LoginTransportSecurity.validateLoginURL(
            loginUrl,
            gridKey: transportGridKey,
            allowInsecureHTTP: allowInsecureHTTP
        ).failureMessage {
            return .reject(message: failureMessage)
        }
        return .allow
    }

    static func validateReconnect(
        gridKey: String,
        gridLabel: String,
        origin: LocalSimulatorAutoStartPolicy.GridOrigin,
        providedPassword: String?,
        retainedPassword: String?,
        tosAccepted: Bool
    ) -> ReconnectDecision {
        let passwordOptional = LocalSimulatorAutoStartPolicy.isPasswordOptional(
            gridKey: gridKey,
            origin: origin
        )
        let effectivePassword = (providedPassword?.isEmpty == false ? providedPassword : nil)
            ?? (retainedPassword?.isEmpty == false ? retainedPassword : nil)

        if !passwordOptional {
            guard let effectivePassword,
                  !effectivePassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .needsPassword
            }
            if LocalSimulatorAutoStartPolicy.requiresTermsAcceptance(gridKey: gridKey, origin: origin),
               !tosAccepted {
                return .reject(message: "Please accept \(gridLabel)'s Terms of Service before reconnecting.")
            }
            return .allow(effectivePassword: effectivePassword)
        }

        if LocalSimulatorAutoStartPolicy.requiresTermsAcceptance(gridKey: gridKey, origin: origin),
           !tosAccepted {
            return .reject(message: "Please accept \(gridLabel)'s Terms of Service before reconnecting.")
        }
        return .allow(effectivePassword: effectivePassword ?? "")
    }
}
