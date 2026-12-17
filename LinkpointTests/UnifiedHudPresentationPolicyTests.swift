// XCTest goldens for UnifiedHudPresentationPolicy.swift (mirror
// cycle 595 iOS leg; Android PR #842 merge e9ac03e4). Behaviour
// tests only. UNVERIFIED-ON-APPLE: no Xcode on the Linux VM.

import Foundation
import XCTest
#if canImport(simd)
    import simd
#endif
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

    func testBaseWorldRenderEngineMultiPrimHudLinksetPlansAndDistinctAnchors() {
        let engine = BaseWorldRenderEngine()
        let rootA = WorldRenderPrim(
            localId: 1001,
            name: "AO HUD",
            position: SIMD3<Float>(0, 0, 0),
            scale: SIMD3<Float>(0.05, 0.25, 0.20),
            parentId: 0,
            attachmentPoint: 32, // HUD Top Right
            isHudAttachment: true
        )
        let childA = WorldRenderPrim(
            localId: 1002,
            name: "AO Button",
            position: SIMD3<Float>(-0.04, 0.08, -0.04),
            scale: SIMD3<Float>(0.02, 0.08, 0.06),
            parentId: 1001,
            faceAppearances: [
                0: WorldPrimFaceAppearance(faceIndex: 0, textureId: UUID()),
                4: WorldPrimFaceAppearance(faceIndex: 4, textureId: UUID()),
            ],
            attachmentPoint: 32,
            isHudAttachment: true
        )
        let rootB = WorldRenderPrim(
            localId: 2001,
            name: "Radar HUD",
            position: SIMD3<Float>(0, 0, 0),
            scale: SIMD3<Float>(0.05, 0.20, 0.20),
            parentId: 0,
            attachmentPoint: 38, // HUD Bottom Right
            isHudAttachment: true
        )
        let worldPrim = WorldRenderPrim(
            localId: 3001,
            name: "World Crate",
            position: SIMD3<Float>(128, 128, 25),
            scale: SIMD3<Float>(1, 1, 1),
            isHudAttachment: false
        )
        let snapshot = WorldLiveSceneSnapshot(
            isConnected: true,
            prims: [rootA, childA, rootB, worldPrim],
            wornHuds: [
                WorldHudRef(localId: 1001, label: "AO HUD"),
                WorldHudRef(localId: 2001, label: "Radar HUD"),
            ]
        )
        engine.syncLiveScene(snapshot)

        let plans = engine.hudLinksetPlans(viewportSize: SIMD2<Float>(800, 600))
        XCTAssertEqual(plans.count, 2)
        XCTAssertEqual(plans[0].hudId, 1001)
        XCTAssertEqual(plans[0].prims.map(\.localId), [1001, 1002])
        XCTAssertEqual(plans[0].anchorY, -1)
        XCTAssertEqual(plans[0].anchorZ, 1)
        XCTAssertEqual(plans[1].hudId, 2001)
        XCTAssertEqual(plans[1].prims.map(\.localId), [2001])
        XCTAssertEqual(plans[1].anchorY, -1)
        XCTAssertEqual(plans[1].anchorZ, -1)
        XCTAssertGreaterThan(plans[1].zOffset, plans[0].zOffset)
    }

    func testBaseWorldRenderEngineHudRayPickingReturnsExactChildLocalIdFaceUvSt() {
        let engine = BaseWorldRenderEngine()
        let root = WorldRenderPrim(
            localId: 4001,
            name: "Panel Root",
            position: SIMD3<Float>(0.02, 0, 0),
            scale: SIMD3<Float>(0.04, 0.40, 0.40),
            parentId: 0,
            attachmentPoint: 35, // HUD Center
            isHudAttachment: true
        )
        let child = WorldRenderPrim(
            localId: 4002,
            name: "Action Button",
            position: SIMD3<Float>(-0.06, 0.10, 0.08),
            scale: SIMD3<Float>(0.04, 0.10, 0.10),
            parentId: 4001,
            attachmentPoint: 35,
            isHudAttachment: true
        )
        let snapshot = WorldLiveSceneSnapshot(
            isConnected: true,
            prims: [root, child],
            wornHuds: [WorldHudRef(localId: 4001, label: "Panel Root")]
        )
        engine.syncLiveScene(snapshot)

        let viewport = SIMD2<Float>(800, 600)
        let plans = engine.hudLinksetPlans(viewportSize: viewport)
        XCTAssertEqual(plans.count, 1)
        let projectedChild = P.project(
            P.Vec3(x: Double(child.position.x), y: Double(child.position.y), z: Double(child.position.z)),
            matrix: plans[0].fitMatrix
        )
        let aspect = Double(viewport.x) / Double(viewport.y)
        let ndcX = projectedChild.x / aspect
        let ndcY = projectedChild.y
        let px = Float((ndcX + 1.0) * 0.5 * Double(viewport.x))
        let py = Float((1.0 - ndcY) * 0.5 * Double(viewport.y))

        let pick = engine.pickObject(at: SIMD2<Float>(px, py), viewportSize: viewport)
        XCTAssertNotNil(pick)
        XCTAssertTrue(pick?.isHudPrim == true)
        XCTAssertEqual(pick?.localId, 4002)
        XCTAssertGreaterThanOrEqual(pick?.uv.x ?? -1, 0)
        XCTAssertLessThanOrEqual(pick?.uv.x ?? 2, 1)
        XCTAssertGreaterThanOrEqual(pick?.st.y ?? -1, 0)
        XCTAssertLessThanOrEqual(pick?.st.y ?? 2, 1)
    }

    func testBaseWorldRenderEngineStereoPreviewBlocksHudTouchAndFallsThroughToWorld() {
        let engine = BaseWorldRenderEngine()
        let camPose = engine.cameraPose
        let camForward = simd_normalize(camPose.center - camPose.eye)
        let worldTargetPos = camPose.eye + camForward * 5.0

        let centerHud = WorldRenderPrim(
            localId: 5001,
            name: "Center HUD",
            position: SIMD3<Float>(0, 0, 0),
            scale: SIMD3<Float>(0.05, 0.5, 0.5),
            parentId: 0,
            attachmentPoint: 35,
            isHudAttachment: true
        )
        let worldCrate = WorldRenderPrim(
            localId: 5002,
            name: "World Crate",
            position: worldTargetPos,
            scale: SIMD3<Float>(2.0, 2.0, 2.0),
            isHudAttachment: false
        )
        engine.syncLiveScene(
            WorldLiveSceneSnapshot(
                isConnected: true,
                prims: [centerHud, worldCrate],
                wornHuds: [WorldHudRef(localId: 5001, label: "Center HUD")]
            )
        )

        let viewport = SIMD2<Float>(800, 600)
        let centerPoint = SIMD2<Float>(400, 300)
        engine.stereoPreviewEnabled = false
        let hudHit = engine.pickObject(at: centerPoint, viewportSize: viewport)
        XCTAssertEqual(hudHit?.localId, 5001)
        XCTAssertEqual(hudHit?.isHudPrim, true)

        engine.stereoPreviewEnabled = true
        let worldHit = engine.pickObject(at: centerPoint, viewportSize: viewport)
        XCTAssertEqual(worldHit?.localId, 5002)
        XCTAssertEqual(worldHit?.isHudPrim, false)
    }

    func testBaseWorldRenderEngineSafeAreaHoverLabelsAndTemporarySuppression() {
        let engine = BaseWorldRenderEngine()
        engine.hudSafeAreaInsets = WorldHudSafeAreaInsets(top: 47, bottom: 34, leading: 16, trailing: 16)

        let hudA = WorldRenderPrim(
            localId: 6001,
            name: "Status HUD",
            hoverText: "Ready",
            position: SIMD3<Float>(0, 0, 0),
            scale: SIMD3<Float>(0.05, 0.25, 0.25),
            parentId: 0,
            attachmentPoint: 35,
            hoverTextAlpha: 1.0,
            isHudAttachment: true
        )
        let hudB = WorldRenderPrim(
            localId: 6002,
            name: "Hidden HUD",
            hoverText: "Hidden",
            position: SIMD3<Float>(0, 0, 0),
            scale: SIMD3<Float>(0.05, 0.20, 0.20),
            parentId: 0,
            attachmentPoint: 37,
            hoverTextAlpha: 1.0,
            isHudAttachment: true
        )
        engine.syncLiveScene(
            WorldLiveSceneSnapshot(
                isConnected: true,
                prims: [hudA, hudB],
                wornHuds: [
                    WorldHudRef(localId: 6001, label: "Status HUD"),
                    WorldHudRef(localId: 6002, label: "Hidden HUD"),
                ]
            )
        )
        engine.setHudVisible(localId: 6002, visible: false)

        let phoneViewport = SIMD2<Float>(390, 844)
        let labelsBefore = engine.computeHudHoverLabels(viewportSize: phoneViewport)
        XCTAssertEqual(labelsBefore.map(\.localId), [6001])
        XCTAssertEqual(labelsBefore.first?.text, "Ready")
        XCTAssertGreaterThanOrEqual(labelsBefore.first?.screenY ?? 0, 47)

        let token = engine.suppressHudsTemporarily()
        XCTAssertTrue(engine.hudLinksetPlans(viewportSize: phoneViewport).isEmpty)
        XCTAssertTrue(engine.computeHudHoverLabels(viewportSize: phoneViewport).isEmpty)

        let outcome = engine.restoreTemporaryHudSuppression(token)
        XCTAssertEqual(outcome, .restored(visibleIds: [6001], activeEditHudId: nil))
        XCTAssertEqual(engine.hudLinksetPlans(viewportSize: phoneViewport).map(\.hudId), [6001])

        let bgToken = engine.suppressHudsTemporarily()
        engine.pauseForBackground()
        XCTAssertEqual(engine.restoreTemporaryHudSuppression(bgToken), .stale)
    }

    func testBaseWorldRenderEngineAnimatedHudTextureStepsAndUvEvaluation() {
        let engine = BaseWorldRenderEngine()
        let anim = WorldPrimTextureAnim(
            mode: WorldPrimTextureAnim.modeAnimOn | WorldPrimTextureAnim.modeSmooth | WorldPrimTextureAnim.modeLoop,
            face: -1,
            sizeX: 1,
            sizeY: 1,
            start: 0,
            length: 1,
            rate: 0.5
        )
        let animPrim = WorldRenderPrim(
            localId: 7001,
            name: "Ticker HUD",
            position: SIMD3<Float>(0, 0, 0),
            scale: SIMD3<Float>(0.04, 0.30, 0.10),
            parentId: 0,
            faceAppearances: [
                0: WorldPrimFaceAppearance(faceIndex: 0, textureId: UUID()),
                4: WorldPrimFaceAppearance(faceIndex: 4, textureId: UUID()),
            ],
            attachmentPoint: 35,
            textureAnim: anim,
            isHudAttachment: true
        )
        engine.syncLiveScene(
            WorldLiveSceneSnapshot(
                isConnected: true,
                prims: [animPrim],
                wornHuds: [WorldHudRef(localId: 7001, label: "Ticker HUD")]
            )
        )

        let plans = engine.hudLinksetPlans(viewportSize: SIMD2<Float>(800, 600))
        let steps = engine.hudTexAnimSteps(plans: plans, elapsedSeconds: 1.0)
        XCTAssertEqual(steps.map(\.faceIndex), [0, 4])
        XCTAssertEqual(steps[0].isolationKey, "hud-texanim-7001-0")
        XCTAssertEqual(steps[1].isolationKey, "hud-texanim-7001-4")

        let baseAppearance = WorldPrimFaceAppearance()
        let uv0 = anim.evaluateUvTransform(base: baseAppearance, elapsedSeconds: 0.0)
        let uv1 = anim.evaluateUvTransform(base: baseAppearance, elapsedSeconds: 1.0)
        XCTAssertEqual(uv0.offsetU, 0.0, accuracy: 1e-5)
        XCTAssertEqual(uv1.offsetU, 0.5, accuracy: 1e-5)
    }
}
