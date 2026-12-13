import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AccountUserDefaultsTests: XCTestCase {
    private struct SamplePayload: Codable, Equatable {
        var count: Int
        var label: String
    }

    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suiteName = "linkpoint.test.accountUserDefaults.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return (defaults, suiteName)
    }

    // MARK: - AccountUserDefaults

    func testKeyPreservesRawGridKeyAndNameWithoutNormalization() {
        XCTAssertEqual(
            AccountUserDefaults.key(domain: "animesh", gridKey: "agni", name: "First Last"),
            "linkpoint.animesh.agni:First Last"
        )
        XCTAssertEqual(
            AccountUserDefaults.key(domain: "inventory.favourites", gridKey: " Agni ", name: "Mixed_Case:Resident "),
            "linkpoint.inventory.favourites. Agni :Mixed_Case:Resident "
        )
    }

    func testJSONMissingCorruptAndRoundTrip() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let fallback = SamplePayload(count: 1, label: "default")

        // Missing key returns defaultValue.
        let missing = AccountUserDefaults.loadJSON(
            SamplePayload.self,
            domain: "sample",
            gridKey: "agni",
            name: "Alice Resident",
            defaultValue: fallback,
            defaults: defaults
        )
        XCTAssertEqual(missing, fallback)

        // Corrupt JSON payload returns defaultValue.
        let key = AccountUserDefaults.key(domain: "sample", gridKey: "agni", name: "Alice Resident")
        defaults.set(Data("not-json".utf8), forKey: key)
        let corrupt = AccountUserDefaults.loadJSON(
            SamplePayload.self,
            domain: "sample",
            gridKey: "agni",
            name: "Alice Resident",
            defaultValue: fallback,
            defaults: defaults
        )
        XCTAssertEqual(corrupt, fallback)

        // Valid save round-trips and stays isolated per account.
        let stored = SamplePayload(count: 42, label: "saved")
        AccountUserDefaults.saveJSON(
            stored,
            domain: "sample",
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )
        let loaded = AccountUserDefaults.loadJSON(
            SamplePayload.self,
            domain: "sample",
            gridKey: "agni",
            name: "Alice Resident",
            defaultValue: fallback,
            defaults: defaults
        )
        XCTAssertEqual(loaded, stored)

        let otherAccount = AccountUserDefaults.loadJSON(
            SamplePayload.self,
            domain: "sample",
            gridKey: "aditi",
            name: "Alice Resident",
            defaultValue: fallback,
            defaults: defaults
        )
        XCTAssertEqual(otherAccount, fallback)
    }

    func testStringMissingAndRoundTrip() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertNil(
            AccountUserDefaults.loadString(
                domain: "textmode",
                gridKey: "agni",
                name: "Bob Resident",
                defaults: defaults
            )
        )

        AccountUserDefaults.saveString(
            "no_asset_fetch=true\n",
            domain: "textmode",
            gridKey: "agni",
            name: "Bob Resident",
            defaults: defaults
        )
        XCTAssertEqual(
            AccountUserDefaults.loadString(
                domain: "textmode",
                gridKey: "agni",
                name: "Bob Resident",
                defaults: defaults
            ),
            "no_asset_fetch=true\n"
        )
        XCTAssertNil(
            AccountUserDefaults.loadString(
                domain: "textmode",
                gridKey: "agni",
                name: "Other Resident",
                defaults: defaults
            )
        )
    }

    // MARK: - GraphicsRenderPreferences

    func testGraphicsRenderPreferencesKeyDefaultsCorruptAndRoundTrip() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let gridKey = "agni"
        let name = "Graphics Tester"
        let key = GraphicsRenderPreferences.prefsKey(gridKey: gridKey, name: name)
        XCTAssertEqual(key, "linkpoint.graphicsRender.agni:Graphics Tester")

        // Missing key returns default.
        XCTAssertEqual(
            GraphicsRenderPreferences.load(gridKey: gridKey, name: name, defaults: defaults),
            .default
        )

        // Corrupt data falls back to default.
        defaults.set(Data("{corrupt".utf8), forKey: key)
        XCTAssertEqual(
            GraphicsRenderPreferences.load(gridKey: gridKey, name: name, defaults: defaults),
            .default
        )

        // Save clamps before writing to UserDefaults.
        var outOfRange = GraphicsRenderPreferences.default
        outOfRange.auroraGodRaysEnabled = false
        outOfRange.auroraGodRaysIntensity = 5.0
        outOfRange.auroraFogDensityMultiplier = 9.0
        outOfRange.auroraBloomStrength = -2.0
        outOfRange.save(gridKey: gridKey, name: name, defaults: defaults)

        let rawSavedData = try XCTUnwrap(defaults.data(forKey: key))
        let rawSaved = try JSONDecoder().decode(GraphicsRenderPreferences.self, from: rawSavedData)
        XCTAssertEqual(rawSaved.auroraGodRaysIntensity, 1.0, accuracy: 0.001)
        XCTAssertEqual(rawSaved.auroraFogDensityMultiplier, 2.0, accuracy: 0.001)
        XCTAssertEqual(rawSaved.auroraBloomStrength, 0.0, accuracy: 0.001)

        let loaded = GraphicsRenderPreferences.load(gridKey: gridKey, name: name, defaults: defaults)
        XCTAssertEqual(loaded, outOfRange.clamped())
        XCTAssertFalse(loaded.auroraGodRaysEnabled)

        // Load also clamps raw out-of-range JSON already on disk.
        let unclampedData = try JSONEncoder().encode(outOfRange)
        defaults.set(unclampedData, forKey: key)
        let loadedFromRaw = GraphicsRenderPreferences.load(gridKey: gridKey, name: name, defaults: defaults)
        XCTAssertEqual(loadedFromRaw, outOfRange.clamped())
    }

    // MARK: - LodPreferences

    func testLodPreferencesKeyDefaultsCorruptAndSymmetricClamping() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let gridKey = "aditi"
        let name = "LOD Tester"
        let key = LodPreferences.prefsKey(gridKey: gridKey, name: name)
        XCTAssertEqual(key, "linkpoint.lod.aditi:LOD Tester")

        // Missing key returns default.
        XCTAssertEqual(
            LodPreferences.load(gridKey: gridKey, name: name, defaults: defaults),
            .default
        )

        // Corrupt data falls back to default.
        defaults.set(Data("bad-lod-json".utf8), forKey: key)
        XCTAssertEqual(
            LodPreferences.load(gridKey: gridKey, name: name, defaults: defaults),
            .default
        )

        // Round-trip valid preferences.
        let custom = LodPreferences(lodFactor: 2.5, drawDistance: 256, showLodDebug: true)
        custom.save(gridKey: gridKey, name: name, defaults: defaults)
        XCTAssertEqual(
            LodPreferences.load(gridKey: gridKey, name: name, defaults: defaults),
            custom
        )

        // Symmetric clamping: save clamps before writing to UserDefaults.
        let outOfRange = LodPreferences(lodFactor: 10.0, drawDistance: 2048, showLodDebug: true)
        outOfRange.save(gridKey: gridKey, name: name, defaults: defaults)

        let rawSavedData = try XCTUnwrap(defaults.data(forKey: key))
        let rawSaved = try JSONDecoder().decode(LodPreferences.self, from: rawSavedData)
        XCTAssertEqual(rawSaved.lodFactor, LodPreferences.maxLodFactor, accuracy: 0.001)
        XCTAssertEqual(rawSaved.drawDistance, LodPreferences.maxDrawDistance)
        XCTAssertTrue(rawSaved.showLodDebug)

        let loaded = LodPreferences.load(gridKey: gridKey, name: name, defaults: defaults)
        XCTAssertEqual(loaded, outOfRange.clamped())

        // Load also clamps raw out-of-range JSON already on disk.
        let unclampedData = try JSONEncoder().encode(outOfRange)
        defaults.set(unclampedData, forKey: key)
        let loadedFromRaw = LodPreferences.load(gridKey: gridKey, name: name, defaults: defaults)
        XCTAssertEqual(loadedFromRaw, outOfRange.clamped())
    }

    // MARK: - CachePreferences

    func testCachePreferencesKeyDefaultsCorruptAndSymmetricClamping() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let gridKey = "osgrid"
        let name = "Cache Tester"
        let key = CachePreferences.prefsKey(gridKey: gridKey, name: name)
        XCTAssertEqual(key, "linkpoint.cache.osgrid:Cache Tester")

        // Missing key returns default.
        XCTAssertEqual(
            CachePreferences.load(gridKey: gridKey, name: name, defaults: defaults),
            .default
        )

        // Corrupt data falls back to default.
        defaults.set(Data("corrupt-cache".utf8), forKey: key)
        XCTAssertEqual(
            CachePreferences.load(gridKey: gridKey, name: name, defaults: defaults),
            .default
        )

        // Round-trip valid preferences.
        var custom = CachePreferences.default
        custom.totalLimitMb = 1024
        custom.isEnabled = false
        custom.bucketEnabled[CacheBucket.textures.dirName] = false
        custom.save(gridKey: gridKey, name: name, defaults: defaults)
        XCTAssertEqual(
            CachePreferences.load(gridKey: gridKey, name: name, defaults: defaults),
            custom
        )

        // Symmetric clamping: save clamps limit and sanitizes buckets before writing.
        let outOfRange = CachePreferences(
            totalLimitMb: 1,
            isEnabled: true,
            bucketEnabled: ["unknown_bucket": false, CacheBucket.sounds.dirName: false]
        )
        outOfRange.save(gridKey: gridKey, name: name, defaults: defaults)

        let rawSavedData = try XCTUnwrap(defaults.data(forKey: key))
        let rawSaved = try JSONDecoder().decode(CachePreferences.self, from: rawSavedData)
        XCTAssertEqual(rawSaved.totalLimitMb, AssetCacheManager.minTotalCacheMb)
        XCTAssertNil(rawSaved.bucketEnabled["unknown_bucket"])
        XCTAssertEqual(rawSaved.bucketEnabled[CacheBucket.sounds.dirName], false)
        XCTAssertEqual(rawSaved.bucketEnabled[CacheBucket.textures.dirName], true)

        let loaded = CachePreferences.load(gridKey: gridKey, name: name, defaults: defaults)
        XCTAssertEqual(loaded, outOfRange.clamped())

        // Load also clamps raw out-of-range JSON already on disk.
        let unclampedData = try JSONEncoder().encode(outOfRange)
        defaults.set(unclampedData, forKey: key)
        let loadedFromRaw = CachePreferences.load(gridKey: gridKey, name: name, defaults: defaults)
        XCTAssertEqual(loadedFromRaw, outOfRange.clamped())
    }

    // MARK: - InventoryFavouritesStore

    func testInventoryFavouritesStoreKeyDefaultsCorruptAndRoundTrip() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let gridKey = "agni"
        let name = "Fav Tester"
        let key = InventoryFavouritesStore.favouritesKey(gridKey: gridKey, name: name)
        XCTAssertEqual(key, "linkpoint.inventory.favourites.agni:Fav Tester")

        // Missing key returns empty set.
        XCTAssertTrue(
            InventoryFavouritesStore.load(gridKey: gridKey, name: name, defaults: defaults).isEmpty
        )

        // Corrupt payload fails open to empty set.
        defaults.set("not-a-valid-uuid\n###\nstill-bad", forKey: key)
        XCTAssertTrue(
            InventoryFavouritesStore.load(gridKey: gridKey, name: name, defaults: defaults).isEmpty
        )

        // Save returns true on read-back match and round-trips exact UUIDs.
        let ids: Set<UUID> = [UUID(), UUID()]
        XCTAssertTrue(
            InventoryFavouritesStore.save(ids, gridKey: gridKey, name: name, defaults: defaults)
        )
        XCTAssertEqual(
            InventoryFavouritesStore.load(gridKey: gridKey, name: name, defaults: defaults),
            ids
        )
    }

    #if !canImport(LinkpointCore)

        // MARK: - MacroPreferences (app target only; imports linkpoint_base)

        func testMacroPreferencesSymmetricClamping() throws {
            let (defaults, suiteName) = makeIsolatedDefaults()
            defer { defaults.removePersistentDomain(forName: suiteName) }

            let gridKey = "agni"
            let name = "Macro Tester"
            let key = MacroPreferences.prefsKey(gridKey: gridKey, name: name)
            XCTAssertEqual(key, "linkpoint.macros.agni:Macro Tester")

            let outOfRange = MacroPreferences(
                automationScriptName: "",
                commandPrefix: "",
                acceptLslCommands: true,
                lslCommandPrefix: "",
                maxStepsPerRun: 999_999
            )
            outOfRange.save(gridKey: gridKey, name: name, defaults: defaults)

            let rawSavedData = try XCTUnwrap(defaults.data(forKey: key))
            let rawSaved = try JSONDecoder().decode(MacroPreferences.self, from: rawSavedData)
            XCTAssertEqual(rawSaved, outOfRange.clamped())

            let unclampedData = try JSONEncoder().encode(outOfRange)
            defaults.set(unclampedData, forKey: key)
            let loadedFromRaw = MacroPreferences.load(gridKey: gridKey, name: name, defaults: defaults)
            XCTAssertEqual(loadedFromRaw, outOfRange.clamped())
        }
    #endif
}
