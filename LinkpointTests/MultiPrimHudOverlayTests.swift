// LinkpointCore unit tests for multi-prim HUD ingestion, UnifiedHudPresentationPolicy wiring,
// per-prim HUD ray picking (child prims, face, UV/ST), safe-area projection parity,
// hovertext labels, snapshot suppression, and animated HUD textures.

import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class MultiPrimHudOverlayTests: XCTestCase {
    // MARK: - Multi-Prim HUD Snapshot Ingestion

    func testMultiPrimHudSnapshotIngestsRootAndChildPrimsIntoLinkset() throws {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let rootTex = UUID()
        let childFace2Tex = UUID()

        let hudRoot = WorldRenderPrim(
            localId: 500,
            name: "Applier HUD Root",
            hoverText: "Body Applier",
            position: SIMD3<Float>(0.0, 0.0, 0.0),
            scale: SIMD3<Float>(0.02, 0.30, 0.40),
            parentId: 10,
            defaultTextureId: rootTex,
            faceAppearances: [
                4: WorldPrimFaceAppearance(faceIndex: 4, textureId: rootTex, fullbright: true),
            ],
            attachmentPoint: 35 // HUD Center
        )
        let buttonChild = WorldRenderPrim(
            localId: 501,
            name: "Alpha Zone Button",
            hoverText: "Toggle Torso",
            position: SIMD3<Float>(-0.02, 0.08, 0.10),
            scale: SIMD3<Float>(0.01, 0.08, 0.06),
            parentId: 500,
            faceAppearances: [
                4: WorldPrimFaceAppearance(faceIndex: 4, textureId: childFace2Tex, fullbright: true),
            ],
            attachmentPoint: 35
        )
        let worldCube = WorldRenderPrim(
            localId: 900,
            name: "World Cube",
            position: SIMD3<Float>(128, 128, 22),
            scale: SIMD3<Float>(1, 1, 1),
            attachmentPoint: 0
        )

        let snapshot = WorldLiveSceneSnapshot(
            sceneVersion: 1,
            isConnected: true,
            prims: [hudRoot, buttonChild, worldCube],
            wornHuds: [WorldHudRef(localId: 500, label: "Body Applier")],
            hudTextureIds: [500: rootTex],
            selfAvatarLocalId: 10
        )
        engine.syncLiveScene(snapshot)

        XCTAssertTrue(engine.hasVisibleHuds)
        XCTAssertEqual(engine.hudLinksets.count, 1)
        let linkset = try XCTUnwrap(engine.hudLinksets.first)
        XCTAssertEqual(linkset.rootLocalId, 500)
        XCTAssertEqual(linkset.attachmentPoint, 35)
        XCTAssertEqual(linkset.prims.count, 2)
        XCTAssertEqual(Set(linkset.prims.map(\.localId)), [500, 501])
        XCTAssertEqual(linkset.prims.first { $0.localId == 501 }?.faceAppearances[4]?.textureId, childFace2Tex)
        XCTAssertLessThan(linkset.extents.min.x, -0.02)
        XCTAssertGreaterThan(linkset.extents.max.z, 0.19)
    }

    func testDetachedHudIsRemovedFromLinksetsAndVisibility() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        let root = WorldRenderPrim(
            localId: 600,
            name: "Dance HUD",
            position: SIMD3<Float>(0, 0, 0),
            scale: SIMD3<Float>(0.02, 0.2, 0.2),
            attachmentPoint: 34 // HUD Top Left
        )
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 1,
            isConnected: true,
            prims: [root],
            wornHuds: [WorldHudRef(localId: 600, label: "Dance HUD")]
        ))
        XCTAssertTrue(engine.hasVisibleHuds)

        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 2,
            isConnected: true,
            prims: [],
            wornHuds: []
        ))
        XCTAssertFalse(engine.hasVisibleHuds)
        XCTAssertTrue(engine.hudLinksets.isEmpty)
        XCTAssertTrue(engine.hudVisibilityState.visibleIds.isEmpty)
    }

    // MARK: - Per-Prim Ray Picking (Child Prim, Face, UV/ST, Stereo Guard)

    func testPickRayHitsChildPrimWithExactLocalIdFaceAndUvSt() throws {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let viewport = SIMD2<Float>(1000, 1000)

        let rootPrim = WorldRenderPrim(
            localId: 700,
            name: "HUD Panel",
            position: SIMD3<Float>(0.02, 0.0, 0.0),
            scale: SIMD3<Float>(0.02, 0.40, 0.40),
            attachmentPoint: 35 // HUD Center (anchorY=0, anchorZ=0)
        )
        let childButton = WorldRenderPrim(
            localId: 701,
            name: "Red Button",
            position: SIMD3<Float>(-0.02, 0.10, 0.05),
            scale: SIMD3<Float>(0.02, 0.10, 0.10),
            parentId: 700,
            attachmentPoint: 35
        )
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 1,
            isConnected: true,
            prims: [rootPrim, childButton],
            wornHuds: [WorldHudRef(localId: 700, label: "HUD Panel")]
        ))

        let plans = engine.visibleHudRenderPlans(viewportSize: viewport, elapsedSeconds: 0)
        XCTAssertEqual(plans.count, 1)
        let matrix = plans[0].fitMatrix

        // Project a point on the front face (-X) of `childButton` offset slightly from center.
        let targetHudPt = UnifiedHudPresentationPolicy.Vec3(x: -0.03, y: 0.125, z: 0.075)
        let projected = UnifiedHudPresentationPolicy.project(targetHudPt, matrix: matrix)
        let screenX = Float((projected.x + 1.0) * 0.5 * Double(viewport.x))
        let screenY = Float((1.0 - projected.y) * 0.5 * Double(viewport.y))

        let hit = engine.pickObject(at: SIMD2<Float>(screenX, screenY), viewportSize: viewport)
        let unwrapped = try XCTUnwrap(hit)
        XCTAssertTrue(unwrapped.isHudPrim)
        XCTAssertEqual(unwrapped.localId, 701)
        // Ray travels in +X so it hits the -X face (SL box face 4).
        XCTAssertEqual(unwrapped.face, 4)
        // Local y = +0.025 on halfExtent 0.05 -> ny = 0.75 -> u = 1 - ny = 0.25
        // Local z = +0.025 on halfExtent 0.05 -> nz = 0.75 -> v = nz = 0.75
        XCTAssertEqual(unwrapped.uv.x, 0.25, accuracy: 0.02)
        XCTAssertEqual(unwrapped.uv.y, 0.75, accuracy: 0.02)
        XCTAssertEqual(unwrapped.st, unwrapped.uv)
    }

    func testStereoPreviewBlocksHudPickAndFallsThroughToWorld() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let viewport = SIMD2<Float>(1000, 1000)

        let rootPrim = WorldRenderPrim(
            localId: 710,
            name: "Center HUD",
            position: SIMD3<Float>(0, 0, 0),
            scale: SIMD3<Float>(0.02, 0.40, 0.40),
            attachmentPoint: 35
        )
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 1,
            isConnected: true,
            prims: [rootPrim],
            wornHuds: [WorldHudRef(localId: 710, label: "Center HUD")]
        ))

        // Normal mode hits the HUD at viewport center.
        let hudHit = engine.pickObject(at: SIMD2<Float>(500, 500), viewportSize: viewport)
        XCTAssertEqual(hudHit?.isHudPrim, true)
        XCTAssertEqual(hudHit?.localId, 710)

        // Stereo preview routes touches past HUDs to the 3D world.
        engine.stereoPreviewEnabled = true
        let stereoHit = engine.pickObject(at: SIMD2<Float>(500, 500), viewportSize: viewport)
        XCTAssertNotEqual(stereoHit?.isHudPrim, true)
    }

    // MARK: - Safe-Area Projection Parity, Hovertext & Snapshot Suppression

    func testSafeAreaPaddingShiftsTopLeftHudProjectionPickAndHoverLabelsInSync() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let viewport = SIMD2<Float>(1200, 800)
        engine.hudSafeAreaInsets = WorldHudSafeAreaInsets(top: 60, bottom: 34, leading: 48, trailing: 48)

        let topLeftHud = WorldRenderPrim(
            localId: 800,
            name: "TopLeft HUD",
            hoverText: "Status Ready",
            hoverTextAlpha: 1.0,
            position: SIMD3<Float>(0.0, -0.05, -0.05),
            scale: SIMD3<Float>(0.02, 0.10, 0.10),
            attachmentPoint: 34 // HUD Top Left (anchorY=+1, anchorZ=+1)
        )
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 1,
            isConnected: true,
            prims: [topLeftHud],
            wornHuds: [WorldHudRef(localId: 800, label: "TopLeft HUD")]
        ))

        let plans = engine.visibleHudRenderPlans(viewportSize: viewport, elapsedSeconds: 0)
        XCTAssertEqual(plans.count, 1)
        let plan = plans[0]
        XCTAssertGreaterThan(plan.paddingH, 0)
        XCTAssertGreaterThan(plan.paddingTop, 0)

        // Project prim center via fitMatrix and verify pickObject hits the exact same point.
        let aspect = Double(viewport.x / viewport.y)
        let projected = UnifiedHudPresentationPolicy.project(
            UnifiedHudPresentationPolicy.Vec3(x: 0.0, y: -0.05, z: -0.05),
            matrix: plan.fitMatrix
        )
        let screenX = Float(((projected.x / aspect) + 1.0) * 0.5 * Double(viewport.x))
        let screenY = Float((1.0 - projected.y) * 0.5 * Double(viewport.y))

        let hit = engine.pickObject(at: SIMD2<Float>(screenX, screenY), viewportSize: viewport)
        XCTAssertEqual(hit?.isHudPrim, true)
        XCTAssertEqual(hit?.localId, 800)

        // Projected hover label stays within safe area top inset.
        let labels = engine.projectedHudHoverLabels(viewportSize: viewport)
        XCTAssertEqual(labels.count, 1)
        XCTAssertEqual(labels[0].text, "Status Ready")
        XCTAssertGreaterThanOrEqual(labels[0].screenY, 60.0)
    }

    func testSnapshotSuppressionHidesAndRestoresOnlyStillWornHuds() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let hudA = WorldRenderPrim(
            localId: 810,
            name: "HUD A",
            position: .zero,
            scale: SIMD3<Float>(0.02, 0.2, 0.2),
            attachmentPoint: 35
        )
        let hudB = WorldRenderPrim(
            localId: 811,
            name: "HUD B",
            position: .zero,
            scale: SIMD3<Float>(0.02, 0.2, 0.2),
            attachmentPoint: 32
        )
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 1,
            isConnected: true,
            prims: [hudA, hudB],
            wornHuds: [
                WorldHudRef(localId: 810, label: "HUD A"),
                WorldHudRef(localId: 811, label: "HUD B"),
            ]
        ))
        XCTAssertTrue(engine.hasVisibleHuds)

        let token = engine.suppressHudsTemporarilyForSnapshot()
        XCTAssertFalse(engine.hasVisibleHuds)

        // Detach HUD B while suppressed.
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 2,
            isConnected: true,
            prims: [hudA],
            wornHuds: [WorldHudRef(localId: 810, label: "HUD A")]
        ))
        XCTAssertFalse(engine.hasVisibleHuds)

        let outcome = engine.restoreHudsAfterSnapshot(token)
        XCTAssertEqual(outcome, .restored(visibleIds: [810], activeEditHudId: nil))
        XCTAssertTrue(engine.hasVisibleHuds)
        XCTAssertEqual(engine.hudVisibilityState.visibleIds, [810])
    }

    // MARK: - Animated HUD Textures

    func testAnimatedHudTextureGeneratesTexAnimStepsAndEvaluatesUvOffset() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let anim = WorldPrimTextureAnim(
            mode: WorldPrimTextureAnim.modeAnimOn | WorldPrimTextureAnim.modeSmooth | WorldPrimTextureAnim.modeLoop,
            face: 4,
            sizeX: 1,
            sizeY: 1,
            start: 0,
            length: 0,
            rate: 0.5
        )
        let animHud = WorldRenderPrim(
            localId: 820,
            name: "Scrolling HUD",
            position: .zero,
            scale: SIMD3<Float>(0.02, 0.2, 0.2),
            faceAppearances: [4: WorldPrimFaceAppearance(faceIndex: 4, offsetU: 0.1)],
            textureAnim: anim,
            attachmentPoint: 35
        )
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 1,
            isConnected: true,
            prims: [animHud],
            wornHuds: [WorldHudRef(localId: 820, label: "Scrolling HUD")]
        ))

        let plans = engine.visibleHudRenderPlans(viewportSize: SIMD2<Float>(800, 600), elapsedSeconds: 2.0)
        XCTAssertEqual(plans.count, 1)
        XCTAssertEqual(plans[0].texAnimSteps.count, 1)
        XCTAssertEqual(plans[0].texAnimSteps[0].faceIndex, 4)

        let uv = anim.evaluateUvTransform(elapsedSeconds: 2.0, base: animHud.appearance(forFace: 4))
        XCTAssertEqual(uv.offsetU, 1.1, accuracy: 1e-4)
    }

    // MARK: - Tap-to-Front Promotion & Touch Position Projection

    func testPickHudPrimPopulatesHudRootLocalIdAndAspectScaledTouchPosition() throws {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let viewport = SIMD2<Float>(1600, 900)
        let aspect = Double(viewport.x / viewport.y)

        let hudRoot = WorldRenderPrim(
            localId: 910,
            name: "TopLeft Root",
            position: SIMD3<Float>(0.02, 0.0, 0.0),
            scale: SIMD3<Float>(0.02, 0.30, 0.30),
            attachmentPoint: 34 // HUD Top Left (anchorY = +1, anchorZ = +1)
        )
        let hudChild = WorldRenderPrim(
            localId: 911,
            name: "TopLeft Button",
            position: SIMD3<Float>(-0.02, -0.05, -0.04),
            scale: SIMD3<Float>(0.02, 0.10, 0.10),
            parentId: 910,
            attachmentPoint: 34
        )
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 1,
            isConnected: true,
            prims: [hudRoot, hudChild],
            wornHuds: [WorldHudRef(localId: 910, label: "TopLeft Root")]
        ))

        let plans = engine.visibleHudRenderPlans(viewportSize: viewport, elapsedSeconds: 0)
        XCTAssertEqual(plans.count, 1)
        let targetLocal = UnifiedHudPresentationPolicy.Vec3(x: -0.03, y: -0.05, z: -0.04)
        let projected = UnifiedHudPresentationPolicy.project(targetLocal, matrix: plans[0].fitMatrix)
        let screenX = Float(((projected.x / aspect) + 1.0) * 0.5 * Double(viewport.x))
        let screenY = Float((1.0 - projected.y) * 0.5 * Double(viewport.y))

        let hit = try XCTUnwrap(engine.pickObject(at: SIMD2<Float>(screenX, screenY), viewportSize: viewport))
        XCTAssertTrue(hit.isHudPrim)
        XCTAssertEqual(hit.localId, 911)
        XCTAssertEqual(hit.hudRootLocalId, 910)

        let touchPos = try XCTUnwrap(hit.hudTouchPosition)
        XCTAssertTrue(touchPos.x.isFinite && touchPos.y.isFinite && touchPos.z.isFinite)
        XCTAssertEqual(touchPos.x, 0, accuracy: 1e-4)
        XCTAssertEqual(Double(touchPos.y), 1.0 * aspect + targetLocal.y, accuracy: 1e-3)
        XCTAssertEqual(Double(touchPos.z), 1.0 + targetLocal.z, accuracy: 1e-3)
    }

    func testBringHudToFrontAndSelectHudUpdateZOrderAndPickPriority() throws {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let viewport = SIMD2<Float>(1000, 1000)

        let backHud = WorldRenderPrim(
            localId: 920,
            name: "Back HUD",
            position: .zero,
            scale: SIMD3<Float>(0.02, 0.40, 0.40),
            attachmentPoint: 35 // HUD Center
        )
        let frontHud = WorldRenderPrim(
            localId: 921,
            name: "Front HUD",
            position: .zero,
            scale: SIMD3<Float>(0.02, 0.40, 0.40),
            attachmentPoint: 35 // Overlapping HUD Center
        )
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 1,
            isConnected: true,
            prims: [backHud, frontHud],
            wornHuds: [
                WorldHudRef(localId: 920, label: "Back HUD"),
                WorldHudRef(localId: 921, label: "Front HUD"),
            ]
        ))

        XCTAssertEqual(engine.hudVisibilityState.visibleIds, [920, 921])
        XCTAssertEqual(engine.hudVisibilityState.frontHudId, 921)
        let initialHit = try XCTUnwrap(engine.pickObject(at: SIMD2<Float>(500, 500), viewportSize: viewport))
        XCTAssertEqual(initialHit.hudRootLocalId, 921)

        // Promote back HUD to front.
        engine.bringHudToFront(localId: 920)
        XCTAssertEqual(engine.hudVisibilityState.visibleIds, [921, 920])
        XCTAssertEqual(engine.hudVisibilityState.frontHudId, 920)

        let reorderedPlans = engine.visibleHudRenderPlans(viewportSize: viewport, elapsedSeconds: 0)
        XCTAssertEqual(reorderedPlans.map(\.linkset.rootLocalId), [921, 920])
        XCTAssertLessThan(reorderedPlans[0].zOffset, reorderedPlans[1].zOffset)

        let promotedHit = try XCTUnwrap(engine.pickObject(at: SIMD2<Float>(500, 500), viewportSize: viewport))
        XCTAssertEqual(promotedHit.hudRootLocalId, 920)

        // Selecting the background HUD promotes it to front as well.
        engine.selectHud(localId: 921)
        XCTAssertEqual(engine.hudVisibilityState.visibleIds, [920, 921])
        XCTAssertEqual(engine.hudVisibilityState.frontHudId, 921)
    }
}
