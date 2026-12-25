// XCTest goldens for UnifiedHudPresentationPolicy.swift (mirror
// cycle 595 iOS leg; Android PR #842 merge e9ac03e4). Behaviour
// tests only. UNVERIFIED-ON-APPLE: no Xcode on the Linux VM.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class UnifiedHudPresentationPolicyTests: XCTestCase {
    typealias P = UnifiedHudPresentationPolicy

    func testNativeScaleIgnoresBoundsAndClampsUserScale() {
        XCTAssertEqual(P.nativeScale(userScale: 1), 2)
        XCTAssertEqual(P.nativeScale(userScale: 0.5), 1)
        XCTAssertEqual(P.nativeScale(userScale: 0), 0.1, accuracy: 1e-9)
        XCTAssertEqual(P.nativeScale(userScale: 100), 20)
        XCTAssertEqual(P.nativeScale(userScale: .nan), 2)
        XCTAssertEqual(P.nativeScale(userScale: .infinity), 2)
    }

    func testExtentsExcludeNonFiniteAndClampExtreme() {
        let result = P.extents(placements: [
            P.PrimPlacement(localId: 1,
                            position: P.Vec3(x: 0, y: 0.25, z: 0),
                            scale: P.Vec3(x: 0.1, y: 0.5, z: 0.5),
                            halfExtents: P.Vec3(x: 0.05, y: 0.25, z: 0.25)),
            P.PrimPlacement(localId: 2,
                            position: P.Vec3(x: .nan, y: 0, z: 0),
                            scale: P.Vec3(x: 1, y: 1, z: 1),
                            halfExtents: P.Vec3(x: 0.5, y: 0.5, z: 0.5)),
            P.PrimPlacement(localId: 3,
                            position: P.Vec3(x: 0, y: 500, z: 0),
                            scale: P.Vec3(x: 1, y: -2, z: 1),
                            halfExtents: P.Vec3(x: 0.5, y: 0.5, z: 0.5)),
        ])
        XCTAssertEqual(result.excludedCount, 1)
        XCTAssertEqual(result.clampedCount, 1)
        XCTAssertEqual(result.extents?.max.y, 64)
        XCTAssertEqual(result.extents?.min.y, 0)
        XCTAssertEqual(P.clampScaleMagnitude(-2), 0)
        XCTAssertNil(P.extents(placements: []).extents)
    }

    func testAnchorPaddingAndClamps() {
        // No padding reduces to (-anchorY * aspect, anchorZ).
        var a = P.anchorViewPosition(anchorY: 1, anchorZ: -1, aspect: 2)
        XCTAssertEqual(a.x, -2)
        XCTAssertEqual(a.y, -1)
        a = P.anchorViewPosition(anchorY: 1, anchorZ: 1, aspect: 2,
                                 paddingH: 0.1, paddingTop: 0.2)
        XCTAssertEqual(a.x, -1.8, accuracy: 1e-9)
        XCTAssertEqual(a.y, 0.8, accuracy: 1e-9)
        // Out-of-range and non-finite anchors clamp, never explode.
        a = P.anchorViewPosition(anchorY: 99, anchorZ: .nan, aspect: .nan)
        XCTAssertEqual(a.x, -1)
        XCTAssertEqual(a.y, 0)
        // Safe-area fractions clamp to the 0.35 edge cap.
        let pad = P.edgePadding(safeAreaTop: 47, safeAreaBottom: 34,
                                safeAreaLeading: 0, safeAreaTrailing: 0,
                                viewportWidth: 390, viewportHeight: 844)
        XCTAssertEqual(pad.top, 47.0 / 844.0, accuracy: 1e-9)
        XCTAssertEqual(pad.horizontal, 0)
    }

    func testFitMatrixPreservesRootPositionAndPickInverts() {
        // Root at y=0.25 (llSetPos slide): native projection keeps
        // it, bounds normalisation would have centred it away.
        let extents = P.Extents(min: P.Vec3(x: -0.05, y: 0, z: -0.25),
                                max: P.Vec3(x: 0.05, y: 0.5, z: 0.25))
        let m = P.fitMatrix(extents: extents, userScale: 1,
                            offsetH: 0, offsetV: 0,
                            anchorY: 0, anchorZ: 0, aspect: 1)
        let root = P.project(P.Vec3(x: 0, y: 0.25, z: 0), matrix: m)
        XCTAssertEqual(root.x, -0.5, accuracy: 1e-9)
        XCTAssertEqual(root.y, 0, accuracy: 1e-9)
        // Depth slab: front face (min x) at z 0, back compressed.
        let front = P.project(P.Vec3(x: -0.05, y: 0, z: 0), matrix: m)
        XCTAssertEqual(front.z, 0, accuracy: 1e-9)
        // Pick at the root's NDC returns the root y/z.
        let ray = P.pickRay(ndcX: root.x, ndcY: root.y,
                            extents: extents, userScale: 1,
                            offsetH: 0, offsetV: 0,
                            anchorY: 0, anchorZ: 0, aspect: 1)
        XCTAssertEqual(ray.origin.y, 0.25, accuracy: 1e-9)
        XCTAssertEqual(ray.origin.z, 0, accuracy: 1e-9)
        XCTAssertEqual(ray.direction, P.Vec3(x: 1, y: 0, z: 0))
    }

    func testSuppressionRestoreExactAndNilActiveStaysNil() {
        var state = P.VisibilityState()
        state.setVisible(710, true)
        state.setVisible(711, true)
        state.setVisible(712, true)
        state.setVisible(711, false)
        let token = state.suppressAllTemporarily()
        XCTAssertEqual(state.visibleIds, [])
        XCTAssertEqual(state.manuallyHiddenIds, [711])
        // No active edit was set; restore must not invent one.
        XCTAssertEqual(state.restore(token, wornIds: [710, 711, 712]),
                       .restored(visibleIds: [710, 712],
                                 activeEditHudId: nil))
        // Token is single-use.
        XCTAssertEqual(state.restore(token, wornIds: nil), .stale)
    }

    func testSuppressionWornFilterAndStaleOnUserChange() {
        var state = P.VisibilityState()
        state.setVisible(1, true)
        state.setVisible(2, true)
        state.setActiveEdit(2)
        let token = state.suppressAllTemporarily()
        // Empty worn set = nothing worn: restore nothing.
        XCTAssertEqual(state.restore(token, wornIds: []),
                       .restored(visibleIds: [], activeEditHudId: nil))

        var state2 = P.VisibilityState()
        state2.setVisible(1, true)
        let token2 = state2.suppressAllTemporarily()
        state2.setVisible(3, true) // user change during capture
        XCTAssertEqual(state2.restore(token2, wornIds: nil), .stale)
        XCTAssertEqual(state2.visibleIds, [3])

        var state3 = P.VisibilityState()
        state3.setVisible(1, true)
        let token3 = state3.suppressAllTemporarily()
        state3.invalidateSuppressionForBackground()
        XCTAssertEqual(state3.restore(token3, wornIds: nil), .stale)
    }

    func testHoverLabelsFilterOrderAndSafeArea() {
        let extents = P.Extents(min: P.Vec3(x: 0, y: -0.25, z: -0.25),
                                max: P.Vec3(x: 0, y: 0.25, z: 0.25))
        let m = P.fitMatrix(extents: extents, userScale: 1,
                            offsetH: 0, offsetV: 0,
                            anchorY: 0, anchorZ: 0, aspect: 1)
        func prim(_ id: UInt64, _ hud: UInt64, _ text: String,
                  alpha: Double = 1, water: Bool = false) -> P.HoverPrim {
            P.HoverPrim(localId: id, hudId: hud, position: .zero,
                        halfExtents: P.Vec3(x: 0, y: 0.25, z: 0.25),
                        text: text, textAlpha: alpha, isWaterMarker: water)
        }
        let labels = P.hoverLabels(
            prims: [prim(1, 10, "back"), prim(2, 11, "front"),
                    prim(3, 11, "  "), prim(4, 11, "ghost", alpha: 0),
                    prim(5, 11, "water", water: true)],
            hudOrder: [10, 11], matrixForHud: { _ in m },
            viewportWidth: 400, viewportHeight: 400, safeAreaTop: 47
        )
        XCTAssertEqual(labels.map(\.text), ["front", "back"])
        // Prim top edge is y=100pt; label sits above it, in safe area.
        XCTAssertEqual(labels[0].screenY, 96, accuracy: 1e-9)
        XCTAssertEqual(labels[0].screenX, 200, accuracy: 1e-9)
    }

    func testTexAnimStepsRederivedAndDeduped() {
        let members = [
            P.TexAnimMember(localId: 7, animEnabled: true,
                            appliesToFaces: [0, 2, -1]),
            P.TexAnimMember(localId: 7, animEnabled: true,
                            appliesToFaces: [0]),
            P.TexAnimMember(localId: 8, animEnabled: false,
                            appliesToFaces: [0]),
        ]
        let steps = P.texAnimSteps(members: members, elapsedSeconds: 1.5)
        XCTAssertEqual(steps.map(\.faceIndex), [0, 2])
        XCTAssertEqual(steps[0].isolationKey, "hud-texanim-7-0")
        XCTAssertTrue(P.texAnimSteps(members: members,
                                     elapsedSeconds: .nan).isEmpty)
        XCTAssertTrue(P.texAnimSteps(members: members,
                                     elapsedSeconds: -1).isEmpty)
    }

    func testStereoGuardBlocksAllHudTouch() {
        XCTAssertEqual(P.touchRoute(stereoPreviewEnabled: true,
                                    visibleHudCount: 3),
                       .fallThroughToWorld)
        XCTAssertEqual(P.touchRoute(stereoPreviewEnabled: false,
                                    visibleHudCount: 3), .hud)
        XCTAssertEqual(P.touchRoute(stereoPreviewEnabled: false,
                                    visibleHudCount: 0), .noVisibleHud)
        XCTAssertEqual(P.touchRoute(stereoPreviewEnabled: true,
                                    visibleHudCount: 0,
                                    diagnosticPick: true), .hud)
    }

    func testWorldHudLayoutSuppressedByUserIsNonDestructiveAndIndependentOfSnapshotAndRlva() {
        let hud1 = WorldHudRef(localId: 101, label: "AO HUD", attachmentPoint: 35)
        let hud2 = WorldHudRef(localId: 102, label: "Dance HUD", attachmentPoint: 32)
        var layout = WorldHudLayoutState(
            wornHuds: [hud1, hud2],
            displayedHudId: 101,
            showAllHuds: false,
            scale: 1.35,
            offsetX: 0.25,
            offsetY: -0.15
        )
        XCTAssertEqual(layout.visibleHudRootIds, [101])

        // Live hide suppresses visibility without losing selection or layout.
        layout.suppressedByUser = true
        XCTAssertTrue(layout.visibleHudRootIds.isEmpty)
        XCTAssertEqual(layout.displayedHudId, 101)
        XCTAssertEqual(layout.scale, 1.35, accuracy: 1e-6)
        XCTAssertEqual(layout.offsetX, 0.25, accuracy: 1e-6)
        XCTAssertEqual(layout.offsetY, -0.15, accuracy: 1e-6)

        // Snapshot capture toggle does not clear suppressedByUser.
        layout.suppressedForSnapshot = true
        layout.suppressedForSnapshot = false
        XCTAssertTrue(layout.suppressedByUser)
        XCTAssertTrue(layout.visibleHudRootIds.isEmpty)

        // Lifting user hide restores the exact previous displayedHudId.
        layout.suppressedByUser = false
        XCTAssertEqual(layout.visibleHudRootIds, [101])

        // Show All HUDs mode also round-trips cleanly across user hide and RLVa hide.
        layout.setShowAllHuds(true)
        XCTAssertEqual(layout.visibleHudRootIds, Set([101, 102]))
        layout.suppressedByUser = true
        XCTAssertTrue(layout.visibleHudRootIds.isEmpty)
        layout.suppressedByRlva = true
        layout.suppressedByUser = false
        XCTAssertTrue(layout.visibleHudRootIds.isEmpty)
        layout.suppressedByRlva = false
        XCTAssertEqual(layout.visibleHudRootIds, Set([101, 102]))
    }

    func testWorldBottomEndStateUserHudHiddenKeepsChipVisibleAndHidesScaleRow() {
        let hud = WorldHudRef(localId: 101, label: "AO HUD", attachmentPoint: 35)
        var state = WorldBottomEndState(
            wornHuds: [hud],
            displayedHudId: 101,
            showAllHuds: false,
            rlvaHudHidden: false,
            userHudHidden: false
        )
        XCTAssertTrue(state.hudChipVisible)
        XCTAssertTrue(state.hudScaleRowVisible)

        state.userHudHidden = true
        XCTAssertTrue(state.hudChipVisible)
        XCTAssertFalse(state.hudScaleRowVisible)

        state.userHudHidden = false
        XCTAssertTrue(state.hudScaleRowVisible)

        state.rlvaHudHidden = true
        XCTAssertFalse(state.hudChipVisible)
        XCTAssertFalse(state.hudScaleRowVisible)
    }

    func testBringToFrontOrderingNoOpsAndSuppressionInteraction() {
        var state = P.VisibilityState()
        XCTAssertNil(state.frontHudId)
        XCTAssertFalse(state.bringToFront(100))

        state.setVisible(100, true)
        state.setVisible(200, true)
        state.setVisible(300, true)
        XCTAssertEqual(state.visibleIds, [100, 200, 300])
        XCTAssertEqual(state.frontHudId, 300)

        // Front-most but not the edit target retargets
        // activeEditHudId (Android 94b77668); order holds.
        XCTAssertTrue(state.bringToFront(300))
        XCTAssertEqual(state.visibleIds, [100, 200, 300])
        XCTAssertEqual(state.activeEditHudId, 300)
        // Front-most and active is a true no-op.
        XCTAssertFalse(state.bringToFront(300))
        XCTAssertEqual(state.activeEditHudId, 300)

        // Hidden or unknown HUD is a no-op.
        state.setVisible(200, false)
        XCTAssertFalse(state.bringToFront(200))
        XCTAssertFalse(state.bringToFront(999))
        XCTAssertEqual(state.visibleIds, [100, 300])

        // Background visible HUD moves to end, becomes
        // frontHudId and the active edit target.
        XCTAssertTrue(state.bringToFront(100))
        XCTAssertEqual(state.visibleIds, [300, 100])
        XCTAssertEqual(state.frontHudId, 100)
        XCTAssertEqual(state.activeEditHudId, 100)

        // Suppression captures reordered stack; no-op bringToFront while suppressed keeps token live.
        let token = state.suppressAllTemporarily()
        XCTAssertNil(state.frontHudId)
        XCTAssertFalse(state.bringToFront(300))
        XCTAssertEqual(
            state.restore(token, wornIds: [100, 300]),
            .restored(visibleIds: [300, 100], activeEditHudId: 100)
        )
        XCTAssertEqual(state.frontHudId, 100)
    }

    func testBringToFrontRetargetsActiveEditHud1919() {
        var state = P.VisibilityState()
        state.setVisible(301, true)
        state.setVisible(302, true)
        state.setVisible(303, true)
        // Edit target on a background HUD, 303 front-most.
        state.setActiveEdit(301)
        XCTAssertEqual(state.visibleIds, [301, 302, 303])
        XCTAssertEqual(state.activeEditHudId, 301)

        // Bringing the front-most HUD retargets editing
        // without reordering (Android 94b77668 golden).
        XCTAssertTrue(state.bringToFront(303))
        XCTAssertEqual(state.visibleIds, [301, 302, 303])
        XCTAssertEqual(state.activeEditHudId, 303)
        XCTAssertFalse(state.bringToFront(303))

        // Hidden/unknown stay no-ops; manual hide and
        // the active target are untouched.
        state.setVisible(302, false)
        XCTAssertFalse(state.bringToFront(302))
        XCTAssertFalse(state.bringToFront(999))
        XCTAssertEqual(state.visibleIds, [301, 303])
        XCTAssertEqual(state.activeEditHudId, 303)
        XCTAssertTrue(state.manuallyHiddenIds.contains(302))
    }

    func testTouchPositionAspectScalingAndInvariance() {
        let extents = P.Extents(
            min: P.Vec3(x: -0.05, y: -0.25, z: -0.25),
            max: P.Vec3(x: 0.05, y: 0.25, z: 0.25)
        )
        let localPoint = P.Vec3(x: 0, y: 0.12, z: -0.08)
        let anchorY = 1.0 // HUD Top Left
        let anchorZ = 1.0

        // Verify across both landscape (16:9) and portrait (9:16) aspect ratios,
        // and verify invariance under userScale, pan offsets, and safe-area padding.
        let viewports: [(width: Double, height: Double)] = [
            (1600, 900),
            (390, 844),
        ]
        for vp in viewports {
            let aspect = max(vp.width / vp.height, 0.1)
            let expectedY = anchorY * aspect + localPoint.y
            let expectedZ = anchorZ + localPoint.z

            let configs: [(scale: Double, offH: Double, offV: Double, padH: Double, padTop: Double, padBottom: Double)] = [
                (1.0, 0.0, 0.0, 0.0, 0.0, 0.0),
                (1.75, 0.18, -0.12, 0.06, 0.08, 0.04),
                (0.5, -0.25, 0.22, 0.12, 0.15, 0.10),
            ]
            for cfg in configs {
                let m = P.fitMatrix(
                    extents: extents,
                    userScale: cfg.scale,
                    offsetH: cfg.offH,
                    offsetV: cfg.offV,
                    anchorY: anchorY,
                    anchorZ: anchorZ,
                    aspect: aspect,
                    paddingH: cfg.padH,
                    paddingTop: cfg.padTop,
                    paddingBottom: cfg.padBottom
                )
                let viewPt = P.project(localPoint, matrix: m)
                let touchX = ((viewPt.x / aspect) + 1.0) * 0.5 * vp.width
                let touchY = (1.0 - viewPt.y) * 0.5 * vp.height

                let pos = P.touchPosition(
                    touchX: touchX,
                    touchY: touchY,
                    viewportWidth: vp.width,
                    viewportHeight: vp.height,
                    anchorY: anchorY,
                    anchorZ: anchorZ,
                    userScale: cfg.scale,
                    offsetH: cfg.offH,
                    offsetV: cfg.offV,
                    paddingH: cfg.padH,
                    paddingTop: cfg.padTop,
                    paddingBottom: cfg.padBottom
                )
                XCTAssertEqual(pos.x, 0, accuracy: 1e-9)
                XCTAssertEqual(pos.y, expectedY, accuracy: 1e-9)
                XCTAssertEqual(pos.z, expectedZ, accuracy: 1e-9)
            }
        }
    }

    func testTouchPositionNonFiniteAndDegenerateGuards() {
        let pos = P.touchPosition(
            touchX: .nan,
            touchY: .infinity,
            viewportWidth: 0,
            viewportHeight: -10,
            anchorY: .nan,
            anchorZ: .infinity,
            userScale: .nan,
            offsetH: .infinity,
            offsetV: -.infinity,
            paddingH: .nan,
            paddingTop: .infinity,
            paddingBottom: -.infinity
        )
        XCTAssertTrue(pos.isFinite)
        XCTAssertEqual(pos.x, 0)
        XCTAssertEqual(pos.y, 0, accuracy: 1e-9)
        XCTAssertEqual(pos.z, 0, accuracy: 1e-9)
    }
}
