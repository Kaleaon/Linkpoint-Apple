import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BoundedSessionCachesPolicyTests: XCTestCase {
    func testExactCaps() {
        XCTAssertEqual(SessionCacheCaps.objectProperties, 4096)
        XCTAssertEqual(SessionCacheCaps.objectOwners, 4096)
        XCTAssertEqual(SessionCacheCaps.groupOwnedObjects, 4096)
        XCTAssertEqual(SessionCacheCaps.requestedObjectProps, 8192)
        XCTAssertEqual(SessionCacheCaps.landmarkAssets, 512)
        XCTAssertEqual(SessionCacheCaps.knownNames, 8192)
        XCTAssertEqual(SessionCacheCaps.requestedNames, 8192)
        XCTAssertEqual(SessionCacheCaps.groupNames, 2048)
        XCTAssertEqual(SessionCacheCaps.requestedGroupNames, 2048)
        XCTAssertEqual(SessionCacheCaps.animationCacheBytes,
                       8 * 1024 * 1024)
    }

    func testLruMapAccessOrderAndEviction() {
        let map = BoundedLruMap<Int, String>(maxEntries: 2)
        map.put(1, "one"); map.put(2, "two")
        XCTAssertEqual(map.get(1), "one")
        map.put(3, "three")
        XCTAssertNil(map.get(2))
        XCTAssertEqual(map.snapshot().map { $0.0 }, [1, 3])
        XCTAssertEqual(map.count, 2)
    }

    func testContainsKeyDoesNotRefresh() {
        let map = BoundedLruMap<Int, String>(maxEntries: 2)
        map.put(1, "one"); map.put(2, "two")
        XCTAssertTrue(map.containsKey(1))
        map.put(3, "three")
        XCTAssertFalse(map.containsKey(1))
        XCTAssertTrue(map.containsKey(2))
    }

    func testLruSetReAddRefreshes() {
        let set = BoundedLruSet<Int64>(maxEntries: 2)
        XCTAssertTrue(set.add(10))
        XCTAssertTrue(set.add(20))
        XCTAssertFalse(set.add(10))
        XCTAssertTrue(set.add(30))
        XCTAssertEqual(set.count, 2)
        XCTAssertEqual(set.snapshot(), [10, 30])
        XCTAssertFalse(set.contains(20))
    }

    func testZeroCapRetainsNothingAndClear() {
        let map = BoundedLruMap<Int, Int>(maxEntries: 0)
        map.put(1, 1)
        XCTAssertEqual(map.count, 0)
        let set = BoundedLruSet<Int>(maxEntries: 3)
        set.add(1); set.add(2); set.clear()
        XCTAssertEqual(set.count, 0)
        XCTAssertTrue(set.remove(9) == false)
    }

    func testEstimateAnimBytesExact() {
        let anim = AnimSizeInput(
            emoteNameLength: 5,
            joints: [(nameLength: 3, rotations: 2, positions: 1),
                     (nameLength: 0, rotations: 0, positions: 0)],
            constraints: [(sourceLength: 4, targetLength: 6)]
        )
        // 128+10 + (64+6+96+48) + 64 + (128+8+12) = 564
        XCTAssertEqual(
            BoundedSessionCachesPolicy.estimateAnimBytes(anim),
            564
        )
        let empty = AnimSizeInput(emoteNameLength: 0,
                                  joints: [], constraints: [])
        XCTAssertEqual(
            BoundedSessionCachesPolicy.estimateAnimBytes(empty),
            128
        )
    }

    func testAnimByteLruEviction() {
        let mib: Int64 = 1024 * 1024
        let entries: [(id: String, bytes: Int64)] = [
            (id: "old", bytes: 4 * mib),
            (id: "mid", bytes: 4 * mib),
            (id: "new", bytes: 4 * mib),
        ]
        XCTAssertEqual(
            BoundedSessionCachesPolicy.animEvictions(
                entriesLruFirst: entries
            ), ["old"]
        )
        XCTAssertEqual(
            BoundedSessionCachesPolicy.animEvictions(
                entriesLruFirst: [(id: "huge", bytes: 9 * mib)]
            ),
            ["huge"]
        )
        XCTAssertTrue(BoundedSessionCachesPolicy.animEvictions(
            entriesLruFirst: [(id: "a", bytes: mib)]
        ).isEmpty)
        XCTAssertTrue(BoundedSessionCachesPolicy
            .trimMemoryDrops(isFailure: false))
        XCTAssertFalse(BoundedSessionCachesPolicy
            .trimMemoryDrops(isFailure: true))
    }

    func testRegionEntryResetPreservesNames() {
        let region = BoundedSessionCachesPolicy.resetPlan(
            clearKnownNames: false
        )
        XCTAssertTrue(region.clearObjectProperties)
        XCTAssertTrue(region.clearObjectOwners)
        XCTAssertTrue(region.clearGroupOwnedObjects)
        XCTAssertTrue(region.clearRequestedObjectProps)
        XCTAssertFalse(region.clearKnownNames)
        XCTAssertFalse(region.clearGroupNames)
        XCTAssertFalse(region.clearLandmarkCache)
        let full = BoundedSessionCachesPolicy.resetPlan(
            clearKnownNames: true
        )
        XCTAssertTrue(full.clearKnownNames)
    }

    func testHintPruneRules() {
        typealias P = BoundedSessionCachesPolicy
        XCTAssertTrue(P.shouldPruneHints(
            hinted: [.srgb], residentFull: [.srgb],
            mediaResident: false, deferredThisFrame: false
        ))
        // Deferred frame retains (RGB565 restriction).
        XCTAssertFalse(P.shouldPruneHints(
            hinted: [.srgb], residentFull: [.srgb],
            mediaResident: false, deferredThisFrame: true
        ))
        // Preview only (not full) retains.
        XCTAssertFalse(P.shouldPruneHints(
            hinted: [.linear], residentFull: [],
            mediaResident: false, deferredThisFrame: false
        ))
        // One of two variants missing retains.
        XCTAssertFalse(P.shouldPruneHints(
            hinted: [.srgb, .linear], residentFull: [.srgb],
            mediaResident: false, deferredThisFrame: false
        ))
        XCTAssertTrue(P.shouldPruneHints(
            hinted: [.srgb, .linear],
            residentFull: [.srgb, .linear],
            mediaResident: false, deferredThisFrame: false
        ))
        XCTAssertTrue(P.shouldPruneHints(
            hinted: [.srgb], residentFull: [],
            mediaResident: true, deferredThisFrame: false
        ))
    }

    func testHintEvictionAndTrimTiming() {
        typealias P = BoundedSessionCachesPolicy
        XCTAssertFalse(P.shouldRemoveHintsOnEviction(
            residentVariants: [.linear]
        ))
        XCTAssertTrue(P.shouldRemoveHintsOnEviction(
            residentVariants: []
        ))
        XCTAssertTrue(P.shouldTrimNow(
            memoryWarning: true, sceneBackgrounded: false,
            touchActive: false
        ))
        XCTAssertFalse(P.shouldTrimNow(
            memoryWarning: true, sceneBackgrounded: false,
            touchActive: true
        ))
        XCTAssertFalse(P.shouldTrimNow(
            memoryWarning: false, sceneBackgrounded: false,
            touchActive: false
        ))
    }
}
