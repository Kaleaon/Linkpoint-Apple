// Linkpoint for iOS — Unit tests for native Metal visual parity features:
// 1. Shared sampleable refraction depth buffer (mono + stereo lifecycle & teardown)
// 2. Water shoreline defaults & 4-cascade CSM shadow material switch state
// 3. HDR HALF4 particle encoding, scene irradiance, glow boost, velocity alignment, soft depth gate
// 4. Procedural foliage (21 tree species + 6 grass species, LOD caps, terrain conformance, instancing)
// 5. Legacy prim surface parity (planar UV projection, shininess->roughness, 17 bump presets, LRU cache, PBR precedence)

import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class DepthFakeHandle: NSObject {
    let label: String
    init(_ label: String) { self.label = label }
}

final class MetalParityFeaturesTests: XCTestCase {
    // MARK: - 1. Shared Sampleable Refraction Depth Buffer

    func testRefractionPassExposesDepthTextureAndClearsOnDestroy() {
        var postProcessingValues: [Bool] = []
        var destroyedTargets: [AnyObject] = []
        var targetSerial = 0

        let engine = RefractionPassEngine(
            createView: { _, _ in DepthFakeHandle("view") },
            setLayerEnabled: { _, _, _ in },
            setPostProcessingEnabled: { _, enabled in postProcessingValues.append(enabled) },
            createTarget: { _, _, _ in
                XCTFail("Expected createTargetWithDepth to be preferred when provided")
                return nil
            },
            createTargetWithDepth: { _, w, h in
                targetSerial += 1
                return (
                    DepthFakeHandle("rt_\(targetSerial)_\(w)x\(h)"),
                    DepthFakeHandle("color_\(targetSerial)"),
                    DepthFakeHandle("depth_\(targetSerial)")
                )
            },
            renderView: { _ in },
            detachRenderTarget: { _, _ in },
            destroyTarget: { target in destroyedTargets.append(target) },
            destroyView: { _ in }
        )

        let pass = RefractionPass(
            engine: engine,
            scene: DepthFakeHandle("scene"),
            camera: DepthFakeHandle("camera")
        )
        XCTAssertEqual(postProcessingValues, [false])
        XCTAssertNil(pass.texture)
        XCTAssertNil(pass.depthTexture)

        pass.resize(viewportWidth: 1000, viewportHeight: 800)
        XCTAssertNotNil(pass.texture)
        XCTAssertNotNil(pass.depthTexture)
        XCTAssertEqual((pass.depthTexture as? DepthFakeHandle)?.label, "depth_1")

        pass.resize(viewportWidth: 1200, viewportHeight: 900)
        XCTAssertEqual(destroyedTargets.count, 1)
        XCTAssertEqual((pass.depthTexture as? DepthFakeHandle)?.label, "depth_2")

        pass.destroy()
        XCTAssertNil(pass.texture)
        XCTAssertNil(pass.depthTexture)
        XCTAssertEqual(destroyedTargets.count, 2)
    }

    func testStereoRefractionPassesExposePerEyeDepthAndUnbindOnLeaveStereo() {
        var targetSerial = 0
        let engine = RefractionPassEngine(
            createView: { _, _ in DepthFakeHandle("view") },
            setLayerEnabled: { _, _, _ in },
            setPostProcessingEnabled: { _, _ in },
            createTarget: { _, _, _ in nil },
            createTargetWithDepth: { _, _, _ in
                targetSerial += 1
                return (
                    DepthFakeHandle("rt_\(targetSerial)"),
                    DepthFakeHandle("color_\(targetSerial)"),
                    DepthFakeHandle("depth_\(targetSerial)")
                )
            },
            renderView: { _ in },
            detachRenderTarget: { _, _ in },
            destroyTarget: { _ in },
            destroyView: { _ in }
        )

        let passes = StereoRefractionPasses(
            engine: engine,
            scene: DepthFakeHandle("scene"),
            camera: DepthFakeHandle("camera")
        )
        passes.resize(viewportWidth: 1024, viewportHeight: 1024)
        XCTAssertNotNil(passes.monoDepthTexture)
        XCTAssertNotNil(passes.depthTexture(for: .left))
        XCTAssertNotNil(passes.depthTexture(for: .right))
        XCTAssertFalse(passes.depthTexture(for: .left) === passes.depthTexture(for: .right))

        var boundPairs: [(String?, String?)] = []
        passes.renderEye(.left) { color, depth in
            boundPairs.append(((color as? DepthFakeHandle)?.label, (depth as? DepthFakeHandle)?.label))
        }
        passes.leaveStereo { color, depth in
            boundPairs.append(((color as? DepthFakeHandle)?.label, (depth as? DepthFakeHandle)?.label))
        }
        XCTAssertEqual(boundPairs.count, 2)
        XCTAssertEqual(boundPairs[0].0, (passes.texture(for: .left) as? DepthFakeHandle)?.label)
        XCTAssertEqual(boundPairs[0].1, (passes.depthTexture(for: .left) as? DepthFakeHandle)?.label)
        XCTAssertEqual(boundPairs[1].0, (passes.monoTexture as? DepthFakeHandle)?.label)
        XCTAssertEqual(boundPairs[1].1, (passes.monoDepthTexture as? DepthFakeHandle)?.label)
        passes.destroy()
        XCTAssertNil(passes.monoDepthTexture)
    }

    // MARK: - 2. Water Shoreline Defaults & Shadow Switch State

    func testWaterShorelineDefaultsAndShadowSwitchState() {
        XCTAssertGreaterThan(WaterShorelineDefaults.shoreFadeDepthMeters, 0)
        XCTAssertGreaterThan(WaterShorelineDefaults.shoreFoamDepthMeters, 0)
        XCTAssertGreaterThan(WaterShorelineDefaults.shoreFoamStrength, 0)

        var state = WaterShadowSwitchState()
        XCTAssertTrue(state.update(underwater: false, receiveShadows: true))
        XCTAssertFalse(state.update(underwater: false, receiveShadows: true))
        XCTAssertTrue(state.update(underwater: false, receiveShadows: false))
        XCTAssertTrue(state.update(underwater: true, receiveShadows: false))
        XCTAssertFalse(state.update(underwater: true, receiveShadows: false))
        XCTAssertTrue(MaterialBundlePolicy.catalog.contains("water_lit"))
        XCTAssertTrue(StagedMaterialCatalog.isCore("water_lit"))
    }

    // MARK: - 3. HDR HALF4 Particles, Lighting, Velocity Alignment, Soft Depth Gate

    func testFloat16HalfEncodingRoundTripAndNonFiniteClamping() {
        let samples: [Float] = [0.0, 0.25, 0.5, 1.0, 1.5, 3.5, 16.0, -2.5]
        for value in samples {
            let bits = ParticleHdrEncoder.floatToHalfBits(value)
            let decoded = ParticleHdrEncoder.halfBitsToFloat(bits)
            XCTAssertEqual(decoded, value, accuracy: 1e-2, "Half round-trip failed for \(value)")
        }
        XCTAssertEqual(ParticleHdrEncoder.floatToHalfBits(.nan), 0)
        XCTAssertEqual(ParticleHdrEncoder.halfBitsToFloat(ParticleHdrEncoder.floatToHalfBits(.infinity)), 65504.0)
        XCTAssertEqual(ParticleHdrEncoder.halfBitsToFloat(ParticleHdrEncoder.floatToHalfBits(-.infinity)), -65504.0)
    }

    func testParticleHdrIrradianceAndGlowBoost() {
        let dayIrr = ParticleHdrEncoder.computeSceneIrradiance(
            ambient: SIMD3<Float>(0.35, 0.38, 0.44),
            lightColor: SIMD3<Float>(1.0, 0.95, 0.9)
        )
        let nightIrr = ParticleHdrEncoder.computeSceneIrradiance(
            ambient: .zero,
            lightColor: .zero
        )
        XCTAssertEqual(nightIrr.x, ParticleHdrEncoder.minNonEmissiveIrradiance, accuracy: 1e-5)
        XCTAssertGreaterThan(dayIrr.x, nightIrr.x)

        let nonEmissiveDay = ParticleHdrEncoder.computeHdrChannel(
            srgb: 1.0,
            emissive: false,
            irradiance: dayIrr.x,
            glow: 0.0
        )
        let nonEmissiveNight = ParticleHdrEncoder.computeHdrChannel(
            srgb: 1.0,
            emissive: false,
            irradiance: nightIrr.x,
            glow: 0.0
        )
        XCTAssertGreaterThan(nonEmissiveDay, nonEmissiveNight)

        let emissiveGlow = ParticleHdrEncoder.computeHdrChannel(
            srgb: 1.0,
            emissive: true,
            irradiance: nightIrr.x,
            glow: 1.0
        )
        XCTAssertEqual(emissiveGlow, 1.0 + ParticleHdrEncoder.particleGlowBloomGain, accuracy: 1e-4)
        XCTAssertGreaterThan(emissiveGlow, 1.0)
    }

    func testParticleVelocityAlignmentAndStride28() {
        let right = SIMD3<Float>(1, 0, 0)
        let up = SIMD3<Float>(0, 0, 1)
        let aligned = ParticleHdrEncoder.resolveBillboardBasis(
            followVelocity: true,
            velocity: SIMD3<Float>(4, 0, 0),
            right: right,
            up: up
        )
        XCTAssertEqual(simd_dot(aligned.right, aligned.up), 0, accuracy: 1e-5)
        XCTAssertEqual(simd_length(aligned.right), 1, accuracy: 1e-5)
        XCTAssertEqual(simd_length(aligned.up), 1, accuracy: 1e-5)
        XCTAssertEqual(aligned.up.x, 1, accuracy: 1e-5)

        let zeroVel = ParticleHdrEncoder.resolveBillboardBasis(
            followVelocity: true,
            velocity: .zero,
            right: right,
            up: up
        )
        XCTAssertEqual(zeroVel.right, right)
        XCTAssertEqual(zeroVel.up, up)

        XCTAssertEqual(WorldParticleDrawBatch.vertexStrideBytes, 28)
        XCTAssertTrue(ParticleHdrEncoder.shouldEnableSoftDepthFade(
            lowPowerMode: false,
            thermalState: .nominal,
            hasSceneDepthTexture: true
        ))
        XCTAssertFalse(ParticleHdrEncoder.shouldEnableSoftDepthFade(
            lowPowerMode: true,
            thermalState: .nominal,
            hasSceneDepthTexture: true
        ))
        XCTAssertFalse(ParticleHdrEncoder.shouldEnableSoftDepthFade(
            lowPowerMode: false,
            thermalState: .serious,
            hasSceneDepthTexture: true
        ))
        XCTAssertFalse(ParticleHdrEncoder.shouldEnableSoftDepthFade(
            lowPowerMode: false,
            thermalState: .nominal,
            hasSceneDepthTexture: false
        ))
    }

    // MARK: - 4. Procedural Foliage Generator

    func testFoliageMeshGeneratorCoversAll21TreeAnd6GrassSpeciesWithinLodCaps() {
        for species in 0 ..< FoliageMeshGenerator.treeSpeciesCount {
            for tier in [FoliageDetailTier.high, .medium, .low] {
                let submeshes = FoliageMeshGenerator.buildTreeSubmeshes(species: species, detail: tier)
                XCTAssertEqual(submeshes.count, 2, "Tree species \(species) must emit trunk + canopy submeshes")
                let totalTris = submeshes.reduce(0) { $0 + ($1.indices.count / 3) }
                XCTAssertGreaterThan(totalTris, 0)
                XCTAssertLessThanOrEqual(totalTris, tier.maxTreeTriangles)
            }
        }

        for species in 0 ..< FoliageMeshGenerator.grassSpeciesCount {
            for tier in [FoliageDetailTier.high, .medium, .low] {
                let submeshes = FoliageMeshGenerator.buildGrassSubmeshes(species: species, detail: tier)
                XCTAssertEqual(submeshes.count, 1)
                let totalTris = submeshes[0].indices.count / 3
                XCTAssertGreaterThan(totalTris, 0)
                XCTAssertLessThanOrEqual(totalTris, tier.maxGrassTriangles)
            }
        }

        let treePrim = WorldRenderPrim(localId: 100, pcode: PCode.tree.rawValue, treeSpecies: 5)
        let newTreePrim = WorldRenderPrim(localId: 101, pcode: PCode.newTree.rawValue, treeSpecies: 12)
        let grassPrim = WorldRenderPrim(localId: 102, pcode: PCode.grass.rawValue, treeSpecies: 2)
        let regularPrim = WorldRenderPrim(localId: 103, pcode: PCode.prim.rawValue)
        XCTAssertTrue(treePrim.isFoliage)
        XCTAssertTrue(newTreePrim.isFoliage)
        XCTAssertTrue(grassPrim.isFoliage)
        XCTAssertFalse(regularPrim.isFoliage)
    }

    func testFoliageGrassTerrainConformance() {
        let base = FoliageMeshGenerator.buildGrassSubmeshes(species: 0, detail: .low)
        let conformed = FoliageMeshGenerator.conformGrassToTerrain(
            submeshes: base,
            worldCenter: SIMD3<Float>(10, 20, 5),
            scale: SIMD3<Float>(2, 2, 1),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            terrainHeightAt: { _, _ in 8.0 }
        )
        XCTAssertEqual(conformed.count, 1)
        let deltaZ = conformed[0].vertices[0].position.z - base[0].vertices[0].position.z
        XCTAssertEqual(deltaZ, 3.0, accuracy: 1e-4)
    }

    // MARK: - 5. Legacy Prim Surface Parity (Planar UV, Shininess, Bump, Cache, PBR Precedence)

    func testPlanarUvProjectionAndCacheKeyDifferentiation() {
        let planarFace = WorldPrimFaceAppearance(
            faceIndex: 0,
            repeatU: 2.0,
            repeatV: 2.0,
            texGen: PlanarUvProjector.texGenPlanar
        )
        let defaultFace = WorldPrimFaceAppearance(
            faceIndex: 0,
            repeatU: 2.0,
            repeatV: 2.0,
            texGen: PlanarUvProjector.texGenDefault
        )
        let primPlanarSmall = WorldRenderPrim(
            localId: 1,
            scale: SIMD3<Float>(2, 2, 2),
            faceAppearances: [0: planarFace]
        )
        let primPlanarLarge = WorldRenderPrim(
            localId: 2,
            scale: SIMD3<Float>(6, 2, 2),
            faceAppearances: [0: planarFace]
        )
        let primDefault = WorldRenderPrim(
            localId: 3,
            scale: SIMD3<Float>(2, 2, 2),
            faceAppearances: [0: defaultFace]
        )

        XCTAssertNil(PlanarUvProjector.cacheKey(for: primDefault))
        let keySmall = PlanarUvProjector.cacheKey(for: primPlanarSmall)
        let keyLarge = PlanarUvProjector.cacheKey(for: primPlanarLarge)
        XCTAssertNotNil(keySmall)
        XCTAssertNotEqual(keySmall, keyLarge)
        XCTAssertNotEqual(PrimGeometryCacheKey(prim: primPlanarSmall), PrimGeometryCacheKey(prim: primPlanarLarge))

        let v0 = WorldLitVertex(position: SIMD3<Float>(-0.5, 0, 0), normal: SIMD3<Float>(0, 0, 1), uv: SIMD2<Float>(0, 0))
        let v1 = WorldLitVertex(position: SIMD3<Float>(0.5, 0, 0), normal: SIMD3<Float>(0, 0, 1), uv: SIMD2<Float>(1, 0))
        let sub = WorldBuiltSubmesh(faceIndex: 0, vertices: [v0, v1], indices: [0, 1, 0])
        let projectedSmall = PlanarUvProjector.projectSubmesh(sub, scale: SIMD3<Float>(2, 2, 2))
        let projectedLarge = PlanarUvProjector.projectSubmesh(sub, scale: SIMD3<Float>(6, 2, 2))
        let spanSmall = abs(projectedSmall.vertices[1].uv.x - projectedSmall.vertices[0].uv.x)
        let spanLarge = abs(projectedLarge.vertices[1].uv.x - projectedLarge.vertices[0].uv.x)
        XCTAssertEqual(spanLarge / spanSmall, 3.0, accuracy: 1e-4)
    }

    func testLegacyShininessRoughnessAndGltfPbrPrecedence() {
        XCTAssertEqual(LegacySurfaceMaterial.roughnessForShininess(0), 0.85, accuracy: 1e-5)
        XCTAssertEqual(LegacySurfaceMaterial.roughnessForShininess(1), 0.55, accuracy: 1e-5)
        XCTAssertEqual(LegacySurfaceMaterial.roughnessForShininess(2), 0.32, accuracy: 1e-5)
        XCTAssertEqual(LegacySurfaceMaterial.roughnessForShininess(3), 0.15, accuracy: 1e-5)

        let legacyHigh = WorldPbrAppearanceResolver.resolve(
            faceIndex: 0,
            diffuseTextureId: nil,
            color: SIMD4<Float>(1, 1, 1, 1),
            bump: LegacySurfaceMaterial.bumpBricks,
            shiny: LegacySurfaceMaterial.shininessHigh,
            texGen: PlanarUvProjector.texGenPlanar
        )
        XCTAssertEqual(legacyHigh.roughnessFactor, 0.15, accuracy: 1e-5)
        XCTAssertEqual(legacyHigh.metallicFactor, 0.0, accuracy: 1e-5)
        XCTAssertEqual(legacyHigh.bump, LegacySurfaceMaterial.bumpBricks)
        XCTAssertEqual(legacyHigh.shiny, LegacySurfaceMaterial.shininessHigh)
        XCTAssertEqual(legacyHigh.texGen, PlanarUvProjector.texGenPlanar)

        let pbrId = UUID()
        let pbrMat = WorldPbrMaterialInput(
            materialId: pbrId,
            roughnessFactor: 0.72,
            metallicFactor: 0.9
        )
        let withPbr = WorldPbrAppearanceResolver.resolve(
            faceIndex: 0,
            diffuseTextureId: nil,
            color: SIMD4<Float>(1, 1, 1, 1),
            bump: LegacySurfaceMaterial.bumpBricks,
            shiny: LegacySurfaceMaterial.shininessHigh,
            pbrMaterialId: pbrId,
            pbrMaterial: pbrMat
        )
        XCTAssertEqual(withPbr.roughnessFactor, 0.72, accuracy: 1e-5)
        XCTAssertEqual(withPbr.metallicFactor, 0.9, accuracy: 1e-5)
    }

    func testLegacyBumpPresetsLuminanceAndLruEviction() {
        for preset in LegacySurfaceMaterial.bumpWoodgrain ... LegacySurfaceMaterial.bumpWeave {
            let img = LegacySurfaceMaterial.generateProceduralBumpNormalMap(preset: preset, size: 32)
            XCTAssertNotNil(img, "Preset \(preset) must produce a normal map")
            XCTAssertEqual(img?.width, 32)
            XCTAssertEqual(img?.height, 32)
            XCTAssertEqual(img?.rgbaBytes.count, 32 * 32 * 4)
        }
        XCTAssertNil(LegacySurfaceMaterial.generateProceduralBumpNormalMap(preset: LegacySurfaceMaterial.bumpNone))

        var rgba = Data(count: 16 * 16 * 4)
        for y in 0 ..< 16 {
            for x in 0 ..< 16 {
                let v: UInt8 = (x < 8) ? 30 : 220
                let idx = (y * 16 + x) * 4
                rgba[idx] = v
                rgba[idx + 1] = v
                rgba[idx + 2] = v
                rgba[idx + 3] = 255
            }
        }
        let bright = LegacySurfaceMaterial.generateLuminanceBumpNormalMap(
            rgbaBytes: rgba,
            width: 16,
            height: 16,
            invert: false
        )
        let dark = LegacySurfaceMaterial.generateLuminanceBumpNormalMap(
            rgbaBytes: rgba,
            width: 16,
            height: 16,
            invert: true
        )
        XCTAssertNotNil(bright)
        XCTAssertNotNil(dark)
        XCTAssertNotEqual(bright?.rgbaBytes, dark?.rgbaBytes)

        var destroyed: [String] = []
        let cache = LegacyBumpCacheCore<String>(maxLuminanceEntries: 2) { destroyed.append($0) }
        let id1 = UUID()
        let id2 = UUID()
        let id3 = UUID()
        _ = cache.proceduralTexture(for: LegacySurfaceMaterial.bumpBricks) { _ in "proc_bricks" }
        _ = cache.luminanceTexture(textureId: id1, invert: false, sourceWidth: 16, sourceHeight: 16, sourceRgba: rgba) { _ in "lum_1" }
        _ = cache.luminanceTexture(textureId: id2, invert: false, sourceWidth: 16, sourceHeight: 16, sourceRgba: rgba) { _ in "lum_2" }
        _ = cache.luminanceTexture(textureId: id3, invert: false, sourceWidth: 16, sourceHeight: 16, sourceRgba: rgba) { _ in "lum_3" }
        XCTAssertEqual(destroyed, ["lum_1"])
        XCTAssertEqual(cache.proceduralCount, 1)
        XCTAssertEqual(cache.luminanceCount, 2)
        cache.destroyAll()
        XCTAssertEqual(cache.proceduralCount, 0)
        XCTAssertEqual(cache.luminanceCount, 0)
        XCTAssertEqual(destroyed.count, 4)
    }
}
