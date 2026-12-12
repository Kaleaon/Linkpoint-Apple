#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 417 (STAGED) — XCTest mirror of the Android
// 087c87c7 CinematicLook contract. Runs at first Xcode build;
// Apple proof pending (no Xcode in the staging sandbox).
import XCTest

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
