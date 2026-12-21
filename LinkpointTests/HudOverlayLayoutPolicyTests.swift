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
            mixed.withPerformanceOverlays(true), mixed
        )
        let off = mixed.withPerformanceOverlays(false)
        XCTAssertFalse(off.showPerformanceOverlays)
        XCTAssertFalse(off.showRenderStats)
        XCTAssertFalse(off.performanceMonitorEnabled)
    }

    func testDecodeMissingKeysAndStoredFalse() {
        XCTAssertEqual(
            HudClusterVisibilityPolicy.decode { _ in nil },
            .default
        )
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
            "hud_show_top_essentials_bar"
        )
        XCTAssertEqual(
            HudClusterVisibilityLabels.english.showAll,
            "Show All HUD"
        )
    }
}

final class HudClusterVisibilityLabelsTests: XCTestCase {
    func testResolveUsesLocalizedValues() {
        let labels = HudClusterVisibilityLabels.resolve {
            "L:" + $0.rawValue
        }
        XCTAssertEqual(
            labels.sectionTitle,
            "L:hud_visibility_section_title"
        )
        XCTAssertEqual(
            labels.showAll,
            "L:hud_visibility_show_all_button"
        )
        XCTAssertEqual(
            labels.miniMapTitle,
            "L:hud_visibility_minimap_title"
        )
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
            labels.movementPadTitle, english.movementPadTitle
        )
        XCTAssertEqual(labels.miniMapTitle, english.miniMapTitle)
        XCTAssertEqual(
            labels.showAll,
            "OK hud_visibility_show_all_button"
        )
    }

    func testEnglishDefaultsMatchAndroid() {
        let english = HudClusterVisibilityLabels.english
        XCTAssertEqual(english.sectionTitle, "2D HUD Visibility")
        XCTAssertEqual(english.topBarTitle, "Top Essentials Bar")
        XCTAssertEqual(
            english.performanceSummary,
            "Render stats, FPS monitor, and lag meter"
        )
        XCTAssertEqual(english.showAll, "Show All HUD")
    }
}

final class HudCockpitGatePolicyTests: XCTestCase {
    func testDefaultsShowPrimariesNoChip() {
        let plan = HudCockpitGatePolicy.plan(
            settings: .default, zenActive: false, pickActive: false
        )
        XCTAssertTrue(plan.showTopEssentialsBar)
        XCTAssertTrue(plan.showMovementPad)
        XCTAssertTrue(plan.showActionCluster)
        XCTAssertTrue(plan.showBottomChatBar)
        XCTAssertFalse(plan.showMiniMap)
        XCTAssertFalse(plan.showPerformanceOverlays)
        XCTAssertFalse(plan.restoreChipVisible)
        XCTAssertEqual(plan.hiddenPrimaryCount, 0)
    }

    func testHiddenPrimaryShowsRestoreChip() {
        var settings = HudClusterVisibilitySettings.default
        settings.showMovementPad = false
        settings.showActionCluster = false
        let plan = HudCockpitGatePolicy.plan(
            settings: settings, zenActive: false, pickActive: false
        )
        XCTAssertFalse(plan.showMovementPad)
        XCTAssertFalse(plan.showActionCluster)
        XCTAssertTrue(plan.showTopEssentialsBar)
        XCTAssertTrue(plan.restoreChipVisible)
        XCTAssertEqual(plan.hiddenPrimaryCount, 2)
    }

    func testZenSuppressesEverythingIncludingChip() {
        var settings = HudClusterVisibilitySettings.default
        settings.showTopEssentialsBar = false
        settings.showMiniMap = true
        settings.showRenderStats = true
        let plan = HudCockpitGatePolicy.plan(
            settings: settings, zenActive: true, pickActive: false
        )
        XCTAssertFalse(plan.showTopEssentialsBar)
        XCTAssertFalse(plan.showMovementPad)
        XCTAssertFalse(plan.showBottomChatBar)
        XCTAssertFalse(plan.showMiniMap)
        XCTAssertFalse(plan.showPerformanceOverlays)
        XCTAssertFalse(plan.restoreChipVisible)
        XCTAssertEqual(plan.hiddenPrimaryCount, 1)
    }

    func testPickSuppressesOnlyChatBarAndIsNotHiddenPrimary() {
        let plan = HudCockpitGatePolicy.plan(
            settings: .default, zenActive: false, pickActive: true
        )
        XCTAssertFalse(plan.showBottomChatBar)
        XCTAssertTrue(plan.showTopEssentialsBar)
        XCTAssertFalse(plan.restoreChipVisible)
        XCTAssertEqual(plan.hiddenPrimaryCount, 0)
    }

    func testOptInsFollowFlags() {
        var settings = HudClusterVisibilitySettings.default
        settings.showMiniMap = true
        settings.showLagMeter = true
        let plan = HudCockpitGatePolicy.plan(
            settings: settings, zenActive: false, pickActive: false
        )
        XCTAssertTrue(plan.showMiniMap)
        XCTAssertTrue(plan.showPerformanceOverlays)
        XCTAssertFalse(plan.restoreChipVisible)
    }

    func testRestoreKeepsOptIns() {
        var settings = HudClusterVisibilitySettings.default
        settings.showTopEssentialsBar = false
        settings.showBottomChatBar = false
        settings.showMiniMap = true
        settings.performanceMonitorEnabled = true
        let restored = HudCockpitGatePolicy.applyingRestore(
            to: settings
        )
        XCTAssertTrue(restored.allPrimaryClustersVisible)
        XCTAssertTrue(restored.showMiniMap)
        XCTAssertTrue(restored.performanceMonitorEnabled)
        let plan = HudCockpitGatePolicy.plan(
            settings: restored, zenActive: false, pickActive: false
        )
        XCTAssertFalse(plan.restoreChipVisible)
    }

    func testRestoreChipTouchFloor() {
        XCTAssertGreaterThanOrEqual(
            HudCockpitGatePolicy.restoreChipMinHeight, 44
        )
    }
}

final class HudCockpitGateHostWiringTests: XCTestCase {
    func testDecodedHiddenPrimariesGateAndChip() {
        let stored: [String: Bool] = [
            HudClusterVisibilityPolicy.topEssentialsBarKey: false,
            HudClusterVisibilityPolicy.bottomChatBarKey: false,
        ]
        let settings = HudClusterVisibilityPolicy.decode {
            stored[$0]
        }
        let plan = HudCockpitGatePolicy.plan(
            settings: settings, zenActive: false,
            pickActive: false
        )
        XCTAssertFalse(plan.showTopEssentialsBar)
        XCTAssertTrue(plan.showMovementPad)
        XCTAssertTrue(plan.showActionCluster)
        XCTAssertFalse(plan.showBottomChatBar)
        XCTAssertTrue(plan.restoreChipVisible)
        XCTAssertEqual(plan.hiddenPrimaryCount, 2)
    }

    func testZenHidesChipButKeepsCount() {
        var settings = HudClusterVisibilitySettings.default
        settings.showMovementPad = false
        let plan = HudCockpitGatePolicy.plan(
            settings: settings, zenActive: true,
            pickActive: false
        )
        XCTAssertFalse(plan.showMovementPad)
        XCTAssertFalse(plan.restoreChipVisible)
        XCTAssertEqual(plan.hiddenPrimaryCount, 1)
        let restored = HudCockpitGatePolicy.applyingRestore(
            to: settings
        )
        XCTAssertTrue(restored.showMovementPad)
    }
}

// Mirror cycle 854 (iOS, STAGED ONLY): exhaustive truth table for
// HudCockpitGatePolicy (c852 ac1bec5c, live-wired s1686 86cf037f).
// The landed tests sample 7 cases; this pins every combination of
// the four primary flags x Mini-Map opt-in x zen x pick (128) so
// a future flag/wiring edit cannot silently break the contract:
// zen suppresses every cluster AND the restore chip; outside zen
// primaries follow their flags, a pick suppresses only the bottom
// chat bar and never counts as a hidden primary, the chip shows
// iff a primary is flag-hidden, and Mini-Map follows its opt-in.
// Performance-overlay derivation (render-stats/lag-meter/monitor
// inputs) is deliberately not asserted here beyond zen-off; its
// mapping is pinned by the c850/s1686 tests, not re-guessed.
final class HudCockpitGateExhaustiveTests: XCTestCase {
    func testExhaustiveGateTruthTable() {
        for mask in 0 ..< 16 {
            for miniMap in [false, true] {
                for zen in [false, true] {
                    for pick in [false, true] {
                        var settings =
                            HudClusterVisibilitySettings.default
                        settings.showTopEssentialsBar =
                            mask & 1 != 0
                        settings.showMovementPad = mask & 2 != 0
                        settings.showActionCluster =
                            mask & 4 != 0
                        settings.showBottomChatBar =
                            mask & 8 != 0
                        settings.showMiniMap = miniMap
                        let plan = HudCockpitGatePolicy.plan(
                            settings: settings,
                            zenActive: zen,
                            pickActive: pick
                        )
                        let hidden = 4 - mask.nonzeroBitCount
                        XCTAssertEqual(
                            plan.hiddenPrimaryCount, hidden
                        )
                        if zen {
                            XCTAssertFalse(
                                plan.showTopEssentialsBar
                            )
                            XCTAssertFalse(plan.showMovementPad)
                            XCTAssertFalse(
                                plan.showActionCluster
                            )
                            XCTAssertFalse(
                                plan.showBottomChatBar
                            )
                            XCTAssertFalse(plan.showMiniMap)
                            XCTAssertFalse(
                                plan.showPerformanceOverlays
                            )
                            XCTAssertFalse(
                                plan.restoreChipVisible
                            )
                        } else {
                            XCTAssertEqual(
                                plan.showTopEssentialsBar,
                                settings.showTopEssentialsBar
                            )
                            XCTAssertEqual(
                                plan.showMovementPad,
                                settings.showMovementPad
                            )
                            XCTAssertEqual(
                                plan.showActionCluster,
                                settings.showActionCluster
                            )
                            XCTAssertEqual(
                                plan.showBottomChatBar,
                                settings.showBottomChatBar
                                    && !pick
                            )
                            XCTAssertEqual(
                                plan.showMiniMap, miniMap
                            )
                            XCTAssertEqual(
                                plan.restoreChipVisible,
                                hidden > 0
                            )
                        }
                    }
                }
            }
        }
    }

    func testRestoreIsIdempotentAndClearsChip() {
        for mask in 0 ..< 16 {
            var settings = HudClusterVisibilitySettings.default
            settings.showTopEssentialsBar = mask & 1 != 0
            settings.showMovementPad = mask & 2 != 0
            settings.showActionCluster = mask & 4 != 0
            settings.showBottomChatBar = mask & 8 != 0
            settings.showMiniMap = true
            let once = HudCockpitGatePolicy.applyingRestore(
                to: settings
            )
            let twice = HudCockpitGatePolicy.applyingRestore(
                to: once
            )
            XCTAssertEqual(
                twice.allPrimaryClustersVisible,
                once.allPrimaryClustersVisible
            )
            XCTAssertEqual(twice.showMiniMap, once.showMiniMap)
            XCTAssertTrue(once.allPrimaryClustersVisible)
            XCTAssertTrue(once.showMiniMap)
            let plan = HudCockpitGatePolicy.plan(
                settings: once, zenActive: false,
                pickActive: false
            )
            XCTAssertFalse(plan.restoreChipVisible)
            XCTAssertEqual(plan.hiddenPrimaryCount, 0)
        }
    }
}

final class HudMiniMapMountPolicyTests: XCTestCase {
    func testMountRequiresGateSlotAndNoSnapshot() {
        for mask in 0 ..< 8 {
            let plan = HudMiniMapMountPolicy.plan(
                gateShowMiniMap: mask & 1 != 0,
                slotOverlayAllowed: mask & 2 != 0,
                suppressForSnapshotCapture: mask & 4 != 0
            )
            XCTAssertEqual(plan.mounted, mask == 0b011)
            XCTAssertEqual(plan.chipMinHeight, 44)
        }
    }

    func testZenGatePlanNeverMounts() {
        var settings = HudClusterVisibilitySettings.default
        settings.showMiniMap = true
        let gate = HudCockpitGatePolicy.plan(
            settings: settings, zenActive: true,
            pickActive: false
        )
        let plan = HudMiniMapMountPolicy.plan(
            gateShowMiniMap: gate.showMiniMap,
            slotOverlayAllowed: true,
            suppressForSnapshotCapture: false
        )
        XCTAssertFalse(plan.mounted)
    }

    func testCanvasSideDesignSquareAndClamp() {
        XCTAssertEqual(
            HudMiniMapMountPolicy.canvasSide, 256
        )
        let plan = HudMiniMapMountPolicy.plan(
            gateShowMiniMap: true,
            slotOverlayAllowed: true,
            suppressForSnapshotCapture: false
        )
        XCTAssertTrue(plan.mounted)
        XCTAssertEqual(plan.canvasSide, 256)
        XCTAssertEqual(
            HudMiniMapMountPolicy.canvasSide(
                availableWidth: 390
            ), 256
        )
        XCTAssertEqual(
            HudMiniMapMountPolicy.canvasSide(
                availableWidth: 200
            ), 184
        )
        XCTAssertEqual(
            HudMiniMapMountPolicy.canvasSide(
                availableWidth: 16
            ), 0
        )
        XCTAssertEqual(
            HudMiniMapMountPolicy.canvasSide(
                availableWidth: -50
            ), 0
        )
        XCTAssertEqual(
            HudMiniMapMountPolicy.canvasSide(
                availableWidth: .nan
            ), 256
        )
        let narrow = HudMiniMapMountPolicy.plan(
            gateShowMiniMap: true,
            slotOverlayAllowed: true,
            suppressForSnapshotCapture: false,
            availableWidth: 200
        )
        XCTAssertEqual(narrow.canvasSide, 184)
    }
}

final class HudPostureDisclosurePolicyTests: XCTestCase {
    func testStandingDefaultCollapsesToExpander() {
        let plan = HudPostureDisclosurePolicy.plan(
            isSeated: false, isFlying: false,
            isGroundSitting: false, postureExpanded: false
        )
        XCTAssertTrue(plan.showExpander)
        XCTAssertFalse(plan.showVerticalRow)
        XCTAssertFalse(plan.showSitChip)
        XCTAssertEqual(plan.expanderMinHeight, 44)
    }

    func testStandingExpandedShowsVerticalAndSit() {
        let plan = HudPostureDisclosurePolicy.plan(
            isSeated: false, isFlying: false,
            isGroundSitting: false, postureExpanded: true
        )
        XCTAssertTrue(plan.showExpander)
        XCTAssertTrue(plan.showVerticalRow)
        XCTAssertTrue(plan.showSitChip)
    }

    func testFlyingAutoExpandsWithoutExpanderOrSit() {
        for expanded in [false, true] {
            let plan = HudPostureDisclosurePolicy.plan(
                isSeated: false, isFlying: true,
                isGroundSitting: false,
                postureExpanded: expanded
            )
            XCTAssertFalse(plan.showExpander)
            XCTAssertTrue(plan.showVerticalRow)
            XCTAssertFalse(plan.showSitChip)
        }
    }

    func testSeatedAndGroundSittingRules() {
        let seated = HudPostureDisclosurePolicy.plan(
            isSeated: true, isFlying: false,
            isGroundSitting: false, postureExpanded: false
        )
        XCTAssertFalse(seated.showExpander)
        XCTAssertFalse(seated.showVerticalRow)
        XCTAssertTrue(seated.showSitChip)
        let ground = HudPostureDisclosurePolicy.plan(
            isSeated: false, isFlying: false,
            isGroundSitting: true, postureExpanded: true
        )
        XCTAssertFalse(ground.showSitChip)
        XCTAssertTrue(ground.showVerticalRow)
    }
}
