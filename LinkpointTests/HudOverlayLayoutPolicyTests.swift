#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import XCTest

final class HudOverlayLayoutPolicyTests: XCTestCase {
    func testNormalizationClampsAndHardensNonFinite() {
        let raw = HudOverlayLayoutSettings(
            globalScale: 9.9, horizontalPadding: -0.5,
            topPadding: .nan, bottomPadding: 0.99
        ).normalized
        XCTAssertEqual(raw.globalScale, 1.75, accuracy: 1e-9)
        XCTAssertEqual(raw.horizontalPadding, 0, accuracy: 1e-9)
        XCTAssertEqual(raw.topPadding, 0, accuracy: 1e-9)
        XCTAssertEqual(raw.bottomPadding, 0.30, accuracy: 1e-9)
        let infinite = HudOverlayLayoutSettings(
            globalScale: .infinity, horizontalPadding: .infinity,
            topPadding: 0, bottomPadding: 0
        ).normalized
        XCTAssertEqual(infinite.globalScale, 1, accuracy: 1e-9)
        XCTAssertEqual(infinite.horizontalPadding, 0, accuracy: 1e-9)
        // isDefault describes the effective (normalized)
        // layout: negative padding clamps to zero.
        XCTAssertTrue(HudOverlayLayoutSettings(
            globalScale: 1, horizontalPadding: -0.2,
            topPadding: 0, bottomPadding: 0
        ).isDefault)
        XCTAssertTrue(HudOverlayLayoutSettings.default.isDefault)
    }

    func testPresetsExactAndMatching() {
        XCTAssertEqual(
            HudOverlayLayoutSettings.default.matchingPreset(), HudOverlayPaddingPreset.none
        )
        let comfortable = HudOverlayLayoutSettings(
            globalScale: 1.25, horizontalPadding: 0,
            topPadding: 0, bottomPadding: 0
        )
        .withPreset(.comfortable)
        XCTAssertEqual(comfortable.globalScale, 1.25, accuracy: 1e-9)
        XCTAssertEqual(comfortable.horizontalPadding, 0.08, accuracy: 1e-9)
        XCTAssertEqual(comfortable.topPadding, 0.12, accuracy: 1e-9)
        XCTAssertEqual(comfortable.bottomPadding, 0.16, accuracy: 1e-9)
        XCTAssertEqual(comfortable.matchingPreset(), .comfortable)
        XCTAssertFalse(comfortable.isDefault)
        XCTAssertGreaterThan(
            comfortable.overlayExtraHorizontalInsetPoints, 0
        )
        var custom = comfortable
        custom.topPadding = 0.26
        XCTAssertNil(custom.matchingPreset())
        XCTAssertEqual(HudOverlayPaddingPreset.safeInset.horizontalPadding,
                       0.14, accuracy: 1e-9)
        XCTAssertEqual(HudOverlayPaddingPreset.safeInset.topPadding,
                       0.18, accuracy: 1e-9)
        XCTAssertEqual(HudOverlayPaddingPreset.safeInset.bottomPadding,
                       0.22, accuracy: 1e-9)
        XCTAssertEqual(HudOverlayPaddingPreset.compact.bottomPadding,
                       0.08, accuracy: 1e-9)
        XCTAssertEqual(HudOverlayPaddingPreset.fromKey(" SAFE_INSET "),
                       .safeInset)
        XCTAssertNil(HudOverlayPaddingPreset.fromKey("wide"))
        XCTAssertNil(HudOverlayPaddingPreset.fromKey(nil))
    }

    func testPercentsInsetsAndSnapping() {
        let settings = HudOverlayLayoutSettings(
            globalScale: 1.35, horizontalPadding: 0.30,
            topPadding: 0.125, bottomPadding: 0
        )
        XCTAssertEqual(settings.globalScalePercent, 135)
        XCTAssertEqual(settings.horizontalPaddingPercent, 30)
        XCTAssertEqual(settings.overlayExtraHorizontalInsetPoints, 24)
        XCTAssertEqual(settings.overlayExtraTopInsetPoints, 10)
        XCTAssertEqual(
            HudOverlayLayoutSettings.snappedScale(1.13), 1.15,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            HudOverlayLayoutSettings.snappedScale(9), 1.75,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            HudOverlayLayoutSettings.snappedPadding(0.051), 0.06,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            HudOverlayLayoutSettings.snappedPadding(.nan), 0,
            accuracy: 1e-9
        )
        XCTAssertEqual(HudOverlayLayoutSettings.scaleSliderSteps, 24)
        XCTAssertEqual(HudOverlayLayoutSettings.paddingSliderSteps, 14)
    }

    func testCockpitInsetsAddToSafeAreaNeverReplace() {
        let settings = HudOverlayLayoutSettings.default
            .withPreset(.comfortable)
        let insets = HudOverlayLayoutPolicy.cockpitInsets(
            settings: settings, safeAreaLeading: 47,
            safeAreaTrailing: 47, safeAreaTop: 59,
            safeAreaBottom: 34
        )
        // 0.08*80=6.4 -> 6; 0.12*80=9.6 -> 10; 0.16*80=12.8 -> 13.
        XCTAssertEqual(insets.leading, 53, accuracy: 1e-9)
        XCTAssertEqual(insets.trailing, 53, accuracy: 1e-9)
        XCTAssertEqual(insets.top, 69, accuracy: 1e-9)
        XCTAssertEqual(insets.bottom, 47, accuracy: 1e-9)
        let zero = HudOverlayLayoutPolicy.cockpitInsets(
            settings: .default, safeAreaLeading: .nan,
            safeAreaTrailing: -5, safeAreaTop: 20,
            safeAreaBottom: 0
        )
        XCTAssertEqual(zero.leading, 0, accuracy: 1e-9)
        XCTAssertEqual(zero.trailing, 0, accuracy: 1e-9)
        XCTAssertEqual(zero.top, 20, accuracy: 1e-9)
    }

    func testZeroPaddingAnchorMatchesLegacyExactly() {
        // Top-left anchor (0.5, 0.5), aspect 1.6.
        let anchor = HudOverlayLayoutPolicy.anchorViewPosition(
            anchorY: 0.5, anchorZ: 0.5, aspect: 1.6
        )
        XCTAssertEqual(anchor.viewX, -0.8, accuracy: 1e-9)
        XCTAssertEqual(anchor.viewY, 0.5, accuracy: 1e-9)
    }

    func testPaddingMovesEdgeAnchorsInwardOnly() {
        let settings = HudOverlayLayoutSettings(
            globalScale: 1, horizontalPadding: 0.10,
            topPadding: 0.15, bottomPadding: 0
        )
        let topLeft = HudOverlayLayoutPolicy.anchorViewPosition(
            anchorY: 0.5, anchorZ: 0.5, aspect: 2, settings: settings
        )
        XCTAssertEqual(topLeft.viewX, -0.6, accuracy: 1e-9)
        XCTAssertEqual(topLeft.viewY, 0.20, accuracy: 1e-9)
        let bottomRight = HudOverlayLayoutPolicy.anchorViewPosition(
            anchorY: -0.5, anchorZ: -0.5, aspect: 2, settings: settings
        )
        XCTAssertEqual(bottomRight.viewX, 0.6, accuracy: 1e-9)
        XCTAssertEqual(bottomRight.viewY, -0.5, accuracy: 1e-9)
        let centre = HudOverlayLayoutPolicy.anchorViewPosition(
            anchorY: 0, anchorZ: 0, aspect: 2, settings: settings
        )
        XCTAssertEqual(centre.viewX, 0, accuracy: 1e-9)
        XCTAssertEqual(centre.viewY, -0.15, accuracy: 1e-9)
    }

    func testAnchorHardensNonFiniteInputs() {
        let anchor = HudOverlayLayoutPolicy.anchorViewPosition(
            anchorY: .nan, anchorZ: .infinity, aspect: .nan,
            settings: HudOverlayLayoutSettings(
                globalScale: .nan, horizontalPadding: .nan,
                topPadding: .nan, bottomPadding: .nan
            )
        )
        XCTAssertEqual(anchor.viewX, 0, accuracy: 1e-9)
        XCTAssertEqual(anchor.viewY, 0, accuracy: 1e-9)
    }

    func testGlobalScaleMultipliesPerHudScale() {
        let settings = HudOverlayLayoutSettings(
            globalScale: 0.75, horizontalPadding: 0.08,
            topPadding: 0.12, bottomPadding: 0.16
        )
        let first = HudOverlayLayoutPolicy.transform(
            perHudScale: 1.20, settings: settings
        )
        XCTAssertEqual(first.scaleFactor, 0.90, accuracy: 1e-9)
        XCTAssertEqual(first.paddingH, 0.08, accuracy: 1e-9)
        XCTAssertEqual(first.paddingTop, 0.12, accuracy: 1e-9)
        XCTAssertEqual(first.paddingBottom, 0.16, accuracy: 1e-9)
        let second = HudOverlayLayoutPolicy.transform(
            perHudScale: 1, settings: settings
        )
        XCTAssertEqual(second.scaleFactor, 0.75, accuracy: 1e-9)
        let corrupt = HudOverlayLayoutPolicy.transform(
            perHudScale: .nan, settings: settings
        )
        XCTAssertEqual(corrupt.scaleFactor, 0.75, accuracy: 1e-9)
    }

    func testControlsAndPreviewPlans() {
        let custom = HudOverlayLayoutSettings(
            globalScale: 1.2, horizontalPadding: 0.05,
            topPadding: 0.05, bottomPadding: 0.05
        )
        let plan = HudOverlayLayoutPolicy.controlsPlan(
            settings: custom, reduceMotion: true
        )
        XCTAssertNil(plan.activePreset)
        XCTAssertTrue(plan.showsCustomBadge)
        XCTAssertTrue(plan.resetEnabled)
        XCTAssertEqual(plan.minimumTargetPoints, 44, accuracy: 1e-9)
        XCTAssertFalse(plan.scalesControlText)
        XCTAssertFalse(plan.previewAnimated)
        let presetPlan = HudOverlayLayoutPolicy.controlsPlan(
            settings: .default, reduceMotion: false
        )
        XCTAssertEqual(presetPlan.activePreset, HudOverlayPaddingPreset.none)
        XCTAssertFalse(presetPlan.showsCustomBadge)
        XCTAssertFalse(presetPlan.resetEnabled)
        XCTAssertTrue(presetPlan.previewAnimated)
        let preview = HudOverlayLayoutPolicy.previewPlan(
            settings: custom
        )
        XCTAssertEqual(preview.horizontalInsetFraction, 0.05,
                       accuracy: 1e-9)
        XCTAssertEqual(preview.scalePercent, 120)
    }

    func testUpdatePlanNoOpAndSceneDeferral() {
        let current = HudOverlayLayoutSettings.default
            .withPreset(.compact)
        let noop = HudOverlayLayoutPolicy.updatePlan(
            current: current, next: current, sceneActive: true
        )
        XCTAssertFalse(noop.changed)
        XCTAssertFalse(noop.persist)
        XCTAssertFalse(noop.syncRendererNow)
        XCTAssertFalse(noop.revisionBump)
        let background = HudOverlayLayoutPolicy.updatePlan(
            current: current, next: .default, sceneActive: false
        )
        XCTAssertTrue(background.changed)
        XCTAssertTrue(background.persist)
        XCTAssertFalse(background.syncRendererNow)
        XCTAssertTrue(background.revisionBump)
        let active = HudOverlayLayoutPolicy.updatePlan(
            current: current, next: .default, sceneActive: true
        )
        XCTAssertTrue(active.syncRendererNow)
        XCTAssertEqual(HudOverlayLayoutPolicy.scaleKey,
                       "hud_global_scale")
        XCTAssertEqual(HudOverlayLayoutPolicy.bottomPaddingKey,
                       "hud_padding_bottom")
    }
}


final class HudClusterVisibilityPolicyTests: XCTestCase {
    func testDefaultsPrimaryVisibleOptInHidden() {
        let d = HudClusterVisibilitySettings.default
        XCTAssertTrue(d.showTopEssentialsBar)
        XCTAssertTrue(d.showMovementPad)
        XCTAssertTrue(d.showActionCluster)
        XCTAssertTrue(d.showBottomChatBar)
        XCTAssertFalse(d.showMiniMap)
        XCTAssertFalse(d.showPerformanceOverlays)
        XCTAssertTrue(d.allPrimaryClustersVisible)
        XCTAssertFalse(d.hasHiddenPrimaryClusters)
        XCTAssertTrue(d.isDefault)
    }

    func testShowAllPreservesOptInFlags() {
        var s = HudClusterVisibilitySettings.default
        s.showTopEssentialsBar = false
        s.showMovementPad = false
        s.showMiniMap = true
        s.showLagMeter = true
        let restored = s.withAllPrimaryClustersShown()
        XCTAssertTrue(restored.allPrimaryClustersVisible)
        XCTAssertTrue(restored.showMiniMap)
        XCTAssertTrue(restored.showLagMeter)
        XCTAssertTrue(restored.showPerformanceOverlays)
    }

    func testPerformanceToggleAndroidSemantics() {
        let on = HudClusterVisibilitySettings.default
            .withPerformanceOverlays(true)
        XCTAssertTrue(on.showRenderStats)
        XCTAssertFalse(on.performanceMonitorEnabled)
        var mixed = on
        mixed.performanceMonitorEnabled = true
        XCTAssertEqual(
            mixed.withPerformanceOverlays(true), mixed)
        let off = mixed.withPerformanceOverlays(false)
        XCTAssertFalse(off.showPerformanceOverlays)
        XCTAssertFalse(off.showRenderStats)
        XCTAssertFalse(off.performanceMonitorEnabled)
    }

    func testDecodeMissingKeysAndStoredFalse() {
        XCTAssertEqual(
            HudClusterVisibilityPolicy.decode { _ in nil },
            .default)
        let stored: [String: Bool] = [
            HudClusterVisibilityPolicy.movementPadKey: false,
            HudClusterVisibilityPolicy.miniMapKey: true,
        ]
        let decoded = HudClusterVisibilityPolicy.decode {
            stored[$0]
        }
        XCTAssertFalse(decoded.showMovementPad)
        XCTAssertTrue(decoded.showTopEssentialsBar)
        XCTAssertTrue(decoded.showMiniMap)
        XCTAssertEqual(
            HudClusterVisibilityPolicy.topEssentialsBarKey,
            "hud_show_top_essentials_bar")
        XCTAssertEqual(
            HudClusterVisibilityLabels.english.showAll,
            "Show All HUD")
    }
}

final class HudClusterVisibilityLabelsTests: XCTestCase {
    func testResolveUsesLocalizedValues() {
        let labels = HudClusterVisibilityLabels.resolve {
            "L:" + $0.rawValue
        }
        XCTAssertEqual(
            labels.sectionTitle,
            "L:hud_visibility_section_title")
        XCTAssertEqual(
            labels.showAll,
            "L:hud_visibility_show_all_button")
        XCTAssertEqual(
            labels.miniMapTitle,
            "L:hud_visibility_minimap_title")
    }

    func testResolveDegradesPerFieldToEnglish() {
        let labels = HudClusterVisibilityLabels.resolve {
            switch $0.rawValue {
            case "hud_visibility_section_title":
                return "  "
            case "hud_visibility_top_bar_title":
                return $0.rawValue
            case "hud_visibility_movement_pad_title":
                return "Pad %1$@"
            case "hud_visibility_minimap_title":
                return "Map\u{7}"
            default:
                return "OK " + $0.rawValue
            }
        }
        let english = HudClusterVisibilityLabels.english
        XCTAssertEqual(labels.sectionTitle, english.sectionTitle)
        XCTAssertEqual(labels.topBarTitle, english.topBarTitle)
        XCTAssertEqual(
            labels.movementPadTitle, english.movementPadTitle)
        XCTAssertEqual(labels.miniMapTitle, english.miniMapTitle)
        XCTAssertEqual(
            labels.showAll,
            "OK hud_visibility_show_all_button")
    }

    func testEnglishDefaultsMatchAndroid() {
        let english = HudClusterVisibilityLabels.english
        XCTAssertEqual(english.sectionTitle, "2D HUD Visibility")
        XCTAssertEqual(english.topBarTitle, "Top Essentials Bar")
        XCTAssertEqual(
            english.performanceSummary,
            "Render stats, FPS monitor, and lag meter")
        XCTAssertEqual(english.showAll, "Show All HUD")
    }
}
