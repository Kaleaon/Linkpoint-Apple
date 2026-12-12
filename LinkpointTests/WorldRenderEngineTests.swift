// WorldRenderEngineTests.swift — Pure-Swift unit tests for the backend-agnostic
// `WorldRenderEngine` protocol, `BaseWorldRenderEngine`, `WorldCameraMath`,
// `WorldHudLayoutState`, `WorldProceduralGeometry`, `WorldSceneRayPicker`,
// and `WorldRenderBackendResolver`.

import Foundation
import XCTest
import simd
#if canImport(LinkpointCore)
@testable import LinkpointCore
#else
@testable import Linkpoint
#endif

final class WorldRenderEngineTests: XCTestCase {

    // MARK: - Camera Pose & Projection Math

    func testFollowCameraPoseBehindAvatar() {
        var state = CameraRigCouplingState()
        state.mode = .follow
        state.yaw = 0 // Facing +X
        state.pitch = 0.0
        state.distance = 6.0

        let avatarPos = SIMD3<Float>(128, 128, 22)
        let pose = WorldCameraMath.resolveCameraPose(
            cameraState: state,
            avatarPosition: avatarPos,
            hoverHeight: 0.25,
            fovDegrees: 60
        )

        XCTAssertEqual(pose.center.x, 128, accuracy: 1e-4)
        XCTAssertEqual(pose.center.y, 128, accuracy: 1e-4)
        XCTAssertEqual(pose.center.z, 22 + WorldCameraMath.avatarEyeHeightMeters + 0.25, accuracy: 1e-4)
        // Eye is 6 m behind center along -X
        XCTAssertEqual(pose.eye.x, 122, accuracy: 1e-4)
        XCTAssertEqual(pose.eye.y, 128, accuracy: 1e-4)
        XCTAssertEqual(pose.eye.z, pose.center.z, accuracy: 1e-4)
        XCTAssertEqual(pose.fovDegrees, 60, accuracy: 1e-4)
    }

    func testMouselookCameraPoseAtAvatarHead() {
        var state = CameraRigCouplingState()
        state.mode = .mouselook
        state.yaw = Float.pi / 2 // Facing +Y
        state.pitch = 0.0

        let avatarPos = SIMD3<Float>(100, 100, 20)
        let pose = WorldCameraMath.resolveCameraPose(
            cameraState: state,
            avatarPosition: avatarPos,
            hoverHeight: 0,
            fovDegrees: 70
        )

        XCTAssertEqual(pose.eye.x, 100, accuracy: 1e-4)
        XCTAssertEqual(pose.eye.y, 100, accuracy: 1e-4)
        XCTAssertEqual(pose.eye.z, 20 + WorldCameraMath.avatarEyeHeightMeters, accuracy: 1e-4)
        XCTAssertEqual(pose.center.x, 100, accuracy: 1e-4)
        XCTAssertEqual(pose.center.y, 101, accuracy: 1e-4)
    }

    func testViewAndPerspectiveMatricesAreFiniteAndInvertible() {
        let pose = WorldCameraMath.resolveCameraPose(
            cameraState: CameraRigCouplingState(),
            avatarPosition: SIMD3<Float>(128, 128, 22),
            hoverHeight: 0,
            fovDegrees: 60
        )
        let view = WorldCameraMath.viewMatrix(pose: pose)
        let proj = WorldCameraMath.perspectiveMatrix(fovDegrees: 60, aspect: 16.0 / 9.0)
        let vp = simd_mul(proj, view)
        let invVp = simd_inverse(vp)

        for col in 0..<4 {
            for row in 0..<4 {
                XCTAssertTrue(vp[col][row].isFinite)
                XCTAssertTrue(invVp[col][row].isFinite)
            }
        }
    }

    // MARK: - HUD Layout State (spec S18 / V12)

    func testHudScaleClampsAndResetsOnSelectionChange() {
        var layout = WorldHudLayoutState(
            wornHuds: [
                WorldHudRef(localId: 10, label: "AO HUD"),
                WorldHudRef(localId: 20, label: "Dance HUD"),
            ]
        )
        layout.selectHud(localId: 10)
        XCTAssertEqual(layout.displayedHudId, 10)
        XCTAssertEqual(layout.scale, 1.0, accuracy: 1e-5)

        layout.adjustScale(delta: 5.0)
        XCTAssertEqual(layout.scale, WorldHudLayoutState.scaleMax, accuracy: 1e-5)

        layout.adjustScale(delta: -10.0)
        XCTAssertEqual(layout.scale, WorldHudLayoutState.scaleMin, accuracy: 1e-5)

        layout.pan(deltaX: 10.0, deltaY: -10.0)
        XCTAssertEqual(layout.offsetX, WorldHudLayoutState.offsetMax, accuracy: 1e-5)
        XCTAssertEqual(layout.offsetY, -WorldHudLayoutState.offsetMax, accuracy: 1e-5)

        // Switching HUD resets scale and pan to defaults.
        layout.selectHud(localId: 20)
        XCTAssertEqual(layout.displayedHudId, 20)
        XCTAssertEqual(layout.scale, 1.0, accuracy: 1e-5)
        XCTAssertEqual(layout.offsetX, 0.0, accuracy: 1e-5)
        XCTAssertEqual(layout.offsetY, 0.0, accuracy: 1e-5)
    }

    // MARK: - Procedural Geometry & Ray Picking

    func testTerrainAndCubeGeometryAreNonEmptyAndValid() {
        let terrain = WorldProceduralGeometry.buildTerrainMesh(cellsPerSide: 8)
        XCTAssertEqual(terrain.vertices.count, 9 * 9)
        XCTAssertEqual(terrain.indices.count, 8 * 8 * 6)
        for idx in terrain.indices {
            XCTAssertLessThan(Int(idx), terrain.vertices.count)
        }

        let cube = WorldProceduralGeometry.buildUnitCube()
        XCTAssertEqual(cube.vertices.count, 24)
        XCTAssertEqual(cube.indices.count, 36)
        for idx in cube.indices {
            XCTAssertLessThan(Int(idx), cube.vertices.count)
        }
    }

    func testRayPickerHitsCenterPrim() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        let prim = WorldRenderPrim(
            localId: 42,
            name: "Target Crate",
            position: SIMD3<Float>(138, 128, engine.avatarPosition.z + WorldCameraMath.avatarEyeHeightMeters),
            scale: SIMD3<Float>(2, 2, 2)
        )
        engine.syncScene(prims: [prim], wornHuds: [])
        engine.cameraState.mode = .mouselook
        engine.cameraState.yaw = 0
        engine.cameraState.pitch = 0

        let hit = engine.pickObject(
            at: SIMD2<Float>(200, 150),
            viewportSize: SIMD2<Float>(400, 300)
        )
        XCTAssertNotNil(hit)
        XCTAssertEqual(hit?.localId, 42)
        XCTAssertEqual(hit?.label, "Target Crate")
        XCTAssertEqual(hit?.isHudPrim, false)
    }

    // MARK: - BaseWorldRenderEngine Protocol & Movement Coupling

    func testProtocolConformanceAndMovementIntegration() {
        let engine: WorldRenderEngine = BaseWorldRenderEngine(backend: .metalReduced)
        XCTAssertEqual(engine.backend, .metalReduced)
        XCTAssertFalse(engine.isRunning)

        engine.start()
        XCTAssertTrue(engine.isRunning)

        let startX = engine.avatarPosition.x
        let forwardLocomotion = MovementLocomotionState(forward: 1, strafe: 0, up: 0, turn: 0, isFlying: false, isRunning: false)
        engine.updateMovementStep(locomotion: forwardLocomotion, dt: 0.1)
        XCTAssertGreaterThan(engine.avatarPosition.x, startX)

        let startYaw = engine.avatarYaw
        engine.orbitByYaw(0.28)
        XCTAssertEqual(engine.avatarYaw, CameraRigCouplingPolicy.wrapAngle(startYaw + 0.28), accuracy: 1e-4)

        engine.isFlying = true
        let startZ = engine.avatarPosition.z
        let flyUp = MovementLocomotionState(forward: 0, strafe: 0, up: 1, turn: 0, isFlying: true, isRunning: false)
        engine.updateMovementStep(locomotion: flyUp, dt: 0.1)
        XCTAssertGreaterThan(engine.avatarPosition.z, startZ)

        let snap = engine.diagnosticsSnapshot
        XCTAssertEqual(snap.engineLabel, RenderBackend.metalReduced.shortLabel)
        XCTAssertGreaterThan(snap.drawn, 0)

        engine.pauseForBackground()
        XCTAssertFalse(engine.isRunning)
        engine.resumeFromBackground()
        XCTAssertTrue(engine.isRunning)
        engine.tearDown()
        XCTAssertFalse(engine.isRunning)
    }

    func testWorldDragCouplesAvatarYawAndPansHudWhenShown() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        var coupledYaws: [Float] = []
        engine.onCoupledAvatarYawChanged = { coupledYaws.append($0) }

        engine.handleWorldDrag(deltaX: 25, deltaY: 0)
        XCTAssertFalse(coupledYaws.isEmpty)

        // When a HUD is displayed, drag pans the HUD and leaves camera yaw unchanged.
        let yawBeforeHud = engine.cameraState.yaw
        engine.syncScene(prims: [], wornHuds: [WorldHudRef(localId: 77, label: "Menu HUD")])
        engine.selectHud(localId: 77)
        engine.handleWorldDrag(deltaX: 40, deltaY: -20)
        XCTAssertEqual(engine.cameraState.yaw, yawBeforeHud, accuracy: 1e-5)
        XCTAssertNotEqual(engine.hudLayout.offsetX, 0)
    }

    // MARK: - Backend Resolver

    func testMetalKitBackendResolverHandlesPreFlightFallback() {
        let preMetal3 = MetalCapability(deviceAvailable: true, deviceName: "Old GPU", supportsMetal3Features: false)
        let resolved = WorldRenderBackendResolver.resolveForMetalKit(requested: .metal, capability: preMetal3)
        XCTAssertEqual(resolved.backend, .metalReduced)
        XCTAssertTrue(resolved.status.fallbackOccurred)
        XCTAssertTrue(resolved.status.showFallbackBanner)

        let metal3 = MetalCapability(deviceAvailable: true, deviceName: "Apple A17 Pro", supportsMetal3Features: true)
        let filamentResolved = WorldRenderBackendResolver.resolveForMetalKit(requested: .metal, capability: metal3)
        XCTAssertEqual(filamentResolved.backend, .metal)
        XCTAssertFalse(filamentResolved.status.fallbackOccurred)
        XCTAssertFalse(filamentResolved.status.showFallbackBanner)

        let reduced = WorldRenderBackendResolver.resolveForMetalKit(requested: .metalReduced, capability: metal3)
        XCTAssertEqual(reduced.backend, .metalReduced)
        XCTAssertFalse(reduced.status.fallbackOccurred)
    }
}
