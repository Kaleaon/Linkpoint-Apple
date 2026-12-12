// Mirror cycle 441 (iOS, STAGED behind s896) — staged tests for
// FilamentRendererSafetyPolicy. Not wired into LinkpointTests
// until landing (Joe's go-ahead on s896); Apple proof pending,
// no Xcode.

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import XCTest

final class FilamentRendererSafetyPolicyTests: XCTestCase {
    typealias P = FilamentRendererSafetyPolicy

    func testSafeHandle() {
        XCTAssertEqual(P.safeHandle(nil, destroyed: false), 0)
        XCTAssertEqual(P.safeHandle(42, destroyed: true), 0)
        XCTAssertEqual(P.safeHandle(42, destroyed: false), 42)
        XCTAssertFalse(P.isValidTexture(nil, destroyed: false))
        XCTAssertTrue(P.isValidTexture(42, destroyed: false))
    }

    func testCollectAcrossAllPrimitives() {
        // Retired instance bound at primitive index 7 still counts.
        let slots: [[UInt64]] = [[0xBEEF_0000, 1, 2, 3, 4, 5, 6,
                                  0xBEEF_0007], [0, 9]]
        let active = P.collectActiveHandles(
            primitiveSlotsPerRenderable: slots, extraHandles: [0, 7]
        )
        XCTAssertTrue(active.contains(0xBEEF_0007))
        XCTAssertFalse(active.contains(0))
        XCTAssertEqual(active.count, 10)
        XCTAssertEqual(P.beaconMaterialHandle(5, usesCustomFilamat: false), 5)
        XCTAssertNil(P.beaconMaterialHandle(5, usesCustomFilamat: true))
        XCTAssertNil(P.beaconMaterialHandle(0, usesCustomFilamat: false))
    }

    func testReclaimUnused() {
        let plan = P.reclaimUnused(
            retired: [0xBEEF_0007, 0xBEEF_0000, 0xDEAD_0001],
            active: [0xBEEF_0000, 0xBEEF_0007]
        )
        XCTAssertEqual(plan.reclaimedCount, 1)
        XCTAssertEqual(plan.toDestroy, [0xDEAD_0001])
        XCTAssertEqual(plan.keptRetired, [0xBEEF_0007, 0xBEEF_0000])
        XCTAssertTrue(plan.batchCallbackFires)

        // Zero-handle purge: no double-destroy, batch still fires.
        let purge = P.reclaimUnused(retired: [0, 0x1234],
                                    active: [0x1234])
        XCTAssertEqual(purge.reclaimedCount, 0)
        XCTAssertEqual(purge.purgedZeroHandle, [0])
        XCTAssertTrue(purge.toDestroy.isEmpty)
        XCTAssertTrue(purge.batchCallbackFires)

        let empty = P.reclaimUnused(retired: [], active: [])
        XCTAssertFalse(empty.batchCallbackFires)
        XCTAssertEqual(P.destroyableHandles([0, 1, 2], destroyed: [2]),
                       [1])
    }

    func testRebindSlots() {
        let dead = P.BoundSlot(instanceHandle: 0,
                               textureParam: "uTexture",
                               useFlagParam: "uUseTexture")
        let live = P.BoundSlot(instanceHandle: 300,
                               textureParam: "uTexture",
                               useFlagParam: "uUseTexture")
        let plan = P.rebindSlots([dead, live], hasReplacement: false)
        XCTAssertEqual(plan.reboundCount, 1)
        XCTAssertEqual(plan.rebound, [live])
        XCTAssertEqual(plan.skippedDead, [dead])
        XCTAssertFalse(plan.tracksReplacement)
        XCTAssertEqual(P.rebindSlots(nil, hasReplacement: true)
            .reboundCount, 0)
        XCTAssertTrue(P.rebindSlots([live], hasReplacement: true)
            .tracksReplacement)
    }

    func testReplacementPlan() {
        let none = P.replacementPlan(replacementHandle: nil,
                                     replacementDestroyed: false,
                                     replacementIsWhite: false,
                                     replacementIsWhiteCubemap: false)
        XCTAssertTrue(none.targetIsWhitePlaceholder)
        XCTAssertTrue(none.clearUseFlag)
        XCTAssertFalse(none.trackReplacement)
        // Destroyed replacement counts as no replacement.
        let dead = P.replacementPlan(replacementHandle: 20,
                                     replacementDestroyed: true,
                                     replacementIsWhite: false,
                                     replacementIsWhiteCubemap: false)
        XCTAssertEqual(dead, none)
        let real = P.replacementPlan(replacementHandle: 20,
                                     replacementDestroyed: false,
                                     replacementIsWhite: false,
                                     replacementIsWhiteCubemap: false)
        XCTAssertTrue(real.trackReplacement)
        XCTAssertFalse(real.clearUseFlag)
        let white = P.replacementPlan(replacementHandle: 1,
                                      replacementDestroyed: false,
                                      replacementIsWhite: true,
                                      replacementIsWhiteCubemap: false)
        XCTAssertFalse(white.trackReplacement)
        XCTAssertFalse(white.targetIsWhitePlaceholder)
    }

    func testValidatedSlotsAndProjector() {
        XCTAssertEqual(P.validatedSlotsByFactory["face"]?.count, 1)
        XCTAssertEqual(P.validatedSlotsByFactory["litOpaque"]?.count, 4)
        XCTAssertEqual(P.validatedSlotsByFactory["litMasked"]?.count, 4)
        XCTAssertEqual(P.validatedSlotsByFactory["litSkinned"]?.count, 4)
        XCTAssertEqual(P.keyHandle(textureHandle: 42, destroyed: true), 0)
        XCTAssertTrue(P.projectorActive(hasProjector: true,
                                        textureHandle: 42,
                                        textureDestroyed: false))
        XCTAssertFalse(P.projectorActive(hasProjector: true,
                                         textureHandle: 42,
                                         textureDestroyed: true))
        XCTAssertFalse(P.projectorActive(hasProjector: false,
                                         textureHandle: 42,
                                         textureDestroyed: false))
    }

    func testResidentResolveAndShadows() {
        XCTAssertEqual(P.residentSlots.count, 4)
        XCTAssertEqual(P.resolveResident(hasId: true,
                                         residentHandle: 20,
                                         fetchedHandle: 10), 20)
        XCTAssertEqual(P.resolveResident(hasId: false,
                                         residentHandle: 20,
                                         fetchedHandle: 10), 10)
        XCTAssertEqual(P.resolveResident(hasId: true,
                                         residentHandle: nil,
                                         fetchedHandle: 10), 10)
        for (input, clamped, splits) in [(-1, 1, false), (0, 1, false),
                                         (1, 1, false), (2, 2, true),
                                         (3, 3, true), (4, 4, true),
                                         (5, 4, true)] {
            let plan = P.shadowPlan(cascades: input)
            XCTAssertEqual(plan.clampedCascades, clamped)
            XCTAssertEqual(plan.setsSplitPositions, splits)
            XCTAssertEqual(plan.splitArrayLength, 3)
        }
    }
}
