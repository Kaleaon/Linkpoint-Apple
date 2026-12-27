// QuickPrefsTests.swift — Mirror cycle 344 (STAGED, not landed)
//
// Pins the Quick-Prefs drawer numbers from the parity spec
// (mirror-quickprefs-parity-spec.md, test vectors V1–V20) against
// the pure Swift in QuickPrefsViews.swift. No session, no bridge,
// no grid — every test here is pure math / table data, so it runs
// in the harness without a login. The wired behaviours (chip taps
// reaching the bridge, sheet mount) are Appetize-verified, not
// unit-tested — same split as cycles 340–343.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class QuickPrefsTests: XCTestCase {
    // MARK: - Hover snap + reset enable (V7, T6)

    func testHoverSnapBelowEpsilonGoesToZero() {
        XCTAssertEqual(QuickPrefsMath.snapHover(0.010), 0, accuracy: 0.0001)
        XCTAssertEqual(QuickPrefsMath.snapHover(-0.010), 0, accuracy: 0.0001)
        XCTAssertEqual(QuickPrefsMath.snapHover(0.0149), 0, accuracy: 0.0001)
    }

    func testHoverSnapBoundaryIsNotBelowEpsilon() {
        // Boundary: |0.015| is NOT < 0.015, so it survives the snap.
        XCTAssertEqual(QuickPrefsMath.snapHover(0.015), 0.015, accuracy: 0.0001)
        XCTAssertEqual(QuickPrefsMath.snapHover(-0.015), -0.015, accuracy: 0.0001)
        XCTAssertEqual(QuickPrefsMath.snapHover(0.020), 0.020, accuracy: 0.0001)
    }

    func testHoverResetEnableBoundary() {
        // Enabled iff |h| > 0.004; disabled at exactly 0.004.
        XCTAssertFalse(QuickPrefsMath.isHoverResetEnabled(0.004))
        XCTAssertFalse(QuickPrefsMath.isHoverResetEnabled(-0.004))
        XCTAssertFalse(QuickPrefsMath.isHoverResetEnabled(0))
        XCTAssertTrue(QuickPrefsMath.isHoverResetEnabled(0.005))
        XCTAssertTrue(QuickPrefsMath.isHoverResetEnabled(-0.005))
        XCTAssertTrue(QuickPrefsMath.isHoverResetEnabled(0.50))
    }

    func testHoverClampConstants() {
        XCTAssertEqual(QuickPrefsMath.hoverMin, -3.0, accuracy: 0.0001)
        XCTAssertEqual(QuickPrefsMath.hoverMax, 3.0, accuracy: 0.0001)
        XCTAssertEqual(QuickPrefsMath.hoverMin, HoverHeightSyncPolicy.hoverMin, accuracy: 0.0001)
        XCTAssertEqual(QuickPrefsMath.hoverMax, HoverHeightSyncPolicy.hoverMax, accuracy: 0.0001)
        XCTAssertEqual(QuickPrefsMath.hoverStepMeters, 0.01, accuracy: 0.0001)
        // The three dead-zones stay distinct (T6) — snap 0.015 is
        // NOT the reset/host epsilon 0.004.
        XCTAssertNotEqual(QuickPrefsMath.hoverSnapEpsilon, QuickPrefsMath.hoverResetEpsilon)
    }

    func testHoverClampedAndNumericInputParsing() {
        XCTAssertEqual(QuickPrefsMath.clampedHover(2.345) ?? 0, 2.345, accuracy: 0.0001)
        XCTAssertEqual(QuickPrefsMath.clampedHover(-2.75) ?? 0, -2.75, accuracy: 0.0001)
        XCTAssertEqual(QuickPrefsMath.clampedHover(5.0) ?? 0, 3.0, accuracy: 0.0001)
        XCTAssertEqual(QuickPrefsMath.clampedHover(-5.0) ?? 0, -3.0, accuracy: 0.0001)
        XCTAssertNil(QuickPrefsMath.clampedHover(.nan))
        XCTAssertNil(QuickPrefsMath.clampedHover(.infinity))

        XCTAssertEqual(QuickPrefsMath.parseHoverInput("-1.235") ?? 0, -1.235, accuracy: 0.0001)
        XCTAssertEqual(QuickPrefsMath.parseHoverInput(" 4.2 ") ?? 0, 3.0, accuracy: 0.0001)
        XCTAssertNil(QuickPrefsMath.parseHoverInput("nan"))
        XCTAssertNil(QuickPrefsMath.parseHoverInput("inf"))
        XCTAssertNil(QuickPrefsMath.parseHoverInput(""))
        XCTAssertEqual(QuickPrefsMath.formatHoverInput(-1.235), "-1.235")
    }

    // MARK: - Hover label format (V8)

    func testHoverLabelFormat() {
        XCTAssertEqual(QuickPrefsMath.hoverLabel(0.25), "Hover Height · +0.25 m")
        XCTAssertEqual(QuickPrefsMath.hoverLabel(-0.10), "Hover Height · -0.10 m")
        XCTAssertEqual(QuickPrefsMath.hoverLabel(0), "Hover Height · +0.00 m")
        XCTAssertEqual(QuickPrefsMath.hoverLabel(0.50), "Hover Height · +0.50 m")
    }

    // MARK: - Draw distance (V17, T5)

    func testDrawDistanceDefaultIs128Not160() {
        XCTAssertEqual(QuickPrefsMath.drawDistanceDefault, 128)
    }

    func testDrawDistanceSliderRangeIsNarrowerThanPersistedClamp() {
        // Drawer 64–256; persisted clamp is 32–512 (T5).
        XCTAssertEqual(QuickPrefsMath.drawDistanceMin, 64)
        XCTAssertEqual(QuickPrefsMath.drawDistanceMax, 256)
    }

    func testDrawDistanceLabelRounds() {
        XCTAssertEqual(QuickPrefsMath.drawDistanceLabel(128.6), "129 m")
        XCTAssertEqual(QuickPrefsMath.drawDistanceLabel(128.0), "128 m")
        XCTAssertEqual(QuickPrefsMath.drawDistanceLabel(64.4), "64 m")
        XCTAssertEqual(QuickPrefsMath.drawDistanceLabel(256.0), "256 m")
    }

    // MARK: - Max complexity quantisation (V18, T17)

    func testComplexityQuantisation() {
        XCTAssertEqual(QuickPrefsMath.quantiseComplexity(122_000), 120_000)
        XCTAssertEqual(QuickPrefsMath.quantiseComplexity(123_000), 125_000)
        // Tie rounds up (roundToInt ties toward +∞).
        XCTAssertEqual(QuickPrefsMath.quantiseComplexity(122_500), 125_000)
        XCTAssertEqual(QuickPrefsMath.quantiseComplexity(20_000), 20_000)
        XCTAssertEqual(QuickPrefsMath.quantiseComplexity(350_000), 350_000)
    }

    func testComplexityLabel() {
        XCTAssertEqual(QuickPrefsMath.complexityLabel(120_000), "120k ARC")
        XCTAssertEqual(QuickPrefsMath.complexityLabel(125_000), "125k ARC")
        XCTAssertEqual(QuickPrefsMath.complexityLabel(20_000), "20k ARC")
        XCTAssertEqual(QuickPrefsMath.complexityLabel(350_000), "350k ARC")
    }

    func testComplexityConstants() {
        XCTAssertEqual(QuickPrefsMath.complexityMin, 20_000)
        XCTAssertEqual(QuickPrefsMath.complexityMax, 350_000)
        XCTAssertEqual(QuickPrefsMath.complexityDefault, 120_000)
        XCTAssertEqual(QuickPrefsMath.complexityStep, 5_000)
    }

    // MARK: - Sky preset table (V14–V16, T11)

    func testSkyRegionIsAClearNotASky() {
        let region = QuickSkyPreset.region
        XCTAssertNil(region.azimuthDegrees)
        XCTAssertNil(region.elevationDegrees)
        XCTAssertNil(region.sunlightRGB)
        XCTAssertNil(region.starBrightness)
    }

    func testSkyMidday() {
        let p = QuickSkyPreset.midday
        XCTAssertEqual(p.azimuthDegrees, 20.0)
        XCTAssertEqual(p.elevationDegrees, 76.0)
        XCTAssertEqual(p.sunlightRGB?.0 ?? -1, 0.95, accuracy: 0.001)
        XCTAssertEqual(p.sunlightRGB?.1 ?? -1, 0.96, accuracy: 0.001)
        XCTAssertEqual(p.sunlightRGB?.2 ?? -1, 1.00, accuracy: 0.001)
        XCTAssertEqual(p.ambientRGB?.0 ?? -1, 0.32, accuracy: 0.001)
        XCTAssertEqual(p.ambientRGB?.1 ?? -1, 0.34, accuracy: 0.001)
        XCTAssertEqual(p.ambientRGB?.2 ?? -1, 0.38, accuracy: 0.001)
        XCTAssertEqual(p.blueHorizonRGB?.0 ?? -1, 0.45, accuracy: 0.001)
        XCTAssertEqual(p.blueHorizonRGB?.1 ?? -1, 0.56, accuracy: 0.001)
        XCTAssertEqual(p.blueHorizonRGB?.2 ?? -1, 0.78, accuracy: 0.001)
        XCTAssertEqual(p.blueDensityRGB?.0 ?? -1, 0.22, accuracy: 0.001)
        XCTAssertEqual(p.blueDensityRGB?.1 ?? -1, 0.48, accuracy: 0.001)
        XCTAssertEqual(p.blueDensityRGB?.2 ?? -1, 0.84, accuracy: 0.001)
        XCTAssertEqual(p.hazeHorizon, 0.14)
        XCTAssertEqual(p.starBrightness, 0.0)
        // Moon quaternion rule: azimuth + 180°, elevation negated.
        XCTAssertEqual(p.moonAzimuthDegrees, 200.0)
        XCTAssertEqual(p.moonElevationDegrees, -76.0)
    }

    func testSkySunset() {
        let p = QuickSkyPreset.sunset
        XCTAssertEqual(p.azimuthDegrees, 265.0)
        XCTAssertEqual(p.elevationDegrees, 6.0)
        XCTAssertEqual(p.sunlightRGB?.0 ?? -1, 0.98, accuracy: 0.001)
        XCTAssertEqual(p.sunlightRGB?.1 ?? -1, 0.44, accuracy: 0.001)
        XCTAssertEqual(p.sunlightRGB?.2 ?? -1, 0.24, accuracy: 0.001)
        XCTAssertEqual(p.ambientRGB?.0 ?? -1, 0.22, accuracy: 0.001)
        XCTAssertEqual(p.ambientRGB?.1 ?? -1, 0.16, accuracy: 0.001)
        XCTAssertEqual(p.ambientRGB?.2 ?? -1, 0.22, accuracy: 0.001)
        XCTAssertEqual(p.blueHorizonRGB?.0 ?? -1, 0.84, accuracy: 0.001)
        XCTAssertEqual(p.blueHorizonRGB?.1 ?? -1, 0.34, accuracy: 0.001)
        XCTAssertEqual(p.blueHorizonRGB?.2 ?? -1, 0.28, accuracy: 0.001)
        XCTAssertEqual(p.blueDensityRGB?.0 ?? -1, 0.22, accuracy: 0.001)
        XCTAssertEqual(p.blueDensityRGB?.1 ?? -1, 0.24, accuracy: 0.001)
        XCTAssertEqual(p.blueDensityRGB?.2 ?? -1, 0.48, accuracy: 0.001)
        XCTAssertEqual(p.hazeHorizon, 0.46)
        XCTAssertEqual(p.starBrightness, 120.0)
    }

    func testSkyMidnight() {
        let p = QuickSkyPreset.midnight
        XCTAssertEqual(p.azimuthDegrees, 180.0)
        XCTAssertEqual(p.elevationDegrees, -28.0)
        XCTAssertEqual(p.sunlightRGB?.0 ?? -1, 0.08, accuracy: 0.001)
        XCTAssertEqual(p.sunlightRGB?.1 ?? -1, 0.10, accuracy: 0.001)
        XCTAssertEqual(p.sunlightRGB?.2 ?? -1, 0.16, accuracy: 0.001)
        // Midnight sunlight and ambient are identical.
        XCTAssertEqual(p.ambientRGB?.0 ?? -1, 0.08, accuracy: 0.001)
        XCTAssertEqual(p.ambientRGB?.1 ?? -1, 0.10, accuracy: 0.001)
        XCTAssertEqual(p.ambientRGB?.2 ?? -1, 0.16, accuracy: 0.001)
        XCTAssertEqual(p.blueHorizonRGB?.0 ?? -1, 0.06, accuracy: 0.001)
        XCTAssertEqual(p.blueHorizonRGB?.1 ?? -1, 0.09, accuracy: 0.001)
        XCTAssertEqual(p.blueHorizonRGB?.2 ?? -1, 0.18, accuracy: 0.001)
        XCTAssertEqual(p.blueDensityRGB?.0 ?? -1, 0.04, accuracy: 0.001)
        XCTAssertEqual(p.blueDensityRGB?.1 ?? -1, 0.07, accuracy: 0.001)
        XCTAssertEqual(p.blueDensityRGB?.2 ?? -1, 0.16, accuracy: 0.001)
        XCTAssertEqual(p.hazeHorizon, 0.20)
        XCTAssertEqual(p.starBrightness, 500.0)
    }

    func testSkyPortrait() {
        let p = QuickSkyPreset.portrait
        XCTAssertEqual(p.azimuthDegrees, 42.0)
        XCTAssertEqual(p.elevationDegrees, 52.0)
        XCTAssertEqual(p.sunlightRGB?.0 ?? -1, 0.92, accuracy: 0.001)
        XCTAssertEqual(p.sunlightRGB?.1 ?? -1, 0.91, accuracy: 0.001)
        XCTAssertEqual(p.sunlightRGB?.2 ?? -1, 0.90, accuracy: 0.001)
        XCTAssertEqual(p.ambientRGB?.0 ?? -1, 0.56, accuracy: 0.001)
        XCTAssertEqual(p.ambientRGB?.1 ?? -1, 0.56, accuracy: 0.001)
        XCTAssertEqual(p.ambientRGB?.2 ?? -1, 0.58, accuracy: 0.001)
        XCTAssertEqual(p.hazeHorizon, 0.12)
        XCTAssertEqual(p.starBrightness, 0.0)
    }

    // MARK: - Camera presets (V9–V13: labels, tags, iOS mapping)

    func testCameraPresetLabelsAndTags() {
        XCTAssertEqual(QuickCameraPreset.rear.label, "Rear")
        XCTAssertEqual(QuickCameraPreset.front.label, "Front")
        XCTAssertEqual(QuickCameraPreset.side.label, "Side")
        XCTAssertEqual(QuickCameraPreset.overhead.label, "Overhead")
        XCTAssertEqual(QuickCameraPreset.mouselook.label, "Mouselook")
        XCTAssertEqual(QuickCameraPreset.rear.testTag, "quick_prefs_cam_rear")
        XCTAssertEqual(QuickCameraPreset.front.testTag, "quick_prefs_cam_front")
        XCTAssertEqual(QuickCameraPreset.side.testTag, "quick_prefs_cam_side")
        XCTAssertEqual(QuickCameraPreset.overhead.testTag, "quick_prefs_cam_overhead")
        XCTAssertEqual(QuickCameraPreset.mouselook.testTag, "quick_prefs_cam_mouselook")
    }

    func testCameraPresetIosMapping() {
        // Rear/Front/Side map to the existing built-in preset names.
        XCTAssertEqual(QuickCameraPreset.rear.iosPresetName, "Rear View")
        XCTAssertEqual(QuickCameraPreset.front.iosPresetName, "Front View")
        XCTAssertEqual(QuickCameraPreset.side.iosPresetName, "Side View")
        // Overhead has no iOS built-in preset; Mouselook has no
        // bridge mode setter — both record the highlight only.
        XCTAssertNil(QuickCameraPreset.overhead.iosPresetName)
        XCTAssertNil(QuickCameraPreset.mouselook.iosPresetName)
    }

    func testCameraPresetAndroidRigReferenceNumbers() {
        // The Android rig numbers carried as reference (spec §3.5).
        // Reset (7.5 / 0.32) is NOT Rear (6.5 / 0.28) — T2.
        let rear = QuickCameraPreset.rear.androidRig
        XCTAssertEqual(rear?.pitch ?? -1, 0.28, accuracy: 0.001)
        XCTAssertEqual(rear?.distance ?? -1, 6.5, accuracy: 0.001)
        let front = QuickCameraPreset.front.androidRig
        XCTAssertEqual(front?.pitch ?? -1, 0.14, accuracy: 0.001)
        XCTAssertEqual(front?.distance ?? -1, 3.8, accuracy: 0.001)
        let side = QuickCameraPreset.side.androidRig
        XCTAssertEqual(side?.pitch ?? -1, 0.18, accuracy: 0.001)
        XCTAssertEqual(side?.distance ?? -1, 4.6, accuracy: 0.001)
        let overhead = QuickCameraPreset.overhead.androidRig
        XCTAssertEqual(overhead?.pitch ?? -1, 1.15, accuracy: 0.001)
        XCTAssertEqual(overhead?.distance ?? -1, 12.0, accuracy: 0.001)
        XCTAssertNil(QuickCameraPreset.mouselook.androidRig)
    }

    // MARK: - Sky preset labels + tags (V14–V16)

    func testSkyPresetLabelsAndTags() {
        XCTAssertEqual(QuickSkyPreset.region.label, "Region")
        XCTAssertEqual(QuickSkyPreset.midday.label, "Midday")
        XCTAssertEqual(QuickSkyPreset.portrait.label, "Portrait")
        XCTAssertEqual(QuickSkyPreset.sunset.label, "Sunset")
        XCTAssertEqual(QuickSkyPreset.midnight.label, "Midnight")
        XCTAssertEqual(QuickSkyPreset.region.testTag, "quick_prefs_sky_region")
        XCTAssertEqual(QuickSkyPreset.midday.testTag, "quick_prefs_sky_midday")
        XCTAssertEqual(QuickSkyPreset.portrait.testTag, "quick_prefs_sky_portrait")
        XCTAssertEqual(QuickSkyPreset.sunset.testTag, "quick_prefs_sky_sunset")
        XCTAssertEqual(QuickSkyPreset.midnight.testTag, "quick_prefs_sky_midnight")
        XCTAssertEqual(QuickSkyPreset.allCases.count, 5)
        XCTAssertEqual(QuickCameraPreset.allCases.count, 5)
    }
}

final class QuickSkyPresetLocalizedLabelTests: XCTestCase {
    func testEnglishLabelsUnchanged() {
        XCTAssertEqual(QuickSkyPreset.region.label, "Region")
        XCTAssertEqual(
            QuickSkyPreset.portrait.label, "Portrait"
        )
        XCTAssertEqual(
            QuickSkyPreset.allCases.map(\.label),
            ["Region", "Midday", "Portrait", "Sunset",
             "Midnight"]
        )
    }

    func testLocalizedLabelUsesResolvedValue() {
        let label = QuickSkyPreset.sunset
            .localizedLabel { _ in "Coucher de soleil" }
        XCTAssertEqual(label, "Coucher de soleil")
    }

    func testDegradedValuesFallBackToEnglish() {
        for bad in ["", "  ",
                    "world_quick_prefs_sky_preset_midday",
                    "Midday %1$@"] {
            XCTAssertEqual(
                QuickSkyPreset.midday
                    .localizedLabel { _ in bad },
                "Midday"
            )
        }
    }

    func testTypedKeysMatchAndroidCatalogKeys() {
        XCTAssertEqual(
            L10n.World.quickPrefsSkyPresetRegion.rawValue,
            "world_quick_prefs_sky_preset_region"
        )
        XCTAssertEqual(
            L10n.World.quickPrefsSkyPresetGoldenHour
                .rawValue,
            "world_quick_prefs_sky_preset_golden_hour"
        )
        XCTAssertEqual(
            QuickSkyPreset.midnight.labelKey.rawValue,
            "world_quick_prefs_sky_preset_midnight"
        )
    }
}

final class QuickSkyPresetSunriseKeyTests: XCTestCase {
    func testSunriseCatalogKeyIsTyped() {
        // Android 03b0573e added the sunrise routine chip;
        // iOS QuickSkyPreset has Portrait instead of a
        // Sunrise case, so the key is seam-ready only.
        XCTAssertEqual(
            L10n.World.quickPrefsSkyPresetSunrise.rawValue,
            "world_quick_prefs_sky_preset_sunrise"
        )
        XCTAssertEqual(
            L10n.Shell.Automation.customRoutineDefaultName
                .rawValue,
            "automation_custom_routine_default_name"
        )
    }
}

final class PrivacyShieldToggle1786Tests: XCTestCase {
    func testCheckedAndEnabledMirrorAndroid() {
        typealias Labels = PrivacyShieldToggleLabels
        let off = PrivacyShieldState()
        XCTAssertFalse(Labels.isChecked(off))
        XCTAssertTrue(Labels.isEnabled(off))
        let manual = PrivacyShieldState(manualEnabled: true)
        XCTAssertTrue(Labels.isChecked(manual))
        XCTAssertTrue(Labels.isEnabled(manual))
        let recording = PrivacyShieldState(
            screenRecordingActive: true
        )
        XCTAssertTrue(Labels.isChecked(recording))
        XCTAssertFalse(Labels.isEnabled(recording))
    }

    func testSummarySelectionAndDegradation() {
        typealias Labels = PrivacyShieldToggleLabels
        XCTAssertEqual(
            Labels.summary(PrivacyShieldState()) { _ in "" },
            Labels.englishSummary
        )
        XCTAssertEqual(
            Labels.summary(
                PrivacyShieldState(
                    screenRecordingActive: true
                )
            ) { $0.rawValue },
            Labels.englishRecordingSummary
        )
        XCTAssertEqual(
            Labels.summary(PrivacyShieldState()) {
                _ in "  Localized summary  "
            },
            "Localized summary"
        )
        XCTAssertEqual(
            Labels.titleKey.rawValue,
            "world_quick_prefs_privacy_shield_title"
        )
    }
}

final class PrivacyShieldBanner1787Tests: XCTestCase {
    func testHeaderTapOutcomeTable() {
        typealias Policy = PrivacyShieldNoticePolicy
        XCTAssertEqual(
            Policy.headerTapOutcome(PrivacyShieldState()),
            .noOp
        )
        XCTAssertEqual(
            Policy.headerTapOutcome(
                PrivacyShieldState(manualEnabled: true)
            ),
            .disabledManual
        )
        XCTAssertEqual(
            Policy.headerTapOutcome(
                PrivacyShieldState(
                    screenRecordingActive: true
                )
            ),
            .showRecordingLockedNotice
        )
        XCTAssertEqual(
            Policy.headerTapOutcome(
                PrivacyShieldState(
                    manualEnabled: true,
                    screenRecordingActive: true
                )
            ),
            .showRecordingLockedNotice
        )
    }

    func testScreenshotNoticeTransitions() {
        typealias Policy = PrivacyShieldNoticePolicy
        let noticed = Policy.afterScreenshot(
            PrivacyShieldState()
        )
        XCTAssertTrue(noticed.screenshotNoticeVisible)
        XCTAssertTrue(
            Policy.shouldShowScreenshotBanner(noticed)
        )
        // No notice while active; enable/recording clear.
        XCTAssertFalse(
            Policy.afterScreenshot(
                PrivacyShieldState(manualEnabled: true)
            )
            .screenshotNoticeVisible
        )
        XCTAssertFalse(
            Policy.afterManualEnabled(
                noticed, enabled: true
            )
            .screenshotNoticeVisible
        )
        XCTAssertTrue(
            Policy.afterManualEnabled(
                noticed, enabled: false
            )
            .screenshotNoticeVisible
        )
        XCTAssertFalse(
            Policy.afterRecordingChanged(
                noticed, recording: true
            )
            .screenshotNoticeVisible
        )
        XCTAssertFalse(
            Policy.afterDismiss(noticed)
                .screenshotNoticeVisible
        )
        // Visible but active never shows (Root.kt gate).
        XCTAssertFalse(
            Policy.shouldShowScreenshotBanner(
                PrivacyShieldState(
                    manualEnabled: true,
                    screenshotNoticeVisible: true
                )
            )
        )
    }

    func testPillLabelSelectionAndDegradation() {
        typealias Labels = PrivacyShieldBannerLabels
        XCTAssertEqual(
            Labels.pillStateDescription(
                PrivacyShieldState()
            ) { _ in "" },
            Labels.englishStateActive
        )
        XCTAssertEqual(
            Labels.pillStateDescription(
                PrivacyShieldState(
                    screenRecordingActive: true
                )
            ) { $0.rawValue },
            Labels.englishStateRecording
        )
        XCTAssertEqual(
            Labels.pillActionLabel(
                PrivacyShieldState(manualEnabled: true)
            ) { _ in "  Localized action  " },
            "Localized action"
        )
        XCTAssertEqual(
            Labels.pillActionLabel(
                PrivacyShieldState(
                    screenRecordingActive: true
                )
            ) { _ in "" },
            Labels.englishRecordingAction
        )
    }
}

final class PrivacyShieldEffective1788Tests: XCTestCase {
    func testHoverAndNameplateGates() {
        let off = PrivacyShieldState()
        let manual = PrivacyShieldState(manualEnabled: true)
        let recording = PrivacyShieldState(
            screenRecordingActive: true
        )
        XCTAssertTrue(off.effectiveShowHoverText(
            savedShowHoverText: true
        ))
        XCTAssertFalse(off.effectiveShowHoverText(
            savedShowHoverText: false
        ))
        XCTAssertFalse(manual.effectiveShowHoverText(
            savedShowHoverText: true
        ))
        XCTAssertFalse(recording.effectiveShowHoverText(
            savedShowHoverText: true
        ))
        XCTAssertTrue(off.effectiveShowAvatarNameplates(
            savedShowAvatarNameplates: true,
            rlvaAllowsNames: true
        ))
        XCTAssertFalse(off.effectiveShowAvatarNameplates(
            savedShowAvatarNameplates: true,
            rlvaAllowsNames: false
        ))
        XCTAssertFalse(manual.effectiveShowAvatarNameplates(
            savedShowAvatarNameplates: true,
            rlvaAllowsNames: true
        ))
    }

    func testBubbleAndLocationGates() {
        let off = PrivacyShieldState()
        let manual = PrivacyShieldState(manualEnabled: true)
        XCTAssertTrue(off.effectiveShowChatBubbles(
            savedShowChatBubbles: true,
            rlvaCanReceiveChat: true
        ))
        XCTAssertFalse(off.effectiveShowChatBubbles(
            savedShowChatBubbles: true,
            rlvaCanReceiveChat: false
        ))
        XCTAssertFalse(manual.effectiveShowChatBubbles(
            savedShowChatBubbles: true,
            rlvaCanReceiveChat: true
        ))
        XCTAssertFalse(off.effectiveHideLocation(
            rlvaHidesLocation: false
        ))
        XCTAssertTrue(off.effectiveHideLocation(
            rlvaHidesLocation: true
        ))
        XCTAssertTrue(manual.effectiveHideLocation(
            rlvaHidesLocation: false
        ))
    }

    func testBillboardEffectiveCopyKeepsSaved() {
        var saved = WorldBillboardLabelSettings.defaultSettings
        saved.nameTagMode = .all
        saved.showHoverText = true
        let shielded = saved.effective(privacyShieldActive: true)
        XCTAssertEqual(shielded.nameTagMode, .off)
        XCTAssertFalse(shielded.showHoverText)
        XCTAssertFalse(shielded.isAnyLabelEnabled)
        XCTAssertEqual(saved.nameTagMode, .all)
        XCTAssertTrue(saved.showHoverText)
        XCTAssertEqual(
            saved.effective(privacyShieldActive: false), saved
        )
    }
}

final class AlwaysShowFriends1801Tests: XCTestCase {
    typealias Labels = AlwaysShowFriendsLabels

    func testDefaultsKeyAndDefaultOff() {
        XCTAssertEqual(Labels.defaultsKey, "always_show_friends")
        XCTAssertFalse(Labels.defaultEnabled)
        XCTAssertEqual(
            Labels.titleKey.rawValue,
            "world_quick_prefs_always_show_friends_title"
        )
    }

    func testSummaryBranchesAndArcLabel() {
        XCTAssertEqual(Labels.arcLabel(maxArc: 80_000), "80k")
        XCTAssertEqual(Labels.arcLabel(maxArc: 80_499), "80k")
        XCTAssertEqual(Labels.arcLabel(maxArc: 80_500), "81k")
        XCTAssertEqual(
            Labels.summary(maxArc: 80_000) { _ in "" },
            "Render friends in full detail even above "
                + "the 80k ARC limit"
        )
        XCTAssertEqual(
            Labels.summary(maxArc: 0) { _ in "" },
            Labels.englishSummaryUnlimited
        )
        XCTAssertEqual(
            Labels.summary(maxArc: -1) { _ in "" },
            Labels.englishSummaryUnlimited
        )
    }

    func testDegradationAndLocalizedTemplate() {
        XCTAssertEqual(
            Labels.summary(maxArc: 50_000) { key in
                key.rawValue
            },
            "Render friends in full detail even above "
                + "the 50k ARC limit"
        )
        XCTAssertEqual(
            Labels.summary(maxArc: 50_000) { _ in
                "Freunde ueber %@"
            },
            "Freunde ueber 50k"
        )
        // Template without the placeholder falls back.
        XCTAssertEqual(
            Labels.summary(maxArc: 50_000) { _ in
                "No placeholder"
            },
            "Render friends in full detail even above "
                + "the 50k ARC limit"
        )
    }
}

final class QuickPrefsLocaleFormatter2035Tests: XCTestCase {
    private let us = Locale(identifier: "en_US")
    private let de = Locale(identifier: "de_DE")

    func testMultiplierUsesSuppliedLocale() {
        // Android sliderFormattersUseSuppliedLocale vectors.
        XCTAssertEqual(QuickPrefsMath.multiplierLabel(1.5, locale: us), "1.50x")
        XCTAssertEqual(QuickPrefsMath.multiplierLabel(1.5, locale: de), "1,50x")
        XCTAssertEqual(
            QuickPrefsMath.multiplierRangeLabel(0.5, 4.0, locale: us),
            "0.5\u{2013}4.0x")
        XCTAssertEqual(
            QuickPrefsMath.multiplierRangeLabel(0.5, 4.0, locale: de),
            "0,5\u{2013}4,0x")
        XCTAssertEqual(QuickPrefsMath.multiplierLabel(.nan, locale: us), "0.00x")
    }

    func testGroupedIntegerUsesSuppliedLocale() {
        XCTAssertEqual(QuickPrefsMath.groupedInteger(2_000, locale: us), "2,000")
        XCTAssertEqual(QuickPrefsMath.groupedInteger(2_000, locale: de), "2.000")
        XCTAssertEqual(QuickPrefsMath.groupedInteger(128, locale: de), "128")
    }

    func testDrawAndComplexityLabelsUseSuppliedLocale() {
        XCTAssertEqual(QuickPrefsMath.drawDistanceLabel(128, locale: us), "128 m")
        XCTAssertEqual(
            QuickPrefsMath.drawDistanceRangeLabel(64, 256, locale: de),
            "64\u{2013}256 m")
        XCTAssertEqual(
            QuickPrefsMath.complexityLabel(120_000, locale: us), "120k ARC")
        XCTAssertEqual(
            QuickPrefsMath.complexityRangeLabel(20_000, 350_000, locale: us),
            "20k\u{2013}350k ARC")
    }

    func testPercentLabelGroupsAndSanitises() {
        XCTAssertEqual(QuickPrefsMath.percentLabel(0.72, locale: us), "72%")
        XCTAssertEqual(QuickPrefsMath.percentLabel(12.5, locale: us), "1,250%")
        XCTAssertEqual(QuickPrefsMath.percentLabel(12.5, locale: de), "1.250%")
        XCTAssertEqual(QuickPrefsMath.percentLabel(.infinity, locale: us), "0%")
    }
}
