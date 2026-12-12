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
            sculptInput, settings: parsed, mesh: unitBox.triangulated(), eep: .defaultWater)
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
                )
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

    func testDynamicCubemapPackingMipChainAndReflectionsManager() {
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
        for level in 0..<cubemap.levels {
            let s = cubemap.levelSize(level)
            let faceWords = s * s
            let offsets = cubemap.faceWordOffsets(level: level)
            XCTAssertEqual(offsets, (0..<DynamicCubemap.faceCount).map { $0 * faceWords })
            XCTAssertEqual(cubemap.faceBytes(level), 4 * faceWords)

            let levelWords = cubemap.levelBuffer(level: level)
            XCTAssertEqual(levelWords.count, DynamicCubemap.faceCount * faceWords)
            for face in 0..<DynamicCubemap.faceCount {
                let start = offsets[face]
                let slice = Array(levelWords[start..<(start + faceWords)])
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
        XCTAssertTrue(destroyedSkyboxes.contains(ObjectIdentifier(initialFlat)))
        let firstTex = try! XCTUnwrap(manager.reflections)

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

        // Flag-off uninstall restores a flat skybox and clears reflections/fingerprint.
        let flat = manager.uninstall(flatSky: [0.2, 0.3, 0.5], engine: engine)
        XCTAssertNotNil(flat)
        XCTAssertFalse(manager.installed)
        XCTAssertNil(manager.lastFingerprint)

        manager.forget()
        XCTAssertNil(manager.skybox)
        XCTAssertEqual(manager.rebuilds, 0)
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

        let highBlock = encoded.subdata(in: placeholderHeader.count..<encoded.count)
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
}
