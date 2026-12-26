// WorldRenderEngineTests.swift — Pure-Swift unit tests for the backend-agnostic
// `WorldRenderEngine` protocol, `BaseWorldRenderEngine`, `WorldCameraMath`,
// `WorldHudLayoutState`, `WorldProceduralGeometry`, `WorldSceneRayPicker`,
// and `WorldRenderBackendResolver`.

import Foundation
import Observation
import simd
import XCTest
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

        for col in 0 ..< 4 {
            for row in 0 ..< 4 {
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

    // MARK: - Camera pose orbit & pinch clamping

    func testCameraOrbitUpdatesYawAndClampsPitch() {
        var pose = WorldOrbitCameraPose.default
        let initialYaw = pose.yawRadians
        pose.applyOrbitDelta(dxPoints: 100, dyPoints: 0)
        XCTAssertLessThan(pose.yawRadians, initialYaw)

        pose.applyOrbitDelta(dxPoints: 0, dyPoints: 10_000)
        XCTAssertEqual(pose.pitchRadians, WorldOrbitCameraPose.maxPitchRadians, accuracy: 1e-5)

        pose.applyOrbitDelta(dxPoints: 0, dyPoints: -20_000)
        XCTAssertEqual(pose.pitchRadians, WorldOrbitCameraPose.minPitchRadians, accuracy: 1e-5)
    }

    func testCameraPinchZoomClampsToAccessibilityLimits() {
        var pose = WorldOrbitCameraPose.default
        pose.applyPinchScale(2.0)
        XCTAssertEqual(pose.distanceMeters, 3.0, accuracy: 1e-4)

        pose.applyPinchScale(100.0)
        XCTAssertEqual(pose.distanceMeters, WorldOrbitCameraPose.minDistanceMeters, accuracy: 1e-4)

        pose.applyPinchScale(0.01)
        XCTAssertEqual(pose.distanceMeters, WorldOrbitCameraPose.maxDistanceMeters, accuracy: 1e-4)
    }

    // MARK: - Quality tier resolution (.metal vs .metalReduced)

    func testFullMetalQualityEnablesPbrShadowsAndGlow() {
        let cfg = WorldRenderQualityConfig.resolve(
            backend: .metal,
            drawDistanceMeters: 256,
            shadowDetail: 2,
            glowOn: true
        )
        XCTAssertEqual(cfg.backend, .metal)
        XCTAssertEqual(cfg.resolutionScale, 1.0, accuracy: 1e-5)
        XCTAssertTrue(cfg.sunShadowsEnabled)
        XCTAssertTrue(cfg.spotShadowsEnabled)
        XCTAssertEqual(cfg.sunShadowCascades, 4)
        XCTAssertTrue(cfg.glowEnabled)
        XCTAssertTrue(cfg.postProcessingEnabled)
        XCTAssertTrue(cfg.fxaaEnabled)
    }

    func testReducedMetalQualityDisablesShadowsGlowAndScalesDown() {
        let cfg = WorldRenderQualityConfig.resolve(
            backend: .metalReduced,
            drawDistanceMeters: 256,
            shadowDetail: 2,
            glowOn: true
        )
        XCTAssertEqual(cfg.backend, .metalReduced)
        XCTAssertLessThan(cfg.resolutionScale, 1.0)
        XCTAssertFalse(cfg.sunShadowsEnabled)
        XCTAssertFalse(cfg.spotShadowsEnabled)
        XCTAssertEqual(cfg.sunShadowCascades, 1)
        XCTAssertFalse(cfg.glowEnabled)
        XCTAssertFalse(cfg.postProcessingEnabled)
        XCTAssertFalse(cfg.fxaaEnabled)
        XCTAssertLessThanOrEqual(cfg.drawDistanceMeters, 128.0)
    }

    // MARK: - .filamat binary chunk parser & FilamentVersion.canLoad(materialVersion:)

    private func makeSyntheticFilamat(version: UInt32, featureLevel: UInt8 = 1, name: String = "prim_lit") -> Data {
        var data = Data()
        // MAT_VERS ("SREV_TAM")
        data.append(contentsOf: "SREV_TAM".utf8)
        var verSize = UInt32(4).littleEndian
        data.append(Data(bytes: &verSize, count: 4))
        var verVal = version.littleEndian
        data.append(Data(bytes: &verVal, count: 4))

        // MAT_FEAT ("TAEF_TAM")
        data.append(contentsOf: "TAEF_TAM".utf8)
        var featSize = UInt32(1).littleEndian
        data.append(Data(bytes: &featSize, count: 4))
        data.append(featureLevel)

        // MAT_NAME ("EMAN_TAM")
        data.append(contentsOf: "EMAN_TAM".utf8)
        let nameBytes = Data(name.utf8) + Data([0])
        var nameSize = UInt32(nameBytes.count).littleEndian
        data.append(Data(bytes: &nameSize, count: 4))
        data.append(nameBytes)
        return data
    }

    func testMaterialPackageValidatorAcceptsVersion81() throws {
        let blob = makeSyntheticFilamat(version: 81, featureLevel: 1, name: "prim_lit")
        let meta = try FilamentMaterialPackageValidator.validate(blob, resourceName: "prim_lit")
        XCTAssertEqual(meta.materialVersion, 81)
        XCTAssertEqual(meta.featureLevel, 1)
        XCTAssertEqual(meta.materialName, "prim_lit")
        XCTAssertTrue(FilamentVersion.canLoad(materialVersion: meta.materialVersion))
    }

    func testMaterialPackageValidatorRejectsVersion53AndVersion80() {
        for badVersion: UInt32 in [53, 80, 0] {
            let blob = makeSyntheticFilamat(version: badVersion, name: "flat")
            XCTAssertThrowsError(try FilamentMaterialPackageValidator.validate(blob, resourceName: "flat")) { err in
                XCTAssertEqual(
                    err as? FilamentMaterialError,
                    .incompatibleVersion(name: "flat", found: Int(badVersion), expected: 81)
                )
            }
        }
    }

    func testMaterialPackageValidatorRejectsTruncatedData() {
        XCTAssertThrowsError(try FilamentMaterialPackageValidator.validate(Data([1, 2, 3]), resourceName: "broken")) { err in
            XCTAssertEqual(err as? FilamentMaterialError, .truncatedHeader("broken"))
        }
    }

    func testAll13RequiredMaterialNamesArePinned() {
        let expected: Set<String> = [
            "clouds", "flat", "particle", "particle_add", "prim", "prim_blend",
            "prim_lit", "prim_lit_blend", "prim_lit_mask", "sky", "stars", "terrain", "underwater", "water",
        ]
        XCTAssertEqual(Set(FilamentMaterialPackageValidator.requiredMaterialNames), expected)
        XCTAssertEqual(FilamentMaterialPackageValidator.requiredMaterialNames.count, 14)
    }

    func testBundled13MetalFilamatFilesAreAllVersion81() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let materialsDir = repoRoot.appendingPathComponent("Linkpoint/Materials")
        // Verify on-disk compiled Metal .filamat files when running from the source checkout.
        guard FileManager.default.fileExists(atPath: materialsDir.path) else {
            return
        }
        for name in FilamentMaterialPackageValidator.requiredMaterialNames {
            let url = materialsDir.appendingPathComponent("\(name).filamat")
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "Missing \(name).filamat")
            let data = try Data(contentsOf: url)
            let meta = try FilamentMaterialPackageValidator.validate(data, resourceName: name)
            XCTAssertEqual(meta.materialVersion, FilamentVersion.targetMaterialVersion, "\(name).filamat must be v81")
            XCTAssertTrue(FilamentVersion.canLoad(materialVersion: meta.materialVersion))
            XCTAssertGreaterThan(meta.byteCount, 1024, "\(name).filamat unexpectedly small")
        }
    }

    // MARK: - Diagnostics snapshot integration

    func testFrameDiagnosticsBuildsSceneDiagnosticsSnapshot() {
        let diag = WorldFrameDiagnostics(
            backend: .metal,
            drawnRecords: [
                DiagnosticDrawnRecord(localId: 1, geometryKind: "terrain", meshLod: nil, skinningMode: "none", faceCount: 1),
                DiagnosticDrawnRecord(localId: 2, geometryKind: "prim", meshLod: "HIGH", skinningMode: "none", faceCount: 6),
            ],
            objectsInRegion: 10,
            culled: 8,
            avatars: 1,
            jellyDolls: 0,
            fps: 60,
            vramUsedMb: 96,
            totalFramesRendered: 120,
            activeMaterialInstances: 4,
            pipelineTelemetry: nil
        )
        let snapshot = diag.toSceneDiagnosticsSnapshot()
        XCTAssertEqual(snapshot.engineLabel, "Metal")
        XCTAssertEqual(snapshot.drawn, 2)
        XCTAssertEqual(snapshot.objectsInRegion, 10)
        XCTAssertEqual(snapshot.fps, 60)
        XCTAssertEqual(snapshot.vramUsedMb, 96)
        XCTAssertEqual(snapshot.statsStrip, "[Metal] 2/10 objs · 60 fps · 96MB")
    }

    func testMetalKitBackendResolverRunsFullMetalOnMetal3WithoutFallback() {
        let metal3 = MetalCapability(deviceAvailable: true, deviceName: "Apple A17 Pro", supportsMetal3Features: true)
        let resolved = WorldRenderBackendResolver.resolveForMetalKit(requested: .metal, capability: metal3)
        XCTAssertEqual(resolved.backend, .metal)
        XCTAssertEqual(resolved.status.activeBackend, .metal)
        XCTAssertFalse(resolved.status.fallbackOccurred)
        XCTAssertFalse(resolved.status.showFallbackBanner)
        XCTAssertNil(resolved.status.fallbackReason)

        let preMetal3 = MetalCapability(deviceAvailable: true, deviceName: "Apple A12", supportsMetal3Features: false)
        let downgraded = WorldRenderBackendResolver.resolveForMetalKit(requested: .metal, capability: preMetal3)
        XCTAssertEqual(downgraded.backend, .metalReduced)
        XCTAssertEqual(downgraded.status.activeBackend, .metalReduced)
        XCTAssertTrue(downgraded.status.fallbackOccurred)
        XCTAssertNotNil(downgraded.status.fallbackReason)
        XCTAssertTrue(downgraded.status.showFallbackBanner)
    }

    // MARK: - Live Session Scene Sync & Starter Cube Removal

    func testConnectedLiveSceneWithZeroPrimsRemovesStarterCubes() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        XCTAssertFalse(engine.hasLiveSceneSnapshot)
        XCTAssertFalse(engine.scenePrims.isEmpty)

        let emptyConnected = WorldLiveSceneSnapshot(
            isConnected: true,
            prims: [],
            wornHuds: [],
            terrainHeights: [],
            waterState: .default
        )
        engine.syncLiveScene(emptyConnected)

        XCTAssertTrue(engine.hasLiveSceneSnapshot)
        XCTAssertTrue(engine.scenePrims.isEmpty)
        XCTAssertEqual(engine.diagnosticsSnapshot.drawn, 0)
    }

    func testWaterStateAndWaterPrimsSyncIntoEngine() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let customWater = WorldWaterSurfaceState(
            waterHeight: 24.5,
            fogColor: SIMD3<Float>(0.1, 0.3, 0.5),
            fogDensity: 0.25,
            blurMultiplier: 0.06,
            waveDir1: SIMD2<Float>(0.8, 0.2),
            waveDir2: SIMD2<Float>(-0.2, 0.7)
        )
        let waterId = UUID()
        let hudTexId = UUID()
        let waterPrim = WorldRenderPrim(
            localId: 901,
            name: "Pond Water",
            position: SIMD3<Float>(128, 128, 25),
            scale: SIMD3<Float>(8, 8, 0.2),
            fullId: waterId,
            isWaterPrim: true
        )
        let waterSurface = WorldWaterPrimSurface(
            localId: 901,
            fullId: waterId,
            waterHeight: 25.0,
            positions: [124, 124, 25, 132, 124, 25, 132, 132, 25, 124, 132, 25],
            indices: [0, 1, 2, 0, 2, 3]
        )
        let snapshot = WorldLiveSceneSnapshot(
            isConnected: true,
            prims: [waterPrim],
            wornHuds: [WorldHudRef(localId: 77, label: "Live HUD")],
            hudTextureIds: [77: hudTexId],
            terrainHeights: [],
            waterState: customWater,
            waterPrims: [waterSurface],
            animeshRecords: [WorldAnimeshRecord(objectId: waterId.uuidString, rootLocalId: 500, rigResolved: true)]
        )

        engine.syncLiveScene(snapshot)
        XCTAssertEqual(engine.waterState.waterHeight, 24.5, accuracy: 1e-4)
        XCTAssertEqual(engine.waterPrims.count, 1)
        XCTAssertEqual(engine.scenePrims.count, 1)
        XCTAssertEqual(engine.scenePrims.first?.isWaterPrim, true)
        XCTAssertEqual(engine.hudTextureIds[77], hudTexId)
        XCTAssertEqual(engine.animeshRecords.count, 1)
    }

    // MARK: - Dynamic Heightfield Terrain

    func testHeightfieldTerrainSamplesAndBuildsDynamicElevations() throws {
        var heights = [Float](repeating: 20.0, count: 16)
        for y in 0 ..< 4 {
            for x in 0 ..< 4 {
                heights[y * 4 + x] = 20.0 + Float(x) * 2.0 + Float(y) * 4.0
            }
        }

        let lowCorner = WorldProceduralGeometry.sampleHeightfield(heights: heights, x: 0, y: 0) ?? -1
        let highCorner = WorldProceduralGeometry.sampleHeightfield(heights: heights, x: 256, y: 256) ?? -1
        XCTAssertEqual(lowCorner, 20.0, accuracy: 1e-3)
        XCTAssertEqual(highCorner, 38.0, accuracy: 1e-3)
        XCTAssertGreaterThan(highCorner, lowCorner)

        let mesh = try XCTUnwrap(WorldProceduralGeometry.buildHeightfieldTerrainMesh(heights: heights, maxCellsPerSide: 8))
        XCTAssertEqual(mesh.vertices.count, 4 * 4)
        XCTAssertEqual(mesh.indices.count, 3 * 3 * 6)
        let zValues: [Float] = mesh.vertices.map { $0.position.z }
        let minZ: Float = zValues.min() ?? 0
        let maxZ: Float = zValues.max() ?? 0
        XCTAssertGreaterThan(maxZ - minZ, 10.0)
        for vertex in mesh.vertices {
            XCTAssertGreaterThanOrEqual(vertex.uv.x, 0)
            XCTAssertLessThanOrEqual(vertex.uv.x, 1)
            XCTAssertGreaterThanOrEqual(vertex.uv.y, 0)
            XCTAssertLessThanOrEqual(vertex.uv.y, 1)
        }

        // Larger 16x16 heightfield downsamples cleanly to maxCellsPerSide = 8.
        let largeHeights = [Float](repeating: 25.0, count: 16 * 16)
        let largeMesh = try XCTUnwrap(WorldProceduralGeometry.buildHeightfieldTerrainMesh(heights: largeHeights, maxCellsPerSide: 8))
        XCTAssertEqual(largeMesh.vertices.count, 9 * 9)
        XCTAssertEqual(largeMesh.indices.count, 8 * 8 * 6)
    }

    // MARK: - Per-Prim Geometry Builder (PrimVolume + WaterPrimMeshSupply)

    func testPrimGeometryBuilderGeneratesDistinctShapesAndUsesCachedMesh() {
        var boxParams = PrimParams()
        boxParams.profileCurve = 1 // square
        boxParams.pathCurve = 0x10 // line

        var cylParams = PrimParams()
        cylParams.profileCurve = 0 // circle
        cylParams.pathCurve = 0x10 // line

        var sphereParams = PrimParams()
        sphereParams.profileCurve = 5 // half-circle
        sphereParams.pathCurve = 0x20 // circle

        let boxPrim = WorldRenderPrim(
            localId: 1,
            name: "Box",
            position: .zero,
            scale: SIMD3<Float>(1, 1, 1),
            primParams: boxParams
        )
        let cylinderPrim = WorldRenderPrim(
            localId: 2,
            name: "Cylinder",
            position: .zero,
            scale: SIMD3<Float>(1, 1, 1),
            primParams: cylParams
        )
        let spherePrim = WorldRenderPrim(
            localId: 3,
            name: "Sphere",
            position: .zero,
            scale: SIMD3<Float>(1, 1, 1),
            primParams: sphereParams
        )

        let boxSubmeshes = WorldPrimGeometryBuilder.buildSubmeshes(for: boxPrim, meshSupply: nil)
        let cylSubmeshes = WorldPrimGeometryBuilder.buildSubmeshes(for: cylinderPrim, meshSupply: nil)
        let sphereSubmeshes = WorldPrimGeometryBuilder.buildSubmeshes(for: spherePrim, meshSupply: nil)

        XCTAssertFalse(boxSubmeshes.isEmpty)
        XCTAssertFalse(cylSubmeshes.isEmpty)
        XCTAssertFalse(sphereSubmeshes.isEmpty)
        let boxVerts = boxSubmeshes.reduce(0) { $0 + $1.vertices.count }
        let cylVerts = cylSubmeshes.reduce(0) { $0 + $1.vertices.count }
        let sphereVerts = sphereSubmeshes.reduce(0) { $0 + $1.vertices.count }
        XCTAssertNotEqual(boxVerts, cylVerts)
        XCTAssertNotEqual(cylVerts, sphereVerts)

        // Verify cached mesh from WaterPrimMeshSupply takes precedence over PrimVolume.
        let supply = WaterPrimMeshSupply()
        let meshId = UUID()
        let cachedFace = MeshFace(
            faceIndex: 0,
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [0, 0, 1, 0, 0, 1],
            indices: [0, 1, 2]
        )
        supply.noteSupplied(assetId: meshId, mesh: PrimMesh(faces: [cachedFace]))
        let meshPrim = WorldRenderPrim(
            localId: 4,
            name: "Custom Mesh",
            position: .zero,
            scale: SIMD3<Float>(1, 1, 1),
            sculptAssetId: meshId,
            sculptKind: .mesh
        )
        let builtFromCache = WorldPrimGeometryBuilder.buildSubmeshes(for: meshPrim, meshSupply: supply)
        XCTAssertEqual(builtFromCache.count, 1)
        XCTAssertEqual(builtFromCache[0].vertices.count, 3)
        XCTAssertEqual(builtFromCache[0].indices, [0, 1, 2])
    }

    // MARK: - Avatar & Animesh Rig Builder (MeshSkinner + PoseRiggedUnifyPolicy)

    func testAvatarRigBuilderUsesMeshSkinnerAndPoseRiggedUnifyPolicy() {
        let rig = WorldAvatarRigBuilder.buildArticulatedAvatarRig(
            heightMeters: 1.85,
            isAnimesh: false,
            isFlying: false,
            accentColor: SIMD4<Float>(0.2, 0.5, 0.8, 1.0)
        )
        XCTAssertGreaterThan(rig.vertices.count, 24)
        XCTAssertFalse(rig.indices.isEmpty)
        for idx in rig.indices {
            XCTAssertLessThan(Int(idx), rig.vertices.count)
        }

        // Live shape preview visualParams change avatar height/proportions.
        var shortParams = ShapeSliderCatalog.neutralVisualParams()
        shortParams[AppearanceWire148Policy.idxHeight] = 10
        var tallParams = ShapeSliderCatalog.neutralVisualParams()
        tallParams[AppearanceWire148Policy.idxHeight] = 245

        let shortRig = WorldAvatarRigBuilder.buildArticulatedAvatarRig(shapeVisualParams: shortParams)
        let tallRig = WorldAvatarRigBuilder.buildArticulatedAvatarRig(shapeVisualParams: tallParams)
        let shortMaxZ = shortRig.vertices.map(\.position.z).max() ?? 0
        let tallMaxZ = tallRig.vertices.map(\.position.z).max() ?? 0
        XCTAssertGreaterThan(tallMaxZ, shortMaxZ + 0.25)

        // Self-poser bone overrides visibly rotate limb vertices vs neutral.
        let neutralRig = WorldAvatarRigBuilder.buildArticulatedAvatarRig()
        let posedRig = WorldAvatarRigBuilder.buildArticulatedAvatarRig(
            boneOverrides: [
                "mShoulderRight": PoserEulerAngles(pitchDegrees: -60, yawDegrees: 15, rollDegrees: 30).toPoserQuat(),
                "mHead": PoserEulerAngles(pitchDegrees: 20, yawDegrees: -25, rollDegrees: 0).toPoserQuat(),
            ]
        )
        XCTAssertEqual(neutralRig.vertices.count, posedRig.vertices.count)
        let movedVertexCount = zip(neutralRig.vertices, posedRig.vertices).filter { lhs, rhs in
            simd_length(lhs.position - rhs.position) > 0.01
        }.count
        XCTAssertGreaterThan(movedVertexCount, 10)

        // BaseWorldRenderEngine tracks self-only overrides & shape preview revisions.
        let baseEngine = BaseWorldRenderEngine(backend: .metalReduced)
        XCTAssertFalse(baseEngine.hasCustomSelfAvatarRig)
        let initialRevision = baseEngine.selfAvatarRigRevision
        baseEngine.updateSelfShapePreview(visualParams: tallParams)
        XCTAssertTrue(baseEngine.hasCustomSelfAvatarRig)
        XCTAssertEqual(baseEngine.selfAvatarRigRevision, initialRevision + 1)
        baseEngine.updateSelfPoserOverrides(["mHead": PoserEulerAngles(pitchDegrees: 15, yawDegrees: 0, rollDegrees: 0).toPoserQuat()])
        XCTAssertEqual(baseEngine.selfAvatarRigRevision, initialRevision + 2)
        XCTAssertTrue(baseEngine.selfPoserOverrides.overrides(isSelf: false).isEmpty)
        baseEngine.updateSelfShapePreview(visualParams: nil)
        baseEngine.updateSelfPoserOverrides([:])
        XCTAssertFalse(baseEngine.hasCustomSelfAvatarRig)

        // Exercise MeshSkinner through WorldAvatarRigBuilder.skinFace.
        let face = MeshFace(
            faceIndex: 0,
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [0, 0, 1, 0, 0, 1],
            indices: [0, 1, 2],
            skinWeights: [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
            skinJoints: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        )
        let identity: [Float] = [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
        ]
        let skin = MeshSkin(
            jointNames: ["mPelvis"],
            bindShape: identity,
            inverseBind: [identity]
        )
        let translatedPelvis = MeshSkinner.translation(0, 0, 5)
        let skinned = WorldAvatarRigBuilder.skinFace(
            face,
            skin: skin,
            pelvisMatrix: translatedPelvis,
            jointMatrices: [0: translatedPelvis]
        )
        XCTAssertNotNil(skinned)
        XCTAssertEqual(skinned?.vertices.count, 3)
        XCTAssertEqual(skinned?.vertices[0].position.z ?? 0, 5.0, accuracy: 1e-4)

        // Exercise PoseRiggedUnifyPolicy through WorldAvatarRigBuilder.riggedDecision.
        let meshAnimesh = WorldRenderPrim(
            localId: 700,
            name: "Mesh Animesh",
            position: SIMD3<Float>(128, 128, 22),
            scale: SIMD3<Float>(1, 1, 1.6),
            sculptKind: .mesh,
            isAnimesh: true
        )
        let unified = WorldAvatarRigBuilder.riggedDecision(
            for: meshAnimesh,
            selfLocalId: nil,
            cameraPosition: SIMD3<Float>(120, 128, 22)
        )
        XCTAssertNotNil(unified)

        let nonMeshAnimesh = WorldRenderPrim(
            localId: 701,
            name: "Non-Mesh Animesh",
            position: SIMD3<Float>(128, 128, 22),
            scale: SIMD3<Float>(1, 1, 1.6),
            sculptKind: .other,
            isAnimesh: true
        )
        let skipped = WorldAvatarRigBuilder.riggedDecision(
            for: nonMeshAnimesh,
            selfLocalId: nil,
            cameraPosition: SIMD3<Float>(120, 128, 22)
        )
        XCTAssertNil(skipped)
    }

    // MARK: - Unified CPU-Skinned Avatar Pipeline

    func testClassicAvatarSubmeshesSplitByBakedTextureChannels() {
        let submeshes = WorldAvatarRigBuilder.buildArticulatedAvatarSubmeshes(
            heightMeters: 1.8,
            isAnimesh: false,
            isFlying: false,
            includeSkirt: true
        )
        let slots = submeshes.map(\.faceIndex)
        XCTAssertEqual(slots, [8, 9, 10, 11, 19, 20])
        for sub in submeshes {
            XCTAssertGreaterThan(sub.vertices.count, 0)
            XCTAssertGreaterThanOrEqual(sub.indices.count, 3)
            for vertex in sub.vertices {
                // Classic body submeshes use white vertex color so bound BoM textures are not tinted.
                XCTAssertEqual(vertex.color, SIMD4<Float>(1, 1, 1, 1))
            }
        }

        // Backward-compatible combined rig still produces non-empty geometry.
        let combined = WorldAvatarRigBuilder.buildArticulatedAvatarRig(heightMeters: 1.8, isFlying: true)
        XCTAssertGreaterThan(combined.vertices.count, 0)
        XCTAssertGreaterThanOrEqual(combined.indices.count, 3)
    }

    func testBakedChannelResolutionAndAlphaMaskHiding() {
        let headTex = UUID()
        let upperTex = UUID()
        let avatar = WorldRenderPrim(
            localId: 800,
            name: "BoM Avatar",
            position: SIMD3<Float>(128, 128, 22),
            scale: SIMD3<Float>(0.5, 0.5, 1.8),
            isAvatar: true,
            faceAppearances: [
                8: WorldPrimFaceAppearance(faceIndex: 8, textureId: headTex, color: SIMD4<Float>(1, 1, 1, 1)),
                9: WorldPrimFaceAppearance(faceIndex: 9, textureId: upperTex, color: SIMD4<Float>(1, 1, 1, 0.0)),
                10: WorldPrimFaceAppearance(
                    faceIndex: 10,
                    textureId: AvatarTextureSlots.imgInvisible,
                    color: SIMD4<Float>(1, 1, 1, 1)
                ),
            ]
        )

        let headAppearance = avatar.bakedAppearance(forChannelSlot: 8)
        XCTAssertEqual(headAppearance.textureId, headTex)
        XCTAssertFalse(WorldAvatarRigBuilder.shouldHideAvatarChannel(slot: 8, appearance: headAppearance))

        // Alpha == 0.0 hides upper body channel under a mesh body.
        let upperAppearance = avatar.bakedAppearance(forChannelSlot: 9)
        XCTAssertTrue(WorldAvatarRigBuilder.shouldHideAvatarChannel(slot: 9, appearance: upperAppearance))

        // IMG_INVISIBLE hides lower body channel.
        let lowerAppearance = avatar.bakedAppearance(forChannelSlot: 10)
        XCTAssertTrue(WorldAvatarRigBuilder.shouldHideAvatarChannel(slot: 10, appearance: lowerAppearance))

        // Unworn skirt channel (slot 19) resolves to IMG_INVISIBLE and is hidden.
        let skirtAppearance = avatar.bakedAppearance(forChannelSlot: 19)
        XCTAssertEqual(skirtAppearance.textureId, AvatarTextureSlots.imgInvisible)
        XCTAssertTrue(WorldAvatarRigBuilder.shouldHideAvatarChannel(slot: 19, appearance: skirtAppearance))
    }

    func testWaterPrimMeshSupplyPreservesSkinWeightsJointsAndMeshSkin() throws {
        let supply = WaterPrimMeshSupply()
        let assetId = UUID()
        let identity: [Float] = [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
        ]
        let face = MeshFace(
            faceIndex: 0,
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [0, 0, 1, 0, 0, 1],
            indices: [0, 1, 2],
            skinWeights: [1, 0, 0, 0, 0.5, 0.5, 0, 0, 0, 1, 0, 0],
            skinJoints: [0, 0, 0, 0, 0, 1, 0, 0, 1, 0, 0, 0]
        )
        let skin = MeshSkin(
            jointNames: ["mPelvis", "mCustomBentoWing"],
            bindShape: identity,
            inverseBind: [identity, identity],
            pelvisOffset: 0.1
        )
        let mesh = PrimMesh(faces: [face], skin: skin)

        supply.noteSupplied(assetId: assetId, mesh: mesh, skin: skin)

        XCTAssertTrue(supply.hasSkin(assetId: assetId))
        XCTAssertEqual(supply.peekSkin(assetId: assetId), skin)
        let peeked = try XCTUnwrap(supply.peek(assetId: assetId))
        XCTAssertEqual(peeked.skin, skin)
        XCTAssertEqual(peeked.faces.first?.skinWeights, face.skinWeights)
        XCTAssertEqual(peeked.faces.first?.skinJoints, face.skinJoints)

        // Triangulated water-prim path remains intact alongside skin storage.
        let triangulated = try XCTUnwrap(supply.peekTriangulated(assetId: assetId))
        XCTAssertEqual(triangulated.faces.count, 1)

        supply.noteFailed(assetId: assetId)
        XCTAssertFalse(supply.hasSkin(assetId: assetId))
        XCTAssertNil(supply.peekSkin(assetId: assetId))
    }

    func testRiggedAttachmentDecisionAndSkinPrimFacesPreservesUnknownBentoJoints() throws {
        let identity: [Float] = [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
        ]
        let skin = MeshSkin(
            jointNames: ["mPelvis", "mCustomBentoTail"],
            bindShape: identity,
            inverseBind: [identity, identity],
            pelvisOffset: 0.2
        )
        let visibleFace = MeshFace(
            faceIndex: 0,
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [0, 0, 1, 0, 0, 1],
            indices: [0, 1, 2],
            skinWeights: [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
            skinJoints: [0, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0]
        )
        let hiddenFace = MeshFace(
            faceIndex: 1,
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [0, 0, 1, 0, 0, 1],
            indices: [0, 1, 2],
            skinWeights: [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
            skinJoints: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        )
        let ownerAvatar = WorldRenderPrim(
            localId: 900,
            name: "Owner Avatar",
            position: SIMD3<Float>(128, 128, 22),
            scale: SIMD3<Float>(0.5, 0.5, 1.8),
            isAvatar: true,
            isSelfAvatar: true
        )
        let riggedAttachment = WorldRenderPrim(
            localId: 901,
            name: "Rigged Mesh Body",
            position: SIMD3<Float>(128, 128, 22),
            scale: SIMD3<Float>(1, 1, 1),
            parentId: 900,
            sculptKind: .mesh,
            faceAppearances: [
                1: WorldPrimFaceAppearance(
                    faceIndex: 1,
                    textureId: AvatarTextureSlots.imgInvisible,
                    color: SIMD4<Float>(1, 1, 1, 1)
                ),
            ],
            attachmentPoint: 10,
            hasSkin: true
        )

        let decision = try XCTUnwrap(WorldAvatarRigBuilder.riggedDecision(
            for: riggedAttachment,
            ownerAvatar: ownerAvatar,
            selfLocalId: 900,
            cameraPosition: SIMD3<Float>(120, 128, 22)
        ))
        XCTAssertEqual(decision.poseOwnerId, 900)
        XCTAssertFalse(decision.isAnimesh)

        var poseState = AvatarPoseState(localId: 900)
        poseState.speedMps = 2.0
        poseState.phaseSeconds = 0.5
        let (_, jointMatrices) = WorldAvatarRigBuilder.computeJointMatrices(
            heightMeters: 1.8,
            isAnimesh: false,
            poseState: poseState,
            skin: skin,
            isFlying: false
        )
        // Known joint mPelvis (index 0) is populated; unknown Bento joint (index 1) is omitted
        // so `skinFace` preserves it via `MeshSkinner.unknownJointPaletteMatrix`.
        XCTAssertNotNil(jointMatrices[0])
        XCTAssertNil(jointMatrices[1])

        let submeshes = WorldAvatarRigBuilder.skinPrimFaces(
            prim: riggedAttachment,
            mesh: PrimMesh(faces: [visibleFace, hiddenFace], skin: skin),
            skin: skin,
            poseState: poseState,
            ownerHeightMeters: 1.8,
            isFlying: false
        )
        // Hidden face 1 (IMG_INVISIBLE) is filtered out; visible face 0 is skinned.
        XCTAssertEqual(submeshes.count, 1)
        XCTAssertEqual(submeshes[0].faceIndex, 0)
        XCTAssertEqual(submeshes[0].vertices.count, 3)
        // Vertex 1 (bound to unknown Bento joint 1) retains its authored X = 1.0 offset.
        XCTAssertEqual(submeshes[0].vertices[1].position.x, 1.0, accuracy: 1e-4)
    }

    func testRigidAttachmentModelMatrixAnchorsToParentAvatarBone() {
        let parent = WorldRenderPrim(
            localId: 910,
            name: "Avatar",
            position: SIMD3<Float>(100, 100, 20.9),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(0.5, 0.5, 1.8),
            isAvatar: true
        )
        let hat = WorldRenderPrim(
            localId: 911,
            name: "Top Hat",
            position: SIMD3<Float>(100, 100, 20.9),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(0.3, 0.3, 0.3),
            parentId: 910,
            attachmentPoint: 2, // Skull
            hasSkin: false
        )
        let matrix = WorldAvatarRigBuilder.rigidAttachmentModelMatrix(
            attachment: hat,
            parentAvatar: parent,
            isFlying: false
        )
        let expectedOffset = WorldAvatarRigBuilder.attachmentPointLocalOffset(
            for: 2,
            heightMeters: 1.8,
            isFlying: false
        )
        let expectedZ = (parent.position.z - parent.scale.z * 0.5) + expectedOffset.z
        XCTAssertEqual(matrix.columns.3.x, 100.0, accuracy: 1e-4)
        XCTAssertEqual(matrix.columns.3.y, 100.0, accuracy: 1e-4)
        XCTAssertEqual(matrix.columns.3.z, expectedZ, accuracy: 1e-4)

        // Flight posture lifts arm attachment point offsets compared to standing.
        let handStanding = WorldAvatarRigBuilder.attachmentPointLocalOffset(for: 5, heightMeters: 1.8, isFlying: false)
        let handFlying = WorldAvatarRigBuilder.attachmentPointLocalOffset(for: 5, heightMeters: 1.8, isFlying: true)
        XCTAssertGreaterThan(handFlying.z, handStanding.z)
    }

    func testStepAvatarPosesHonorsDistanceThrottleAndArcJellyDollGuard() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        let prefs = GraphicsRenderPreferences.default
        engine.applyGraphicsSettings(
            prefs.snapshot(shadowDetail: 0, glowOn: false, maxAvatarComplexity: 20_000)
        )
        XCTAssertEqual(engine.avatarPoseCoordinator.maxAvatarComplexity, 20_000)

        let meshSupply = WaterPrimMeshSupply()
        let heavyMeshId = UUID()
        let heavyFace = MeshFace(
            faceIndex: 0,
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [0, 0, 1, 0, 0, 1],
            indices: Array(repeating: 0, count: 2500 * 3)
        )
        meshSupply.noteSupplied(assetId: heavyMeshId, mesh: PrimMesh(faces: [heavyFace]))
        engine.meshSupply = meshSupply

        let selfAvatar = WorldRenderPrim(
            localId: 1000,
            name: "Self",
            position: SIMD3<Float>(128, 128, 22),
            scale: SIMD3<Float>(0.5, 0.5, 1.8),
            isAvatar: true,
            isSelfAvatar: true,
            velocity: SIMD3<Float>(2.0, 0, 0)
        )
        let nearHeavyAvatar = WorldRenderPrim(
            localId: 1001,
            name: "Heavy Remote",
            position: SIMD3<Float>(138, 128, 22),
            scale: SIMD3<Float>(0.5, 0.5, 1.8),
            isAvatar: true,
            velocity: SIMD3<Float>(1.5, 0, 0)
        )
        // Far remote avatar beyond PoseRiggedUnifyPolicy.avatarSkinDistance (48m)
        let farAvatar = WorldRenderPrim(
            localId: 1002,
            name: "Far Remote",
            position: SIMD3<Float>(210, 128, 22),
            scale: SIMD3<Float>(0.5, 0.5, 1.8),
            isAvatar: true,
            velocity: SIMD3<Float>(1.5, 0, 0)
        )
        // Supplied 2500-triangle mesh attachment adds 2500 * 10 = 25000 ARC, exceeding maxAvatarComplexity (20000).
        let heavyAttachment = WorldRenderPrim(
            localId: 1003,
            name: "Heavy Attachment",
            position: SIMD3<Float>(138, 128, 22),
            scale: SIMD3<Float>(1, 1, 1),
            parentId: 1001,
            sculptAssetId: heavyMeshId,
            sculptKind: .mesh,
            attachmentPoint: 1
        )
        let selfAttachment = WorldRenderPrim(
            localId: 1004,
            name: "Self Attachment",
            position: SIMD3<Float>(128, 128, 22),
            scale: SIMD3<Float>(1, 1, 1),
            parentId: 1000,
            sculptAssetId: heavyMeshId,
            sculptKind: .mesh,
            attachmentPoint: 1
        )

        engine.syncLiveScene(WorldLiveSceneSnapshot(
            isConnected: true,
            prims: [selfAvatar, nearHeavyAvatar, farAvatar, heavyAttachment, selfAttachment],
            selfAvatarPosition: selfAvatar.position,
            selfAvatarLocalId: 1000
        ))

        let cameraPos = SIMD3<Float>(124, 128, 23)
        engine.stepAvatarPoses(dt: 0.016, cameraPosition: cameraPos)
        let farRevAfterFirst = engine.avatarPoseCoordinator.state(for: 1002).poseRevision
        let nearRevAfterFirst = engine.avatarPoseCoordinator.state(for: 1001).poseRevision

        // Second step: near avatar advances poseRevision; far avatar (>48m) is throttled.
        engine.stepAvatarPoses(dt: 0.016, cameraPosition: cameraPos)
        XCTAssertGreaterThan(engine.avatarPoseCoordinator.state(for: 1001).poseRevision, nearRevAfterFirst)
        XCTAssertEqual(engine.avatarPoseCoordinator.state(for: 1002).poseRevision, farRevAfterFirst)

        // Heavy remote avatar is JellyDolled; self avatar is never JellyDolled.
        XCTAssertTrue(engine.avatarPoseCoordinator.state(for: 1001).jellyDolled)
        XCTAssertFalse(engine.avatarPoseCoordinator.state(for: 1000).jellyDolled)
        XCTAssertEqual(engine.diagnosticsSnapshot.jellyDolls, 1)
    }

    // MARK: - Ray Picking Face & UV

    func testRayPickerComputesExactHitFaceAndUv() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let prim = WorldRenderPrim(
            localId: 55,
            name: "UV Cube",
            position: SIMD3<Float>(138, 128, engine.avatarPosition.z + WorldCameraMath.avatarEyeHeightMeters),
            scale: SIMD3<Float>(2, 2, 2)
        )
        engine.syncLiveScene(WorldLiveSceneSnapshot(isConnected: true, prims: [prim]))
        engine.cameraState.mode = .mouselook
        engine.cameraState.yaw = 0
        engine.cameraState.pitch = 0

        let centerHit = engine.pickObject(at: SIMD2<Float>(200, 150), viewportSize: SIMD2<Float>(400, 300))
        XCTAssertNotNil(centerHit)
        XCTAssertEqual(centerHit?.localId, 55)
        XCTAssertGreaterThanOrEqual(centerHit?.face ?? -1, 0)
        XCTAssertLessThan(centerHit?.face ?? 99, 6)
        XCTAssertEqual(centerHit?.uv.x ?? -1, 0.5, accuracy: 0.05)
        XCTAssertEqual(centerHit?.uv.y ?? -1, 0.5, accuracy: 0.05)
        XCTAssertEqual(centerHit?.st.x ?? -1, centerHit?.uv.x ?? -2, accuracy: 1e-5)
        XCTAssertEqual(centerHit?.st.y ?? -1, centerHit?.uv.y ?? -2, accuracy: 1e-5)

        let offsetHit = engine.pickObject(at: SIMD2<Float>(212, 142), viewportSize: SIMD2<Float>(400, 300))
        XCTAssertNotNil(offsetHit)
        XCTAssertNotEqual(offsetHit?.uv.x ?? 0.5, centerHit?.uv.x ?? 0.5)
    }

    // MARK: - Live Graphics Settings & SceneStore LOD Telemetry

    func testBaseWorldRenderEngineAppliesGraphicsSettingsInPlace() throws {
        let engine: WorldRenderEngine = BaseWorldRenderEngine(backend: .metal)
        let baseEngine = try XCTUnwrap(engine as? BaseWorldRenderEngine)
        var prefs = GraphicsRenderPreferences.default
        prefs.ssaoQualityKey = SsaoQuality.high.key
        prefs.ssrEnabled = true
        prefs.antiAliasingModeKey = AntiAliasingMode.msaa4x.key

        let snapshot = prefs.snapshot(shadowDetail: 2, glowOn: true)
        engine.applyGraphicsSettings(snapshot)

        XCTAssertEqual(baseEngine.appliedGraphicsSettings.ssaoQuality, .high)
        XCTAssertEqual(baseEngine.appliedGraphicsSettings.ssrEnabled, true)
        XCTAssertEqual(baseEngine.appliedGraphicsSettings.antiAliasingMode, .msaa4x)
        XCTAssertEqual(baseEngine.appliedGraphicsSettings.glowOn, true)
        XCTAssertEqual(baseEngine.appliedGraphicsSettings.shadowDetail, 2)
    }

    @MainActor
    func testRenderingSettingsStoreSceneIngestionKillAndLodHistogram() {
        let store = RenderingSettingsStore()
        // Honest gating: before any objects or diagnostics arrive, histogram is nil.
        XCTAssertNil(store.computeLodHistogram(cameraEye: SIMD3<Float>(128, 128, 25)))

        let nearObject = SceneCullObject(
            localId: 1001,
            fullId: UUID(),
            isAvatar: false,
            parentId: nil,
            attachmentPoint: nil,
            isHud: false,
            position: SIMD3<Float>(130, 128, 25),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(2, 2, 2),
            sculptKind: .mesh
        )
        let farObject = SceneCullObject(
            localId: 1002,
            fullId: UUID(),
            isAvatar: false,
            parentId: nil,
            attachmentPoint: nil,
            isHud: false,
            position: SIMD3<Float>(220, 128, 25),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(1, 1, 1),
            sculptKind: .prim
        )
        let hudObject = SceneCullObject(
            localId: 1003,
            fullId: UUID(),
            isAvatar: false,
            parentId: nil,
            attachmentPoint: 31,
            isHud: true,
            position: SIMD3<Float>(128, 128, 25),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(0.5, 0.5, 0.5),
            sculptKind: .prim
        )

        store.ingestSceneObjects([nearObject, farObject, hudObject])
        XCTAssertEqual(store.sceneStore.objectCount, 3)

        let counts = store.computeLodHistogram(cameraEye: SIMD3<Float>(128, 128, 25))
        XCTAssertNotNil(counts)
        // HUD is excluded; nearObject is highLod (detail 3), farObject is lowest (detail 0).
        XCTAssertEqual(counts?.highLod, 1)
        XCTAssertEqual(counts?.lowest, 1)
        XCTAssertEqual((counts?.lowest ?? 0) + (counts?.low ?? 0) + (counts?.medium ?? 0) + (counts?.highLod ?? 0), 2)

        // Kill farObject and verify it leaves SceneStore and the histogram.
        store.removeSceneObject(localId: 1002)
        XCTAssertEqual(store.sceneStore.objectCount, 2)
        let afterKill = store.computeLodHistogram(cameraEye: SIMD3<Float>(128, 128, 25))
        XCTAssertEqual(afterKill?.highLod, 1)
        XCTAssertEqual(afterKill?.lowest, 0)

        // Region change clear empties SceneStore.
        store.clearSceneStore()
        XCTAssertEqual(store.sceneStore.objectCount, 0)
        XCTAssertNil(store.computeLodHistogram(cameraEye: SIMD3<Float>(128, 128, 25)))
    }

    // MARK: - Live Session Server-Echo-Only Position Guard

    func testLiveSceneSuppressesClientPositionSteppingWhilePreservingYawTurn() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let serverPos = SIMD3<Float>(140.0, 112.0, 28.5)
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            isConnected: true,
            prims: [],
            wornHuds: [],
            terrainHeights: [],
            waterState: .default,
            selfAvatarPosition: serverPos
        ))
        XCTAssertTrue(engine.hasLiveSceneSnapshot)
        XCTAssertEqual(engine.avatarPosition, serverPos)

        var coupledYaws: [Float] = []
        engine.onCoupledAvatarYawChanged = { coupledYaws.append($0) }
        let startYaw = engine.avatarYaw

        let locomotion = MovementLocomotionState(
            forward: 1,
            strafe: 1,
            up: 1,
            turn: 1,
            isFlying: true,
            isRunning: true
        )
        engine.updateMovementStep(locomotion: locomotion, dt: 0.1)

        // Position stays anchored to simulator echoes (no client-side prediction).
        XCTAssertEqual(engine.avatarPosition, serverPos)
        // Body yaw still turns client-side immediately.
        XCTAssertEqual(engine.avatarYaw, CameraRigCouplingPolicy.wrapAngle(startYaw + 0.19), accuracy: 1e-4)
        XCTAssertEqual(coupledYaws.count, 1)

        // Disconnecting clears hasLiveSceneSnapshot and restores offline preview stepping.
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            isConnected: false,
            prims: [],
            wornHuds: [],
            terrainHeights: [],
            waterState: .default
        ))
        XCTAssertFalse(engine.hasLiveSceneSnapshot)
        let posBeforeOfflineStep = engine.avatarPosition
        engine.updateMovementStep(
            locomotion: MovementLocomotionState(forward: 1, strafe: 0, up: 0, turn: 0, isFlying: false, isRunning: false),
            dt: 0.1
        )
        XCTAssertNotEqual(engine.avatarPosition, posBeforeOfflineStep)
    }

    // MARK: - Octree Culling, Cached Matrices & Instanced Batching

    func testStackOnlyModelMatrixMatchesSceneMathComposeTrsMatrix() {
        let cases: [(SIMD3<Float>, simd_quatf, SIMD3<Float>)] = [
            (
                SIMD3<Float>(0, 0, 0),
                simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
                SIMD3<Float>(1, 1, 1)
            ),
            (
                SIMD3<Float>(128.5, 64.25, 22.75),
                simd_quatf(angle: Float.pi / 3, axis: SIMD3<Float>(0, 0, 1)),
                SIMD3<Float>(2.5, 0.75, 4.0)
            ),
            (
                SIMD3<Float>(-14.2, 240.1, 88.9),
                simd_quatf(angle: 1.17, axis: simd_normalize(SIMD3<Float>(0.3, -0.7, 0.65))),
                SIMD3<Float>(0.5, 3.25, 1.8)
            ),
        ]

        for (pos, rot, scale) in cases {
            let stackMat = WorldCameraMath.modelMatrix(position: pos, rotation: rot, scale: scale)
            var raw = [Float](repeating: 0, count: 16)
            SceneMath.composeTrsMatrix(
                position: SceneMath.Vec3(pos.x, pos.y, pos.z),
                rotation: SceneMath.Quat(rot.imag.x, rot.imag.y, rot.imag.z, rot.real),
                sx: scale.x,
                sy: scale.y,
                sz: scale.z,
                into: &raw
            )
            for col in 0 ..< 4 {
                for row in 0 ..< 4 {
                    XCTAssertEqual(stackMat[col][row], raw[col * 4 + row], accuracy: 1e-5)
                }
            }
        }
    }

    func testCachedPrimMatricesAndOctreeUpdateOnSyncAndReportCulledDiagnostics() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        engine.avatarPosition = SIMD3<Float>(128, 128, 22)
        engine.cameraState.mode = .mouselook
        engine.cameraState.yaw = 0 // Facing +X
        engine.cameraState.pitch = 0
        engine.drawDistanceMeters = 128.0

        let visiblePrim = WorldRenderPrim(
            localId: 1001,
            name: "Ahead Crate",
            position: SIMD3<Float>(148, 128, 23),
            rotation: simd_quatf(angle: 0.4, axis: SIMD3<Float>(0, 0, 1)),
            scale: SIMD3<Float>(2, 3, 4)
        )
        let behindPrim = WorldRenderPrim(
            localId: 1002,
            name: "Behind Crate",
            position: SIMD3<Float>(80, 128, 23),
            scale: SIMD3<Float>(2, 2, 2)
        )
        let farPrim = WorldRenderPrim(
            localId: 1003,
            name: "Far Tower",
            position: SIMD3<Float>(380, 128, 23),
            scale: SIMD3<Float>(2, 2, 2)
        )

        // 1. syncScene populates cached matrices and SceneStore.
        engine.syncScene(prims: [visiblePrim, behindPrim, farPrim], wornHuds: [])
        XCTAssertEqual(engine.sceneCullIndex.objectCount, 3)
        XCTAssertEqual(engine.cachedPrimModelMatrices.count, 3)

        let expectedVisibleMat = WorldCameraMath.modelMatrix(
            position: visiblePrim.position,
            rotation: visiblePrim.rotation,
            scale: visiblePrim.scale
        )
        let cachedMat = engine.cachedPrimModelMatrices[1001]
        XCTAssertNotNil(cachedMat)
        if let cachedMat {
            for col in 0 ..< 4 {
                for row in 0 ..< 4 {
                    XCTAssertEqual(cachedMat[col][row], expectedVisibleMat[col][row], accuracy: 1e-5)
                }
            }
        }

        let culling = engine.queryVisibleScene(pose: engine.cameraPose, viewportAspect: 16.0 / 9.0)
        engine.recordCullingDiagnostics(from: culling)
        let visibleIds = Set(culling.candidates.map(\.object.localId))
        XCTAssertTrue(visibleIds.contains(1001))
        XCTAssertFalse(visibleIds.contains(1002))
        XCTAssertFalse(visibleIds.contains(1003))
        XCTAssertGreaterThan(culling.culledCount, 0)
        XCTAssertEqual(engine.diagnosticsSnapshot.culled, culling.culledCount)

        // 2. syncLiveScene replaces cached matrices and octree entries.
        let movedPrim = WorldRenderPrim(
            localId: 2001,
            name: "Live Prim",
            position: SIMD3<Float>(140, 128, 23),
            scale: SIMD3<Float>(1.5, 1.5, 1.5)
        )
        let liveSnapshot = WorldLiveSceneSnapshot(
            sceneVersion: 7,
            isConnected: true,
            prims: [movedPrim]
        )
        engine.syncLiveScene(liveSnapshot)
        XCTAssertEqual(engine.sceneCullIndex.objectCount, 1)
        XCTAssertNil(engine.cachedPrimModelMatrices[1001])
        XCTAssertNotNil(engine.cachedPrimModelMatrices[2001])
        XCTAssertNotNil(engine.sceneCullIndex.object(localId: 2001))
        XCTAssertNil(engine.sceneCullIndex.object(localId: 1001))
    }

    func testWaterPrimBufferCacheReusesUnchangedBuffersAndInvalidatesOnChange() {
        final class FakeBufferPair {
            let id: Int
            init(id: Int) { self.id = id }
        }

        var nextId = 1
        var cache = WaterPrimBufferCache<FakeBufferPair>()
        let waterId = UUID()
        let surface = WorldWaterPrimSurface(
            localId: 901,
            fullId: waterId,
            waterHeight: 22.0,
            positions: [120, 120, 22, 130, 120, 22, 130, 130, 22, 120, 130, 22],
            indices: [0, 1, 2, 0, 2, 3]
        )

        cache.sync(waterPrims: [surface]) { _, _ in
            defer { nextId += 1 }
            return FakeBufferPair(id: nextId)
        }
        XCTAssertEqual(cache.buildCount, 1)
        XCTAssertEqual(cache.reuseCount, 0)
        let firstBufferId = cache.orderedEntries.first?.buffers.id
        XCTAssertEqual(firstBufferId, 1)

        // Syncing identical waterPrims reuses the cached buffer pair without allocating.
        cache.sync(waterPrims: [surface]) { _, _ in
            defer { nextId += 1 }
            return FakeBufferPair(id: nextId)
        }
        XCTAssertEqual(cache.buildCount, 1)
        XCTAssertEqual(cache.reuseCount, 1)
        XCTAssertEqual(cache.orderedEntries.first?.buffers.id, firstBufferId)

        // Modifying waterHeight invalidates and rebuilds only the changed entry.
        var updatedSurface = surface
        updatedSurface.waterHeight = 25.5
        cache.sync(waterPrims: [updatedSurface]) { _, _ in
            defer { nextId += 1 }
            return FakeBufferPair(id: nextId)
        }
        XCTAssertEqual(cache.buildCount, 2)
        XCTAssertEqual(cache.orderedEntries.first?.buffers.id, 2)

        cache.clear()
        XCTAssertTrue(cache.orderedEntries.isEmpty)
    }

    func testInstancedDrawBatchBuilderGroupsSharedSubmeshAndTexturePairs() {
        struct BatchKey: Hashable {
            let submeshId: Int
            let textureId: Int
        }

        var builder = InstancedDrawBatchBuilder<BatchKey, Int>()
        // 4 instances across 2 distinct (submesh, texture) pairs interleaved.
        builder.append(key: BatchKey(submeshId: 10, textureId: 1), uniform: 101)
        builder.append(key: BatchKey(submeshId: 10, textureId: 2), uniform: 201)
        builder.append(key: BatchKey(submeshId: 10, textureId: 1), uniform: 102)
        builder.append(key: BatchKey(submeshId: 10, textureId: 1), uniform: 103)
        builder.append(key: BatchKey(submeshId: 20, textureId: 1), uniform: 301)

        let plan = builder.buildPlan()
        XCTAssertEqual(plan.batches.count, 3)
        XCTAssertEqual(plan.instances.count, 5)

        // First-seen key (10, 1) groups all 3 instances into one contiguous instanced batch.
        XCTAssertEqual(plan.batches[0].key, BatchKey(submeshId: 10, textureId: 1))
        XCTAssertEqual(plan.batches[0].firstInstance, 0)
        XCTAssertEqual(plan.batches[0].instanceCount, 3)
        XCTAssertEqual(Array(plan.instances[0 ..< 3]), [101, 102, 103])

        XCTAssertEqual(plan.batches[1].key, BatchKey(submeshId: 10, textureId: 2))
        XCTAssertEqual(plan.batches[1].firstInstance, 3)
        XCTAssertEqual(plan.batches[1].instanceCount, 1)

        XCTAssertEqual(plan.batches[2].key, BatchKey(submeshId: 20, textureId: 1))
        XCTAssertEqual(plan.batches[2].firstInstance, 4)
        XCTAssertEqual(plan.batches[2].instanceCount, 1)
    }

    // Deterministic culling/cached-matrix claims only. This test used
    // to also assert octree + cached prep beats the unculled baseline
    // on wall clock; in debug CI it does not (Appetize 49621099760:
    // sim 47.3ms vs 35.1ms, macOS 44.6ms vs 43.1ms over 25 iterations)
    // and passed only by luck on the next run. Speedup claims need a
    // release-config benchmark, not a unit-suite ratio gate.
    func testOctreeCullingAndCachedMatrixPrepOver2000Prims() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        engine.avatarPosition = SIMD3<Float>(128, 128, 22)
        engine.cameraState.mode = .mouselook
        engine.cameraState.yaw = 0 // Facing +X
        engine.cameraState.pitch = 0
        engine.drawDistanceMeters = 96.0

        var prims: [WorldRenderPrim] = []
        prims.reserveCapacity(2000)
        for i in 0 ..< 2000 {
            let gx = Float((i % 50) * 10) - 120.0
            let gy = Float((i / 50) * 10) - 70.0
            let gz: Float = 22.0 + Float(i % 7) * 1.5
            prims.append(WorldRenderPrim(
                localId: Int64(10_000 + i),
                name: "BenchPrim_\(i)",
                position: SIMD3<Float>(gx, gy, gz),
                rotation: simd_quatf(angle: Float(i % 36) * 0.1, axis: SIMD3<Float>(0, 0, 1)),
                scale: SIMD3<Float>(1.5, 1.5, 1.5)
            ))
        }
        engine.syncLiveScene(WorldLiveSceneSnapshot(sceneVersion: 1, isConnected: true, prims: prims))

        let pose = engine.cameraPose
        let iterations = 25

        // Baseline: unculled per-prim [Float]-allocating composeTrsMatrix over all 2,000 prims.
        var baselineAccumulator: Float = 0
        for _ in 0 ..< iterations {
            for prim in prims {
                var raw = [Float](repeating: 0, count: 16)
                SceneMath.composeTrsMatrix(
                    position: SceneMath.Vec3(prim.position.x, prim.position.y, prim.position.z),
                    rotation: SceneMath.Quat(prim.rotation.imag.x, prim.rotation.imag.y, prim.rotation.imag.z, prim.rotation.real),
                    sx: prim.scale.x,
                    sy: prim.scale.y,
                    sz: prim.scale.z,
                    into: &raw
                )
                baselineAccumulator += raw[12]
            }
        }
        // Optimized path: octree + frustum query + cached simd_float4x4 lookup.
        var optimizedAccumulator: Float = 0
        var lastVisibleCount = 0
        var lastCulledCount = 0
        for _ in 0 ..< iterations {
            let culling = engine.queryVisibleScene(pose: pose, viewportAspect: 16.0 / 9.0)
            lastVisibleCount = culling.candidates.count
            lastCulledCount = culling.culledCount
            for candidate in culling.candidates {
                if let mat = engine.cachedPrimModelMatrices[candidate.object.localId] {
                    optimizedAccumulator += mat.columns.3.x
                }
            }
        }
        XCTAssertTrue(baselineAccumulator.isFinite)
        XCTAssertTrue(optimizedAccumulator.isFinite)
        XCTAssertGreaterThan(lastVisibleCount, 0)
        XCTAssertLessThan(lastVisibleCount, prims.count)
        XCTAssertGreaterThan(lastCulledCount, 0)
    }

    // MARK: - WorldRenderSceneSupport Helpers

    func testPrimGeometryCacheKeyEqualityAndDefaults() {
        XCTAssertEqual(WorldRenderSceneDefaults.maxCachedPrimMeshes, 256)
        XCTAssertEqual(WorldRenderSceneDefaults.maxResidentGpuTextures, 192)
        XCTAssertEqual(WorldRenderSceneDefaults.maxGpuTextureUploadsPerFrame, 4)
        XCTAssertEqual(WorldRenderSceneDefaults.maxTexturePoolBytes, 48 * 1024 * 1024)

        let assetId = UUID()
        var paramsA = PrimParams()
        paramsA.pathCurve = 0x10
        paramsA.profileHollow = 0.25
        var paramsB = paramsA
        paramsB.twist = 0.5

        let primA = WorldRenderPrim(
            localId: 1,
            name: "BoxA",
            position: SIMD3<Float>(1, 2, 3),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(1, 1, 1),
            primParams: paramsA,
            sculptAssetId: assetId
        )
        let primAClone = WorldRenderPrim(
            localId: 2,
            name: "BoxAClone",
            position: SIMD3<Float>(10, 20, 30),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(2, 2, 2),
            primParams: paramsA,
            sculptAssetId: assetId
        )
        let primB = WorldRenderPrim(
            localId: 3,
            name: "BoxB",
            position: SIMD3<Float>(1, 2, 3),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(1, 1, 1),
            primParams: paramsB,
            sculptAssetId: assetId
        )

        let keyA1 = PrimGeometryCacheKey(prim: primA, sculptRevision: 1)
        let keyA1Clone = PrimGeometryCacheKey(prim: primAClone, sculptRevision: 1)
        let keyA2 = PrimGeometryCacheKey(prim: primA, sculptRevision: 2)
        let keyB1 = PrimGeometryCacheKey(prim: primB, sculptRevision: 1)

        XCTAssertEqual(keyA1, keyA1Clone)
        XCTAssertEqual(keyA1.hashValue, keyA1Clone.hashValue)
        XCTAssertNotEqual(keyA1, keyA2)
        XCTAssertNotEqual(keyA1, keyB1)
    }

    func testWorldTerrainFingerprintSkipsUnchangedAndCommitsOnlyOnSuccess() {
        var tracker = WorldTerrainFingerprint()
        let heights = [Float](repeating: 22.0, count: 64 * 64)
        var applyCount = 0

        // Failing apply must not commit lastFingerprint.
        let failed = tracker.rebuildIfNeeded(
            heights: heights,
            waterHeight: 20.0,
            maxCellsPerSide: 16
        ) { _ in
            applyCount += 1
            return false
        }
        XCTAssertFalse(failed)
        XCTAssertEqual(tracker.lastFingerprint, 0)
        XCTAssertEqual(applyCount, 1)

        // Succeeding apply commits fingerprint.
        let built = tracker.rebuildIfNeeded(
            heights: heights,
            waterHeight: 20.0,
            maxCellsPerSide: 16
        ) { mesh in
            applyCount += 1
            return !mesh.vertices.isEmpty && !mesh.indices.isEmpty
        }
        XCTAssertTrue(built)
        XCTAssertNotEqual(tracker.lastFingerprint, 0)
        XCTAssertEqual(applyCount, 2)

        // Identical heights + waterHeight skips rebuild.
        let skipped = tracker.rebuildIfNeeded(
            heights: heights,
            waterHeight: 20.0,
            maxCellsPerSide: 16
        ) { _ in
            applyCount += 1
            return true
        }
        XCTAssertFalse(skipped)
        XCTAssertEqual(applyCount, 2)

        // Changing waterHeight triggers rebuild.
        let rebuiltWater = tracker.rebuildIfNeeded(
            heights: heights,
            waterHeight: 25.0,
            maxCellsPerSide: 16
        ) { _ in
            applyCount += 1
            return true
        }
        XCTAssertTrue(rebuiltWater)
        XCTAssertEqual(applyCount, 3)

        // Reset forces rebuild even for unchanged inputs.
        tracker.reset()
        XCTAssertEqual(tracker.lastFingerprint, 0)
        let rebuiltAfterReset = tracker.rebuildIfNeeded(
            heights: heights,
            waterHeight: 25.0,
            maxCellsPerSide: 16
        ) { _ in
            applyCount += 1
            return true
        }
        XCTAssertTrue(rebuiltAfterReset)
        XCTAssertEqual(applyCount, 4)
    }

    func testWorldPrimSubmeshCacheRefCountedAndClearOnCap() {
        func makePrim(id: Int64, hollow: Float) -> WorldRenderPrim {
            var params = PrimParams()
            params.profileHollow = hollow
            return WorldRenderPrim(
                localId: id,
                name: "Prim\(id)",
                position: SIMD3<Float>(0, 0, 0),
                rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
                scale: SIMD3<Float>(1, 1, 1),
                primParams: params
            )
        }

        // 1. Ref-counted policy (Filament)
        var refCache = WorldPrimSubmeshCache<String>(maxEntries: 2, evictionPolicy: .refCounted)
        var buildCalls = 0
        var destroyed: [String] = []
        let primA = makePrim(id: 1, hollow: 0.0)
        let primB = makePrim(id: 2, hollow: 0.2)
        let primC = makePrim(id: 3, hollow: 0.4)

        let firstA = refCache.retainOrBuild(
            for: primA,
            meshSupply: nil,
            makeSubmesh: { sub in
                buildCalls += 1
                return "A-\(sub.faceIndex)"
            },
            makeFallback: { "fallback" },
            onEvict: { destroyed.append($0) }
        )
        let secondA = refCache.retainOrBuild(
            for: primA,
            meshSupply: nil,
            makeSubmesh: { sub in
                buildCalls += 1
                return "A-\(sub.faceIndex)"
            },
            makeFallback: { "fallback" },
            onEvict: { destroyed.append($0) }
        )
        XCTAssertEqual(firstA.key, secondA.key)
        XCTAssertEqual(refCache.entries[firstA.key]?.refCount, 2)
        let buildsAfterA = buildCalls

        let firstB = refCache.retainOrBuild(
            for: primB,
            meshSupply: nil,
            makeSubmesh: { sub in
                buildCalls += 1
                return "B-\(sub.faceIndex)"
            },
            makeFallback: { "fallback" },
            onEvict: { destroyed.append($0) }
        )
        XCTAssertGreaterThan(buildCalls, buildsAfterA)
        XCTAssertEqual(refCache.count, 2)

        // Release B down to 0, keep A at refCount 1.
        refCache.release(key: firstA.key)
        refCache.release(key: firstB.key)
        XCTAssertEqual(refCache.entries[firstA.key]?.refCount, 1)
        XCTAssertEqual(refCache.entries[firstB.key]?.refCount, 0)

        // Inserting C at cap evicts unreferenced B and destroys its submeshes, keeping A.
        let firstC = refCache.retainOrBuild(
            for: primC,
            meshSupply: nil,
            makeSubmesh: { sub in "C-\(sub.faceIndex)" },
            makeFallback: { "fallback" },
            onEvict: { destroyed.append($0) }
        )
        XCTAssertNil(refCache.entries[firstB.key])
        XCTAssertNotNil(refCache.entries[firstA.key])
        XCTAssertNotNil(refCache.entries[firstC.key])
        XCTAssertFalse(destroyed.isEmpty)
        XCTAssertTrue(destroyed.allSatisfy { $0.hasPrefix("B-") })

        let destroyedBeforeClear = destroyed.count
        refCache.clear { destroyed.append($0) }
        XCTAssertEqual(refCache.count, 0)
        XCTAssertGreaterThan(destroyed.count, destroyedBeforeClear)

        // 2. Clear-on-cap policy (Metal) + fallback when makeSubmesh returns nil
        var capCache = WorldPrimSubmeshCache<String>(maxEntries: 2, evictionPolicy: .clearOnCap)
        let capA = capCache.retainOrBuild(
            for: primA,
            meshSupply: nil,
            makeSubmesh: { _ in nil },
            makeFallback: { "cube-fallback" }
        )
        XCTAssertEqual(capA.submeshes, ["cube-fallback"])
        _ = capCache.retainOrBuild(
            for: primB,
            meshSupply: nil,
            makeSubmesh: { _ in nil },
            makeFallback: { "cube-fallback" }
        )
        XCTAssertEqual(capCache.count, 2)
        // Third distinct key clears existing entries before inserting.
        let capC = capCache.retainOrBuild(
            for: primC,
            meshSupply: nil,
            makeSubmesh: { _ in nil },
            makeFallback: { "cube-fallback-c" }
        )
        XCTAssertEqual(capCache.count, 1)
        XCTAssertEqual(capCache.entries[capC.key]?.submeshes, ["cube-fallback-c"])
    }

    func testWorldTextureUploadDriverBudgetGatingEvictionAndTearDown() {
        final class MockTextureFetchSource: TextureFetchSource {
            var maxDimension: Int = 1024
            var textures: [UUID: PooledTextureData] = [:]
            var observedIds: [UUID] = []

            func peek(id: UUID) -> PooledTextureData? { textures[id] }
            func peekMip(id: UUID) -> PooledTextureData? { nil }
            func hasAny(id: UUID) -> Bool { textures[id] != nil }
            func release(id: UUID) {}
            func releaseMip(id: UUID) {}

            @discardableResult
            func observeFullAsync(
                id: UUID,
                targetMaxDimension: Int,
                highPriority: Bool,
                onReady: @escaping (PooledTextureData) -> Void,
                onFailed: @escaping () -> Void
            ) -> Bool {
                observedIds.append(id)
                if let tex = textures[id] {
                    onReady(tex)
                    return true
                }
                onFailed()
                return false
            }

            @discardableResult
            func observeMipAsync(
                id: UUID,
                targetMaxDimension: Int,
                onReady: @escaping (PooledTextureData) -> Void,
                onFailed: @escaping () -> Void
            ) -> Bool {
                false
            }
        }

        // Overflow-safe byte estimation
        XCTAssertEqual(WorldTextureUploadDriver<String>.estimateRgbaBytes(width: 4, height: 4), 64)
        XCTAssertEqual(WorldTextureUploadDriver<String>.estimateRgbaBytes(width: 0, height: 4), 0)
        XCTAssertEqual(
            WorldTextureUploadDriver<String>.estimateRgbaBytes(width: Int.max, height: Int.max),
            .max
        )

        var fakeClockNs: Int64 = 1_000_000
        let coordinator = TextureUploadFrameCoordinator(nanoClock: { fakeClockNs })
        let driver = WorldTextureUploadDriver<String>(
            maxTexturePoolBytes: 1024 * 1024,
            maxResidentGpuTextures: 2,
            maxGpuTextureUploadsPerFrame: 4,
            uploadCoordinator: coordinator
        )
        let fetcher = MockTextureFetchSource()
        let tex1 = UUID()
        let tex2 = UUID()
        let tex3 = UUID()
        let rgba2x2 = Data(repeating: 0xFF, count: 2 * 2 * 4)
        let pooled = PooledTextureData(
            width: 2,
            height: 2,
            hasAlpha: true,
            levels: [rgba2x2],
            isPreviewMip: false,
            targetMaxDimension: 512
        )
        fetcher.textures[tex1] = pooled
        fetcher.textures[tex2] = pooled
        fetcher.textures[tex3] = pooled

        // Request tex1; resolve returns nil until pumped and uploaded.
        XCTAssertNil(
            driver.resolveTexture(
                id: tex1,
                fetcher: fetcher,
                priorityTier: 0,
                distanceSq: 4,
                targetMaxDimension: 512
            )
        )

        // When canContinue is false, pumpAndUpload is a no-op.
        var installed: [UUID] = []
        driver.pumpAndUpload(
            fetcher: fetcher,
            canContinue: { false },
            createTexture: { w, h, _ in "gpu-\(w)x\(h)" },
            onInstalled: { id, _ in installed.append(id) }
        )
        XCTAssertNil(driver.gpuTextures[tex1])
        XCTAssertTrue(installed.isEmpty)

        // When canContinue is true, tex1 uploads and becomes resident.
        driver.isSceneActive = true
        driver.pumpAndUpload(
            fetcher: fetcher,
            canContinue: { true },
            createTexture: { w, h, _ in "gpu-\(w)x\(h)" },
            onInstalled: { id, _ in installed.append(id) }
        )
        XCTAssertEqual(
            driver.resolveTexture(
                id: tex1,
                fetcher: fetcher,
                priorityTier: 0,
                distanceSq: 4,
                targetMaxDimension: 512
            ),
            "gpu-2x2"
        )
        XCTAssertEqual(installed, [tex1])

        // Queue tex2 and tex3 to trigger cap eviction (maxResidentGpuTextures = 2).
        _ = driver.resolveTexture(id: tex2, fetcher: fetcher, priorityTier: 0, distanceSq: 5, targetMaxDimension: 512)
        _ = driver.resolveTexture(id: tex3, fetcher: fetcher, priorityTier: 0, distanceSq: 6, targetMaxDimension: 512)
        var evictedBatchCount = 0
        fakeClockNs += 16_000_000
        driver.pumpAndUpload(
            fetcher: fetcher,
            canContinue: { true },
            createTexture: { w, h, _ in "gpu-\(w)x\(h)" },
            onEvictAll: { evicted in
                evictedBatchCount += evicted.count
            }
        )
        XCTAssertEqual(evictedBatchCount, 2)
        XCTAssertEqual(driver.gpuTextures.count, 1)

        // tearDown destroys remaining resident textures and clears the pool.
        var destroyedTextures: [String] = []
        driver.tearDown { destroyedTextures.append($0) }
        XCTAssertEqual(destroyedTextures.count, 1)
        XCTAssertTrue(driver.gpuTextures.isEmpty)
        XCTAssertEqual(driver.resourcePool.textureCount, 0)
    }

    func testUploadDriverResidencyAccountingAndFlushGatedEviction() {
        // Session 1834: installs feed noteUpload, resident
        // resolves feed markUsed, and evictUnusedTextures
        // destroys only textures unused this frame, only
        // after a successful flush.
        let driver = WorldTextureUploadDriver<String>(
            maxTexturePoolBytes: 1024 * 1024,
            maxResidentGpuTextures: 8,
            maxGpuTextureUploadsPerFrame: 4
        )
        driver.isSceneActive = true
        let texA = UUID()
        let texB = UUID()
        driver.residency.noteUpload(id: texA, levelSizes: [16])
        driver.residency.noteUpload(id: texB, levelSizes: [16])
        XCTAssertEqual(driver.residency.textureCount, 2)
        XCTAssertEqual(driver.residency.textureBytesUsed, 32)

        // Explicit evict keeps accounting in sync.
        _ = driver.evictTextures([texA])
        XCTAssertEqual(driver.residency.textureCount, 1)
        XCTAssertEqual(driver.residency.textureBytesUsed, 16)

        // texB was used in its upload frame; a new frame
        // makes it evictable, but a flush timeout defers.
        driver.beginResidencyFrame()
        var flushCalls = 0
        let deferred = driver.evictUnusedTextures(flushAndWait: {
            flushCalls += 1
            return false
        })
        XCTAssertEqual(deferred, [])
        XCTAssertEqual(flushCalls, 1)
        XCTAssertEqual(driver.residency.textureCount, 1)

        // Successful flush evicts it; a second call has no
        // victims and does not flush again.
        let evicted = driver.evictUnusedTextures(flushAndWait: {
            flushCalls += 1
            return true
        })
        XCTAssertEqual(evicted, [texB])
        XCTAssertEqual(driver.residency.textureCount, 0)
        let again = driver.evictUnusedTextures(flushAndWait: {
            flushCalls += 1
            return true
        })
        XCTAssertEqual(again, [])
        XCTAssertEqual(flushCalls, 2)
    }

    func testResidencyFrameResetMakesPriorUsedEvictable() {
        // Session 1836: the Metal tick now drives
        // beginResidencyFrame like Filament (session
        // 1835). A texture resolved in one frame is
        // protected that frame and becomes an
        // unused-eviction victim in the next frame if
        // nothing resolves it again; the Metal handler's
        // trivially-satisfied flush (ARC retention)
        // evicts immediately.
        let driver = WorldTextureUploadDriver<String>(
            maxTexturePoolBytes: 1024 * 1024,
            maxResidentGpuTextures: 8,
            maxGpuTextureUploadsPerFrame: 4
        )
        let texA = UUID()
        let texB = UUID()
        driver.residency.noteUpload(id: texA, levelSizes: [16])
        driver.residency.noteUpload(id: texB, levelSizes: [32])

        driver.beginResidencyFrame()
        driver.residency.markUsed(id: texA)
        let first = driver.evictUnusedTextures(flushAndWait: { true })
        XCTAssertEqual(first, [texB])
        XCTAssertEqual(driver.residency.textureCount, 1)

        driver.beginResidencyFrame()
        let second = driver.evictUnusedTextures(flushAndWait: { true })
        XCTAssertEqual(second, [texA])
        XCTAssertEqual(driver.residency.textureCount, 0)
        XCTAssertEqual(driver.residency.textureBytesUsed, 0)
    }

    func testMemoryWarningEvictionProtectsUsedTextures() {
        // Mirror cycle 971: the iOS memory-warning handler
        // drives evictUnusedTextures; textures resolved
        // this frame survive, unused ones evict only after
        // a successful flush, and a timeout destroys and
        // accounts nothing.
        let driver = WorldTextureUploadDriver<String>(
            maxTexturePoolBytes: 1024 * 1024,
            maxResidentGpuTextures: 8,
            maxGpuTextureUploadsPerFrame: 4
        )
        let texUsed = UUID()
        let texUnused = UUID()
        driver.residency.noteUpload(id: texUsed, levelSizes: [16])
        driver.residency.noteUpload(id: texUnused, levelSizes: [16])
        driver.beginResidencyFrame()
        driver.residency.markUsed(id: texUsed)

        var flushCalls = 0
        var destroyed: [UUID] = []
        let deferred = driver.evictUnusedTextures(
            flushAndWait: { flushCalls += 1; return false },
            destroy: { id, _ in destroyed.append(id) }
        )
        XCTAssertEqual(deferred, [])
        XCTAssertEqual(destroyed, [])
        XCTAssertEqual(driver.residency.textureCount, 2)

        let evicted = driver.evictUnusedTextures(
            flushAndWait: { flushCalls += 1; return true },
            destroy: { id, _ in destroyed.append(id) }
        )
        XCTAssertEqual(evicted, [texUnused])
        XCTAssertEqual(driver.residency.textureCount, 1)
        XCTAssertEqual(driver.residency.textureBytesUsed, 16)

        // Only the used texture remains: no victims, no flush.
        let again = driver.evictUnusedTextures(
            flushAndWait: { flushCalls += 1; return true },
            destroy: { id, _ in destroyed.append(id) }
        )
        XCTAssertEqual(again, [])
        XCTAssertEqual(flushCalls, 2)
    }

    func testEvictedTextureRequeueQueueBoundsAndDedupes() {
        // Session 1838: only still-referenced evictions
        // requeue, once each, FIFO, bounded per drain and
        // in total; installs and explicit evictions forget.
        var queue = EvictedTextureRequeueQueue(capacity: 3)
        let a = UUID()
        let b = UUID()
        let c = UUID()
        let d = UUID()
        queue.noteEvicted(id: a, stillReferenced: false)
        XCTAssertTrue(queue.isEmpty)
        queue.noteEvicted(id: a, stillReferenced: true)
        queue.noteEvicted(id: a, stillReferenced: true)
        queue.noteEvicted(id: b, stillReferenced: true)
        queue.noteEvicted(id: c, stillReferenced: true)
        XCTAssertEqual(queue.pending, [a, b, c])
        // Capacity drops the oldest, never the newest.
        queue.noteEvicted(id: d, stillReferenced: true)
        XCTAssertEqual(queue.pending, [b, c, d])
        queue.noteInstalled(id: c)
        XCTAssertEqual(queue.pending, [b, d])
        XCTAssertEqual(queue.drain(maxCount: 1), [b])
        XCTAssertEqual(queue.drain(maxCount: 99), [d])
        XCTAssertTrue(queue.isEmpty)
        queue.noteEvicted(id: a, stillReferenced: true)
        queue.forget(ids: [a])
        XCTAssertTrue(queue.isEmpty)
        XCTAssertEqual(queue.drain(maxCount: 0), [])
    }

    func testResidencyAdmissionFlushGateDefersUpload() {
        // Session 1835: budget/count-cap evictions destroy
        // resident textures, so admission flushes first; a
        // timeout defers (nil) with accounting preserved,
        // and no victims means no flush.
        let driver = WorldTextureUploadDriver<String>(
            maxTexturePoolBytes: 1024 * 1024,
            maxResidentGpuTextures: 2,
            maxGpuTextureUploadsPerFrame: 4
        )
        driver.residency.budgetBytes = 32
        let texA = UUID()
        let texB = UUID()
        driver.residency.noteUpload(id: texA, levelSizes: [16])
        driver.residency.noteUpload(id: texB, levelSizes: [16])
        driver.beginResidencyFrame()

        var flushCalls = 0
        let deferred = driver.prepareResidencyAdmission(
            incomingBytes: 16,
            flushAndWait: { flushCalls += 1; return false }
        )
        XCTAssertNil(deferred)
        XCTAssertEqual(flushCalls, 1)
        XCTAssertEqual(driver.residency.textureCount, 2)
        XCTAssertEqual(driver.residency.textureBytesUsed, 32)

        let admitted = driver.prepareResidencyAdmission(
            incomingBytes: 16,
            flushAndWait: { flushCalls += 1; return true }
        )
        XCTAssertEqual(admitted, [texA])
        XCTAssertEqual(driver.residency.textureCount, 1)
        XCTAssertEqual(driver.residency.textureBytesUsed, 16)

        // Within budget and under the count cap: no flush.
        let clean = driver.prepareResidencyAdmission(
            incomingBytes: 16,
            flushAndWait: { flushCalls += 1; return true }
        )
        XCTAssertEqual(clean, [])
        XCTAssertEqual(flushCalls, 2)
    }

    func testWorldCameraMathAvatarRigModelMatrix() {
        let avatar = WorldRenderPrim(
            localId: 42,
            name: "Avatar",
            position: SIMD3<Float>(10, 20, 30),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(0.5, 0.5, 2.0),
            isAvatar: true,
            isSelfAvatar: true
        )

        let basePos = WorldCameraMath.avatarRigBasePosition(for: avatar)
        XCTAssertEqual(basePos.x, 10, accuracy: 1e-5)
        XCTAssertEqual(basePos.y, 20, accuracy: 1e-5)
        XCTAssertEqual(basePos.z, 29.0, accuracy: 1e-5)

        // Unscaled self-preview keeps scale = 1.0.
        let unscaled = WorldCameraMath.avatarRigModelMatrix(
            for: avatar,
            fallbackScaleZ: 2.0,
            isAnimesh: false,
            useUnscaledSelfPreview: true
        )
        XCTAssertEqual(unscaled.columns.0.x, 1.0, accuracy: 1e-5)
        XCTAssertEqual(unscaled.columns.1.y, 1.0, accuracy: 1e-5)
        XCTAssertEqual(unscaled.columns.2.z, 1.0, accuracy: 1e-5)
        XCTAssertEqual(unscaled.columns.3.z, 29.0, accuracy: 1e-5)

        // Standard avatar applies PoseRiggedUnifyPolicy.fallbackPoseScaleZ / 1.8.
        let expectedScale = PoseRiggedUnifyPolicy.fallbackPoseScaleZ(
            isAnimesh: false,
            scaleZ: 2.0
        ) / 1.8
        let scaled = WorldCameraMath.avatarRigModelMatrix(
            for: avatar,
            fallbackScaleZ: 2.0,
            isAnimesh: false,
            useUnscaledSelfPreview: false
        )
        XCTAssertEqual(scaled.columns.0.x, expectedScale, accuracy: 1e-5)
        XCTAssertEqual(scaled.columns.1.y, expectedScale, accuracy: 1e-5)
        XCTAssertEqual(scaled.columns.2.z, expectedScale, accuracy: 1e-5)

        // Tiny scaleZ clamps to 0.5 minimum.
        let expectedMinScale = PoseRiggedUnifyPolicy.fallbackPoseScaleZ(
            isAnimesh: true,
            scaleZ: 0.5
        ) / 1.8
        let clamped = WorldCameraMath.avatarRigModelMatrix(
            for: avatar,
            fallbackScaleZ: 0.1,
            isAnimesh: true,
            useUnscaledSelfPreview: false
        )
        XCTAssertEqual(clamped.columns.0.x, expectedMinScale, accuracy: 1e-5)
    }

    func testWorldRenderLifecycleHelperObserversAndDeferredDrain() {
        let center = NotificationCenter()
        let drainQueue = DispatchQueue(label: "test.world.render.lifecycle.drain")
        let helper = WorldRenderLifecycleHelper(notificationCenter: center, drainQueue: drainQueue)

        let pauseName = Notification.Name("TestWorldRenderPause")
        let resumeName = Notification.Name("TestWorldRenderResume")
        var pauseCount = 0
        var resumeCount = 0

        helper.installObservers(
            pauseNotifications: [pauseName],
            resumeNotifications: [resumeName],
            notificationQueue: nil,
            onPause: { pauseCount += 1 },
            onResume: { resumeCount += 1 }
        )
        XCTAssertEqual(helper.activeObserverCount, 2)

        center.post(name: pauseName, object: nil)
        center.post(name: resumeName, object: nil)
        XCTAssertEqual(pauseCount, 1)
        XCTAssertEqual(resumeCount, 1)

        helper.removeObservers()
        XCTAssertEqual(helper.activeObserverCount, 0)
        center.post(name: pauseName, object: nil)
        center.post(name: resumeName, object: nil)
        XCTAssertEqual(pauseCount, 1)
        XCTAssertEqual(resumeCount, 1)

        // Deferred drain: cancelling prevents execution; rescheduling supersedes prior work item.
        let cancelledExpectation = expectation(description: "cancelled drain never runs")
        cancelledExpectation.isInverted = true
        helper.scheduleDeferredSwapChainDrain(delayMs: 20) {
            cancelledExpectation.fulfill()
        }
        XCTAssertTrue(helper.hasPendingDeferredDrain)
        helper.cancelDeferredSwapChainDrain()
        XCTAssertFalse(helper.hasPendingDeferredDrain)
        wait(for: [cancelledExpectation], timeout: 0.08)

        let firedExpectation = expectation(description: "rescheduled drain fires once")
        var firstFired = false
        helper.scheduleDeferredSwapChainDrain(delayMs: 50) {
            firstFired = true
        }
        helper.scheduleDeferredSwapChainDrain(delayMs: 15) {
            firedExpectation.fulfill()
        }
        wait(for: [firedExpectation], timeout: 1.0)
        XCTAssertFalse(firstFired)
    }

    // MARK: - Orthographic Multi-Prim HUD Math, Layout & Picking

    func testHudSlotAnchorsCoverAllEightSecondLifeSlots() {
        let aspect: Float = 2.0 // halfW = 1.0
        XCTAssertEqual(WorldHudMath.slotAnchor(attachmentPoint: 31, aspect: aspect), SIMD3<Float>(0, 0, 0))
        XCTAssertEqual(WorldHudMath.slotAnchor(attachmentPoint: 32, aspect: aspect), SIMD3<Float>(0, -1.0, 0.5))
        XCTAssertEqual(WorldHudMath.slotAnchor(attachmentPoint: 33, aspect: aspect), SIMD3<Float>(0, 0, 0.5))
        XCTAssertEqual(WorldHudMath.slotAnchor(attachmentPoint: 34, aspect: aspect), SIMD3<Float>(0, 1.0, 0.5))
        XCTAssertEqual(WorldHudMath.slotAnchor(attachmentPoint: 35, aspect: aspect), SIMD3<Float>(0, 0, 0))
        XCTAssertEqual(WorldHudMath.slotAnchor(attachmentPoint: 36, aspect: aspect), SIMD3<Float>(0, 1.0, -0.5))
        XCTAssertEqual(WorldHudMath.slotAnchor(attachmentPoint: 37, aspect: aspect), SIMD3<Float>(0, 0, -0.5))
        XCTAssertEqual(WorldHudMath.slotAnchor(attachmentPoint: 38, aspect: aspect), SIMD3<Float>(0, -1.0, -0.5))
    }

    func testHudLayoutStateShowAllHudsAndSnapshotSuppression() {
        var layout = WorldHudLayoutState(
            wornHuds: [
                WorldHudRef(localId: 10, label: "AO HUD", attachmentPoint: 34),
                WorldHudRef(localId: 20, label: "Dance HUD", attachmentPoint: 32),
            ]
        )
        XCTAssertTrue(layout.visibleHudRootIds.isEmpty)
        XCTAssertFalse(layout.hasVisibleHuds)

        layout.selectHud(localId: 10)
        XCTAssertEqual(layout.visibleHudRootIds, Set([10]))
        XCTAssertFalse(layout.showAllHuds)

        layout.setShowAllHuds(true)
        XCTAssertTrue(layout.showAllHuds)
        XCTAssertNil(layout.displayedHudId)
        XCTAssertEqual(layout.visibleHudRootIds, Set([10, 20]))

        layout.suppressedForSnapshot = true
        XCTAssertTrue(layout.visibleHudRootIds.isEmpty)
        XCTAssertFalse(layout.hasVisibleHuds)

        layout.suppressedForSnapshot = false
        XCTAssertEqual(layout.visibleHudRootIds, Set([10, 20]))

        layout.selectHud(localId: 20)
        XCTAssertFalse(layout.showAllHuds)
        XCTAssertEqual(layout.visibleHudRootIds, Set([20]))

        layout.selectHud(localId: nil)
        XCTAssertTrue(layout.visibleHudRootIds.isEmpty)
    }

    func testHudLayoutStateRlvaSuppressionPreservesDurableState() {
        var layout = WorldHudLayoutState(
            wornHuds: [
                WorldHudRef(localId: 10, label: "AO HUD", attachmentPoint: 34),
                WorldHudRef(localId: 20, label: "Dance HUD", attachmentPoint: 32),
            ]
        )
        layout.setShowAllHuds(true)
        layout.scale = 1.4
        XCTAssertEqual(layout.visibleHudRootIds, Set([10, 20]))

        // @showhud=n hides every worn HUD without touching the
        // durable visibility/layout state (Android 5eb564ab).
        layout.suppressedByRlva = true
        XCTAssertTrue(layout.visibleHudRootIds.isEmpty)
        XCTAssertFalse(layout.hasVisibleHuds)
        XCTAssertTrue(layout.showAllHuds)
        XCTAssertNil(layout.displayedHudId)
        XCTAssertEqual(layout.scale, 1.4, accuracy: 1e-5)

        layout.suppressedByRlva = false
        XCTAssertEqual(layout.visibleHudRootIds, Set([10, 20]))

        layout.selectHud(localId: 20)
        layout.suppressedByRlva = true
        XCTAssertTrue(layout.visibleHudRootIds.isEmpty)
        XCTAssertEqual(layout.displayedHudId, 20)
        layout.suppressedByRlva = false
        XCTAssertEqual(layout.visibleHudRootIds, Set([20]))
    }

    func testHudRayPickerDistinguishesChildButtonsDepthOrderAndUvTransform() throws {
        let viewport = SIMD2<Float>(800, 600)
        let customAppearance = WorldPrimFaceAppearance(
            faceIndex: 0,
            textureId: nil,
            color: SIMD4<Float>(1, 1, 1, 1),
            repeatU: 2.0,
            repeatV: 0.5,
            offsetU: 0.25,
            offsetV: -0.1,
            rotation: 0
        )
        let rootPanel = WorldRenderPrim(
            localId: 100,
            name: "HUD Root",
            position: SIMD3<Float>(0.05, 0, 0),
            scale: SIMD3<Float>(0.02, 0.6, 0.4),
            isScripted: true,
            parentId: 0,
            attachmentPoint: 35
        )
        let customFaces = Dictionary(uniqueKeysWithValues: (0 ..< 6).map { faceIdx in
            (
                faceIdx,
                WorldPrimFaceAppearance(
                    faceIndex: faceIdx,
                    textureId: nil,
                    color: SIMD4<Float>(1, 1, 1, 1),
                    repeatU: customAppearance.repeatU,
                    repeatV: customAppearance.repeatV,
                    offsetU: customAppearance.offsetU,
                    offsetV: customAppearance.offsetV,
                    rotation: customAppearance.rotation
                )
            )
        })
        let frontButtonA = WorldRenderPrim(
            localId: 101,
            name: "Button A",
            position: SIMD3<Float>(-0.02, 0.15, 0.05),
            scale: SIMD3<Float>(0.02, 0.14, 0.12),
            isScripted: true,
            parentId: 100,
            faceAppearances: customFaces,
            attachmentPoint: 35
        )
        let backButtonB = WorldRenderPrim(
            localId: 102,
            name: "Button B Behind A",
            position: SIMD3<Float>(0.08, 0.15, 0.05),
            scale: SIMD3<Float>(0.02, 0.14, 0.12),
            isScripted: true,
            parentId: 100,
            attachmentPoint: 35
        )
        let rightButtonC = WorldRenderPrim(
            localId: 103,
            name: "Button C",
            position: SIMD3<Float>(-0.02, -0.15, -0.05),
            scale: SIMD3<Float>(0.02, 0.14, 0.12),
            isScripted: true,
            parentId: 100,
            attachmentPoint: 35
        )
        let hudPrims = [rootPanel, frontButtonA, backButtonB, rightButtonC]
        var layout = WorldHudLayoutState(
            wornHuds: [WorldHudRef(localId: 100, label: "HUD Root", attachmentPoint: 35)]
        )
        layout.selectHud(localId: 100)

        let buttonAPoint = WorldHudMath.projectToViewport(
            hudPoint: frontButtonA.position,
            viewportSize: viewport,
            layout: layout
        )
        let hitA = try XCTUnwrap(WorldHudRayPicker.pickHudPrim(
            at: buttonAPoint,
            viewportSize: viewport,
            layout: layout,
            hudPrims: hudPrims
        ))
        XCTAssertEqual(hitA.localId, 101)
        XCTAssertTrue(hitA.isHudPrim)
        XCTAssertGreaterThanOrEqual(hitA.st.x, 0)
        XCTAssertLessThanOrEqual(hitA.st.x, 1)
        XCTAssertGreaterThanOrEqual(hitA.st.y, 0)
        XCTAssertLessThanOrEqual(hitA.st.y, 1)
        let expectedUvA = WorldHudMath.applyFaceUvTransform(st: hitA.st, appearance: customAppearance)
        XCTAssertEqual(hitA.uv.x, expectedUvA.x, accuracy: 1e-4)
        XCTAssertEqual(hitA.uv.y, expectedUvA.y, accuracy: 1e-4)

        let buttonCPoint = WorldHudMath.projectToViewport(
            hudPoint: rightButtonC.position,
            viewportSize: viewport,
            layout: layout
        )
        let hitC = try XCTUnwrap(WorldHudRayPicker.pickHudPrim(
            at: buttonCPoint,
            viewportSize: viewport,
            layout: layout,
            hudPrims: hudPrims
        ))
        XCTAssertEqual(hitC.localId, 103)

        // Scaling and panning keeps projected HUD coordinates aligned with ray picking.
        layout.adjustScale(delta: 0.4)
        layout.pan(deltaX: 0.3, deltaY: -0.2)
        let transformedC = WorldHudMath.projectToViewport(
            hudPoint: rightButtonC.position,
            viewportSize: viewport,
            layout: layout
        )
        let hitCAfterPan = try XCTUnwrap(WorldHudRayPicker.pickHudPrim(
            at: transformedC,
            viewportSize: viewport,
            layout: layout,
            hudPrims: hudPrims
        ))
        XCTAssertEqual(hitCAfterPan.localId, 103)
    }

    func testBaseWorldRenderEngineHudPickFallsThroughToWorldAndRespectsSnapshotSuppression() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        let worldPrim = WorldRenderPrim(
            localId: 42,
            name: "World Crate",
            position: SIMD3<Float>(138, 128, engine.avatarPosition.z + WorldCameraMath.avatarEyeHeightMeters),
            scale: SIMD3<Float>(2, 2, 2)
        )
        let hudRoot = WorldRenderPrim(
            localId: 200,
            name: "Center HUD",
            position: SIMD3<Float>(0.02, 0, 0),
            scale: SIMD3<Float>(0.02, 0.25, 0.25),
            isScripted: true,
            parentId: 0,
            attachmentPoint: 35
        )
        let hudChild = WorldRenderPrim(
            localId: 201,
            name: "Center Button",
            position: SIMD3<Float>(-0.02, 0, 0),
            scale: SIMD3<Float>(0.02, 0.12, 0.12),
            isScripted: true,
            parentId: 200,
            attachmentPoint: 35
        )
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            isConnected: true,
            prims: [worldPrim],
            wornHuds: [WorldHudRef(localId: 200, label: "Center HUD", attachmentPoint: 35)],
            hudPrims: [hudRoot, hudChild]
        ))
        engine.cameraState.mode = .mouselook
        engine.cameraState.yaw = 0
        engine.cameraState.pitch = 0

        let viewport = SIMD2<Float>(400, 300)
        let center = SIMD2<Float>(200, 150)

        // HUD hidden by default -> tap hits world prim.
        let worldHit = engine.pickObject(at: center, viewportSize: viewport)
        XCTAssertEqual(worldHit?.localId, 42)
        XCTAssertEqual(worldHit?.isHudPrim, false)

        // Focus HUD -> center tap hits front child prim.
        engine.selectHud(localId: 200)
        let hudHit = engine.pickObject(at: center, viewportSize: viewport)
        XCTAssertEqual(hudHit?.localId, 201)
        XCTAssertEqual(hudHit?.isHudPrim, true)

        // Snapshot suppression hides HUD from picking as well -> hits world prim.
        engine.setHudSuppressedForSnapshot(true)
        let suppressedHit = engine.pickObject(at: center, viewportSize: viewport)
        XCTAssertEqual(suppressedHit?.localId, 42)
        XCTAssertEqual(suppressedHit?.isHudPrim, false)

        // Re-enabling and switching to Show All HUDs restores HUD picking.
        engine.setHudSuppressedForSnapshot(false)
        engine.setShowAllHuds(true)
        let showAllHit = engine.pickObject(at: center, viewportSize: viewport)
        XCTAssertEqual(showAllHit?.localId, 201)
        XCTAssertEqual(showAllHit?.isHudPrim, true)
    }

    // MARK: - Disable Camera Constraints (Firestorm parity)

    func testDisableCameraConstraintsLiftsPoseZoomAndOrbitPinchTo512Meters() {
        var state = CameraRigCouplingState(mode: .freeOrbit, yaw: 0, pitch: 0, distance: 250)
        let avatarPos = SIMD3<Float>(128, 128, 22)

        // Default resolveCameraPose clamps at 64 m.
        let constrainedPose = WorldCameraMath.resolveCameraPose(
            cameraState: state,
            avatarPosition: avatarPos,
            hoverHeight: 0,
            fovDegrees: 60
        )
        XCTAssertEqual(simd_distance(constrainedPose.eye, constrainedPose.center), 64, accuracy: 1e-3)

        // Unconstrained resolveCameraPose honors 250 m and caps at 512 m.
        let unconstrainedPose = WorldCameraMath.resolveCameraPose(
            cameraState: state,
            avatarPosition: avatarPos,
            hoverHeight: 0,
            fovDegrees: 60,
            constraintsDisabled: true
        )
        XCTAssertEqual(simd_distance(unconstrainedPose.eye, unconstrainedPose.center), 250, accuracy: 1e-3)

        state.distance = 900
        let cappedPose = WorldCameraMath.resolveCameraPose(
            cameraState: state,
            avatarPosition: avatarPos,
            hoverHeight: 0,
            fovDegrees: 60,
            constraintsDisabled: true
        )
        XCTAssertEqual(simd_distance(cappedPose.eye, cappedPose.center), 512, accuracy: 1e-3)

        // Non-finite distance falls back cleanly without NaN.
        state.distance = .nan
        let safePose = WorldCameraMath.resolveCameraPose(
            cameraState: state,
            avatarPosition: avatarPos,
            hoverHeight: 0,
            fovDegrees: 60,
            constraintsDisabled: true
        )
        XCTAssertTrue(safePose.eye.x.isFinite && safePose.eye.y.isFinite && safePose.eye.z.isFinite)
        XCTAssertEqual(
            simd_distance(safePose.eye, safePose.center),
            CameraRigCouplingPolicy.defaultDistance,
            accuracy: 1e-3
        )

        // Engine zoomCamera, handlePinchScale, re-enabling constraints, and resetCamera.
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        XCTAssertFalse(engine.disableCameraConstraints)
        engine.zoomCamera(deltaMeters: 200)
        XCTAssertEqual(engine.cameraState.distance, 64, accuracy: 1e-4)

        engine.disableCameraConstraints = true
        engine.zoomCamera(deltaMeters: 200)
        XCTAssertEqual(engine.cameraState.distance, 264, accuracy: 1e-4)
        XCTAssertEqual(simd_distance(engine.cameraPose.eye, engine.cameraPose.center), 264, accuracy: 1e-3)

        engine.handlePinchScale(0.25)
        XCTAssertEqual(engine.cameraState.distance, 512, accuracy: 1e-4)
        XCTAssertEqual(simd_distance(engine.cameraPose.eye, engine.cameraPose.center), 512, accuracy: 1e-3)

        // Re-enabling constraints clamps pose immediately and clamps state on next zoom step.
        engine.disableCameraConstraints = false
        XCTAssertEqual(simd_distance(engine.cameraPose.eye, engine.cameraPose.center), 64, accuracy: 1e-3)
        engine.zoomCamera(deltaMeters: 0)
        XCTAssertEqual(engine.cameraState.distance, 64, accuracy: 1e-4)

        // resetCamera always returns to defaultDistance (7.5 m) even when constraints are disabled.
        engine.disableCameraConstraints = true
        engine.zoomCamera(deltaMeters: 300)
        engine.resetCamera()
        XCTAssertEqual(engine.cameraState.mode, .follow)
        XCTAssertEqual(engine.cameraState.distance, CameraRigCouplingPolicy.defaultDistance, accuracy: 1e-4)

        // WorldOrbitCameraPose.applyPinchScale defaults to 80 m and allows 512 m when unconstrained.
        var orbitPose = WorldOrbitCameraPose.default
        orbitPose.applyPinchScale(0.01)
        XCTAssertEqual(orbitPose.distanceMeters, WorldOrbitCameraPose.maxDistanceMeters, accuracy: 1e-4)

        orbitPose.applyPinchScale(0.1, maxDistanceMeters: WorldOrbitCameraPose.unconstrainedMaxDistanceMeters)
        XCTAssertEqual(orbitPose.distanceMeters, 512, accuracy: 1e-4)

        orbitPose.applyPinchScale(.nan, maxDistanceMeters: WorldOrbitCameraPose.unconstrainedMaxDistanceMeters)
        XCTAssertEqual(orbitPose.distanceMeters, 512, accuracy: 1e-4)

        orbitPose.applyPinchScale(1.0, maxDistanceMeters: .nan)
        XCTAssertEqual(orbitPose.distanceMeters, WorldOrbitCameraPose.maxDistanceMeters, accuracy: 1e-4)
    }

    func testFocusOnWorldPointCentersCameraAndClearsOnMovementResetAndRegionChange() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        engine.avatarPosition = SIMD3<Float>(128, 128, 25)
        engine.hoverHeight = 0.25
        let target = SIMD3<Float>(160, 145, 42)

        engine.focusOnWorldPoint(target)
        XCTAssertEqual(engine.cameraState.mode, .freeOrbit)
        XCTAssertTrue(engine.cameraState.hasFocusTarget)

        let focusedPose = engine.cameraPose
        XCTAssertEqual(focusedPose.center.x, target.x, accuracy: 1e-3)
        XCTAssertEqual(focusedPose.center.y, target.y, accuracy: 1e-3)
        XCTAssertEqual(focusedPose.center.z, target.z, accuracy: 1e-3)
        XCTAssertEqual(
            simd_length(focusedPose.center - focusedPose.eye),
            CameraRigCouplingPolicy.defaultFocusDistance,
            accuracy: 1e-3
        )

        // Moving the avatar clears focus and restores normal avatar follow.
        var locomotion = MovementLocomotionState()
        locomotion.forward = 1
        engine.updateMovementStep(locomotion: locomotion, dt: 0.016)
        XCTAssertEqual(engine.cameraState.mode, .follow)
        XCTAssertFalse(engine.cameraState.hasFocusTarget)
        XCTAssertEqual(engine.cameraState.freeOffset, .zero)

        // Reset Camera clears focus and restores normal avatar follow.
        engine.focusOnWorldPoint(target)
        XCTAssertTrue(engine.cameraState.hasFocusTarget)
        engine.resetCamera()
        XCTAssertEqual(engine.cameraState.mode, .follow)
        XCTAssertFalse(engine.cameraState.hasFocusTarget)
        XCTAssertEqual(engine.cameraState.freeOffset, .zero)

        // Switching region clears focus and resets freeOffset.
        engine.focusOnWorldPoint(target)
        XCTAssertTrue(engine.cameraState.hasFocusTarget)
        engine.clearFocusTargetForRegionChange()
        XCTAssertEqual(engine.cameraState.mode, .follow)
        XCTAssertFalse(engine.cameraState.hasFocusTarget)
        XCTAssertEqual(engine.cameraState.freeOffset, .zero)
    }

    @MainActor
    func testRenderingSettingsStorePersistsDisableCameraConstraints() {
        let key = RenderingSettingsStore.disableCameraConstraintsDefaultsKey
        let previousValue = UserDefaults.standard.object(forKey: key)
        defer {
            if let previousValue {
                UserDefaults.standard.set(previousValue, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }

        UserDefaults.standard.removeObject(forKey: key)
        let store = RenderingSettingsStore()
        XCTAssertFalse(store.disableCameraConstraints)

        store.setDisableCameraConstraints(true)
        XCTAssertTrue(store.disableCameraConstraints)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: key))

        let reloaded = RenderingSettingsStore()
        XCTAssertTrue(reloaded.disableCameraConstraints)

        store.setDisableCameraConstraints(false)
        XCTAssertFalse(store.disableCameraConstraints)
        XCTAssertFalse(UserDefaults.standard.bool(forKey: key))
    }

    // MARK: - 4 Hz Scene Sync Version Gating, Incremental Cache Diffing & A11y Throttling

    func testSyncLiveSceneWithSameVersionSkipsCacheRebuildsAndVirtualNodeInvalidation() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        var invalidationCount = 0
        var invalidationReasons: [VirtualNodeInvalidationReason] = []
        var primsUpdatedCount = 0
        engine.onVirtualNodesInvalidated = { invalidationCount += 1 }
        engine.onVirtualNodesInvalidatedWithReason = { invalidationReasons.append($0) }
        engine.onScenePrimsUpdated = { _ in primsUpdatedCount += 1 }

        let primA = WorldRenderPrim(
            localId: 101,
            name: "Prim A",
            position: SIMD3<Float>(128, 128, 22),
            scale: SIMD3<Float>(1, 1, 1)
        )
        let hud = WorldHudRef(localId: 500, label: "Test HUD", attachmentPoint: 35)
        let snapshot = WorldLiveSceneSnapshot(
            sceneVersion: 42,
            isConnected: true,
            prims: [primA],
            wornHuds: [hud]
        )

        let rebuildsBeforeFirst = engine.sceneCacheRebuildCount
        engine.syncLiveScene(snapshot)
        XCTAssertEqual(engine.sceneCacheRebuildCount, rebuildsBeforeFirst + 1)
        XCTAssertEqual(invalidationCount, 1)
        XCTAssertEqual(invalidationReasons, [.sceneSync])
        XCTAssertEqual(primsUpdatedCount, 1)

        // Calling syncLiveScene again with the same sceneVersion and connection state
        // must perform zero cache rebuilds, zero octree mutations, and zero a11y invalidations.
        let octreeVersionBeforeIdle = engine.sceneCullIndex.version
        engine.syncLiveScene(snapshot)
        XCTAssertEqual(engine.sceneCacheRebuildCount, rebuildsBeforeFirst + 1)
        XCTAssertEqual(engine.incrementalSceneSyncCount, 0)
        XCTAssertEqual(engine.sceneCullIndex.version, octreeVersionBeforeIdle)
        XCTAssertEqual(invalidationCount, 1)
        XCTAssertEqual(invalidationReasons.count, 1)
        XCTAssertEqual(primsUpdatedCount, 1)
        XCTAssertFalse(engine.lastSyncChangedPrims)
        XCTAssertFalse(engine.lastSyncChangedHuds)
    }

    func testSyncLiveSceneIncrementalDiffUpdatesOnlyChangedPrimWithoutClearingOctree() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let prim1 = WorldRenderPrim(
            localId: 1001,
            name: "Static Bench",
            position: SIMD3<Float>(120, 128, 22),
            scale: SIMD3<Float>(1, 1, 1)
        )
        let prim2 = WorldRenderPrim(
            localId: 1002,
            name: "Moving Crate",
            position: SIMD3<Float>(130, 128, 22),
            scale: SIMD3<Float>(1, 1, 1)
        )
        let prim3 = WorldRenderPrim(
            localId: 1003,
            name: "Static Lamp",
            position: SIMD3<Float>(140, 128, 22),
            scale: SIMD3<Float>(1, 1, 1),
            isWaterPrim: true
        )

        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 10,
            isConnected: true,
            prims: [prim1, prim2, prim3]
        ))
        let rebuildsAfterInitial = engine.sceneCacheRebuildCount
        let matrix1Before = engine.cachedPrimModelMatrices[1001]
        let matrix3Before = engine.cachedPrimModelMatrices[1003]
        let octreeVersionBefore = engine.sceneCullIndex.version

        // Modify only prim2's position and advance sceneVersion.
        var movedPrim2 = prim2
        movedPrim2.position = SIMD3<Float>(135, 132, 24)
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 11,
            isConnected: true,
            prims: [prim1, movedPrim2, prim3]
        ))

        XCTAssertEqual(engine.sceneCacheRebuildCount, rebuildsAfterInitial, "Incremental sync must not call rebuildSceneCaches")
        XCTAssertEqual(engine.incrementalSceneSyncCount, 1)
        XCTAssertEqual(engine.lastIncrementalUpsertCount, 1)
        XCTAssertEqual(engine.lastIncrementalRemoveCount, 0)
        // Exactly one octree upsert should have bumped SceneStore.version by 1 (no clear + N upserts).
        XCTAssertEqual(engine.sceneCullIndex.version, octreeVersionBefore + 1)
        XCTAssertEqual(engine.sceneCullIndex.objectCount, 3)
        XCTAssertEqual(engine.cachedPrimModelMatrices[1001], matrix1Before)
        XCTAssertEqual(engine.cachedPrimModelMatrices[1003], matrix3Before)
        XCTAssertEqual(engine.sceneCullIndex.object(localId: 1002)?.position, movedPrim2.position)
        XCTAssertTrue(engine.waterHiddenLocalIds.contains(1003))

        // Remove prim3 incrementally without clearing unaffected entries.
        let octreeVersionBeforeRemove = engine.sceneCullIndex.version
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 12,
            isConnected: true,
            prims: [prim1, movedPrim2]
        ))
        XCTAssertEqual(engine.sceneCacheRebuildCount, rebuildsAfterInitial)
        XCTAssertEqual(engine.lastIncrementalUpsertCount, 0)
        XCTAssertEqual(engine.lastIncrementalRemoveCount, 1)
        XCTAssertEqual(engine.sceneCullIndex.version, octreeVersionBeforeRemove + 1)
        XCTAssertEqual(engine.sceneCullIndex.objectCount, 2)
        XCTAssertNil(engine.cachedPrimModelMatrices[1003])
        XCTAssertNil(engine.primsByLocalId[1003])
        XCTAssertFalse(engine.waterHiddenLocalIds.contains(1003))
        XCTAssertNotNil(engine.sceneCullIndex.object(localId: 1001))
        XCTAssertNotNil(engine.sceneCullIndex.object(localId: 1002))
    }

    func testSyncLiveSceneResetsCachesOnDisconnectAndRegionCrossing() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let primA = WorldRenderPrim(
            localId: 201,
            name: "Region A Prim",
            position: SIMD3<Float>(128, 128, 22),
            scale: SIMD3<Float>(1, 1, 1)
        )
        engine.syncLiveScene(WorldLiveSceneSnapshot(sceneVersion: 50, isConnected: true, prims: [primA]))
        let rebuildsAfterConnect = engine.sceneCacheRebuildCount

        // Region crossing resets sceneVersion downwards -> triggers full rebuild & octree clear.
        let primB = WorldRenderPrim(
            localId: 301,
            name: "Region B Prim",
            position: SIMD3<Float>(64, 64, 25),
            scale: SIMD3<Float>(2, 2, 2)
        )
        engine.syncLiveScene(WorldLiveSceneSnapshot(sceneVersion: 1, isConnected: true, prims: [primB]))
        XCTAssertEqual(engine.sceneCacheRebuildCount, rebuildsAfterConnect + 1)
        XCTAssertEqual(engine.sceneCullIndex.objectCount, 1)
        XCTAssertNil(engine.primsByLocalId[201])
        XCTAssertNotNil(engine.primsByLocalId[301])

        // Transitioning connected -> disconnected triggers full cache reset & octree clear.
        let rebuildsBeforeDisconnect = engine.sceneCacheRebuildCount
        engine.syncLiveScene(WorldLiveSceneSnapshot(sceneVersion: 0, isConnected: false, prims: []))
        XCTAssertFalse(engine.hasLiveSceneSnapshot)
        XCTAssertEqual(engine.sceneCacheRebuildCount, rebuildsBeforeDisconnect + 1)
        XCTAssertEqual(engine.sceneCullIndex.objectCount, 0)
        XCTAssertTrue(engine.cachedPrimModelMatrices.isEmpty)
    }

    func testVirtualNodeInvalidationThrottleLimitsSceneSyncToOneHzAndKeepsHudGesturesImmediate() {
        var throttle = VirtualNodeInvalidationThrottle(sceneMinIntervalSeconds: 1.0)

        // First scene-driven invalidation fires immediately at t = 10.0.
        XCTAssertTrue(throttle.shouldInvalidate(reason: .sceneSync, now: 10.0))
        // Subsequent 4 Hz scene-driven ticks within 1.0 s are suppressed.
        XCTAssertFalse(throttle.shouldInvalidate(reason: .sceneSync, now: 10.25))
        XCTAssertFalse(throttle.shouldInvalidate(reason: .sceneSync, now: 10.50))
        XCTAssertFalse(throttle.shouldInvalidate(reason: .sceneSync, now: 10.75))
        // At t = 11.0 (1.0 s elapsed), scene-driven invalidation fires again.
        XCTAssertTrue(throttle.shouldInvalidate(reason: .sceneSync, now: 11.0))

        // Direct HUD gesture invalidations must fire immediately even 50 ms after a scene sync.
        XCTAssertTrue(throttle.shouldInvalidate(reason: .hudGesture, now: 11.05))
        XCTAssertTrue(throttle.shouldInvalidate(reason: .hudGesture, now: 11.10))
        // Scene-driven update right after HUD gesture stays throttled until 1.0 s elapses.
        XCTAssertFalse(throttle.shouldInvalidate(reason: .sceneSync, now: 11.35))
        XCTAssertTrue(throttle.shouldInvalidate(reason: .sceneSync, now: 12.10))

        // Verify BaseWorldRenderEngine tags HUD gestures as .hudGesture and scene updates as .sceneSync.
        let engine = BaseWorldRenderEngine(backend: .metal)
        var reasons: [VirtualNodeInvalidationReason] = []
        engine.onVirtualNodesInvalidatedWithReason = { reasons.append($0) }

        let hudRef = WorldHudRef(localId: 700, label: "Control HUD", attachmentPoint: 35)
        engine.syncLiveScene(WorldLiveSceneSnapshot(
            sceneVersion: 1,
            isConnected: true,
            prims: [],
            wornHuds: [hudRef]
        ))
        XCTAssertEqual(reasons, [.sceneSync])

        reasons.removeAll()
        engine.selectHud(localId: 700)
        engine.handleWorldDrag(deltaX: 12, deltaY: -8)
        engine.handlePinchScale(1.15)
        engine.adjustHudScale(delta: 0.1)
        engine.resetHudLayout()
        XCTAssertEqual(reasons, [.hudGesture, .hudGesture, .hudGesture, .hudGesture, .hudGesture])
    }

    @MainActor
    func testRenderingSettingsStoreFetchLiveSceneSnapshotResultSkipsUnchangedPublish() {
        let store = RenderingSettingsStore()
        let initialSnapshot = WorldLiveSceneSnapshot(
            sceneVersion: 5,
            isConnected: true,
            prims: [WorldRenderPrim(localId: 1, name: "Cube", position: .zero, scale: SIMD3<Float>(1, 1, 1))]
        )
        var providerCalls = 0
        var shouldReturnUnchanged = false
        store.liveSceneSnapshotResultProvider = { _, forceRefresh in
            providerCalls += 1
            if !forceRefresh && shouldReturnUnchanged {
                return .unchanged
            }
            return .updated(initialSnapshot)
        }

        let first = store.fetchLiveSceneSnapshotResult(terrainHeights: [])
        XCTAssertEqual(first, .updated(initialSnapshot))
        XCTAssertEqual(store.liveSceneRevision, 1)
        XCTAssertEqual(providerCalls, 1)

        shouldReturnUnchanged = true
        let second = store.fetchLiveSceneSnapshotResult(terrainHeights: [])
        XCTAssertEqual(second, .unchanged)
        XCTAssertEqual(store.liveSceneRevision, 1)
        XCTAssertEqual(providerCalls, 2)
    }

    func testTwoThousandPrimSyncBenchmarkIdleAndIncrementalFasterThanFullRebuild() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        var prims: [WorldRenderPrim] = []
        prims.reserveCapacity(2_000)
        for i in 0 ..< 2_000 {
            let gx = Float((i % 50) * 4 + 28)
            let gy = Float((i / 50) * 4 + 28)
            let gz = Float(22 + (i % 5))
            prims.append(WorldRenderPrim(
                localId: Int64(20_000 + i),
                name: "SyncBenchPrim_\(i)",
                position: SIMD3<Float>(gx, gy, gz),
                scale: SIMD3<Float>(1.2, 1.2, 1.2)
            ))
        }

        let baseSnapshot = WorldLiveSceneSnapshot(sceneVersion: 1, isConnected: true, prims: prims)
        engine.syncLiveScene(baseSnapshot)

        let iterations = 20

        // Baseline: full rebuildSceneCaches() across 2,000 prims.
        let fullStart = CFAbsoluteTimeGetCurrent()
        for _ in 0 ..< iterations {
            engine.rebuildSceneCaches()
        }
        let fullElapsedMs = (CFAbsoluteTimeGetCurrent() - fullStart) * 1000.0 / Double(iterations)

        // Idle ticks: same sceneVersion -> zero cache work.
        let rebuildsBeforeIdle = engine.sceneCacheRebuildCount
        let idleStart = CFAbsoluteTimeGetCurrent()
        for _ in 0 ..< iterations {
            engine.syncLiveScene(baseSnapshot)
        }
        let idleElapsedMs = (CFAbsoluteTimeGetCurrent() - idleStart) * 1000.0 / Double(iterations)
        XCTAssertEqual(engine.sceneCacheRebuildCount, rebuildsBeforeIdle)

        // Single-prim update ticks: incremental diff updates only 1 of 2,000 prims.
        let rebuildsBeforeIncremental = engine.sceneCacheRebuildCount
        var mutablePrims = prims
        let incStart = CFAbsoluteTimeGetCurrent()
        for step in 0 ..< iterations {
            mutablePrims[0].position.x = 28.0 + Float(step + 1) * 0.5
            let nextSnapshot = WorldLiveSceneSnapshot(
                sceneVersion: Int64(2 + step),
                isConnected: true,
                prims: mutablePrims
            )
            engine.syncLiveScene(nextSnapshot)
        }
        let incElapsedMs = (CFAbsoluteTimeGetCurrent() - incStart) * 1000.0 / Double(iterations)
        XCTAssertEqual(engine.sceneCacheRebuildCount, rebuildsBeforeIncremental)
        XCTAssertEqual(engine.lastIncrementalUpsertCount, 1)
        XCTAssertEqual(engine.lastIncrementalRemoveCount, 0)

        XCTAssertLessThan(
            idleElapsedMs,
            fullElapsedMs,
            String(
                format: "Idle sync (%.3f ms) should be faster than full 2,000-prim rebuild (%.3f ms)",
                idleElapsedMs,
                fullElapsedMs
            )
        )
        XCTAssertLessThan(
            incElapsedMs,
            fullElapsedMs,
            String(
                format: "Single-prim incremental sync (%.3f ms) should be faster than full 2,000-prim rebuild (%.3f ms)",
                incElapsedMs,
                fullElapsedMs
            )
        )
    }

    func testWorldLiveSceneSyncTokenDetectsEveryInputChange() {
        let base = WorldLiveSceneSyncToken(
            sessionIdentifier: 1,
            sceneVersion: 10,
            animeshCount: 1,
            animeshDigest: 99,
            waterFogSettings: .default,
            waterPrimDrawCount: 2,
            terrainHeights: [20.0, 21.0],
            lifecycleState: .idle
        )
        XCTAssertEqual(base, base)
        XCTAssertNotEqual(base, WorldLiveSceneSyncToken(
            sessionIdentifier: 2,
            sceneVersion: 10,
            animeshCount: 1,
            animeshDigest: 99,
            waterFogSettings: .default,
            waterPrimDrawCount: 2,
            terrainHeights: [20.0, 21.0],
            lifecycleState: .idle
        ))
        XCTAssertNotEqual(base, WorldLiveSceneSyncToken(
            sessionIdentifier: 1,
            sceneVersion: 11,
            animeshCount: 1,
            animeshDigest: 99,
            waterFogSettings: .default,
            waterPrimDrawCount: 2,
            terrainHeights: [20.0, 21.0],
            lifecycleState: .idle
        ))
        XCTAssertNotEqual(base, WorldLiveSceneSyncToken(
            sessionIdentifier: 1,
            sceneVersion: 10,
            animeshCount: 2,
            animeshDigest: 99,
            waterFogSettings: .default,
            waterPrimDrawCount: 2,
            terrainHeights: [20.0, 21.0],
            lifecycleState: .idle
        ))
        XCTAssertNotEqual(base, WorldLiveSceneSyncToken(
            sessionIdentifier: 1,
            sceneVersion: 10,
            animeshCount: 1,
            animeshDigest: 99,
            waterFogSettings: .default,
            waterPrimDrawCount: 3,
            terrainHeights: [20.0, 21.0],
            lifecycleState: .idle
        ))
        XCTAssertNotEqual(base, WorldLiveSceneSyncToken(
            sessionIdentifier: 1,
            sceneVersion: 10,
            animeshCount: 1,
            animeshDigest: 99,
            waterFogSettings: .default,
            waterPrimDrawCount: 2,
            terrainHeights: [20.0, 22.0],
            lifecycleState: .idle
        ))
        XCTAssertNotEqual(base, WorldLiveSceneSyncToken(
            sessionIdentifier: 1,
            sceneVersion: 10,
            animeshCount: 1,
            animeshDigest: 99,
            waterFogSettings: .default,
            waterPrimDrawCount: 2,
            terrainHeights: [20.0, 21.0],
            lifecycleState: .working
        ))
    }

    #if !canImport(LinkpointCore)
        @MainActor
        func testWorldViewportHostControllerSyncLiveSceneEmitsZeroBottomEndChangesWhenHudUnchanged() {
            let engine = BaseWorldRenderEngine(backend: .metal)
            let controller = WorldViewportHostController(engine: engine)
            let renderingStore = RenderingSettingsStore()
            let teleportStore = TeleportStore()
            let lifecycleStore = SessionLifecycleStore()

            let hudRef = WorldHudRef(localId: 900, label: "HUD A", attachmentPoint: 35)
            engine.syncScene(prims: [], wornHuds: [hudRef])
            controller.syncLiveScene(
                renderingStore: renderingStore,
                teleportStore: teleportStore,
                lifecycleStore: lifecycleStore
            )
            XCTAssertEqual(controller.bottomEnd.wornHuds, [hudRef])

            var bottomEndChanged = false
            withObservationTracking {
                _ = controller.bottomEnd
            } onChange: {
                bottomEndChanged = true
            }

            // Second idle sync with unchanged HUD state must not trigger bottomEnd observation invalidation.
            controller.syncLiveScene(
                renderingStore: renderingStore,
                teleportStore: teleportStore,
                lifecycleStore: lifecycleStore
            )
            XCTAssertFalse(bottomEndChanged)

            // Changing displayedHudId must trigger bottomEnd observation invalidation once.
            engine.selectHud(localId: 900)
            controller.syncLiveScene(
                renderingStore: renderingStore,
                teleportStore: teleportStore,
                lifecycleStore: lifecycleStore
            )
            XCTAssertTrue(bottomEndChanged)
            XCTAssertEqual(controller.bottomEnd.displayedHudId, 900)
        }
    #endif

    // MARK: - 3D In-World Name Tags & Hover Text Projection

    func testProjectedWorldLabelsProjectsAvatarsAndHoverTextWithColorAndFriendCoding() throws {
        let engine = BaseWorldRenderEngine(backend: .metal)
        engine.avatarPosition = SIMD3<Float>(100, 100, 20)
        engine.cameraState.mode = .mouselook
        engine.cameraState.yaw = 0 // Looking along +X
        engine.cameraState.pitch = 0
        engine.fovDegrees = 60

        let friendAvatar = WorldRenderPrim(
            localId: 101,
            name: "Avatar 101",
            position: SIMD3<Float>(110, 100, 20),
            scale: SIMD3<Float>(0.5, 0.5, 1.8),
            isAvatar: true,
            avatarDisplayName: "Alice Wonderland",
            avatarUsername: "alice.resident",
            isFriend: true
        )
        let strangerAvatar = WorldRenderPrim(
            localId: 102,
            name: "Bob Resident",
            position: SIMD3<Float>(115, 102, 20),
            scale: SIMD3<Float>(0.5, 0.5, 1.8),
            isAvatar: true,
            avatarDisplayName: "Bob Resident",
            avatarUsername: "Bob Resident",
            isFriend: false
        )
        let vendorPrim = WorldRenderPrim(
            localId: 201,
            name: "Vendor",
            hoverText: "Tip Jar\nL$50 suggested",
            hoverTextColor: SIMD3<Float>(0.2, 0.9, 0.4),
            hoverTextAlpha: 0.85,
            position: SIMD3<Float>(108, 99, 20.5),
            scale: SIMD3<Float>(1.0, 1.0, 1.2)
        )
        engine.syncScene(prims: [friendAvatar, strangerAvatar, vendorPrim], wornHuds: [])

        var settings = WorldOverlayLabelSettings.default
        settings.showUsername = true
        settings.showDistance = true
        settings.friendHighlightColor = .amber

        let viewport = SIMD2<Float>(800, 600)
        let labels = engine.projectedWorldLabels(viewportSize: viewport, settings: settings)
        XCTAssertEqual(labels.count, 3)

        // Back-to-front order: farthest (102 at +15m) -> middle (101 at +10m) -> nearest (201 at +8m)
        XCTAssertEqual(labels.map(\.localId), [102, 101, 201])

        let friendLabel = try XCTUnwrap(labels.first { $0.localId == 101 })
        XCTAssertEqual(friendLabel.kind, .avatarNameTag)
        XCTAssertEqual(friendLabel.primaryText, "Alice Wonderland")
        XCTAssertEqual(friendLabel.secondaryText, "alice.resident")
        XCTAssertTrue(friendLabel.isFriend)
        XCTAssertEqual(friendLabel.color, WorldNameTagFriendColor.amber.rgb)
        XCTAssertNotNil(friendLabel.distanceText)
        XCTAssertEqual(friendLabel.screenX, 400, accuracy: 2.0)
        XCTAssertGreaterThan(friendLabel.screenY, 0)
        XCTAssertLessThan(friendLabel.screenY, 600)

        // Duplicate username matching display name is suppressed on secondaryText.
        let strangerLabel = try XCTUnwrap(labels.first { $0.localId == 102 })
        XCTAssertNil(strangerLabel.secondaryText)
        XCTAssertFalse(strangerLabel.isFriend)
        XCTAssertEqual(strangerLabel.color, SIMD3<Float>(1, 1, 1))

        let vendorLabel = try XCTUnwrap(labels.first { $0.localId == 201 })
        XCTAssertEqual(vendorLabel.kind, .objectHoverText)
        XCTAssertEqual(vendorLabel.primaryText, "Tip Jar\nL$50 suggested")
        XCTAssertEqual(vendorLabel.color.x, 0.2, accuracy: 0.001)
        XCTAssertEqual(vendorLabel.color.y, 0.9, accuracy: 0.001)
        XCTAssertEqual(vendorLabel.color.z, 0.4, accuracy: 0.001)
        XCTAssertEqual(vendorLabel.alpha, 0.85, accuracy: 0.01)
    }

    func testProjectedWorldLabelsFiltersWaterMarkersZeroAlphaHudsSelfAndBehindCamera() {
        let engine = BaseWorldRenderEngine(backend: .metalReduced)
        engine.avatarPosition = SIMD3<Float>(100, 100, 20)
        engine.cameraState.mode = .mouselook
        engine.cameraState.yaw = 0
        engine.cameraState.pitch = 0

        let prims: [WorldRenderPrim] = [
            // Self avatar -> excluded
            WorldRenderPrim(
                localId: 1,
                name: "Self",
                position: SIMD3<Float>(105, 100, 20),
                isAvatar: true,
                isSelfAvatar: true
            ),
            // Behind camera -> excluded
            WorldRenderPrim(
                localId: 2,
                name: "Behind",
                position: SIMD3<Float>(90, 100, 20),
                isAvatar: true,
                avatarDisplayName: "Behind Resident"
            ),
            // Water marker by text -> excluded
            WorldRenderPrim(
                localId: 3,
                name: "Water",
                hoverText: "LP_WATER:1",
                hoverTextAlpha: 1.0,
                position: SIMD3<Float>(106, 100, 20)
            ),
            // Water prim by flag -> excluded
            WorldRenderPrim(
                localId: 4,
                name: "WaterFlag",
                hoverText: "Visible text on water prim",
                hoverTextAlpha: 1.0,
                position: SIMD3<Float>(106, 100, 20),
                isWaterPrim: true
            ),
            // Zero-alpha hover text -> excluded
            WorldRenderPrim(
                localId: 5,
                name: "HiddenText",
                hoverText: "Invisible",
                hoverTextAlpha: 0.0,
                position: SIMD3<Float>(106, 100, 20)
            ),
            // Worn HUD attachment (point 31 = HUD Center 2) -> excluded
            WorldRenderPrim(
                localId: 6,
                name: "HudButton",
                hoverText: "HUD Hover",
                hoverTextAlpha: 1.0,
                position: SIMD3<Float>(106, 100, 20),
                attachmentPoint: 31
            ),
            // Valid in-world hover text -> included
            WorldRenderPrim(
                localId: 7,
                name: "ValidSign",
                hoverText: "Welcome!",
                hoverTextAlpha: 1.0,
                position: SIMD3<Float>(108, 100, 20)
            ),
        ]
        engine.syncScene(prims: prims, wornHuds: [])

        let labels = engine.projectedWorldLabels(
            viewportSize: SIMD2<Float>(800, 600),
            settings: .default
        )
        XCTAssertEqual(labels.map(\.localId), [7])
    }

    func testProjectedWorldLabelsSortsBackToFrontAppliesDistanceFadeAndCapsNearest() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        engine.avatarPosition = SIMD3<Float>(100, 100, 20)
        engine.cameraState.mode = .mouselook
        engine.cameraState.yaw = 0
        engine.cameraState.pitch = 0

        var prims: [WorldRenderPrim] = []
        for idx in 1 ... 60 {
            let dist = Float(idx) // 1 m ... 60 m ahead
            prims.append(WorldRenderPrim(
                localId: Int64(idx),
                name: "Resident \(idx)",
                position: SIMD3<Float>(100 + dist, 100, 20),
                isAvatar: true,
                avatarDisplayName: "Resident \(idx)"
            ))
        }
        engine.syncScene(prims: prims, wornHuds: [])

        var settings = WorldOverlayLabelSettings.default
        settings.maxLabelDistanceMeters = 64
        settings.maxVisibleLabels = 48

        let labels = engine.projectedWorldLabels(
            viewportSize: SIMD2<Float>(800, 600),
            settings: settings
        )
        XCTAssertEqual(labels.count, 48)
        // Nearest 48 retained (ids 1...48), sorted back-to-front (48 down to 1).
        XCTAssertEqual(labels.first?.localId, 48)
        XCTAssertEqual(labels.last?.localId, 1)

        // Verify distance fade beyond 75% of maxDistance (48 m of 64 m -> still ~1.0; at 56 m -> ~0.5).
        let fadePrim = WorldRenderPrim(
            localId: 999,
            name: "Far",
            position: SIMD3<Float>(156, 100, 20),
            isAvatar: true,
            avatarDisplayName: "Far Resident"
        )
        engine.syncScene(prims: [fadePrim], wornHuds: [])
        let faded = engine.projectedWorldLabels(
            viewportSize: SIMD2<Float>(800, 600),
            settings: settings
        )
        XCTAssertEqual(faded.count, 1)
        XCTAssertLessThan(faded[0].alpha, 0.7)
        XCTAssertGreaterThan(faded[0].alpha, 0.2)
    }

    func testProjectedWorldLabelsRespectsNameTagVisibilityModesAndFloatingTextToggle() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        engine.avatarPosition = SIMD3<Float>(100, 100, 20)
        engine.cameraState.mode = .mouselook
        engine.cameraState.yaw = 0
        engine.cameraState.pitch = 0

        let nearAvatar = WorldRenderPrim(
            localId: 10,
            name: "Near",
            position: SIMD3<Float>(110, 100, 20),
            isAvatar: true,
            avatarDisplayName: "Near Resident"
        )
        let farAvatar = WorldRenderPrim(
            localId: 11,
            name: "Far",
            position: SIMD3<Float>(135, 100, 20),
            isAvatar: true,
            avatarDisplayName: "Far Resident"
        )
        let hoverObject = WorldRenderPrim(
            localId: 12,
            name: "Sign",
            hoverText: "Info",
            position: SIMD3<Float>(112, 100, 20)
        )
        engine.syncScene(prims: [nearAvatar, farAvatar, hoverObject], wornHuds: [])

        // Nearby only caps avatar name tags at 20 m while keeping object text.
        var nearbySettings = WorldOverlayLabelSettings.default
        nearbySettings.nameTagMode = .nearbyOnly
        nearbySettings.maxLabelDistanceMeters = 64
        let nearbyLabels = engine.projectedWorldLabels(
            viewportSize: SIMD2<Float>(800, 600),
            settings: nearbySettings
        )
        XCTAssertEqual(nearbyLabels.map(\.localId), [12, 10])

        // Name tags off + floating object text on -> only object text.
        var objectsOnly = WorldOverlayLabelSettings.default
        objectsOnly.nameTagMode = .off
        objectsOnly.showFloatingObjectText = true
        let objectLabels = engine.projectedWorldLabels(
            viewportSize: SIMD2<Float>(800, 600),
            settings: objectsOnly
        )
        XCTAssertEqual(objectLabels.map(\.localId), [12])

        // Both off -> empty.
        var allOff = WorldOverlayLabelSettings.default
        allOff.nameTagMode = .off
        allOff.showFloatingObjectText = false
        XCTAssertTrue(engine.projectedWorldLabels(
            viewportSize: SIMD2<Float>(800, 600),
            settings: allOff
        ).isEmpty)
    }

    @MainActor
    func testRenderingSettingsStorePersistsWorldOverlayLabelSettings() {
        let key = RenderingSettingsStore.worldOverlayLabelSettingsDefaultsKey
        let previousValue = UserDefaults.standard.object(forKey: key)
        defer {
            if let previousValue {
                UserDefaults.standard.set(previousValue, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }

        UserDefaults.standard.removeObject(forKey: key)
        let store = RenderingSettingsStore()
        XCTAssertEqual(store.worldOverlayLabelSettings, .default)

        let custom = WorldOverlayLabelSettings(
            nameTagMode: .nearbyOnly,
            showUsername: true,
            showDistance: false,
            friendHighlightColor: .violet,
            showFloatingObjectText: false,
            maxLabelDistanceMeters: 96,
            maxVisibleLabels: 32
        )
        store.updateWorldOverlayLabelSettings(custom)
        XCTAssertEqual(store.worldOverlayLabelSettings, custom)

        let reloaded = RenderingSettingsStore.loadWorldOverlayLabelSettings()
        XCTAssertEqual(reloaded, custom)

        store.resetWorldOverlayLabelSettings()
        XCTAssertEqual(store.worldOverlayLabelSettings, .default)
    }
}

final class SelfPickFilterPolicyTests: XCTestCase {
    private func prim(
        _ id: Int64, parent: Int64 = 0,
        position: SIMD3<Float> = SIMD3<Float>(0, 0, 0),
        scale: SIMD3<Float> = SIMD3<Float>(1, 1, 1),
        selfAvatar: Bool = false
    ) -> WorldRenderPrim {
        WorldRenderPrim(
            localId: id, name: "p\(id)", position: position,
            scale: scale, parentId: parent,
            isSelfAvatar: selfAvatar
        )
    }

    func testEffectiveIgnoreLocalIdByModeAndVisibility() {
        for visibility in [MouselookSelfVisibility.showAll,
                           .hideAll, .hideHeadOnly] {
            XCTAssertNil(SelfPickFilterPolicy
                .effectiveIgnoreLocalId(
                    isMouselook: false,
                    visibility: visibility, ownLocalId: 100
                ))
        }
        XCTAssertNil(SelfPickFilterPolicy
            .effectiveIgnoreLocalId(
                isMouselook: true, visibility: .showAll,
                ownLocalId: 100
            ))
        for visibility in [MouselookSelfVisibility.hideAll,
                           .hideHeadOnly] {
            XCTAssertEqual(SelfPickFilterPolicy
                .effectiveIgnoreLocalId(
                    isMouselook: true,
                    visibility: visibility, ownLocalId: 100
                ),
                100)
        }
        XCTAssertNil(SelfPickFilterPolicy
            .effectiveIgnoreLocalId(
                isMouselook: true, visibility: .hideAll,
                ownLocalId: nil
            ))
    }

    func testExcludedCoversWornLinksetOnly() {
        let prims = [
            prim(100, selfAvatar: true),
            prim(101, parent: 100),
            prim(102, parent: 101),
            prim(200),
            prim(201, parent: 200),
            prim(300, parent: 301),
            prim(301, parent: 300),
        ]
        XCTAssertEqual(
            SelfPickFilterPolicy.excludedLocalIds(
                prims: prims, ignoreLocalId: 100
            ),
            [100, 101, 102]
        )
        XCTAssertEqual(
            SelfPickFilterPolicy.excludedLocalIds(
                prims: prims, ignoreLocalId: nil
            ),
            []
        )
    }

    func testMouselookPickPassesThroughSelfToBackground() {
        // Android 0c33d354 geometry: self at (70,70,27) on
        // the centre ray, background prim behind at y=74.
        let prims = [
            prim(100, position: SIMD3<Float>(70, 70, 27),
                 scale: SIMD3<Float>(0.6, 0.6, 2),
                 selfAvatar: true),
            prim(101, parent: 100,
                 position: SIMD3<Float>(70, 69, 27),
                 scale: SIMD3<Float>(1.2, 1.2, 1.2)),
            prim(200, position: SIMD3<Float>(70, 74, 27),
                 scale: SIMD3<Float>(2, 2, 2)),
        ]
        let pose = WorldEngineCameraPose(
            eye: SIMD3<Float>(70, 65, 27),
            center: SIMD3<Float>(70, 75, 27),
            up: SIMD3<Float>(0, 0, 1), fovDegrees: 60
        )
        func pick(isMouselook: Bool) -> Int64? {
            let excluded = SelfPickFilterPolicy
                .excludedLocalIds(
                    prims: prims,
                    ignoreLocalId: SelfPickFilterPolicy
                        .effectiveIgnoreLocalId(
                            isMouselook: isMouselook,
                            visibility: .hideAll,
                            ownLocalId: 100
                        )
                )
            return WorldSceneRayPicker.pickPrim(
                at: SIMD2<Float>(500, 500),
                viewportSize: SIMD2<Float>(1000, 1000),
                pose: pose,
                prims: prims.filter {
                    !excluded.contains($0.localId)
                }
            )?.localId
        }
        XCTAssertEqual(pick(isMouselook: false), 101)
        XCTAssertEqual(pick(isMouselook: true), 200)
    }
}

// Mirror cycle 895 (iOS): visibility store tests.
final class MouselookSelfVisibilityStoreTests: XCTestCase {
    func testStorageKeysVerbatim() {
        XCTAssertEqual(
            MouselookSelfVisibility.hideAll.storageKey,
            "hide_all"
        )
        XCTAssertEqual(
            MouselookSelfVisibility.hideHeadOnly.storageKey,
            "hide_head_only"
        )
        XCTAssertEqual(
            MouselookSelfVisibility.showAll.storageKey,
            "show_all"
        )
    }

    func testFromKeyMatchesAndroid() {
        XCTAssertEqual(
            MouselookSelfVisibility.fromKey("hide_all"),
            .hideAll
        )
        XCTAssertEqual(
            MouselookSelfVisibility.fromKey("HIDE_HEAD_ONLY"),
            .hideHeadOnly
        )
        XCTAssertEqual(
            MouselookSelfVisibility.fromKey("Show_All"),
            .showAll
        )
        XCTAssertEqual(
            MouselookSelfVisibility.fromKey("showAll"),
            .hideAll
        )
        XCTAssertEqual(
            MouselookSelfVisibility.fromKey(""), .hideAll
        )
        XCTAssertEqual(
            MouselookSelfVisibility.fromKey(nil), .hideAll
        )
    }

    func testResolveLoadOrderMatchesAndroid() {
        // Canonical present wins over legacy, even
        // when unknown (resolves to hideAll).
        XCTAssertEqual(
            MouselookSelfVisibilityStore.resolve(
                stored: "show_all", legacyHide: true
            ),
            .showAll
        )
        XCTAssertEqual(
            MouselookSelfVisibilityStore.resolve(
                stored: "bogus", legacyHide: false
            ),
            .hideAll
        )
        // Legacy only.
        XCTAssertEqual(
            MouselookSelfVisibilityStore.resolve(
                stored: nil, legacyHide: true
            ),
            .hideAll
        )
        XCTAssertEqual(
            MouselookSelfVisibilityStore.resolve(
                stored: nil, legacyHide: false
            ),
            .showAll
        )
        // Neither: Android default.
        XCTAssertEqual(
            MouselookSelfVisibilityStore.resolve(
                stored: nil, legacyHide: nil
            ),
            .hideAll
        )
    }

    func testSaveWritesBothKeysAndRoundTrips() throws {
        let suite = "s1734-mouselook-visibility"
        let defaults = try XCTUnwrap(
            UserDefaults(suiteName: suite)
        )
        defaults.removePersistentDomain(forName: suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
        }
        XCTAssertEqual(
            MouselookSelfVisibilityStore.load(from: defaults),
            .hideAll
        )
        MouselookSelfVisibilityStore.save(
            .hideHeadOnly, to: defaults
        )
        XCTAssertEqual(
            defaults.string(
                forKey: "mouselook_self_visibility"
            ),
            "hide_head_only"
        )
        XCTAssertEqual(
            defaults.object(
                forKey: "hide_self_in_mouselook"
            ) as? Bool,
            true
        )
        XCTAssertEqual(
            MouselookSelfVisibilityStore.load(from: defaults),
            .hideHeadOnly
        )
        MouselookSelfVisibilityStore.save(
            .showAll, to: defaults
        )
        XCTAssertEqual(
            defaults.object(
                forKey: "hide_self_in_mouselook"
            ) as? Bool,
            false
        )
        XCTAssertEqual(
            MouselookSelfVisibilityStore.load(from: defaults),
            .showAll
        )
    }
}

final class MouselookSelfVisibilityLabelsTests:
    XCTestCase {
    func testEnglishVerbatimAndroid() {
        let e = MouselookSelfVisibilityLabels.english
        XCTAssertEqual(e.title,
                       "Mouselook Self Visibility")
        XCTAssertEqual(e.label(for: .hideAll), "Hide All")
        XCTAssertEqual(e.label(for: .hideHeadOnly),
                       "Hide Head Only")
        XCTAssertEqual(e.label(for: .showAll), "Show All")
        XCTAssertTrue(e.summary(for: .hideAll)
            .hasPrefix("Hides your avatar body"))
        XCTAssertTrue(e.summary(for: .hideHeadOnly)
            .hasPrefix("Hides your classic head"))
        XCTAssertTrue(e.summary(for: .showAll)
            .hasPrefix("Renders your full avatar body"))
    }

    func testOrderedModesAndroidSelectorOrder() {
        XCTAssertEqual(
            MouselookSelfVisibilityLabels.orderedModes
                .map(\.storageKey),
            ["hide_all", "hide_head_only", "show_all"]
        )
    }

    func testResolveUsesLocalizedValues() {
        let labels = MouselookSelfVisibilityLabels
            .resolve {
                $0 == L10n.Shell.Controls
                    .mouselookSelfVisibilityTitle
                    ? "Eigene Sichtbarkeit" : "x"
            }
        XCTAssertEqual(labels.title, "Eigene Sichtbarkeit")
        XCTAssertEqual(labels.hideAll, "x")
    }

    func testResolveDegradesPerFieldToEnglish() {
        for bad in ["", "  ",
                    "shell.controls.mouselook_self_"
                        + "visibility_title",
                    "settings_mouselook_self_"
                        + "visibility_title",
                    "Hide %1$@", "Hide {name}",
                    "Hide\u{0007}", "Hide\u{FFFD}"] {
            let labels = MouselookSelfVisibilityLabels
                .resolve { _ in bad }
            XCTAssertEqual(
                labels,
                MouselookSelfVisibilityLabels.english
            )
        }
    }
}

final class ShowHudsInMouselookTests: XCTestCase {
    func testCanShowHudsTruthTable() {
        // Android canShowHuds: RLVa wins; mouselook
        // hides unless the toggle is on.
        for mask in 0 ..< 8 {
            let rlva = mask & 1 != 0
            let mouselook = mask & 2 != 0
            let show = mask & 4 != 0
            XCTAssertEqual(
                ShowHudsInMouselookPolicy.canShowHuds(
                    rlvaCanShowHud: rlva,
                    isMouselook: mouselook,
                    showHudsInMouselook: show
                ),
                rlva && (!mouselook || show),
                "mask \(mask)"
            )
        }
    }

    func testStoreDefaultsFalseAndRoundTrips() {
        let suite = "ShowHudsInMouselookTests."
            + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(
                forName: suite
            )
        }
        XCTAssertFalse(
            ShowHudsInMouselookStore.load(from: defaults)
        )
        ShowHudsInMouselookStore.save(
            true, to: defaults
        )
        XCTAssertTrue(
            ShowHudsInMouselookStore.load(from: defaults)
        )
        XCTAssertEqual(
            ShowHudsInMouselookStore.key,
            "show_huds_in_mouselook"
        )
    }

    func testLabelsDegradePerField() {
        let labels = ShowHudsInMouselookLabels.resolve {
            key in
            key.rawValue.hasSuffix("_title")
                ? "HUDs anzeigen" : key.rawValue
        }
        XCTAssertEqual(labels.title, "HUDs anzeigen")
        XCTAssertEqual(
            labels.summary,
            ShowHudsInMouselookLabels.english.summary
        )
        XCTAssertEqual(
            labels.hiddenNotice,
            ShowHudsInMouselookLabels.english
                .hiddenNotice
        )
    }
}

final class ShowHudsInMouselookGateTests: XCTestCase {
    func testMouselookSuppressionHidesAndRestores() {
        var layout = WorldHudLayoutState()
        layout.wornHuds = [
            WorldHudRef(localId: 10, label: "AO HUD",
                        attachmentPoint: 34),
            WorldHudRef(localId: 20, label: "Dance HUD",
                        attachmentPoint: 32),
        ]
        layout.setShowAllHuds(true)
        XCTAssertEqual(layout.visibleHudRootIds, Set([10, 20]))
        layout.suppressedByMouselook = true
        XCTAssertTrue(layout.visibleHudRootIds.isEmpty)
        XCTAssertFalse(layout.hasVisibleHuds)
        // Durable display state is untouched, so exiting
        // mouselook restores exactly what was shown.
        XCTAssertTrue(layout.showAllHuds)
        layout.suppressedByMouselook = false
        XCTAssertEqual(layout.visibleHudRootIds, Set([10, 20]))
    }

    func testSuppressedByMouselookTruthTable() {
        for mask in 0 ..< 4 {
            let mouselook = mask & 1 != 0
            let show = mask & 2 != 0
            XCTAssertEqual(
                ShowHudsInMouselookPolicy
                    .suppressedByMouselook(
                        isMouselook: mouselook,
                        showHudsInMouselook: show
                    ),
                mouselook && !show,
                "mask \(mask)"
            )
        }
    }

    func testMouselookSuppressionIndependentOfRlva() {
        var layout = WorldHudLayoutState()
        layout.wornHuds = [
            WorldHudRef(localId: 10, label: "AO HUD",
                        attachmentPoint: 34),
        ]
        layout.setShowAllHuds(true)
        layout.suppressedByRlva = true
        layout.suppressedByMouselook = true
        layout.suppressedByMouselook = false
        // RLVa @showhud=n still wins after mouselook ends.
        XCTAssertTrue(layout.visibleHudRootIds.isEmpty)
        layout.suppressedByRlva = false
        XCTAssertEqual(layout.visibleHudRootIds, Set([10]))
    }
}

final class ShowHudsInMouselookNoticeTests: XCTestCase {
    private func state(
        mouselook: Bool, rlva: Bool, worn: Bool
    ) -> WorldBottomEndState {
        var state = WorldBottomEndState()
        state.mouselookHudHidden = mouselook
        state.rlvaHudHidden = rlva
        if worn {
            state.wornHuds = [
                WorldHudRef(
                    localId: 10, label: "AO HUD",
                    attachmentPoint: 34
                ),
            ]
        }
        return state
    }

    func testNoticeVisibleOnlyWhenMouselookHidesWornHuds() {
        for mask in 0 ..< 8 {
            let mouselook = mask & 1 != 0
            let rlva = mask & 2 != 0
            let worn = mask & 4 != 0
            let state = state(
                mouselook: mouselook, rlva: rlva, worn: worn
            )
            XCTAssertEqual(
                state.mouselookHiddenNoticeVisible,
                mouselook && !rlva && worn,
                "mask \(mask)"
            )
            XCTAssertEqual(
                state.hudSelectionEnabled,
                !(mouselook && !rlva && worn),
                "mask \(mask)"
            )
        }
    }

    func testScaleRowHidesWhileMouselookSuppressesHuds() {
        var state = state(mouselook: false, rlva: false, worn: true)
        state.displayedHudId = 10
        XCTAssertTrue(state.hudScaleRowVisible)
        state.mouselookHudHidden = true
        XCTAssertFalse(state.hudScaleRowVisible)
        // Exiting mouselook restores the row; the durable
        // displayed selection was never mutated.
        state.mouselookHudHidden = false
        XCTAssertTrue(state.hudScaleRowVisible)
        XCTAssertEqual(state.displayedHudId, 10)
    }

    func testNoticeCopyIsTheLocalizedHiddenNotice() {
        let labels = ShowHudsInMouselookLabels.localized(
            in: Locale(identifier: "en")
        )
        XCTAssertFalse(labels.hiddenNotice.isEmpty)
        XCTAssertTrue(
            labels.hiddenNotice.contains("Mouselook")
        )
    }
}

// Session 2026: pooled isFullyTransparent verdict
// reaching the two WorldAvatarRigBuilder hide
// checks (was hardcoded false at both sites).
final class FullyTransparentFaceHidingTests: XCTestCase {
    private func prim(
        textureId: UUID?
    ) -> (WorldRenderPrim, PrimMesh, MeshSkin) {
        let identity: [Float] = [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
        ]
        let skin = MeshSkin(
            jointNames: ["mPelvis"],
            bindShape: identity,
            inverseBind: [identity],
            pelvisOffset: 0.2
        )
        let face = MeshFace(
            faceIndex: 0,
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [0, 0, 1, 0, 0, 1],
            indices: [0, 1, 2],
            skinWeights: [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
            skinJoints: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        )
        let prim = WorldRenderPrim(
            localId: 902,
            name: "Rigged Clear-Texture Face",
            position: SIMD3<Float>(128, 128, 22),
            scale: SIMD3<Float>(1, 1, 1),
            sculptKind: .mesh,
            faceAppearances: [
                0: WorldPrimFaceAppearance(
                    faceIndex: 0,
                    textureId: textureId,
                    color: SIMD4<Float>(1, 1, 1, 1)
                ),
            ],
            hasSkin: true
        )
        return (prim, PrimMesh(faces: [face], skin: skin), skin)
    }

    func testNonBomFullyTransparentFaceHides() {
        let clearId = UUID()
        let (prim, mesh, skin) = prim(textureId: clearId)
        let pose = AvatarPoseState(localId: 902)
        // Default lookup: previous behaviour, face kept.
        XCTAssertEqual(
            WorldAvatarRigBuilder.skinPrimFaces(
                prim: prim, mesh: mesh, skin: skin,
                poseState: pose, ownerHeightMeters: 1.8
            ).count, 1)
        // Pooled verdict true for this texture: hidden.
        XCTAssertEqual(
            WorldAvatarRigBuilder.skinPrimFaces(
                prim: prim, mesh: mesh, skin: skin,
                poseState: pose, ownerHeightMeters: 1.8,
                textureFullyTransparent: { $0 == clearId }
            ).count, 0)
        // Verdict true only for some other texture: kept.
        XCTAssertEqual(
            WorldAvatarRigBuilder.skinPrimFaces(
                prim: prim, mesh: mesh, skin: skin,
                poseState: pose, ownerHeightMeters: 1.8,
                textureFullyTransparent: { $0 == UUID() }
            ).count, 1)
    }

    func testBomFullyTransparentFaceNeverHides() throws {
        let bomId = try XCTUnwrap(
            AvatarTextureSlots.bomUUIDToSlot.keys.first)
        let (prim, mesh, skin) = prim(textureId: bomId)
        let submeshes = WorldAvatarRigBuilder.skinPrimFaces(
            prim: prim, mesh: mesh, skin: skin,
            poseState: AvatarPoseState(localId: 902),
            ownerHeightMeters: 1.8,
            textureFullyTransparent: { _ in true })
        XCTAssertEqual(submeshes.count, 1)
    }

    func testAvatarChannelClearBakedTextureStaysVisible() {
        let appearance = WorldPrimFaceAppearance(
            faceIndex: 8,
            textureId: UUID(),
            color: SIMD4<Float>(1, 1, 1, 1))
        XCTAssertFalse(
            WorldAvatarRigBuilder.shouldHideAvatarChannel(
                slot: 8, appearance: appearance,
                textureFullyTransparent: true))
        // IMG_INVISIBLE still hides regardless.
        let invisible = WorldPrimFaceAppearance(
            faceIndex: 8,
            textureId: AvatarTextureSlots.imgInvisible,
            color: SIMD4<Float>(1, 1, 1, 1))
        XCTAssertTrue(
            WorldAvatarRigBuilder.shouldHideAvatarChannel(
                slot: 8, appearance: invisible,
                textureFullyTransparent: true))
    }
}
