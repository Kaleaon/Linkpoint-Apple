// LinkpointTests — round-trip, selective restore, conflict resolution, security,
// and fail-closed validation tests for `SettingsBackupStore`.

import Foundation
@testable import LinkpointCore
import XCTest

final class SettingsBackupTests: XCTestCase {
    private var suiteNames: [String] = []
    private var tempDirectories: [URL] = []

    override func tearDown() {
        for suite in suiteNames {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }
        suiteNames.removeAll()
        for dir in tempDirectories {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirectories.removeAll()
        super.tearDown()
    }

    private func makeIsolatedDefaults() -> UserDefaults {
        let suite = "app.linkpoint.tests.backup.\(UUID().uuidString)"
        suiteNames.append(suite)
        guard let defaults = UserDefaults(suiteName: suite) else {
            fatalError("Failed to create isolated UserDefaults suite \(suite)")
        }
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func makeTempRoot() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-backup-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirectories.append(dir)
        return dir
    }

    // MARK: - Full Round-Trip Across All 3 Groups

    func testFullRoundTripAcrossFreshDefaultsAndTempDirectories() throws {
        let sourceDefaults = makeIsolatedDefaults()
        let destDefaults = makeIsolatedDefaults()
        let sourceRoot = try makeTempRoot()
        let destRoot = try makeTempRoot()

        // 1. Global settings: custom grids + login profiles
        let customGrid = CustomGridStore.upsert(
            label: "OSGrid Community",
            loginUrl: "https://login.osgrid.org/",
            allowInsecureHTTP: false,
            buyCurrencyUrl: "https://osgrid.org/currency",
            key: "custom:osgrid-comm",
            in: sourceDefaults
        )
        XCTAssertNotNil(customGrid)

        let agniProfile = LoginProfile(
            name: "Alice Resident",
            gridKey: "agni",
            start: "home",
            lastLoginMs: 1_700_000_000_000
        )
        let customProfile = LoginProfile(
            name: "Bob Builder",
            gridKey: "custom:osgrid-comm",
            customUrl: "https://login.osgrid.org/",
            customGridLabel: "OSGrid Community",
            start: "last",
            lastLoginMs: 1_700_000_100_000
        )
        LoginProfileStore.save([agniProfile, customProfile], to: sourceDefaults)

        // 2. All 12 AccountUserDefaults preference domains
        var graphics = GraphicsRenderPreferences.default
        graphics.drawDistanceMeters = 256
        graphics.lodFactor = 2.0
        graphics.save(gridKey: "agni", name: "Alice Resident", defaults: sourceDefaults)

        var cachePrefs = CachePreferences.default
        cachePrefs.totalLimitMb = 2_048
        cachePrefs.isEnabled = true
        cachePrefs.save(gridKey: "agni", name: "Alice Resident", defaults: sourceDefaults)

        let lodPrefs = LodPreferences(lodFactor: 2.5, drawDistance: 320, showLodDebug: true)
        lodPrefs.save(gridKey: "custom:osgrid-comm", name: "Bob Builder", defaults: sourceDefaults)

        let privacyPrefs = LoginDestinationPrivacyPreferences(showDestinationsAtLogin: false)
        privacyPrefs.save(gridKey: "agni", name: "Alice Resident", defaults: sourceDefaults)

        let favID = UUID()
        InventoryFavouritesStore.save([favID], gridKey: "agni", name: "Alice Resident", defaults: sourceDefaults)

        var guardrailConfig = LindenSpendGuardrailConfig()
        guardrailConfig.dailyCapLinden = 1_500
        guardrailConfig.singlePaymentThresholdLinden = 500
        LindenSpendGuardrailStore.save(
            guardrailConfig,
            gridKey: "agni",
            name: "Alice Resident",
            defaults: sourceDefaults
        )

        let ledgerEntry = LindenSpendLedgerEntry(
            id: 42,
            timestampMs: 1_700_000_050_000,
            amount: 100,
            targetId: nil,
            targetName: "Shop Bot"
        )
        AccountUserDefaults.saveJSON(
            [ledgerEntry],
            domain: LindenSpendLedgerStore.prefsDomain,
            gridKey: "agni",
            name: "Alice Resident",
            defaults: sourceDefaults
        )

        // App-only preference domains stored under AccountUserDefaults keys
        AccountUserDefaults.saveJSON(
            ["allowLeftClick": true, "debug": false],
            domain: "animesh",
            gridKey: "agni",
            name: "Alice Resident",
            defaults: sourceDefaults
        )
        AccountUserDefaults.saveJSON(
            ["enabled": true],
            domain: "cmdline",
            gridKey: "agni",
            name: "Alice Resident",
            defaults: sourceDefaults
        )
        AccountUserDefaults.saveJSON(
            ["enabled": true],
            domain: "macros",
            gridKey: "agni",
            name: "Alice Resident",
            defaults: sourceDefaults
        )
        AccountUserDefaults.saveJSON(
            ["enabled": true, "selectedRuleSet": "Default"],
            domain: "omnifilter",
            gridKey: "agni",
            name: "Alice Resident",
            defaults: sourceDefaults
        )
        AccountUserDefaults.saveString(
            "# linkpoint-textmode v1\nno_asset_fetch=true\n",
            domain: "textmode",
            gridKey: "agni",
            name: "Alice Resident",
            defaults: sourceDefaults
        )

        // 3. AccountFileStore preset & settings files
        let cameraStore = AccountFileStore(category: "camera", rootDirectory: sourceRoot)
        XCTAssertTrue(
            cameraStore.saveString(
                "# linkpoint-camera-presets v1\npreset=Portrait\n",
                fileName: "camera-presets.txt",
                gridKey: "agni",
                name: "Alice Resident"
            )
        )
        let appearanceStore = AccountFileStore(category: "appearance", rootDirectory: sourceRoot)
        XCTAssertTrue(
            appearanceStore.saveString(
                "palette=obsidian\nlayout=modern\n",
                fileName: "appearance.txt",
                gridKey: "agni",
                name: "Alice Resident"
            )
        )
        let macroFileStore = AccountFileStore(
            category: "macros",
            sanitizationPolicy: .collapseUnderscoreRuns,
            rootDirectory: sourceRoot
        )
        XCTAssertTrue(
            macroFileStore.saveString(
                "/say Hello world\n",
                fileName: "greet.txt",
                gridKey: "agni",
                name: "Alice Resident"
            )
        )

        // Export to JSON data
        let exportedData = try SettingsBackupStore.exportData(
            defaults: sourceDefaults,
            rootDirectory: sourceRoot,
            appVersion: "2.4.0",
            now: Date(timeIntervalSince1970: 1_750_000_000)
        )

        // Decode & preview
        let decoded = try SettingsBackupStore.decodeBundle(from: exportedData)
        let preview = SettingsBackupStore.preview(for: decoded)
        XCTAssertEqual(preview.appVersion, "2.4.0")
        XCTAssertEqual(
            preview.availableGroups,
            [.globalSettings, .accountPreferences, .accountFiles]
        )
        XCTAssertEqual(preview.customGridCount, 1)
        XCTAssertEqual(preview.loginProfileCount, 2)
        XCTAssertEqual(preview.preferenceEntryCount, 12)
        XCTAssertEqual(preview.preferenceDomainCounts.count, 12)
        XCTAssertEqual(preview.fileEntryCount, 3)
        XCTAssertTrue(preview.includedAccounts.contains("Alice Resident (agni)"))
        XCTAssertTrue(preview.includedAccounts.contains("Bob Builder (custom:osgrid-comm)"))

        // Restore into fresh UserDefaults and temp directory
        let report = try SettingsBackupStore.restore(
            decoded,
            selectedGroups: [.globalSettings, .accountPreferences, .accountFiles],
            conflictMode: .replace,
            defaults: destDefaults,
            rootDirectory: destRoot
        )
        XCTAssertEqual(report.restoredCustomGridCount, 1)
        XCTAssertEqual(report.restoredLoginProfileCount, 2)
        XCTAssertEqual(report.restoredPreferenceCount, 12)
        XCTAssertEqual(report.restoredFileCount, 3)
        XCTAssertEqual(report.skippedPreferenceCount, 0)
        XCTAssertEqual(report.skippedFileCount, 0)

        // Verify restored global stores
        let restoredGrids = CustomGridStore.load(from: destDefaults)
        XCTAssertEqual(restoredGrids.count, 1)
        XCTAssertEqual(restoredGrids.first?.key, "custom:osgrid-comm")
        XCTAssertEqual(restoredGrids.first?.label, "OSGrid Community")

        let restoredProfiles = LoginProfileStore.load(from: destDefaults)
        XCTAssertEqual(restoredProfiles.count, 2)
        XCTAssertEqual(restoredProfiles.first?.name, "Bob Builder")

        // Verify restored preferences (including custom:<id> grid key)
        let restoredGraphics = GraphicsRenderPreferences.load(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: destDefaults
        )
        XCTAssertEqual(restoredGraphics.drawDistanceMeters, 256)
        XCTAssertEqual(restoredGraphics.lodFactor, 2.0)

        let restoredLod = LodPreferences.load(
            gridKey: "custom:osgrid-comm",
            name: "Bob Builder",
            defaults: destDefaults
        )
        XCTAssertEqual(restoredLod.drawDistance, 320)
        XCTAssertTrue(restoredLod.showLodDebug)

        let restoredCache = CachePreferences.load(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: destDefaults
        )
        XCTAssertEqual(restoredCache.totalLimitMb, 2_048)

        let restoredPrivacy = LoginDestinationPrivacyPreferences.load(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: destDefaults
        )
        XCTAssertFalse(restoredPrivacy.showDestinationsAtLogin)

        let restoredFavs = InventoryFavouritesStore.load(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: destDefaults
        )
        XCTAssertEqual(restoredFavs, [favID])

        let restoredGuardrails = LindenSpendGuardrailStore.load(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: destDefaults
        )
        XCTAssertEqual(restoredGuardrails.dailyCapLinden, 1_500)
        XCTAssertEqual(restoredGuardrails.singlePaymentThresholdLinden, 500)

        XCTAssertEqual(
            AccountUserDefaults.loadString(
                domain: "textmode",
                gridKey: "agni",
                name: "Alice Resident",
                defaults: destDefaults
            ),
            "# linkpoint-textmode v1\nno_asset_fetch=true\n"
        )

        // Verify restored AccountFileStore files
        let destCamera = AccountFileStore(category: "camera", rootDirectory: destRoot)
        XCTAssertEqual(
            destCamera.loadString(
                fileName: "camera-presets.txt",
                gridKey: "agni",
                name: "Alice Resident"
            ),
            "# linkpoint-camera-presets v1\npreset=Portrait\n"
        )
        let destAppearance = AccountFileStore(category: "appearance", rootDirectory: destRoot)
        XCTAssertEqual(
            destAppearance.loadString(
                fileName: "appearance.txt",
                gridKey: "agni",
                name: "Alice Resident"
            ),
            "palette=obsidian\nlayout=modern\n"
        )
        let destMacros = AccountFileStore(
            category: "macros",
            sanitizationPolicy: .collapseUnderscoreRuns,
            rootDirectory: destRoot
        )
        XCTAssertEqual(
            destMacros.loadString(
                fileName: "greet.txt",
                gridKey: "agni",
                name: "Alice Resident"
            ),
            "/say Hello world\n"
        )
    }

    // MARK: - Selective Group Restore & Conflict Modes

    func testSelectiveRestoreOnlyMutatesSelectedGroups() throws {
        let sourceDefaults = makeIsolatedDefaults()
        let destDefaults = makeIsolatedDefaults()
        let sourceRoot = try makeTempRoot()
        let destRoot = try makeTempRoot()

        // Seed source
        _ = CustomGridStore.upsert(
            label: "Backup Grid",
            loginUrl: "https://backup.grid.example/",
            key: "custom:backup-grid",
            in: sourceDefaults
        )
        var backupGraphics = GraphicsRenderPreferences.default
        backupGraphics.drawDistanceMeters = 384
        backupGraphics.save(gridKey: "agni", name: "Alice", defaults: sourceDefaults)
        AccountFileStore(category: "camera", rootDirectory: sourceRoot).saveString(
            "backup-camera",
            fileName: "camera-presets.txt",
            gridKey: "agni",
            name: "Alice"
        )

        // Seed existing destination
        _ = CustomGridStore.upsert(
            label: "Existing Grid",
            loginUrl: "https://existing.grid.example/",
            key: "custom:existing-grid",
            in: destDefaults
        )
        var existingGraphics = GraphicsRenderPreferences.default
        existingGraphics.drawDistanceMeters = 96
        existingGraphics.save(gridKey: "agni", name: "Alice", defaults: destDefaults)
        AccountFileStore(category: "camera", rootDirectory: destRoot).saveString(
            "existing-camera",
            fileName: "camera-presets.txt",
            gridKey: "agni",
            name: "Alice"
        )

        let bundle = SettingsBackupStore.exportBundle(
            defaults: sourceDefaults,
            rootDirectory: sourceRoot
        )

        // Restore ONLY accountPreferences; leave globalSettings and accountFiles untouched.
        try SettingsBackupStore.restore(
            bundle,
            selectedGroups: [.accountPreferences],
            conflictMode: .replace,
            defaults: destDefaults,
            rootDirectory: destRoot
        )

        // Preferences updated
        XCTAssertEqual(
            GraphicsRenderPreferences.load(gridKey: "agni", name: "Alice", defaults: destDefaults)
                .drawDistanceMeters,
            384
        )
        // Global grids untouched
        let grids = CustomGridStore.load(from: destDefaults)
        XCTAssertEqual(grids.map(\.key), ["custom:existing-grid"])
        // Camera preset file untouched
        XCTAssertEqual(
            AccountFileStore(category: "camera", rootDirectory: destRoot)
                .loadString(fileName: "camera-presets.txt", gridKey: "agni", name: "Alice"),
            "existing-camera"
        )
    }

    func testMergeVsReplaceConflictModesForGlobalSettings() throws {
        let destDefaults = makeIsolatedDefaults()
        _ = CustomGridStore.upsert(
            label: "Local Grid",
            loginUrl: "https://local.example/",
            key: "custom:local-1",
            in: destDefaults
        )
        LoginProfileStore.save(
            [LoginProfile(name: "Local User", gridKey: "agni", lastLoginMs: 100)],
            to: destDefaults
        )

        let incomingBundle = SettingsBackupBundle(
            exportedAtISO8601: "2026-12-20T00:00:00Z",
            appVersion: "2.0",
            globalSettings: SettingsBackupGlobalSettings(
                customGrids: [
                    CustomGridRecord(
                        key: "custom:imported-1",
                        label: "Imported Grid",
                        loginUrl: "https://imported.example/"
                    ),
                ],
                loginProfiles: [
                    LoginProfile(name: "Imported User", gridKey: "agni", lastLoginMs: 200),
                ]
            )
        )

        // Merge preserves existing + adds incoming
        try SettingsBackupStore.restore(
            incomingBundle,
            selectedGroups: [.globalSettings],
            conflictMode: .merge,
            defaults: destDefaults
        )
        XCTAssertEqual(
            Set(CustomGridStore.load(from: destDefaults).map(\.key)),
            Set(["custom:local-1", "custom:imported-1"])
        )
        XCTAssertEqual(
            Set(LoginProfileStore.load(from: destDefaults).map(\.name)),
            Set(["Local User", "Imported User"])
        )

        // Replace clears local items not in backup
        try SettingsBackupStore.restore(
            incomingBundle,
            selectedGroups: [.globalSettings],
            conflictMode: .replace,
            defaults: destDefaults
        )
        XCTAssertEqual(
            CustomGridStore.load(from: destDefaults).map(\.key),
            ["custom:imported-1"]
        )
        XCTAssertEqual(
            LoginProfileStore.load(from: destDefaults).map(\.name),
            ["Imported User"]
        )
    }

    // MARK: - Security: Zero Keychain Secrets or Asset Cache Bytes

    func testExportExcludesKeychainSecretsAndTransientAssetCaches() throws {
        let defaults = makeIsolatedDefaults()
        let root = try makeTempRoot()

        // Plant fake secret-like keys in UserDefaults to verify allowlist exclusion
        defaults.set("super-secret-password", forKey: "linkpoint.saved-password.agni:Alice")
        defaults.set("secret-device-id-1234", forKey: "linkpoint.device-id.agni:Alice")
        defaults.set("secret-mfa-hash-9999", forKey: "linkpoint.mfa-hash.agni:Alice")
        defaults.set("secret-invite-code-777", forKey: "linkpoint.local-region-invite-code.local")

        // Plant transient cache bytes under Caches/LinkpointCache and non-allowlisted category
        let cacheDir = root.appendingPathComponent("linkpoint/LinkpointCache/agni_Alice", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try Data("TRANSIENT_ASSET_CACHE_BYTES".utf8)
            .write(to: cacheDir.appendingPathComponent("texture-1.j2c"))

        let exportedData = try SettingsBackupStore.exportData(
            defaults: defaults,
            rootDirectory: root
        )
        let exportedString = String(decoding: exportedData, as: UTF8.self)

        XCTAssertFalse(exportedString.contains("super-secret-password"))
        XCTAssertFalse(exportedString.contains("secret-device-id-1234"))
        XCTAssertFalse(exportedString.contains("secret-mfa-hash-9999"))
        XCTAssertFalse(exportedString.contains("secret-invite-code-777"))
        XCTAssertFalse(exportedString.contains("linkpoint.saved-password"))
        XCTAssertFalse(exportedString.contains("linkpoint.device-id"))
        XCTAssertFalse(exportedString.contains("linkpoint.mfa-hash"))
        XCTAssertFalse(exportedString.contains("linkpoint.local-region-invite-code"))
        XCTAssertFalse(exportedString.contains("TRANSIENT_ASSET_CACHE_BYTES"))
    }

    // MARK: - Fail-Closed Validation & Sanitization

    func testDecodeRejectsOversizedCorruptAndUnsupportedSchemaPayloads() {
        // Empty
        XCTAssertThrowsError(try SettingsBackupStore.decodeBundle(from: Data())) { error in
            XCTAssertEqual(error as? SettingsBackupError, .emptyFile)
        }

        // Oversized (> custom cap)
        let oversized = Data(repeating: 0x20, count: 1_025)
        XCTAssertThrowsError(
            try SettingsBackupStore.decodeBundle(from: oversized, maxBytes: 1_024)
        ) { error in
            XCTAssertEqual(
                error as? SettingsBackupError,
                .fileTooLarge(byteCount: 1_025, maxBytes: 1_024)
            )
        }

        // Corrupt JSON
        XCTAssertThrowsError(
            try SettingsBackupStore.decodeBundle(from: Data("{not-json".utf8))
        ) { error in
            XCTAssertEqual(error as? SettingsBackupError, .invalidJSON)
        }

        // Wrong format identifier
        let wrongFormat = SettingsBackupBundle(
            schemaVersion: 1,
            formatIdentifier: "com.evil.other",
            exportedAtISO8601: "2026-12-20T00:00:00Z",
            appVersion: "1.0"
        )
        let wrongFormatData = try? SettingsBackupStore.encodeBundle(wrongFormat)
        XCTAssertThrowsError(
            try SettingsBackupStore.decodeBundle(from: wrongFormatData ?? Data())
        ) { error in
            XCTAssertEqual(error as? SettingsBackupError, .invalidFormatIdentifier("com.evil.other"))
        }

        // Unsupported schema version
        let futureVersion = SettingsBackupBundle(
            schemaVersion: 99,
            formatIdentifier: SettingsBackupBundle.expectedFormatIdentifier,
            exportedAtISO8601: "2026-12-20T00:00:00Z",
            appVersion: "9.0"
        )
        let futureVersionData = try? SettingsBackupStore.encodeBundle(futureVersion)
        XCTAssertThrowsError(
            try SettingsBackupStore.decodeBundle(from: futureVersionData ?? Data())
        ) { error in
            XCTAssertEqual(error as? SettingsBackupError, .unsupportedSchemaVersion(99))
        }
    }

    func testRestoreRejectsPathTraversalUnknownDomainsAndSanitizesEntries() throws {
        let defaults = makeIsolatedDefaults()
        let root = try makeTempRoot()

        // Out-of-range LodPreferences (drawDistance = 99999 should clamp to maxDrawDistance)
        let rawOutOfRangeLod = try JSONEncoder().encode(
            LodPreferences(lodFactor: 99.0, drawDistance: 99_999, showLodDebug: true)
        )
        let rawOutOfRangeLodString = String(decoding: rawOutOfRangeLod, as: UTF8.self)

        let hostileBundle = SettingsBackupBundle(
            exportedAtISO8601: "2026-12-20T00:00:00Z",
            appVersion: "2.0",
            globalSettings: SettingsBackupGlobalSettings(
                customGrids: [
                    // Invalid key (not custom:<id>) should be dropped
                    CustomGridRecord(key: "agni", label: "Spoof", loginUrl: "https://evil.example/"),
                    // Valid custom grid with uppercase host should normalize
                    CustomGridRecord(
                        key: "custom:valid-grid",
                        label: "  Valid Grid  ",
                        loginUrl: "HTTPS://GRID.EXAMPLE/login"
                    ),
                ],
                loginProfiles: [
                    // Blank name dropped
                    LoginProfile(name: "   ", gridKey: "agni"),
                    // Unknown grid key sanitized to "agni", invalid start sanitized to "last"
                    LoginProfile(name: "  Alice  ", gridKey: "evil_grid", start: "uri:not-valid"),
                ]
            ),
            accountPreferences: [
                // Out-of-range LOD preference should be clamped via normalizedForPersistence()
                SettingsBackupPreferenceEntry(
                    domain: LodPreferences.prefsDomain,
                    gridKey: "agni",
                    accountName: "Alice",
                    storageKind: .jsonData,
                    payload: rawOutOfRangeLodString
                ),
                // Unknown domain skipped
                SettingsBackupPreferenceEntry(
                    domain: "saved-password",
                    gridKey: "agni",
                    accountName: "Alice",
                    storageKind: .string,
                    payload: "injected"
                ),
                // Unknown grid key skipped
                SettingsBackupPreferenceEntry(
                    domain: LodPreferences.prefsDomain,
                    gridKey: "unknown_grid",
                    accountName: "Alice",
                    storageKind: .jsonData,
                    payload: rawOutOfRangeLodString
                ),
                // Corrupt JSON skipped
                SettingsBackupPreferenceEntry(
                    domain: CachePreferences.prefsDomain,
                    gridKey: "agni",
                    accountName: "Alice",
                    storageKind: .jsonData,
                    payload: "{broken-json"
                ),
            ],
            accountFiles: [
                // Path traversal in accountDirectory rejected
                SettingsBackupFileEntry(
                    category: "camera",
                    accountDirectory: "../escaped",
                    fileName: "camera-presets.txt",
                    content: "evil"
                ),
                // Path traversal in fileName rejected
                SettingsBackupFileEntry(
                    category: "camera",
                    accountDirectory: "agni_Alice",
                    fileName: "../../evil.txt",
                    content: "evil"
                ),
                // Unknown category rejected
                SettingsBackupFileEntry(
                    category: "LinkpointCache",
                    accountDirectory: "agni_Alice",
                    fileName: "asset.bin",
                    content: "evil"
                ),
                // Valid file written inside contained directory
                SettingsBackupFileEntry(
                    category: "camera",
                    accountDirectory: "agni_Alice",
                    fileName: "camera-presets.txt",
                    content: "# safe\n"
                ),
            ]
        )

        let report = try SettingsBackupStore.restore(
            hostileBundle,
            selectedGroups: [.globalSettings, .accountPreferences, .accountFiles],
            conflictMode: .replace,
            defaults: defaults,
            rootDirectory: root
        )

        XCTAssertEqual(report.restoredCustomGridCount, 1)
        XCTAssertEqual(report.restoredLoginProfileCount, 1)
        XCTAssertEqual(report.restoredPreferenceCount, 1)
        XCTAssertEqual(report.skippedPreferenceCount, 3)
        XCTAssertEqual(report.restoredFileCount, 1)
        XCTAssertEqual(report.skippedFileCount, 3)

        // Verify grid normalization
        let grids = CustomGridStore.load(from: defaults)
        XCTAssertEqual(grids.first?.key, "custom:valid-grid")
        XCTAssertEqual(grids.first?.label, "Valid Grid")
        XCTAssertEqual(grids.first?.loginUrl, "https://grid.example/login")

        // Verify profile sanitization
        let profiles = LoginProfileStore.load(from: defaults)
        XCTAssertEqual(profiles.first?.name, "Alice")
        XCTAssertEqual(profiles.first?.gridKey, "agni")
        XCTAssertEqual(profiles.first?.start, "last")

        // Verify LOD preference clamping via normalizedForPersistence()
        let restoredLod = LodPreferences.load(gridKey: "agni", name: "Alice", defaults: defaults)
        XCTAssertEqual(restoredLod.lodFactor, LodPreferences.maxLodFactor)
        XCTAssertEqual(restoredLod.drawDistance, LodPreferences.maxDrawDistance)

        // Verify no file escaped Application Support/linkpoint/
        let escapedFile = root.appendingPathComponent("linkpoint/escaped/camera-presets.txt")
        XCTAssertFalse(FileManager.default.fileExists(atPath: escapedFile.path))
        let safeContent = AccountFileStore(category: "camera", rootDirectory: root)
            .loadString(fileName: "camera-presets.txt", gridKey: "agni", name: "Alice")
        XCTAssertEqual(safeContent, "# safe\n")
    }

    // MARK: - Unified Schema v2, Cross-Platform Import & Security Denylist

    func testExportProducesCanonicalSchemaV2Envelope() throws {
        let defaults = makeIsolatedDefaults()
        let root = try makeTempRoot()
        _ = CustomGridStore.upsert(
            label: "OSGrid",
            loginUrl: "https://login.osgrid.org/",
            allowInsecureHTTP: false,
            buyCurrencyUrl: nil,
            key: "custom:osgrid",
            in: defaults
        )

        let data = try SettingsBackupStore.exportData(
            defaults: defaults,
            rootDirectory: root,
            appVersion: "3.0.0",
            now: Date(timeIntervalSince1970: 1_750_000_000)
        )

        let jsonObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        XCTAssertEqual(jsonObject["formatIdentifier"] as? String, SettingsBackupStore.formatIdentifier)
        XCTAssertEqual(jsonObject["schemaVersion"] as? Int, 2)
        XCTAssertEqual(jsonObject["sourcePlatform"] as? String, SettingsBackupStore.currentSourcePlatform)
        XCTAssertEqual(jsonObject["appVersion"] as? String, "3.0.0")
        XCTAssertNotNil(jsonObject["exportedAtUtc"] as? String)
        XCTAssertNotNil(jsonObject["portablePreferences"] as? [String: Any])
        XCTAssertNotNil(jsonObject["customGrids"] as? [[String: Any]])
    }

    func testDecodeAndroidV2EnvelopeHydratesCustomGridsAndProfiles() throws {
        let androidV2Json = """
        {
          "formatIdentifier": "app.linkpoint.settings-backup",
          "schemaVersion": 2,
          "exportedAtUtc": "2026-01-15T10:30:00Z",
          "sourcePlatform": "android",
          "appVersion": "2.9.0",
          "portablePreferences": {
            "rendering": {
              "draw_distance": { "type": "int", "value": "192" }
            }
          },
          "customGrids": [
            {
              "key": "custom:kitely",
              "label": "Kitely",
              "loginUrl": "https://grid.kitely.com:8002/",
              "allowInsecureHttp": false,
              "allowInsecureTls": false
            }
          ],
          "loginProfiles": [
            {
              "name": "Carol Explorer",
              "gridKey": "custom:kitely",
              "customUrl": "https://grid.kitely.com:8002/",
              "customGridLabel": "Kitely",
              "start": "home",
              "lastLoginMs": 1700000200000
            }
          ],
          "accountPreferences": [],
          "accountFiles": [],
          "platformExtensions": {}
        }
        """

        let bundle = try SettingsBackupStore.decodeBundle(from: Data(androidV2Json.utf8))
        XCTAssertEqual(bundle.schemaVersion, 2)
        XCTAssertEqual(bundle.customGrids.count, 1)
        XCTAssertEqual(bundle.customGrids.first?.key, "custom:kitely")
        XCTAssertEqual(bundle.loginProfiles.count, 1)
        XCTAssertEqual(bundle.loginProfiles.first?.name, "Carol Explorer")

        let destDefaults = makeIsolatedDefaults()
        let destRoot = try makeTempRoot()
        let report = try SettingsBackupStore.restore(
            bundle,
            selectedGroups: [.globalSettings],
            conflictMode: .replace,
            defaults: destDefaults,
            rootDirectory: destRoot
        )
        XCTAssertEqual(report.restoredCustomGridCount, 1)
        XCTAssertEqual(report.restoredLoginProfileCount, 1)
        XCTAssertEqual(CustomGridStore.load(from: destDefaults).first?.label, "Kitely")
    }

    func testDecodeLegacyV1AppleBackupStillSucceeds() throws {
        let legacyV1Json = """
        {
          "schemaVersion": 1,
          "exportedAt": "2025-11-01T00:00:00Z",
          "appVersion": "2.1.0",
          "customGrids": [
            {
              "key": "custom:legacy",
              "label": "Legacy Grid",
              "loginUrl": "https://legacy.example/login",
              "allowInsecureHTTP": false
            }
          ],
          "loginProfiles": [],
          "accountPreferences": [],
          "accountFiles": []
        }
        """

        let bundle = try SettingsBackupStore.decodeBundle(from: Data(legacyV1Json.utf8))
        XCTAssertEqual(bundle.schemaVersion, 1)
        XCTAssertEqual(bundle.customGrids.count, 1)
        XCTAssertEqual(bundle.customGrids.first?.key, "custom:legacy")
    }

    func testDecodeRejectsV2EnvelopeWithForbiddenSecurityKey() {
        let hostileV2Json = """
        {
          "formatIdentifier": "app.linkpoint.settings-backup",
          "schemaVersion": 2,
          "exportedAtUtc": "2026-01-15T10:30:00Z",
          "sourcePlatform": "android",
          "appVersion": "2.9.0",
          "portablePreferences": {
            "privacy_safety": {
              "rlva_enabled": { "type": "boolean", "value": "true" }
            }
          },
          "customGrids": [],
          "loginProfiles": [],
          "accountPreferences": [],
          "accountFiles": [],
          "platformExtensions": {}
        }
        """

        XCTAssertThrowsError(try SettingsBackupStore.decodeBundle(from: Data(hostileV2Json.utf8))) { error in
            guard case SettingsBackupError.forbiddenSecurityKey = error else {
                XCTFail("Expected forbiddenSecurityKey, got \(error)")
                return
            }
        }
    }

    // MARK: - Scoped & Global Reset with One-Step Undo Rollback

    func testScopedAndGlobalResetWithUndoRollbackPreservesUnrelatedKeys() throws {
        let defaults = makeIsolatedDefaults()
        let root = try makeTempRoot()

        // Seed unrelated non-backup key (simulating security/device state outside backup scope)
        defaults.set("keep-secret-device-id", forKey: "device_id")

        // Seed all 3 settings groups
        _ = CustomGridStore.upsert(
            label: "Resettable Grid",
            loginUrl: "https://reset.example/login",
            allowInsecureHTTP: false,
            buyCurrencyUrl: nil,
            key: "custom:resettable",
            in: defaults
        )
        LoginProfileStore.save(
            [LoginProfile(name: "Alice Resident", gridKey: "agni", start: "home", lastLoginMs: 1_700_000_000_000)],
            to: defaults
        )
        var graphics = GraphicsRenderPreferences.default
        graphics.drawDistanceMeters = 320
        graphics.save(gridKey: "agni", name: "Alice Resident", defaults: defaults)

        let cameraStore = AccountFileStore(category: "camera", rootDirectory: root)
        XCTAssertTrue(
            cameraStore.saveString(
                "preset=Wide\n",
                fileName: "camera-presets.txt",
                gridKey: "agni",
                name: "Alice Resident"
            )
        )

        // 1. Scoped reset: only globalSettings
        let scopedResult = try SettingsBackupStore.reset(
            groups: [.globalSettings],
            defaults: defaults,
            rootDirectory: root
        )
        XCTAssertEqual(scopedResult.report.resetGroups, [.globalSettings])
        XCTAssertTrue(CustomGridStore.load(from: defaults).isEmpty)
        XCTAssertTrue(LoginProfileStore.load(from: defaults).isEmpty)
        // Other groups remain intact
        XCTAssertEqual(
            GraphicsRenderPreferences.load(gridKey: "agni", name: "Alice Resident", defaults: defaults).drawDistanceMeters,
            320
        )
        XCTAssertEqual(
            cameraStore.loadString(fileName: "camera-presets.txt", gridKey: "agni", name: "Alice Resident"),
            "preset=Wide\n"
        )
        XCTAssertEqual(defaults.string(forKey: "device_id"), "keep-secret-device-id")

        // 2. Undo scoped reset
        _ = try SettingsBackupStore.restoreRollback(
            scopedResult.rollbackSnapshot,
            defaults: defaults,
            rootDirectory: root
        )
        XCTAssertEqual(CustomGridStore.load(from: defaults).count, 1)
        XCTAssertEqual(LoginProfileStore.load(from: defaults).count, 1)

        // 3. Global reset across all groups
        let globalResult = try SettingsBackupStore.reset(
            groups: Set(SettingsBackupGroup.allCases),
            defaults: defaults,
            rootDirectory: root
        )
        XCTAssertEqual(globalResult.report.resetGroups, Set(SettingsBackupGroup.allCases))
        XCTAssertTrue(CustomGridStore.load(from: defaults).isEmpty)
        XCTAssertNil(cameraStore.loadString(fileName: "camera-presets.txt", gridKey: "agni", name: "Alice Resident"))
        XCTAssertEqual(defaults.string(forKey: "device_id"), "keep-secret-device-id")

        // 4. Undo global reset restores all 3 groups
        _ = try SettingsBackupStore.restoreRollback(
            globalResult.rollbackSnapshot,
            defaults: defaults,
            rootDirectory: root
        )
        XCTAssertEqual(CustomGridStore.load(from: defaults).first?.key, "custom:resettable")
        XCTAssertEqual(
            GraphicsRenderPreferences.load(gridKey: "agni", name: "Alice Resident", defaults: defaults).drawDistanceMeters,
            320
        )
        XCTAssertEqual(
            cameraStore.loadString(fileName: "camera-presets.txt", gridKey: "agni", name: "Alice Resident"),
            "preset=Wide\n"
        )
    }
}
