// Mirror cycle 429 (STAGED) — XCTest for GpuSkinningPolicy.
// Apple proof pending: no Xcode in the staging sandbox.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class GpuSkinningPolicyTests: XCTestCase {
    typealias P = GpuSkinningPolicy

    private func variant(
        fullbright: Bool = false, bom: Bool = false,
        mode: P.AlphaMode? = nil, alpha: Float = 1,
        invisible: Bool = false,
        texAlpha: Bool = false, fullyTransparent: Bool = false,
        glow: Float = 0
    ) -> P.Variant {
        P.requiredVariant(
            fullbright: fullbright, alpha: alpha,
            isInvisible: invisible, isBom: bom,
            textureHasAlpha: texAlpha,
            textureFullyTransparent: fullyTransparent,
            alphaMode: mode, glow: glow
        )
    }

    func testEligibilityKeepsAlphaBomFullbrightOnGpu() {
        XCTAssertEqual(variant(), .litSkinned)
        XCTAssertEqual(variant(fullbright: true), .unlitSkinned)
        XCTAssertEqual(variant(alpha: 0.5), .unlitSkinned)
        XCTAssertEqual(variant(texAlpha: true), .unlitSkinned)
        XCTAssertEqual(variant(invisible: true), .hidden)
        XCTAssertEqual(variant(alpha: 0.01), .hidden)
        XCTAssertEqual(variant(bom: true, texAlpha: true),
                       .litSkinnedMask)
        XCTAssertEqual(variant(bom: true, alpha: 0.5),
                       .unlitSkinned)
        XCTAssertEqual(variant(bom: true), .litSkinned)
        // BoM branch precedes fullbright (Android order).
        XCTAssertEqual(variant(fullbright: true, bom: true),
                       .litSkinned)
        XCTAssertEqual(variant(mode: .mask), .litSkinnedMask)
        XCTAssertEqual(variant(mode: .mask, glow: 0.1),
                       .unlitSkinned)
        XCTAssertEqual(variant(mode: .blend), .unlitSkinned)
        XCTAssertEqual(variant(mode: .opaque, alpha: 0.01),
                       .unlitSkinned)
    }

    func testCpuFallbackOnlyWhenVariantUnavailable() {
        func cpu(
            fullbright: Bool = false, alpha: Float = 1,
            invisible: Bool = false, bom: Bool = false,
            texAlpha: Bool = false,
            masked: Bool = true, unlit: Bool = true
        ) -> Bool {
            P.faceRequiresCpuSkinning(
                fullbright: fullbright, alpha: alpha,
                isInvisible: invisible, isBom: bom,
                textureHasAlpha: texAlpha,
                textureFullyTransparent: false,
                hasMaskedSkinnedShader: masked,
                hasUnlitSkinnedShader: unlit
            )
        }
        XCTAssertFalse(cpu(fullbright: true))
        XCTAssertTrue(cpu(fullbright: true, unlit: false))
        XCTAssertFalse(cpu(bom: true, texAlpha: true))
        XCTAssertTrue(cpu(bom: true, texAlpha: true,
                          masked: false))
        XCTAssertTrue(cpu(invisible: true, masked: false))
        XCTAssertFalse(cpu(masked: false, unlit: false))
    }

    func testOpaqueGateBoneCap255() {
        func gate(_ bones: Int) -> Bool {
            P.canUseOpaqueGpuSkinning(
                gpuSkinningEnabled: true, materialReady: true,
                cpuSkinRequired: false, boneCount: bones,
                allFacesRigged: true, anyFaceRequiresCpu: false
            )
        }
        XCTAssertFalse(gate(0))
        XCTAssertTrue(gate(1))
        XCTAssertTrue(gate(255))
        XCTAssertFalse(gate(256))
    }

    func testCompactionFirstUseOrderAndRemap() {
        // 2 vertices, joints 40/7 weighted, 99 zero-weight.
        let joints = [40, 7, 99, 40, 7, 40, 7, 7]
        let weights: [Float] = [0.5, 0.5, 0, 0, 1, 0, 0, 0]
        let c = P.compactFaceJoints(
            joints: joints, weights: weights, vertexCount: 2,
            skinJointCount: 90, maxBones: 56
        )
        XCTAssertEqual(c?.activeJointIndices, [40, 7])
        XCTAssertEqual(c?.remappedJoints,
                       [0, 1, 0, 0, 1, 0, 0, 0])
        XCTAssertEqual(c?.boneCount, 2)
    }

    func testCompactionCapAndFallbacks() {
        // 60 distinct joints: nil at cap 56, ok at cap 64.
        var joints: [Int] = []
        var weights: [Float] = []
        for v in 0 ..< 15 {
            for k in 0 ..< 4 {
                joints.append(v * 4 + k)
                weights.append(0.25)
            }
        }
        XCTAssertNil(P.compactFaceJoints(
            joints: joints, weights: weights, vertexCount: 15,
            skinJointCount: 90, maxBones: 56
        ))
        XCTAssertEqual(P.compactFaceJoints(
            joints: joints, weights: weights, vertexCount: 15,
            skinJointCount: 90, maxBones: 64
        )?.boneCount, 60)
        XCTAssertNil(P.compactFaceJoints(
            joints: nil, weights: weights, vertexCount: 15,
            skinJointCount: 90, maxBones: 64
        ))
        XCTAssertNil(P.compactFaceJoints(
            joints: joints, weights: weights, vertexCount: 15,
            skinJointCount: 90, maxBones: 0
        ))
        // No weighted joints compacts to joint 0 alone.
        let zero = P.compactFaceJoints(
            joints: [5, 6, 7, 8], weights: [0, 0, 0, 0],
            vertexCount: 1, skinJointCount: 90, maxBones: 56
        )
        XCTAssertEqual(zero?.activeJointIndices, [0])
    }

    func testFlattenCompactedPaletteReusesScratch() {
        let palette: [[Float]] = (0 ..< 3).map {
            [Float](repeating: Float($0), count: 16)
        }
        let scratch = [Float](repeating: -1, count: 64)
        let out = P.flattenCompactedPalette(
            fullPalette: palette, activeJointIndices: [2, 0],
            scratch: scratch
        )
        XCTAssertEqual(out.count, 64)
        XCTAssertEqual(Array(out[0 ..< 16]),
                       [Float](repeating: 2, count: 16))
        XCTAssertEqual(Array(out[16 ..< 32]),
                       [Float](repeating: 0, count: 16))
        XCTAssertEqual(out[32], -1)
    }

    func testDynamicBufferPairAlternatesWithoutChurn() {
        let pair = P.DynamicBufferPair()
        XCTAssertEqual(pair.next(byteCount: 280), 0)
        XCTAssertEqual(pair.next(byteCount: 280), 1)
        XCTAssertEqual(pair.next(byteCount: 100), 0)
        XCTAssertEqual(pair.allocationCount, 2)
        // Growth reallocates both and resets alternation.
        XCTAssertEqual(pair.next(byteCount: 560), 0)
        XCTAssertEqual(pair.next(byteCount: 560), 1)
        XCTAssertEqual(pair.allocationCount, 4)
        pair.destroy()
        XCTAssertEqual(pair.next(byteCount: 560), 0)
        XCTAssertEqual(pair.allocationCount, 6)
    }

    func testCacheKeysSeparateVariantsAndCaps() {
        var lit = P.LitSkinnedKey(
            glow: 0, colorR: 1, colorG: 1, colorB: 1,
            colorA: 1, textureNative: 7, repeatU: 1,
            repeatV: 1, offsetU: 0, offsetV: 0, rotation: 0,
            roughness: 1, metallic: 0, baseColorR: 1,
            baseColorG: 1, baseColorB: 1, baseColorA: 1,
            emissiveR: 0, emissiveG: 0, emissiveB: 0,
            normalNative: 0, mrNative: 0, emissiveNative: 0,
            doubleSided: false
        )
        var masked = lit
        masked.masked = true
        masked.cutoff = 0.5
        XCTAssertNotEqual(lit, masked)
        lit.cutoff = 0.5
        XCTAssertNotEqual(lit, masked)

        let id = UUID()
        let filament = P.RiggedGeometryKey(
            assetID: id, lod: "high_lod", maxBoneIndex: 63
        )
        let capped = P.RiggedGeometryKey(
            assetID: id, lod: "high_lod", maxBoneIndex: 63,
            maxBonesLimit: 56
        )
        XCTAssertEqual(filament.maxBonesLimit, 255)
        XCTAssertNotEqual(filament, capped)
    }
}
