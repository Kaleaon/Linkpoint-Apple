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
public struct CustomGridRecord: Codable, Equatable, Hashable, Identifiable {
    public static let keyPrefix = "custom:"

    public let key: String
    public let label: String
    public let loginUrl: String
    public let allowInsecureHTTP: Bool
    /// s1828: per-grid unverified-TLS opt-in (Android
    /// 13c99ecc `Grid.allowInsecureTls`, official
    /// NoVerifySSLCert equivalent) for self-signed
    /// OpenSim https. Default strict; never implied
    /// by `allowInsecureHTTP`.
    public let allowInsecureTls: Bool
    public let buyCurrencyUrl: String?
    public let marketplaceUrl: String?
    public let gridNick: String?
    public let welcomeUrl: String?
    public let registerUrl: String?
    public let passwordUrl: String?
    public let helpUrl: String?
    public let economyUrl: String?

    public var id: String { key }

    private enum CodingKeys: String, CodingKey {
        case key, label, loginUrl, allowInsecureHTTP, allowInsecureTls
        case buyCurrencyUrl, marketplaceUrl
        case gridNick, welcomeUrl, registerUrl, passwordUrl, helpUrl, economyUrl
    }

    public init(
        label: String,
        loginUrl: String,
        allowInsecureHTTP: Bool = false,
        allowInsecureTls: Bool = false,
        buyCurrencyUrl: String? = nil,
        marketplaceUrl: String? = nil,
        gridNick: String? = nil,
        welcomeUrl: String? = nil,
        registerUrl: String? = nil,
        passwordUrl: String? = nil,
        helpUrl: String? = nil,
        economyUrl: String? = nil
    ) {
        self.key = key
        self.label = label
        self.loginUrl = loginUrl
        self.allowInsecureHTTP = allowInsecureHTTP
        self.allowInsecureTls = allowInsecureTls
        self.buyCurrencyUrl = Self.normalizeBuyCurrencyURL(buyCurrencyUrl)
        self.marketplaceUrl = Self.normalizeMarketplaceURL(marketplaceUrl)
        self.gridNick = Self.normalizeOptionalField(gridNick)
        self.welcomeUrl = Self.normalizeOptionalField(welcomeUrl)
        self.registerUrl = Self.normalizeOptionalField(registerUrl)
        self.passwordUrl = Self.normalizeOptionalField(passwordUrl)
        self.helpUrl = Self.normalizeOptionalField(helpUrl)
        self.economyUrl = Self.normalizeOptionalField(economyUrl)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        label = try container.decode(String.self, forKey: .label)
        loginUrl = try container.decode(String.self, forKey: .loginUrl)
        allowInsecureHTTP = try container.decodeIfPresent(Bool.self, forKey: .allowInsecureHTTP) ?? false
        // Records persisted before s1828 have no key: strict.
        allowInsecureTls = try container.decodeIfPresent(Bool.self, forKey: .allowInsecureTls) ?? false
        buyCurrencyUrl = Self.normalizeBuyCurrencyURL(
            try container.decodeIfPresent(String.self, forKey: .buyCurrencyUrl)
        )
        marketplaceUrl = Self.normalizeMarketplaceURL(
            try container.decodeIfPresent(String.self, forKey: .marketplaceUrl)
        )
        gridNick = Self.normalizeOptionalField(
            try container.decodeIfPresent(String.self, forKey: .gridNick)
        )
        welcomeUrl = Self.normalizeOptionalField(
            try container.decodeIfPresent(String.self, forKey: .welcomeUrl)
        )
        registerUrl = Self.normalizeOptionalField(
            try container.decodeIfPresent(String.self, forKey: .registerUrl)
        )
        passwordUrl = Self.normalizeOptionalField(
            try container.decodeIfPresent(String.self, forKey: .passwordUrl)
        )
        helpUrl = Self.normalizeOptionalField(
            try container.decodeIfPresent(String.self, forKey: .helpUrl)
        )
        economyUrl = Self.normalizeOptionalField(
            try container.decodeIfPresent(String.self, forKey: .economyUrl)
        )
    }

    /// Trims optional string fields; returns `nil` when blank.
    public static func normalizeOptionalField(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
    }

    /// Trims optional buy-currency URL storage; returns `nil` when blank.
    public static func normalizeBuyCurrencyURL(_ raw: String?) -> String? {
        normalizeOptionalField(raw)
    }

    /// Trims optional marketplace URL storage; returns `nil` when blank.
    public static func normalizeMarketplaceURL(_ raw: String?) -> String? {
        normalizeOptionalField(raw)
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
                allowInsecureTls: item.allowInsecureTls,
                buyCurrencyUrl: item.buyCurrencyUrl,
                marketplaceUrl: item.marketplaceUrl,
                gridNick: item.gridNick,
                welcomeUrl: item.welcomeUrl,
                registerUrl: item.registerUrl,
                passwordUrl: item.passwordUrl,
                helpUrl: item.helpUrl,
                economyUrl: item.economyUrl
            ))
        }
        return result
    }

    /// Persists the custom grid list to `UserDefaults`.
    public static func save(_ records: [CustomGridRecord], to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    /// Convenience alias for `upsert(label:loginUrl:allowInsecureHTTP:buyCurrencyUrl:gridNick:welcomeUrl:registerUrl:passwordUrl:helpUrl:economyUrl:preserveExistingMetadata:key:in:)`.
    @discardableResult
    public static func add(
        label: String,
        loginUrl: String,
        key: String? = nil,
        allowInsecureHTTP: Bool = false,
        allowInsecureTls: Bool? = nil,
        buyCurrencyUrl: String? = nil,
        marketplaceUrl: String? = nil,
        gridNick: String? = nil,
        welcomeUrl: String? = nil,
        registerUrl: String? = nil,
        passwordUrl: String? = nil,
        helpUrl: String? = nil,
        economyUrl: String? = nil,
        preserveExistingMetadata: Bool = true,
        to defaults: UserDefaults = .standard
    ) -> CustomGridRecord? {
        upsert(
            label: label,
            loginUrl: loginUrl,
            allowInsecureHTTP: allowInsecureHTTP,
            allowInsecureTls: allowInsecureTls,
            buyCurrencyUrl: buyCurrencyUrl,
            marketplaceUrl: marketplaceUrl,
            gridNick: gridNick,
            welcomeUrl: welcomeUrl,
            registerUrl: registerUrl,
            passwordUrl: passwordUrl,
            helpUrl: helpUrl,
            economyUrl: economyUrl,
            preserveExistingMetadata: preserveExistingMetadata,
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
    /// - When `preserveExistingMetadata` is `true`, `nil` metadata arguments preserve
    ///   previously stored metadata on an existing record; when `false`, passed values
    ///   replace stored metadata in full (used when refreshing `/get_grid_info`).
    @discardableResult
    public static func upsert(
        label: String,
        loginUrl: String,
        allowInsecureHTTP: Bool = false,
        allowInsecureTls: Bool? = nil,
        buyCurrencyUrl: String? = nil,
        marketplaceUrl: String? = nil,
        gridNick: String? = nil,
        welcomeUrl: String? = nil,
        registerUrl: String? = nil,
        passwordUrl: String? = nil,
        helpUrl: String? = nil,
        economyUrl: String? = nil,
        preserveExistingMetadata: Bool = true,
        key: String? = nil,
        in defaults: UserDefaults = .standard
    ) -> CustomGridRecord? {
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedUrl = CustomGridRecord.normalizeLoginURL(loginUrl)
        let normalizedBuyCurrencyUrl = CustomGridRecord.normalizeBuyCurrencyURL(buyCurrencyUrl)
        let normalizedMarketplaceUrl = CustomGridRecord.normalizeMarketplaceURL(marketplaceUrl)
        let normalizedGridNick = CustomGridRecord.normalizeOptionalField(gridNick)
        let normalizedWelcomeUrl = CustomGridRecord.normalizeOptionalField(welcomeUrl)
        let normalizedRegisterUrl = CustomGridRecord.normalizeOptionalField(registerUrl)
        let normalizedPasswordUrl = CustomGridRecord.normalizeOptionalField(passwordUrl)
        let normalizedHelpUrl = CustomGridRecord.normalizeOptionalField(helpUrl)
        let normalizedEconomyUrl = CustomGridRecord.normalizeOptionalField(economyUrl)
        guard !trimmedLabel.isEmpty, !normalizedUrl.isEmpty else { return nil }

        func merged(_ incoming: String?, existing: String?) -> String? {
            if let incoming { return incoming }
            return preserveExistingMetadata ? existing : nil
        }

        var records = load(from: defaults)
        if let explicitKey = key?.trimmingCharacters(in: .whitespacesAndNewlines),
           CustomGridRecord.isCustomGridKey(explicitKey) {
            let existing = records.first(where: { $0.key == explicitKey })
            let record = CustomGridRecord(
                key: explicitKey,
                label: trimmedLabel,
                loginUrl: normalizedUrl,
                allowInsecureHTTP: allowInsecureHTTP,
                allowInsecureTls: allowInsecureTls
                    ?? existing?.allowInsecureTls ?? false,
                buyCurrencyUrl: normalizedBuyCurrencyUrl ?? existing?.buyCurrencyUrl,
                marketplaceUrl: normalizedMarketplaceUrl ?? existing?.marketplaceUrl,
                gridNick: merged(normalizedGridNick, existing: existing?.gridNick),
                welcomeUrl: merged(normalizedWelcomeUrl, existing: existing?.welcomeUrl),
                registerUrl: merged(normalizedRegisterUrl, existing: existing?.registerUrl),
                passwordUrl: merged(normalizedPasswordUrl, existing: existing?.passwordUrl),
                helpUrl: merged(normalizedHelpUrl, existing: existing?.helpUrl),
                economyUrl: merged(normalizedEconomyUrl, existing: existing?.economyUrl)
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
                allowInsecureTls: allowInsecureTls
                    ?? existing.allowInsecureTls,
                buyCurrencyUrl: normalizedBuyCurrencyUrl ?? existing.buyCurrencyUrl,
                marketplaceUrl: normalizedMarketplaceUrl ?? existing.marketplaceUrl,
                gridNick: merged(normalizedGridNick, existing: existing.gridNick),
                welcomeUrl: merged(normalizedWelcomeUrl, existing: existing.welcomeUrl),
                registerUrl: merged(normalizedRegisterUrl, existing: existing.registerUrl),
                passwordUrl: merged(normalizedPasswordUrl, existing: existing.passwordUrl),
                helpUrl: merged(normalizedHelpUrl, existing: existing.helpUrl),
                economyUrl: merged(normalizedEconomyUrl, existing: existing.economyUrl)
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
            allowInsecureTls: allowInsecureTls ?? false,
            buyCurrencyUrl: normalizedBuyCurrencyUrl,
            marketplaceUrl: normalizedMarketplaceUrl,
            gridNick: normalizedGridNick,
            welcomeUrl: normalizedWelcomeUrl,
            registerUrl: normalizedRegisterUrl,
            passwordUrl: normalizedPasswordUrl,
            helpUrl: normalizedHelpUrl,
            economyUrl: normalizedEconomyUrl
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

    /// Parsed lowercased hostname and optional port extracted from a SLurl
    /// authority (`host[:port]`) or full login URL (`https://host[:port]/...`).
    public struct ParsedHostAuthority: Equatable {
        public let host: String
        public let port: Int?
        public let defaultPort: Int?

        public init(host: String, port: Int? = nil, defaultPort: Int? = nil) {
            self.host = host
            self.port = port
            self.defaultPort = defaultPort
        }
    }

    /// Extracts a normalized lowercased hostname and optional port from a bare
    /// authority (`grid.example.org:8002`) or full URL (`https://grid.example.org:8002/`).
    public static func parsedHostAuthority(from raw: String) -> ParsedHostAuthority? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let hasScheme = trimmed.contains("://")
        let candidate = hasScheme ? trimmed : "https://\(trimmed)"
        guard let components = URLComponents(string: candidate),
              var host = components.host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !host.isEmpty
        else {
            return nil
        }

        if host.hasPrefix("["), host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        if host.hasSuffix(".") {
            host.removeLast()
        }
        guard !host.isEmpty else { return nil }
        if !host.contains(":"),
           host.split(separator: ".", omittingEmptySubsequences: false).contains(where: { $0.isEmpty }) {
            return nil
        }

        let defaultPort: Int?
        if hasScheme {
            switch components.scheme?.lowercased() {
            case "https":
                defaultPort = 443
            case "http":
                defaultPort = 80
            default:
                defaultPort = nil
            }
        } else {
            defaultPort = nil
        }

        return ParsedHostAuthority(host: host, port: components.port, defaultPort: defaultPort)
    }

    /// Returns `true` when `rawHost` (exact host or dot-delimited subdomain,
    /// respecting any explicit port) matches the normalized host/port of `loginUrl`.
    public static func hostAuthorityMatches(_ rawHost: String, loginUrl: String) -> Bool {
        guard let query = parsedHostAuthority(from: rawHost),
              let target = parsedHostAuthority(from: loginUrl)
        else {
            return false
        }
        guard portsCompatible(query: query, target: target) else { return false }
        return query.host == target.host || isSubdomainMatch(query.host, target.host)
    }

    /// Looks up all persisted custom grid records matching a normalized SLurl
    /// host (and optional port). Exact host matches take precedence over
    /// subdomain matches so a more specific saved grid is not shadowed by a
    /// parent domain.
    public static func records(matchingHost rawHost: String, in defaults: UserDefaults = .standard) -> [CustomGridRecord] {
        guard let query = parsedHostAuthority(from: rawHost) else { return [] }
        var exactMatches: [CustomGridRecord] = []
        var subdomainMatches: [CustomGridRecord] = []

        for record in load(from: defaults) {
            guard let target = parsedHostAuthority(from: record.loginUrl),
                  portsCompatible(query: query, target: target)
            else {
                continue
            }
            if query.host == target.host {
                exactMatches.append(record)
            } else if isSubdomainMatch(query.host, target.host) {
                subdomainMatches.append(record)
            }
        }

        return exactMatches.isEmpty ? subdomainMatches : exactMatches
    }

    private static func portsCompatible(query: ParsedHostAuthority, target: ParsedHostAuthority) -> Bool {
        guard let queryPort = query.port else { return true }
        if let targetPort = target.port {
            return queryPort == targetPort
        }
        return queryPort == target.defaultPort
    }

    private static func isSubdomainMatch(_ lhs: String, _ rhs: String) -> Bool {
        guard !isIPAddress(lhs), !isIPAddress(rhs),
              lhs.contains("."), rhs.contains(".")
        else {
            return false
        }
        return lhs.hasSuffix(".\(rhs)") || rhs.hasSuffix(".\(lhs)")
    }

    private static func isIPAddress(_ host: String) -> Bool {
        if host.contains(":") { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { segment in
            !segment.isEmpty && segment.allSatisfy(\.isASCII) && segment.allSatisfy(\.isNumber)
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
            allowInsecureHTTP: allow,
            allowInsecureTls: existing.allowInsecureTls,
            buyCurrencyUrl: existing.buyCurrencyUrl,
            marketplaceUrl: existing.marketplaceUrl,
            gridNick: existing.gridNick,
            welcomeUrl: existing.welcomeUrl,
            registerUrl: existing.registerUrl,
            passwordUrl: existing.passwordUrl,
            helpUrl: existing.helpUrl,
            economyUrl: existing.economyUrl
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

    /// Built-in grid Marketplace URLs. OpenSim and test grids intentionally have
    /// no entry so they never fall back to Second Life Marketplace.
    public static let builtInMarketplaceURLs: [String: String] = [
        "agni": MarketplacePolicy.secondLifeMarketplaceURLString,
        "aditi": MarketplacePolicy.secondLifeMarketplaceURLString,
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

    /// Resolves the raw `marketplaceUrl` configured for `gridKey`:
    /// - Custom grid keys (`custom:<id>`) read the persisted `CustomGridRecord.marketplaceUrl`.
    /// - Built-in Second Life grids (`agni` / `aditi`) consult `builtInMarketplaceURLs`.
    /// - Never falls back to `secondlife.com` on OpenSim or unconfigured custom grids.
    public static func marketplaceURL(
        forGridKey gridKey: String,
        in defaults: UserDefaults = .standard
    ) -> String? {
        let trimmed = gridKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if CustomGridRecord.isCustomGridKey(trimmed) {
            return record(forKey: trimmed, in: defaults)?.marketplaceUrl
        }
        return builtInMarketplaceURLs[trimmed.lowercased()]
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

/// Result of resolving a SLurl/hop grid host authority across built-in grids
/// and persisted `CustomGridStore` records.
public enum GridHostResolution: Equatable {
    case builtIn(key: String)
    case custom(CustomGridRecord)
    case ambiguous([CustomGridRecord])
    case unknown(host: String)
}

/// Pure-Swift grid resolution across built-in grids and `CustomGridStore`,
/// with explicit `LocalSimulatorAutoStartPolicy.GridOrigin` tagging.
enum GridRegistry {
    /// Fail-closed decision for whether an in-session teleport destination's
    /// `gridHost` targets the currently connected grid or requires a cross-grid
    /// logout handoff.
    enum SessionTeleportHostDecision: Equatable {
        case sameGrid
        case crossGrid(resolution: GridHostResolution)
    }

    /// Resolves a SLurl/hop grid authority across built-in domains (via pure
    /// `SlurlParser.matchKnownGridKey`) and saved `CustomGridStore` records.
    static func resolveHost(
        _ gridHost: String?,
        in defaults: UserDefaults = .standard
    ) -> GridHostResolution {
        let trimmed = gridHost?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else {
            return .unknown(host: "")
        }
        if let builtInKey = SlurlParser.matchKnownGridKey(trimmed) {
            return .builtIn(key: builtInKey)
        }
        let matches = CustomGridStore.records(matchingHost: trimmed, in: defaults)
        if matches.count == 1 {
            return .custom(matches[0])
        }
        if matches.count > 1 {
            return .ambiguous(matches)
        }
        return .unknown(host: trimmed)
    }

    /// Evaluates whether `gridHost` matches the currently connected session
    /// grid. Returns `.sameGrid` only when `gridHost` is absent/empty or
    /// unambiguously resolves to the active grid; fails closed otherwise.
    static func evaluateSessionTeleportHost(
        _ gridHost: String?,
        activeGridKey: String,
        activeGridLoginUrl: String,
        in defaults: UserDefaults = .standard
    ) -> SessionTeleportHostDecision {
        let trimmedHost = gridHost?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedHost.isEmpty else {
            return .sameGrid
        }

        let normalizedActiveKey = migratedGridKey(activeGridKey.trimmingCharacters(in: .whitespacesAndNewlines))
        let trimmedActiveUrl = activeGridLoginUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolution = resolveHost(trimmedHost, in: defaults)

        switch resolution {
        case .builtIn(let targetKey):
            return normalizedActiveKey == targetKey ? .sameGrid : .crossGrid(resolution: resolution)
        case .custom(let record):
            if normalizedActiveKey == record.key {
                return .sameGrid
            }
            if !trimmedActiveUrl.isEmpty,
               CustomGridStore.hostAuthorityMatches(trimmedHost, loginUrl: trimmedActiveUrl) {
                return .sameGrid
            }
            return .crossGrid(resolution: resolution)
        case .ambiguous:
            return .crossGrid(resolution: resolution)
        case .unknown(let host):
            if !trimmedActiveUrl.isEmpty,
               CustomGridStore.hostAuthorityMatches(host, loginUrl: trimmedActiveUrl) {
                return .sameGrid
            }
            if let activeBuiltIn = builtInGrids.first(where: { $0.key == normalizedActiveKey }),
               CustomGridStore.hostAuthorityMatches(host, loginUrl: activeBuiltIn.loginUrl) {
                return .sameGrid
            }
            return .crossGrid(resolution: resolution)
        }
    }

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

/// Outcome of resolving an SLurl or `hop://` destination's `gridHost`
/// against built-in domains and persisted `CustomGridStore` entries.
public enum SlurlGridResolution: Equatable, Hashable {
    /// The SLurl did not specify a grid authority (e.g. `secondlife://Ahern/128/128/30`).
    case unspecified
    /// The SLurl host matched a built-in grid key (`agni`, `aditi`, `osgrid`, `kitely`).
    case builtIn(gridKey: String)
    /// The SLurl host matched a persisted custom grid record in `CustomGridStore`.
    case custom(CustomGridRecord)
    /// The SLurl specified a host that matched neither built-in nor saved custom grids.
    case unrecognized(host: String)

    /// Resolved grid key when matched to a built-in or saved custom grid; `nil` otherwise.
    public var matchedGridKey: String? {
        switch self {
        case .builtIn(let key):
            return key
        case .custom(let record):
            return record.key
        case .unspecified, .unrecognized:
            return nil
        }
    }

    /// The unrecognized host string when resolution failed closed; `nil` otherwise.
    public var unrecognizedHost: String? {
        if case .unrecognized(let host) = self {
            return host
        }
        return nil
    }

    /// True when the SLurl named a grid host that is not recognized.
    public var isUnrecognized: Bool {
        unrecognizedHost != nil
    }
}

/// Mismatch state between a custom-start SLurl's `gridHost` and the active login grid.
public enum SlurlGridMismatch: Equatable, Hashable {
    /// The SLurl targets an unrecognized grid host not yet saved in `CustomGridStore`.
    case unrecognizedHost(String)
    /// The SLurl targets a recognized grid (`expectedGridKey`) that differs from the selected grid.
    case mismatchedGrid(host: String, expectedGridKey: String)

    /// The host authority named by the SLurl.
    public var host: String {
        switch self {
        case .unrecognizedHost(let host), .mismatchedGrid(let host, _):
            return host
        }
    }
}

/// Prefill candidate derived from an unrecognized `hop://` host for the custom grid form.
/// Always proposes `https://` — never silently downgrades to cleartext `http://`.
public struct SlurlCustomGridPrefill: Equatable {
    public let label: String
    public let loginUrl: String

    public init(label: String, loginUrl: String) {
        self.label = label
        self.loginUrl = loginUrl
    }
}

/// Unified, pure-Swift SLurl `gridHost` resolver shared by deep-link ingestion
/// (`SessionLifecycleStore`), login validation (`LoginFormValidator`), and `LoginView`.
///
/// Checks built-in domains first via `SlurlParser.matchKnownGridKey`, then matches
/// normalized hostname and optional port against persisted `CustomGridStore` entries,
/// preferring an exact host-and-port match over a host-only match.
public enum SlurlGridResolver {
    /// Normalized host authority (`host` lowercased, trailing DNS root dot removed,
    /// IPv6 brackets stripped) plus optional validated TCP port (`1...65535`).
    public struct NormalizedHostAuthority: Equatable, Hashable {
        public let host: String
        public let port: Int?

        public init(host: String, port: Int? = nil) {
            self.host = host
            self.port = port
        }
    }

    /// Parses and normalizes a bare authority string (`host`, `host:port`,
    /// `[ipv6]`, `[ipv6]:port`, or bare IPv6 literal).
    public static func normalizedAuthority(from rawAuthority: String) -> NormalizedHostAuthority? {
        let trimmed = rawAuthority.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let rawHost: String
        let port: Int?

        if trimmed.hasPrefix("[") {
            guard let closeBracket = trimmed.firstIndex(of: "]") else { return nil }
            rawHost = String(trimmed[trimmed.index(after: trimmed.startIndex) ..< closeBracket])
            let remainder = trimmed[trimmed.index(after: closeBracket)...]
            if remainder.isEmpty {
                port = nil
            } else if remainder.hasPrefix(":") {
                guard let parsedPort = parsePort(String(remainder.dropFirst())) else { return nil }
                port = parsedPort
            } else {
                return nil
            }
        } else {
            let colonCount = trimmed.filter { $0 == ":" }.count
            if colonCount == 0 {
                rawHost = trimmed
                port = nil
            } else if colonCount == 1, let colon = trimmed.firstIndex(of: ":") {
                rawHost = String(trimmed[..<colon])
                guard let parsedPort = parsePort(String(trimmed[trimmed.index(after: colon)...])) else {
                    return nil
                }
                port = parsedPort
            } else {
                // Unbracketed IPv6 literal (e.g. `2001:db8::1` or `::1`).
                rawHost = trimmed
                port = nil
            }
        }

        guard let host = normalizeHost(rawHost) else { return nil }
        return NormalizedHostAuthority(host: host, port: port)
    }

    /// Parses a normalized host, explicit port, and scheme default port from a grid login URL.
    private static func normalizedEndpoint(
        fromLoginURL rawUrl: String
    ) -> (host: String, port: Int?, defaultPort: Int?)? {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let rawHost = components.host,
              let host = normalizeHost(rawHost)
        else {
            return nil
        }
        let scheme = components.scheme?.lowercased()
        let defaultPort: Int?
        switch scheme {
        case "https":
            defaultPort = 443
        case "http":
            defaultPort = 80
        default:
            defaultPort = nil
        }
        return (host: host, port: components.port, defaultPort: defaultPort)
    }

    private static func parsePort(_ rawPort: String) -> Int? {
        guard !rawPort.isEmpty,
              rawPort.allSatisfy(\.isASCII),
              rawPort.allSatisfy(\.isNumber),
              let value = Int(rawPort),
              (1 ... 65535).contains(value)
        else {
            return nil
        }
        return value
    }

    private static func normalizeHost(_ rawHost: String) -> String? {
        var host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host.hasPrefix("[") && host.hasSuffix("]") && host.count >= 2 {
            host = String(host.dropFirst().dropLast())
        }
        guard !host.isEmpty else { return nil }

        // IPv6 literals contain colons and do not use DNS root-dot label rules.
        if host.contains(":") {
            return host
        }

        if host.hasSuffix(".") {
            host.removeLast()
        }
        guard !host.isEmpty,
              !host.split(separator: ".", omittingEmptySubsequences: false).contains(where: { $0.isEmpty })
        else {
            return nil
        }
        return host
    }

    /// Resolves `gridHost` against built-in domains first, then against `customGrids`.
    public static func resolve(
        gridHost: String?,
        customGrids: [CustomGridRecord]
    ) -> SlurlGridResolution {
        guard let trimmed = gridHost?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return .unspecified
        }

        if let builtInKey = SlurlParser.matchKnownGridKey(trimmed) {
            return .builtIn(gridKey: builtInKey)
        }

        if let query = normalizedAuthority(from: trimmed) {
            var hostOnlyMatch: CustomGridRecord?
            for record in customGrids {
                guard let endpoint = normalizedEndpoint(fromLoginURL: record.loginUrl),
                      endpoint.host == query.host
                else {
                    continue
                }
                let exactPortMatch: Bool
                if let queryPort = query.port {
                    exactPortMatch = (endpoint.port == queryPort)
                        || (endpoint.port == nil && endpoint.defaultPort == queryPort)
                } else {
                    exactPortMatch = (endpoint.port == nil)
                }
                if exactPortMatch {
                    return .custom(record)
                }
                if hostOnlyMatch == nil {
                    hostOnlyMatch = record
                }
            }
            if let hostOnlyMatch {
                return .custom(hostOnlyMatch)
            }
        }

        return .unrecognized(host: trimmed)
    }

    /// Resolves `gridHost` against built-in domains first, then against persisted
    /// `CustomGridStore` entries in `defaults`.
    public static func resolve(
        gridHost: String?,
        in defaults: UserDefaults = .standard
    ) -> SlurlGridResolution {
        resolve(gridHost: gridHost, customGrids: CustomGridStore.load(from: defaults))
    }

    /// Resolves a parsed `SlurlDestination`'s `gridHost` against built-in domains and `customGrids`.
    static func resolve(
        destination: SlurlDestination?,
        customGrids: [CustomGridRecord]
    ) -> SlurlGridResolution {
        resolve(gridHost: destination?.gridHost, customGrids: customGrids)
    }

    /// Resolves a parsed `SlurlDestination`'s `gridHost` against built-in domains and `CustomGridStore`.
    static func resolve(
        destination: SlurlDestination?,
        in defaults: UserDefaults = .standard
    ) -> SlurlGridResolution {
        resolve(gridHost: destination?.gridHost, in: defaults)
    }

    /// Checks whether `destination` targets an unrecognized grid host or a recognized
    /// grid that does not match `activeGridKey`.
    static func mismatch(
        for destination: SlurlDestination?,
        activeGridKey: String,
        customGrids: [CustomGridRecord]
    ) -> SlurlGridMismatch? {
        guard let destination,
              let rawHost = destination.gridHost?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawHost.isEmpty
        else {
            return nil
        }

        let normalizedActiveKey = GridRegistry.migratedGridKey(activeGridKey)
        switch resolve(gridHost: rawHost, customGrids: customGrids) {
        case .unspecified:
            return nil
        case .builtIn(let expectedKey):
            return normalizedActiveKey == expectedKey
                ? nil
                : .mismatchedGrid(host: rawHost, expectedGridKey: expectedKey)
        case .custom(let record):
            return normalizedActiveKey == record.key
                ? nil
                : .mismatchedGrid(host: rawHost, expectedGridKey: record.key)
        case .unrecognized(let host):
            return .unrecognizedHost(host)
        }
    }

    /// Checks whether `destination` targets an unrecognized or mismatched grid host
    /// using persisted `CustomGridStore` entries from `defaults`.
    static func mismatch(
        for destination: SlurlDestination?,
        activeGridKey: String,
        in defaults: UserDefaults = .standard
    ) -> SlurlGridMismatch? {
        mismatch(
            for: destination,
            activeGridKey: activeGridKey,
            customGrids: CustomGridStore.load(from: defaults)
        )
    }

    /// Builds a prefill candidate (derived display label + `https://` login URI)
    /// for an unrecognized `hop://` host. Never emits cleartext `http://`.
    public static func prefillCustomGrid(forHost rawHost: String) -> SlurlCustomGridPrefill? {
        guard let normalized = normalizedAuthority(from: rawHost) else {
            return nil
        }
        let hostComponent = normalized.host.contains(":")
            ? "[\(normalized.host)]"
            : normalized.host
        let authority = normalized.port.map { "\(hostComponent):\($0)" } ?? hostComponent
        let loginUrl = "https://\(authority)/"
        guard LoginTransportSecurity.validateLoginURL(
            loginUrl,
            gridKey: CustomGridStore.legacyCustomKey,
            allowInsecureHTTP: false
        ).isAllowed else {
            return nil
        }
        return SlurlCustomGridPrefill(
            label: normalized.host,
            loginUrl: loginUrl
        )
    }

    /// Formats a `SlurlDestination` for the login screen's custom start text field.
    /// Preserves `hop://<gridHost>/...` when `gridHost` is present so live parsing
    /// retains grid authority context; uses `Region/x/y/z` otherwise.
    static func editableInput(for destination: SlurlDestination) -> String {
        guard let host = destination.gridHost?.trimmingCharacters(in: .whitespacesAndNewlines),
              !host.isEmpty
        else {
            return destination.toCoordinatePath()
        }
        let encodedRegion = destination.region.replacingOccurrences(of: " ", with: "%20")
        return "hop://\(host)/\(encodedRegion)/\(destination.x)/\(destination.y)/\(destination.z)"
    }
}
