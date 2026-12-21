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

    func testDofFocusModeDefaultsAndResolution() {
        let defaultLook = CinematicLookState().resolve()
        XCTAssertEqual(defaultLook.dofFocusMode, .auto)
        XCTAssertEqual(DofFocusMode.allCases.map(\.label), ["Auto", "Locked", "Manual"])

        var lockedState = CinematicLookState()
        lockedState.dofFocusMode = .locked
        lockedState.focusDistanceMeters = 7.5
        XCTAssertEqual(lockedState.resolve().dofFocusMode, .locked)

        var manualState = CinematicLookState()
        manualState.dofFocusMode = .manual
        manualState.focusDistanceMeters = 12.0
        XCTAssertEqual(manualState.resolve().dofFocusMode, .manual)
    }

    func testComputeAutoFocusDistanceClampingAndFallback() {
        // Standard 3-4-5 triangle -> 5.0 m
        let normal = CinematicLookState.computeAutoFocusDistanceMeters(
            eyeX: 0, eyeY: 0, eyeZ: 0,
            centerX: 3, centerY: 4, centerZ: 0
        )
        XCTAssertEqual(normal, 5.0, accuracy: 1e-6)

        // Too close -> clamped to 0.5 m
        let near = CinematicLookState.computeAutoFocusDistanceMeters(
            eyeX: 0, eyeY: 0, eyeZ: 0,
            centerX: 0.1, centerY: 0, centerZ: 0
        )
        XCTAssertEqual(near, 0.5, accuracy: 1e-6)

        // Too far -> clamped to 120.0 m
        let far = CinematicLookState.computeAutoFocusDistanceMeters(
            eyeX: 0, eyeY: 0, eyeZ: 0,
            centerX: 250, centerY: 0, centerZ: 0
        )
        XCTAssertEqual(far, 120.0, accuracy: 1e-6)

        // Coincident eye and center -> fallback
        let coincident = CinematicLookState.computeAutoFocusDistanceMeters(
            eyeX: 10, eyeY: 10, eyeZ: 10,
            centerX: 10, centerY: 10, centerZ: 10,
            fallbackMeters: 6.25
        )
        XCTAssertEqual(coincident, 6.25, accuracy: 1e-6)

        // Non-finite input -> fallback
        let nonFinite = CinematicLookState.computeAutoFocusDistanceMeters(
            eyeX: .nan, eyeY: 0, eyeZ: 0,
            centerX: 5, centerY: 0, centerZ: 0,
            fallbackMeters: 8.0
        )
        XCTAssertEqual(nonFinite, 8.0, accuracy: 1e-6)
    }

    func testResolveLiveFocusDistanceRespectsFocusMode() {
        var state = CinematicLookState()
        state.depthOfFieldEnabled = true
        state.focusDistanceMeters = 9.0

        // Auto tracks camera target distance
        state.dofFocusMode = .auto
        XCTAssertEqual(
            CinematicLookState.resolveLiveFocusDistanceMeters(
                look: state.resolve(),
                cameraTargetDistanceMeters: 14.5
            ),
            14.5,
            accuracy: 1e-6
        )

        // Auto falls back to stored focus distance when target is nil/NaN
        XCTAssertEqual(
            CinematicLookState.resolveLiveFocusDistanceMeters(
                look: state.resolve(),
                cameraTargetDistanceMeters: nil
            ),
            9.0,
            accuracy: 1e-6
        )

        // Locked holds focusDistanceMeters regardless of camera target movement
        state.dofFocusMode = .locked
        XCTAssertEqual(
            CinematicLookState.resolveLiveFocusDistanceMeters(
                look: state.resolve(),
                cameraTargetDistanceMeters: 25.0
            ),
            9.0,
            accuracy: 1e-6
        )

        // Manual holds focusDistanceMeters regardless of camera target movement
        state.dofFocusMode = .manual
        XCTAssertEqual(
            CinematicLookState.resolveLiveFocusDistanceMeters(
                look: state.resolve(),
                cameraTargetDistanceMeters: 2.0
            ),
            9.0,
            accuracy: 1e-6
        )
    }

    func testShouldUpdateLiveFocusDistanceThreshold() {
        // First update always fires
        XCTAssertTrue(
            CinematicLookState.shouldUpdateLiveFocusDistance(
                appliedMeters: nil,
                targetMeters: 4.0
            )
        )
        // Within threshold (0.01 m) -> no update
        XCTAssertFalse(
            CinematicLookState.shouldUpdateLiveFocusDistance(
                appliedMeters: 4.0,
                targetMeters: 4.005
            )
        )
        // Beyond threshold -> update
        XCTAssertTrue(
            CinematicLookState.shouldUpdateLiveFocusDistance(
                appliedMeters: 4.0,
                targetMeters: 4.02
            )
        )
        // Non-finite target -> no update
        XCTAssertFalse(
            CinematicLookState.shouldUpdateLiveFocusDistance(
                appliedMeters: 4.0,
                targetMeters: .nan
            )
        )
    }

    func testShouldPublishLiveFocusReadoutThrottling() {
        // First publish always fires
        XCTAssertTrue(
            CinematicLookState.shouldPublishLiveFocusReadout(
                publishedMeters: nil,
                targetMeters: 4.0,
                lastPublishNanos: 0,
                nowNanos: 1_000_000
            )
        )
        // Small delta below minDelta -> throttled even after interval
        XCTAssertFalse(
            CinematicLookState.shouldPublishLiveFocusReadout(
                publishedMeters: 4.0,
                targetMeters: 4.02,
                lastPublishNanos: 0,
                nowNanos: 500_000_000
            )
        )
        // Large delta inside minInterval -> throttled
        XCTAssertFalse(
            CinematicLookState.shouldPublishLiveFocusReadout(
                publishedMeters: 4.0,
                targetMeters: 5.0,
                lastPublishNanos: 1_000_000_000,
                nowNanos: 1_050_000_000
            )
        )
        // Large delta at/past minInterval -> published
        XCTAssertTrue(
            CinematicLookState.shouldPublishLiveFocusReadout(
                publishedMeters: 4.0,
                targetMeters: 5.0,
                lastPublishNanos: 1_000_000_000,
                nowNanos: 1_100_000_000
            )
        )
    }

    func testThermalPolicyStillDisablesDofWhenThermalHeadroomCapsIt() {
        var state = CinematicLookState()
        state.depthOfFieldEnabled = true
        state.dofFocusMode = .auto
        let resolved = state.resolve()

        let nominal = resolved.applyingThermalPolicy(tier: .nominal, batterySaverEnabled: false)
        XCTAssertTrue(nominal.effectiveDepthOfFieldEnabled)
        XCTAssertFalse(nominal.depthOfFieldThermalCapped)

        let severe = resolved.applyingThermalPolicy(tier: .severe, batterySaverEnabled: false)
        XCTAssertFalse(severe.effectiveDepthOfFieldEnabled)
        XCTAssertTrue(severe.depthOfFieldThermalCapped)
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
