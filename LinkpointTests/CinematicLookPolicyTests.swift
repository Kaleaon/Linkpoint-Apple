// Mirror cycle 417 (STAGED) — XCTest mirror of the Android
// 087c87c7 CinematicLook contract. Runs at first Xcode build;
// Apple proof pending (no Xcode in the staging sandbox).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CinematicLookPolicyTests: XCTestCase {
    func testDefaultsResolveNeutralAndInactive() {
        let r = CinematicLookState().resolve()
        XCTAssertEqual(r.filter, .neutral)
        XCTAssertEqual(r.toneMapper, .neutral)
        XCTAssertEqual(r.exposure, 0, accuracy: 1e-9)
        XCTAssertEqual(r.contrast, 1, accuracy: 1e-9)
        XCTAssertEqual(r.saturation, 1, accuracy: 1e-9)
        XCTAssertEqual(r.temperature, 0, accuracy: 1e-9)
        XCTAssertFalse(r.depthOfFieldEnabled)
        XCTAssertEqual(r.focusDistanceMeters, 4.0, accuracy: 1e-9)
        XCTAssertEqual(r.fStop, 2.8, accuracy: 1e-9)
        XCTAssertEqual(r.circleOfConfusion, 1, accuracy: 1e-9)
        XCTAssertFalse(r.isolateSubject)
        XCTAssertEqual(r.backdrop, .world)
        XCTAssertFalse(r.isActive)
    }

    func testPresetValuesAndLabels() {
        XCTAssertEqual(PhotoLookFilter.allCases.map(\.label),
                       ["Neutral", "Golden Film", "Noir B&W",
                        "Cyber Neon", "Pastel Dream", "Arctic Frost"])
        XCTAssertEqual(PhotoLookFilter.noir.saturation, 0.04, accuracy: 1e-9)
        XCTAssertEqual(PhotoLookFilter.goldenFilm.temperature, 0.26, accuracy: 1e-9)
        XCTAssertEqual(PhotoLookFilter.arcticFrost.temperature, -0.34, accuracy: 1e-9)
        XCTAssertEqual(ToneMapperCurve.allCases.count, 4)
        XCTAssertEqual(StudioBackdropMode.chromaGreen.green, 0.78, accuracy: 1e-9)
        XCTAssertFalse(StudioBackdropMode.world.isolatesSubject)
    }

    func testResolveClamps() {
        var s = CinematicLookState()
        s.exposure = 99; s.contrast = 99; s.saturation = -1
        s.temperature = -99; s.focusDistanceMeters = 999; s.fStop = 0.1
        let r = s.resolve()
        XCTAssertEqual(r.exposure, 2.5, accuracy: 1e-9)
        XCTAssertEqual(r.contrast, 2, accuracy: 1e-9)
        XCTAssertEqual(r.saturation, 0, accuracy: 1e-9)
        XCTAssertEqual(r.temperature, -1, accuracy: 1e-9)
        XCTAssertEqual(r.focusDistanceMeters, 120, accuracy: 1e-9)
        XCTAssertEqual(r.fStop, 1.4, accuracy: 1e-9)
        XCTAssertEqual(r.circleOfConfusion, 2, accuracy: 1e-9)
    }

    func testActiveThresholdBoundary() {
        var s = CinematicLookState()
        s.exposure = 0.02
        XCTAssertFalse(s.resolve().gradeActive)
        s.exposure = 0.021
        XCTAssertTrue(s.resolve().gradeActive)
    }

    func testBackdropNeedsIsolation() {
        var s = CinematicLookState()
        s.backdrop = .studioBlack
        XCTAssertEqual(s.resolve().backdrop, .world)
        s.isolateSubject = true
        XCTAssertEqual(s.resolve().backdrop, .studioBlack)
        XCTAssertTrue(s.resolve().isActive)
    }
}

final class ColorGradingDirtyKeyPolicyTests: XCTestCase {
    private func key(
        exposure: Double = 0,
        quality: ColorGradingLutQuality = .ultra,
        gamut: Bool = true
    ) -> ColorGradingBuildKey {
        ColorGradingBuildKey(
            toneMapperRawValue: "NEUTRAL", exposureEv: exposure,
            contrast: 1, saturation: 1, temperature: 0, tint: 0,
            shadowsBalance: 0, midtonesBalance: 0,
            highlightsBalance: 0, lutQuality: quality,
            wideColorGamutEnabled: gamut
        )
    }

    func testExactKeyDrivesRebuild() {
        XCTAssertTrue(ColorGradingDirtyKeyPolicy
            .shouldRebuildGrading(applied: nil, next: key()))
        XCTAssertFalse(ColorGradingDirtyKeyPolicy
            .shouldRebuildGrading(applied: key(), next: key()))
        XCTAssertTrue(ColorGradingDirtyKeyPolicy
            .shouldRebuildGrading(applied: key(),
                                  next: key(exposure: 0.1)))
    }

    func testQualityAndGamutAreNotGradingInputs() {
        let applied = key()
        let qualityOnly = key(quality: .high)
        let gamutOnly = key(gamut: false)
        XCTAssertTrue(applied.hasSameGradingInputs(as: qualityOnly))
        XCTAssertTrue(applied.hasSameGradingInputs(as: gamutOnly))
        XCTAssertFalse(ColorGradingDirtyKeyPolicy
            .gradingInputsChanged(applied: applied, next: qualityOnly))
        XCTAssertTrue(ColorGradingDirtyKeyPolicy
            .shouldRebuildGrading(applied: applied, next: qualityOnly))
        XCTAssertTrue(ColorGradingDirtyKeyPolicy
            .gradingInputsChanged(applied: applied,
                                  next: key(exposure: 0.1)))
        XCTAssertTrue(ColorGradingDirtyKeyPolicy
            .gradingInputsChanged(applied: nil, next: applied))
    }

    func testUltraPromotionWaitsForSettleWindow() {
        let resolve = ColorGradingDirtyKeyPolicy
            .resolveInteractiveLutQuality
        // First frame and no recorded change build at ULTRA.
        XCTAssertEqual(resolve(.ultra, false, 1_000, 900,
                               ColorGradingDirtyKeyPolicy
                                   .ultraSettleWindowNanos), .ultra)
        XCTAssertEqual(resolve(.ultra, true, 1_000, nil,
                               ColorGradingDirtyKeyPolicy
                                   .ultraSettleWindowNanos), .ultra)
        // Inside the window an interactive drag caps at HIGH;
        // at/past it, and on a backwards clock, ULTRA promotes.
        XCTAssertEqual(resolve(.ultra, true, 1_000_000_000,
                               900_000_000,
                               ColorGradingDirtyKeyPolicy
                                   .ultraSettleWindowNanos), .high)
        XCTAssertEqual(resolve(.ultra, true, 1_100_000_000,
                               900_000_000,
                               ColorGradingDirtyKeyPolicy
                                   .ultraSettleWindowNanos), .ultra)
        XCTAssertEqual(resolve(.ultra, true, 800_000_000,
                               900_000_000,
                               ColorGradingDirtyKeyPolicy
                                   .ultraSettleWindowNanos), .ultra)
        // MEDIUM/HIGH are never promoted.
        XCTAssertEqual(resolve(.medium, true, 9_000_000_000, 0,
                               ColorGradingDirtyKeyPolicy
                                   .ultraSettleWindowNanos), .medium)
        XCTAssertEqual(resolve(.high, true, 9_000_000_000, 0,
                               ColorGradingDirtyKeyPolicy
                                   .ultraSettleWindowNanos), .high)
    }
}
