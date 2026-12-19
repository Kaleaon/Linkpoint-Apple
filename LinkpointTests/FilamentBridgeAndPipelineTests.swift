// FilamentBridgeAndPipelineTests.swift — Unit tests for the Filament v1.81.0
// pre-compiled v81 material catalog, backend resolution/fallback, SwapChain
// background lifecycle, and the nine wired rendering subsystems.

import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class ReflectionsEngineSpy {
    var createdCubemapCount = 0
    var createdSkyboxCount = 0
    var destroyedTextureCount = 0
    var destroyedSkyboxCount = 0

    func makeEngine() -> ReflectionsEngine {
        ReflectionsEngine(
            buildTexture: { [weak self] _ in
                self?.createdCubemapCount += 1
                return NSObject()
            },
            buildSkybox: { [weak self] _ in
                self?.createdSkyboxCount += 1
                return NSObject()
            },
            buildFlatSkybox: { [weak self] _ in
                self?.createdSkyboxCount += 1
                return NSObject()
            },
            destroyTexture: { [weak self] _ in
                self?.destroyedTextureCount += 1
            },
            destroySkybox: { [weak self] _ in
                self?.destroyedSkyboxCount += 1
            }
        )
    }
}

private final class RefractionPassEngineSpy {
    var createdViews = 0
    var createdTargets = 0
    var renderedCount = 0
    var destroyedCount = 0
    var waterLayerDisabled = false
    var postProcessingDisabled = false

    func makeEngine() -> RefractionPassEngine {
        RefractionPassEngine(
            createView: { [weak self] _, _ in
                self?.createdViews += 1
                return NSObject()
            },
            setLayerEnabled: { [weak self] _, layer, enabled in
                if layer == WaterRenderLayers.waterLayer && !enabled {
                    self?.waterLayerDisabled = true
                }
            },
            setPostProcessingEnabled: { [weak self] _, enabled in
                if !enabled {
                    self?.postProcessingDisabled = true
                }
            },
            createTarget: { [weak self] _, _, _ in
                self?.createdTargets += 1
                return (NSObject(), NSObject())
            },
            renderView: { [weak self] _ in
                self?.renderedCount += 1
            },
            destroyTarget: { [weak self] _ in
                self?.destroyedCount += 1
            },
            destroyView: { [weak self] _ in
                self?.destroyedCount += 1
            }
        )
    }
}

final class FilamentBridgeAndPipelineTests: XCTestCase {
    // MARK: - Pre-Compiled v81 Material Catalog

    func testMaterialBundlePolicyRequiresPrecompiledBundlesOnly() {
        XCTAssertEqual(MaterialBundlePolicy.loadOrder, [.precompiledBundle])
        XCTAssertEqual(MaterialBundlePolicy.catalog.count, 21)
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

        let initError = NSError(
            domain: "FilamentTest",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "SwapChain creation failed"]
        )
        let initFailure = RenderBackendProbe.buildInitFailureFallback(
            requested: .metal,
            capability: metal3,
            error: initError
        )
        XCTAssertEqual(initFailure.activeBackend, .metalReduced)
        XCTAssertTrue(initFailure.fallbackOccurred)
        XCTAssertTrue(initFailure.showFallbackBanner)
        XCTAssertTrue(initFailure.fallbackReason?.contains("SwapChain creation failed") == true)
    }

    // MARK: - Nine Rendering Modules & Live Diagnostics

    func testFramePipelineCoordinatorWiresAllNineModulesAndDiagnostics() {
        let coordinator = FilamentFramePipelineCoordinator()
        coordinator.waterHeightMeters = 20.0
        coordinator.drawDistanceMeters = 128.0
        coordinator.weatherDensity = 0.65
        coordinator.weatherKind = 1.0

        let reflectionsSpy = ReflectionsEngineSpy()
        let reflectionsEngine = reflectionsSpy.makeEngine()
        let refractionSpy = RefractionPassEngineSpy()
        let refractionEngine = refractionSpy.makeEngine()
        coordinator.installRefractionPass(engine: refractionEngine, scene: NSObject(), camera: NSObject())
        coordinator.resizeRefractionPass(viewportWidth: 1200, viewportHeight: 800)
        XCTAssertTrue(refractionSpy.waterLayerDisabled)
        XCTAssertTrue(refractionSpy.postProcessingDisabled)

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
        let behindCameraPrim = WorldRenderPrim(
            localId: 303,
            name: "Behind Camera Tower",
            position: SIMD3<Float>(90, 128, 22),
            scale: SIMD3<Float>(4, 4, 12),
            isAvatar: false
        )
        coordinator.syncScenePrims([visiblePrim, visibleAvatar, behindCameraPrim])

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
        XCTAssertEqual(reflectionsSpy.createdCubemapCount, 1)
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
        baseEngine.syncScene(prims: [visiblePrim, visibleAvatar, behindCameraPrim], wornHuds: [])
        baseEngine.measuredFps = 60
        baseEngine.measuredCulledCount = frame1.culledCount
        baseEngine.measuredAvatarCount = frame1.avatarCount
        baseEngine.measuredDrawnRecords = frame1.drawnRecords
        baseEngine.measuredVramMb = 32
        baseEngine.pipelineTelemetry = frame1.pipelineTelemetry

        let snapshot = baseEngine.diagnosticsSnapshot
        XCTAssertEqual(snapshot.engineLabel, RenderBackend.metal.shortLabel)
        XCTAssertEqual(snapshot.drawn, frame1.visibleCandidates.count)
        XCTAssertEqual(snapshot.culled, 1)
        XCTAssertEqual(snapshot.avatars, 1)
        XCTAssertEqual(snapshot.fps, 60)
        XCTAssertEqual(snapshot.vramUsedMb, 32)
        XCTAssertEqual(snapshot.pipelineTelemetry?.backendLabel, "Filament (Metal)")
        XCTAssertEqual(snapshot.pipelineTelemetry?.refractionPassActive, true)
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

    // MARK: - Refraction Resize & Stereo Per-Eye Wiring

    func testRefractionPassResizeUnbindsBeforeAndRebindsAfterResize() {
        var events: [String] = []
        let engine = RefractionPassEngine(
            createView: { _, _ in
                events.append("createView")
                return NSObject()
            },
            setLayerEnabled: { _, _, _ in },
            setPostProcessingEnabled: { _, _ in },
            createTarget: { _, w, h in
                events.append("createTarget:\(w)x\(h)")
                return (NSObject(), NSObject())
            },
            renderView: { _ in
                events.append("renderView")
            },
            detachRenderTarget: { _, _ in
                events.append("detachTarget")
            },
            destroyTarget: { _ in
                events.append("destroyTarget")
            },
            destroyView: { _ in
                events.append("destroyView")
            }
        )

        let coordinator = FilamentFramePipelineCoordinator()
        let sceneToken = NSObject()
        let cameraToken = NSObject()
        coordinator.installRefractionPass(engine: engine, scene: sceneToken, camera: cameraToken)

        var boundTextures: [Bool] = []
        coordinator.resizeRefractionPass(viewportWidth: 800, viewportHeight: 600) { tex in
            events.append(tex == nil ? "bind:nil" : "bind:tex")
            boundTextures.append(tex != nil)
        }

        XCTAssertEqual(boundTextures, [false, true])
        XCTAssertEqual(
            events,
            [
                // Install builds mono + left + right passes; resize
                // unbinds, builds the mono half-res target, then the
                // per-eye targets (eye viewport 400x600, half-res
                // 200x300), and rebinds the mono texture.
                "createView", "createView", "createView",
                "bind:nil", "createTarget:400x300",
                "createTarget:200x300", "createTarget:200x300",
                "bind:tex",
            ]
        )

        // Stereo per-eye refraction pass renders both eyes and tears down cleanly.
        events.removeAll()
        coordinator.renderStereoRefractionEye(.left) { tex in
            events.append(tex == nil ? "stereoBind:nil" : "stereoBind:tex")
        }
        XCTAssertTrue(events.contains("renderView"))
        XCTAssertTrue(events.contains("stereoBind:tex"))

        coordinator.leaveStereoRefraction { _ in }
        coordinator.destroy(reflectionsEngine: ReflectionsEngineSpy().makeEngine())
        XCTAssertTrue(events.contains("destroyView"))
    }

    // MARK: - Flexible Prim Deformation Wiring

    func testFlexiblePrimGeometryDeformationRecomputesNormals() {
        let basePrim = WorldRenderPrim(
            localId: 42,
            name: "FlexFlag",
            position: SIMD3<Float>(128, 128, 25),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(1, 1, 2),
            color: SIMD4<Float>(1, 1, 1, 1),
            fullId: UUID(),
            flexibleParams: nil
        )
        var flexPrim = basePrim
        flexPrim.flexibleParams = FlexibleParams(
            softness: 3,
            gravity: 0.5,
            drag: 1.0,
            wind: 2.0,
            tension: 1.0,
            force: CameraVec3(x: 0.6, y: 0.2, z: 0.0)
        )

        let rigidSubmeshes = WorldPrimGeometryBuilder.buildSubmeshes(
            for: basePrim,
            meshSupply: nil,
            timeSeconds: 1.25
        )
        let flexSubmeshes = WorldPrimGeometryBuilder.buildSubmeshes(
            for: flexPrim,
            meshSupply: nil,
            timeSeconds: 1.25
        )
        XCTAssertEqual(rigidSubmeshes.count, flexSubmeshes.count)
        XCTAssertFalse(flexSubmeshes.isEmpty)

        // Verify at least one tip vertex deformed relative to rigid geometry.
        var anyMoved = false
        for (rigid, flex) in zip(rigidSubmeshes, flexSubmeshes) {
            for (rv, fv) in zip(rigid.vertices, flex.vertices) {
                if simd_length(fv.position - rv.position) > 0.001 {
                    anyMoved = true
                }
                let nLen = simd_length(fv.normal)
                XCTAssertEqual(nLen, 1.0, accuracy: 0.01)
            }
        }
        XCTAssertTrue(anyMoved, "FlexibleParams should deform non-anchor prim vertices")
    }

    // MARK: - PBR Unify & Terrain Projector Shadow Policies

    func testPbrMaterialUnifyPolicyRoutingAndConserveTier() throws {
        XCTAssertEqual(
            PbrMaterialUnifyPolicy.canonicalMaterial(named: "prim_lit"),
            .success(.primLit)
        )
        XCTAssertEqual(
            PbrMaterialUnifyPolicy.canonicalMaterial(named: "prim_lit_skinned"),
            .failure(.retiredSkinnedMaterial("prim_lit_skinned"))
        )

        XCTAssertTrue(PbrMaterialUnifyPolicy.allowLitBlend(lowPowerMode: false, thermalState: .nominal))
        XCTAssertFalse(PbrMaterialUnifyPolicy.allowLitBlend(lowPowerMode: true, thermalState: .nominal))
        XCTAssertFalse(PbrMaterialUnifyPolicy.allowLitBlend(lowPowerMode: false, thermalState: .serious))

        let blendInput = PbrMaterialUnifyPolicy.FaceRoutingInput(
            fullbright: false,
            alphaMode: .blend,
            blendedPool: true,
            faceAlpha: 0.5,
            glow: 0.0
        )
        XCTAssertEqual(
            try PbrMaterialUnifyPolicy.litVariant(blendInput, allowLitBlend: true).get(),
            .blend
        )
        XCTAssertEqual(
            try PbrMaterialUnifyPolicy.litVariant(blendInput, allowLitBlend: false).get(),
            .unlit
        )

        let inactivePlan = PbrMaterialUnifyPolicy.lifecyclePlan(phase: .background, memoryWarning: false)
        XCTAssertFalse(inactivePlan.mayWarmUp)
        let activePlan = PbrMaterialUnifyPolicy.lifecyclePlan(phase: .active, memoryWarning: false)
        XCTAssertTrue(activePlan.mayWarmUp)
    }

    func testTerrainProjectorShadowPolicyGuardedBindingAndGating() {
        let allParams = Set(TerrainProjectorShadowPolicy.allParameters)

        let inactive = TerrainProjectorShadowPolicy.plan(
            TerrainProjectorShadowPolicy.Inputs(
                declaredParameters: allParams,
                shadowTextureAvailable: true,
                lightSpaceMatrix: TerrainProjectorShadowPolicy.identityMatrix,
                sceneActive: false
            )
        )
        XCTAssertTrue(inactive.bindings.isEmpty)
        XCTAssertEqual(inactive.disableReason, .sceneInactive)

        let lowPower = TerrainProjectorShadowPolicy.plan(
            TerrainProjectorShadowPolicy.Inputs(
                declaredParameters: allParams,
                shadowTextureAvailable: true,
                lightSpaceMatrix: TerrainProjectorShadowPolicy.identityMatrix,
                sceneActive: true,
                lowPowerMode: true
            )
        )
        XCTAssertFalse(lowPower.shadowMapEnabled)
        XCTAssertEqual(lowPower.disableReason, .lowPowerOrThermal)

        // Stale terrain.filamat declaring none of the shadow uniforms must emit
        // zero writes rather than crashing Filament's setParameter precondition.
        let staleMaterial = TerrainProjectorShadowPolicy.plan(
            TerrainProjectorShadowPolicy.Inputs(
                declaredParameters: [],
                shadowTextureAvailable: true,
                lightSpaceMatrix: TerrainProjectorShadowPolicy.identityMatrix,
                sceneActive: true
            )
        )
        XCTAssertTrue(staleMaterial.bindings.isEmpty)
        XCTAssertFalse(staleMaterial.shadowMapEnabled)
        XCTAssertEqual(staleMaterial.skippedUndeclared.count, TerrainProjectorShadowPolicy.allParameters.count)
    }

    func testSkyFingerprintInvalidatesOnPresetAmbientAndIblChanges() {
        let regionSky = EepSkyResolver.resolve(skyPreset: .region, eepPreview: nil).worldSkyConfig
        let middaySky = EepSkyResolver.resolve(skyPreset: .midday, eepPreview: nil).worldSkyConfig
        let portraitSky = EepSkyResolver.resolve(skyPreset: .portrait, eepPreview: nil).worldSkyConfig
        let sunsetSky = EepSkyResolver.resolve(skyPreset: .sunset, eepPreview: nil).worldSkyConfig
        let midnightSky = EepSkyResolver.resolve(skyPreset: .midnight, eepPreview: nil).worldSkyConfig

        // Identical configs produce identical fingerprints so static frames skip cubemap rebuilds.
        XCTAssertEqual(
            FilamentFramePipelineCoordinator.skyFingerprint(for: regionSky),
            FilamentFramePipelineCoordinator.skyFingerprint(for: regionSky)
        )

        // Every QuickSkyPreset invalidates the fingerprint.
        let presetFingerprints = Set([
            FilamentFramePipelineCoordinator.skyFingerprint(for: regionSky),
            FilamentFramePipelineCoordinator.skyFingerprint(for: middaySky),
            FilamentFramePipelineCoordinator.skyFingerprint(for: portraitSky),
            FilamentFramePipelineCoordinator.skyFingerprint(for: sunsetSky),
            FilamentFramePipelineCoordinator.skyFingerprint(for: midnightSky),
        ])
        XCTAssertEqual(presetFingerprints.count, 5)

        // Ambient-only, IBL-only, haze-only, and star-only edits also invalidate the fingerprint.
        let baseFp = FilamentFramePipelineCoordinator.skyFingerprint(for: middaySky)

        var ambientEdited = middaySky
        ambientEdited.ambientColor = SIMD3<Float>(0.85, 0.72, 0.55)
        XCTAssertNotEqual(FilamentFramePipelineCoordinator.skyFingerprint(for: ambientEdited), baseFp)

        var iblEdited = middaySky
        iblEdited.iblIntensity = 12_500.0
        XCTAssertNotEqual(FilamentFramePipelineCoordinator.skyFingerprint(for: iblEdited), baseFp)

        var hazeEdited = middaySky
        hazeEdited.hazeHorizon = 0.65
        XCTAssertNotEqual(FilamentFramePipelineCoordinator.skyFingerprint(for: hazeEdited), baseFp)

        var starEdited = middaySky
        starEdited.starBrightness = 450.0
        XCTAssertNotEqual(FilamentFramePipelineCoordinator.skyFingerprint(for: starEdited), baseFp)
    }
}
