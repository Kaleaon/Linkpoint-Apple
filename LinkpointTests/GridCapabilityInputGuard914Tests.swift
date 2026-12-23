import XCTest

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class GridCapabilityInputGuard914Tests:
    XCTestCase {
    private func token(
        _ generation: Int, _ gridKey: String
    ) -> GridCapabilityInputToken914 {
        GridCapabilityInputToken914(
            generation: generation, gridKey: gridKey
        )
    }

    func testSameGenerationSameGridAccepts() {
        XCTAssertEqual(
            GridCapabilityInputGuard914.decide(
                captured: token(3, "agni"),
                currentGeneration: 3,
                currentGridKey: "agni"
            ),
            .accept
        )
    }

    func testLateApplyAfterLogoutClearDrops() {
        // Producer captured gen 3; logout clear -> 4.
        let afterClear = GridCapabilityInputGuard914
            .generationAfterClear(3)
        XCTAssertEqual(afterClear, 4)
        XCTAssertEqual(
            GridCapabilityInputGuard914.decide(
                captured: token(3, "agni"),
                currentGeneration: afterClear,
                currentGridKey: "agni"
            ),
            .dropStaleGeneration
        )
    }

    func testReloginSameGridStillDropsStale() {
        // Same grid key, newer session: generation
        // alone must drop it.
        XCTAssertEqual(
            GridCapabilityInputGuard914.decide(
                captured: token(3, "osgrid"),
                currentGeneration: 5,
                currentGridKey: "osgrid"
            ),
            .dropStaleGeneration
        )
    }

    func testGridSwitchSameGenerationDrops() {
        XCTAssertEqual(
            GridCapabilityInputGuard914.decide(
                captured: token(3, "agni"),
                currentGeneration: 3,
                currentGridKey: "osgrid"
            ),
            .dropGridMismatch
        )
    }

    func testStaleGenerationWinsOverGridMismatch() {
        XCTAssertEqual(
            GridCapabilityInputGuard914.decide(
                captured: token(3, "agni"),
                currentGeneration: 4,
                currentGridKey: "osgrid"
            ),
            .dropStaleGeneration
        )
    }

    func testGenerationMonotonicAcrossClears() {
        var generation = 0
        for expected in 1 ... 5 {
            generation = GridCapabilityInputGuard914
                .generationAfterClear(generation)
            XCTAssertEqual(generation, expected)
        }
    }
}
