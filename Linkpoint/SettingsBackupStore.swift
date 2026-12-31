// Linkpoint for iOS — portable settings backup codec and selective restore engine.
//
// Exports and selectively restores Linkpoint's non-secret user configuration as a
// versioned, self-describing JSON bundle:
// - Global settings: `CustomGridStore` (`linkpoint.customGrids`) and
//   `LoginProfileStore` (`linkpoint.loginProfiles`).
// - Per-account preference domains: all 12 `AccountUserDefaults` /
//   `AccountJSONPreferences` domains (`animesh`, `cache`, `cmdline`,
//   `graphicsRender`, `inventory.favourites`, `linden_spend_guardrails_v1`,
//   `linden_spend_ledger_v1`, `lod`, `login.destination_privacy`, `macros`,
//   `omnifilter`, and `textmode`).
// - Per-account preset and settings files: `AccountFileStore`-backed text and
//   JSON files under `Application Support/linkpoint/<category>/<account>/`.
//
// Security & privacy guardrails:
// - Never reads, exports, or imports Keychain secrets (`linkpoint.saved-password`,
//   `linkpoint.device-id`, `linkpoint.mfa-hash`, `linkpoint.local-region-invite-code`).
// - Never reads, exports, or imports transient asset caches (`Caches/LinkpointCache`).
// - Enforces a fail-closed 10 MB import size cap, strict schema version validation,
//   existing store sanitizers, and `AccountFileStore.isContained(_:within:)` path
//   containment before writing any local data.
//
// Pure Foundation — no UIKit, SwiftUI, or `linkpoint_base` imports — so SwiftPM
// unit tests in `LinkpointTests` verify round-trip behavior directly.

import Foundation

/// Logical backup groups exposed for selective restore.
enum SettingsBackupGroup: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case globalSettings
    case accountPreferences
    case accountFiles

    var id: String { rawValue }
}

/// Conflict resolution strategy when applying a restored backup group.
enum SettingsBackupConflictMode: String, CaseIterable, Identifiable, Equatable, Codable, Sendable {
    /// Merge imported items into existing local items.
    case merge
    /// Replace existing local items in each selected group with imported items.
    case replace

    var id: String { rawValue }
}

/// Underlying `UserDefaults` value representation for an `AccountUserDefaults` domain.
enum SettingsBackupPreferenceStorageKind: String, Codable, Equatable, Sendable {
    case jsonData
    case string
}

/// Global non-secret settings stored in `UserDefaults`.
struct SettingsBackupGlobalSettings: Codable, Equatable {
    var customGrids: [CustomGridRecord]
    var loginProfiles: [LoginProfile]

    init(
        customGrids: [CustomGridRecord] = [],
        loginProfiles: [LoginProfile] = []
    ) {
        self.customGrids = customGrids
        self.loginProfiles = loginProfiles
    }
}

/// One per-account preference entry from `AccountUserDefaults`.
struct SettingsBackupPreferenceEntry: Codable, Equatable {
    var domain: String
    var gridKey: String
    var accountName: String
    var storageKind: SettingsBackupPreferenceStorageKind
    var payload: String
}

/// One per-account settings or preset file from `AccountFileStore`.
struct SettingsBackupFileEntry: Codable, Equatable {
    var category: String
    var accountDirectory: String
    var fileName: String
    var content: String
}

/// Typed preference value carried in Settings Backup v2 (`{"type": "...", "value": ...}`).
struct SettingsBackupV2TypedValue: Codable, Equatable {
    enum PrimitiveValue: Equatable {
        case string(String)
        case bool(Bool)
        case int(Int64)
        case double(Double)
    }

    var type: String
    var value: PrimitiveValue

    private enum CodingKeys: String, CodingKey {
        case type
        case value
    }

    init(type: String, value: PrimitiveValue) {
        self.type = type
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(String.self, forKey: .type)
        switch type {
        case "string":
            value = .string(try container.decode(String.self, forKey: .value))
        case "boolean":
            value = .bool(try container.decode(Bool.self, forKey: .value))
        case "int", "long":
            value = .int(try container.decode(Int64.self, forKey: .value))
        case "float":
            let num = try container.decode(Double.self, forKey: .value)
            guard num.isFinite else {
                throw DecodingError.dataCorruptedError(
                    forKey: .value,
                    in: container,
                    debugDescription: "Non-finite float value"
                )
            }
            value = .double(num)
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "Unsupported typed preference type '\(type)'"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(type, forKey: .type)
        switch value {
        case let .string(str):
            try container.encode(str, forKey: .value)
        case let .bool(flag):
            try container.encode(flag, forKey: .value)
        case let .int(num):
            try container.encode(num, forKey: .value)
        case let .double(num):
            try container.encode(num, forKey: .value)
        }
    }
}

/// Cross-platform v2 custom grid wire representation (matches `linkpoint-base` `SettingsBackupCustomGrid`).
struct SettingsBackupV2CustomGrid: Codable, Equatable {
    var key: String
    var label: String
    var loginUrl: String
    var allowInsecureHttp: Bool
    var allowInsecureTls: Bool
    var buyCurrencyUrl: String?
    var marketplaceUrl: String?
    var gridNick: String?
    var welcomeUrl: String?
    var registerUrl: String?
    var passwordUrl: String?
    var helpUrl: String?
    var economyUrl: String?

    init(from record: CustomGridRecord) {
        key = record.key
        label = record.label
        loginUrl = record.loginUrl
        allowInsecureHttp = record.allowInsecureHTTP
        allowInsecureTls = record.allowInsecureTls
        buyCurrencyUrl = record.buyCurrencyUrl
        marketplaceUrl = record.marketplaceUrl
        gridNick = record.gridNick
        welcomeUrl = record.welcomeUrl
        registerUrl = record.registerUrl
        passwordUrl = record.passwordUrl
        helpUrl = record.helpUrl
        economyUrl = record.economyUrl
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        label = try container.decode(String.self, forKey: .label)
        loginUrl = try container.decode(String.self, forKey: .loginUrl)
        allowInsecureHttp = try container.decodeIfPresent(Bool.self, forKey: .allowInsecureHttp) ?? false
        allowInsecureTls = try container.decodeIfPresent(Bool.self, forKey: .allowInsecureTls) ?? false
        buyCurrencyUrl = try container.decodeIfPresent(String.self, forKey: .buyCurrencyUrl)
        marketplaceUrl = try container.decodeIfPresent(String.self, forKey: .marketplaceUrl)
        gridNick = try container.decodeIfPresent(String.self, forKey: .gridNick)
        welcomeUrl = try container.decodeIfPresent(String.self, forKey: .welcomeUrl)
        registerUrl = try container.decodeIfPresent(String.self, forKey: .registerUrl)
        passwordUrl = try container.decodeIfPresent(String.self, forKey: .passwordUrl)
        helpUrl = try container.decodeIfPresent(String.self, forKey: .helpUrl)
        economyUrl = try container.decodeIfPresent(String.self, forKey: .economyUrl)
    }

    func toCustomGridRecord() -> CustomGridRecord {
        CustomGridRecord(
            key: key,
            label: label,
            loginUrl: loginUrl,
            allowInsecureHTTP: allowInsecureHttp,
            allowInsecureTls: allowInsecureTls,
            buyCurrencyUrl: buyCurrencyUrl,
            marketplaceUrl: marketplaceUrl,
            gridNick: gridNick,
            welcomeUrl: welcomeUrl,
            registerUrl: registerUrl,
            passwordUrl: passwordUrl,
            helpUrl: helpUrl,
            economyUrl: economyUrl
        )
    }
}

/// Canonical cross-platform Settings Backup v2 JSON envelope (matches `linkpoint-base` `SettingsBackupV2Envelope`).
struct SettingsBackupV2Envelope: Codable, Equatable {
    var formatIdentifier: String
    var schemaVersion: Int
    var exportedAtUtc: String
    var sourcePlatform: String
    var appVersion: String
    var portablePreferences: [String: [String: SettingsBackupV2TypedValue]]
    var customGrids: [SettingsBackupV2CustomGrid]
    var loginProfiles: [LoginProfile]
    var accountPreferences: [SettingsBackupPreferenceEntry]
    var accountFiles: [SettingsBackupFileEntry]
    var platformExtensions: [String: [String: SettingsBackupV2TypedValue]]

    init(
        formatIdentifier: String = SettingsBackupBundle.expectedFormatIdentifier,
        schemaVersion: Int = SettingsBackupBundle.currentSchemaVersion,
        exportedAtUtc: String,
        sourcePlatform: String,
        appVersion: String,
        portablePreferences: [String: [String: SettingsBackupV2TypedValue]] = [:],
        customGrids: [SettingsBackupV2CustomGrid] = [],
        loginProfiles: [LoginProfile] = [],
        accountPreferences: [SettingsBackupPreferenceEntry] = [],
        accountFiles: [SettingsBackupFileEntry] = [],
        platformExtensions: [String: [String: SettingsBackupV2TypedValue]] = [:]
    ) {
        self.formatIdentifier = formatIdentifier
        self.schemaVersion = schemaVersion
        self.exportedAtUtc = exportedAtUtc
        self.sourcePlatform = sourcePlatform
        self.appVersion = appVersion
        self.portablePreferences = portablePreferences
        self.customGrids = customGrids
        self.loginProfiles = loginProfiles
        self.accountPreferences = accountPreferences
        self.accountFiles = accountFiles
        self.platformExtensions = platformExtensions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatIdentifier = try container.decode(String.self, forKey: .formatIdentifier)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        exportedAtUtc = try container.decodeIfPresent(String.self, forKey: .exportedAtUtc) ?? ""
        sourcePlatform = try container.decodeIfPresent(String.self, forKey: .sourcePlatform) ?? ""
        appVersion = try container.decodeIfPresent(String.self, forKey: .appVersion) ?? ""
        portablePreferences = try container.decodeIfPresent([String: [String: SettingsBackupV2TypedValue]].self, forKey: .portablePreferences) ?? [:]
        customGrids = try container.decodeIfPresent([SettingsBackupV2CustomGrid].self, forKey: .customGrids) ?? []
        loginProfiles = try container.decodeIfPresent([LoginProfile].self, forKey: .loginProfiles) ?? []
        accountPreferences = try container.decodeIfPresent([SettingsBackupPreferenceEntry].self, forKey: .accountPreferences) ?? []
        accountFiles = try container.decodeIfPresent([SettingsBackupFileEntry].self, forKey: .accountFiles) ?? []
        platformExtensions = try container.decodeIfPresent([String: [String: SettingsBackupV2TypedValue]].self, forKey: .platformExtensions) ?? [:]
    }
}

/// Bridge boundary between pure-Swift `SettingsBackupStore` and `linkpoint_base.SettingsBackupV2Codec`.
/// In the iOS/macOS app target, `LinkpointBaseSettingsBackupCodecBridge` delegates to `linkpoint_base`;
/// in SwiftPM `LinkpointCore` unit tests, `SettingsBackupV2PureCodec` enforces the identical v2 contract.
protocol SettingsBackupV2CodecBridge: Sendable {
    func validateAndEncode(_ envelope: SettingsBackupV2Envelope) throws -> Data
    func decodeAndValidate(from data: Data, maxBytes: Int) throws -> SettingsBackupV2Envelope
}

/// Pure-Foundation implementation of the canonical `linkpoint-base` v2 codec contract for SwiftPM tests.
struct SettingsBackupV2PureCodec: SettingsBackupV2CodecBridge {
    func validateAndEncode(_ envelope: SettingsBackupV2Envelope) throws -> Data {
        try validateEnvelope(envelope)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(envelope)
    }

    func decodeAndValidate(from data: Data, maxBytes: Int) throws -> SettingsBackupV2Envelope {
        if data.isEmpty {
            throw SettingsBackupError.emptyFile
        }
        if data.count > maxBytes {
            throw SettingsBackupError.fileTooLarge(byteCount: data.count, maxBytes: maxBytes)
        }
        let envelope: SettingsBackupV2Envelope
        do {
            envelope = try JSONDecoder().decode(SettingsBackupV2Envelope.self, from: data)
        } catch {
            throw SettingsBackupError.invalidJSON
        }
        try validateEnvelope(envelope)
        return envelope
    }

    private func validateEnvelope(_ envelope: SettingsBackupV2Envelope) throws {
        guard envelope.formatIdentifier == SettingsBackupBundle.expectedFormatIdentifier else {
            throw SettingsBackupError.invalidFormatIdentifier(envelope.formatIdentifier)
        }
        guard envelope.schemaVersion == SettingsBackupBundle.currentSchemaVersion else {
            throw SettingsBackupError.unsupportedSchemaVersion(envelope.schemaVersion)
        }
        for (category, entries) in envelope.portablePreferences {
            guard SettingsBackupStore.canonicalPortableCategories.contains(category) else {
                throw SettingsBackupError.invalidJSON
            }
            for key in entries.keys {
                if SettingsBackupStore.isForbiddenBackupKey(key) {
                    throw SettingsBackupError.forbiddenKey(key)
                }
            }
        }
        for (_, entries) in envelope.platformExtensions {
            for key in entries.keys {
                if SettingsBackupStore.isForbiddenBackupKey(key) {
                    throw SettingsBackupError.forbiddenKey(key)
                }
            }
        }
        for pref in envelope.accountPreferences {
            if SettingsBackupStore.isForbiddenAccountDomain(pref.domain) {
                throw SettingsBackupError.forbiddenKey(pref.domain)
            }
        }
        for file in envelope.accountFiles {
            guard SettingsBackupStore.isSafePathComponent(file.category),
                  SettingsBackupStore.isSafePathComponent(file.accountDirectory),
                  SettingsBackupStore.isSafePathComponent(file.fileName)
            else {
                throw SettingsBackupError.unsafePathComponent(file.fileName)
            }
        }
    }
}

/// Versioned, self-describing JSON backup bundle (v2 canonical + v1 legacy compatible).
struct SettingsBackupBundle: Codable, Equatable {
    static let currentSchemaVersion = 2
    static let legacySchemaVersionV1 = 1
    static let expectedFormatIdentifier = "app.linkpoint.settings-backup"

    var schemaVersion: Int
    var formatIdentifier: String
    var exportedAtISO8601: String
    var sourcePlatform: String
    var appVersion: String
    var globalSettings: SettingsBackupGlobalSettings?
    var portablePreferences: [String: [String: SettingsBackupV2TypedValue]]
    var accountPreferences: [SettingsBackupPreferenceEntry]
    var accountFiles: [SettingsBackupFileEntry]
    var platformExtensions: [String: [String: SettingsBackupV2TypedValue]]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case formatIdentifier
        case exportedAtISO8601
        case sourcePlatform
        case appVersion
        case globalSettings
        case portablePreferences
        case accountPreferences
        case accountFiles
        case platformExtensions
    }

    init(
        schemaVersion: Int = SettingsBackupBundle.currentSchemaVersion,
        formatIdentifier: String = SettingsBackupBundle.expectedFormatIdentifier,
        exportedAtISO8601: String,
        sourcePlatform: String = SettingsBackupStore.currentPlatformIdentifier,
        appVersion: String,
        globalSettings: SettingsBackupGlobalSettings? = nil,
        portablePreferences: [String: [String: SettingsBackupV2TypedValue]] = [:],
        accountPreferences: [SettingsBackupPreferenceEntry] = [],
        accountFiles: [SettingsBackupFileEntry] = [],
        platformExtensions: [String: [String: SettingsBackupV2TypedValue]] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.formatIdentifier = formatIdentifier
        self.exportedAtISO8601 = exportedAtISO8601
        self.sourcePlatform = sourcePlatform
        self.appVersion = appVersion
        self.globalSettings = globalSettings
        self.portablePreferences = portablePreferences
        self.accountPreferences = accountPreferences
        self.accountFiles = accountFiles
        self.platformExtensions = platformExtensions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        formatIdentifier = try container.decode(String.self, forKey: .formatIdentifier)
        exportedAtISO8601 = try container.decode(String.self, forKey: .exportedAtISO8601)
        sourcePlatform = try container.decodeIfPresent(String.self, forKey: .sourcePlatform) ?? "apple"
        appVersion = try container.decode(String.self, forKey: .appVersion)
        globalSettings = try container.decodeIfPresent(SettingsBackupGlobalSettings.self, forKey: .globalSettings)
        portablePreferences = try container.decodeIfPresent([String: [String: SettingsBackupV2TypedValue]].self, forKey: .portablePreferences) ?? [:]
        accountPreferences = try container.decodeIfPresent([SettingsBackupPreferenceEntry].self, forKey: .accountPreferences) ?? []
        accountFiles = try container.decodeIfPresent([SettingsBackupFileEntry].self, forKey: .accountFiles) ?? []
        platformExtensions = try container.decodeIfPresent([String: [String: SettingsBackupV2TypedValue]].self, forKey: .platformExtensions) ?? [:]
    }
}

/// Fail-closed validation errors returned during backup import, restore, or reset.
enum SettingsBackupError: LocalizedError, Equatable {
    case fileTooLarge(byteCount: Int, maxBytes: Int)
    case emptyFile
    case invalidJSON
    case invalidFormatIdentifier(String)
    case unsupportedSchemaVersion(Int)
    case forbiddenKey(String)
    case unsafePathComponent(String)
    case noGroupsSelected

    var errorDescription: String? {
        switch self {
        case let .fileTooLarge(byteCount, maxBytes):
            let maxMB = maxBytes / (1024 * 1024)
            return "Backup file is too large (\(byteCount) bytes; maximum is \(maxMB) MB)."
        case .emptyFile:
            return "Backup file is empty."
        case .invalidJSON:
            return "Backup file is not valid Linkpoint backup JSON."
        case let .invalidFormatIdentifier(found):
            return "Unrecognized backup format identifier (\(found))."
        case let .unsupportedSchemaVersion(version):
            return "Unsupported backup schema version (\(version))."
        case let .forbiddenKey(key):
            return "Backup contains forbidden secret or protected key (\(key))."
        case let .unsafePathComponent(component):
            return "Backup contains an unsafe file path (\(component))."
        case .noGroupsSelected:
            return "Select at least one backup group to restore or reset."
        }
    }
}

/// In-memory snapshot captured prior to a scoped or global reset for one-step Undo rollback.
struct SettingsResetSnapshot: Equatable {
    let groups: Set<SettingsBackupGroup>
    let previousBundle: SettingsBackupBundle
}

/// Summary returned after resetting one or more settings backup groups.
struct SettingsResetReport: Equatable {
    let resetGroups: Set<SettingsBackupGroup>
    let clearedCustomGridCount: Int
    let clearedLoginProfileCount: Int
    let clearedPreferenceCount: Int
    let clearedFileCount: Int
    let rollbackSnapshot: SettingsResetSnapshot
}

/// Read-only preview summary shown before applying an imported backup.
struct SettingsBackupPreview: Equatable {
    let exportedAtISO8601: String
    let appVersion: String
    let availableGroups: Set<SettingsBackupGroup>
    let includedAccounts: [String]
    let customGridCount: Int
    let loginProfileCount: Int
    let preferenceEntryCount: Int
    let preferenceDomainCounts: [String: Int]
    let fileEntryCount: Int
    let fileCategoryCounts: [String: Int]

    var isEmpty: Bool {
        availableGroups.isEmpty
    }
}

/// Summary of applied and skipped records returned after restore completes.
struct SettingsBackupRestoreReport: Equatable {
    let restoredCustomGridCount: Int
    let restoredLoginProfileCount: Int
    let restoredPreferenceCount: Int
    let restoredFileCount: Int
    let skippedPreferenceCount: Int
    let skippedFileCount: Int
}

/// Pure-Foundation settings backup exporter, validator, and selective restore engine.
enum SettingsBackupStore {
    /// Fail-closed maximum size for imported backup files (10 MB).
    static let maxImportByteCount = 10 * 1024 * 1024

    /// Maximum byte size for any single `AccountFileStore` text/JSON file
    /// included in export or restore (1 MB).
    static let maxSingleFileByteCount = 1 * 1024 * 1024

    /// All 12 supported `AccountUserDefaults` / `AccountJSONPreferences` domains.
    static let supportedPreferenceDomains: [String] = [
        "animesh",
        "cache",
        "cmdline",
        "graphicsRender",
        "inventory.favourites",
        "linden_spend_guardrails_v1",
        "linden_spend_ledger_v1",
        "lod",
        "login.destination_privacy",
        "macros",
        "omnifilter",
        "textmode",
    ]

    /// Domains that store a raw UTF-8 `String` in `UserDefaults` rather than JSON `Data`.
    static let stringStoragePreferenceDomains: Set<String> = [
        "inventory.favourites",
        "linden_spend_guardrails_v1",
        "textmode",
    ]

    /// Allowlisted `AccountFileStore` categories containing per-account settings
    /// and presets (never asset caches, chat logs, or credentials).
    static let supportedFileCategories: [String] = [
        "accessibility",
        "appearance",
        "camera",
        "client-ao",
        "contact_sets",
        "director",
        "eep-presets",
        "group-snooze",
        "input",
        "language",
        "macros",
        "map",
        "motion",
        "notecard_drafts",
        "outfit-lookbook",
        "privacy",
        "voice",
        "world-input",
    ]

    /// Categories whose `AccountFileStore` uses `.collapseUnderscoreRuns`.
    static let collapseUnderscoreCategories: Set<String> = [
        "macros",
    ]

    /// Keychain secret service identifiers that must never appear in backups.
    static let forbiddenSecretKeyPrefixes: [String] = [
        "linkpoint.saved-password",
        "linkpoint.device-id",
        "linkpoint.mfa-hash",
        "linkpoint.local-region-invite-code",
    ]

    /// Shared cross-platform security denylist matching `linkpoint-base` `SettingsBackupSecurityPolicy`.
    static let forbiddenExactKeys: Set<String> = [
        "local_grid_access_code",
        "mcp_bearer_token",
        "mcp_relay_token",
        "external_routine_trigger_token",
        "proxy_socks5_password",
        "flickr_access_token",
        "flickr_access_token_secret",
        "flickr_pending_request_token",
        "flickr_pending_request_token_secret",
        "flickr_pending_request_token_ts",
        "flickr_consumer_key",
        "flickr_consumer_secret",
        "flickr_username",
        "flickr_user_nsid",
        "device",
        "linkpoint.saved-password",
        "linkpoint.device-id",
        "linkpoint.mfa-hash",
        "linkpoint.local-region-invite-code",
        "rlva_enabled",
        "rlva_owner_verification_mode",
        "rlva_trusted_owners",
        "lovense_enabled",
        "lovense_host",
        "lovense_http_port",
        "lovense_https_port",
        "lovense_use_https",
        "lovense_intensity_cap",
        "lovense_trusted_owners",
        "biometric_payment_confirm",
        "biometric_payment_threshold",
        "biometric_saved_account_unlock",
        "mcp_enabled",
        "mcp_app_functions_enabled",
        "external_routine_intent_enabled",
        "voice_shortcuts_sync_enabled",
        "voice_shortcuts_confirm_routines",
        "mcp_lan_enabled",
        "mcp_access_scope",
        "mcp_public_endpoint_url",
        "mcp_relay_url",
        "mcp_port",
        "mcp_tool_permissions",
        "mcp_approval_timeout_ms",
        "bug_auto_upload",
        "bug_upload_endpoint",
        "bug_unacknowledged_crash_id",
        "bug_last_exit_ts",
        "update_last_check_ms",
        "update_skipped_tag",
        "update_deferred_install",
        "notification_permission_requested",
        "microphone_permission_requested",
        "camera_permission_requested",
        "last_mute_crc",
    ]

    static let forbiddenSecurityKeyPrefixes: [String] = [
        "pwd:",
        "mfa:",
        "linkpoint.saved-password",
        "linkpoint.device-id",
        "linkpoint.mfa-hash",
        "linkpoint.local-region-invite-code",
        "tos_accepted_",
        "rlva_trusted_owners_",
        "rlva_trust_policy_",
        "lovense_trusted_owners_",
        "mute_raw_",
        "mute_crc_",
        "notifications_",
        "cached_favorites_",
    ]

    static let forbiddenAccountDomains: Set<String> = [
        "saved-password",
        "device-id",
        "mfa-hash",
        "local-region-invite-code",
        "mcp_bearer_token",
        "mcp_relay_token",
    ]

    /// Canonical portable categories shared with `linkpoint-base` and `Linkpoint-Android`.
    static let canonicalPortableCategories: Set<String> = [
        "appearance_ui",
        "graphics_phototools",
        "controls_audio",
        "grids_navigation",
        "social_ao",
        "advanced_storage",
    ]

    /// Active v2 codec bridge (defaults to pure-Foundation codec for SwiftPM; overridden by
    /// `LinkpointBaseSettingsBackupCodecBridge` in the Xcode app target).
    static var v2CodecBridge: SettingsBackupV2CodecBridge = SettingsBackupV2PureCodec()

    static var currentPlatformIdentifier: String {
        #if os(macOS)
        return "macos"
        #elseif os(visionOS)
        return "visionos"
        #else
        return "ios"
        #endif
    }

    static func isForbiddenBackupKey(_ key: String) -> Bool {
        let normalized = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized.isEmpty { return true }
        if forbiddenExactKeys.contains(normalized) { return true }
        return forbiddenSecurityKeyPrefixes.contains(where: { normalized.hasPrefix($0) })
    }

    static func isForbiddenAccountDomain(_ domain: String) -> Bool {
        let normalized = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized.isEmpty { return true }
        if forbiddenAccountDomains.contains(normalized) { return true }
        return isForbiddenBackupKey(normalized) || isForbiddenBackupKey("linkpoint.\(normalized)")
    }

    /// Returns the host app's marketing version string, or `"1.0"` in test runners.
    static func defaultAppVersion(bundle: Bundle = .main) -> String {
        let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let trimmed = short?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "1.0" : trimmed
    }

    /// Generates a deterministic, filesystem-safe default filename for `.fileExporter`.
    static func defaultExportFilename(now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return "linkpoint-settings-backup-\(formatter.string(from: now)).json"
    }

    // MARK: - Export

    /// Collects all supported global settings, per-account preference domains,
    /// and per-account `AccountFileStore` settings/preset files into a versioned bundle.
    static func exportBundle(
        defaults: UserDefaults = .standard,
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default,
        appVersion: String = defaultAppVersion(),
        now: Date = Date()
    ) -> SettingsBackupBundle {
        let customGrids = CustomGridStore.load(from: defaults)
        let loginProfiles = LoginProfileStore.load(from: defaults)
        let globalSettings = SettingsBackupGlobalSettings(
            customGrids: customGrids,
            loginProfiles: loginProfiles
        )

        let accountPreferences = exportAccountPreferences(from: defaults)
        let accountFiles = exportAccountFiles(
            rootDirectory: rootDirectory,
            fileManager: fileManager
        )

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        return SettingsBackupBundle(
            schemaVersion: SettingsBackupBundle.currentSchemaVersion,
            formatIdentifier: SettingsBackupBundle.expectedFormatIdentifier,
            exportedAtISO8601: iso.string(from: now),
            appVersion: appVersion,
            globalSettings: globalSettings,
            accountPreferences: accountPreferences,
            accountFiles: accountFiles
        )
    }

    /// Encodes a backup bundle into canonical pretty-printed, deterministic UTF-8 v2 JSON
    /// via `v2CodecBridge` (backed by `linkpoint_base` in the app target).
    static func encodeBundle(_ bundle: SettingsBackupBundle) throws -> Data {
        let envelope = SettingsBackupV2Envelope(
            formatIdentifier: bundle.formatIdentifier,
            schemaVersion: bundle.schemaVersion,
            exportedAtUtc: bundle.exportedAtISO8601,
            sourcePlatform: bundle.sourcePlatform,
            appVersion: bundle.appVersion,
            portablePreferences: bundle.portablePreferences,
            customGrids: (bundle.globalSettings?.customGrids ?? []).map(SettingsBackupV2CustomGrid.init(from:)),
            loginProfiles: bundle.globalSettings?.loginProfiles ?? [],
            accountPreferences: bundle.accountPreferences,
            accountFiles: bundle.accountFiles,
            platformExtensions: bundle.platformExtensions
        )
        return try v2CodecBridge.validateAndEncode(envelope)
    }

    /// Convenience helper that exports and encodes the current settings into JSON data.
    static func exportData(
        defaults: UserDefaults = .standard,
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default,
        appVersion: String = defaultAppVersion(),
        now: Date = Date()
    ) throws -> Data {
        let bundle = exportBundle(
            defaults: defaults,
            rootDirectory: rootDirectory,
            fileManager: fileManager,
            appVersion: appVersion,
            now: now
        )
        return try encodeBundle(bundle)
    }

    // MARK: - Decode & Preview

    /// Validates file size, JSON structure, format identifier, schema version (v2 canonical or
    /// legacy Apple v1), security denylist, and path safety before returning a decoded
    /// `SettingsBackupBundle`. Fails closed on any error.
    static func decodeBundle(
        from data: Data,
        maxBytes: Int = maxImportByteCount
    ) throws -> SettingsBackupBundle {
        if data.isEmpty {
            throw SettingsBackupError.emptyFile
        }
        if data.count > maxBytes {
            throw SettingsBackupError.fileTooLarge(byteCount: data.count, maxBytes: maxBytes)
        }

        guard let rawObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SettingsBackupError.invalidJSON
        }
        guard let formatId = rawObject["formatIdentifier"] as? String else {
            throw SettingsBackupError.invalidJSON
        }
        guard formatId == SettingsBackupBundle.expectedFormatIdentifier else {
            throw SettingsBackupError.invalidFormatIdentifier(formatId)
        }
        guard let schemaNumber = rawObject["schemaVersion"] as? NSNumber,
              CFGetTypeID(schemaNumber) != CFBooleanGetTypeID()
        else {
            throw SettingsBackupError.invalidJSON
        }
        let schemaVersion = schemaNumber.intValue

        if schemaVersion == SettingsBackupBundle.currentSchemaVersion {
            let envelope = try v2CodecBridge.decodeAndValidate(from: data, maxBytes: maxBytes)
            let grids = envelope.customGrids.map { $0.toCustomGridRecord() }
            let global = (grids.isEmpty && envelope.loginProfiles.isEmpty)
                ? nil
                : SettingsBackupGlobalSettings(
                    customGrids: grids,
                    loginProfiles: envelope.loginProfiles
                )
            return SettingsBackupBundle(
                schemaVersion: envelope.schemaVersion,
                formatIdentifier: envelope.formatIdentifier,
                exportedAtISO8601: envelope.exportedAtUtc,
                sourcePlatform: envelope.sourcePlatform,
                appVersion: envelope.appVersion,
                globalSettings: global,
                portablePreferences: envelope.portablePreferences,
                accountPreferences: envelope.accountPreferences,
                accountFiles: envelope.accountFiles,
                platformExtensions: envelope.platformExtensions
            )
        }

        if schemaVersion == SettingsBackupBundle.legacySchemaVersionV1 {
            let bundle: SettingsBackupBundle
            do {
                bundle = try JSONDecoder().decode(SettingsBackupBundle.self, from: data)
            } catch {
                throw SettingsBackupError.invalidJSON
            }
            guard bundle.formatIdentifier == SettingsBackupBundle.expectedFormatIdentifier else {
                throw SettingsBackupError.invalidFormatIdentifier(bundle.formatIdentifier)
            }
            for pref in bundle.accountPreferences where isForbiddenAccountDomain(pref.domain) {
                throw SettingsBackupError.forbiddenKey(pref.domain)
            }
            return bundle
        }

        throw SettingsBackupError.unsupportedSchemaVersion(schemaVersion)
    }

    /// Builds a read-only preview summary of a decoded bundle so users can inspect
    /// metadata, accounts, and per-group counts before choosing what to restore.
    static func preview(for bundle: SettingsBackupBundle) -> SettingsBackupPreview {
        let sanitizedGrids = sanitizeCustomGrids(bundle.globalSettings?.customGrids ?? [])
        let sanitizedProfiles = sanitizeLoginProfiles(bundle.globalSettings?.loginProfiles ?? [])

        var domainCounts: [String: Int] = [:]
        var validPrefCount = 0
        var accounts = Set<String>()

        for profile in sanitizedProfiles {
            accounts.insert("\(profile.name) (\(profile.gridKey))")
        }

        let allowedDomains = Set(supportedPreferenceDomains)
        for entry in bundle.accountPreferences {
            guard allowedDomains.contains(entry.domain),
                  !entry.accountName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  LoginProfile.isValidGridKey(entry.gridKey)
            else {
                continue
            }
            validPrefCount += 1
            domainCounts[entry.domain, default: 0] += 1
            let trimmedGrid = entry.gridKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedName = entry.accountName.trimmingCharacters(in: .whitespacesAndNewlines)
            accounts.insert("\(trimmedName) (\(trimmedGrid))")
        }

        let allowedCategories = Set(supportedFileCategories)
        var categoryCounts: [String: Int] = [:]
        var validFileCount = 0
        for entry in bundle.accountFiles {
            guard allowedCategories.contains(entry.category),
                  isSafePathComponent(entry.accountDirectory),
                  isSafePathComponent(entry.fileName)
            else {
                continue
            }
            validFileCount += 1
            categoryCounts[entry.category, default: 0] += 1
            if accounts.isEmpty {
                accounts.insert(entry.accountDirectory)
            }
        }

        var availableGroups = Set<SettingsBackupGroup>()
        if !sanitizedGrids.isEmpty || !sanitizedProfiles.isEmpty {
            availableGroups.insert(.globalSettings)
        }
        if validPrefCount > 0 {
            availableGroups.insert(.accountPreferences)
        }
        if validFileCount > 0 {
            availableGroups.insert(.accountFiles)
        }

        return SettingsBackupPreview(
            exportedAtISO8601: bundle.exportedAtISO8601,
            appVersion: bundle.appVersion,
            availableGroups: availableGroups,
            includedAccounts: accounts.sorted(),
            customGridCount: sanitizedGrids.count,
            loginProfileCount: sanitizedProfiles.count,
            preferenceEntryCount: validPrefCount,
            preferenceDomainCounts: domainCounts,
            fileEntryCount: validFileCount,
            fileCategoryCounts: categoryCounts
        )
    }

    // MARK: - Selective Restore

    /// Selectively restores the chosen backup groups into `defaults` and
    /// `AccountFileStore` storage after validating and sanitizing every entry.
    @discardableResult
    static func restore(
        _ bundle: SettingsBackupBundle,
        selectedGroups: Set<SettingsBackupGroup>,
        conflictMode: SettingsBackupConflictMode,
        defaults: UserDefaults = .standard,
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default,
        customDomainSanitizers: [String: (String) -> String?] = [:]
    ) throws -> SettingsBackupRestoreReport {
        guard bundle.formatIdentifier == SettingsBackupBundle.expectedFormatIdentifier else {
            throw SettingsBackupError.invalidFormatIdentifier(bundle.formatIdentifier)
        }
        guard bundle.schemaVersion == SettingsBackupBundle.currentSchemaVersion
            || bundle.schemaVersion == SettingsBackupBundle.legacySchemaVersionV1
        else {
            throw SettingsBackupError.unsupportedSchemaVersion(bundle.schemaVersion)
        }
        guard !selectedGroups.isEmpty else {
            throw SettingsBackupError.noGroupsSelected
        }

        var restoredGrids = 0
        var restoredProfiles = 0
        var restoredPrefs = 0
        var skippedPrefs = 0
        var restoredFiles = 0
        var skippedFiles = 0

        if selectedGroups.contains(.globalSettings), let global = bundle.globalSettings {
            let result = restoreGlobalSettings(
                global,
                conflictMode: conflictMode,
                defaults: defaults
            )
            restoredGrids = result.grids
            restoredProfiles = result.profiles
        }

        if selectedGroups.contains(.accountPreferences) {
            let result = restoreAccountPreferences(
                bundle.accountPreferences,
                conflictMode: conflictMode,
                defaults: defaults,
                customDomainSanitizers: customDomainSanitizers
            )
            restoredPrefs = result.restored
            skippedPrefs = result.skipped
        }

        if selectedGroups.contains(.accountFiles) {
            let result = restoreAccountFiles(
                bundle.accountFiles,
                conflictMode: conflictMode,
                rootDirectory: rootDirectory,
                fileManager: fileManager
            )
            restoredFiles = result.restored
            skippedFiles = result.skipped
        }

        return SettingsBackupRestoreReport(
            restoredCustomGridCount: restoredGrids,
            restoredLoginProfileCount: restoredProfiles,
            restoredPreferenceCount: restoredPrefs,
            restoredFileCount: restoredFiles,
            skippedPreferenceCount: skippedPrefs,
            skippedFileCount: skippedFiles
        )
    }

    // MARK: - Scoped & Global Reset with Rollback

    /// Resets the selected backup groups to defaults while capturing an in-memory rollback
    /// snapshot for one-step Undo. Keychain secrets and credentials are NEVER touched.
    @discardableResult
    static func reset(
        groups: Set<SettingsBackupGroup>,
        defaults: UserDefaults = .standard,
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default,
        appVersion: String = defaultAppVersion(),
        now: Date = Date()
    ) throws -> SettingsResetReport {
        guard !groups.isEmpty else {
            throw SettingsBackupError.noGroupsSelected
        }

        let previousBundle = exportBundle(
            defaults: defaults,
            rootDirectory: rootDirectory,
            fileManager: fileManager,
            appVersion: appVersion,
            now: now
        )
        let snapshot = SettingsResetSnapshot(groups: groups, previousBundle: previousBundle)

        var clearedGrids = 0
        var clearedProfiles = 0
        var clearedPrefs = 0
        var clearedFiles = 0

        if groups.contains(.globalSettings) {
            clearedGrids = previousBundle.globalSettings?.customGrids.count ?? 0
            clearedProfiles = previousBundle.globalSettings?.loginProfiles.count ?? 0
            CustomGridStore.save([], to: defaults)
            LoginProfileStore.save([], to: defaults)
        }

        if groups.contains(.accountPreferences) {
            let existingKeys = Array(defaults.dictionaryRepresentation().keys)
            for domain in supportedPreferenceDomains {
                let prefix = "linkpoint.\(domain)."
                for key in existingKeys where key.hasPrefix(prefix) {
                    if forbiddenSecretKeyPrefixes.contains(where: { key.hasPrefix($0) }) {
                        continue
                    }
                    defaults.removeObject(forKey: key)
                    clearedPrefs += 1
                }
            }
        }

        if groups.contains(.accountFiles) {
            for category in supportedFileCategories {
                let policy: AccountFileStore.SanitizationPolicy =
                    collapseUnderscoreCategories.contains(category)
                        ? .collapseUnderscoreRuns
                        : .preserveUnderscoreRuns
                let store = AccountFileStore(
                    category: category,
                    sanitizationPolicy: policy,
                    rootDirectory: rootDirectory,
                    fileManager: fileManager
                )
                guard let categoryDir = store.categoryDirectory(),
                      let children = try? fileManager.contentsOfDirectory(
                          at: categoryDir,
                          includingPropertiesForKeys: nil
                      )
                else {
                    continue
                }
                for child in children where AccountFileStore.isContained(child, within: categoryDir) {
                    if (try? fileManager.removeItem(at: child)) != nil {
                        clearedFiles += 1
                    }
                }
            }
        }

        return SettingsResetReport(
            resetGroups: groups,
            clearedCustomGridCount: clearedGrids,
            clearedLoginProfileCount: clearedProfiles,
            clearedPreferenceCount: clearedPrefs,
            clearedFileCount: clearedFiles,
            rollbackSnapshot: snapshot
        )
    }

    /// Reverts a prior `reset(groups:)` call by restoring the captured `SettingsResetSnapshot`.
    @discardableResult
    static func restoreRollback(
        _ snapshot: SettingsResetSnapshot,
        defaults: UserDefaults = .standard,
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default,
        customDomainSanitizers: [String: (String) -> String?] = [:]
    ) throws -> SettingsBackupRestoreReport {
        try restore(
            snapshot.previousBundle,
            selectedGroups: snapshot.groups,
            conflictMode: .replace,
            defaults: defaults,
            rootDirectory: rootDirectory,
            fileManager: fileManager,
            customDomainSanitizers: customDomainSanitizers
        )
    }

    // MARK: - Export Helpers

    private static func exportAccountPreferences(
        from defaults: UserDefaults
    ) -> [SettingsBackupPreferenceEntry] {
        let dict = defaults.dictionaryRepresentation()
        var entries: [SettingsBackupPreferenceEntry] = []

        for domain in supportedPreferenceDomains {
            let prefix = "linkpoint.\(domain)."
            let expectedKind: SettingsBackupPreferenceStorageKind =
                stringStoragePreferenceDomains.contains(domain) ? .string : .jsonData

            for (key, rawValue) in dict where key.hasPrefix(prefix) {
                if forbiddenSecretKeyPrefixes.contains(where: { key.hasPrefix($0) }) {
                    continue
                }
                let remainder = String(key.dropFirst(prefix.count))
                guard let parsed = parseAccountKey(remainder: remainder) else {
                    continue
                }

                switch expectedKind {
                case .string:
                    guard let text = rawValue as? String else { continue }
                    entries.append(
                        SettingsBackupPreferenceEntry(
                            domain: domain,
                            gridKey: parsed.gridKey,
                            accountName: parsed.accountName,
                            storageKind: .string,
                            payload: text
                        )
                    )
                case .jsonData:
                    if let data = rawValue as? Data,
                       let text = String(data: data, encoding: .utf8) {
                        entries.append(
                            SettingsBackupPreferenceEntry(
                                domain: domain,
                                gridKey: parsed.gridKey,
                                accountName: parsed.accountName,
                                storageKind: .jsonData,
                                payload: text
                            )
                        )
                    }
                }
            }
        }

        return entries.sorted { lhs, rhs in
            if lhs.domain != rhs.domain { return lhs.domain < rhs.domain }
            if lhs.gridKey != rhs.gridKey { return lhs.gridKey < rhs.gridKey }
            return lhs.accountName < rhs.accountName
        }
    }

    private static func exportAccountFiles(
        rootDirectory: URL?,
        fileManager: FileManager
    ) -> [SettingsBackupFileEntry] {
        var entries: [SettingsBackupFileEntry] = []

        for category in supportedFileCategories {
            let policy: AccountFileStore.SanitizationPolicy =
                collapseUnderscoreCategories.contains(category)
                    ? .collapseUnderscoreRuns
                    : .preserveUnderscoreRuns
            let store = AccountFileStore(
                category: category,
                sanitizationPolicy: policy,
                rootDirectory: rootDirectory,
                fileManager: fileManager
            )
            guard let categoryDir = store.categoryDirectory(),
                  let accountDirs = try? fileManager.contentsOfDirectory(
                      at: categoryDir,
                      includingPropertiesForKeys: [.isDirectoryKey],
                      options: [.skipsHiddenFiles]
                  )
            else {
                continue
            }

            for accountDir in accountDirs {
                let isDir = (try? accountDir.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
                guard isDir,
                      AccountFileStore.isContained(accountDir, within: categoryDir),
                      isSafePathComponent(accountDir.lastPathComponent)
                else {
                    continue
                }
                guard let files = try? fileManager.contentsOfDirectory(
                    at: accountDir,
                    includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                    options: [.skipsHiddenFiles]
                ) else {
                    continue
                }
                for fileURL in files {
                    let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                    let isRegular = values?.isRegularFile ?? false
                    let size = values?.fileSize ?? 0
                    guard isRegular,
                          size <= maxSingleFileByteCount,
                          AccountFileStore.isContained(fileURL, within: accountDir),
                          isSafePathComponent(fileURL.lastPathComponent),
                          let content = try? String(contentsOf: fileURL, encoding: .utf8)
                    else {
                        continue
                    }
                    entries.append(
                        SettingsBackupFileEntry(
                            category: category,
                            accountDirectory: accountDir.lastPathComponent,
                            fileName: fileURL.lastPathComponent,
                            content: content
                        )
                    )
                }
            }
        }

        return entries.sorted { lhs, rhs in
            if lhs.category != rhs.category { return lhs.category < rhs.category }
            if lhs.accountDirectory != rhs.accountDirectory { return lhs.accountDirectory < rhs.accountDirectory }
            return lhs.fileName < rhs.fileName
        }
    }

    // MARK: - Restore Helpers

    private static func restoreGlobalSettings(
        _ global: SettingsBackupGlobalSettings,
        conflictMode: SettingsBackupConflictMode,
        defaults: UserDefaults
    ) -> (grids: Int, profiles: Int) {
        let sanitizedGrids = sanitizeCustomGrids(global.customGrids)
        let sanitizedProfiles = sanitizeLoginProfiles(global.loginProfiles)

        switch conflictMode {
        case .replace:
            CustomGridStore.save(sanitizedGrids, to: defaults)
            LoginProfileStore.save(sanitizedProfiles, to: defaults)
        case .merge:
            var mergedGrids = CustomGridStore.load(from: defaults)
            for incoming in sanitizedGrids {
                if let index = mergedGrids.firstIndex(where: { $0.key == incoming.key }) {
                    mergedGrids[index] = incoming
                } else if let urlIndex = mergedGrids.firstIndex(where: {
                    $0.loginUrl.caseInsensitiveCompare(incoming.loginUrl) == .orderedSame
                }) {
                    mergedGrids[urlIndex] = incoming
                } else {
                    mergedGrids.append(incoming)
                }
            }
            CustomGridStore.save(mergedGrids, to: defaults)

            var mergedProfiles = LoginProfileStore.load(from: defaults)
            for incoming in sanitizedProfiles {
                mergedProfiles = upsertLoginProfile(mergedProfiles, incoming)
            }
            LoginProfileStore.save(mergedProfiles, to: defaults)
        }

        // Trigger legacy custom-profile migration if needed via canonical load.
        _ = LoginProfileStore.load(from: defaults)

        return (grids: sanitizedGrids.count, profiles: sanitizedProfiles.count)
    }

    private static func restoreAccountPreferences(
        _ entries: [SettingsBackupPreferenceEntry],
        conflictMode: SettingsBackupConflictMode,
        defaults: UserDefaults,
        customDomainSanitizers: [String: (String) -> String?]
    ) -> (restored: Int, skipped: Int) {
        let allowedDomains = Set(supportedPreferenceDomains)

        if conflictMode == .replace {
            let existingKeys = Array(defaults.dictionaryRepresentation().keys)
            for domain in supportedPreferenceDomains {
                let prefix = "linkpoint.\(domain)."
                for key in existingKeys where key.hasPrefix(prefix) {
                    defaults.removeObject(forKey: key)
                }
            }
        }

        var restored = 0
        var skipped = 0

        for entry in entries {
            guard allowedDomains.contains(entry.domain) else {
                skipped += 1
                continue
            }
            let gridKey = entry.gridKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let accountName = entry.accountName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !gridKey.isEmpty,
                  !accountName.isEmpty,
                  LoginProfile.isValidGridKey(gridKey)
            else {
                skipped += 1
                continue
            }

            let expectedKind: SettingsBackupPreferenceStorageKind =
                stringStoragePreferenceDomains.contains(entry.domain) ? .string : .jsonData
            guard let sanitizedPayload = sanitizePreferencePayload(
                domain: entry.domain,
                storageKind: expectedKind,
                payload: entry.payload,
                customDomainSanitizers: customDomainSanitizers
            ) else {
                skipped += 1
                continue
            }

            let storageKey = AccountUserDefaults.key(
                domain: entry.domain,
                gridKey: gridKey,
                name: accountName
            )
            if forbiddenSecretKeyPrefixes.contains(where: { storageKey.hasPrefix($0) }) {
                skipped += 1
                continue
            }

            switch expectedKind {
            case .string:
                defaults.set(sanitizedPayload, forKey: storageKey)
            case .jsonData:
                defaults.set(Data(sanitizedPayload.utf8), forKey: storageKey)
            }
            restored += 1
        }

        return (restored: restored, skipped: skipped)
    }

    private static func restoreAccountFiles(
        _ entries: [SettingsBackupFileEntry],
        conflictMode: SettingsBackupConflictMode,
        rootDirectory: URL?,
        fileManager: FileManager
    ) -> (restored: Int, skipped: Int) {
        let allowedCategories = Set(supportedFileCategories)

        if conflictMode == .replace {
            for category in supportedFileCategories {
                let policy: AccountFileStore.SanitizationPolicy =
                    collapseUnderscoreCategories.contains(category)
                        ? .collapseUnderscoreRuns
                        : .preserveUnderscoreRuns
                let store = AccountFileStore(
                    category: category,
                    sanitizationPolicy: policy,
                    rootDirectory: rootDirectory,
                    fileManager: fileManager
                )
                guard let categoryDir = store.categoryDirectory(),
                      let children = try? fileManager.contentsOfDirectory(
                          at: categoryDir,
                          includingPropertiesForKeys: nil
                      )
                else {
                    continue
                }
                for child in children where AccountFileStore.isContained(child, within: categoryDir) {
                    try? fileManager.removeItem(at: child)
                }
            }
        }

        var restored = 0
        var skipped = 0

        for entry in entries {
            guard allowedCategories.contains(entry.category),
                  isSafePathComponent(entry.accountDirectory),
                  isSafePathComponent(entry.fileName),
                  entry.content.utf8.count <= maxSingleFileByteCount
            else {
                skipped += 1
                continue
            }

            let policy: AccountFileStore.SanitizationPolicy =
                collapseUnderscoreCategories.contains(entry.category)
                    ? .collapseUnderscoreRuns
                    : .preserveUnderscoreRuns
            let store = AccountFileStore(
                category: entry.category,
                sanitizationPolicy: policy,
                rootDirectory: rootDirectory,
                fileManager: fileManager
            )
            guard let categoryDir = store.categoryDirectory() else {
                skipped += 1
                continue
            }

            let sanitizedAccountDir = AccountFileStore.sanitize(entry.accountDirectory, policy: policy)
            let sanitizedFileName = AccountFileStore.sanitize(entry.fileName, policy: policy)
            guard isSafePathComponent(sanitizedAccountDir),
                  isSafePathComponent(sanitizedFileName)
            else {
                skipped += 1
                continue
            }

            let accountDirURL = categoryDir.appendingPathComponent(sanitizedAccountDir, isDirectory: true)
            let targetURL = accountDirURL.appendingPathComponent(sanitizedFileName, isDirectory: false)
            guard AccountFileStore.isContained(accountDirURL, within: categoryDir),
                  AccountFileStore.isContained(targetURL, within: accountDirURL),
                  AccountFileStore.isContained(targetURL, within: categoryDir)
            else {
                skipped += 1
                continue
            }

            do {
                try store.writeString(entry.content, to: targetURL)
                restored += 1
            } catch {
                skipped += 1
            }
        }

        return (restored: restored, skipped: skipped)
    }

    // MARK: - Sanitizers & Path Validation

    /// Parses `<gridKey>:<accountName>` from the suffix of an `AccountUserDefaults`
    /// key, preserving the embedded colon in `custom:<id>` grid keys.
    static func parseAccountKey(remainder: String) -> (gridKey: String, accountName: String)? {
        let searchStart: String.Index
        if remainder.hasPrefix(CustomGridRecord.keyPrefix) {
            searchStart = remainder.index(
                remainder.startIndex,
                offsetBy: CustomGridRecord.keyPrefix.count
            )
        } else {
            searchStart = remainder.startIndex
        }
        guard let colon = remainder[searchStart...].firstIndex(of: ":") else {
            return nil
        }
        let gridKey = String(remainder[..<colon])
        let accountName = String(remainder[remainder.index(after: colon)...])
        guard !gridKey.isEmpty, !accountName.isEmpty else {
            return nil
        }
        return (gridKey: gridKey, accountName: accountName)
    }

    /// True when `component` is a single safe filename or directory component
    /// (non-empty, not `.` or `..`, and containing no path separators or NUL bytes).
    static func isSafePathComponent(_ component: String) -> Bool {
        guard !component.isEmpty,
              component != ".",
              component != "..",
              !component.contains("/"),
              !component.contains("\\"),
              !component.contains("\0"),
              !component.trimmingCharacters(in: CharacterSet(charactersIn: ".")).isEmpty
        else {
            return false
        }
        return true
    }

    static func sanitizeCustomGrids(_ records: [CustomGridRecord]) -> [CustomGridRecord] {
        var seenKeys = Set<String>()
        var result: [CustomGridRecord] = []
        for item in records {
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
            result.append(
                CustomGridRecord(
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
                )
            )
        }
        return result
    }

    static func sanitizeLoginProfiles(_ profiles: [LoginProfile]) -> [LoginProfile] {
        var deduplicated: [LoginProfile] = []
        for raw in profiles {
            let sanitized = LoginProfile.sanitized(
                name: raw.name,
                gridKey: raw.gridKey,
                customUrl: raw.customUrl,
                customGridLabel: raw.customGridLabel,
                start: raw.start,
                lastLoginMs: raw.lastLoginMs
            )
            guard !sanitized.name.isEmpty else { continue }
            deduplicated = upsertLoginProfile(deduplicated, sanitized)
        }
        return Array(deduplicated.prefix(LoginProfileStore.maxProfiles))
    }

    static func sanitizePreferencePayload(
        domain: String,
        storageKind: SettingsBackupPreferenceStorageKind,
        payload: String,
        customDomainSanitizers: [String: (String) -> String?] = [:]
    ) -> String? {
        guard !payload.contains("\0") else { return nil }

        if let customSanitizer = customDomainSanitizers[domain] {
            return customSanitizer(payload)
        }

        switch domain {
        case CachePreferences.prefsDomain:
            return sanitizeAccountJSONPreference(CachePreferences.self, payload: payload)
        case GraphicsRenderPreferences.prefsDomain:
            return sanitizeAccountJSONPreference(GraphicsRenderPreferences.self, payload: payload)
        case LodPreferences.prefsDomain:
            return sanitizeAccountJSONPreference(LodPreferences.self, payload: payload)
        case LoginDestinationPrivacyPreferences.prefsDomain:
            return sanitizeAccountJSONPreference(LoginDestinationPrivacyPreferences.self, payload: payload)
        case "inventory.favourites":
            let parsed = InventoryFavourites.parse(payload)
            return InventoryFavourites.serialize(parsed)
        case LindenSpendGuardrailStore.prefsDomain:
            let config = LindenSpendGuardrailConfig.fromJson(payload).clamped()
            return config.toJson()
        case LindenSpendLedgerStore.prefsDomain:
            guard let data = payload.data(using: .utf8),
                  let entries = try? JSONDecoder().decode([LindenSpendLedgerEntry].self, from: data),
                  let encoded = try? JSONEncoder().encode(entries),
                  let text = String(data: encoded, encoding: .utf8)
            else {
                return nil
            }
            return text
        default:
            switch storageKind {
            case .jsonData:
                guard let data = payload.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data),
                      JSONSerialization.isValidJSONObject(object)
                else {
                    return nil
                }
                return payload
            case .string:
                return payload
            }
        }
    }

    private static func sanitizeAccountJSONPreference<T: AccountJSONPreferences>(
        _ type: T.Type,
        payload: String
    ) -> String? {
        guard let data = payload.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(T.self, from: data)
        else {
            return nil
        }
        let normalized = decoded.normalizedForPersistence()
        guard let encoded = try? JSONEncoder().encode(normalized),
              let text = String(data: encoded, encoding: .utf8)
        else {
            return nil
        }
        return text
    }
}
