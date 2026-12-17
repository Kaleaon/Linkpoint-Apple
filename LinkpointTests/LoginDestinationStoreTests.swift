import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
final class LoginDestinationStoreTests: XCTestCase {
    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suiteName = "linkpoint.test.loginDestinations.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return (defaults, suiteName)
    }

    // MARK: - Recent Regions Persistence & Isolation

    func testRecentRegionsPersistAcrossReloadAndDeduplicateByRegion() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        LoginDestinationStore.recordRecentRegion(
            gridKey: "agni",
            name: "Alice Resident",
            regionName: "Ahern",
            regionHandle: 100,
            x: 128,
            y: 128,
            z: 25,
            timestampMs: 1_000,
            defaults: defaults
        )
        LoginDestinationStore.recordRecentRegion(
            gridKey: "agni",
            name: "Alice Resident",
            regionName: "Morris",
            regionHandle: 200,
            x: 64,
            y: 192,
            z: 32,
            timestampMs: 2_000,
            defaults: defaults
        )

        let recents = LoginDestinationStore.loadRecentRegions(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )
        XCTAssertEqual(recents.count, 2)
        XCTAssertEqual(recents[0].regionName, "Morris")
        XCTAssertEqual(recents[0].startLocationUri, "uri:Morris&64&192&32")
        XCTAssertEqual(recents[1].regionName, "Ahern")
        XCTAssertEqual(recents[1].startLocationUri, "uri:Ahern&128&128&25")

        // Revisiting Ahern moves it to the top without creating a duplicate entry.
        LoginDestinationStore.recordRecentRegion(
            gridKey: "agni",
            name: "Alice Resident",
            regionName: "Ahern",
            regionHandle: 100,
            x: 200,
            y: 50,
            z: 40,
            timestampMs: 3_000,
            defaults: defaults
        )
        let updated = LoginDestinationStore.loadRecentRegions(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )
        XCTAssertEqual(updated.count, 2)
        XCTAssertEqual(updated[0].regionName, "Ahern")
        XCTAssertEqual(updated[0].startLocationUri, "uri:Ahern&200&50&40")
        XCTAssertEqual(updated[1].regionName, "Morris")
    }

    func testRecentRegionsAreBounded() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        for index in 1 ... 20 {
            LoginDestinationStore.recordRecentRegion(
                gridKey: "agni",
                name: "Alice Resident",
                regionName: "Region\(index)",
                timestampMs: Int64(index * 1_000),
                defaults: defaults
            )
        }

        let recents = LoginDestinationStore.loadRecentRegions(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )
        XCTAssertEqual(recents.count, LoginDestinationStore.maxRecentRegions)
        XCTAssertEqual(recents.first?.regionName, "Region20")
    }

    // MARK: - Favorite Landmarks

    func testFavoriteLandmarksPersistAndFormatUriAndLabel() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        LoginDestinationStore.saveFavoriteLandmark(
            gridKey: "agni",
            name: "Alice Resident",
            label: "Beach Club",
            regionName: "Welcome Hub",
            x: 110,
            y: 140,
            z: 27,
            timestampMs: 5_000,
            defaults: defaults
        )

        let favorites = LoginDestinationStore.loadFavoriteLandmarks(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )
        XCTAssertEqual(favorites.count, 1)
        XCTAssertEqual(favorites[0].label, "Beach Club")
        XCTAssertEqual(favorites[0].regionName, "Welcome Hub")
        XCTAssertEqual(favorites[0].startLocationUri, "uri:Welcome Hub&110&140&27")
        XCTAssertEqual(favorites[0].menuLabel, "Beach Club — Welcome Hub")
    }

    // MARK: - Account & Grid Isolation

    func testDestinationsAreStrictlyIsolatedPerAccountAndGrid() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        LoginDestinationStore.recordRecentRegion(
            gridKey: "agni",
            name: "Alice Resident",
            regionName: "Ahern",
            timestampMs: 1_000,
            defaults: defaults
        )
        LoginDestinationStore.saveFavoriteLandmark(
            gridKey: "agni",
            name: "Alice Resident",
            label: "Alice Home",
            regionName: "Morris",
            defaults: defaults
        )

        LoginDestinationStore.recordRecentRegion(
            gridKey: "agni",
            name: "Bob Resident",
            regionName: "London City",
            timestampMs: 1_000,
            defaults: defaults
        )

        let aliceAgni = LoginDestinationStore.menuSnapshot(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )
        let bobAgni = LoginDestinationStore.menuSnapshot(
            gridKey: "agni",
            name: "Bob Resident",
            defaults: defaults
        )
        let aliceAditi = LoginDestinationStore.menuSnapshot(
            gridKey: "aditi",
            name: "Alice Resident",
            defaults: defaults
        )
        let blankAccount = LoginDestinationStore.menuSnapshot(
            gridKey: "agni",
            name: "   ",
            defaults: defaults
        )

        XCTAssertEqual(aliceAgni.favorites.map(\.label), ["Alice Home"])
        XCTAssertEqual(aliceAgni.recentRegions.map(\.regionName), ["Ahern"])
        XCTAssertEqual(bobAgni.favorites, [])
        XCTAssertEqual(bobAgni.recentRegions.map(\.regionName), ["London City"])
        XCTAssertEqual(aliceAditi.favorites, [])
        XCTAssertEqual(aliceAditi.recentRegions, [])
        XCTAssertEqual(blankAccount.favorites, [])
        XCTAssertEqual(blankAccount.recentRegions, [])
    }

    // MARK: - Privacy Toggle & Clear History

    func testPrivacyToggleHidesPersonalDestinationsWhileKeepingStarters() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        LoginDestinationStore.recordRecentRegion(
            gridKey: "agni",
            name: "Alice Resident",
            regionName: "Ahern",
            defaults: defaults
        )
        LoginDestinationStore.saveFavoriteLandmark(
            gridKey: "agni",
            name: "Alice Resident",
            label: "Studio",
            regionName: "Morris",
            defaults: defaults
        )

        LoginDestinationStore.setShowDestinationsAtLogin(
            false,
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )

        let hidden = LoginDestinationStore.menuSnapshot(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )
        XCTAssertFalse(hidden.showPersonalDestinations)
        XCTAssertTrue(hidden.favorites.isEmpty)
        XCTAssertTrue(hidden.recentRegions.isEmpty)
        XCTAssertFalse(hidden.starterDestinations.isEmpty)
        XCTAssertTrue(hidden.hasStoredPersonalHistory)
    }

    func testClearHistoryWipesOnlyTargetAccountDestinations() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        LoginDestinationStore.recordRecentRegion(
            gridKey: "agni",
            name: "Alice Resident",
            regionName: "Ahern",
            defaults: defaults
        )
        LoginDestinationStore.saveFavoriteLandmark(
            gridKey: "agni",
            name: "Alice Resident",
            label: "Studio",
            regionName: "Morris",
            defaults: defaults
        )
        LoginDestinationStore.recordRecentRegion(
            gridKey: "agni",
            name: "Bob Resident",
            regionName: "London City",
            defaults: defaults
        )

        LoginDestinationStore.clear(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )

        let alice = LoginDestinationStore.menuSnapshot(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )
        let bob = LoginDestinationStore.menuSnapshot(
            gridKey: "agni",
            name: "Bob Resident",
            defaults: defaults
        )
        XCTAssertTrue(alice.favorites.isEmpty)
        XCTAssertTrue(alice.recentRegions.isEmpty)
        XCTAssertFalse(alice.hasStoredPersonalHistory)
        XCTAssertEqual(bob.recentRegions.map(\.regionName), ["London City"])
    }

    // MARK: - Starter Destinations Grid Scoping & Fail-Open

    func testStarterDestinationsOnlyAppearForSupportedGrids() {
        let agniStarters = LoginDestinationStore.starterDestinations(forGridKey: "agni")
        XCTAssertFalse(agniStarters.isEmpty)
        for starter in agniStarters {
            XCTAssertTrue(starter.startLocationUri.hasPrefix("uri:"))
            XCTAssertFalse(starter.label.isEmpty)
        }

        XCTAssertTrue(LoginDestinationStore.starterDestinations(forGridKey: "osgrid").isEmpty)
        XCTAssertTrue(LoginDestinationStore.starterDestinations(forGridKey: "custom_123").isEmpty)
        XCTAssertTrue(LoginDestinationStore.starterDestinations(forGridKey: "local").isEmpty)
    }

    func testCorruptStoredDataFailsOpen() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let recentKey = AccountUserDefaults.key(
            domain: LoginDestinationStore.recentRegionsDomain,
            gridKey: "agni",
            name: "alice resident"
        )
        let favKey = AccountUserDefaults.key(
            domain: LoginDestinationStore.favoriteLandmarksDomain,
            gridKey: "agni",
            name: "alice resident"
        )
        let privacyKey = LoginDestinationPrivacyPreferences.prefsKey(
            gridKey: "agni",
            name: "alice resident"
        )

        defaults.set("corrupt|not|enough", forKey: recentKey)
        defaults.set(Data("{invalid json".utf8), forKey: favKey)
        defaults.set(Data("{invalid json".utf8), forKey: privacyKey)

        let snapshot = LoginDestinationStore.menuSnapshot(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )
        XCTAssertTrue(snapshot.showPersonalDestinations)
        XCTAssertTrue(snapshot.favorites.isEmpty)
        XCTAssertTrue(snapshot.recentRegions.isEmpty)
        XCTAssertFalse(snapshot.starterDestinations.isEmpty)
    }

    // MARK: - Store Wiring (TeleportStore, CommerceInventoryStore, VoiceStore)

    func testTeleportStorePersistsVisitedRegionsAcrossLogout() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = TeleportStore()
        store.loginDestinationDefaults = defaults
        store.bindSession(gridKey: "agni", name: "Alice Resident")

        store.applyRegionInfo(MinimapRegionInput(
            regionName: "Ahern",
            regionHandle: 100,
            selfPosition: (x: 120, y: 130, z: 25)
        ))
        store.applyRegionInfo(MinimapRegionInput(
            regionName: "Morris",
            regionHandle: 200,
            selfPosition: (x: 64, y: 64, z: 30)
        ))
        store.resetForLogout()

        let snapshot = LoginDestinationStore.menuSnapshot(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )
        XCTAssertEqual(Set(snapshot.recentRegions.map(\.regionName)), Set(["Ahern", "Morris"]))
    }

    func testCommerceInventoryStoreCachesStarredLandmarkAndClearsOnUnstar() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = CommerceInventoryStore()
        store.loginDestinationDefaults = defaults
        let rootId = UUID()
        let landmarkId = UUID()
        let landmarkItem = InventoryItemInfo(
            id: landmarkId,
            parentId: rootId,
            name: "Sky Sandbox",
            assetType: InventoryActionPolicy.assetLandmark,
            description: "secondlife://Ahern/100/150/500",
            assetId: UUID()
        )
        store.applyInventorySnapshot(InventorySnapshot(
            rootId: rootId,
            folders: [:],
            items: [rootId: [landmarkItem]]
        ))
        store.bindSession(gridKey: "agni", name: "Alice Resident", agentId: UUID())

        store.toggleInventoryFavourite(itemId: landmarkId)
        let afterStar = LoginDestinationStore.loadFavoriteLandmarks(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )
        XCTAssertEqual(afterStar.count, 1)
        XCTAssertEqual(afterStar[0].label, "Sky Sandbox")
        XCTAssertEqual(afterStar[0].startLocationUri, "uri:Ahern&100&150&500")

        store.toggleInventoryFavourite(itemId: landmarkId)
        let afterUnstar = LoginDestinationStore.loadFavoriteLandmarks(
            gridKey: "agni",
            name: "Alice Resident",
            defaults: defaults
        )
        XCTAssertTrue(afterUnstar.isEmpty)
    }

    func testVoiceStorePrivacyToggleAndClearHistory() {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        LoginDestinationStore.recordRecentRegion(
            gridKey: "agni",
            name: "Alice Resident",
            regionName: "Ahern",
            defaults: defaults
        )

        let voiceStore = VoiceStore()
        voiceStore.loginDestinationDefaults = defaults
        voiceStore.bindSession(gridKey: "agni", name: "Alice Resident")

        XCTAssertTrue(voiceStore.showLoginDestinationsAtLogin)
        XCTAssertTrue(voiceStore.hasLoginDestinationHistory)

        voiceStore.setShowLoginDestinationsAtLogin(false)
        XCTAssertFalse(
            LoginDestinationStore.showDestinationsAtLogin(
                gridKey: "agni",
                name: "Alice Resident",
                defaults: defaults
            )
        )

        voiceStore.clearLoginDestinationHistory()
        XCTAssertFalse(voiceStore.hasLoginDestinationHistory)
        XCTAssertNotNil(voiceStore.loginDestinationsClearedNotice)
        XCTAssertTrue(
            LoginDestinationStore.loadRecentRegions(
                gridKey: "agni",
                name: "Alice Resident",
                defaults: defaults
            ).isEmpty
        )
    }
}
