// RadarScopeStyleTests.swift — Mirror cycle 351 (STAGED, not landed)
//
// XCTest pins for `RadarScopeStyle` — the Android `RadarScreen`
// scope 4-pack style branches (`PeopleScreens.kt:462-880`, blob
// `4f540701…`, commit `a60b1d1c`, v2.0.0.106) translated to iOS.
// Every number asserted here is read from the Kotlin blob; the
// vectors script (`test-vectors/c351-ios-radarscope-vectors.py`)
// re-parses the same tables independently from the blob.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class RadarScopeStyleTests: XCTestCase {
    // MARK: - Scope geometry

    func testScopeRadiusIs46PercentOfMinDimension() {
        XCTAssertEqual(RadarScopeStyle.scopeRadius(minDimension: 200), 92, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.scopeRadius(minDimension: 100), 46, accuracy: 0.001)
    }

    func testRangeRadiusFactors() {
        // 20/256 say, 96/256 shout (RadarAccessibility constants).
        XCTAssertEqual(RadarScopeStyle.sayRadiusFactor, 20.0 / 256.0, accuracy: 0.0001)
        XCTAssertEqual(RadarScopeStyle.shoutRadiusFactor, 96.0 / 256.0, accuracy: 0.0001)
    }

    func testConeRadiusFloor() {
        // max(sayRadius * 1.45, 24).
        XCTAssertEqual(RadarScopeStyle.coneRadius(sayRadius: 10), 24, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.coneRadius(sayRadius: 100), 145, accuracy: 0.001)
    }

    // MARK: - Frame (surface / border / shape)

    func testMediumShapeOnlyLiquidAndM3() {
        XCTAssertTrue(RadarScopeStyle.usesMediumShape(for: .liquidGlass))
        XCTAssertTrue(RadarScopeStyle.usesMediumShape(for: .m3Expressive))
        XCTAssertFalse(RadarScopeStyle.usesMediumShape(for: .pipBoy))
        XCTAssertFalse(RadarScopeStyle.usesMediumShape(for: .stargateCommand))
        XCTAssertFalse(RadarScopeStyle.usesMediumShape(for: .bottomTerminal))
        XCTAssertFalse(RadarScopeStyle.usesMediumShape(for: .lcarsSplitFrame))
    }

    func testSurfaceKindTable() {
        XCTAssertEqual(RadarScopeStyle.surfaceKind(for: .pipBoy), .background)
        XCTAssertEqual(RadarScopeStyle.surfaceKind(for: .bottomTerminal), .background)
        XCTAssertEqual(RadarScopeStyle.surfaceKind(for: .liquidGlass), .surfaceContainerLow(alpha: 0.78))
        XCTAssertEqual(RadarScopeStyle.surfaceKind(for: .m3Expressive), .surfaceContainer)
        XCTAssertEqual(RadarScopeStyle.surfaceKind(for: .lcarsSplitFrame), .surfaceContainerLow(alpha: 1.0))
    }

    func testBorderTable() {
        XCTAssertEqual(RadarScopeStyle.frameBorderWidth(for: .pipBoy), 1.5, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.frameBorderWidth(for: .stargateCommand), 1.5, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.frameBorderWidth(for: .m3Expressive), 1.25, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.frameBorderWidth(for: .liquidGlass), 1.0, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.frameBorderWidth(for: .lcarsSplitFrame), 1.0, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.borderToken(for: .pipBoy), .primary)
        XCTAssertEqual(RadarScopeStyle.borderToken(for: .liquidGlass), .onSurface)
        XCTAssertEqual(RadarScopeStyle.borderToken(for: .lcarsSplitFrame), .outlineVariant)
        XCTAssertEqual(RadarScopeStyle.borderAlpha(for: .pipBoy), 0.78, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.borderAlpha(for: .stargateCommand), 0.58, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.borderAlpha(for: .liquidGlass), 0.22, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.borderAlpha(for: .m3Expressive), 0.45, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.borderAlpha(for: .lcarsSplitFrame), 1.0, accuracy: 0.001)
    }

    // MARK: - Frame rect + crosshair

    func testFrameTable() {
        XCTAssertEqual(RadarScopeStyle.frameAlpha(for: .pipBoy), 0.72, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.frameAlpha(for: .stargateCommand), 0.52, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.frameAlpha(for: .liquidGlass), 0.24, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.frameAlpha(for: .m3Expressive), 0.42, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.frameAlpha(for: .lcarsSplitFrame), 1.0, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.frameToken(for: .liquidGlass), .onSurface)
        XCTAssertEqual(RadarScopeStyle.frameToken(for: .lcarsSplitFrame), .outlineVariant)
        XCTAssertEqual(RadarScopeStyle.frameStrokeWidth(for: .m3Expressive), 2.5, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.frameStrokeWidth(for: .pipBoy), 2.0, accuracy: 0.001)
    }

    func testCrosshairTable() {
        // PIP_BOY is the only CRT-dependent crosshair.
        XCTAssertEqual(RadarScopeStyle.crosshairAlpha(for: .pipBoy, crtEnabled: true), 0.42, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.crosshairAlpha(for: .pipBoy, crtEnabled: false), 0.30, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.crosshairAlpha(for: .pipBoy), 0.42, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.crosshairAlpha(for: .stargateCommand), 0.34, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.crosshairAlpha(for: .liquidGlass), 0.20, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.crosshairAlpha(for: .lcarsSplitFrame), 0.35, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.crosshairToken(for: .liquidGlass), .onSurface)
        XCTAssertEqual(RadarScopeStyle.crosshairToken(for: .lcarsSplitFrame), .outlineVariant)
    }

    func testBackdropDimAlpha() {
        XCTAssertEqual(RadarScopeStyle.backdropDimAlpha(for: .pipBoy), 0.54, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.backdropDimAlpha(for: .stargateCommand), 0.42, accuracy: 0.001)
    }

    // MARK: - Say / shout rings

    func testRingTable() {
        XCTAssertEqual(RadarScopeStyle.shoutRingAlpha(for: .pipBoy), 0.52, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.shoutRingAlpha(for: .liquidGlass), 0.42, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.ringStrokeWidth(for: .m3Expressive), 2.0, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.ringStrokeWidth(for: .pipBoy), 1.5, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.ringDash, [8, 6])
        XCTAssertEqual(RadarScopeStyle.sayRingAlpha(for: .pipBoy), 0.85, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.sayRingAlpha(for: .liquidGlass), 0.65, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.sayRingStrokeWidth(for: .m3Expressive), 2.4, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.sayRingStrokeWidth(for: .pipBoy), 1.75, accuracy: 0.001)
    }

    func testSayHaloKinds() {
        XCTAssertEqual(RadarScopeStyle.sayHalo(for: .liquidGlass), .liquid)
        XCTAssertEqual(RadarScopeStyle.sayHalo(for: .m3Expressive), .m3)
        XCTAssertEqual(RadarScopeStyle.sayHalo(for: .pipBoy), .none)
        XCTAssertEqual(RadarScopeStyle.sayHalo(for: .stargateCommand), .none)
    }

    // MARK: - Cone + sweep

    func testConeAlphaTable() {
        XCTAssertEqual(RadarScopeStyle.coneAlpha(for: .pipBoy, crtEnabled: true), 0.34, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.coneAlpha(for: .pipBoy, crtEnabled: false), 0.26, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.coneAlpha(for: .pipBoy), 0.34, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.coneAlpha(for: .stargateCommand), 0.30, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.coneAlpha(for: .liquidGlass), 0.22, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.coneAlpha(for: .m3Expressive), 0.32, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.coneAlpha(for: .lcarsSplitFrame), 0.26, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.coneSweepDegrees, 50, accuracy: 0.001)
    }

    func testSweepRimAndRayOnlyPipBoyAndStargate() {
        XCTAssertTrue(RadarScopeStyle.hasSweepRimAndRay(for: .pipBoy))
        XCTAssertTrue(RadarScopeStyle.hasSweepRimAndRay(for: .stargateCommand))
        XCTAssertFalse(RadarScopeStyle.hasSweepRimAndRay(for: .liquidGlass))
        XCTAssertFalse(RadarScopeStyle.hasSweepRimAndRay(for: .m3Expressive))
        XCTAssertFalse(RadarScopeStyle.hasSweepRimAndRay(for: .lcarsSplitFrame))
        XCTAssertEqual(RadarScopeStyle.sweepRimAlpha, 0.82, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.sweepRayAlpha, 0.90, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.sweepStrokeWidth, 1.75, accuracy: 0.001)
    }

    // MARK: - PIP_BOY reticle

    func testPipBoyTicks() {
        let ticks = RadarScopeStyle.pipBoyTicks()
        XCTAssertEqual(ticks.count, 16)
        // Cardinals at 0/90/180/270: 9 long, 2 wide, α0.72.
        for cardinalIndex in [0, 4, 8, 12] {
            let tick = ticks[cardinalIndex]
            XCTAssertEqual(tick.angleDegrees, CGFloat(cardinalIndex) * 22.5, accuracy: 0.001)
            XCTAssertEqual(tick.length, 9, accuracy: 0.001)
            XCTAssertEqual(tick.width, 2, accuracy: 0.001)
            XCTAssertEqual(tick.alpha, 0.72, accuracy: 0.001)
        }
        // Minor tick: 4.5 long, 1.2 wide, α0.38.
        XCTAssertEqual(ticks[1].angleDegrees, 22.5, accuracy: 0.001)
        XCTAssertEqual(ticks[1].length, 4.5, accuracy: 0.001)
        XCTAssertEqual(ticks[1].width, 1.2, accuracy: 0.001)
        XCTAssertEqual(ticks[1].alpha, 0.38, accuracy: 0.001)
    }

    func testPipBoyGridStepsSkipFour() {
        XCTAssertEqual(RadarScopeStyle.pipBoyGridSteps, [1, 2, 3, 5, 6, 7])
        XCTAssertEqual(RadarScopeStyle.pipBoyGridHalfTick, 4, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.pipBoyGridAlpha, 0.45, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.pipBoyGridWidth, 1.2, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.pipBoyRingAlpha(crtEnabled: true), 0.32, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.pipBoyRingAlpha(crtEnabled: false), 0.22, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.pipBoyRingWidth, 1.4, accuracy: 0.001)
    }

    // MARK: - STARGATE_COMMAND reticle

    func testStargateChevrons() {
        let chevrons = RadarScopeStyle.stargateChevrons()
        XCTAssertEqual(chevrons.count, 7)
        // Angles start at -90° and step 360/7.
        XCTAssertEqual(chevrons[0].angleDegrees, -90, accuracy: 0.001)
        XCTAssertEqual(chevrons[1].angleDegrees, -90 + 360.0 / 7.0, accuracy: 0.001)
        XCTAssertEqual(chevrons[6].angleDegrees, -90 + 6 * 360.0 / 7.0, accuracy: 0.001)
        // Spoke 0 is primary at width 3.2; the rest are secondary at 2.2.
        XCTAssertTrue(chevrons[0].isPrimary)
        XCTAssertEqual(chevrons[0].width, 3.2, accuracy: 0.001)
        for chevron in chevrons.dropFirst() {
            XCTAssertFalse(chevron.isPrimary)
            XCTAssertEqual(chevron.width, 2.2, accuracy: 0.001)
        }
        XCTAssertEqual(RadarScopeStyle.stargateRingAlpha, 0.36, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.stargateRingWidth, 1.75, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.stargateChevronOuterOffset, 4, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.stargateChevronInnerOffset, 8, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.stargateSecondaryAlpha, 0.85, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.stargateBracketLeg, 14, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.stargateBracketAlpha, 0.85, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.stargateBracketWidth, 2.5, accuracy: 0.001)
    }

    // MARK: - LIQUID_GLASS / M3_EXPRESSIVE reticles

    func testLiquidAndM3ReticleConstants() {
        XCTAssertEqual(RadarScopeStyle.liquidHaloAlpha, 0.14, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.liquidHaloWidth, 5, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.liquidRingAlpha, 0.24, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.liquidRingWidth, 1.2, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.m3FillAlpha, 0.14, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.m3RingAlpha, 0.34, accuracy: 0.001)
        XCTAssertEqual(RadarScopeStyle.m3RingWidth, 2, accuracy: 0.001)
    }

    // MARK: - Arc polygons

    func testArcPointsEndpointsAndCount() {
        let center = CGPoint(x: 100, y: 100)
        let points = RadarScopeStyle.arcPoints(center: center, radius: 50, startDegrees: -25, endDegrees: 25, steps: 10)
        XCTAssertEqual(points.count, 11)
        // Start point at -25° (east-north), end at +25° (east-south).
        XCTAssertEqual(points.first?.x ?? 0, 100 + 50 * cos(-25 * .pi / 180), accuracy: 0.001)
        XCTAssertEqual(points.first?.y ?? 0, 100 + 50 * sin(-25 * .pi / 180), accuracy: 0.001)
        XCTAssertEqual(points.last?.x ?? 0, 100 + 50 * cos(25 * .pi / 180), accuracy: 0.001)
        XCTAssertEqual(points.last?.y ?? 0, 100 + 50 * sin(25 * .pi / 180), accuracy: 0.001)
        // Every point lies on the circle.
        for point in points {
            let distance = hypot(point.x - center.x, point.y - center.y)
            XCTAssertEqual(distance, 50, accuracy: 0.001)
        }
    }
}
