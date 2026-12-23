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

/// Versioned, self-describing JSON backup bundle.
struct SettingsBackupBundle: Codable, Equatable {
    static let currentSchemaVersion = 1
    static let expectedFormatIdentifier = "app.linkpoint.settings-backup"

    var schemaVersion: Int
    var formatIdentifier: String
    var exportedAtISO8601: String
    var appVersion: String
    var globalSettings: SettingsBackupGlobalSettings?
    var accountPreferences: [SettingsBackupPreferenceEntry]
    var accountFiles: [SettingsBackupFileEntry]

    init(
        schemaVersion: Int = SettingsBackupBundle.currentSchemaVersion,
        formatIdentifier: String = SettingsBackupBundle.expectedFormatIdentifier,
        exportedAtISO8601: String,
        appVersion: String,
        globalSettings: SettingsBackupGlobalSettings? = nil,
        accountPreferences: [SettingsBackupPreferenceEntry] = [],
        accountFiles: [SettingsBackupFileEntry] = []
    ) {
        self.schemaVersion = schemaVersion
        self.formatIdentifier = formatIdentifier
        self.exportedAtISO8601 = exportedAtISO8601
        self.appVersion = appVersion
        self.globalSettings = globalSettings
        self.accountPreferences = accountPreferences
        self.accountFiles = accountFiles
    }
}

/// Fail-closed validation errors returned during backup import or restore.
enum SettingsBackupError: LocalizedError, Equatable {
    case fileTooLarge(byteCount: Int, maxBytes: Int)
    case emptyFile
    case invalidJSON
    case invalidFormatIdentifier(String)
    case unsupportedSchemaVersion(Int)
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
        case .noGroupsSelected:
            return "Select at least one backup group to restore."
        }
    }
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

    /// Encodes a backup bundle into pretty-printed, deterministic UTF-8 JSON.
    static func encodeBundle(_ bundle: SettingsBackupBundle) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(bundle)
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

    /// Validates file size, JSON structure, format identifier, and schema version
    /// before returning a decoded `SettingsBackupBundle`. Fails closed on any error.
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

        let bundle: SettingsBackupBundle
        do {
            bundle = try JSONDecoder().decode(SettingsBackupBundle.self, from: data)
        } catch {
            throw SettingsBackupError.invalidJSON
        }

        guard bundle.formatIdentifier == SettingsBackupBundle.expectedFormatIdentifier else {
            throw SettingsBackupError.invalidFormatIdentifier(bundle.formatIdentifier)
        }
        guard bundle.schemaVersion == SettingsBackupBundle.currentSchemaVersion else {
            throw SettingsBackupError.unsupportedSchemaVersion(bundle.schemaVersion)
        }

        return bundle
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
        guard bundle.schemaVersion == SettingsBackupBundle.currentSchemaVersion else {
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
