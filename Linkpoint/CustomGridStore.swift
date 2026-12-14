// Linkpoint for iOS — persistent custom OpenSim grid registry,
// grid resolution with GridOrigin tagging, and pure-Swift login/reconnect
// gate helpers shared between LinkpointCore and SessionBridge.
//
// Passwords and secrets are NEVER stored in CustomGridStore.

import Foundation

/// One user-added custom OpenSim grid persisted in `CustomGridStore`.
/// Never contains passwords or secrets.
struct CustomGrid: Codable, Equatable, Identifiable {
    var id: String { key }
    let key: String
    let label: String
    let loginUrl: String

    init(key: String, label: String, loginUrl: String) {
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.loginUrl = loginUrl.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Persistent registry of user-added custom OpenSim grids backed by
/// `UserDefaults` (JSON array, mirroring `LoginProfileStore`).
///
/// Fail-open: missing or corrupt `UserDefaults` data decodes as an empty
/// list without throwing or crashing. Passwords and secrets are never
/// stored here.
enum CustomGridStore {
    static let defaultsKey = "linkpoint.customGrids"
    static let legacyCustomKey = "custom"
    static let keyPrefix = "custom:"

    /// True for any custom grid key (either the legacy `"custom"` key or
    /// a persisted `"custom:<uuid>"` key).
    static func isCustomKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed == legacyCustomKey || isPersistedCustomKey(trimmed)
    }

    /// True for a unique persisted custom grid key (`"custom:<non-empty>"`).
    static func isPersistedCustomKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix(keyPrefix) && trimmed.count > keyPrefix.count
    }

    /// Generates a unique custom grid key (`custom:<uuid>`).
    static func makeKey() -> String {
        "\(keyPrefix)\(UUID().uuidString.lowercased())"
    }

    /// Loads all valid custom grids from `defaults`.
    /// Fail-open: returns `[]` on missing or corrupt data, trims fields,
    /// drops invalid/blank entries, and deduplicates by key.
    static func load(from defaults: UserDefaults = .standard) -> [CustomGrid] {
        guard
            let data = defaults.data(forKey: defaultsKey),
            let decoded = try? JSONDecoder().decode([CustomGrid].self, from: data)
        else {
            return []
        }
        var seen = Set<String>()
        var result: [CustomGrid] = []
        for entry in decoded {
            let sanitized = CustomGrid(
                key: entry.key,
                label: entry.label,
                loginUrl: entry.loginUrl
            )
            guard isPersistedCustomKey(sanitized.key),
                  !sanitized.label.isEmpty,
                  !sanitized.loginUrl.isEmpty,
                  seen.insert(sanitized.key).inserted else {
                continue
            }
            result.append(sanitized)
        }
        return result
    }

    /// Persists the given custom grids to `defaults`.
    static func save(_ grids: [CustomGrid], to defaults: UserDefaults = .standard) {
        var seen = Set<String>()
        var sanitizedGrids: [CustomGrid] = []
        for entry in grids {
            let sanitized = CustomGrid(
                key: entry.key,
                label: entry.label,
                loginUrl: entry.loginUrl
            )
            guard isPersistedCustomKey(sanitized.key),
                  !sanitized.label.isEmpty,
                  !sanitized.loginUrl.isEmpty,
                  seen.insert(sanitized.key).inserted else {
                continue
            }
            sanitizedGrids.append(sanitized)
        }
        guard let data = try? JSONEncoder().encode(sanitizedGrids) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    /// Adds (or updates by key) a custom grid and persists it to `defaults`.
    /// Returns `nil` when `label` or `loginUrl` is blank.
    @discardableResult
    static func add(
        label: String,
        loginUrl: String,
        key: String? = nil,
        to defaults: UserDefaults = .standard
    ) -> CustomGrid? {
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUrl = loginUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLabel.isEmpty, !trimmedUrl.isEmpty else { return nil }

        let resolvedKey: String
        if let provided = key, isPersistedCustomKey(provided) {
            resolvedKey = provided.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            resolvedKey = makeKey()
        }

        let created = CustomGrid(key: resolvedKey, label: trimmedLabel, loginUrl: trimmedUrl)
        var grids = load(from: defaults).filter { $0.key != created.key }
        grids.append(created)
        save(grids, to: defaults)
        return created
    }

    /// Removes the custom grid with the given key and returns the remaining list.
    @discardableResult
    static func remove(key: String, from defaults: UserDefaults = .standard) -> [CustomGrid] {
        let remaining = load(from: defaults).filter { $0.key != key }
        save(remaining, to: defaults)
        return remaining
    }

    /// Looks up a custom grid by its unique key.
    static func grid(forKey key: String, in defaults: UserDefaults = .standard) -> CustomGrid? {
        load(from: defaults).first { $0.key == key }
    }

    /// Looks up a custom grid by its trimmed login URI (case-insensitive).
    static func grid(forLoginUrl loginUrl: String, in defaults: UserDefaults = .standard) -> CustomGrid? {
        let target = loginUrl.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !target.isEmpty else { return nil }
        return load(from: defaults).first { $0.loginUrl.lowercased() == target }
    }

    /// Derives a fallback display label from a login URI when migrating a
    /// legacy `"custom"` profile that had no stored display name.
    static func fallbackLabel(forLoginUrl loginUrl: String) -> String {
        let trimmed = loginUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if let host = URLComponents(string: trimmed)?.host, !host.isEmpty {
            return host
        }
        return "Custom Grid"
    }

    /// Migrates a legacy saved profile (`gridKey == "custom"` with a non-empty
    /// `customUrl`) into `CustomGridStore`, returning the updated profile with
    /// the persisted `custom:<uuid>` key. Profiles that are not legacy custom
    /// entries are returned unchanged.
    static func migrateLegacyCustomProfile(
        _ profile: LoginProfile,
        in defaults: UserDefaults = .standard
    ) -> LoginProfile {
        guard profile.gridKey == legacyCustomKey else { return profile }
        let trimmedUrl = profile.customUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUrl.isEmpty else { return profile }

        let targetGrid: CustomGrid
        if let existing = grid(forLoginUrl: trimmedUrl, in: defaults) {
            targetGrid = existing
        } else if let created = add(
            label: fallbackLabel(forLoginUrl: trimmedUrl),
            loginUrl: trimmedUrl,
            to: defaults
        ) {
            targetGrid = created
        } else {
            return profile
        }

        return LoginProfile(
            name: profile.name,
            gridKey: targetGrid.key,
            customUrl: targetGrid.loginUrl,
            start: profile.start,
            lastLoginMs: profile.lastLoginMs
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
        if let custom = CustomGridStore.grid(forKey: migrated, in: defaults) {
            return ResolvedGridDescriptor(
                key: custom.key,
                label: custom.label,
                loginUrl: custom.loginUrl,
                origin: .custom
            )
        }
        if let rawFallback = fallbackCustomUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawFallback.isEmpty {
            if let matched = CustomGridStore.grid(forLoginUrl: rawFallback, in: defaults) {
                return ResolvedGridDescriptor(
                    key: matched.key,
                    label: matched.label,
                    loginUrl: matched.loginUrl,
                    origin: .custom
                )
            }
            let trimmedLabel = fallbackLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let label = trimmedLabel.isEmpty ? CustomGridStore.fallbackLabel(forLoginUrl: rawFallback) : trimmedLabel
            return ResolvedGridDescriptor(
                key: CustomGridStore.isPersistedCustomKey(migrated) ? migrated : CustomGridStore.legacyCustomKey,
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
