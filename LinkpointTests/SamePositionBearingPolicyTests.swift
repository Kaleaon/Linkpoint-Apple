// Mirror cycle 772/780 — SamePositionBearingPolicy pins.
// Android 66bcaac7: same-position bearing is unknown, never North.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SamePositionBearingPolicyTests: XCTestCase {
    func testSamePositionHasNoBearing() {
        XCTAssertNil(SamePositionBearingPolicy.knownBearingDegrees(dx: 0, dy: 0))
        XCTAssertFalse(SamePositionBearingPolicy.showsBearing(dx: 0, dy: 0))
    }

    func testNonFiniteHasNoBearing() {
        XCTAssertNil(SamePositionBearingPolicy.knownBearingDegrees(dx: .nan, dy: 10))
        XCTAssertNil(SamePositionBearingPolicy.knownBearingDegrees(dx: 10, dy: .infinity))
        XCTAssertNil(SamePositionBearingPolicy.knownBearingDegrees(dx: -.infinity, dy: 0))
    }

    func testCardinalBearingsUnchanged() {
        XCTAssertEqual(SamePositionBearingPolicy.knownBearingDegrees(dx: 0, dy: 10), 0)
        XCTAssertEqual(SamePositionBearingPolicy.knownBearingDegrees(dx: 10, dy: 0), 90)
        XCTAssertEqual(SamePositionBearingPolicy.knownBearingDegrees(dx: 0, dy: -10), 180)
        XCTAssertEqual(SamePositionBearingPolicy.knownBearingDegrees(dx: -10, dy: 0), 270)
    }

    func testDiagonalAndTinyOffsetsKeepBearing() {
        let ne = SamePositionBearingPolicy.knownBearingDegrees(dx: 72, dy: 72)
        XCTAssertEqual(ne ?? -1, 45, accuracy: 0.001)
        // A genuinely tiny offset is still a direction, not zero.
        XCTAssertNotNil(SamePositionBearingPolicy.knownBearingDegrees(dx: 0.001, dy: 0))
        XCTAssertTrue(SamePositionBearingPolicy.showsBearing(dx: 0, dy: -0.001))
    }
}
