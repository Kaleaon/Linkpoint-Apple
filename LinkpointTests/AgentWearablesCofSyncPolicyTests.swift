// Cycle 422 staged XCTest cases — UNVERIFIED-ON-APPLE (no Xcode).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AgentWearablesCofSyncPolicyTests: XCTestCase {
    typealias P = AgentWearablesCofSyncPolicy

    func testMandatoryAndRlvaNames() {
        for code in 0 ... 3 {
            XCTAssertTrue(P.isMandatoryBodyPart(code: code))
        }
        XCTAssertFalse(P.isMandatoryBodyPart(code: 4))
        XCTAssertEqual(P.rlvaName(code: 0), "shape")
        XCTAssertEqual(P.rlvaName(code: 13), "alpha")
        XCTAssertNil(P.rlvaName(code: 17))
    }

    func testTruncatedDecodeGuard() {
        XCTAssertEqual(P.decodedEntryCount(
            countBytePresent: false, declaredCount: 5,
            bytesAfterCount: 500
        ), 0)
        XCTAssertEqual(P.decodedEntryCount(
            countBytePresent: true, declaredCount: 3,
            bytesAfterCount: 98
        ), 2)
        XCTAssertEqual(P.decodedEntryCount(
            countBytePresent: true, declaredCount: 3,
            bytesAfterCount: 99
        ), 3)
    }

    func testSerialResetBothSites() {
        XCTAssertEqual(P.serialAfterReset(.login), 1)
        XCTAssertEqual(P.serialAfterReset(.disconnect), 1)
    }

    func testResolveLinkedSynthesis() {
        XCTAssertEqual(P.resolveLinked(
            assetType: 24, invType: 18, flags: 2, hasAssetId: true,
            targetLoaded: false, wornAssetIdKnown: true
        ),
        .synthesized(assetType: 13, assetIdKnown: true))
        XCTAssertEqual(P.resolveLinked(
            assetType: 24, invType: 18, flags: 99, hasAssetId: true,
            targetLoaded: false, wornAssetIdKnown: false
        ),
        .synthesized(assetType: 5, assetIdKnown: false))
        XCTAssertEqual(P.resolveLinked(
            assetType: 24, invType: 6, flags: 0, hasAssetId: true,
            targetLoaded: true, wornAssetIdKnown: false
        ),
        .loadedTarget)
        XCTAssertEqual(P.resolveLinked(
            assetType: 5, invType: 18, flags: 0, hasAssetId: true,
            targetLoaded: false, wornAssetIdKnown: false
        ),
        .original)
    }

    func testCreateLinkOutcomes() {
        XCTAssertEqual(P.createLinkOutcome(
            aisSucceeded: true, aisIdExtracted: true,
            udpSent: false, returnedIdParses: true
        ), .aisReturnedId)
        XCTAssertEqual(P.createLinkOutcome(
            aisSucceeded: false, aisIdExtracted: false,
            udpSent: true, returnedIdParses: true
        ), .targetIdFallback)
        XCTAssertEqual(P.createLinkOutcome(
            aisSucceeded: false, aisIdExtracted: false,
            udpSent: false, returnedIdParses: true
        ), .freshRandomId)
        XCTAssertEqual(P.linkNameTruncated(String(repeating: "x", count: 300)).count, 300)
    }

    func testCofLockingAndStale() {
        XCTAssertEqual(P.cofLocking(.removeLinks(count: 0),
                                    alreadyHoldingLock: false).locks, false)
        XCTAssertEqual(P.cofLocking(.removeLinks(count: 2),
                                    alreadyHoldingLock: true).useLockedVariant, true)
        XCTAssertEqual(P.cofLocking(.syncCof,
                                    alreadyHoldingLock: false).locks, true)
        XCTAssertTrue(P.isStaleCofEntry(
            entryIsLink: true, entryIdInSet: false,
            entryAssetIdInSet: true
        ))
        XCTAssertFalse(P.isStaleCofEntry(
            entryIsLink: false, entryIdInSet: false,
            entryAssetIdInSet: true
        ))
    }

    func testDetachRoutingAndSupplement() {
        XCTAssertEqual(P.detachRoute(
            wornDirect: true, wornViaCofLink: false,
            canDetach: false
        ), .takeOffWearable)
        XCTAssertEqual(P.detachRoute(
            wornDirect: false, wornViaCofLink: false,
            canDetach: false
        ), .rlvaRefused)
        XCTAssertEqual(P.detachRoute(
            wornDirect: false, wornViaCofLink: false,
            canDetach: true
        ), .detachTarget)
        let s = P.supplementLink(
            itemIdIsNull: false, alreadyLinked: false,
            wornName: "", slotLabel: "Jacket"
        )
        XCTAssertTrue(s.link)
        XCTAssertEqual(s.name, "Jacket")
        XCTAssertFalse(s.countsTowardSent)
    }
}

// Mirror cycle 1045: layer-order mutation release
// (Android 1fb1cd49 hypergrid COF reconciliation).
final class LayerOrderMutationRelease1045Tests: XCTestCase {
    private typealias P = LayerOrderMutationReleasePolicy

    func testTokenIssuanceByPath() {
        XCTAssertTrue(P.holdsPendingToken(.hypergridRemediation))
        XCTAssertTrue(P.holdsPendingToken(
            .savedCopyEquip(allowsMultipleLayers: true)))
        XCTAssertFalse(P.holdsPendingToken(
            .savedCopyEquip(allowsMultipleLayers: false)))
    }

    func testReconcileDeferredWhilePending() {
        XCTAssertTrue(P.shouldSkipReconcile(pendingCount: 1))
        XCTAssertTrue(P.shouldSkipReconcile(pendingCount: 3))
        XCTAssertFalse(P.shouldSkipReconcile(pendingCount: 0))
    }

    func testReleaseReconcilesOnlyOnFinalKnownToken() {
        XCTAssertTrue(P.shouldReconcileOnRelease(
            tokenWasPending: true, remainingPendingCount: 0))
        XCTAssertFalse(P.shouldReconcileOnRelease(
            tokenWasPending: true, remainingPendingCount: 1))
        XCTAssertFalse(P.shouldReconcileOnRelease(
            tokenWasPending: false, remainingPendingCount: 0))
    }

    func testReconcileGuards() {
        XCTAssertTrue(P.canReconcile(
            cofKnown: true, cofLoaded: true, cofItemCount: 2))
        XCTAssertFalse(P.canReconcile(
            cofKnown: false, cofLoaded: true, cofItemCount: 2))
        XCTAssertFalse(P.canReconcile(
            cofKnown: true, cofLoaded: false, cofItemCount: 2))
        XCTAssertFalse(P.canReconcile(
            cofKnown: true, cofLoaded: true, cofItemCount: 0))
    }
}
