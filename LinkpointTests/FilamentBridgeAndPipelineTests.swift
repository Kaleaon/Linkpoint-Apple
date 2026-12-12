// FilamentBridgeAndPipelineTests.swift — Unit tests for the Filament v1.81.0
// pre-compiled v81 material catalog, backend resolution/fallback, SwapChain
// background lifecycle, and the nine wired rendering subsystems.

import Foundation
import XCTest
import simd
#if canImport(LinkpointCore)
@testable import LinkpointCore
#else
@testable import Linkpoint
#endif

private final class StubReflectionsEngine: ReflectionsEngine {
    var createdCubemapCount = 0
    var destroyedCount = 0
    var setIndirectLightCount = 0
    var lastIntensity: Float = 0

    func createCubemapTexture(size: Int, levels: Int, faces: [Data]) -> AnyObject? {
        createdCubemapCount += 1
        return NSObject()
    }

    func createIndirectLight(irradianceSH: [Float], reflections: AnyObject?, intensity: Float) -> AnyObject? {
        lastIntensity = intensity
        return NSObject()
    }

    func setSceneIndirectLight(_ light: AnyObject?) {
        setIndirectLightCount += 1
    }

    func destroyTexture(_ texture: AnyObject) {
        destroyedCount += 1
    }

    func destroyIndirectLight(_ light: AnyObject) {
        destroyedCount += 1
    }
}

private final class StubRefractionEngine: RefractionPassEngine {
    var createdViews = 0
    var createdTextures = 0
    var createdTargets = 0
    var renderedCount = 0
    var destroyedCount = 0

    func createView() -> AnyObject {
        createdViews += 1
        return NSObject()
    }

    func configureView(_ view: AnyObject, scene: AnyObject, camera: AnyObject, postProcessing: Bool, shadowType: RefractionShadowType, viewportWidth: Int, viewportHeight: Int) {}

    func createColorTexture(width: Int, height: Int) -> AnyObject {
        createdTextures += 1
        return NSObject()
    }

    func createDepthTexture(width: Int, height: Int) -> AnyObject {
        createdTextures += 1
        return NSObject()
    }

    func createRenderTarget(color: AnyObject, depth: AnyObject) -> AnyObject {
        createdTargets += 1
        return NSObject()
    }

    func setViewRenderTarget(_ view: AnyObject, target: AnyObject?) {}

    func setViewViewport(_ view: AnyObject, width: Int, height: Int) {}

    func renderView(_ renderer: AnyObject, view: AnyObject) {
        renderedCount += 1
    }

    func destroyView(_ view: AnyObject) { destroyedCount += 1 }
    func destroyRenderTarget(_ target: AnyObject) { destroyedCount += 1 }
    func destroyTexture(_ texture: AnyObject) { destroyedCount += 1 }
}

final class FilamentBridgeAndPipelineTests: XCTestCase {

    // MARK: - Pre-Compiled v81 Material Catalog

    func testMaterialBundlePolicyRequiresPrecompiledBundlesOnly() {
        XCTAssertEqual(MaterialBundlePolicy.loadOrder, [.precompiledBundle])
        XCTAssertEqual(MaterialBundlePolicy.catalog.count, 20)
        XCTAssertEqual(FilamentVersion.target, "1.81.0")
        XCTAssertEqual(FilamentVersion.targetMaterialVersion, 81)
        XCTAssertTrue(FilamentVersion.canLoad(materialVersion: 81))
        XCTAssertFalse(FilamentVersion.canLoad(materialVersion: 53))
    }

    func testAllTwentyShippedFilamatBundlesParseAsVersion81() throws {
        // Locate Linkpoint/Materials relative to this test source file.
        let thisFile = URL(fileURLWithPath: #filePath)
        let repoRoot = thisFile.deletingLastPathComponent().deletingLastPathComponent()
        let materialsDir = repoRoot.appendingPathComponent("Linkpoint/Materials", isDirectory: true)

        let packages = try FilamentMaterialCatalog.loadAllPrecompiledBundles(fromDirectory: materialsDir)
        XCTAssertEqual(packages.count, MaterialBundlePolicy.catalog.count)

        for name in MaterialBundlePolicy.catalog {
            let pkg = try XCTUnwrap(packages[name], "Expected compiled bundle \(name).filamat")
            XCTAssertEqual(pkg.header.materialVersion, 81, "\(name).filamat must be v81")
            XCTAssertEqual(pkg.header.featureLevel, 1, "\(name).filamat must target feature level 1")
            XCTAssertFalse(pkg.data.isEmpty)
        }
    }

    func testValidateBundleRejectsWrongVersionAndCorruptHeaders() {
        // Construct a synthetic v53 header (`SREV_TAM` + uint32LE(4) + uint32LE(53)).
        var v53 = Data("SREV_TAM".utf8)
        v53.append(contentsOf: [4, 0, 0, 0, 53, 0, 0, 0])

        let wrongVersion = FilamentMaterialCatalog.validateBundle(name: "prim_lit", data: v53)
        XCTAssertEqual(
            wrongVersion,
            .failure(.versionMismatch(name: "prim_lit", expected: 81, actual: 53))
        )

        let corrupt = FilamentMaterialCatalog.validateBundle(name: "water", data: Data([0x00, 0x01, 0x02]))
        XCTAssertEqual(corrupt, .failure(.invalidPackageHeader(name: "water")))
    }

    // MARK: - Backend Resolver & Fallback Policy

    func testBackendResolverSelectsFilamentOnMetal3AndFallsBackOnPreMetal3() {
        let metal3 = MetalCapability(deviceAvailable: true, deviceName: "Apple A17 Pro", supportsMetal3Features: true)
        let resolvedMetal = WorldRenderBackendResolver.resolve(
            requested: .metal,
            capability: metal3,
            filamentAvailable: true
        )
        XCTAssertEqual(resolvedMetal.backend, .metal)
        XCTAssertFalse(resolvedMetal.status.fallbackOccurred)
        XCTAssertFalse(resolvedMetal.status.showFallbackBanner)

        let preMetal3 = MetalCapability(deviceAvailable: true, deviceName: "Apple A12", supportsMetal3Features: false)
        let resolvedFallback = WorldRenderBackendResolver.resolve(
            requested: .metal,
            capability: preMetal3,
            filamentAvailable: true
        )
        XCTAssertEqual(resolvedFallback.backend, .metalReduced)
        XCTAssertTrue(resolvedFallback.status.fallbackOccurred)
        XCTAssertTrue(resolvedFallback.status.showFallbackBanner)

        let initFailure = RenderBackendProbe.buildInitFailureFallback(
            requested: .metal,
            capability: metal3,
            errorMessage: "SwapChain creation failed"
        )
        XCTAssertEqual(initFailure.active, .metalReduced)
        XCTAssertTrue(initFailure.fallbackOccurred)
        XCTAssertTrue(initFailure.showFallbackBanner)
        XCTAssertTrue(initFailure.fallbackReason.contains("SwapChain creation failed"))
    }

    // MARK: - Nine Rendering Modules & Live Diagnostics

    func testFramePipelineCoordinatorWiresAllNineModulesAndDiagnostics() {
        let coordinator = FilamentFramePipelineCoordinator()
        coordinator.waterHeightMeters = 20.0
        coordinator.drawDistanceMeters = 128.0
        coordinator.weatherDensity = 0.65
        coordinator.weatherKind = 1.0

        let reflectionsEngine = StubReflectionsEngine()
        let refractionEngine = StubRefractionEngine()
        coordinator.installRefractionPass(engine: refractionEngine, scene: NSObject(), camera: NSObject())
        coordinator.resizeRefractionPass(viewportWidth: 1200, viewportHeight: 800)

        let visiblePrim = WorldRenderPrim(
            localId: 101,
            name: "Plaza Fountain",
            position: SIMD3<Float>(136, 128, 22),
            scale: SIMD3<Float>(2, 2, 2),
            isAvatar: false
        )
        let visibleAvatar = WorldRenderPrim(
            localId: 202,
            name: "Resident Avatar",
            position: SIMD3<Float>(132, 128, 22),
            scale: SIMD3<Float>(0.6, 0.6, 1.8),
            isAvatar: true
        )
        let farCulledPrim = WorldRenderPrim(
            localId: 303,
            name: "Distant Tower",
            position: SIMD3<Float>(420, 128, 22),
            scale: SIMD3<Float>(4, 4, 12),
            isAvatar: false
        )
        coordinator.syncScenePrims([visiblePrim, visibleAvatar, farCulledPrim])

        let aboveWaterPose = WorldEngineCameraPose(
            eye: SIMD3<Float>(122, 128, 24),
            center: SIMD3<Float>(132, 128, 22),
            up: SIMD3<Float>(0, 0, 1),
            fovDegrees: 60
        )
        let sky = WorldSkyConfig()
        let spots = [
            FilamentLightSpec(
                localId: 1,
                isSpot: true,
                position: [134, 128, 26],
                direction: [0, 0, -1],
                colorR: 1.0,
                colorG: 0.95,
                colorB: 0.8,
                colorA: 1.0,
                intensityCandela: 12000,
                falloff: 15,
                lightFalloff: 0.5,
                radius: 10,
                spotInner: 0.2,
                spotOuter: 0.6,
                projectionTexture: nil
            ),
            FilamentLightSpec(
                localId: 2,
                isSpot: true,
                position: [138, 129, 26],
                direction: [0, 0, -1],
                colorR: 0.8,
                colorG: 0.9,
                colorB: 1.0,
                colorA: 1.0,
                intensityCandela: 9000,
                falloff: 12,
                lightFalloff: 0.5,
                radius: 8,
                spotInner: 0.2,
                spotOuter: 0.6,
                projectionTexture: nil
            ),
            FilamentLightSpec(
                localId: 3,
                isSpot: true,
                position: [160, 128, 26],
                direction: [0, 0, -1],
                colorR: 1.0,
                colorG: 1.0,
                colorB: 1.0,
                colorA: 1.0,
                intensityCandela: 3000,
                falloff: 10,
                lightFalloff: 0.5,
                radius: 6,
                spotInner: 0.2,
                spotOuter: 0.6,
                projectionTexture: nil
            ),
        ]

        // Frame 1 (above water, active foreground)
        let frame1 = coordinator.stepFrame(
            dt: 1.0 / 60.0,
            sceneIsActive: true,
            cameraPose: aboveWaterPose,
            skyConfig: sky,
            punctualLights: spots,
            reflectionsEngine: reflectionsEngine,
            reflectionsFormatSupported: true,
            hasWaterRenderableInstance: true,
            isMouselook: false,
            viewportAspect: 1.5
        )

        XCTAssertEqual(frame1.objectsInRegion, 3)
        XCTAssertGreaterThanOrEqual(frame1.visibleCandidates.count, 2)
        XCTAssertEqual(frame1.culledCount, 1)
        XCTAssertEqual(frame1.avatarCount, 1)
        XCTAssertNotNil(frame1.avatarJointPalettes[202], "MeshSkinner must produce joint palette for visible avatar")
        XCTAssertTrue(frame1.reflectionsRebuilt, "First frame must build DynamicCubemap via ReflectionsManager")
        XCTAssertEqual(reflectionsEngine.createdCubemapCount, 1)
        XCTAssertEqual(frame1.spotShadowWinners.count, 2, "SpotShadow must cap shadow-casting spots at 2")
        XCTAssertGreaterThan(frame1.weatherTimeSeconds, 0)
        XCTAssertEqual(frame1.pipelineTelemetry.backendLabel, "Filament (Metal)")
        XCTAssertTrue(frame1.pipelineTelemetry.viewFogIblColor)
        XCTAssertTrue(frame1.pipelineTelemetry.refractionPassActive)

        // Frame 2 (same sky, underwater, background paused -> weather uTime freezes)
        let underwaterPose = WorldEngineCameraPose(
            eye: SIMD3<Float>(122, 128, 18),
            center: SIMD3<Float>(132, 128, 18),
            up: SIMD3<Float>(0, 0, 1),
            fovDegrees: 60
        )
        let frame2 = coordinator.stepFrame(
            dt: 0.5,
            sceneIsActive: false,
            cameraPose: underwaterPose,
            skyConfig: sky,
            punctualLights: spots,
            reflectionsEngine: reflectionsEngine,
            reflectionsFormatSupported: true,
            hasWaterRenderableInstance: true,
            isMouselook: false,
            viewportAspect: 1.5
        )

        XCTAssertFalse(frame2.reflectionsRebuilt, "Unchanged sky fingerprint must skip cubemap rebuild")
        XCTAssertTrue(frame2.waterSwapPlan.setMaterialInstance, "Diving below waterHeight must swap to underwater material")
        XCTAssertTrue(frame2.waterSwapPlan.appliedAfter)
        XCTAssertEqual(frame2.weatherTimeSeconds, frame1.weatherTimeSeconds, accuracy: 1e-6, "Weather uTime must freeze when scene is inactive")

        // Verify BaseWorldRenderEngine.diagnosticsSnapshot surfaces live telemetry
        let baseEngine = BaseWorldRenderEngine(backend: .metal)
        baseEngine.syncScene(prims: [visiblePrim, visibleAvatar, farCulledPrim], wornHuds: [])
        baseEngine.measuredFps = 60.0
        baseEngine.measuredFrameMs = 16.6
        baseEngine.measuredDrawnCount = frame1.visibleCandidates.count
        baseEngine.measuredCulledCount = frame1.culledCount
        baseEngine.measuredAvatarCount = frame1.avatarCount
        baseEngine.measuredDrawnRecords = frame1.drawnRecords
        baseEngine.measuredVramBytes = 32 * 1024 * 1024
        baseEngine.pipelineTelemetry = frame1.pipelineTelemetry

        let snapshot = baseEngine.diagnosticsSnapshot
        XCTAssertEqual(snapshot.engineLabel, RenderBackend.metal.shortLabel)
        XCTAssertEqual(snapshot.drawn, frame1.visibleCandidates.count)
        XCTAssertEqual(snapshot.culled, 1)
        XCTAssertEqual(snapshot.avatars, 1)
        XCTAssertEqual(snapshot.fps, 60.0, accuracy: 1e-4)
        XCTAssertEqual(snapshot.vramBytes, 32 * 1024 * 1024)
        XCTAssertEqual(snapshot.pipeline?.backendLabel, "Filament (Metal)")
        XCTAssertEqual(snapshot.pipeline?.refractionPassActive, true)
    }

    // MARK: - SwapChain Background Lifecycle Policy

    func testSwapChainLifecyclePolicyRetiresWithinBudget() {
        var didFlush = false
        var didDestroy = false
        let policy = SwapChainLifecyclePolicy<NSObject>(
            flushAndWait: { timeoutNs in
                XCTAssertEqual(timeoutNs, SwapChainLifecycle.surfaceDestroyFlushTimeoutNs)
                didFlush = true
                return true
            },
            destroySwapChain: { _ in
                didDestroy = true
            }
        )
        _ = policy.onSurfaceCreated { NSObject() }
        XCTAssertNotNil(policy.windowSwapChain)

        let destroyedSynchronously = policy.onSurfaceDestroyed()
        XCTAssertTrue(destroyedSynchronously)
        XCTAssertNil(policy.windowSwapChain)
        XCTAssertTrue(didFlush)
        XCTAssertTrue(didDestroy)
        XCTAssertLessThanOrEqual(SwapChainLifecycle.surfaceDestroyFlushTimeoutNs, 1_200_000_000)
    }
}
