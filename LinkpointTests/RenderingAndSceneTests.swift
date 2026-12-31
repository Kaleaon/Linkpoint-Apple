import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class RenderingAndSceneTests: XCTestCase {
    // MARK: - Glow / Bloom (E-5 / docs/GLOW-BLOOM-IOS.md V1–V12)

    func testGlowDefaultsAndBufferMath() {
        let settings = GlowSettings()
        XCTAssertTrue(settings.enabled)
        XCTAssertEqual(settings.iterations, 2)
        XCTAssertEqual(settings.lumWeights, GlowVec3(1, 0, 0))
        XCTAssertEqual(settings.maxExtractAlpha, 0.25, accuracy: 1e-6)
        XCTAssertEqual(settings.minLuminance, 9999, accuracy: 1e-3)
        XCTAssertEqual(settings.resolutionPow, 9)
        XCTAssertFalse(settings.hdr)
        XCTAssertEqual(settings.strength, 0.325, accuracy: 1e-6)
        XCTAssertEqual(settings.warmthAmount, 0, accuracy: 1e-6)
        XCTAssertEqual(settings.warmthWeights, GlowVec3(1, 0.5, 0.7))
        XCTAssertEqual(settings.width, 1.3, accuracy: 1e-6)
        XCTAssertTrue(settings.noise)

        // V2: buffer resolution clamps to [1, 512].
        XCTAssertEqual(glowBufferResolution(resolutionPow: -1), 1)
        XCTAssertEqual(glowBufferResolution(resolutionPow: 0), 1)
        XCTAssertEqual(glowBufferResolution(resolutionPow: 8), 256)
        XCTAssertEqual(glowBufferResolution(resolutionPow: 9), 512)
        XCTAssertEqual(glowBufferResolution(resolutionPow: 10), 512)
        XCTAssertEqual(glowBufferResolution(resolutionPow: 30), 512)

        // V3 & V4: blur pass count and blur delta halving below pow 9.
        XCTAssertEqual(glowBlurPassCount(iterations: 0), 0)
        XCTAssertEqual(glowBlurPassCount(iterations: 2), 4)
        XCTAssertEqual(glowBlurDelta(width: 1.3, resolutionPow: 9), 1.3 / 512.0, accuracy: 1e-7)
        XCTAssertEqual(glowBlurDelta(width: 1.3, resolutionPow: 8), 1.3 / 512.0, accuracy: 1e-7)
        XCTAssertEqual(glowBlurDelta(width: 1.3, resolutionPow: 10), 1.3 / 1024.0, accuracy: 1e-7)
    }

    func testGlowExtractAndFilamentResolve() {
        // V5–V8: extract luminance, warmth, and alpha.
        XCTAssertEqual(
            glowExtractLuminance(
                colour: GlowVec3(1, 1, 1),
                lumWeights: glowLumWeightsDefault,
                minLuminance: glowMinLuminanceDefault
            ),
            0,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            glowExtractLuminance(
                colour: GlowVec3(1, 0, 0),
                lumWeights: glowLumWeightsDefault,
                minLuminance: 0.5
            ),
            0.5,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            glowExtractWarmth(
                colour: GlowVec3(1, 0, 0),
                warmthWeights: glowWarmthWeightsDefault,
                minLuminance: 0.5
            ),
            0.5,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            glowExtractAlpha(
                imageAlpha: 0.1,
                luminance: 0.4,
                warmth: 0.8,
                maxExtractAlpha: 0.25,
                warmthAmount: 0.5
            ),
            0.15,
            accuracy: 1e-6
        )

        // V9–V11: Filament bloom resolution and clamps.
        let on = resolveGlowBloom(enabled: true)
        XCTAssertEqual(
            on,
            GlowBloomOptions(
                enabled: true,
                strength: 0.325,
                resolution: 512,
                levels: 4,
                threshold: true,
                blendAdditive: true
            )
        )
        let off = resolveGlowBloom(enabled: false)
        XCTAssertFalse(off.enabled)
        XCTAssertEqual(off.resolution, 512)
        XCTAssertEqual(off.levels, 4)

        var custom = GlowSettings()
        custom.strength = 2.0
        custom.iterations = 0
        custom.resolutionPow = 8
        let clamped = resolveGlowBloom(enabled: true, settings: custom)
        XCTAssertEqual(clamped.strength, 1.0, accuracy: 1e-6)
        XCTAssertEqual(clamped.levels, 3)
        XCTAssertEqual(clamped.resolution, 256)
    }

    // MARK: - Mesh LOD, Shadows, Water Fog, Texture Eviction & Motion Interpolation

    func testMeshLodSelectionAndSignature() {
        XCTAssertEqual(MeshLod.lodName(detail: 3), "high_lod")
        XCTAssertEqual(MeshLod.lodName(detail: 0), "lowest_lod")
        XCTAssertEqual(MeshLod.selectLodName(distance: 2.0, radius: 5.0), "high_lod")
        XCTAssertEqual(MeshLod.selectLodName(distance: 500.0, radius: 0.5), "lowest_lod")

        let baseSig: Int32 = 42
        let highSig = MeshLodStore.signatureWithLod(base: baseSig, lodName: "high_lod")
        let lowSig = MeshLodStore.signatureWithLod(base: baseSig, lodName: "low_lod")
        XCTAssertNotEqual(highSig, lowSig)
        XCTAssertEqual(MeshLodStore.signatureWithLod(base: baseSig, lodName: nil), baseSig &* 31)
    }

    func testMeshLodTransientCapabilityFailureDoesNotPoisonStore() {
        // Mirror cycle 786 (Android 30bf10fb/91fa4cf5): a transient
        // no-capability failure evicts the download marker and the
        // recorded failure, so the next request retries; a
        // permanent failure keeps the id failed.
        let store = MeshLodStore()
        let id = UUID()
        XCTAssertTrue(store.request(id: id))
        XCTAssertFalse(store.request(id: id))
        store.noteFailed(id: id, error: NSError(domain: "test", code: 1))
        XCTAssertNotNil(store.failure(id: id))
        store.noteTransientCapabilityFailure(id: id)
        XCTAssertNil(store.failure(id: id))
        XCTAssertEqual(store.downloadCount, 0)
        XCTAssertTrue(store.request(id: id))
        store.noteFailed(id: id, error: NSError(domain: "test", code: 2))
        XCTAssertFalse(store.request(id: id))
        XCTAssertNotNil(store.failure(id: id))
    }

    func testShadowClampingSunShadowsAndWaterFog() {
        XCTAssertEqual(shadowDetailClamped(-5), 0)
        XCTAssertEqual(shadowDetailClamped(1), 1)
        XCTAssertEqual(shadowDetailClamped(99), 2)
        XCTAssertFalse(sunShadowsEnabled(0))
        XCTAssertTrue(sunShadowsEnabled(1))
        XCTAssertTrue(sunShadowsEnabled(2))

        XCTAssertTrue(WaterFog.cameraUnderWater(eyeZ: 15.0, waterHeight: 20.0))
        XCTAssertFalse(WaterFog.cameraUnderWater(eyeZ: 25.0, waterHeight: 20.0))
        let params = WaterFogParameters(
            fogColor: WaterFog.defaultFogColor,
            fogDensity: WaterFog.defaultFogDensity,
            fogMod: WaterFog.defaultFogMod,
            waterHeight: 20.0,
            lightDirectionZ: 0.85,
            eyeZ: 15.0
        )
        let binding = WaterFogBinding(parameters: params, eye: [128, 128, 15])
        XCTAssertEqual(binding.uniforms.count, 5)
    }

    func testTextureEvictionAndMotionInterpolation() {
        let store = GpuTextureStore()
        store.budgetBytes = 1000
        let t1 = UUID()
        let t2 = UUID()
        let t3 = UUID()

        store.beginFrame()
        XCTAssertTrue(store.noteUpload(id: t1, levelSizes: [600]).isEmpty)
        store.beginFrame()
        XCTAssertTrue(store.noteUpload(id: t2, levelSizes: [300]).isEmpty)
        store.beginFrame()
        store.markUsed(id: t2)
        // Uploading 300 pushes total to 1200 > 1000; oldest unused (t1) is evicted.
        let evicted = store.noteUpload(id: t3, levelSizes: [300])
        XCTAssertEqual(evicted, [t1])
        XCTAssertEqual(store.textureBytesUsed, 600)

        let predicted = MotionInterpolation.predict(
            position: MotionVector3(x: 10, y: 20, z: 30),
            velocity: MotionVector3(x: 2, y: 0, z: 0),
            acceleration: .zero,
            frameDuration: 0.5,
            timeDilation: 1.0
        )
        XCTAssertEqual(predicted.position.x, 11.0, accuracy: 1e-6)
        XCTAssertEqual(
            MotionInterpolation.phase(elapsed: 0.5, settings: .default),
            .full
        )
        XCTAssertEqual(
            MotionInterpolation.phase(elapsed: 3.5, settings: .default),
            .stopped
        )
    }

    // MARK: - Killer Frost Water Prims (Mirror Cycle 85)

    func testWaterPrimMarkerParserTrackerAndRenderPlan() {
        XCTAssertTrue(WaterPrim.isWaterMarker("\u{2800}"))
        XCTAssertTrue(WaterPrim.isWaterMarker("  \u{2800}\n"))
        XCTAssertFalse(WaterPrim.isWaterMarker("\u{2800}\u{2800}"))
        XCTAssertFalse(WaterPrim.isWaterMarker(nil))

        XCTAssertEqual(WaterPrim.clarityFromFaceAlpha(0.0), 12.5, accuracy: 1e-5)
        XCTAssertEqual(WaterPrim.clarityFromFaceAlpha(1.0), WaterPrim.minClarity, accuracy: 1e-5)

        let parsed = WaterPrim.parseDescription("u0.8 w1.5,-0.5 r0.4,0.6 O-90 V1 Y0 c999")
        XCTAssertFalse(parsed.isDisplacer)
        XCTAssertEqual(parsed.underwaterFogModifier ?? -1, 0.8, accuracy: 1e-5)
        XCTAssertEqual(parsed.largeWaveDirection, [1.5, -0.5])
        XCTAssertEqual(parsed.fresnel, [0.4, 0.6])
        XCTAssertEqual(parsed.windRotation ?? -1, 270, accuracy: 1e-5)
        XCTAssertEqual(parsed.volumetricLighting, true)
        XCTAssertEqual(parsed.dynamicWaves, false)

        let unitBox = PrimVolume.build(params: PrimParams())
        let displacer = WaterPrim.parseDescription("d xr k4.5")
        XCTAssertTrue(displacer.isDisplacer)
        XCTAssertEqual(displacer.displacerCut, .region)
        XCTAssertEqual(
            WaterPrimRender.planFor(WaterPrimObjectInput(), settings: displacer, mesh: unitBox, eep: .defaultWater),
            .displacer(cut: .region, wakeStrength: 4.5)
        )

        let primId = UUID(uuidString: "00000000-0000-0000-0000-000000000085")!
        let tracker = WaterPrimTracker()
        XCTAssertEqual(tracker.note(objectId: primId, isMarker: true, isInWorld: true), .fetch(primId))
        tracker.markFetched(primId)
        XCTAssertEqual(tracker.note(objectId: primId, isMarker: true, isInWorld: true), .none)
        XCTAssertEqual(tracker.note(objectId: primId, isMarker: false, isInWorld: true), .clear(primId))

        let input = WaterPrimObjectInput(
            objectId: primId,
            scale: CameraVec3(x: 10, y: 10, z: 4),
            position: CameraVec3(x: 128, y: 128, z: 22),
            rotation: .identity,
            face0Color: [0.1, 0.4, 0.6, 0.2]
        )
        let plan = WaterPrimRender.planFor(input, settings: parsed, mesh: unitBox, eep: .defaultWater)
        guard case .water(let id, let surfaceFaces, let level, let params, let isFiniteBox, let bounds, _) = plan else {
            return XCTFail("Expected .water plan, got \(plan)")
        }
        XCTAssertEqual(id, primId)
        XCTAssertEqual(surfaceFaces, [0])
        XCTAssertEqual(level, 24.0, accuracy: 1e-4)
        XCTAssertTrue(isFiniteBox)
        XCTAssertEqual(bounds, [123, 123, 20, 133, 133, 24])
        XCTAssertEqual(params.colour, WaterPrimRgb(0.1, 0.4, 0.6))
        XCTAssertEqual(params.wallAlpha, 0.2, accuracy: 1e-5)
        XCTAssertEqual(params.fogModifier, 0.8, accuracy: 1e-5)

        // A sculpt prim reaches the plan with the triangulated supply (Mirror Cycle 104,
        // Android sculptPrimIsWaterFromTriangulatedMesh): it IS water — only the
        // finite-box rule stays parametric. The unit box triangulates to 16 triangles;
        // the 4 top-cap triangles are the surface, the level is the box top, and a
        // sculpt is never a finite box (its shape is the asset, not the parametric volume).
        var sculptInput = input
        sculptInput.hasSculpt = true
        let sculptPlan = WaterPrimRender.planFor(
            sculptInput, settings: parsed, mesh: unitBox.triangulated(), eep: .defaultWater
        )
        guard case .water(let sculptId, let sculptFaces, let sculptLevel, _,
                          let sculptFinite, let sculptBounds, _) = sculptPlan else {
            return XCTFail("Expected .water plan for sculpt prim, got \(sculptPlan)")
        }
        XCTAssertEqual(sculptId, primId)
        XCTAssertEqual(sculptFaces, [0, 1, 2, 3])
        XCTAssertEqual(sculptLevel, 24.0, accuracy: 1e-4)
        XCTAssertFalse(sculptFinite)
        XCTAssertNil(sculptBounds)

        // Surface footprint projects top face to world XY at z = 0 (4 fan triangles = 12 vertices).
        let footprint = WaterPrimRender.surfaceFootprint(
            plan: plan,
            mesh: unitBox,
            worldPosition: input.position,
            worldRotation: .identity,
            scale: input.scale
        )
        XCTAssertEqual(footprint.indexCount, 12)
        XCTAssertEqual(footprint.positions.count, 36)
        for i in stride(from: 2, to: footprint.positions.count, by: 3) {
            XCTAssertEqual(footprint.positions[i], 0, accuracy: 1e-6)
        }

        // Mirror Cycle 88: finite-box side walls (4 walls * 2 triangles * 3 vertices = 24 vertices).
        let walls = WaterPrimRender.wallGeometry(
            plan: plan,
            mesh: unitBox,
            worldPosition: input.position,
            worldRotation: .identity,
            scale: input.scale
        )
        XCTAssertEqual(walls.indexCount, 24)
        XCTAssertEqual(walls.positions.count, 72)
        XCTAssertEqual(walls.normals.count, 72)
        XCTAssertEqual(walls.uvs.count, 48)
        XCTAssertEqual(
            WaterPrimRender.wallGeometry(
                plan: .notWater,
                mesh: unitBox,
                worldPosition: input.position,
                worldRotation: .identity,
                scale: input.scale
            ),
            .empty
        )

        // Mirror Cycle 89: displacer cuts (straddle Z range, area-sorted, capped at 4).
        let primCutSettings = WaterPrim.parseDescription("d xp k2.5")
        let straddlingCut = WaterPrimRender.displacerCut(
            input: WaterPrimObjectInput(
                scale: CameraVec3(x: 4, y: 4, z: 4),
                position: CameraVec3(x: 128, y: 128, z: 23)
            ),
            settings: primCutSettings,
            mesh: unitBox
        )!
        let highCut = WaterPrimRender.displacerCut(
            input: WaterPrimObjectInput(
                scale: CameraVec3(x: 8, y: 8, z: 2),
                position: CameraVec3(x: 128, y: 128, z: 30)
            ),
            settings: primCutSettings,
            mesh: unitBox
        )!
        let selectedPrimCuts = WaterPrimRender.cutsForLevel(
            cuts: [straddlingCut, highCut],
            waterLevel: 24.0,
            want: .prims
        )
        XCTAssertEqual(selectedPrimCuts, [straddlingCut])
        var regionDisplacers = WaterPrimRegionDisplacerState()
        let bothCut = WaterPrimRender.displacerCut(
            input: WaterPrimObjectInput(
                scale: CameraVec3(x: 6, y: 6, z: 4),
                position: CameraVec3(x: 100, y: 100, z: 20)
            ),
            settings: WaterPrim.parseDescription("d xb k1.5"),
            mesh: unitBox
        )!
        regionDisplacers.set([straddlingCut, bothCut])
        XCTAssertEqual(regionDisplacers.uniforms(waterHeight: 20.0).count, 1)
        XCTAssertEqual(regionDisplacers.uniforms(waterHeight: 20.0).wakes[0], 1.5, accuracy: 1e-5)

        // Mirror Cycle 91: reflections cubemap bind resolves by object identity.
        final class FakeCubemap {}
        let cubemapA = FakeCubemap()
        let cubemapB = FakeCubemap()
        XCTAssertFalse(resolveEnvironmentMapBind(texture: nil as FakeCubemap?, applied: nil).changed)
        let bindA = resolveEnvironmentMapBind(texture: cubemapA, applied: nil)
        XCTAssertTrue(bindA.changed)
        XCTAssertTrue(bindA.useEnvironmentMap)
        XCTAssertTrue(bindA.texture === cubemapA)
        XCTAssertFalse(resolveEnvironmentMapBind(texture: cubemapA, applied: cubemapA).changed)
        let rebindB = resolveEnvironmentMapBind(texture: cubemapB, applied: cubemapA)
        XCTAssertTrue(rebindB.changed)
        XCTAssertTrue(rebindB.useEnvironmentMap)
        let unbind = resolveEnvironmentMapBind(texture: nil, applied: cubemapB)
        XCTAssertTrue(unbind.changed)
        XCTAssertFalse(unbind.useEnvironmentMap)

        // Mirror Cycle 92: ray-parity "camera inside" volume check + strict waterLevel gate.
        XCTAssertTrue(WaterPrimRender.isEyeInsideVolume(
            mesh: unitBox,
            eye: CameraVec3(x: 128, y: 128, z: 22),
            waterLevel: 24.0,
            worldPosition: input.position,
            worldRotation: .identity,
            scale: input.scale
        ))
        // Eye at or above waterLevel is never underwater.
        XCTAssertFalse(WaterPrimRender.isEyeInsideVolume(
            mesh: unitBox,
            eye: CameraVec3(x: 128, y: 128, z: 24.0),
            waterLevel: 24.0,
            worldPosition: input.position,
            worldRotation: .identity,
            scale: input.scale
        ))
        // Eye outside horizontal footprint is not inside volume.
        XCTAssertFalse(WaterPrimRender.isEyeInsideVolume(
            mesh: unitBox,
            eye: CameraVec3(x: 140, y: 128, z: 22),
            waterLevel: 24.0,
            worldPosition: input.position,
            worldRotation: .identity,
            scale: input.scale
        ))

        // WaterPrimRenderer reconcile, normal-map gating, 90° yaw wave rotation, walls, displacers, cubemap, and underwater swap.
        let halfSqrt2 = Float(0.5.squareRoot())
        let yaw90 = CameraQuat(x: 0, y: 0, z: halfSqrt2, w: halfSqrt2)
        let light = EnvironmentLight(
            sunDirection: [0, 0, 1],
            moonDirection: [0, 0, -1],
            sunDiffuse: [0.8, 0.8, 0.7],
            moonDiffuse: [0.1, 0.1, 0.15],
            sunAmbient: [0.25, 0.25, 0.25],
            moonAmbient: [0.05, 0.05, 0.08]
        )
        let renderer = WaterPrimRenderer()
        renderer.bindEnvironmentMap(cubemapA)
        renderer.sync(
            entries: [
                WaterPrimRendererEntry(
                    plan: plan,
                    geometry: footprint,
                    walls: walls,
                    rotation: yaw90,
                    underwater: true
                ),
            ],
            displacers: [straddlingCut],
            light: light,
            camera: [128, 128, 22],
            timeSeconds: 12.5,
            pixelAngle: 0.001,
            normalMapAvailable: { _ in true }
        )
        XCTAssertEqual(renderer.drawnCount, 1)
        let cmds = renderer.drawCommands()
        XCTAssertEqual(cmds.count, 1)
        XCTAssertEqual(cmds[0].bounds, [128, 128, 24, 5, 5, 1])
        XCTAssertTrue(cmds[0].uniforms.useNormalMap)
        XCTAssertTrue(cmds[0].uniforms.useEnvironmentMap)
        XCTAssertEqual(cmds[0].uniforms.displacers.count, 1)
        XCTAssertTrue(cmds[0].underwater)
        // (1.5, -0.5) rotated +90° around Z by yaw90 -> (0.5, 1.5), then O-90 (270° CCW) -> (1.5, -0.5) (Mirror Cycle 94).
        XCTAssertEqual(cmds[0].uniforms.waveDir1[0], 1.5, accuracy: 1e-4)
        XCTAssertEqual(cmds[0].uniforms.waveDir1[1], -0.5, accuracy: 1e-4)
        XCTAssertNil(cmds[0].uniforms.atmosphere.blueHorizon)
        XCTAssertEqual(cmds[0].uniforms.atmosphere.lightNorm, [0, 0, 1])

        // Mirror Cycle 94: WaterPrimWind S/W/O resolution and clamping (without O key, yaw90 alone produces (0.5, 1.5)).
        let noWindResolved = WaterPrimWind.resolve(
            largeLocal: [1.5, -0.5],
            smallLocal: [1.0, 0.0],
            rotation: yaw90,
            windSpeed: nil,
            windRotation: nil,
            timeScale: nil
        )
        XCTAssertEqual(noWindResolved.largeDirection[0], 0.5, accuracy: 1e-4)
        XCTAssertEqual(noWindResolved.largeDirection[1], 1.5, accuracy: 1e-4)
        XCTAssertEqual(noWindResolved.smallDirection[0], 0.0, accuracy: 1e-4)
        XCTAssertEqual(noWindResolved.smallDirection[1], 1.0, accuracy: 1e-4)
        XCTAssertEqual(noWindResolved.timeScale, 1.0, accuracy: 1e-5)

        let swoPlan = WaterPrimRender.planFor(
            input,
            settings: WaterPrim.parseDescription("w1,0 O90 W2 S0.5"),
            mesh: unitBox,
            eep: .defaultWater
        )
        let swoUniforms = WaterPrimRenderer.resolveUniforms(
            entry: WaterPrimRendererEntry(
                plan: swoPlan,
                geometry: footprint,
                walls: walls,
                rotation: .identity,
                underwater: false
            ),
            light: light,
            camera: [128, 128, 30],
            timeSeconds: 10.0,
            pixelAngle: 0.001
        )
        // (1, 0) rotated +90° CCW -> (0, 1), scaled by W=2 -> (0, 2); timeSeconds=10 * S=0.5 -> 5.0.
        XCTAssertEqual(swoUniforms.waveDir1[0], 0.0, accuracy: 1e-4)
        XCTAssertEqual(swoUniforms.waveDir1[1], 2.0, accuracy: 1e-4)
        XCTAssertEqual(swoUniforms.timeSeconds, 5.0, accuracy: 1e-4)
        XCTAssertEqual(WaterPrimWind.scaledTime(10.0, timeScale: 0), 0.0, accuracy: 1e-5)
        XCTAssertEqual(WaterPrimWind.scaledTime(10.0, timeScale: 99), 40.0, accuracy: 1e-5)

        // Mirror Cycle 95: WaterMaterialScroll normal-map scroll coordinates and analytic fallback nil gate.
        XCTAssertNil(WaterMaterialScroll.coordinates(for: swoUniforms, worldXY: [100, 200]))
        var normalMappedUniforms = swoUniforms
        normalMappedUniforms.useNormalMap = true
        let scrollCoords = WaterMaterialScroll.coordinates(for: normalMappedUniforms, worldXY: [100, 200])
        XCTAssertNotNil(scrollCoords)
        // t = 5.0 * 0.5 = 2.5; bigWave = (100*0.04 + 0*2.5*0.055, 200*0.04 + 2*2.5*0.055) = (4.0, 8.275).
        XCTAssertEqual(scrollCoords!.bigWave[0], 4.0, accuracy: 1e-4)
        XCTAssertEqual(scrollCoords!.bigWave[1], 8.275, accuracy: 1e-4)

        // Mirror Cycle 96: WaterTurbulence (T key) resolution, clamping, relative small-wave boost, and analytic slope.
        XCTAssertEqual(WaterTurbulence.regionWater, 0.0, accuracy: 1e-6)
        XCTAssertEqual(WaterTurbulence.resolved(nil), 0.0, accuracy: 1e-6)
        XCTAssertEqual(WaterTurbulence.resolved(-0.5), 0.0, accuracy: 1e-6)
        XCTAssertEqual(WaterTurbulence.resolved(2.0), 1.0, accuracy: 1e-6)
        XCTAssertEqual(WaterTurbulence.turbulence(for: swoUniforms), 0.0, accuracy: 1e-6)
        let baseWave = WaterTurbulence.combinedWave(wave1: [1, 0, 2], wave2: [0.5, 1, 0], wave3: [0, 0.5, 1], turbulence: 0)
        XCTAssertEqual(baseWave[0], 0.6, accuracy: 1e-5)
        XCTAssertEqual(baseWave[1], 0.35, accuracy: 1e-5)
        XCTAssertEqual(baseWave[2], 1.3, accuracy: 1e-5)
        let boostedWave = WaterTurbulence.combinedWave(wave1: [1, 0, 2], wave2: [0.5, 1, 0], wave3: [0, 0.5, 1], turbulence: 1.0)
        XCTAssertEqual(boostedWave[0], 0.7, accuracy: 1e-5)
        XCTAssertEqual(boostedWave[1], 0.7, accuracy: 1e-5)
        XCTAssertEqual(boostedWave[2], 1.6, accuracy: 1e-5)
        XCTAssertEqual(WaterTurbulence.analyticSlope([0.25, -0.5], turbulence: 1.0), [0.5, -1.0])

        let turbPlan = WaterPrimRender.planFor(
            input,
            settings: WaterPrim.parseDescription("T0.75"),
            mesh: unitBox,
            eep: .defaultWater
        )
        let turbUniforms = WaterPrimRenderer.resolveUniforms(
            entry: WaterPrimRendererEntry(
                plan: turbPlan,
                geometry: footprint,
                walls: walls,
                rotation: .identity,
                underwater: false
            ),
            light: light,
            camera: [128, 128, 30],
            timeSeconds: 1.0,
            pixelAngle: 0.001
        )
        XCTAssertEqual(WaterTurbulence.turbulence(for: turbUniforms), 0.75, accuracy: 1e-5)

        let wallCmds = renderer.wallDrawCommands()
        XCTAssertEqual(wallCmds.count, 1)
        XCTAssertEqual(wallCmds[0].bounds, [128, 128, 22, 5, 5, 2])
        XCTAssertEqual(wallCmds[0].uniforms.color, [0.1, 0.4, 0.6, 0.2])
        XCTAssertEqual(wallCmds[0].uniforms.fogUniforms.count, 5)

        // U0 disables underwater variant even when eye is inside volume.
        let u0Plan = WaterPrimRender.planFor(
            input,
            settings: WaterPrim.parseDescription("U0 u0.8"),
            mesh: unitBox,
            eep: .defaultWater
        )
        XCTAssertFalse(WaterPrimRenderer.isUnderwaterEffect(entry: WaterPrimRendererEntry(
            plan: u0Plan,
            geometry: footprint,
            walls: walls,
            rotation: .identity,
            underwater: true
        )))

        // Empty sync destroys stale drawn prims; destroy() clears appliedEnvironmentMap.
        renderer.sync(entries: [], light: light, camera: [0, 0, 0], timeSeconds: 13, pixelAngle: 0.001)
        XCTAssertEqual(renderer.drawnCount, 0)
        XCTAssertEqual(renderer.wallDrawCommands().count, 0)
        renderer.destroy()
        XCTAssertNil(renderer.appliedEnvironmentMap)
    }

    func testDynamicCubemapPackingMipChainAndReflectionsManager() throws {
        // Non-power-of-two sizes return nil; 64px default yields 7 mip levels (64..1).
        XCTAssertNil(DynamicCubemap.levelsFor(size: 0))
        XCTAssertNil(DynamicCubemap.levelsFor(size: 48))
        XCTAssertEqual(DynamicCubemap.levelsFor(size: 64), 7)

        // R11F_G11F_B10F round-trip and clamping invariants.
        XCTAssertEqual(DynamicCubemap.packPixel(0, -1, .nan), 0)
        let packed = DynamicCubemap.packPixel(0.5, 0.25, 1.0)
        let unpacked = DynamicCubemap.unpackPixel(packed)
        XCTAssertEqual(unpacked[0], 0.5, accuracy: 1e-3)
        XCTAssertEqual(unpacked[1], 0.25, accuracy: 1e-3)
        XCTAssertEqual(unpacked[2], 1.0, accuracy: 1e-3)

        // Small 4x4 cubemap generation + box-averaged mip chain down to 1x1.
        guard let cubemap = DynamicCubemap.generate(
            srgbRadiance: { dx, dy, dz in
                (dx > 0 ? 0.8 : 0.2, dy > 0 ? 0.6 : 0.3, dz > 0 ? 0.9 : 0.1)
            },
            size: 4
        ) else {
            return XCTFail("Expected 4x4 cubemap generation to succeed")
        }
        XCTAssertEqual(cubemap.levels, 3)
        XCTAssertEqual(cubemap.levelSize(0), 4)
        XCTAssertEqual(cubemap.levelSize(2), 1)
        XCTAssertEqual(cubemap.faceBuffer(level: 0, face: DynamicCubemap.facePosX).count, 16)
        XCTAssertEqual(cubemap.levelBuffer(level: 2).count, 6)

        // Word offsets index levelBuffer directly across every mip level,
        // and faceBytes reports 4 bytes per packed R11F_G11F_B10F word.
        for level in 0 ..< cubemap.levels {
            let s = cubemap.levelSize(level)
            let faceWords = s * s
            let offsets = cubemap.faceWordOffsets(level: level)
            XCTAssertEqual(offsets, (0 ..< DynamicCubemap.faceCount).map { $0 * faceWords })
            XCTAssertEqual(cubemap.faceBytes(level), 4 * faceWords)

            let levelWords = cubemap.levelBuffer(level: level)
            XCTAssertEqual(levelWords.count, DynamicCubemap.faceCount * faceWords)
            for face in 0 ..< DynamicCubemap.faceCount {
                let start = offsets[face]
                let slice = Array(levelWords[start ..< (start + faceWords)])
                XCTAssertEqual(slice, cubemap.faceBuffer(level: level, face: face))
            }
        }
        XCTAssertEqual(cubemap.faceWordOffsets(level: cubemap.levels - 1), [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(cubemap.faceBytes(cubemap.levels - 1), 4)

        // ReflectionsManager fingerprint gating, retired-texture lifecycle, uninstall, and forget.
        final class Handle {}
        var destroyedTextures: [ObjectIdentifier] = []
        var destroyedSkyboxes: [ObjectIdentifier] = []
        let initialFlat = Handle()
        let engine = ReflectionsEngine(
            buildTexture: { _ in Handle() },
            buildSkybox: { _ in Handle() },
            buildFlatSkybox: { _ in Handle() },
            destroyTexture: { destroyedTextures.append(ObjectIdentifier($0)) },
            destroySkybox: { destroyedSkyboxes.append(ObjectIdentifier($0)) }
        )

        let manager = ReflectionsManager(initialSkybox: initialFlat)
        XCTAssertFalse(manager.installed)

        let firstRebuilt = manager.update(
            fingerprint: 101,
            skyRadiance: { _, _, _ in (0.5, 0.6, 0.7) },
            size: 4,
            formatSupported: true,
            engine: engine
        )
        XCTAssertTrue(firstRebuilt)
        XCTAssertTrue(manager.installed)
        XCTAssertEqual(manager.rebuilds, 1)
        // D93.2: replaced skybox is retired, not destroyed, until the
        // next rebuild flushes it or destroyRetired runs.
        XCTAssertFalse(destroyedSkyboxes.contains(ObjectIdentifier(initialFlat)))
        let firstTex = try XCTUnwrap(manager.reflections)

        // Unchanged fingerprint is a no-op and preserves reference identity.
        XCTAssertFalse(manager.update(
            fingerprint: 101,
            skyRadiance: { _, _, _ in (0.5, 0.6, 0.7) },
            size: 4,
            formatSupported: true,
            engine: engine
        ))
        XCTAssertTrue(manager.reflections === firstTex)

        // Moving fingerprint builds a fresh texture and retires firstTex until destroyRetired.
        XCTAssertTrue(manager.update(
            fingerprint: 202,
            skyRadiance: { _, _, _ in (0.4, 0.5, 0.8) },
            size: 4,
            formatSupported: true,
            engine: engine
        ))
        XCTAssertEqual(manager.rebuilds, 2)
        XCTAssertFalse(manager.reflections === firstTex)
        XCTAssertFalse(destroyedTextures.contains(ObjectIdentifier(firstTex)))
        manager.destroyRetired(engine: engine)
        XCTAssertTrue(destroyedTextures.contains(ObjectIdentifier(firstTex)))
        XCTAssertTrue(destroyedSkyboxes.contains(ObjectIdentifier(initialFlat)))

        // Flag-off uninstall restores a flat skybox and clears reflections/fingerprint.
        let flat = manager.uninstall(flatSky: [0.2, 0.3, 0.5], engine: engine)
        XCTAssertNotNil(flat)
        XCTAssertFalse(manager.installed)
        XCTAssertNil(manager.lastFingerprint)

        manager.forget()
        XCTAssertNil(manager.skybox)
        XCTAssertEqual(manager.rebuilds, 0)
    }

    // MARK: - Water Prim Memoization, Sync Cache & Local-Space Ray Culling

    func testWaterPrimMeshSupplyMemoizationAndInvalidation() {
        let supply = WaterPrimMeshSupply()
        let assetId = UUID()
        let box = PrimVolume.build(params: PrimParams())
        let expectedBoxTri = box.triangulated()

        XCTAssertTrue(supply.request(assetId: assetId))
        XCTAssertFalse(supply.request(assetId: assetId))
        XCTAssertNil(supply.peekTriangulated(assetId: assetId))
        XCTAssertNil(supply.peekLocalBounds(assetId: assetId))
        XCTAssertNil(supply.revision(for: assetId))

        supply.noteSupplied(assetId: assetId, mesh: box)
        let rev1 = supply.revision(for: assetId)
        XCTAssertNotNil(rev1)

        // Repeated reads return the exact same triangulated mesh without re-running triangulated().
        let firstRead = supply.peekTriangulated(assetId: assetId)
        let secondRead = supply.peekTriangulated(assetId: assetId)
        let thirdRead = supply.peekTriangulated(assetId: assetId)
        XCTAssertEqual(firstRead, expectedBoxTri)
        XCTAssertEqual(secondRead, expectedBoxTri)
        XCTAssertEqual(thirdRead, expectedBoxTri)
        XCTAssertEqual(supply.triangulationBuildCount, 1)

        let bounds = supply.peekLocalBounds(assetId: assetId)
        XCTAssertEqual(bounds, [-0.5, -0.5, -0.5, 0.5, 0.5, 0.5])
        XCTAssertEqual(supply.triangulationBuildCount, 1)

        // Supplying a new mesh invalidates cached triangulation and bounds, and bumps revision.
        let cylinder = PrimVolume.build(params: PrimParams(profileCurve: 0), detail: 12)
        supply.noteSupplied(assetId: assetId, mesh: cylinder)
        let rev2 = supply.revision(for: assetId)
        XCTAssertNotNil(rev2)
        XCTAssertNotEqual(rev1, rev2)
        let cylRead1 = supply.peekTriangulated(assetId: assetId)
        let cylRead2 = supply.peekTriangulated(assetId: assetId)
        XCTAssertEqual(cylRead1, cylinder.triangulated())
        XCTAssertEqual(cylRead2, cylinder.triangulated())
        XCTAssertEqual(supply.triangulationBuildCount, 2)

        // Marking failed invalidates reads until re-supplied or cleared.
        supply.noteFailed(assetId: assetId)
        XCTAssertNil(supply.peekTriangulated(assetId: assetId))
        XCTAssertNil(supply.peekLocalBounds(assetId: assetId))
        XCTAssertNil(supply.revision(for: assetId))

        // clear() drops all state and resets build counter.
        supply.clear()
        XCTAssertEqual(supply.suppliedCount, 0)
        XCTAssertEqual(supply.requestedCount, 0)
        XCTAssertEqual(supply.failedCount, 0)
        XCTAssertEqual(supply.triangulationBuildCount, 0)
        XCTAssertNil(supply.peekTriangulated(assetId: assetId))

        // Verify triangulated() with empty indices (vertex-order fallback) and out-of-range indices.
        let unindexedFace = MeshFace(
            faceIndex: 0,
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 1, 0, 1, 0, 1, 1],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [],
            indices: []
        )
        let unindexedTri = PrimMesh(faces: [unindexedFace]).triangulated()
        XCTAssertEqual(unindexedTri.faces.count, 2)
        XCTAssertEqual(unindexedTri.faces[0].faceIndex, 0)
        XCTAssertEqual(unindexedTri.faces[1].faceIndex, 1)
        XCTAssertEqual(unindexedTri.faces[0].indices, [0, 1, 2])
        XCTAssertEqual(unindexedTri.faces[1].positions, [0, 0, 1, 1, 0, 1, 0, 1, 1])

        let badIndexedFace = MeshFace(
            faceIndex: 0,
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [],
            indices: [0, 1, 2, 0, 1, 99, -1, 0, 1]
        )
        let filteredTri = PrimMesh(faces: [badIndexedFace]).triangulated()
        XCTAssertEqual(filteredTri.faces.count, 1)
    }

    func testCameraQuatUnrotateAndIsEyeInsideVolumeParity() {
        // Verify CameraQuat.conjugated and unrotate(_:) invert rotate(_:) for unit quaternions.
        let axis = CameraVec3(x: 0.4, y: -0.7, z: 0.5).normalized()
        let angle: Float = 1.15
        let s = sin(angle / 2)
        let q = CameraQuat(x: axis.x * s, y: axis.y * s, z: axis.z * s, w: cos(angle / 2))
        let probe = CameraVec3(x: 3.25, y: -1.75, z: 4.5)
        let roundTrip = q.unrotate(q.rotate(probe))
        XCTAssertEqual(roundTrip.x, probe.x, accuracy: 1e-5)
        XCTAssertEqual(roundTrip.y, probe.y, accuracy: 1e-5)
        XCTAssertEqual(roundTrip.z, probe.z, accuracy: 1e-5)

        // Reference world-space Möller–Trumbore ray parity for equivalence checks.
        func referenceWorldIsEyeInside(
            mesh: PrimMesh,
            eye: CameraVec3,
            waterLevel: Float,
            worldPosition: CameraVec3,
            worldRotation: CameraQuat,
            scale: CameraVec3
        ) -> Bool {
            if eye.z >= waterLevel { return false }
            let dir = CameraVec3(x: 1, y: 0.317, z: 0.113).normalized()
            var crossings = 0
            for face in mesh.faces {
                let idx = face.indices.isEmpty ? Array(0 ..< face.vertexCount) : face.indices
                var i = 0
                while i + 2 < idx.count {
                    func wv(_ vi: Int) -> CameraVec3 {
                        let local = CameraVec3(
                            x: face.positions[vi * 3] * scale.x,
                            y: face.positions[vi * 3 + 1] * scale.y,
                            z: face.positions[vi * 3 + 2] * scale.z
                        )
                        return worldPosition + worldRotation.rotate(local)
                    }
                    let a = wv(idx[i])
                    let b = wv(idx[i + 1])
                    let c = wv(idx[i + 2])
                    let e1 = b - a
                    let e2 = c - a
                    let p = dir.cross(e2)
                    let det = e1.dot(p)
                    if abs(det) >= 1e-8 {
                        let invDet = 1 / det
                        let tv = eye - a
                        let u = tv.dot(p) * invDet
                        if u >= 0 && u <= 1 {
                            let qv = tv.cross(e1)
                            let v = dir.dot(qv) * invDet
                            if v >= 0 && u + v <= 1 && e2.dot(qv) * invDet > 1e-4 {
                                crossings += 1
                            }
                        }
                    }
                    i += 3
                }
            }
            return crossings % 2 == 1
        }

        // Closed unit box mesh for strict parity testing across arbitrary 3D rotations.
        func makeClosedBox(halfExtent h: Float) -> PrimMesh {
            let corners: [(Float, Float, Float)] = [
                (-h, -h, -h), (h, -h, -h), (h, h, -h), (-h, h, -h),
                (-h, -h, h), (h, -h, h), (h, h, h), (-h, h, h),
            ]
            var pos: [Float] = []
            var norm: [Float] = []
            for c in corners {
                pos += [c.0, c.1, c.2]
                norm += [0, 0, 1]
            }
            let tris: [Int] = [
                4, 5, 6, 4, 6, 7, // +Z
                0, 2, 1, 0, 3, 2, // -Z
                0, 1, 5, 0, 5, 4, // -Y
                2, 3, 7, 2, 7, 6, // +Y
                1, 2, 6, 1, 6, 5, // +X
                3, 0, 4, 3, 4, 7, // -X
            ]
            return PrimMesh(faces: [
                MeshFace(faceIndex: 0, positions: pos, normals: norm, uvs: [], indices: tris),
            ])
        }

        let boxMesh = makeClosedBox(halfExtent: 0.5)
        let boxBounds = boxMesh.bounds()
        let origin = CameraVec3(x: 120, y: 80, z: 30)

        // 1. Rotated / tilted + non-uniformly scaled prim.
        let nonUniformScale = CameraVec3(x: 12, y: 3, z: 6)
        let waterLevel: Float = 36.0
        let sampleOffsets: [CameraVec3] = [
            CameraVec3(x: 0, y: 0, z: 0),
            CameraVec3(x: 2, y: 0.5, z: -1),
            CameraVec3(x: -5, y: 0, z: 0),
            CameraVec3(x: 0, y: 5, z: 0),
            CameraVec3(x: 0, y: 0, z: 6.0), // at waterLevel
            CameraVec3(x: 0, y: 0, z: 7.0), // above waterLevel
            CameraVec3(x: 50, y: 50, z: -2), // distant
        ]
        for offset in sampleOffsets {
            let eye = origin + offset
            let expected = referenceWorldIsEyeInside(
                mesh: boxMesh, eye: eye, waterLevel: waterLevel,
                worldPosition: origin, worldRotation: q, scale: nonUniformScale
            )
            let actual = WaterPrimRender.isEyeInsideVolume(
                mesh: boxMesh, eye: eye, waterLevel: waterLevel,
                worldPosition: origin, worldRotation: q, scale: nonUniformScale,
                localBounds: boxBounds
            )
            XCTAssertEqual(actual, expected, "Mismatch for rotated non-uniform prim at offset \(offset)")
        }

        // 2. Negatively scaled (mirrored) prim.
        let mirroredScale = CameraVec3(x: -10, y: 8, z: -4)
        for offset in sampleOffsets {
            let eye = origin + offset
            let expected = referenceWorldIsEyeInside(
                mesh: boxMesh, eye: eye, waterLevel: waterLevel,
                worldPosition: origin, worldRotation: q, scale: mirroredScale
            )
            let actual = WaterPrimRender.isEyeInsideVolume(
                mesh: boxMesh, eye: eye, waterLevel: waterLevel,
                worldPosition: origin, worldRotation: q, scale: mirroredScale,
                localBounds: boxBounds
            )
            XCTAssertEqual(actual, expected, "Mismatch for mirrored prim at offset \(offset)")
        }
        // Center of mirrored box below waterLevel must be inside.
        XCTAssertTrue(WaterPrimRender.isEyeInsideVolume(
            mesh: boxMesh, eye: origin, waterLevel: waterLevel,
            worldPosition: origin, worldRotation: q, scale: mirroredScale,
            localBounds: boxBounds
        ))

        // 3. Zero-scaled prims must be rejected immediately.
        XCTAssertFalse(WaterPrimRender.isEyeInsideVolume(
            mesh: boxMesh, eye: origin, waterLevel: waterLevel,
            worldPosition: origin, worldRotation: .identity, scale: CameraVec3(x: 0, y: 10, z: 4)
        ))
        XCTAssertFalse(WaterPrimRender.isEyeInsideVolume(
            mesh: boxMesh, eye: origin, waterLevel: waterLevel,
            worldPosition: origin, worldRotation: .identity, scale: CameraVec3(x: 10, y: 0, z: 4)
        ))
        XCTAssertFalse(WaterPrimRender.isEyeInsideVolume(
            mesh: boxMesh, eye: origin, waterLevel: waterLevel,
            worldPosition: origin, worldRotation: .identity, scale: CameraVec3(x: 10, y: 10, z: 0)
        ))

        // 4. Hollow prim: outer box [-0.5, 0.5] + inner cavity [-0.25, 0.25].
        let innerCavity = makeClosedBox(halfExtent: 0.25)
        let hollowMesh = PrimMesh(faces: boxMesh.faces + innerCavity.faces)
        let hollowScale = CameraVec3(x: 10, y: 10, z: 10)
        // Center is inside the hollow core (even crossings) -> outside water volume.
        XCTAssertFalse(WaterPrimRender.isEyeInsideVolume(
            mesh: hollowMesh, eye: origin, waterLevel: 40,
            worldPosition: origin, worldRotation: .identity, scale: hollowScale
        ))
        // Point inside the solid shell between inner and outer walls -> inside water volume.
        let shellEye = origin + CameraVec3(x: 3.5, y: 0, z: 0)
        XCTAssertTrue(WaterPrimRender.isEyeInsideVolume(
            mesh: hollowMesh, eye: shellEye, waterLevel: 40,
            worldPosition: origin, worldRotation: .identity, scale: hollowScale
        ))

        // 5. Distant prim rejected cleanly with precomputed localBounds.
        XCTAssertFalse(WaterPrimRender.isEyeInsideVolume(
            mesh: boxMesh,
            eye: CameraVec3(x: 250, y: 250, z: 10),
            waterLevel: 40,
            worldPosition: origin,
            worldRotation: q,
            scale: nonUniformScale,
            localBounds: boxBounds
        ))
    }

    func testWaterPrimSyncCacheAndRendererGenerationSkipping() throws {
        let cache = WaterPrimSyncCache()
        let meshSupply = WaterPrimMeshSupply()
        let primId = UUID()
        let primId2 = UUID()
        let assetId = UUID()

        let unitBox = PrimVolume.build(params: PrimParams())
        meshSupply.noteSupplied(assetId: assetId, mesh: unitBox)
        let triMesh = try XCTUnwrap(meshSupply.peekTriangulated(assetId: assetId))
        let rev1 = meshSupply.revision(for: assetId)

        let baseInput = WaterPrimObjectInput(
            objectId: primId,
            scale: CameraVec3(x: 10, y: 10, z: 4),
            position: CameraVec3(x: 128, y: 128, z: 22),
            rotation: .identity,
            hasSculpt: false,
            face0Color: [0.1, 0.4, 0.6, 0.2]
        )
        var supply = WaterPrimDrawSupply(
            input: baseInput,
            mesh: unitBox,
            isAvatar: false,
            isAttachment: false,
            worldPosition: baseInput.position,
            worldRotation: .identity,
            meshRevision: nil
        )
        let settings = WaterPrim.parseDescription("u0.8")

        // First resolve builds plan + geometry; second unchanged tick reuses cache.
        let first = cache.resolve(objectId: primId, supply: supply, settings: settings, eep: .defaultWater)
        XCTAssertEqual(cache.rebuildCount, 1)
        XCTAssertEqual(cache.cacheHitCount, 0)
        XCTAssertEqual(first.localBounds, [-0.5, -0.5, -0.5, 0.5, 0.5, 0.5])

        let second = cache.resolve(objectId: primId, supply: supply, settings: settings, eep: .defaultWater)
        XCTAssertEqual(cache.rebuildCount, 1)
        XCTAssertEqual(cache.cacheHitCount, 1)
        XCTAssertEqual(second.geometryGeneration, first.geometryGeneration)
        XCTAssertEqual(second.plan, first.plan)
        XCTAssertEqual(second.geometry, first.geometry)
        XCTAssertEqual(second.walls, first.walls)

        // Transform change invalidates cache and bumps geometryGeneration.
        supply.worldPosition = CameraVec3(x: 130, y: 128, z: 22)
        supply.input.position = supply.worldPosition
        let moved = cache.resolve(objectId: primId, supply: supply, settings: settings, eep: .defaultWater)
        XCTAssertEqual(cache.rebuildCount, 2)
        XCTAssertNotEqual(moved.geometryGeneration, first.geometryGeneration)

        // Scale change invalidates cache.
        supply.input.scale = CameraVec3(x: 12, y: 10, z: 4)
        _ = cache.resolve(objectId: primId, supply: supply, settings: settings, eep: .defaultWater)
        XCTAssertEqual(cache.rebuildCount, 3)

        // Settings change invalidates cache.
        let newSettings = WaterPrim.parseDescription("u0.5 T0.4")
        _ = cache.resolve(objectId: primId, supply: supply, settings: newSettings, eep: .defaultWater)
        XCTAssertEqual(cache.rebuildCount, 4)

        // EEP water change invalidates cache.
        var customEep = WaterPrimEepWater.defaultWater
        customEep.fogMod = 0.75
        _ = cache.resolve(objectId: primId, supply: supply, settings: newSettings, eep: customEep)
        XCTAssertEqual(cache.rebuildCount, 5)

        // Mesh change (with revision) invalidates cache; steady-state with same revision hits cache.
        supply.input.hasSculpt = true
        supply.mesh = triMesh
        supply.meshRevision = rev1
        _ = cache.resolve(objectId: primId, supply: supply, settings: newSettings, eep: customEep)
        XCTAssertEqual(cache.rebuildCount, 6)
        _ = cache.resolve(objectId: primId, supply: supply, settings: newSettings, eep: customEep)
        XCTAssertEqual(cache.rebuildCount, 6)
        XCTAssertEqual(cache.cacheHitCount, 2)

        meshSupply.noteSupplied(assetId: assetId, mesh: PrimVolume.build(params: PrimParams(profileCurve: 0), detail: 12))
        supply.mesh = try XCTUnwrap(meshSupply.peekTriangulated(assetId: assetId))
        supply.meshRevision = meshSupply.revision(for: assetId)
        _ = cache.resolve(objectId: primId, supply: supply, settings: newSettings, eep: customEep)
        XCTAssertEqual(cache.rebuildCount, 7)

        // Pruning removes departed prims, clear() empties all entries.
        _ = cache.resolve(objectId: primId2, supply: supply, settings: newSettings, eep: customEep)
        XCTAssertEqual(cache.count, 2)
        cache.prune(keeping: [primId])
        XCTAssertEqual(cache.count, 1)
        cache.remove(objectId: primId)
        XCTAssertEqual(cache.count, 0)
        cache.clear()
        XCTAssertEqual(cache.rebuildCount, 0)
        XCTAssertEqual(cache.cacheHitCount, 0)

        // WaterPrimRenderer.sync skips O(V) comparisons when geometryGeneration matches,
        // while still refreshing live uniforms (timeSeconds) and underwater state.
        let light = EnvironmentLight(
            sunDirection: [0, 0, 1],
            moonDirection: [0, 0, -1],
            sunDiffuse: [0.8, 0.8, 0.7],
            moonDiffuse: [0.1, 0.1, 0.15],
            sunAmbient: [0.25, 0.25, 0.25],
            moonAmbient: [0.05, 0.05, 0.08]
        )
        let renderer = WaterPrimRenderer()
        let entry1 = WaterPrimRendererEntry(
            plan: first.plan,
            geometry: first.geometry,
            walls: first.walls,
            rotation: .identity,
            underwater: false,
            geometryGeneration: first.geometryGeneration
        )
        renderer.sync(entries: [entry1], light: light, camera: [128, 128, 30], timeSeconds: 1.0, pixelAngle: 0.001)
        XCTAssertEqual(renderer.geometryComparisonSkipCount, 0)
        XCTAssertEqual(renderer.drawCommands()[0].uniforms.timeSeconds, 1.0, accuracy: 1e-4)

        let entry2 = WaterPrimRendererEntry(
            plan: first.plan,
            geometry: first.geometry,
            walls: first.walls,
            rotation: .identity,
            underwater: true,
            geometryGeneration: first.geometryGeneration
        )
        renderer.sync(entries: [entry2], light: light, camera: [128, 128, 22], timeSeconds: 2.5, pixelAngle: 0.001)
        XCTAssertEqual(renderer.geometryComparisonSkipCount, 1)
        XCTAssertEqual(renderer.drawCommands()[0].uniforms.timeSeconds, 2.5, accuracy: 1e-4)
        XCTAssertTrue(renderer.drawCommands()[0].underwater)
        XCTAssertEqual(renderer.wallDrawCommands().count, 1)

        // Bumping geometryGeneration runs geometry update without incrementing skip count.
        let entry3 = WaterPrimRendererEntry(
            plan: moved.plan,
            geometry: moved.geometry,
            walls: moved.walls,
            rotation: .identity,
            underwater: false,
            geometryGeneration: moved.geometryGeneration
        )
        renderer.sync(entries: [entry3], light: light, camera: [130, 128, 30], timeSeconds: 3.0, pixelAngle: 0.001)
        XCTAssertEqual(renderer.geometryComparisonSkipCount, 1)
        XCTAssertEqual(renderer.drawCommands()[0].bounds[0], 130, accuracy: 1e-4)
    }

    func testWaterPrimSteadyStateSyncBenchmark() {
        let primCount = 24
        let ticks = 40
        let assetId = UUID()
        let rawMesh = PrimVolume.build(params: PrimParams(profileCurve: 0), detail: 48)
        let light = EnvironmentLight(
            sunDirection: [0, 0, 1],
            moonDirection: [0, 0, -1],
            sunDiffuse: [0.8, 0.8, 0.7],
            moonDiffuse: [0.1, 0.1, 0.15],
            sunAmbient: [0.25, 0.25, 0.25],
            moonAmbient: [0.05, 0.05, 0.08]
        )
        let settings = WaterPrim.parseDescription("u0.7 T0.3")
        let camera: [Float] = [10, 10, 15]
        let eye = CameraVec3(x: camera[0], y: camera[1], z: camera[2])

        let prims: [(UUID, WaterPrimObjectInput)] = (0 ..< primCount).map { idx in
            let id = UUID()
            let pos = CameraVec3(x: Float(60 + (idx % 6) * 20), y: Float(60 + (idx / 6) * 20), z: 22)
            let input = WaterPrimObjectInput(
                objectId: id,
                scale: CameraVec3(x: 8, y: 8, z: 4),
                position: pos,
                rotation: CameraQuat.aroundZ(Float(idx) * 0.2),
                hasSculpt: true,
                face0Color: [0.1, 0.4, 0.6, 0.2]
            )
            return (id, input)
        }

        // Baseline (uncached): re-triangulate, re-plan, rebuild footprint & walls,
        // unculled per-triangle world transform, and O(V) renderer array comparison each tick.
        let baselineRenderer = WaterPrimRenderer()
        let baselineStart = Date().timeIntervalSinceReferenceDate
        for tick in 0 ..< ticks {
            var entries: [WaterPrimRendererEntry] = []
            entries.reserveCapacity(primCount)
            for (_, input) in prims {
                let tri = rawMesh.triangulated()
                let plan = WaterPrimRender.planFor(input, settings: settings, mesh: tri, eep: .defaultWater)
                guard case let .water(_, _, waterLevel: level, _, _, _, _) = plan else { continue }
                let geom = WaterPrimRender.surfaceFootprint(
                    plan: plan, mesh: tri,
                    worldPosition: input.position, worldRotation: input.rotation, scale: input.scale
                )
                let walls = WaterPrimRender.wallGeometry(
                    plan: plan, mesh: tri,
                    worldPosition: input.position, worldRotation: input.rotation, scale: input.scale
                )
                let underwater = WaterPrimRender.isEyeInsideVolume(
                    mesh: tri, eye: eye, waterLevel: level,
                    worldPosition: input.position, worldRotation: input.rotation, scale: input.scale
                )
                entries.append(WaterPrimRendererEntry(
                    plan: plan, geometry: geom, walls: walls,
                    rotation: input.rotation, underwater: underwater
                ))
            }
            baselineRenderer.sync(
                entries: entries, light: light, camera: camera,
                timeSeconds: Float(tick) * 0.5, pixelAngle: 0.001
            )
        }
        let baselineElapsed = Date().timeIntervalSinceReferenceDate - baselineStart

        // Optimized (cached): memoized triangulated mesh, per-object sync cache,
        // O(1) local AABB culling, and geometryGeneration-gated renderer sync.
        let meshSupply = WaterPrimMeshSupply()
        meshSupply.noteSupplied(assetId: assetId, mesh: rawMesh)
        let syncCache = WaterPrimSyncCache()
        let cachedRenderer = WaterPrimRenderer()
        let cachedStart = Date().timeIntervalSinceReferenceDate
        for tick in 0 ..< ticks {
            var entries: [WaterPrimRendererEntry] = []
            entries.reserveCapacity(primCount)
            let tri = meshSupply.peekTriangulated(assetId: assetId)!
            let rev = meshSupply.revision(for: assetId)
            for (id, input) in prims {
                let supply = WaterPrimDrawSupply(
                    input: input, mesh: tri, isAvatar: false, isAttachment: false,
                    worldPosition: input.position, worldRotation: input.rotation,
                    meshRevision: rev
                )
                let cached = syncCache.resolve(
                    objectId: id, supply: supply, settings: settings, eep: .defaultWater
                )
                guard case let .water(_, _, waterLevel: level, _, _, _, _) = cached.plan else { continue }
                let underwater = WaterPrimRender.isEyeInsideVolume(
                    mesh: tri, eye: eye, waterLevel: level,
                    worldPosition: input.position, worldRotation: input.rotation, scale: input.scale,
                    localBounds: cached.localBounds
                )
                entries.append(WaterPrimRendererEntry(
                    plan: cached.plan, geometry: cached.geometry, walls: cached.walls,
                    rotation: input.rotation, underwater: underwater,
                    geometryGeneration: cached.geometryGeneration
                ))
            }
            cachedRenderer.sync(
                entries: entries, light: light, camera: camera,
                timeSeconds: Float(tick) * 0.5, pixelAngle: 0.001
            )
        }
        let cachedElapsed = Date().timeIntervalSinceReferenceDate - cachedStart

        XCTAssertEqual(meshSupply.triangulationBuildCount, 1)
        XCTAssertEqual(syncCache.rebuildCount, primCount)
        XCTAssertEqual(syncCache.cacheHitCount, primCount * (ticks - 1))
        XCTAssertEqual(cachedRenderer.geometryComparisonSkipCount, primCount * (ticks - 1))
        XCTAssertEqual(cachedRenderer.drawCommands(), baselineRenderer.drawCommands())
        XCTAssertLessThan(
            cachedElapsed, baselineElapsed,
            "Expected cached steady-state sync (\(cachedElapsed)s) to be faster than baseline (\(baselineElapsed)s)"
        )
    }

    // MARK: - MeshUploadEncoder (LLMesh binary encoding + Foundation zlib deflate)

    func testMeshUploadEncoderEncodesMinimalModelToValidLlMesh() throws {
        let submesh = SubmeshInput(
            name: "Triangle",
            positions: [
                0, 0, 0,
                1, 0, 0,
                0, 1, 0,
            ],
            normals: [
                0, 0, 1,
                0, 0, 1,
                0, 0, 1,
            ],
            uvs: [
                0, 0,
                1, 0,
                0, 1,
            ],
            indices: [0, 1, 2]
        )
        let model = ParsedModel(name: "MinimalTriangle", submeshes: [submesh])

        let encoded = try MeshUploadEncoder.encodeToLlMesh(model)
        XCTAssertEqual(encoded.first, UInt8(ascii: "{"))

        let placeholderHeader = LlsdBinary.encode(.map([
            ("version", .int(1)),
            ("creator", .string("Linkpoint Mesh Uploader")),
            ("high_lod", .map([("offset", .int(0)), ("size", .int(0))])),
        ]))
        XCTAssertGreaterThan(encoded.count, placeholderHeader.count)

        let highBlock = encoded.subdata(in: placeholderHeader.count ..< encoded.count)
        let expectedHeader = LlsdBinary.encode(.map([
            ("version", .int(1)),
            ("creator", .string("Linkpoint Mesh Uploader")),
            ("high_lod", .map([("offset", .int(0)), ("size", .int(highBlock.count))])),
        ]))
        XCTAssertEqual(encoded.prefix(expectedHeader.count), expectedHeader)

        let inflated = try (highBlock as NSData).decompressed(using: .zlib) as Data
        XCTAssertEqual(inflated.first, UInt8(ascii: "["))
        XCTAssertEqual(inflated.last, UInt8(ascii: "]"))
        for key in ["PositionDomain", "Position", "Normal", "TexCoord0Domain", "TexCoord0", "TriangleList"] {
            XCTAssertNotNil(inflated.range(of: Data(key.utf8)), "Expected LLMesh submesh key \(key)")
        }

        XCTAssertThrowsError(try MeshUploadEncoder.encodeToLlMesh(ParsedModel(name: "Empty", submeshes: [])))
    }

    // MARK: - Per-Frame Light & Shadow Sync Deduplication

    private func makeSpotSpec(
        localId: Int64,
        position: [Double],
        direction: [Double]? = [0, 0, -1],
        radius: Double = 10.0,
        isSpot: Bool = true,
        texture: UUID? = UUID()
    ) -> FilamentLightSpec {
        FilamentLightSpec(
            localId: localId,
            isSpot: isSpot,
            position: position,
            direction: direction,
            colorR: 1.0,
            colorG: 0.9,
            colorB: 0.8,
            colorA: 1.0,
            intensityCandela: 100.0,
            falloff: lightSize(radius: radius, deferred: true),
            lightFalloff: 0.75 * deferredLightFalloff,
            radius: radius,
            spotInner: isSpot ? (.pi / 4) : 0,
            spotOuter: isSpot ? (.pi / 4) : 0,
            projectionTexture: isSpot ? texture : nil
        )
    }

    func testResolveFilamentLightsFadedMatchesNearbyAndCaps() {
        let spotTex = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let spotImage = LightImageParams(texture: spotTex, fov: .pi / 3, focus: 0.5, ambiance: 0.1)
        let zeroRadius = LightParams(
            colorR: 1, colorG: 1, colorB: 1, intensity: 1, radius: 0, falloff: 0.75, cutoff: 0
        )
        let tooDim = LightParams(
            colorR: 0.001, colorG: 0.001, colorB: 0.001, intensity: 0.5, radius: 10, falloff: 0.75, cutoff: 0
        )

        var faded: [FadedNearbyLight] = []
        var nearby: [NearbyLight] = []
        for i in 0 ..< (maxSyncedLights + 5) {
            let id = Int64(i + 1)
            let params: LightParams = (i == 1) ? zeroRadius : ((i == 2) ? tooDim : .default)
            let image: LightImageParams? = (i % 2 == 0) ? spotImage : nil
            let pos = [Double(i), 0.0, 2.0]
            faded.append(FadedNearbyLight(
                localId: id,
                position: pos,
                params: params,
                image: image,
                rotation: .identity,
                distance: Double(i),
                visibility: 0.75
            ))
            nearby.append(NearbyLight(
                localId: id,
                position: pos,
                params: params,
                distance: Double(i),
                rotation: .identity,
                image: image
            ))
        }

        let fromFaded = resolveFilamentLights(faded: faded)
        let fromNearby = resolveFilamentLights(nearby: nearby)
        XCTAssertEqual(fromFaded, fromNearby)
        // Two invalid lights (index 1 and 2) dropped within the maxSyncedLights prefix.
        XCTAssertEqual(fromFaded.count, maxSyncedLights - 2)
        XCTAssertFalse(fromFaded.contains { $0.localId == 2 || $0.localId == 3 })
        XCTAssertFalse(fromFaded.contains { $0.localId > Int64(maxSyncedLights) })
    }

    func testSpotShadowSelectionTieBreakingExclusionAndEdgeCases() {
        let camera = [0.0, 0.0, 0.0]
        let cameraAt = [0.0, 0.0, -1.0]

        // Inline priority matches spotShadowEvalPoint and handles nil direction as (0, 0, -1).
        let nilDirSpot = makeSpotSpec(localId: 1, position: [3, 4, 5], direction: nil, radius: 8.0)
        let explicitDirSpot = makeSpotSpec(localId: 2, position: [3, 4, 5], direction: [0, 0, -1], radius: 8.0)
        let eval = spotShadowEvalPoint(spec: nilDirSpot, cameraAt: cameraAt)
        let dx = eval[0] - camera[0]
        let dy = eval[1] - camera[1]
        let dz = eval[2] - camera[2]
        let expectedPriority = pow(8.0 / max(sqrt(dx * dx + dy * dy + dz * dz), minShadowDistance), 2)
        XCTAssertEqual(
            spotShadowPriority(spec: nilDirSpot, camera: camera, cameraAt: cameraAt),
            expectedPriority,
            accuracy: 1e-12
        )
        XCTAssertEqual(
            spotShadowPriority(spec: nilDirSpot, camera: camera, cameraAt: cameraAt),
            spotShadowPriority(spec: explicitDirSpot, camera: camera, cameraAt: cameraAt),
            accuracy: 1e-12
        )

        // Shadow detail below spotShadowDetailMin returns empty immediately.
        XCTAssertTrue(
            selectSpotShadowLights(
                specs: [nilDirSpot, explicitDirSpot],
                camera: camera,
                cameraAt: cameraAt,
                shadowDetail: spotShadowDetailMin - 1
            ).isEmpty
        )

        // Equal priority preserves input order; point lights never win.
        let point = makeSpotSpec(localId: 100, position: [0, 0, 0], radius: 20.0, isSpot: false, texture: nil)
        let tieA = makeSpotSpec(localId: 10, position: [0, 0, 10], radius: 5.0)
        let tieB = makeSpotSpec(localId: 20, position: [0, 0, 10], radius: 5.0)
        let tieC = makeSpotSpec(localId: 30, position: [0, 0, 10], radius: 5.0)
        XCTAssertEqual(
            selectSpotShadowLights(
                specs: [point, tieA, tieB, tieC],
                camera: camera,
                cameraAt: cameraAt,
                shadowDetail: spotShadowDetailMin
            ),
            Set([10, 20])
        )

        // excludingLocalId skips the bound projector without filtering specs externally.
        XCTAssertEqual(
            selectSpotShadowLights(
                specs: [point, tieA, tieB, tieC],
                camera: camera,
                cameraAt: cameraAt,
                shadowDetail: spotShadowDetailMin,
                excludingLocalId: 10
            ),
            Set([20, 30])
        )

        // Higher priority later in input displaces earlier ties while keeping first tie as #2.
        let strong = makeSpotSpec(localId: 40, position: [0, 0, 2], radius: 10.0)
        XCTAssertEqual(
            selectSpotShadowLights(
                specs: [tieA, tieB, tieC, strong],
                camera: camera,
                cameraAt: cameraAt,
                shadowDetail: spotShadowDetailMin
            ),
            Set([40, 10])
        )

        // Spots with radius <= 0 score 0 and preserve input-order tie-breaking.
        let zeroA = makeSpotSpec(localId: 50, position: [0, 0, 5], radius: 0.0)
        let zeroB = makeSpotSpec(localId: 51, position: [0, 0, 5], radius: -1.0)
        let zeroC = makeSpotSpec(localId: 52, position: [0, 0, 5], radius: 0.0)
        XCTAssertEqual(
            selectSpotShadowLights(
                specs: [zeroA, zeroB, zeroC],
                camera: camera,
                cameraAt: cameraAt,
                shadowDetail: spotShadowDetailMin
            ),
            Set([50, 51])
        )
    }

    func testFilamentLightSyncPreResolvedOverloadParity() {
        let camera = [0.0, 0.0, 0.0]
        let cameraAt = [0.0, 0.0, -1.0]
        let spotImage = LightImageParams(
            texture: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            fov: .pi / 2,
            focus: 0,
            ambiance: 0
        )

        let frame1: [FadedNearbyLight] = [
            FadedNearbyLight(
                localId: 1, position: [0, 0, 4], params: .default,
                image: spotImage, rotation: .identity, distance: 4, visibility: 0.5
            ),
            FadedNearbyLight(
                localId: 2, position: [0, 0, 8], params: .default,
                image: spotImage, rotation: .identity, distance: 8, visibility: 1.0
            ),
            FadedNearbyLight(
                localId: 3, position: [0, 0, 12], params: .default,
                image: spotImage, rotation: .identity, distance: 12, visibility: 1.0
            ),
            FadedNearbyLight(
                localId: 4, position: [0, 0, 6], params: .default,
                image: nil, rotation: .identity, distance: 6, visibility: 1.0
            ),
        ]
        // Frame 2: light 2 fades in visibility only, light 3 moves closer to win shadow slot, light 4 leaves.
        let frame2: [FadedNearbyLight] = [
            FadedNearbyLight(
                localId: 1, position: [0, 0, 4], params: .default,
                image: spotImage, rotation: .identity, distance: 4, visibility: 1.0
            ),
            FadedNearbyLight(
                localId: 2, position: [0, 0, 8], params: .default,
                image: spotImage, rotation: .identity, distance: 8, visibility: 0.75
            ),
            FadedNearbyLight(
                localId: 3, position: [0, 0, 2], params: .default,
                image: spotImage, rotation: .identity, distance: 2, visibility: 1.0
            ),
        ]

        let legacySync = FilamentLightSync()
        let preResolvedSync = FilamentLightSync()

        for (frame, suppressed) in [(frame1, Int64(1)), (frame2, Int64(1)), (frame2, nil as Int64?)] {
            let legacyActions = legacySync.sync(
                faded: frame,
                camera: camera,
                cameraAt: cameraAt,
                shadowDetail: spotShadowDetailMin,
                suppressedLocalId: suppressed
            )
            let specs = resolveFilamentLights(faded: frame)
            let winners = selectSpotShadowLights(
                specs: specs,
                camera: camera,
                cameraAt: cameraAt,
                shadowDetail: spotShadowDetailMin,
                excludingLocalId: suppressed
            )
            let directActions = preResolvedSync.sync(
                specs: specs,
                faded: frame,
                shadowWinners: winners,
                suppressedLocalId: suppressed
            )
            XCTAssertEqual(directActions, legacyActions)
            XCTAssertEqual(preResolvedSync.lightsCount, legacySync.lightsCount)
        }
    }

    func testNearbyLightFaderOrderingAndDropSemantics() {
        let camera = [0.0, 0.0, 0.0]

        // Deferred mode: closest-first ordering, stale removal, and fade-out drop.
        let deferredFader = NearbyLightFader()
        let farCandidate = LightCandidate(localId: 10, position: [0, 0, 40], params: .default)
        let nearCandidate = LightCandidate(localId: 20, position: [0, 0, 15], params: .default)
        let midCandidate = LightCandidate(localId: 30, position: [0, 0, 25], params: .default)

        // Frame 1 inserts lights at fade=0 (visibility 0 -> omitted), advances fade by dt.
        XCTAssertTrue(deferredFader.update(
            candidates: [farCandidate, nearCandidate, midCandidate],
            cameraPosition: camera,
            farClip: 100,
            deferred: true,
            frameInterval: 0.1
        ).isEmpty)

        // Frame 2 shows all 3 in closest-first order.
        let frame2 = deferredFader.update(
            candidates: [farCandidate, nearCandidate, midCandidate],
            cameraPosition: camera,
            farClip: 100,
            deferred: true,
            frameInterval: 0.1
        )
        XCTAssertEqual(frame2.map(\.localId), [20, 30, 10])

        // Removing midCandidate drops it immediately; moving farCandidate out of range fades it out and drops it.
        let farOutOfRange = LightCandidate(localId: 10, position: [0, 0, 200], params: .default)
        _ = deferredFader.update(
            candidates: [nearCandidate, farOutOfRange],
            cameraPosition: camera,
            farClip: 100,
            deferred: true,
            frameInterval: lightFadeTime
        )
        XCTAssertNil(deferredFader.fade(for: 30))
        let afterFadeOut = deferredFader.update(
            candidates: [nearCandidate, farOutOfRange],
            cameraPosition: camera,
            farClip: 100,
            deferred: true,
            frameInterval: 0.05
        )
        XCTAssertEqual(afterFadeOut.map(\.localId), [20])
        XCTAssertNil(deferredFader.fade(for: 10))

        // Non-deferred mode: capped at maxLocalLights (6), closest-first, closer newcomer marks farthest to fade out.
        let forwardFader = NearbyLightFader()
        var forwardCandidates: [LightCandidate] = (1 ... maxLocalLights).map { i in
            LightCandidate(localId: Int64(i), position: [0, 0, Double(10 + i * 5)], params: .default)
        }
        _ = forwardFader.update(
            candidates: forwardCandidates,
            cameraPosition: camera,
            farClip: 256,
            deferred: false,
            frameInterval: lightFadeTime
        )
        let shownForward = forwardFader.update(
            candidates: forwardCandidates,
            cameraPosition: camera,
            farClip: 256,
            deferred: false,
            frameInterval: lightFadeTime
        )
        XCTAssertEqual(shownForward.map(\.localId), [1, 2, 3, 4, 5, 6])

        // A closer newcomer (localId 99) marks the farthest (localId 6) to fade out.
        forwardCandidates.append(LightCandidate(localId: 99, position: [0, 0, 1], params: .default))
        _ = forwardFader.update(
            candidates: forwardCandidates,
            cameraPosition: camera,
            farClip: 256,
            deferred: false,
            frameInterval: lightFadeTime
        )
        XCTAssertLessThan(forwardFader.fade(for: 6) ?? 0, 0)
    }

    func testSelectSpotShadowLights256Performance() {
        let camera = [128.0, 128.0, 25.0]
        let cameraAt = [0.0, 1.0, 0.0]
        let spotImage = LightImageParams(
            texture: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
            fov: .pi / 2,
            focus: 0,
            ambiance: 0
        )
        let faded: [FadedNearbyLight] = (1 ... 256).map { i in
            let x = 128.0 + Double(i % 16) * 2.0
            let y = 128.0 + Double(i / 16) * 2.0
            let position: [Double] = [x, y, 25.0]
            return FadedNearbyLight(
                localId: Int64(i),
                position: position,
                params: .default,
                image: spotImage,
                rotation: .identity,
                distance: Double(i),
                visibility: 1.0
            )
        }
        let specs = resolveFilamentLights(faded: faded)
        let sync = FilamentLightSync()

        measure {
            let winners = selectSpotShadowLights(
                specs: specs,
                camera: camera,
                cameraAt: cameraAt,
                shadowDetail: spotShadowDetailMin,
                excludingLocalId: 1
            )
            _ = sync.sync(
                specs: specs,
                faded: faded,
                shadowWinners: winners,
                suppressedLocalId: 1
            )
        }
    }

    #if !canImport(LinkpointCore) && canImport(UIKit)
        @MainActor
        func testSessionBridgeSyncFilamentLightsParityAndWaterFogReuse() {
            let bridge = SessionBridge()
            let texA = UUID(uuidString: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")!
            let texB = UUID(uuidString: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")!
            let texC = UUID(uuidString: "cccccccc-cccc-cccc-cccc-cccccccccccc")!

            bridge.setShadowDetail(spotShadowDetailMin)
            bridge.updateWaterSettings(WaterFogSettings(
                fogColor: [0.05, 0.15, 0.25],
                fogDensity: 2.5,
                fogMod: 0.3,
                waterHeight: 20.0,
                blurMultiplier: 0.05
            ))

            bridge.updateLight(
                localId: 1,
                position: [128, 128, 18],
                params: .default,
                image: LightImageParams(texture: texA, fov: .pi / 2, focus: 0, ambiance: 0),
                scale: [1, 1, 1]
            )
            bridge.updateLight(
                localId: 2,
                position: [128, 130, 18],
                params: .default,
                image: LightImageParams(texture: texB, fov: .pi / 2, focus: 0, ambiance: 0),
                scale: [1, 1, 1]
            )
            bridge.updateLight(
                localId: 3,
                position: [128, 132, 18],
                params: .default,
                image: LightImageParams(texture: texC, fov: .pi / 2, focus: 0, ambiance: 0),
                scale: [1, 1, 1]
            )

            // Frame 1 (fade-in start): nil boundProjector and nil scene-light inputs.
            bridge.projectionTextureWidthProvider = nil
            _ = bridge.syncFilamentLights(
                cameraPosition: [128, 127, 18],
                cameraAt: [0, 1, 0],
                frameInterval: lightFadeTime
            )
            XCTAssertEqual(bridge.projectorMaterialBinding, .unbound)
            XCTAssertNil(bridge.waterGlintBinding)
            XCTAssertNil(bridge.waterUnderwaterBinding)
            XCTAssertTrue(bridge.waterUnderwater)

            // Frame 2: lights visible, texA resident -> localId 1 bound as projector and excluded from shadows.
            bridge.projectionTextureWidthProvider = { id in id == texA ? 512 : nil }
            let actions = bridge.syncFilamentLights(
                cameraPosition: [128, 127, 18],
                cameraAt: [0, 1, 0],
                frameInterval: lightFadeTime,
                lightDirectionZ: 0.7,
                lightDiffuse: [0.9, 0.85, 0.8],
                lightDirection: [0.0, 0.714, 0.7],
                surfaceAmbient: [0.2, 0.2, 0.25]
            )
            XCTAssertEqual(bridge.projectorMaterialBinding.projector?.localId, 1)
            XCTAssertEqual(bridge.filamentLightCount, 2)
            XCTAssertEqual(bridge.spotShadowWinners, Set([2, 3]))
            XCTAssertFalse(bridge.spotShadowWinners.contains(1))
            XCTAssertEqual(actions.count, 2)

            // WaterFogParameters is computed once and reused identically by waterFogBinding and waterUnderwaterBinding.
            XCTAssertNotNil(bridge.waterGlintBinding)
            XCTAssertNotNil(bridge.waterUnderwaterBinding)
            XCTAssertEqual(bridge.waterFogBinding.parameters, bridge.waterUnderwaterBinding?.fogParameters)
            XCTAssertEqual(bridge.waterFogBinding.eye, [128, 127, 18])

            bridge.clearLights()
        }

        @MainActor
        func testSessionBridgeSyncFilamentLights256Performance() {
            let bridge = SessionBridge()
            let tex = UUID(uuidString: "dddddddd-dddd-dddd-dddd-dddddddddddd")!
            let spotImage = LightImageParams(texture: tex, fov: .pi / 2, focus: 0, ambiance: 0)
            bridge.setShadowDetail(spotShadowDetailMin)
            bridge.projectionTextureWidthProvider = { id in id == tex ? 512 : nil }

            for i in 1 ... 256 {
                bridge.updateLight(
                    localId: Int64(i),
                    position: [128.0 + Double(i % 16) * 2.0, 128.0 + Double(i / 16) * 2.0, 22.0],
                    params: .default,
                    image: spotImage,
                    scale: [1, 1, 1]
                )
            }
            // Prime fader so all 256 lights are visible during measurement.
            _ = bridge.syncFilamentLights(
                cameraPosition: [128, 128, 22],
                cameraAt: [0, 1, 0],
                frameInterval: lightFadeTime,
                lightDirectionZ: 0.85,
                lightDiffuse: [0.8, 0.8, 0.75],
                lightDirection: [0, 0.526, 0.85],
                surfaceAmbient: [0.2, 0.2, 0.2]
            )

            measure {
                MainActor.assumeIsolated {
                    _ = bridge.syncFilamentLights(
                        cameraPosition: [128, 128, 22],
                        cameraAt: [0, 1, 0],
                        frameInterval: 1.0 / 60.0,
                        lightDirectionZ: 0.85,
                        lightDiffuse: [0.8, 0.8, 0.75],
                        lightDirection: [0, 0.526, 0.85],
                        surfaceAmbient: [0.2, 0.2, 0.2]
                    )
                }
            }
            bridge.clearLights()
        }
    #endif

    // MARK: - DevicePowerState display refresh rate

    @MainActor
    func testCurrentDisplayRefreshHzWithinValidRange() {
        let refreshHz = DevicePowerState.currentDisplayRefreshHz()
        XCTAssertGreaterThanOrEqual(refreshHz, AdaptiveVSyncController.minRefreshHz)
        XCTAssertLessThanOrEqual(refreshHz, AdaptiveVSyncController.maxRefreshHz)
        #if !canImport(UIKit)
            XCTAssertEqual(refreshHz, AdaptiveVSyncController.defaultRefreshHz)
        #endif
    }
}

// Session 1737 (iOS): Texture Refresh policy tests.
final class TextureRefreshPolicyTests: XCTestCase {
    typealias P = TextureRefreshPolicy

    private func sentinels(
        nullId: UUID, blankId: UUID,
        invisibleId: UUID, localId: UUID,
        bomSentinel: UUID, bakedHead: UUID,
        bakedUpper: UUID
    ) -> P.Sentinels {
        var s = P.Sentinels(
            nullId: nullId, blankId: blankId,
            invisibleId: invisibleId
        )
        s.localIds = [localId]
        s.bomSentinelToSlot = [bomSentinel: 8]
        s.bakedBySlot = [8: bakedHead, 9: bakedUpper]
        return s
    }

    func testLinksetCollectionMatchesAndroid() {
        let nullId = UUID(), blankId = UUID()
        let invisibleId = UUID(), localId = UUID()
        let s = sentinels(
            nullId: nullId, blankId: blankId,
            invisibleId: invisibleId, localId: localId,
            bomSentinel: UUID(), bakedHead: UUID(),
            bakedUpper: UUID()
        )
        let texRoot = UUID(), texFace = UUID()
        let texChild = UUID(), texSculpt = UUID()
        let texMesh = UUID(), texProjector = UUID()
        let texMedia = UUID()
        let root = P.Prim(
            localId: 100, defaultTexture: texRoot,
            faceTextures: [1: texFace, 2: nullId,
                           3: blankId, 4: localId],
            sculptAsset: texSculpt, sculptType: 1,
            projectorTexture: texProjector
        )
        let child = P.Prim(
            localId: 101, parentId: 100,
            defaultTexture: texChild,
            sculptAsset: texMesh, sculptType: 5,
            mediaTextureIds: [texMedia, nullId, localId]
        )
        let unrelated = P.Prim(
            localId: 200, defaultTexture: UUID()
        )
        let collected = P.collect(
            selected: child,
            prims: [100: root, 101: child, 200: unrelated],
            sentinels: s
        )
        XCTAssertEqual(collected, [
            texRoot, texFace, texChild,
            texSculpt, texProjector, texMedia,
        ])
        XCTAssertFalse(collected.contains(texMesh))
        XCTAssertFalse(collected.contains(localId))
    }

    func testAvatarAndAttachmentCollection() {
        let nullId = UUID(), blankId = UUID()
        let invisibleId = UUID(), localId = UUID()
        let bomSentinel = UUID()
        let bakedHead = UUID(), bakedUpper = UUID()
        let s = sentinels(
            nullId: nullId, blankId: blankId,
            invisibleId: invisibleId, localId: localId,
            bomSentinel: bomSentinel,
            bakedHead: bakedHead, bakedUpper: bakedUpper
        )
        let texAttach = UUID(), texAttachChild = UUID()
        let avatar = P.Prim(
            localId: 1, isAvatar: true,
            defaultTexture: nullId,
            faceTextures: [8: bakedHead, 9: bakedUpper]
        )
        let attachRoot = P.Prim(
            localId: 20, parentId: 1,
            defaultTexture: texAttach,
            faceTextures: [1: bomSentinel,
                           2: invisibleId]
        )
        let attachChild = P.Prim(
            localId: 21, parentId: 20,
            defaultTexture: texAttachChild
        )
        let worn: [Int64: P.Prim] = [
            1: avatar, 20: attachRoot, 21: attachChild,
        ]
        XCTAssertEqual(
            P.collect(selected: avatar, prims: worn,
                      sentinels: s),
            [bakedHead, bakedUpper,
             texAttach, texAttachChild]
        )
        XCTAssertEqual(
            P.collect(selected: attachChild, prims: worn,
                      sentinels: s),
            [texAttach, bakedHead, texAttachChild]
        )
    }

    func testEmptyAndCycleGuards() {
        let nullId = UUID()
        let s = sentinels(
            nullId: nullId, blankId: UUID(),
            invisibleId: UUID(), localId: UUID(),
            bomSentinel: UUID(), bakedHead: UUID(),
            bakedUpper: UUID()
        )
        let empty = P.Prim(
            localId: 50, defaultTexture: nullId
        )
        XCTAssertTrue(P.collect(
            selected: empty, prims: [50: empty],
            sentinels: s
        ).isEmpty)
        let texRoot = UUID(), texChild = UUID()
        let cycleA = P.Prim(
            localId: 60, parentId: 61,
            defaultTexture: texRoot
        )
        let cycleB = P.Prim(
            localId: 61, parentId: 60,
            defaultTexture: texChild
        )
        XCTAssertEqual(
            P.collect(selected: cycleA,
                      prims: [60: cycleA, 61: cycleB],
                      sentinels: s),
            [texRoot, texChild]
        )
    }

    func testLabelsVerbatim() {
        XCTAssertEqual(P.Label.action, "Texture Refresh")
        XCTAssertEqual(
            P.Label.refreshed(count: 0),
            "No textures to refresh"
        )
        XCTAssertEqual(
            P.Label.refreshed(count: 1),
            "Refreshed 1 texture"
        )
        XCTAssertEqual(
            P.Label.refreshed(count: 3),
            "Refreshed 3 textures"
        )
        XCTAssertEqual(
            P.Label.avatarTitle, "Refresh Textures"
        )
        XCTAssertEqual(
            P.Label.avatarSubtitle,
            "Reload your avatar and "
                + "worn attachment textures"
        )
    }
}

// Session 1864 (Android 933d4696): MeshFetcher null-UUID
// fail-closed, mirrored on MeshLodStore.
final class MeshLodStoreNullId1864Tests: XCTestCase {
    func testMeshLodStoreNullUuidFailsClosed() {
        let store = MeshLodStore()
        let nullId = UUID(
            uuidString:
                "00000000-0000-0000-0000-000000000000"
        )!
        XCTAssertFalse(store.request(id: nullId))
        store.noteDownloaded(id: nullId)
        store.noteDecoded(
            id: nullId,
            lod: "high_lod",
            record: DecodedMeshRecord(
                lod: "high_lod",
                triangleCount: 1,
                vertexCount: 3
            )
        )
        store.noteFailed(
            id: nullId,
            error: NSError(domain: "test", code: 1)
        )
        XCTAssertNil(store.peek(id: nullId))
        XCTAssertNil(
            store.peek(id: nullId, preferredLod: "high_lod")
        )
        XCTAssertNil(store.failure(id: nullId))
        XCTAssertEqual(store.downloadCount, 0)
        XCTAssertEqual(store.decodedCount, 0)
        XCTAssertEqual(store.failedCount, 0)
        // A real id is unaffected.
        let realId = UUID()
        XCTAssertTrue(store.request(id: realId))
        XCTAssertFalse(store.request(id: realId))
        XCTAssertEqual(store.downloadCount, 1)
    }
}

// Mirror cycle 1012 (Android 227e8608): BoM sentinel
// light-projection texture masks like nil.
final class Mirror1012LightImageSentinelTests: XCTestCase {
    func testBomSentinelLightImageTextureMasksLikeNil() {
        let bomUpper = UUID(
            uuidString: "ae2de45c-d252-50b8-5c6e-19f39ce79317"
        )!
        let parsed = LightImageParams.parse(
            data: LightImageParams(
                texture: bomUpper, fov: 1, focus: 0, ambiance: 0
            ).encode()
        )!
        XCTAssertNil(parsed.texture)
        XCTAssertFalse(parsed.isSpotlight)
        XCTAssertFalse(
            LightImageParams(
                texture: bomUpper, fov: 1, focus: 0, ambiance: 0
            ).isSpotlight
        )
        let invisible = UUID(
            uuidString: "38b86f85-2575-52a9-a531-23108d8da837"
        )!
        let kept = LightImageParams.parse(
            data: LightImageParams(
                texture: invisible, fov: 1, focus: 0, ambiance: 0
            ).encode()
        )!
        XCTAssertEqual(kept.texture, invisible)
        XCTAssertTrue(kept.isSpotlight)
    }
}

#if !canImport(LinkpointCore) && (canImport(UIKit) || canImport(AppKit)) && canImport(MetalKit)
    final class MetalWorldViewportHostTests: XCTestCase {
        @MainActor
        func testMetalWorldViewportRepresentableWiresAndClearsAllCallbacksOnDismantle() {
            let engine = BaseWorldRenderEngine()
            let focusController = WorldInputFocusController(input: WorldInputController())
            let representable = MetalWorldViewportRepresentable(
                engine: engine,
                focusController: focusController,
                onPickResult: { _ in },
                onActivateHudPrim: { _ in },
                onGizmoTransformChanged: { _, _, _ in },
                onGizmoAlignHandleTapped: { _ in },
                onTerrainTap: { _ in false },
                onSurfaceDoubleTap: { _, _ in false }
            )

            let container = representable.makeContainerView()
            let surface = container.surfaceView

            XCTAssertTrue(container.mtkView.superview === container)
            XCTAssertTrue(container.hudOverlayView.superview === container)
            XCTAssertTrue(surface.superview === container)
            #if canImport(UIKit)
                XCTAssertFalse(container.mtkView.isUserInteractionEnabled)
                XCTAssertFalse(container.hudOverlayView.isUserInteractionEnabled)
                #if os(iOS)
                    XCTAssertTrue(container.filamentLayerView.superview === container)
                    XCTAssertFalse(container.filamentLayerView.isUserInteractionEnabled)
                #endif
            #elseif canImport(AppKit)
                XCTAssertTrue(container.wantsLayer)
                XCTAssertTrue(container.hudOverlayView.wantsLayer)
                #if os(macOS)
                    XCTAssertTrue(container.filamentLayerView.superview === container)
                #endif
            #endif

            XCTAssertNotNil(engine.onVirtualNodesInvalidatedWithReason)
            XCTAssertNotNil(surface.onViewportTouchDown)
            XCTAssertNotNil(surface.onViewportFocusChanged)
            XCTAssertNotNil(surface.onWindowFocusStateChanged)
            XCTAssertNotNil(surface.onWorldDragBegan)
            XCTAssertNotNil(surface.onWorldDragMoved)
            XCTAssertNotNil(surface.onWorldDragEnded)
            XCTAssertNotNil(surface.onWorldDragDelta)
            XCTAssertNotNil(surface.onPinchScale)
            XCTAssertNotNil(surface.onSurfaceTap)
            XCTAssertNotNil(surface.onSurfaceDoubleTap)
            XCTAssertNotNil(surface.virtualNodesProvider)
            XCTAssertNotNil(surface.virtualNodeClickHandler)
            #if canImport(AppKit)
                XCTAssertNotNil(surface.onCameraOrbitDelta)
                XCTAssertNotNil(surface.onCameraPanDelta)
                XCTAssertNotNil(surface.onSecondaryClick)
            #endif

            #if canImport(UIKit)
                MetalWorldViewportRepresentable.dismantleUIView(container, coordinator: ())
            #elseif canImport(AppKit)
                MetalWorldViewportRepresentable.dismantleNSView(container, coordinator: ())
            #endif

            XCTAssertNil(container.hudOverlayRenderer)
            XCTAssertNil(surface.onViewportTouchDown)
            XCTAssertNil(surface.onViewportFocusChanged)
            XCTAssertNil(surface.onWindowFocusStateChanged)
            XCTAssertNil(surface.onWorldDragBegan)
            XCTAssertNil(surface.onWorldDragMoved)
            XCTAssertNil(surface.onWorldDragEnded)
            XCTAssertNil(surface.onWorldDragDelta)
            XCTAssertNil(surface.onPinchScale)
            XCTAssertNil(surface.onSurfaceTap)
            XCTAssertNil(surface.onSurfaceDoubleTap)
            XCTAssertNil(surface.virtualNodesProvider)
            XCTAssertNil(surface.virtualNodeClickHandler)
            #if canImport(AppKit)
                XCTAssertNil(surface.onCameraOrbitDelta)
                XCTAssertNil(surface.onCameraPanDelta)
                XCTAssertNil(surface.onSecondaryClick)
            #endif
        }
    }
#endif
