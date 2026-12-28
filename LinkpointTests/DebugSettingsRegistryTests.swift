// DebugSettingsRegistryTests.swift — Pure-Foundation unit tests for
// `DebugSettingsRegistry` covering forbidden secret key exclusion, default
// resolution, typed write round-trips across global and per-account stores,
// exact `AccountUserDefaults` on-disk compatibility, modified detection, live
// substring search and changed-only filtering, and reset-to-default behavior.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#elseif canImport(Linkpoint)
    @testable import Linkpoint
#endif

final class DebugSettingsRegistryTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var account: DebugSettingAccountContext!

    override func setUp() {
        super.setUp()
        suiteName = "app.linkpoint.debugsettings.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
        account = DebugSettingAccountContext(gridKey: "agni", accountName: "Test Resident")
    }

    override func tearDown() {
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
        defaults = nil
        suiteName = nil
        account = nil
        super.tearDown()
    }

    // MARK: - Secret Key Exclusion

    func testForbiddenSecretPrefixesAreRejectedAndAbsentFromRegistry() {
        for prefix in SettingsBackupStore.forbiddenSecretKeyPrefixes {
            XCTAssertTrue(
                DebugSettingsRegistry.isForbiddenKey(prefix),
                "Forbidden secret prefix \(prefix) must be rejected"
            )
            XCTAssertTrue(
                DebugSettingsRegistry.isForbiddenKey("\(prefix).agni:Test Resident"),
                "Account-qualified secret key under \(prefix) must be rejected"
            )
            XCTAssertNil(
                DebugSettingsRegistry.setting(forKey: prefix),
                "Registry must never resolve forbidden prefix \(prefix)"
            )
        }

        XCTAssertTrue(DebugSettingsRegistry.isForbiddenKey("  LINKPOINT.SAVED-PASSWORD.agni:Alice  "))
        XCTAssertTrue(DebugSettingsRegistry.isForbiddenKey("user_password_token"))
        XCTAssertTrue(DebugSettingsRegistry.isForbiddenKey("keychain.session.secret"))
        XCTAssertTrue(DebugSettingsRegistry.isForbiddenKey(""))

        XCTAssertFalse(DebugSettingsRegistry.isForbiddenKey("show_render_stats"))
        XCTAssertFalse(DebugSettingsRegistry.isForbiddenKey("draw_distance_meters"))

        for setting in DebugSettingsRegistry.allSettings {
            XCTAssertFalse(
                DebugSettingsRegistry.isForbiddenKey(setting.key),
                "Registered key \(setting.key) must never match a forbidden secret pattern"
            )
        }
    }

    // MARK: - Default Resolution & Global Typed Round-Trips

    func testGlobalBoolDoubleAndStringRoundTripAndReset() throws {
        let renderStats = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: RenderStatsHudPolicy.defaultsKey))
        XCTAssertEqual(renderStats.scope, .global)
        XCTAssertEqual(renderStats.read(defaults: defaults), .bool(false))
        XCTAssertFalse(renderStats.isModified(defaults: defaults))

        XCTAssertTrue(renderStats.write(.bool(true), defaults: defaults))
        XCTAssertEqual(renderStats.read(defaults: defaults), .bool(true))
        XCTAssertTrue(defaults.bool(forKey: RenderStatsHudPolicy.defaultsKey))
        XCTAssertTrue(renderStats.isModified(defaults: defaults))

        renderStats.reset(defaults: defaults)
        XCTAssertEqual(renderStats.read(defaults: defaults), .bool(false))
        XCTAssertFalse(renderStats.isModified(defaults: defaults))
        XCTAssertNil(defaults.object(forKey: RenderStatsHudPolicy.defaultsKey))

        let hudScale = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: HudOverlayLayoutPolicy.scaleKey))
        XCTAssertEqual(hudScale.read(defaults: defaults), .double(HudOverlayLayoutSettings.defaultGlobalScale))
        XCTAssertFalse(hudScale.isModified(defaults: defaults))

        XCTAssertTrue(hudScale.write(.double(1.35), defaults: defaults))
        XCTAssertTrue(hudScale.read(defaults: defaults).isEquivalent(to: .double(1.35)))
        XCTAssertTrue(hudScale.isModified(defaults: defaults))

        // Out-of-bounds double is clamped to maxGlobalScale.
        XCTAssertTrue(hudScale.write(.double(9.99), defaults: defaults))
        XCTAssertTrue(
            hudScale.read(defaults: defaults)
                .isEquivalent(to: .double(HudOverlayLayoutSettings.maxGlobalScale))
        )

        hudScale.reset(defaults: defaults)
        XCTAssertFalse(hudScale.isModified(defaults: defaults))

        let gridKey = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: "linkpoint.gridKey"))
        XCTAssertEqual(gridKey.read(defaults: defaults), .string("agni"))
        XCTAssertTrue(gridKey.write(.string("aditi"), defaults: defaults))
        XCTAssertEqual(gridKey.read(defaults: defaults), .string("aditi"))
        XCTAssertEqual(defaults.string(forKey: "linkpoint.gridKey"), "aditi")
        XCTAssertTrue(gridKey.isModified(defaults: defaults))

        gridKey.reset(defaults: defaults)
        XCTAssertEqual(gridKey.read(defaults: defaults), .string("agni"))
        XCTAssertFalse(gridKey.isModified(defaults: defaults))
    }

    // MARK: - Per-Account Typed Round-Trips & Exact On-Disk Compatibility

    func testPerAccountGraphicsIntDoubleChoiceAndSiblingPreservation() throws {
        let drawDistance = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: "draw_distance_meters"))
        let maxObjects = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: "max_drawn_objects"))
        let vsync = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: "vsync_mode"))

        XCTAssertEqual(drawDistance.scope, .perAccount)
        XCTAssertEqual(maxObjects.scope, .perAccount)
        XCTAssertEqual(vsync.scope, .perAccount)

        // Writing without an account context is safely rejected.
        XCTAssertFalse(drawDistance.write(.double(256), defaults: defaults, account: nil))
        XCTAssertFalse(drawDistance.isModified(defaults: defaults, account: nil))

        // Write multiple fields in the same `graphicsRender` per-account JSON blob.
        XCTAssertTrue(drawDistance.write(.double(256), defaults: defaults, account: account))
        XCTAssertTrue(maxObjects.write(.int(1800), defaults: defaults, account: account))
        XCTAssertTrue(vsync.write(.choice(VSyncMode.strict.key), defaults: defaults, account: account))

        // Verify exact verbatim `AccountUserDefaults` on-disk key & decoding.
        let expectedStorageKey = AccountUserDefaults.key(
            domain: GraphicsRenderPreferences.prefsDomain,
            gridKey: account.gridKey,
            name: account.accountName
        )
        XCTAssertNotNil(defaults.data(forKey: expectedStorageKey))

        let loaded = GraphicsRenderPreferences.load(
            gridKey: account.gridKey,
            name: account.accountName,
            defaults: defaults
        )
        XCTAssertEqual(loaded.drawDistanceMeters, 256, accuracy: 0.01)
        XCTAssertEqual(loaded.maxDrawnObjects, 1800)
        XCTAssertEqual(loaded.vsyncMode, .strict)

        XCTAssertTrue(drawDistance.isModified(defaults: defaults, account: account))
        XCTAssertTrue(maxObjects.isModified(defaults: defaults, account: account))
        XCTAssertTrue(vsync.isModified(defaults: defaults, account: account))

        // Resetting one field must restore its default while preserving sibling fields.
        vsync.reset(defaults: defaults, account: account)
        XCTAssertFalse(vsync.isModified(defaults: defaults, account: account))
        XCTAssertEqual(vsync.read(defaults: defaults, account: account), .choice(VSyncMode.default.key))
        XCTAssertTrue(drawDistance.isModified(defaults: defaults, account: account))
        XCTAssertEqual(maxObjects.read(defaults: defaults, account: account), .int(1800))

        // Resetting the remaining fields clears their non-default indicators.
        drawDistance.reset(defaults: defaults, account: account)
        maxObjects.reset(defaults: defaults, account: account)
        XCTAssertFalse(drawDistance.isModified(defaults: defaults, account: account))
        XCTAssertFalse(maxObjects.isModified(defaults: defaults, account: account))
    }

    func testPerAccountCacheLodPrivacyAndSpendGuardrailsRoundTrip() throws {
        let cacheLimit = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: "cache_total_limit_mb"))
        let showLodDebug = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: "show_lod_debug"))
        let showDestinations = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: "login_show_destinations"))
        let spendMode = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: "spend_guardrail_mode"))
        let dailyCap = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: "spend_guardrail_daily_cap"))

        XCTAssertTrue(cacheLimit.write(.int(2048), defaults: defaults, account: account))
        XCTAssertTrue(showLodDebug.write(.bool(true), defaults: defaults, account: account))
        XCTAssertTrue(showDestinations.write(.bool(false), defaults: defaults, account: account))
        XCTAssertTrue(spendMode.write(.choice(SpendGuardrailMode.hardBlock.wireName), defaults: defaults, account: account))
        XCTAssertTrue(dailyCap.write(.int(500), defaults: defaults, account: account))

        XCTAssertEqual(
            CachePreferences.load(gridKey: account.gridKey, name: account.accountName, defaults: defaults).totalLimitMb,
            2048
        )
        XCTAssertTrue(
            LodPreferences.load(gridKey: account.gridKey, name: account.accountName, defaults: defaults).showLodDebug
        )
        XCTAssertFalse(
            LoginDestinationPrivacyPreferences.load(
                gridKey: account.gridKey,
                name: account.accountName,
                defaults: defaults
            ).showDestinationsAtLogin
        )
        let spendConfig = LindenSpendGuardrailStore.load(
            gridKey: account.gridKey,
            name: account.accountName,
            defaults: defaults
        )
        XCTAssertEqual(spendConfig.mode, .hardBlock)
        XCTAssertEqual(spendConfig.dailyCapLinden, 500)

        // Resetting clears non-default flags.
        spendMode.reset(defaults: defaults, account: account)
        dailyCap.reset(defaults: defaults, account: account)
        XCTAssertFalse(spendMode.isModified(defaults: defaults, account: account))
        XCTAssertFalse(dailyCap.isModified(defaults: defaults, account: account))
    }

    // MARK: - Type Validation

    func testInvalidValueTypesAndUnknownChoicesAreRejected() throws {
        let renderStats = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: RenderStatsHudPolicy.defaultsKey))
        XCTAssertFalse(renderStats.write(.string("true"), defaults: defaults))
        XCTAssertFalse(renderStats.isModified(defaults: defaults))

        let vsync = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: "vsync_mode"))
        XCTAssertFalse(vsync.write(.choice("not_a_real_vsync_mode"), defaults: defaults, account: account))
        XCTAssertFalse(vsync.isModified(defaults: defaults, account: account))

        let hudScale = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: HudOverlayLayoutPolicy.scaleKey))
        XCTAssertFalse(hudScale.write(.double(.nan), defaults: defaults))
        XCTAssertFalse(hudScale.write(.double(.infinity), defaults: defaults))
        XCTAssertFalse(hudScale.isModified(defaults: defaults))
    }

    // MARK: - Live Substring Search & Show Changed Only Filtering

    func testSearchAndShowChangedOnlyFiltering() throws {
        // Initially nothing is modified.
        XCTAssertEqual(DebugSettingsRegistry.modifiedCount(defaults: defaults, account: account), 0)
        XCTAssertTrue(
            DebugSettingsRegistry.filteredSettings(
                query: "",
                showChangedOnly: true,
                defaults: defaults,
                account: account
            ).isEmpty
        )

        // Substring search matches key name (case-insensitive).
        let keyMatches = DebugSettingsRegistry.filteredSettings(
            query: "RENDER_STATS",
            showChangedOnly: false,
            defaults: defaults,
            account: account
        )
        XCTAssertTrue(keyMatches.contains { $0.key == RenderStatsHudPolicy.defaultsKey })

        // Substring search matches description text.
        let descMatches = DebugSettingsRegistry.filteredSettings(
            query: "crepuscular",
            showChangedOnly: false,
            defaults: defaults,
            account: account
        )
        XCTAssertTrue(descMatches.contains { $0.key == "aurora_god_rays_intensity" })

        // Modify two settings (one global, one per-account) and enable Show changed only.
        let renderStats = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: RenderStatsHudPolicy.defaultsKey))
        let maxObjects = try XCTUnwrap(DebugSettingsRegistry.setting(forKey: "max_drawn_objects"))
        XCTAssertTrue(renderStats.write(.bool(true), defaults: defaults))
        XCTAssertTrue(maxObjects.write(.int(1500), defaults: defaults, account: account))

        XCTAssertEqual(DebugSettingsRegistry.modifiedCount(defaults: defaults, account: account), 2)
        let changedOnly = DebugSettingsRegistry.filteredSettings(
            query: "",
            showChangedOnly: true,
            defaults: defaults,
            account: account
        )
        XCTAssertEqual(
            Set(changedOnly.map(\.key)),
            Set([RenderStatsHudPolicy.defaultsKey, "max_drawn_objects"])
        )

        // Reset one setting and verify Show changed only updates immediately.
        renderStats.reset(defaults: defaults)
        let remainingChanged = DebugSettingsRegistry.filteredSettings(
            query: "",
            showChangedOnly: true,
            defaults: defaults,
            account: account
        )
        XCTAssertEqual(remainingChanged.map(\.key), ["max_drawn_objects"])
    }
}
