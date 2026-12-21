import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 765 (iOS): Android RadarElevationLogic vectors.
final class RadarElevationPolicyTests: XCTestCase {
    func testCompassCardinalsAndIntercardinals() {
        XCTAssertEqual(RadarElevationPolicy.compassPoint(dx: 0, dy: 1), "North")
        XCTAssertEqual(RadarElevationPolicy.compassPoint(dx: 1, dy: 0), "East")
        XCTAssertEqual(RadarElevationPolicy.compassPoint(dx: 0, dy: -1), "South")
        XCTAssertEqual(RadarElevationPolicy.compassPoint(dx: -1, dy: 0), "West")
        // 22.5 deg = North-North-East centre.
        XCTAssertEqual(
            RadarElevationPolicy.compassPoint(dx: sin(22.5 * .pi / 180),
                                              dy: cos(22.5 * .pi / 180)),
            "North-North-East"
        )
        XCTAssertEqual(
            RadarElevationPolicy.compassPoint(dx: sin(337.5 * .pi / 180),
                                              dy: cos(337.5 * .pi / 180)),
            "North-North-West"
        )
    }

    func testCompassBoundariesAndUnknown() {
        // Just inside/outside the +11.25 deg North boundary.
        XCTAssertEqual(
            RadarElevationPolicy.compassPoint(dx: sin(11.0 * .pi / 180),
                                              dy: cos(11.0 * .pi / 180)),
            "North"
        )
        XCTAssertEqual(
            RadarElevationPolicy.compassPoint(dx: sin(11.5 * .pi / 180),
                                              dy: cos(11.5 * .pi / 180)),
            "North-North-East"
        )
        XCTAssertEqual(RadarElevationPolicy.compassPoint(dx: 0, dy: 0), "North")
        XCTAssertNil(RadarElevationPolicy.compassPoint(dx: .nan, dy: 1))
        XCTAssertNil(RadarElevationPolicy.compassPoint(dx: 1, dy: .infinity))
    }

    func testCompassLocalizedIntercardinals() {
        // s1602: 8 intercardinal keys, exact Android values.
        let fr = Locale(identifier: "fr")
        let ja = Locale(identifier: "ja")
        XCTAssertEqual(
            RadarElevationPolicy.compassPoint(
                dx: sin(22.5 * .pi / 180), dy: cos(22.5 * .pi / 180), locale: fr
            ),
            "Nord-nord-est"
        )
        XCTAssertEqual(
            RadarElevationPolicy.compassPoint(
                dx: sin(67.5 * .pi / 180), dy: cos(67.5 * .pi / 180), locale: fr
            ),
            "Est-nord-est"
        )
        XCTAssertEqual(
            RadarElevationPolicy.compassPoint(
                dx: sin(337.5 * .pi / 180), dy: cos(337.5 * .pi / 180), locale: ja
            ),
            "\u{5317}\u{5317}\u{897f}"
        )
        XCTAssertEqual(
            RadarElevationPolicy.compassPoint(dx: 0, dy: 1, locale: fr), "Nord"
        )
    }

    func testElevationDeltaAndBadge() {
        XCTAssertEqual(RadarElevationPolicy.elevationDeltaMeters(targetZ: 30, selfZ: 25), 5)
        XCTAssertEqual(RadarElevationPolicy.elevationDeltaMeters(targetZ: 20, selfZ: 25), -5)
        XCTAssertNil(RadarElevationPolicy.elevationDeltaMeters(targetZ: .nan, selfZ: 25))
        XCTAssertEqual(RadarElevationPolicy.badgeLabel(deltaMeters: 5, hideLocation: false), "+5m")
        XCTAssertEqual(RadarElevationPolicy.badgeLabel(deltaMeters: -5, hideLocation: false), "-5m")
        XCTAssertEqual(RadarElevationPolicy.badgeLabel(deltaMeters: 0, hideLocation: false), "LEVEL")
        XCTAssertEqual(RadarElevationPolicy.badgeLabel(deltaMeters: 5, hideLocation: true), "—")
        XCTAssertEqual(RadarElevationPolicy.badgeLabel(deltaMeters: nil, hideLocation: false), "—")
        XCTAssertEqual(
            RadarElevationPolicy.badgeLabel(
                deltaMeters: 0, hideLocation: false, locale: Locale(identifier: "fr")
            ),
            "NIVEAU"
        )
        XCTAssertEqual(
            RadarElevationPolicy.badgeLabel(
                deltaMeters: 0, hideLocation: false, locale: Locale(identifier: "es")
            ),
            "MISMO NIVEL"
        )
    }
}
