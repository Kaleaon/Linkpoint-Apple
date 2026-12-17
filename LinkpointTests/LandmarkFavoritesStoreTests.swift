// LandmarkFavoritesStoreTests.swift — Unit tests for per-grid landmark favorites
// persistence and ordering, TeleportHistoryDropdownPolicy filtering, and Places
// drawer inset and close-cue contracts.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
final class LandmarkFavoritesStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "LandmarkFavoritesStoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    // MARK: - Pin / Unpin / Persistence per grid

    func testPinUnpinAndPersistPerGrid() {
        let store = LandmarkFavoritesStore(defaults: defaults)
        store.bindGrid("agni")

        let idA = "11111111-1111-1111-1111-111111111111"
        let idB = "22222222-2222-2222-2222-222222222222"

        store.pin(idA.uppercased())
        store.pin(idB)
        // Idempotent duplicate pin does not duplicate or change order
        store.pin(idA)

        XCTAssertEqual(store.pinnedLandmarkIds, [idA, idB])
        XCTAssertTrue(store.isPinned(idA.uppercased()))
        XCTAssertTrue(store.isPinned(idB))

        // Separate grid starts empty and does not leak Agni favorites
        store.bindGrid("opensim.local")
        XCTAssertTrue(store.pinnedLandmarkIds.isEmpty)
        XCTAssertFalse(store.isPinned(idA))

        // Reloading Agni on a fresh store instance restores persisted order
        let reloaded = LandmarkFavoritesStore(defaults: defaults)
        reloaded.bindGrid("agni")
        XCTAssertEqual(reloaded.pinnedLandmarkIds, [idA, idB])

        // Toggle unpins and persists removal
        XCTAssertFalse(reloaded.togglePin(idA))
        XCTAssertEqual(reloaded.pinnedLandmarkIds, [idB])

        let reloadedAfterUnpin = LandmarkFavoritesStore(defaults: defaults)
        reloadedAfterUnpin.bindGrid("agni")
        XCTAssertEqual(reloadedAfterUnpin.pinnedLandmarkIds, [idB])
    }

    func testReorderAndMovePersistOrder() {
        let store = LandmarkFavoritesStore(defaults: defaults)
        store.bindGrid("agni")

        let a = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
        let b = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
        let c = "cccccccc-cccc-cccc-cccc-cccccccccccc"

        store.pin(a)
        store.pin(b)
        store.pin(c)

        store.moveUp(c)
        XCTAssertEqual(store.pinnedLandmarkIds, [a, c, b])

        store.moveDown(a)
        XCTAssertEqual(store.pinnedLandmarkIds, [c, a, b])

        store.move(landmarkId: b, toIndex: 0)
        XCTAssertEqual(store.pinnedLandmarkIds, [b, c, a])

        store.reorder(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        XCTAssertEqual(store.pinnedLandmarkIds, [c, a, b])

        let reloaded = LandmarkFavoritesStore(defaults: defaults)
        reloaded.bindGrid("agni")
        XCTAssertEqual(reloaded.pinnedLandmarkIds, [c, a, b])
    }

    func testOrderedPinnedLandmarksPreservesOrderAndIgnoresStaleIds() {
        let store = LandmarkFavoritesStore(defaults: defaults)
        store.bindGrid("agni")

        let id1 = "11111111-1111-1111-1111-111111111111"
        let id2 = "22222222-2222-2222-2222-222222222222"
        let stale = "99999999-9999-9999-9999-999999999999"

        store.pin(id2)
        store.pin(stale)
        store.pin(id1)

        let available = [
            TextModeLandmark(id: id1.uppercased(), name: "Alpha"),
            TextModeLandmark(id: id2, name: "Beta"),
            TextModeLandmark(id: "33333333-3333-3333-3333-333333333333", name: "Gamma"),
        ]

        let resolved = store.orderedPinnedLandmarks(from: available)
        XCTAssertEqual(resolved.map(\.name), ["Beta", "Alpha"])
    }

    func testPruneOrphansUnbindAndClearGridData() {
        let store = LandmarkFavoritesStore(defaults: defaults)
        store.bindGrid("aditi")

        let keep = "11111111-1111-1111-1111-111111111111"
        let orphan = "22222222-2222-2222-2222-222222222222"
        store.pin(keep)
        store.pin(orphan)

        store.pruneOrphans(validLandmarkIds: [keep.uppercased()])
        XCTAssertEqual(store.pinnedLandmarkIds, [keep])

        store.unbindGrid()
        XCTAssertNil(store.activeGridKey)
        XCTAssertTrue(store.pinnedLandmarkIds.isEmpty)

        // Unbinding does not delete persisted data
        store.bindGrid("aditi")
        XCTAssertEqual(store.pinnedLandmarkIds, [keep])

        // Clearing deletes persisted data
        store.clearGridData(gridKey: "aditi")
        XCTAssertTrue(store.pinnedLandmarkIds.isEmpty)
        let reloaded = LandmarkFavoritesStore(defaults: defaults)
        reloaded.bindGrid("aditi")
        XCTAssertTrue(reloaded.pinnedLandmarkIds.isEmpty)
    }

    // MARK: - TeleportHistoryDropdownPolicy filtering & age formatting

    func testMutationsWhileUnboundAreNoOps() {
        let store = LandmarkFavoritesStore(defaults: defaults)
        let idA = "11111111-1111-1111-1111-111111111111"
        let idB = "22222222-2222-2222-2222-222222222222"

        // Never bound: pin/toggle must not create in-memory-only
        // favorites that can never persist.
        store.pin(idA)
        XCTAssertFalse(store.togglePin(idB))
        XCTAssertTrue(store.pinnedLandmarkIds.isEmpty)

        store.bindGrid("agni")
        store.pin(idA)
        XCTAssertEqual(store.pinnedLandmarkIds, [idA])

        // After logout (unbind), mutations are no-ops and the
        // persisted per-grid favorites are untouched.
        store.unbindGrid()
        store.pin(idB)
        store.unpin(idA)
        store.move(landmarkId: idA, toIndex: 0)
        store.pruneOrphans(validLandmarkIds: [])
        XCTAssertTrue(store.pinnedLandmarkIds.isEmpty)

        store.bindGrid("agni")
        XCTAssertEqual(store.pinnedLandmarkIds, [idA])
    }

    func testTeleportHistoryDropdownPolicyFilteringAndFormatting() {
        let nowMs: Int64 = 1_700_000_000_000
        let entries = [
            TeleportHistoryEntry(
                regionName: "Ahern",
                regionHandle: 100,
                x: 128,
                y: 64,
                z: 25,
                timestampMs: nowMs - 30_000
            ),
            TeleportHistoryEntry(
                regionName: "Morris",
                regionHandle: 200,
                x: 200,
                y: 150,
                z: 40,
                timestampMs: nowMs - (15 * 60_000)
            ),
            TeleportHistoryEntry(
                regionName: "Sandbox Cordova",
                regionHandle: 300,
                x: 10,
                y: 20,
                z: 30,
                timestampMs: nowMs - (3 * 3_600_000)
            ),
        ]

        // Blank query returns all
        XCTAssertEqual(TeleportHistoryFilter.filter(entries, query: "   ").count, 3)

        // Region name + coordinate multi-token AND filtering
        let byRegionAndCoord = TeleportHistoryFilter.filter(entries, query: "ahern 128")
        XCTAssertEqual(byRegionAndCoord.map(\.regionName), ["Ahern"])

        // SLurl-like coordinate filtering
        let bySlashCoords = TeleportHistoryFilter.filter(entries, query: "200/150/40")
        XCTAssertEqual(bySlashCoords.map(\.regionName), ["Morris"])

        // Non-matching query returns empty
        XCTAssertTrue(TeleportHistoryFilter.filter(entries, query: "nonexistent").isEmpty)

        // Relative age and subtitle formatting
        XCTAssertEqual(
            TeleportHistoryDropdownPolicy.formatRecentTeleportAge(
                timestampMs: entries[0].timestampMs,
                nowMs: nowMs
            ),
            "Just now"
        )
        XCTAssertEqual(
            TeleportHistoryDropdownPolicy.formatRecentTeleportAge(
                timestampMs: entries[1].timestampMs,
                nowMs: nowMs
            ),
            "15m ago"
        )
        XCTAssertEqual(
            TeleportHistoryDropdownPolicy.formatRecentTeleportAge(
                timestampMs: entries[2].timestampMs,
                nowMs: nowMs
            ),
            "3h ago"
        )
        XCTAssertEqual(
            TeleportHistoryDropdownPolicy.itemSubtitle(entries[1], nowMs: nowMs),
            "(200, 150, 40) · 15m ago"
        )
    }

    // MARK: - Places drawer inset & close-cue contracts

    func testPlacesDrawerInsetAndCloseCueContracts() {
        XCTAssertTrue(WorldToolInsetSurface.placesDrawer.requiresKeyboardAvoidance)
        XCTAssertTrue(WorldToolInsetSurface.placesDrawer.requiresBottomSafeArea)
        XCTAssertEqual(
            UiInteractionCuePolicy.drawerCloseCues(owner: .drawer),
            [.drawerClose]
        )
    }
}
