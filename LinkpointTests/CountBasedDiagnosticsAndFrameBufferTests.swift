// CountBasedDiagnosticsAndFrameBufferTests.swift — Equivalence and 600-frame
// benchmark tests verifying count-based scene diagnostics, typed
// `WeatherPrecipUniforms`, and pre-flattened avatar joint palettes.

import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CountBasedDiagnosticsAndFrameBufferTests: XCTestCase {
    private static func makeNoOpReflectionsEngine() -> ReflectionsEngine {
        ReflectionsEngine(
            buildTexture: { _ in NSObject() },
            buildSkybox: { _ in NSObject() },
            buildFlatSkybox: { _ in NSObject() },
            destroyTexture: { _ in },
            destroySkybox: { _ in }
        )
    }

    private static func makeDenseScenePrims(primCount: Int = 500, avatarCount: Int = 20) -> [WorldRenderPrim] {
        var prims: [WorldRenderPrim] = []
        prims.reserveCapacity(primCount + avatarCount)

        for i in 0 ..< primCount {
            let row = i / 25
            let col = i % 25
            let x: Float = 132.0 + Float(row) * 2.5
            let y: Float = 116.0 + Float(col) * 1.0
            let z: Float = 22.0 + Float(i % 4) * 0.8
            prims.append(WorldRenderPrim(
                localId: Int64(1000 + i),
                name: "BenchPrim_\(i)",
                position: SIMD3<Float>(x, y, z),
                scale: SIMD3<Float>(1.2, 1.2, 1.2),
                isAvatar: false
            ))
        }

        for a in 0 ..< avatarCount {
            let x: Float = 134.0 + Float(a % 10) * 2.0
            let y: Float = 123.0 + Float(a / 10) * 10.0
            prims.append(WorldRenderPrim(
                localId: Int64(5000 + a),
                name: "BenchAvatar_\(a)",
                position: SIMD3<Float>(x, y, 22.0),
                scale: SIMD3<Float>(0.6, 0.6, 1.8),
                isAvatar: true
            ))
        }

        return prims
    }

    // MARK: - SceneDiagnostics count-based overload

    func testCountBasedBuildSnapshotMatchesRecordBasedOverload() {
        let records = [
            DiagnosticDrawnRecord(localId: 1, geometryKind: "prim", meshLod: nil, skinningMode: "rigid", faceCount: 6),
            DiagnosticDrawnRecord(localId: 2, geometryKind: "avatar", meshLod: nil, skinningMode: "cpu", faceCount: 1),
            DiagnosticDrawnRecord(localId: 3, geometryKind: "mesh", meshLod: "high", skinningMode: "rigid", faceCount: 4),
        ]
        let telemetry = RenderPipelineTelemetry(
            backendLabel: "Filament (Metal)",
            postProcessingEnabled: true,
            toneMapping: "LINEAR",
            bloomEnabled: true,
            bloomStrength: 0.15,
            bloomLevels: 4,
            bloomHighlightClamp: 2.0,
            viewFogEnabled: true,
            viewFogIblColor: true,
            dynamicResolutionEnabled: true,
            maxRenderScalePercent: 100,
            auroraSkyActive: false,
            godRaysActive: false,
            godRaysStrength: 0.0,
            refractionPassActive: true
        )

        let fromRecords = SceneDiagnostics.buildSnapshot(
            backend: .metal,
            drawn: records,
            objectsInRegion: 520,
            culled: 42,
            avatars: 20,
            jellyDolls: 1,
            fps: 60,
            vramUsedMb: 96,
            pipelineTelemetry: telemetry
        )
        let fromCount = SceneDiagnostics.buildSnapshot(
            backend: .metal,
            drawnCount: records.count,
            objectsInRegion: 520,
            culled: 42,
            avatars: 20,
            jellyDolls: 1,
            fps: 60,
            vramUsedMb: 96,
            pipelineTelemetry: telemetry
        )

        XCTAssertEqual(fromCount, fromRecords)
        XCTAssertEqual(fromCount.statsStrip, fromRecords.statsStrip)
        XCTAssertEqual(fromCount.drawn, 3)
    }

    // MARK: - BaseWorldRenderEngine.recordCullingDiagnostics

    func testRecordCullingDiagnosticsUsesCountWithoutAllocatingRecords() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let prims = Self.makeDenseScenePrims(primCount: 25, avatarCount: 3)
        let behindPrim = WorldRenderPrim(
            localId: 9999,
            name: "Behind Camera",
            position: SIMD3<Float>(80, 128, 22),
            scale: SIMD3<Float>(2, 2, 2),
            isAvatar: false
        )
        engine.syncScene(prims: prims + [behindPrim], wornHuds: [])
        engine.measuredFps = 60
        engine.measuredVramMb = 64

        let pose = WorldEngineCameraPose(
            eye: SIMD3<Float>(120, 128, 24),
            center: SIMD3<Float>(140, 128, 22),
            up: SIMD3<Float>(0, 0, 1),
            fovDegrees: 60
        )
        let culling = engine.queryVisibleScene(pose: pose, viewportAspect: 16.0 / 9.0)
        engine.recordCullingDiagnostics(from: culling)

        XCTAssertEqual(engine.measuredDrawnCount, culling.candidates.count)
        XCTAssertEqual(engine.measuredCulledCount, culling.culledCount)
        XCTAssertEqual(engine.measuredAvatarCount, culling.avatarsCount)
        XCTAssertNil(engine.measuredDrawnRecords, "recordCullingDiagnostics must not allocate DiagnosticDrawnRecord arrays")

        let expectedSnapshot = SceneDiagnostics.buildSnapshot(
            backend: .metal,
            drawnCount: culling.candidates.count,
            objectsInRegion: prims.count + 1,
            culled: culling.culledCount,
            avatars: culling.avatarsCount,
            jellyDolls: 0,
            fps: 60,
            vramUsedMb: 64
        )
        XCTAssertEqual(engine.diagnosticsSnapshot, expectedSnapshot)
    }

    func testDiagnosticsSnapshotFallbackPrecedence() {
        let engine = BaseWorldRenderEngine(backend: .metal)
        let prims = Self.makeDenseScenePrims(primCount: 5, avatarCount: 1)
        engine.syncScene(prims: prims, wornHuds: [])

        // Fallback 3: scenePrims.count when both measuredDrawnCount and measuredDrawnRecords are nil.
        XCTAssertEqual(engine.diagnosticsSnapshot.drawn, 6)

        // Fallback 2: measuredDrawnRecords.count when measuredDrawnCount is nil.
        engine.measuredDrawnRecords = [
            DiagnosticDrawnRecord(localId: 1000, geometryKind: "prim", meshLod: nil, skinningMode: "rigid", faceCount: 6),
            DiagnosticDrawnRecord(localId: 1001, geometryKind: "prim", meshLod: nil, skinningMode: "rigid", faceCount: 6),
        ]
        XCTAssertEqual(engine.diagnosticsSnapshot.drawn, 2)

        // Primary: measuredDrawnCount takes precedence over measuredDrawnRecords.
        engine.measuredDrawnCount = 4
        XCTAssertEqual(engine.diagnosticsSnapshot.drawn, 4)
    }

    // MARK: - WeatherPrecipUniforms equivalence

    func testFilamentStepFrameWeatherUniformsEquivalence() {
        let reflectionsEngine = Self.makeNoOpReflectionsEngine()
        let coordinator = FilamentFramePipelineCoordinator()
        defer { coordinator.destroy(reflectionsEngine: reflectionsEngine) }

        let pose = WorldEngineCameraPose(
            eye: SIMD3<Float>(122.5, 128.25, 24.75),
            center: SIMD3<Float>(132.5, 128.25, 22.0),
            up: SIMD3<Float>(0, 0, 1),
            fovDegrees: 60
        )
        let sky = WorldSkyConfig()

        // Rain mode (weatherKind <= 0.5)
        coordinator.weatherKind = 0.0
        coordinator.weatherDensity = 0.65
        let rainStep = coordinator.stepFrame(
            dt: 0.25,
            sceneIsActive: true,
            cameraPose: pose,
            skyConfig: sky,
            punctualLights: [],
            reflectionsEngine: reflectionsEngine,
            reflectionsFormatSupported: true,
            hasWaterRenderableInstance: true,
            isMouselook: false,
            viewportAspect: 1.5
        )
        let expectedRain = WeatherPrecipUniforms(
            cameraPos: pose.eye,
            volumeSize: SIMD3<Float>(24.0, 24.0, 18.0),
            time: 0.25,
            density: 0.65,
            kind: 0.0,
            fallSpeed: 9.5,
            windDrift: SIMD2<Float>(0.4, 0.2),
            dropSize: SIMD2<Float>(0.02, 0.35),
            swayAmp: 0.05,
            tint: SIMD3<Float>(0.85, 0.90, 0.98),
            lightningBoost: 0.0
        )
        XCTAssertEqual(rainStep.weatherUniforms, expectedRain)

        // Snow mode (weatherKind > 0.5) with inactive scene (time must freeze)
        coordinator.weatherKind = 1.0
        coordinator.weatherDensity = 0.80
        let snowStep = coordinator.stepFrame(
            dt: 0.5,
            sceneIsActive: false,
            cameraPose: pose,
            skyConfig: sky,
            punctualLights: [],
            reflectionsEngine: reflectionsEngine,
            reflectionsFormatSupported: true,
            hasWaterRenderableInstance: true,
            isMouselook: false,
            viewportAspect: 1.5
        )
        let expectedSnow = WeatherPrecipUniforms(
            cameraPos: pose.eye,
            volumeSize: SIMD3<Float>(24.0, 24.0, 18.0),
            time: 0.25,
            density: 0.80,
            kind: 1.0,
            fallSpeed: 1.8,
            windDrift: SIMD2<Float>(0.4, 0.2),
            dropSize: SIMD2<Float>(0.08, 0.08),
            swayAmp: 0.35,
            tint: SIMD3<Float>(0.85, 0.90, 0.98),
            lightningBoost: 0.0
        )
        XCTAssertEqual(snowStep.weatherUniforms, expectedSnow)
    }

    // MARK: - Pre-flattened avatar joint palette equivalence

    func testPreFlattenedAvatarBonePaletteMatchesMeshSkinner() {
        let identity: [Float] = [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
        ]
        let referenceSkin = MeshSkin(
            jointNames: ["mPelvis", "mTorso", "mHead", "mCustomAttachment"],
            bindShape: identity,
            inverseBind: [
                identity,
                MeshSkinner.translation(0, 0, -0.35),
                MeshSkinner.translation(0, 0, -0.75),
                MeshSkinner.translation(0, 0, -0.50),
            ],
            altInverseBind: nil
        )
        let pelvis = MeshSkinner.translation(0, 0, 0)
        var legacyNested: [[Float]] = []
        for j in 0 ..< referenceSkin.inverseBind.count {
            legacyNested.append(MeshSkinner.unknownJointPaletteMatrix(
                skin: referenceSkin,
                pelvisMatrix: pelvis,
                jointIndex: j
            ))
        }
        let legacyFlat = legacyNested.flatMap { $0 }

        XCTAssertEqual(FilamentFramePipelineCoordinator.defaultAvatarJointCount, 4)
        XCTAssertEqual(FilamentFramePipelineCoordinator.defaultAvatarFlatJointPalette.count, 64)
        XCTAssertEqual(FilamentFramePipelineCoordinator.defaultAvatarFlatJointPalette, legacyFlat)

        let reflectionsEngine = Self.makeNoOpReflectionsEngine()
        let coordinator = FilamentFramePipelineCoordinator()
        defer { coordinator.destroy(reflectionsEngine: reflectionsEngine) }

        let avatars = Self.makeDenseScenePrims(primCount: 0, avatarCount: 4)
        coordinator.syncScenePrims(avatars)
        let pose = WorldEngineCameraPose(
            eye: SIMD3<Float>(120, 128, 24),
            center: SIMD3<Float>(140, 128, 22),
            up: SIMD3<Float>(0, 0, 1),
            fovDegrees: 60
        )
        let step = coordinator.stepFrame(
            dt: 1.0 / 60.0,
            sceneIsActive: true,
            cameraPose: pose,
            skyConfig: WorldSkyConfig(),
            punctualLights: [],
            reflectionsEngine: reflectionsEngine,
            reflectionsFormatSupported: true,
            hasWaterRenderableInstance: true,
            isMouselook: false,
            viewportAspect: 1.5
        )

        XCTAssertEqual(step.avatarCount, 4)
        XCTAssertEqual(step.drawnCount, 4)
        for avatar in avatars {
            XCTAssertEqual(step.avatarJointPalettes[avatar.localId], legacyFlat)
        }
    }

    // MARK: - FilamentWorldPipeline count-based diagnostics

    func testFilamentWorldPipelineUsesCountBasedDiagnostics() {
        let store = SceneStore()
        let prims = Self.makeDenseScenePrims(primCount: 30, avatarCount: 5)
        let cullObjects = prims.map { prim in
            SceneCullObject(
                localId: prim.localId,
                fullId: UUID(),
                isAvatar: prim.isAvatar,
                parentId: nil,
                attachmentPoint: nil,
                isHud: false,
                position: prim.position,
                rotation: prim.rotation,
                scale: prim.scale,
                sculptKind: prim.isAvatar ? .mesh : .prim
            )
        }
        store.upsertBatch(cullObjects)

        let pipeline = FilamentWorldPipeline(sceneStore: store, backend: .metal)
        defer { pipeline.shutdown() }

        let pose = CameraPose(
            eye: SIMD3<Float>(120, 128, 24),
            center: SIMD3<Float>(140, 128, 22),
            up: SIMD3<Float>(0, 0, 1),
            fovYDegrees: 60
        )
        let culler = FrustumCuller.fromCamera(
            pose: pose,
            aspect: 16.0 / 9.0,
            near: WorldCameraMath.nearPlaneMeters,
            far: 128.0
        )

        let output = pipeline.stepFrame(
            timestampSec: 1.0,
            camera: pose.eye,
            drawDistanceMeters: 128.0,
            lodFactor: 2.0,
            culler: culler,
            uploadTextureToGpu: { _, _ in true }
        )

        XCTAssertEqual(output.diagnostics.drawn, output.culling.candidates.count)
        XCTAssertEqual(output.diagnostics.objectsInRegion, 35)
        XCTAssertEqual(output.diagnostics.culled, output.culling.culledCount)
        XCTAssertEqual(output.diagnostics.avatars, output.culling.avatarsCount)
    }

    // MARK: - 600-frame benchmark (500 prims, 20 avatars)

    func testDenseScene600FrameBenchmarkAndEquivalence() {
        let frameCount = 600
        let prims = Self.makeDenseScenePrims(primCount: 500, avatarCount: 20)
        let pose = WorldEngineCameraPose(
            eye: SIMD3<Float>(116, 128, 26),
            center: SIMD3<Float>(150, 128, 22),
            up: SIMD3<Float>(0, 0, 1),
            fovDegrees: 60
        )
        let sky = WorldSkyConfig()

        // 1. BaseWorldRenderEngine.recordCullingDiagnostics benchmark (legacy vs count-based)
        let engine = BaseWorldRenderEngine(backend: .metal)
        engine.syncScene(prims: prims, wornHuds: [])
        engine.measuredFps = 60
        engine.measuredVramMb = 128
        let culling = engine.queryVisibleScene(pose: pose, viewportAspect: 16.0 / 9.0)
        XCTAssertGreaterThan(culling.candidates.count, 0)

        let legacyCullStart = CFAbsoluteTimeGetCurrent()
        var legacySnapshot: SceneDiagnosticsSnapshot?
        for _ in 0 ..< frameCount {
            var records: [DiagnosticDrawnRecord] = []
            records.reserveCapacity(culling.candidates.count)
            for candidate in culling.candidates {
                let localId = candidate.object.localId
                if let prim = engine.primsByLocalId[localId] {
                    records.append(DiagnosticDrawnRecord(
                        localId: prim.localId,
                        geometryKind: prim.isAvatar ? "avatar" : "prim",
                        meshLod: nil,
                        skinningMode: prim.isAvatar ? "cpu" : "rigid",
                        faceCount: max(prim.faceAppearances.count, 1)
                    ))
                }
            }
            legacySnapshot = SceneDiagnostics.buildSnapshot(
                backend: .metal,
                drawn: records,
                objectsInRegion: prims.count,
                culled: culling.culledCount,
                avatars: culling.avatarsCount,
                jellyDolls: 0,
                fps: 60,
                vramUsedMb: 128
            )
        }
        let legacyCullElapsed = CFAbsoluteTimeGetCurrent() - legacyCullStart

        let optimizedCullStart = CFAbsoluteTimeGetCurrent()
        var optimizedSnapshot: SceneDiagnosticsSnapshot?
        for _ in 0 ..< frameCount {
            engine.recordCullingDiagnostics(from: culling)
            optimizedSnapshot = engine.diagnosticsSnapshot
        }
        let optimizedCullElapsed = CFAbsoluteTimeGetCurrent() - optimizedCullStart

        XCTAssertEqual(optimizedSnapshot, legacySnapshot)
        XCTAssertNil(engine.measuredDrawnRecords)
        XCTAssertGreaterThanOrEqual(legacyCullElapsed, 0)
        XCTAssertGreaterThanOrEqual(optimizedCullElapsed, 0)

        // 2. FilamentFramePipelineCoordinator.stepFrame 600-frame steady-state benchmark
        let reflectionsEngine = Self.makeNoOpReflectionsEngine()
        let coordinator = FilamentFramePipelineCoordinator()
        defer { coordinator.destroy(reflectionsEngine: reflectionsEngine) }
        coordinator.syncScenePrims(prims)
        coordinator.weatherKind = 0.0
        coordinator.weatherDensity = 0.5

        let stepStart = CFAbsoluteTimeGetCurrent()
        var lastStep: FilamentFrameStepOutput?
        for _ in 0 ..< frameCount {
            lastStep = coordinator.stepFrame(
                dt: 1.0 / 60.0,
                sceneIsActive: true,
                cameraPose: pose,
                skyConfig: sky,
                punctualLights: [],
                reflectionsEngine: reflectionsEngine,
                reflectionsFormatSupported: true,
                hasWaterRenderableInstance: true,
                isMouselook: false,
                viewportAspect: 16.0 / 9.0
            )
        }
        let stepElapsed = CFAbsoluteTimeGetCurrent() - stepStart

        XCTAssertNotNil(lastStep)
        if let finalStep = lastStep {
            XCTAssertEqual(finalStep.objectsInRegion, 520)
            XCTAssertEqual(finalStep.drawnCount, finalStep.visibleCandidates.count)
            XCTAssertEqual(finalStep.weatherUniforms.cameraPos, pose.eye)
            XCTAssertEqual(finalStep.weatherUniforms.time, finalStep.weatherTimeSeconds, accuracy: 1e-4)
            XCTAssertEqual(finalStep.avatarJointPalettes.count, finalStep.avatarCount)
            for palette in finalStep.avatarJointPalettes.values {
                XCTAssertEqual(palette.count, 64)
                XCTAssertEqual(palette, FilamentFramePipelineCoordinator.defaultAvatarFlatJointPalette)
            }
        }
        XCTAssertGreaterThanOrEqual(stepElapsed, 0)
    }
}
