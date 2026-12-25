// Linkpoint for iOS — Unit tests for Filament PBR prim/avatar appearance resolution,
// 4-layer splatted terrain composition & resampling, and CPU billboard particle simulation
// with thermal / Low Power Mode throttling.

import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class FilamentPbrTerrainParticlesTests: XCTestCase {
    // MARK: - PBR Appearance & KHR_texture_transform

    func testKhrTextureTransformIdentityAndApply() {
        let identity = WorldPbrTextureTransform.identity
        XCTAssertEqual(identity.khrXform, SIMD4<Float>(0, 0, 1, 1))
        XCTAssertEqual(identity.apply(to: SIMD2<Float>(0.25, 0.75)), SIMD2<Float>(0.25, 0.75))

        let quarterTurn = WorldPbrTextureTransform(
            offsetU: 0.5,
            offsetV: 0.25,
            scaleU: 2.0,
            scaleV: 3.0,
            rotation: Float.pi * 0.5
        )
        XCTAssertEqual(quarterTurn.khrXform, SIMD4<Float>(0.5, 0.25, 2.0, 3.0))
        let uv = quarterTurn.apply(to: SIMD2<Float>(1.0, 0.0))
        // scaled = (2, 0), rotated +90 deg = (0, 2), offset (+0.5, +0.25) = (0.5, 2.25)
        XCTAssertEqual(uv.x, 0.5, accuracy: 1e-5)
        XCTAssertEqual(uv.y, 2.25, accuracy: 1e-5)

        // Non-finite inputs sanitize to identity defaults.
        let sanitized = WorldPbrTextureTransform(
            offsetU: .nan,
            offsetV: .infinity,
            scaleU: -.infinity,
            scaleV: .nan,
            rotation: .nan
        )
        XCTAssertEqual(sanitized, .identity)
    }

    func testPbrAppearanceResolverLegacyDefaultsAndAlphaInference() {
        let texId = UUID()
        let opaqueFace = WorldPbrAppearanceResolver.resolve(
            faceIndex: 0,
            diffuseTextureId: texId,
            color: SIMD4<Float>(0.8, 0.6, 0.4, 1.0),
            glow: 0.35
        )
        XCTAssertEqual(opaqueFace.textureId, texId)
        XCTAssertNil(opaqueFace.normalTextureId)
        XCTAssertNil(opaqueFace.metallicRoughnessTextureId)
        XCTAssertNil(opaqueFace.emissiveTextureId)
        XCTAssertEqual(opaqueFace.roughnessFactor, Float(GltfPbrShadowPolicy.defaultRoughness), accuracy: 1e-5)
        XCTAssertEqual(opaqueFace.metallicFactor, Float(GltfPbrShadowPolicy.defaultMetallic), accuracy: 1e-5)
        XCTAssertEqual(opaqueFace.glow, 0.35, accuracy: 1e-5)
        XCTAssertEqual(opaqueFace.alphaMode, .opaque)
        XCTAssertEqual(opaqueFace.alphaCutoff, 0.5, accuracy: 1e-5)
        XCTAssertFalse(opaqueFace.doubleSided)

        let translucentFace = WorldPbrAppearanceResolver.resolve(
            faceIndex: 1,
            diffuseTextureId: nil,
            color: SIMD4<Float>(1, 1, 1, 0.5),
            glow: 5.0
        )
        XCTAssertEqual(translucentFace.alphaMode, .blend)
        XCTAssertEqual(translucentFace.glow, 1.0, accuracy: 1e-5)
    }

    func testPbrAppearanceResolverFullGltfMaterialAndClamping() {
        let matId = UUID()
        let baseId = UUID()
        let normId = UUID()
        let mrId = UUID()
        let emId = UUID()
        let baseXform = WorldPbrTextureTransform(offsetU: 0.1, offsetV: 0.2, scaleU: 2, scaleV: 2, rotation: 0.25)
        let normXform = WorldPbrTextureTransform(offsetU: 0.0, offsetV: 0.5, scaleU: 4, scaleV: 4, rotation: 0.0)
        let mrXform = WorldPbrTextureTransform(offsetU: 0.3, offsetV: 0.1, scaleU: 1.5, scaleV: 1.5, rotation: -0.5)
        let emXform = WorldPbrTextureTransform(offsetU: 0.2, offsetV: 0.2, scaleU: 0.5, scaleV: 0.5, rotation: 0.1)

        let pbr = WorldPbrMaterialInput(
            materialId: matId,
            baseColorTextureId: baseId,
            normalTextureId: normId,
            metallicRoughnessTextureId: mrId,
            emissiveTextureId: emId,
            baseColorFactor: SIMD4<Float>(0.5, 0.8, 1.0, 0.9),
            roughnessFactor: 0.01, // Below GltfPbrShadowPolicy.minRoughness -> clamped
            metallicFactor: 1.5, // Above 1.0 -> clamped to 1.0
            emissiveFactor: SIMD3<Float>(-0.2, 0.75, 2.0),
            alphaMode: .mask,
            alphaCutoff: 0.42,
            doubleSided: true,
            baseColorTransform: baseXform,
            normalTransform: normXform,
            metallicRoughnessTransform: mrXform,
            emissiveTransform: emXform
        )

        let resolved = WorldPbrAppearanceResolver.resolve(
            faceIndex: 2,
            diffuseTextureId: UUID(),
            color: SIMD4<Float>(1.0, 0.5, 0.5, 1.0),
            glow: 0.15,
            pbrMaterialId: matId,
            pbrMaterial: pbr
        )

        XCTAssertEqual(resolved.pbrMaterialId, matId)
        XCTAssertEqual(resolved.textureId, baseId)
        XCTAssertEqual(resolved.normalTextureId, normId)
        XCTAssertEqual(resolved.metallicRoughnessTextureId, mrId)
        XCTAssertEqual(resolved.emissiveTextureId, emId)
        XCTAssertEqual(resolved.color.x, 0.5, accuracy: 1e-5)
        XCTAssertEqual(resolved.color.y, 0.4, accuracy: 1e-5)
        XCTAssertEqual(resolved.color.z, 0.5, accuracy: 1e-5)
        XCTAssertEqual(resolved.color.w, 0.9, accuracy: 1e-5)
        XCTAssertGreaterThanOrEqual(resolved.roughnessFactor, Float(GltfPbrShadowPolicy.minRoughness))
        XCTAssertEqual(resolved.metallicFactor, 1.0, accuracy: 1e-5)
        XCTAssertEqual(resolved.emissiveFactor, SIMD3<Float>(0, 0.75, 2.0))
        XCTAssertEqual(resolved.alphaMode, .mask)
        XCTAssertEqual(resolved.alphaCutoff, 0.42, accuracy: 1e-5)
        XCTAssertTrue(resolved.doubleSided)
        XCTAssertEqual(resolved.baseColorTransform, baseXform)
        XCTAssertEqual(resolved.normalTransform, normXform)
        XCTAssertEqual(resolved.metallicRoughnessTransform, mrXform)
        XCTAssertEqual(resolved.emissiveTransform, emXform)

        XCTAssertEqual(WorldPbrAppearanceResolver.parseAlphaMode("MASK"), .mask)
        XCTAssertEqual(WorldPbrAppearanceResolver.parseAlphaMode("blend"), .blend)
        XCTAssertEqual(WorldPbrAppearanceResolver.parseAlphaMode("OPAQUE"), .opaque)
        XCTAssertEqual(WorldPbrAppearanceResolver.parseAlphaMode(nil), .opaque)
    }

    // MARK: - 4-Layer Terrain Composition & Resampling

    func testTerrainCompositionDeterminismAndHeightOrdering() {
        let size = 16
        var heights = [Float](repeating: 0, count: size * size)
        for y in 0 ..< size {
            for x in 0 ..< size {
                // Ramp height smoothly from 0 m at y = 0 to 60 m at y = size - 1.
                heights[y * size + x] = Float(y) / Float(size - 1) * 60.0
            }
        }
        let metadata = WorldTerrainMetadata(
            startHeights: [10, 10, 10, 10],
            heightRanges: [20, 20, 20, 20],
            originX: 256_000,
            originY: 256_000,
            tileScale: 16.0
        )

        let first = WorldTerrainCompositionBuilder.compose(heights: heights, size: size, metadata: metadata)
        let second = WorldTerrainCompositionBuilder.compose(heights: heights, size: size, metadata: metadata)
        XCTAssertEqual(first.count, size * size)
        XCTAssertEqual(first, second, "Terrain composition must be deterministic")

        for v in first {
            XCTAssertGreaterThanOrEqual(v, 0.0)
            XCTAssertLessThanOrEqual(v, 3.0)
        }

        // Lowest row should average much lower than highest row.
        let lowAvg = first.prefix(size).reduce(0, +) / Float(size)
        let highAvg = first.suffix(size).reduce(0, +) / Float(size)
        XCTAssertLessThan(lowAvg, highAvg)
        XCTAssertGreaterThan(highAvg, 2.5)

        let rgba = WorldTerrainCompositionBuilder.toRGBA8Bytes(values: first)
        XCTAssertEqual(rgba.count, size * size * 4)
        for idx in 0 ..< (size * size) {
            let base = idx * 4
            XCTAssertEqual(rgba[base], rgba[base + 1])
            XCTAssertEqual(rgba[base], rgba[base + 2])
            XCTAssertEqual(rgba[base + 3], 255)
        }
    }

    func testTerrainResampleRGBA8IdentityAndDownsample() {
        // 2x2 solid red texture -> 4x4 should stay solid red.
        let src = Data([
            200, 40, 20, 255, 200, 40, 20, 255,
            200, 40, 20, 255, 200, 40, 20, 255,
        ])
        let same = WorldTerrainCompositionBuilder.resampleRGBA8(
            source: src,
            srcWidth: 2,
            srcHeight: 2,
            dstWidth: 2,
            dstHeight: 2
        )
        XCTAssertEqual(same, src)

        let upsampled = WorldTerrainCompositionBuilder.resampleRGBA8(
            source: src,
            srcWidth: 2,
            srcHeight: 2,
            dstWidth: 4,
            dstHeight: 4
        )
        XCTAssertEqual(upsampled.count, 4 * 4 * 4)
        for p in 0 ..< 16 {
            XCTAssertEqual(upsampled[p * 4], 200)
            XCTAssertEqual(upsampled[p * 4 + 1], 40)
            XCTAssertEqual(upsampled[p * 4 + 2], 20)
            XCTAssertEqual(upsampled[p * 4 + 3], 255)
        }
    }

    // MARK: - Thermal / Low Power Mode Throttling

    func testParticleAndTerrainThrottleBudgets() {
        let nominal = WorldParticleThrottlePolicy.budget(
            lowPowerMode: false,
            thermalState: .nominal,
            scenePhase: .active
        )
        XCTAssertTrue(nominal.allowParticles)
        XCTAssertEqual(nominal.maxGlobalParticles, WorldParticleThrottlePolicy.nominalGlobalParticles)
        XCTAssertEqual(nominal.terrainArrayDimension, WorldParticleThrottlePolicy.nominalTerrainArrayDimension)

        let lpm = WorldParticleThrottlePolicy.budget(
            lowPowerMode: true,
            thermalState: .nominal,
            scenePhase: .active
        )
        XCTAssertTrue(lpm.allowParticles)
        XCTAssertEqual(lpm.maxGlobalParticles, WorldParticleThrottlePolicy.conservedGlobalParticles)
        XCTAssertEqual(lpm.terrainArrayDimension, WorldParticleThrottlePolicy.conservedTerrainArrayDimension)

        let serious = WorldParticleThrottlePolicy.budget(
            lowPowerMode: false,
            thermalState: .serious,
            scenePhase: .active
        )
        XCTAssertEqual(serious.maxGlobalParticles, WorldParticleThrottlePolicy.conservedGlobalParticles)

        let critical = WorldParticleThrottlePolicy.budget(
            lowPowerMode: false,
            thermalState: .critical,
            scenePhase: .active
        )
        XCTAssertTrue(critical.allowParticles)
        XCTAssertEqual(critical.maxGlobalParticles, WorldParticleThrottlePolicy.criticalGlobalParticles)
        XCTAssertLessThan(critical.maxGlobalParticles, lpm.maxGlobalParticles)

        let background = WorldParticleThrottlePolicy.budget(
            lowPowerMode: false,
            thermalState: .nominal,
            scenePhase: .background
        )
        XCTAssertFalse(background.allowParticles)
        XCTAssertEqual(background.maxGlobalParticles, 0)
        XCTAssertEqual(background.maxBatches, 0)
    }

    // MARK: - Particle PSBlock Parsing & CPU Billboard Simulator

    func testParticlePsBlockLegacyParse() {
        var block = Data()
        func appendU8(_ v: UInt8) { block.append(v) }
        func appendU16(_ v: UInt16) {
            block.append(UInt8(v & 0xFF))
            block.append(UInt8((v >> 8) & 0xFF))
        }
        func appendU32(_ v: UInt32) {
            appendU16(UInt16(v & 0xFFFF))
            appendU16(UInt16((v >> 16) & 0xFFFF))
        }

        appendU32(0) // crc
        appendU32(WorldParticleEmitterSpec.partFlagObjectRelative) // partFlags
        appendU8(UInt8(WorldParticleEmitterSpec.patternExplode)) // pattern
        appendU16(0) // maxAge = 0
        appendU16(0) // startAge = 0
        appendU8(0) // innerAngle = 0
        appendU8(16) // outerAngle = 16 / 32 = 0.5
        appendU16(26) // burstRate ~= 0.1
        appendU16(0) // burstRadius = 0
        appendU16(256) // burstSpeedMin = 1.0
        appendU16(512) // burstSpeedMax = 2.0
        appendU8(4) // burstPartCount = 4
        // angularVelocity (0, 0, 0) signed 8.7 -> 256 << 7 = 32768
        appendU16(32768)
        appendU16(32768)
        appendU16(32768)
        // acceleration (0, 0, -1) -> z = (256 - 1) * 128 = 32640
        appendU16(32768)
        appendU16(32768)
        appendU16(32640)
        // textureId (16 bytes non-null)
        let texUuid = UUID()
        withUnsafeBytes(of: texUuid.uuid) { block.append(contentsOf: $0) }
        // targetId (16 zero bytes -> nil)
        block.append(contentsOf: [UInt8](repeating: 0, count: 16))
        // dataFlags = interpColor | interpScale | emissive
        let flags = WorldParticleEmitterSpec.dataFlagInterpColor
            | WorldParticleEmitterSpec.dataFlagInterpScale
            | WorldParticleEmitterSpec.dataFlagEmissive
        appendU32(flags)
        appendU16(512) // partMaxAge = 2.0
        // startColor RGBA = (255, 128, 0, 255)
        appendU8(255)
        appendU8(128)
        appendU8(0)
        appendU8(255)
        // endColor RGBA = (255, 255, 255, 0)
        appendU8(255)
        appendU8(255)
        appendU8(255)
        appendU8(0)
        // startScale (0.5, 0.5) -> 16, 16; endScale (1.0, 1.0) -> 32, 32
        appendU8(16)
        appendU8(16)
        appendU8(32)
        appendU8(32)

        XCTAssertEqual(block.count, WorldParticleEmitterSpec.legacyBlockSize)

        let spec = WorldParticleEmitterSpec.parse(
            psBlock: block,
            localId: 42,
            origin: SIMD3<Float>(10, 20, 30),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        )
        XCTAssertNotNil(spec)
        XCTAssertEqual(spec?.localId, 42)
        XCTAssertEqual(spec?.pattern, WorldParticleEmitterSpec.patternExplode)
        XCTAssertEqual(spec?.burstPartCount, 4)
        XCTAssertEqual(spec?.textureId, texUuid)
        XCTAssertNil(spec?.targetId)
        XCTAssertEqual(spec?.isEmissive, true)
        XCTAssertEqual(spec?.interpColor, true)
        XCTAssertEqual(spec?.interpScale, true)
        XCTAssertEqual(spec?.partMaxAge ?? 0, 2.0, accuracy: 1e-3)
        XCTAssertEqual(spec?.startScaleX ?? 0, 0.5, accuracy: 1e-3)
        XCTAssertEqual(spec?.endScaleY ?? 0, 1.0, accuracy: 1e-3)
        XCTAssertEqual(spec?.partAcceleration.z ?? 0, -1.0, accuracy: 1e-2)

        // Truncated blocks must return nil.
        XCTAssertNil(WorldParticleEmitterSpec.parse(
            psBlock: Data(repeating: 0, count: 10),
            localId: 1,
            origin: .zero,
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        ))
    }

    func testParticleSimulatorLifecycleBatchingZeroDrawsAndPause() {
        let simulator = WorldParticleSimulator()
        let budget = WorldParticleThrottlePolicy.budget(lowPowerMode: false, thermalState: .nominal)
        let camera = WorldEngineCameraPose(
            eye: SIMD3<Float>(0, -10, 2),
            center: SIMD3<Float>(0, 0, 2),
            up: SIMD3<Float>(0, 0, 1),
            fovDegrees: 60
        )

        // Zero emitters -> zero draws.
        simulator.step(dt: 0.05, budget: budget)
        XCTAssertTrue(simulator.buildBatches(cameraPose: camera, budget: budget).isEmpty)

        let texA = UUID()
        let texB = UUID()
        let alphaEmitter = WorldParticleEmitterSpec(
            localId: 100,
            origin: SIMD3<Float>(0, 0, 2),
            burstRate: 0.05,
            burstPartCount: 5,
            textureId: texA,
            dataFlags: WorldParticleEmitterSpec.dataFlagInterpColor | WorldParticleEmitterSpec.dataFlagInterpScale,
            partMaxAge: 0.3,
            startColor: SIMD4<Float>(1, 0.5, 0.25, 1),
            endColor: SIMD4<Float>(1, 1, 1, 0.5),
            startScaleX: 0.5,
            startScaleY: 0.5,
            endScaleX: 1.0,
            endScaleY: 1.0
        )
        let additiveEmitter = WorldParticleEmitterSpec(
            localId: 101,
            origin: SIMD3<Float>(2, 0, 2),
            burstRate: 0.05,
            burstPartCount: 3,
            textureId: texB,
            dataFlags: WorldParticleEmitterSpec.dataFlagEmissive,
            partMaxAge: 0.3,
            startColor: SIMD4<Float>(0.2, 0.8, 1.0, 1.0)
        )

        simulator.syncEmitters([alphaEmitter, additiveEmitter])
        simulator.step(dt: 0.05, budget: budget)
        XCTAssertEqual(simulator.totalLiveParticleCount, 8)

        let batches = simulator.buildBatches(cameraPose: camera, budget: budget)
        XCTAssertEqual(batches.count, 2)
        // Alpha-blended batch sorts before additive batch.
        XCTAssertFalse(batches[0].key.isAdditive)
        XCTAssertEqual(batches[0].key.textureId, texA)
        XCTAssertEqual(batches[0].quadCount, 5)
        XCTAssertEqual(batches[0].indexCount, 30)
        XCTAssertEqual(
            batches[0].vertexData.count,
            5 * WorldParticleDrawBatch.verticesPerQuad * WorldParticleDrawBatch.vertexStrideBytes
        )

        XCTAssertTrue(batches[1].key.isAdditive)
        XCTAssertEqual(batches[1].key.textureId, texB)
        XCTAssertEqual(batches[1].quadCount, 3)

        // Pausing stops simulation advances.
        simulator.setPaused(true)
        let pausedCount = simulator.totalLiveParticleCount
        simulator.step(dt: 0.1, budget: budget)
        XCTAssertEqual(simulator.totalLiveParticleCount, pausedCount)
        simulator.setPaused(false)

        // Tightening thermal budget trims live particles cleanly.
        let tightBudget = WorldParticleAndTerrainBudget(
            maxGlobalParticles: 4,
            maxParticlesPerEmitter: 2,
            maxBatches: 1,
            terrainArrayDimension: 256,
            allowParticles: true
        )
        simulator.step(dt: 0.05, budget: tightBudget)
        XCTAssertLessThanOrEqual(simulator.totalLiveParticleCount, 4)
        XCTAssertLessThanOrEqual(simulator.buildBatches(cameraPose: camera, budget: tightBudget).count, 1)

    // Session 1914 (Android 9cce216f): startAge is
    // elapsed age already spent, not a delay; cached
    // emitters update in place. dt/burstRate 1/16 s
    // (exact binary) under the iOS 0.1 s dt clamp.
    func testParticleStartAge1914() {
        let budget = WorldParticleThrottlePolicy.budget(
            lowPowerMode: false, thermalState: .nominal)
        func spec(
            _ maxAge: Float, _ startAge: Float,
            color: SIMD4<Float> = SIMD4<Float>(1, 0, 0, 1)
        ) -> WorldParticleEmitterSpec {
            WorldParticleEmitterSpec(
                localId: 1914,
                pattern: WorldParticleEmitterSpec.patternDrop,
                maxAge: maxAge,
                startAge: startAge,
                burstRate: 0.0625,
                burstPartCount: 2,
                partMaxAge: 5,
                startColor: color
            )
        }
        func run(
            _ maxAge: Float, _ startAge: Float, steps: Int
        ) -> Int {
            let sim = WorldParticleSimulator()
            sim.syncEmitters([spec(maxAge, startAge)])
            for _ in 0 ..< steps {
                sim.step(dt: 0.0625, budget: budget)
            }
            return sim.totalLiveParticleCount
        }
        // Infinite emitter, large startAge: immediate.
        XCTAssertEqual(run(0, 120, steps: 1), 2)
        // Finite: emits for maxAge - startAge (0.5 s =
        // 8 bursts), then stops; live particles remain.
        XCTAssertEqual(run(2, 1.5, steps: 8), 16)
        XCTAssertEqual(run(2, 1.5, steps: 9), 16)
        // startAge at/past maxAge: never emits.
        XCTAssertEqual(run(2, 2, steps: 1), 0)
        XCTAssertEqual(run(2, 5, steps: 1), 0)
        // Negative startAge clamps to 0, no extension.
        XCTAssertEqual(run(0.5, -5, steps: 8), 16)
        XCTAssertEqual(run(0.5, -5, steps: 9), 16)

        // In-place update: recolor keeps live particles
        // and does not reset finite systemAge.
        let sim = WorldParticleSimulator()
        sim.syncEmitters([spec(1, 0)])
        for _ in 0 ..< 8 { sim.step(dt: 0.0625, budget: budget) }
        XCTAssertEqual(sim.totalLiveParticleCount, 16)
        sim.syncEmitters([spec(
            1, 0, color: SIMD4<Float>(0, 1, 0, 1))])
        for _ in 0 ..< 8 { sim.step(dt: 0.0625, budget: budget) }
        XCTAssertEqual(sim.totalLiveParticleCount, 32)
        sim.step(dt: 0.0625, budget: budget)
        XCTAssertEqual(sim.totalLiveParticleCount, 32)
        // Changing startAge on a finite emitter
        // re-anchors systemAge without discarding the
        // 32 live particles: 0.5 s more of emission.
        sim.syncEmitters([spec(
            1, 0.5, color: SIMD4<Float>(0, 1, 0, 1))])
        for _ in 0 ..< 8 { sim.step(dt: 0.0625, budget: budget) }
        XCTAssertEqual(sim.totalLiveParticleCount, 48)
        sim.step(dt: 0.0625, budget: budget)
        XCTAssertEqual(sim.totalLiveParticleCount, 48)
    }

        // Removing all emitters clears state and produces zero draws.
        simulator.syncEmitters([])
        XCTAssertEqual(simulator.activeEmitterCount, 0)
        XCTAssertEqual(simulator.totalLiveParticleCount, 0)
        XCTAssertTrue(simulator.buildBatches(cameraPose: camera, budget: budget).isEmpty)
    }
}

// Session 1885 (Android 8b2d9b3c): RegionHandshake
// terrain detail/material BoM sentinel masking,
// Android TerrainTest vectors verbatim.
final class Session1885TerrainSentinelTests: XCTestCase {
    private let bomUpper = UUID(
        uuidString: "ae2de45c-d252-50b8-5c6e-19f39ce79317")!
    private let invisible = UUID(
        uuidString: "38b86f85-2575-52a9-a531-23108d8da837")!
    private let detail0 = UUID(
        uuidString: "40000000-0000-0000-0000-000000000001")!
    private let nullId = CapabilityAssetNullIdPolicy.nullId

    func testBomTerrainDetailMaskedLikeNull() {
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .terrainDetailTextureIds(
                    [detail0, bomUpper, invisible, nullId]),
            [detail0, nullId, invisible, nullId])
    }

    func testBomTerrainMaterialMaskedToNil() {
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .terrainMaterialIds(
                    [bomUpper, invisible, nullId, detail0]),
            [nil, invisible, nil, detail0])
        XCTAssertNil(
            CapabilityAssetSentinelPolicy
                .terrainMaterialId(nil))
    }
}

// Mirror cycle 1013 (Android 3ef44567): BoM sentinel
// particle texture masking, Android MeshAndSceneTest
// vectors verbatim (bomUpper masked, invisible kept),
// plus blank-kept and mutation re-masking.
final class Mirror1013ParticleTextureSentinelTests: XCTestCase {
    private let bomUpper = UUID(
        uuidString: "ae2de45c-d252-50b8-5c6e-19f39ce79317")!
    private let invisible = UUID(
        uuidString: "38b86f85-2575-52a9-a531-23108d8da837")!
    private let blank = UUID(
        uuidString: "5748decc-f629-461c-9a36-a35a221fe21f")!

    private func legacyBlock(texture: UUID) -> Data {
        var block = Data()
        func appendU8(_ v: UInt8) { block.append(v) }
        func appendU16(_ v: UInt16) {
            block.append(UInt8(v & 0xFF))
            block.append(UInt8((v >> 8) & 0xFF))
        }
        func appendU32(_ v: UInt32) {
            appendU16(UInt16(v & 0xFFFF))
            appendU16(UInt16((v >> 16) & 0xFFFF))
        }
        appendU32(0) // crc
        appendU32(0) // partFlags
        appendU8(UInt8(WorldParticleEmitterSpec.patternExplode))
        appendU16(0) // maxAge
        appendU16(0) // startAge
        appendU8(0) // innerAngle
        appendU8(16) // outerAngle
        appendU16(26) // burstRate
        appendU16(0) // burstRadius
        appendU16(256) // burstSpeedMin
        appendU16(512) // burstSpeedMax
        appendU8(3) // burstPartCount
        appendU16(32768) // angularVelocity x/y/z
        appendU16(32768)
        appendU16(32768)
        appendU16(32768) // acceleration x/y/z
        appendU16(32768)
        appendU16(32768)
        withUnsafeBytes(of: texture.uuid) {
            block.append(contentsOf: $0)
        }
        block.append(contentsOf: [UInt8](repeating: 0, count: 16))
        appendU32(0) // dataFlags
        appendU16(512) // partMaxAge
        for _ in 0 ..< 8 { appendU8(255) } // start/end color
        appendU8(32) // start/end scale x/y
        appendU8(32)
        appendU8(32)
        appendU8(32)
        return block
    }

    private func parsedTexture(_ texture: UUID) -> UUID? {
        let block = legacyBlock(texture: texture)
        XCTAssertEqual(
            block.count, WorldParticleEmitterSpec.legacyBlockSize)
        return WorldParticleEmitterSpec.parse(
            psBlock: block,
            localId: 42,
            origin: .zero,
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        )?.textureId
    }

    func testBomParticleTextureMasksLikeNilOnParse() {
        XCTAssertNil(parsedTexture(bomUpper))
    }

    func testInvisibleAndBlankParticleTexturesStayReal() {
        XCTAssertEqual(parsedTexture(invisible), invisible)
        XCTAssertEqual(parsedTexture(blank), blank)
    }

    func testInitAndMutationRemaskSentinel() {
        var spec = WorldParticleEmitterSpec(
            localId: 1, textureId: bomUpper)
        XCTAssertNil(spec.textureId)
        spec.textureId = invisible
        XCTAssertEqual(spec.textureId, invisible)
        spec.textureId = bomUpper
        XCTAssertNil(spec.textureId)
        spec.textureId = blank
        XCTAssertEqual(spec.textureId, blank)
    }

    // Session 1920: PSBlock wire constants pinned to
    // the official assignments (Android 603710f8).
    func testParticleWireConstants1920() {
        typealias Spec = WorldParticleEmitterSpec
        XCTAssertEqual(Spec.sysSize, 68)
        XCTAssertEqual(Spec.legacyBlockSize, 86)
        XCTAssertEqual(Spec.maxBlockSize, 98)
        XCTAssertEqual(Spec.patternDrop, 0x01)
        XCTAssertEqual(Spec.patternExplode, 0x02)
        XCTAssertEqual(Spec.patternAngle, 0x04)
        XCTAssertEqual(Spec.patternAngleCone, 0x08)
        XCTAssertEqual(Spec.patternAngleConeEmpty, 0x10)
        XCTAssertEqual(Spec.dataFlagInterpColor, 0x001)
        XCTAssertEqual(Spec.dataFlagInterpScale, 0x002)
        XCTAssertEqual(Spec.dataFlagBounce, 0x004)
        XCTAssertEqual(Spec.dataFlagWind, 0x008)
        XCTAssertEqual(Spec.dataFlagFollowSource, 0x010)
        XCTAssertEqual(Spec.dataFlagFollowVelocity, 0x020)
        XCTAssertEqual(Spec.dataFlagTargetPos, 0x040)
        XCTAssertEqual(Spec.dataFlagTargetLinear, 0x080)
        XCTAssertEqual(Spec.dataFlagEmissive, 0x100)
        XCTAssertEqual(Spec.dataFlagRibbon, 0x400)
        XCTAssertEqual(Spec.dataFlagGlow, 0x10000)
        XCTAssertEqual(Spec.dataFlagBlendExtension, 0x20000)
        let flags = Spec.allDataFlagsInBitOrder
        XCTAssertEqual(flags.count, 12)
        XCTAssertEqual(Set(flags).count, 12)
        XCTAssertTrue(flags.allSatisfy {
            $0.nonzeroBitCount == 1
        })
        XCTAssertEqual(
            flags.reduce(0, |) & 0x200, 0,
            "0x200 carries no named flag")
        XCTAssertEqual(Spec.blendFuncOne, 0)
        XCTAssertEqual(Spec.blendFuncZero, 1)
        XCTAssertEqual(Spec.blendFuncDestColor, 2)
        XCTAssertEqual(Spec.blendFuncSourceColor, 3)
        XCTAssertEqual(Spec.blendFuncOneMinusDestColor, 4)
        XCTAssertEqual(Spec.blendFuncOneMinusSourceColor, 5)
        XCTAssertEqual(Spec.blendFuncSourceAlpha, 7)
        XCTAssertEqual(Spec.blendFuncOneMinusSourceAlpha, 9)
        XCTAssertFalse(Spec.isValidBlendFunc(6))
        XCTAssertFalse(Spec.isValidBlendFunc(8))
        XCTAssertTrue(Spec.isValidBlendFunc(
            Spec.blendFuncSourceAlpha))
        XCTAssertEqual(
            Spec.sanitizeBlendFunc(
                6, fallback: Spec.blendFuncSourceAlpha),
            Spec.blendFuncSourceAlpha)
        XCTAssertEqual(
            Spec.sanitizeBlendFunc(
                Spec.blendFuncZero,
                fallback: Spec.blendFuncSourceAlpha),
            Spec.blendFuncZero)
    }

    // Mirror c1040: blend-ext decode into spec
    // fields (Android Particles.kt:219-224).
    func testParticleBlendExtensionDecode1040() {
        typealias Spec = WorldParticleEmitterSpec
        // Defaults + sanitized construction/mutation.
        var spec = Spec(localId: 1)
        XCTAssertEqual(
            spec.blendFuncSource, Spec.blendFuncSourceAlpha)
        XCTAssertEqual(
            spec.blendFuncDest,
            Spec.blendFuncOneMinusSourceAlpha)
        XCTAssertEqual(spec.blendMode, Spec.defaultBlendMode)
        spec.blendFuncSource = 6
        spec.blendFuncDest = 8
        XCTAssertEqual(
            spec.blendFuncSource, Spec.blendFuncSourceAlpha)
        XCTAssertEqual(
            spec.blendFuncDest,
            Spec.blendFuncOneMinusSourceAlpha)
        let custom = Spec(
            localId: 2,
            blendFuncSource: Spec.blendFuncOne,
            blendFuncDest: Spec.blendFuncZero)
        XCTAssertEqual(custom.blendMode, 0 | (1 << 8))
        XCTAssertEqual(
            Spec.unpackBlendFuncSource(custom.blendMode),
            Spec.blendFuncOne)
        XCTAssertEqual(
            Spec.unpackBlendFuncDest(custom.blendMode),
            Spec.blendFuncZero)
        XCTAssertEqual(
            Spec.packBlendMode(
                blendFuncSource: 6, blendFuncDest: 8),
            Spec.defaultBlendMode)

        // Extended-block builder: sysSize prefix,
        // legacy body, legacy-size word, then the
        // glow/blend extension bytes in wire order.
        func extendedBlock(
            flags: UInt32, ext: [UInt8]
        ) -> Data {
            var block = Data()
            func u8(_ v: UInt8) { block.append(v) }
            func u16(_ v: UInt16) {
                u8(UInt8(v & 0xFF))
                u8(UInt8((v >> 8) & 0xFF))
            }
            func u32(_ v: UInt32) {
                u16(UInt16(v & 0xFFFF))
                u16(UInt16((v >> 16) & 0xFFFF))
            }
            u32(UInt32(Spec.sysSize))
            u32(0)
            u32(Spec.partFlagObjectRelative)
            u8(UInt8(Spec.patternExplode))
            u16(0); u16(0); u8(0); u8(16)
            u16(26); u16(0); u16(256); u16(512); u8(4)
            u16(32768); u16(32768); u16(32768)
            u16(32768); u16(32768); u16(32640)
            block.append(
                contentsOf: [UInt8](repeating: 1, count: 16))
            block.append(
                contentsOf: [UInt8](repeating: 0, count: 16))
            u32(UInt32(Spec.legacyBlockSize))
            u32(flags)
            u16(512)
            for _ in 0..<8 { u8(255) }
            u8(16); u8(16); u8(32); u8(32)
            block.append(contentsOf: ext)
            return block
        }
        func parsed(
            _ flags: UInt32, _ ext: [UInt8]
        ) -> Spec? {
            Spec.parse(
                psBlock: extendedBlock(flags: flags, ext: ext),
                localId: 7, origin: .zero,
                rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))
        }
        // Glow then blend: factors land after glow.
        let both = parsed(
            Spec.dataFlagGlow | Spec.dataFlagBlendExtension,
            [128, 64, UInt8(Spec.blendFuncOne),
             UInt8(Spec.blendFuncZero)])
        XCTAssertEqual(both?.startGlow ?? 0, 128.0 / 255.0,
                       accuracy: 1e-6)
        XCTAssertEqual(
            both?.blendFuncSource, Spec.blendFuncOne)
        XCTAssertEqual(both?.blendFuncDest, Spec.blendFuncZero)
        // Blend without glow reads at the same cursor.
        let blendOnly = parsed(
            Spec.dataFlagBlendExtension,
            [UInt8(Spec.blendFuncDestColor),
             UInt8(Spec.blendFuncSourceColor)])
        XCTAssertEqual(
            blendOnly?.blendFuncSource,
            Spec.blendFuncDestColor)
        XCTAssertEqual(
            blendOnly?.blendFuncDest,
            Spec.blendFuncSourceColor)
        // Invalid wire factors sanitize to defaults.
        let invalid = parsed(Spec.dataFlagBlendExtension, [6, 8])
        XCTAssertEqual(
            invalid?.blendFuncSource,
            Spec.blendFuncSourceAlpha)
        XCTAssertEqual(
            invalid?.blendFuncDest,
            Spec.blendFuncOneMinusSourceAlpha)
        // No flag / truncated pair keep defaults.
        let noFlag = parsed(0, [0, 1])
        XCTAssertEqual(
            noFlag?.blendFuncSource, Spec.blendFuncSourceAlpha)
        let truncated = parsed(
            Spec.dataFlagBlendExtension, [0])
        XCTAssertEqual(
            truncated?.blendFuncSource,
            Spec.blendFuncSourceAlpha)
        XCTAssertEqual(
            truncated?.blendFuncDest,
            Spec.blendFuncOneMinusSourceAlpha)
    }

    // Session 1921: blendMode joins the batch key
    // (Android (textureId, blendMode) batching) and
    // the canonical preset resolver mirrors Android
    // resolveFilamentParticleBlendPreset exactly.
    func testParticleBlendBatchKeyAndPreset1921() {
        typealias Spec = WorldParticleEmitterSpec
        func preset(
            _ src: Int, _ dst: Int
        ) -> WorldParticleBlendPreset {
            WorldParticleBatchKey.resolveBlendPreset(
                blendMode: Spec.packBlendMode(
                    blendFuncSource: src,
                    blendFuncDest: dst))
        }
        // Default alpha pair + invalid sanitize.
        XCTAssertEqual(
            preset(Spec.blendFuncSourceAlpha,
                   Spec.blendFuncOneMinusSourceAlpha),
            .transparent)
        XCTAssertEqual(preset(6, 8), .transparent)
        // Add: dest one, source one/alpha/color.
        for src in [Spec.blendFuncOne,
                    Spec.blendFuncSourceAlpha,
                    Spec.blendFuncSourceColor] {
            XCTAssertEqual(
                preset(src, Spec.blendFuncOne), .add)
        }
        // Screen: the four Android pairs.
        XCTAssertEqual(
            preset(Spec.blendFuncOne,
                   Spec.blendFuncOneMinusSourceColor),
            .screen)
        XCTAssertEqual(
            preset(Spec.blendFuncOneMinusDestColor,
                   Spec.blendFuncOne),
            .screen)
        XCTAssertEqual(
            preset(Spec.blendFuncOneMinusDestColor,
                   Spec.blendFuncOneMinusSourceColor),
            .screen)
        XCTAssertEqual(
            preset(Spec.blendFuncSourceAlpha,
                   Spec.blendFuncOneMinusSourceColor),
            .screen)
        // Multiply: the six Android pairs.
        for pair in [
            (Spec.blendFuncDestColor, Spec.blendFuncZero),
            (Spec.blendFuncZero, Spec.blendFuncSourceColor),
            (Spec.blendFuncDestColor,
             Spec.blendFuncOneMinusSourceAlpha),
            (Spec.blendFuncDestColor,
             Spec.blendFuncSourceColor),
            (Spec.blendFuncZero,
             Spec.blendFuncOneMinusSourceAlpha),
            (Spec.blendFuncZero,
             Spec.blendFuncOneMinusSourceColor),
        ] {
            XCTAssertEqual(
                preset(pair.0, pair.1), .multiply)
        }
        // Key default keeps the alpha pair; preset is
        // emissive-independent.
        let defaultKey = WorldParticleBatchKey(
            isAdditive: true, textureId: nil)
        XCTAssertEqual(
            defaultKey.blendMode, Spec.defaultBlendMode)
        XCTAssertEqual(defaultKey.blendPreset, .transparent)

        // Same texture + additive, different blend:
        // two batches, never merged. Same blend:
        // one merged batch.
        let budget = WorldParticleThrottlePolicy.budget(
            lowPowerMode: false, thermalState: .nominal)
        let camera = WorldEngineCameraPose(
            eye: SIMD3<Float>(0, -10, 2),
            center: SIMD3<Float>(0, 0, 2),
            up: SIMD3<Float>(0, 0, 1),
            fovDegrees: 60)
        let tex = UUID()
        func emitter(
            _ id: Int64, _ src: Int, _ dst: Int
        ) -> Spec {
            Spec(
                localId: id,
                origin: SIMD3<Float>(0, 0, 2),
                burstRate: 0.05,
                burstPartCount: 2,
                textureId: tex,
                partMaxAge: 0.3,
                startColor: SIMD4<Float>(1, 1, 1, 1),
                blendFuncSource: src,
                blendFuncDest: dst)
        }
        let simulator = WorldParticleSimulator()
        simulator.syncEmitters([
            emitter(1921, Spec.blendFuncSourceAlpha,
                    Spec.blendFuncOneMinusSourceAlpha),
            emitter(1922, Spec.blendFuncOne,
                    Spec.blendFuncOne),
            emitter(1923, Spec.blendFuncSourceAlpha,
                    Spec.blendFuncOneMinusSourceAlpha),
        ])
        simulator.step(dt: 0.05, budget: budget)
        let batches = simulator.buildBatches(
            cameraPose: camera, budget: budget)
        XCTAssertEqual(batches.count, 2)
        XCTAssertEqual(
            Set(batches.map(\.key.blendMode)),
            [Spec.defaultBlendMode,
             Spec.packBlendMode(
                blendFuncSource: Spec.blendFuncOne,
                blendFuncDest: Spec.blendFuncOne)])
        let merged = batches.first {
            $0.key.blendMode == Spec.defaultBlendMode
        }
        XCTAssertEqual(merged?.quadCount, 4)
        XCTAssertEqual(merged?.key.blendPreset, .transparent)
        let additive = batches.first {
            $0.key.blendMode != Spec.defaultBlendMode
        }
        XCTAssertEqual(additive?.quadCount, 2)
        XCTAssertEqual(additive?.key.blendPreset, .add)
        XCTAssertTrue(batches.allSatisfy {
            $0.key.textureId == tex && !$0.key.isAdditive
        })
    }

    // Session 1922: preset picks the bundled
    // particle material (Android delegate mapping);
    // emissive keeps additive only on the default
    // alpha pair.
    func testParticleMaterialSelection1922() {
        typealias Sel = WorldParticleMaterialSelection
        XCTAssertEqual(
            Sel.resolve(preset: .transparent,
                        isAdditive: false), .particle)
        XCTAssertEqual(
            Sel.resolve(preset: .transparent,
                        isAdditive: true), .particleAdd)
        XCTAssertEqual(
            Sel.resolve(preset: .add, isAdditive: false),
            .particleAdd)
        for additive in [false, true] {
            XCTAssertEqual(
                Sel.resolve(preset: .multiply,
                            isAdditive: additive),
                .particleMultiply)
            XCTAssertEqual(
                Sel.resolve(preset: .screen,
                            isAdditive: additive),
                .particleScreen)
        }
        XCTAssertEqual(Sel.particle.materialName,
                       "particle")
        XCTAssertEqual(Sel.particleAdd.materialName,
                       "particle_add")
        XCTAssertEqual(Sel.particleMultiply.materialName,
                       "particle_multiply")
        XCTAssertEqual(Sel.particleScreen.materialName,
                       "particle_screen")
        // Every selection names a catalogued bundle.
        for sel in [Sel.particle, .particleAdd,
                    .particleMultiply, .particleScreen] {
            XCTAssertTrue(
                MaterialBundlePolicy.catalog.contains(
                    sel.materialName), sel.materialName)
            XCTAssertTrue(
                StagedMaterialCatalog.isCore(
                    sel.materialName), sel.materialName)
        }
    }

}
