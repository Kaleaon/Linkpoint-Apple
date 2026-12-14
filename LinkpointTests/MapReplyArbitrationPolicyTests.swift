// Mirror cycle 563 — XCTest mirror of Android PR #579
// (merge 38d0bdcf): the ViewerSession MapBlocks arbitration
// contract and its new regression test
// emptyMapBlockReplyDuringActiveRegionSearchDoesNotFail-
// ConcurrentTeleportLookup, translated to the iOS policy.
// Not executed here: no Xcode on this VM —
// UNVERIFIED-ON-APPLE, Appetize owed (G-563-2).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class MapReplyArbitrationPolicyTests: XCTestCase {
    private func block(_ x: Int, _ y: Int, _ name: String,
                       access: Int = 13) -> MapReplyBlock {
        MapReplyBlock(x: x, y: y, name: name, access: access)
    }

    private var sentinel: MapReplyBlock { block(0, 0, "") }

    private func arbitrate(
        blocks: [MapReplyBlock],
        searchQuery: String? = nil,
        teleportTarget: String? = "TargetSim",
        hasTeleportWaiter: Bool = true,
        emptyReplyWindowExpired: Bool = true
    ) -> MapReplyArbitration {
        MapReplyArbitrationPolicy.arbitrate(
            blocks: blocks,
            searchQuery: searchQuery,
            teleportTarget: teleportTarget,
            hasTeleportWaiter: hasTeleportWaiter,
            emptyReplyWindowExpired: emptyReplyWindowExpired
        )
    }

    func testEmptyReplyDuringActiveSearchDoesNotFailTeleport() {
        // The PR #579 regression: empty MapBlockReply while a
        // search for "Ahern" and a teleport to "TargetSim" are
        // both in flight.
        let result = arbitrate(blocks: [], searchQuery: "Ahern")
        XCTAssertTrue(result.searchWasActive)
        XCTAssertFalse(result.searchCompleted)
        XCTAssertEqual(result.teleportDecision,
                       .waitSuppressedByActiveSearch)
        XCTAssertFalse(result.teleportDecision.completesWaiter)
    }

    func testSentinelDuringSearchCompletesSearchNotTeleport() {
        let result = arbitrate(
            blocks: [block(1000, 1000, "Ahern", access: 13),
                     sentinel],
            searchQuery: "Ahern"
        )
        XCTAssertTrue(result.searchCompleted)
        XCTAssertEqual(result.accumulatedSearchBlocks.map(\.name),
                       ["Ahern"])
        XCTAssertEqual(result.teleportDecision,
                       .waitSuppressedByActiveSearch)
    }

    func testMatchedTargetCompletesEvenDuringSearch() {
        let result = arbitrate(
            blocks: [block(1050, 1060, "targetsim")],
            searchQuery: "Ahern"
        )
        XCTAssertEqual(result.teleportDecision,
                       .completeMatchedTarget)
        XCTAssertTrue(result.teleportDecision.completesWaiter)
    }

    func testUntargetedWaiterCompletesEvenDuringSearch() {
        let result = arbitrate(blocks: [], searchQuery: "Ahern",
                               teleportTarget: nil)
        XCTAssertEqual(result.teleportDecision, .completeNoTarget)
    }

    func testSentinelWithoutSearchCompletesTeleport() {
        let result = arbitrate(blocks: [sentinel])
        XCTAssertFalse(result.searchWasActive)
        XCTAssertFalse(result.searchCompleted)
        XCTAssertEqual(result.teleportDecision, .completeSentinel)
    }

    func testEmptyReplyAfterWindowWithoutSearchCompletes() {
        let result = arbitrate(blocks: [])
        XCTAssertEqual(result.teleportDecision,
                       .completeEmptyAfterActiveWindow)
    }

    func testEmptyReplyInsideWindowWaits() {
        let result = arbitrate(blocks: [],
                               emptyReplyWindowExpired: false)
        XCTAssertEqual(result.teleportDecision, .waitForReply)
    }

    func testNonMatchingBlocksWaitForReply() {
        let result = arbitrate(
            blocks: [block(1000, 1000, "Ahern")],
            searchQuery: "Ahern"
        )
        XCTAssertEqual(result.teleportDecision, .waitForReply)
        XCTAssertEqual(result.accumulatedSearchBlocks.count, 1)
    }

    func testNoWaiterNeverCompletes() {
        let result = arbitrate(blocks: [sentinel],
                               hasTeleportWaiter: false)
        XCTAssertEqual(result.teleportDecision, .noWaiter)
        XCTAssertFalse(result.teleportDecision.completesWaiter)
    }

    func testSearchAccumulationFiltersAndDedupes() {
        let blocks = [
            block(1, 1, "Ahern North"),
            block(2, 2, "ahern south", access: 21),
            block(3, 3, "Ahern Down", access: 254),
            block(4, 4, "Ahern Water", access: 255),
            block(5, 5, "Elsewhere"),
            block(1, 1, "Ahern North", access: 42),
            sentinel,
            block(0, 0, "Ahern Zero"),
        ]
        let result = arbitrate(blocks: blocks,
                               searchQuery: "AHERN")
        XCTAssertEqual(
            result.accumulatedSearchBlocks.map(\.name),
            ["Ahern North", "ahern south", "Ahern Zero"]
        )
        XCTAssertEqual(result.accumulatedSearchBlocks[0].access, 42)
        XCTAssertTrue(result.searchCompleted)
    }

    func testNamedZeroBlockIsNotSentinel() {
        XCTAssertFalse(block(0, 0, "Ahern").isCanonicalSentinel)
        XCTAssertTrue(block(0, 0, "  ").isCanonicalSentinel)
        XCTAssertFalse(block(0, 1, "").isCanonicalSentinel)
    }
}
