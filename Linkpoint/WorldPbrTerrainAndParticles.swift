// Linkpoint for iOS — Pure-Swift PBR appearance resolver, terrain composition builder,
// and CPU billboard particle simulator (`LinkpointCore`).
//
// Compiles cleanly in both SwiftPM (`LinkpointCore`) and Xcode (`Linkpoint`) with
// `Foundation` + `simd` only (no UIKit or GPU dependencies) so unit tests verify
// PBR appearance mapping, terrain composition generation, particle simulation lifecycle,
// and thermal/Low Power Mode throttling directly via `swift test`.

import Foundation
import simd

// MARK: - glTF 2.0 KHR_texture_transform

/// Per-channel glTF 2.0 `KHR_texture_transform` parameters.
/// Matches `prim_lit.mat` / `terrain.mat` `khrUv(uv, xform, rotation)` where
/// `xform = (offsetU, offsetV, scaleU, scaleV)` and scale -> rotate -> offset applies.
struct WorldPbrTextureTransform: Equatable, Hashable {
    var offsetU: Float
    var offsetV: Float
    var scaleU: Float
    var scaleV: Float
    var rotation: Float

    static let identity = WorldPbrTextureTransform(
        offsetU: 0,
        offsetV: 0,
        scaleU: 1,
        scaleV: 1,
        rotation: 0
    )

    init(
        offsetU: Float = 0,
        offsetV: Float = 0,
        scaleU: Float = 1,
        scaleV: Float = 1,
        rotation: Float = 0
    ) {
        self.offsetU = offsetU.isFinite ? offsetU : 0
        self.offsetV = offsetV.isFinite ? offsetV : 0
        self.scaleU = scaleU.isFinite ? scaleU : 1
        self.scaleV = scaleV.isFinite ? scaleV : 1
        self.rotation = rotation.isFinite ? rotation : 0
    }

    /// Packed `(offsetU, offsetV, scaleU, scaleV)` uniform for `prim_lit.mat` and `terrain.mat`.
    var khrXform: SIMD4<Float> {
        SIMD4<Float>(offsetU, offsetV, scaleU, scaleV)
    }

    /// Evaluates the glTF `KHR_texture_transform` in CPU space (scale, rotate, offset).
    func apply(to uv: SIMD2<Float>) -> SIMD2<Float> {
        let scaled = SIMD2<Float>(uv.x * scaleU, uv.y * scaleV)
        let cs = cos(rotation)
        let sn = sin(rotation)
        return SIMD2<Float>(
            scaled.x * cs - scaled.y * sn + offsetU,
            scaled.x * sn + scaled.y * cs + offsetV
        )
    }
}

// MARK: - Pure-Swift PBR Appearance Resolver

/// Decoded glTF 2.0 PBR material fields extracted from a fetched/cached material asset.
struct WorldPbrMaterialInput: Equatable {
    var materialId: UUID
    var baseColorTextureId: UUID?
    var normalTextureId: UUID?
    var metallicRoughnessTextureId: UUID?
    var emissiveTextureId: UUID?
    var baseColorFactor: SIMD4<Float>
    var roughnessFactor: Float
    var metallicFactor: Float
    var emissiveFactor: SIMD3<Float>
    var alphaMode: GltfPbrShadowPolicy.AlphaMode
    var alphaCutoff: Float
    var doubleSided: Bool
    var baseColorTransform: WorldPbrTextureTransform
    var normalTransform: WorldPbrTextureTransform
    var metallicRoughnessTransform: WorldPbrTextureTransform
    var emissiveTransform: WorldPbrTextureTransform

    init(
        materialId: UUID,
        baseColorTextureId: UUID? = nil,
        normalTextureId: UUID? = nil,
        metallicRoughnessTextureId: UUID? = nil,
        emissiveTextureId: UUID? = nil,
        baseColorFactor: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1),
        roughnessFactor: Float = 1.0,
        metallicFactor: Float = 1.0,
        emissiveFactor: SIMD3<Float> = .zero,
        alphaMode: GltfPbrShadowPolicy.AlphaMode = .opaque,
        alphaCutoff: Float = 0.5,
        doubleSided: Bool = false,
        baseColorTransform: WorldPbrTextureTransform = .identity,
        normalTransform: WorldPbrTextureTransform = .identity,
        metallicRoughnessTransform: WorldPbrTextureTransform = .identity,
        emissiveTransform: WorldPbrTextureTransform = .identity
    ) {
        self.materialId = materialId
        self.baseColorTextureId = baseColorTextureId
        self.normalTextureId = normalTextureId
        self.metallicRoughnessTextureId = metallicRoughnessTextureId
        self.emissiveTextureId = emissiveTextureId
        self.baseColorFactor = baseColorFactor
        self.roughnessFactor = roughnessFactor
        self.metallicFactor = metallicFactor
        self.emissiveFactor = emissiveFactor
        self.alphaMode = alphaMode
        self.alphaCutoff = alphaCutoff
        self.doubleSided = doubleSided
        self.baseColorTransform = baseColorTransform
        self.normalTransform = normalTransform
        self.metallicRoughnessTransform = metallicRoughnessTransform
        self.emissiveTransform = emissiveTransform
    }
}

/// Resolves a `WorldPrimFaceAppearance` by merging legacy TextureEntry face data with an optional
/// glTF 2.0 PBR material, applying `GltfPbrShadowPolicy` clamps and alpha-mode semantics.
enum WorldPbrAppearanceResolver {
    static func resolve(
        faceIndex: Int,
        diffuseTextureId: UUID?,
        color: SIMD4<Float>,
        repeatU: Float = 1,
        repeatV: Float = 1,
        offsetU: Float = 0,
        offsetV: Float = 0,
        rotation: Float = 0,
        fullbright: Bool = false,
        glow: Float = 0,
        bump: Int = 0,
        shiny: Int = 0,
        texGen: Int = 0,
        pbrMaterialId: UUID? = nil,
        pbrMaterial: WorldPbrMaterialInput? = nil
    ) -> WorldPrimFaceAppearance {
        let clampedGlow = glow.isFinite ? min(max(glow, 0), 1) : 0
        let normalizedBump = LegacySurfaceMaterial.normalizedBumpiness(bump)
        let normalizedShiny = LegacySurfaceMaterial.normalizedShininess(shiny)
        let normalizedTexGen = texGen & 0x03
        guard let pbr = pbrMaterial else {
            let inferredAlphaMode: GltfPbrShadowPolicy.AlphaMode = color.w < 0.99 ? .blend : .opaque
            let legacyRoughness = LegacySurfaceMaterial.roughnessForShininess(normalizedShiny)
            return WorldPrimFaceAppearance(
                faceIndex: faceIndex,
                textureId: diffuseTextureId,
                color: color,
                repeatU: repeatU,
                repeatV: repeatV,
                offsetU: offsetU,
                offsetV: offsetV,
                rotation: rotation,
                fullbright: fullbright,
                bump: normalizedBump,
                shiny: normalizedShiny,
                texGen: normalizedTexGen,
                pbrMaterialId: pbrMaterialId,
                roughnessFactor: legacyRoughness,
                metallicFactor: 0.0,
                emissiveFactor: .zero,
                glow: clampedGlow,
                alphaMode: inferredAlphaMode,
                alphaCutoff: 0.5,
                doubleSided: false
            )
        }

        let resolvedBaseTex = pbr.baseColorTextureId ?? diffuseTextureId
        let resolvedColor = SIMD4<Float>(
            color.x * pbr.baseColorFactor.x,
            color.y * pbr.baseColorFactor.y,
            color.z * pbr.baseColorFactor.z,
            color.w * pbr.baseColorFactor.w
        )
        let clampedRoughness = Float(GltfPbrShadowPolicy.clampRoughness(Double(pbr.roughnessFactor)))
        let clampedMetallic = Float(GltfPbrShadowPolicy.clampMetallic(Double(pbr.metallicFactor)))
        let clampedEmissive = SIMD3<Float>(
            pbr.emissiveFactor.x.isFinite ? max(pbr.emissiveFactor.x, 0) : 0,
            pbr.emissiveFactor.y.isFinite ? max(pbr.emissiveFactor.y, 0) : 0,
            pbr.emissiveFactor.z.isFinite ? max(pbr.emissiveFactor.z, 0) : 0
        )
        let clampedCutoff = pbr.alphaCutoff.isFinite ? min(max(pbr.alphaCutoff, 0), 1) : 0.5

        return WorldPrimFaceAppearance(
            faceIndex: faceIndex,
            textureId: resolvedBaseTex,
            color: resolvedColor,
            repeatU: repeatU,
            repeatV: repeatV,
            offsetU: offsetU,
            offsetV: offsetV,
            rotation: rotation,
            fullbright: fullbright,
            bump: normalizedBump,
            shiny: normalizedShiny,
            texGen: normalizedTexGen,
            pbrMaterialId: pbr.materialId,
            normalTextureId: pbr.normalTextureId,
            metallicRoughnessTextureId: pbr.metallicRoughnessTextureId,
            emissiveTextureId: pbr.emissiveTextureId,
            roughnessFactor: clampedRoughness,
            metallicFactor: clampedMetallic,
            emissiveFactor: clampedEmissive,
            glow: clampedGlow,
            alphaMode: pbr.alphaMode,
            alphaCutoff: clampedCutoff,
            doubleSided: pbr.doubleSided,
            baseColorTransform: pbr.baseColorTransform,
            normalTransform: pbr.normalTransform,
            metallicRoughnessTransform: pbr.metallicRoughnessTransform,
            emissiveTransform: pbr.emissiveTransform
        )
    }

    static func parseAlphaMode(_ raw: String?) -> GltfPbrShadowPolicy.AlphaMode {
        switch raw?.uppercased() {
        case "MASK":
            return .mask
        case "BLEND":
            return .blend
        default:
            return .opaque
        }
    }
}

// MARK: - Terrain Detail & PBR Metadata

/// Per-layer terrain detail + glTF 2.0 PBR material metadata (one of 4 region layers).
struct WorldTerrainLayerPbrMetadata: Equatable, Hashable {
    var diffuseTextureId: UUID?
    var normalTextureId: UUID?
    var metallicRoughnessTextureId: UUID?
    var roughnessFactor: Float
    var metallicFactor: Float
    var baseTransform: WorldPbrTextureTransform
    var normalTransform: WorldPbrTextureTransform
    var mrTransform: WorldPbrTextureTransform

    init(
        diffuseTextureId: UUID? = nil,
        normalTextureId: UUID? = nil,
        metallicRoughnessTextureId: UUID? = nil,
        roughnessFactor: Float = 0.9,
        metallicFactor: Float = 0.0,
        baseTransform: WorldPbrTextureTransform = .identity,
        normalTransform: WorldPbrTextureTransform = .identity,
        mrTransform: WorldPbrTextureTransform = .identity
    ) {
        // Terrain has no owning avatar: null/blank/invisible/BoM
        // ids fail closed to nil (fallback colour, no fetch or
        // slice upload for a sentinel; Android 363989aa).
        self.diffuseTextureId =
            AvatarTextureSlots.resolveUnownedTextureId(diffuseTextureId)
        self.normalTextureId =
            AvatarTextureSlots.resolveUnownedTextureId(normalTextureId)
        self.metallicRoughnessTextureId =
            AvatarTextureSlots.resolveUnownedTextureId(
                metallicRoughnessTextureId)
        self.roughnessFactor = Float(GltfPbrShadowPolicy.clampRoughness(Double(roughnessFactor)))
        self.metallicFactor = Float(GltfPbrShadowPolicy.clampMetallic(Double(metallicFactor)))
        self.baseTransform = baseTransform
        self.normalTransform = normalTransform
        self.mrTransform = mrTransform
    }
}

/// Region terrain composition height ranges and 4-layer detail/PBR metadata.
struct WorldTerrainMetadata: Equatable, Hashable {
    /// Start heights at the 4 region corners in RegionHandshake order (SW, SE, NW, NE).
    var startHeights: [Float]
    /// Height ranges at the 4 region corners in RegionHandshake order (SW, SE, NW, NE).
    var heightRanges: [Float]
    /// Four terrain layers (0 = lowest dirt, 1 = grass, 2 = mountain, 3 = highest rock).
    var layers: [WorldTerrainLayerPbrMetadata]
    /// Region world-space origin X/Y in meters (for deterministic Perlin noise continuity).
    var originX: Double
    var originY: Double
    /// Detail texture repeat count across a 256 m region (SL default 16.0).
    var tileScale: Float

    static let defaultStartHeights: [Float] = [10, 10, 10, 10]
    static let defaultHeightRanges: [Float] = [20, 20, 20, 20]

    static let `default` = WorldTerrainMetadata(
        startHeights: defaultStartHeights,
        heightRanges: defaultHeightRanges,
        layers: Array(repeating: WorldTerrainLayerPbrMetadata(), count: 4),
        originX: 0,
        originY: 0,
        tileScale: 16.0
    )

    init(
        startHeights: [Float] = WorldTerrainMetadata.defaultStartHeights,
        heightRanges: [Float] = WorldTerrainMetadata.defaultHeightRanges,
        layers: [WorldTerrainLayerPbrMetadata] = Array(repeating: WorldTerrainLayerPbrMetadata(), count: 4),
        originX: Double = 0,
        originY: Double = 0,
        tileScale: Float = 16.0
    ) {
        self.startHeights = Self.normalizedCornerArray(startHeights, fallback: 10)
        self.heightRanges = Self.normalizedCornerArray(heightRanges, fallback: 20)
        if layers.count >= 4 {
            self.layers = Array(layers.prefix(4))
        } else {
            self.layers = layers + Array(repeating: WorldTerrainLayerPbrMetadata(), count: 4 - layers.count)
        }
        self.originX = originX.isFinite ? originX : 0
        self.originY = originY.isFinite ? originY : 0
        self.tileScale = (tileScale.isFinite && tileScale > 0) ? tileScale : 16.0
    }

    private static func normalizedCornerArray(_ values: [Float], fallback: Float) -> [Float] {
        var result = Array(values.prefix(4)).map { $0.isFinite ? $0 : fallback }
        while result.count < 4 {
            result.append(result.last ?? fallback)
        }
        return result
    }
}

// MARK: - Terrain Composition Builder (Port of Android TerrainComposition.kt)

/// Deterministic Second Life terrain composition map builder (`LLVLComposition::generateHeights`).
/// Computes composition values in `0...3` from region heights, corner start heights/ranges, and
/// 2D Perlin/turbulence noise, then packs them as RGBA8 bytes (`R = round(value / 3 * 255)`).
enum WorldTerrainCompositionBuilder {
    /// Linear RGB fallback colors for layers 0..3 (dirt, grass, mountain, rock).
    static let fallbackLinearColors: [SIMD3<Float>] = [
        SIMD3<Float>(0.17, 0.11, 0.055),
        SIMD3<Float>(0.088, 0.17, 0.040),
        SIMD3<Float>(0.214, 0.17, 0.133),
        SIMD3<Float>(0.296, 0.275, 0.254),
    ]

    private static let basePerm: [Int] = [
        151, 160, 137, 91, 90, 15, 131, 13, 201, 95, 96, 53, 194, 233, 7, 225, 140, 36, 103, 30, 69, 142, 8, 99, 37, 240, 21, 10, 23,
        190, 6, 148, 247, 120, 234, 75, 0, 26, 197, 62, 94, 252, 219, 203, 117, 35, 11, 32, 57, 177, 33, 88, 237, 149, 56, 87, 174, 20,
        125, 136, 171, 168, 68, 175, 74, 165, 71, 134, 139, 48, 27, 166, 77, 146, 158, 231, 83, 111, 229, 122, 60, 211, 133, 230, 220,
        105, 92, 41, 55, 46, 245, 40, 244, 102, 143, 54, 65, 25, 63, 161, 1, 216, 80, 73, 209, 76, 132, 187, 208, 89, 18, 169, 200, 196,
        135, 130, 116, 188, 159, 86, 164, 100, 109, 198, 173, 186, 3, 64, 52, 217, 226, 250, 124, 123, 5, 202, 38, 147, 118, 126, 255,
        82, 85, 212, 207, 206, 59, 227, 47, 16, 58, 17, 182, 189, 28, 42, 223, 183, 170, 213, 119, 248, 152, 2, 44, 154, 163, 70, 221,
        153, 101, 155, 167, 43, 172, 9, 129, 22, 39, 253, 19, 98, 108, 110, 79, 113, 224, 232, 178, 185, 112, 104, 218, 246, 97, 228,
        251, 34, 242, 193, 238, 210, 144, 12, 191, 179, 162, 241, 81, 51, 145, 235, 249, 14, 239, 107, 49, 192, 214, 31, 181, 199, 106,
        157, 184, 84, 204, 176, 115, 121, 50, 45, 127, 4, 150, 254, 138, 236, 205, 93, 222, 114, 67, 29, 24, 72, 243, 141, 128, 195, 78,
        66, 215, 61, 156, 180,
    ]

    private static let perm: [Int] = basePerm + basePerm

    private static func fade(_ t: Double) -> Double {
        t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
    }

    private static func lerp(_ t: Double, _ a: Double, _ b: Double) -> Double {
        a + t * (b - a)
    }

    private static func grad(_ hash: Int, _ x: Double, _ y: Double) -> Double {
        let h = hash & 7
        let u = h < 4 ? x : y
        let v = h < 4 ? y : x
        return ((h & 1) == 0 ? u : -u) + ((h & 2) == 0 ? v : -v)
    }

    /// Deterministic 2D Perlin noise roughly in `-1...1`.
    static func noise2(_ xIn: Double, _ yIn: Double) -> Double {
        let fx = floor(xIn)
        let fy = floor(yIn)
        let xi = Int(fx) & 255
        let yi = Int(fy) & 255
        let x = xIn - fx
        let y = yIn - fy
        let u = fade(x)
        let v = fade(y)
        let a = perm[xi] + yi
        let b = perm[xi + 1] + yi
        return lerp(
            v,
            lerp(u, grad(perm[a], x, y), grad(perm[b], x - 1.0, y)),
            lerp(u, grad(perm[a + 1], x, y - 1.0), grad(perm[b + 1], x - 1.0, y - 1.0))
        )
    }

    static func turbulence2(_ x: Double, _ y: Double, octaves: Int) -> Double {
        var total = 0.0
        var freq = 1.0
        for _ in 0 ..< max(octaves, 0) {
            total += abs(noise2(x * freq, y * freq)) / freq
            freq *= 2.0
        }
        return total
    }

    private static func bilinear(
        _ sw: Double, _ se: Double, _ nw: Double, _ ne: Double, _ fx: Double, _ fy: Double
    ) -> Double {
        lerp(fy, lerp(fx, sw, se), lerp(fx, nw, ne))
    }

    /// Computes composition values in `0...3` for a `size x size` row-major height grid.
    static func compose(
        heights: [Float],
        size: Int,
        metadata: WorldTerrainMetadata
    ) -> [Float] {
        guard size > 0, heights.count >= size * size else { return [] }
        let count = size * size
        var out = [Float](repeating: 0, count: count)
        let s0 = Double(metadata.startHeights[0])
        let s1 = Double(metadata.startHeights[1])
        let s2 = Double(metadata.startHeights[2])
        let s3 = Double(metadata.startHeights[3])
        let r0 = Double(metadata.heightRanges[0])
        let r1 = Double(metadata.heightRanges[1])
        let r2 = Double(metadata.heightRanges[2])
        let r3 = Double(metadata.heightRanges[3])

        let slopeSq = 1.5 * 1.5
        let xyScaleInv = 1.0 / 4.9215
        let magnitude = 2.0
        let scale = 256.0 / Double(size)

        for j in 0 ..< size {
            let fy = Double(j) / Double(size)
            let y = (metadata.originY + Double(j) * scale) * xyScaleInv
            let rowOffset = j * size
            for i in 0 ..< size {
                let fx = Double(i) / Double(size)
                let x = (metadata.originX + Double(i) * scale) * xyScaleInv
                var t = noise2(x * 0.2222222222, y * 0.2222222222) * 6.5
                t += turbulence2(x, y, octaves: 2) * slopeSq
                let twiddle = t * magnitude
                let start = bilinear(s0, s1, s2, s3, fx, fy)
                let range = max(bilinear(r0, r1, r2, r3, fx, fy), 0.001)
                let idx = rowOffset + i
                let value = ((Double(heights[idx]) + twiddle - start) * 4.0) / range
                out[idx] = Float(min(3.0, max(0.0, value)))
            }
        }
        return out
    }

    /// Packs composition values `0...3` into RGBA8 bytes (`R = G = B = round(v / 3 * 255), A = 255`)
    /// suitable for `create2DRGBA8Texture` / `update2DRGBA8Texture` on `uComposition`.
    static func toRGBA8Bytes(values: [Float]) -> Data {
        var bytes = Data(count: values.count * 4)
        bytes.withUnsafeMutableBytes { raw in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for i in values.indices {
                let v = values[i]
                let scaled = v.isFinite ? (v / 3.0 * 255.0) : 0
                let byte = UInt8(clamping: Int(scaled.rounded()))
                let base = i * 4
                ptr[base] = byte
                ptr[base + 1] = byte
                ptr[base + 2] = byte
                ptr[base + 3] = 255
            }
        }
        return bytes
    }

    /// Resamples linear RGBA8 pixels to `targetWidth x targetHeight` using bilinear filtering so
    /// streamed terrain textures of varying dimensions can be uploaded into a uniform 2D array.
    static func resampleRGBA8(
        source: Data,
        srcWidth: Int,
        srcHeight: Int,
        dstWidth: Int,
        dstHeight: Int
    ) -> Data {
        guard srcWidth > 0, srcHeight > 0, dstWidth > 0, dstHeight > 0,
              source.count >= srcWidth * srcHeight * 4 else {
            return Data(repeating: 255, count: max(dstWidth, 1) * max(dstHeight, 1) * 4)
        }
        if srcWidth == dstWidth && srcHeight == dstHeight {
            return source.prefix(dstWidth * dstHeight * 4)
        }
        var output = Data(count: dstWidth * dstHeight * 4)
        source.withUnsafeBytes { srcRaw in
            output.withUnsafeMutableBytes { dstRaw in
                guard let src = srcRaw.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let dst = dstRaw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                let scaleX = Float(srcWidth) / Float(dstWidth)
                let scaleY = Float(srcHeight) / Float(dstHeight)
                for y in 0 ..< dstHeight {
                    let sy = min(max((Float(y) + 0.5) * scaleY - 0.5, 0), Float(srcHeight - 1))
                    let y0 = Int(floor(sy))
                    let y1 = min(y0 + 1, srcHeight - 1)
                    let fy = sy - Float(y0)
                    for x in 0 ..< dstWidth {
                        let sx = min(max((Float(x) + 0.5) * scaleX - 0.5, 0), Float(srcWidth - 1))
                        let x0 = Int(floor(sx))
                        let x1 = min(x0 + 1, srcWidth - 1)
                        let fx = sx - Float(x0)

                        let i00 = (y0 * srcWidth + x0) * 4
                        let i10 = (y0 * srcWidth + x1) * 4
                        let i01 = (y1 * srcWidth + x0) * 4
                        let i11 = (y1 * srcWidth + x1) * 4
                        let dstIdx = (y * dstWidth + x) * 4

                        let w00 = (1 - fx) * (1 - fy)
                        let w10 = fx * (1 - fy)
                        let w01 = (1 - fx) * fy
                        let w11 = fx * fy

                        for c in 0 ..< 4 {
                            let val = Float(src[i00 + c]) * w00
                                + Float(src[i10 + c]) * w10
                                + Float(src[i01 + c]) * w01
                                + Float(src[i11 + c]) * w11
                            dst[dstIdx + c] = UInt8(clamping: Int(val.rounded()))
                        }
                    }
                }
            }
        }
        return output
    }
}

// MARK: - Thermal & Low Power Mode Throttling Policy

/// Thermal and Low Power Mode budget caps for iOS particles and terrain texture arrays.
struct WorldParticleAndTerrainBudget: Equatable {
    var maxGlobalParticles: Int
    var maxParticlesPerEmitter: Int
    var maxBatches: Int
    var terrainArrayDimension: Int
    var allowParticles: Bool
}

enum WorldParticleThrottlePolicy {
    static let nominalGlobalParticles = 1024
    static let nominalPerEmitterParticles = 256
    static let nominalMaxBatches = 12
    static let nominalTerrainArrayDimension = 512

    static let conservedGlobalParticles = 256
    static let conservedPerEmitterParticles = 64
    static let conservedMaxBatches = 6
    static let conservedTerrainArrayDimension = 256

    static let criticalGlobalParticles = 64
    static let criticalPerEmitterParticles = 16
    static let criticalMaxBatches = 4
    static let criticalTerrainArrayDimension = 256

    /// Computes active particle and terrain array caps from iOS Low Power Mode, thermal state,
    /// and scene phase (`PbrMaterialUnifyPolicy`).
    static func budget(
        lowPowerMode: Bool,
        thermalState: PbrMaterialUnifyPolicy.ThermalState,
        scenePhase: PbrMaterialUnifyPolicy.ScenePhase = .active
    ) -> WorldParticleAndTerrainBudget {
        if scenePhase != .active {
            return WorldParticleAndTerrainBudget(
                maxGlobalParticles: 0,
                maxParticlesPerEmitter: 0,
                maxBatches: 0,
                terrainArrayDimension: conservedTerrainArrayDimension,
                allowParticles: false
            )
        }
        if thermalState == .critical {
            return WorldParticleAndTerrainBudget(
                maxGlobalParticles: criticalGlobalParticles,
                maxParticlesPerEmitter: criticalPerEmitterParticles,
                maxBatches: criticalMaxBatches,
                terrainArrayDimension: criticalTerrainArrayDimension,
                allowParticles: true
            )
        }
        let allowFull = PbrMaterialUnifyPolicy.allowLitBlend(
            lowPowerMode: lowPowerMode,
            thermalState: thermalState
        )
        if !allowFull {
            return WorldParticleAndTerrainBudget(
                maxGlobalParticles: conservedGlobalParticles,
                maxParticlesPerEmitter: conservedPerEmitterParticles,
                maxBatches: conservedMaxBatches,
                terrainArrayDimension: conservedTerrainArrayDimension,
                allowParticles: true
            )
        }
        return WorldParticleAndTerrainBudget(
            maxGlobalParticles: nominalGlobalParticles,
            maxParticlesPerEmitter: nominalPerEmitterParticles,
            maxBatches: nominalMaxBatches,
            terrainArrayDimension: nominalTerrainArrayDimension,
            allowParticles: true
        )
    }
}

// MARK: - Second Life Particle Emitter Specification & CPU Simulator

/// Pure-Swift specification for one active prim particle emitter in the live world scene.
struct WorldParticleEmitterSpec: Equatable {
    static let patternDrop: Int = 0x01
    static let patternExplode: Int = 0x02
    static let patternAngle: Int = 0x04
    static let patternAngleCone: Int = 0x08
    static let patternAngleConeEmpty: Int = 0x10

    // PSYS_PART_* data flags, official llpartdata
    // assignments (Android Particles.kt, pinned
    // 603710f8). 0x200 carries no named flag; the
    // wind/follow-src/target/ribbon/blend-ext bits
    // landed s1920 - only the subset the simulator
    // already consumed was named before.
    static let dataFlagInterpColor: UInt32 = 0x001
    static let dataFlagInterpScale: UInt32 = 0x002
    static let dataFlagBounce: UInt32 = 0x004
    static let dataFlagWind: UInt32 = 0x008
    static let dataFlagFollowSource: UInt32 = 0x010
    static let dataFlagFollowVelocity: UInt32 = 0x020
    static let dataFlagTargetPos: UInt32 = 0x040
    static let dataFlagTargetLinear: UInt32 = 0x080
    static let dataFlagEmissive: UInt32 = 0x100
    static let dataFlagRibbon: UInt32 = 0x400
    static let dataFlagGlow: UInt32 = 0x10000
    static let dataFlagBlendExtension: UInt32 = 0x20000
    static let partFlagObjectRelative: UInt32 = 0x01

    /// Every named PSYS_PART_* flag in bit order;
    /// 0x200 is deliberately absent (unnamed).
    static let allDataFlagsInBitOrder: [UInt32] = [
        dataFlagInterpColor, dataFlagInterpScale,
        dataFlagBounce, dataFlagWind,
        dataFlagFollowSource, dataFlagFollowVelocity,
        dataFlagTargetPos, dataFlagTargetLinear,
        dataFlagEmissive, dataFlagRibbon,
        dataFlagGlow, dataFlagBlendExtension,
    ]

    // PSYS_PART_BF_* blend factors (extended block,
    // gated by dataFlagBlendExtension). 6 and 8 are
    // not valid factors. Decoded into the spec
    // fields below (mirror c1040, Android
    // Particles.kt:219-224).
    static let blendFuncOne: Int = 0
    static let blendFuncZero: Int = 1
    static let blendFuncDestColor: Int = 2
    static let blendFuncSourceColor: Int = 3
    static let blendFuncOneMinusDestColor: Int = 4
    static let blendFuncOneMinusSourceColor: Int = 5
    static let blendFuncSourceAlpha: Int = 7
    static let blendFuncOneMinusSourceAlpha: Int = 9

    static func isValidBlendFunc(_ value: Int) -> Bool {
        switch value {
        case blendFuncOne, blendFuncZero,
             blendFuncDestColor, blendFuncSourceColor,
             blendFuncOneMinusDestColor,
             blendFuncOneMinusSourceColor,
             blendFuncSourceAlpha,
             blendFuncOneMinusSourceAlpha:
            return true
        default:
            return false
        }
    }

    /// Android sanitizeBlendFunc: invalid wire values
    /// fall back, never reach the renderer.
    static func sanitizeBlendFunc(
        _ value: Int, fallback: Int
    ) -> Int {
        isValidBlendFunc(value) ? value : fallback
    }

    /// Packed (source, dest) batching key, Android
    /// packBlendMode: both factors sanitized first.
    static var defaultBlendMode: Int {
        packBlendMode(
            blendFuncSource: blendFuncSourceAlpha,
            blendFuncDest: blendFuncOneMinusSourceAlpha)
    }

    static func packBlendMode(
        blendFuncSource: Int, blendFuncDest: Int
    ) -> Int {
        let src = sanitizeBlendFunc(
            blendFuncSource, fallback: blendFuncSourceAlpha)
        let dst = sanitizeBlendFunc(
            blendFuncDest,
            fallback: blendFuncOneMinusSourceAlpha)
        return (src & 0xFF) | ((dst & 0xFF) << 8)
    }

    static func unpackBlendFuncSource(
        _ blendMode: Int
    ) -> Int {
        sanitizeBlendFunc(
            blendMode & 0xFF, fallback: blendFuncSourceAlpha)
    }

    static func unpackBlendFuncDest(
        _ blendMode: Int
    ) -> Int {
        sanitizeBlendFunc(
            (blendMode >> 8) & 0xFF,
            fallback: blendFuncOneMinusSourceAlpha)
    }

    static let sysSize: UInt32 = 68
    static let legacyBlockSize: Int = 86
    static let maxBlockSize: Int = 98

    var localId: Int64
    var origin: SIMD3<Float>
    var rotation: simd_quatf
    var partFlags: UInt32
    var pattern: Int
    var maxAge: Float
    var startAge: Float
    var innerAngle: Float
    var outerAngle: Float
    var burstRate: Float
    var burstRadius: Float
    var burstSpeedMin: Float
    var burstSpeedMax: Float
    var burstPartCount: Int
    var angularVelocity: SIMD3<Float>
    var partAcceleration: SIMD3<Float>
    /// Particle texture, masked on every write:
    /// a BoM sentinel (or the null UUID) names no
    /// particle texture, so it can never key a
    /// sprite batch or reach fetch/bind however
    /// the spec was built or later mutated
    /// (Android 3ef44567). Blank/invisible stay
    /// real textures.
    var textureId: UUID? {
        didSet {
            textureId = Self.maskedParticleTextureId(textureId)
        }
    }
    var targetId: UUID?
    var dataFlags: UInt32
    var partMaxAge: Float
    var startColor: SIMD4<Float>
    var endColor: SIMD4<Float>
    var startScaleX: Float
    var startScaleY: Float
    var endScaleX: Float
    var endScaleY: Float
    var startGlow: Float
    var endGlow: Float
    /// Extended-block blend factors; invalid values
    /// sanitize to source-alpha / one-minus-source-
    /// alpha on every write, however the spec was
    /// built or later mutated.
    var blendFuncSource: Int {
        didSet {
            blendFuncSource = Self.sanitizeBlendFunc(
                blendFuncSource,
                fallback: Self.blendFuncSourceAlpha)
        }
    }
    var blendFuncDest: Int {
        didSet {
            blendFuncDest = Self.sanitizeBlendFunc(
                blendFuncDest,
                fallback: Self.blendFuncOneMinusSourceAlpha)
        }
    }

    /// Packed batching key for this spec.
    var blendMode: Int {
        Self.packBlendMode(
            blendFuncSource: blendFuncSource,
            blendFuncDest: blendFuncDest)
    }

    /// Particle texture id: nil for a missing,
    /// null, or BoM sentinel id; blank/invisible
    /// and every other id pass through unchanged
    /// (Android 3ef44567 texture rule).
    static func maskedParticleTextureId(
        _ id: UUID?
    ) -> UUID? {
        guard let id, id != FaceAppearance.nullId,
              !AvatarTextureSlots.isBomSentinel(id)
        else { return nil }
        return id
    }

    var interpColor: Bool { (dataFlags & Self.dataFlagInterpColor) != 0 }
    var interpScale: Bool { (dataFlags & Self.dataFlagInterpScale) != 0 }
    var bounce: Bool { (dataFlags & Self.dataFlagBounce) != 0 }
    var wind: Bool { (dataFlags & Self.dataFlagWind) != 0 }
    var followSource: Bool {
        (dataFlags & Self.dataFlagFollowSource) != 0
    }
    var followVelocity: Bool { (dataFlags & Self.dataFlagFollowVelocity) != 0 }
    var targetPos: Bool {
        (dataFlags & Self.dataFlagTargetPos) != 0
    }
    var targetLinear: Bool {
        (dataFlags & Self.dataFlagTargetLinear) != 0
    }
    var isEmissive: Bool { (dataFlags & Self.dataFlagEmissive) != 0 }
    var isRibbon: Bool { (dataFlags & Self.dataFlagRibbon) != 0 }
    var hasBlendExtension: Bool {
        (dataFlags & Self.dataFlagBlendExtension) != 0
    }
    var objectRelative: Bool { (partFlags & Self.partFlagObjectRelative) != 0 }

    init(
        localId: Int64,
        origin: SIMD3<Float> = .zero,
        rotation: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
        partFlags: UInt32 = 0,
        pattern: Int = WorldParticleEmitterSpec.patternExplode,
        maxAge: Float = 0,
        startAge: Float = 0,
        innerAngle: Float = 0,
        outerAngle: Float = 0.5,
        burstRate: Float = 0.1,
        burstRadius: Float = 0,
        burstSpeedMin: Float = 0.5,
        burstSpeedMax: Float = 1.5,
        burstPartCount: Int = 1,
        angularVelocity: SIMD3<Float> = .zero,
        partAcceleration: SIMD3<Float> = .zero,
        textureId: UUID? = nil,
        targetId: UUID? = nil,
        dataFlags: UInt32 = 0,
        partMaxAge: Float = 2.0,
        startColor: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1),
        endColor: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 0),
        startScaleX: Float = 0.25,
        startScaleY: Float = 0.25,
        endScaleX: Float = 0.25,
        endScaleY: Float = 0.25,
        startGlow: Float = 0,
        endGlow: Float = 0,
        blendFuncSource: Int =
            WorldParticleEmitterSpec.blendFuncSourceAlpha,
        blendFuncDest: Int =
            WorldParticleEmitterSpec
                .blendFuncOneMinusSourceAlpha
    ) {
        self.localId = localId
        self.origin = origin
        self.rotation = rotation
        self.partFlags = partFlags
        self.pattern = pattern
        self.maxAge = maxAge
        self.startAge = startAge
        self.innerAngle = innerAngle
        self.outerAngle = outerAngle
        self.burstRate = burstRate
        self.burstRadius = burstRadius
        self.burstSpeedMin = burstSpeedMin
        self.burstSpeedMax = burstSpeedMax
        self.burstPartCount = burstPartCount
        self.angularVelocity = angularVelocity
        self.partAcceleration = partAcceleration
        self.textureId = Self.maskedParticleTextureId(textureId)
        self.targetId = targetId
        self.dataFlags = dataFlags
        self.partMaxAge = partMaxAge
        self.startColor = startColor
        self.endColor = endColor
        self.startScaleX = startScaleX
        self.startScaleY = startScaleY
        self.endScaleX = endScaleX
        self.endScaleY = endScaleY
        self.startGlow = startGlow.isFinite ? min(max(startGlow, 0), 1) : 0
        self.endGlow = endGlow.isFinite ? min(max(endGlow, 0), 1) : 0
        self.blendFuncSource = Self.sanitizeBlendFunc(
            blendFuncSource, fallback: Self.blendFuncSourceAlpha)
        self.blendFuncDest = Self.sanitizeBlendFunc(
            blendFuncDest,
            fallback: Self.blendFuncOneMinusSourceAlpha)
    }

    /// Decodes a Second Life binary PSBlock into a `WorldParticleEmitterSpec`.
    static func parse(
        psBlock data: Data,
        localId: Int64,
        origin: SIMD3<Float>,
        rotation: simd_quatf
    ) -> WorldParticleEmitterSpec? {
        let size = data.count
        guard size >= legacyBlockSize, size <= maxBlockSize else { return nil }
        var cursor = 0

        func readU8() -> UInt8? {
            guard cursor < size else { return nil }
            let v = data[data.startIndex + cursor]
            cursor += 1
            return v
        }
        func readU16() -> UInt16? {
            guard let lo = readU8(), let hi = readU8() else { return nil }
            return UInt16(lo) | (UInt16(hi) << 8)
        }
        func readU32() -> UInt32? {
            guard let lo = readU16(), let hi = readU16() else { return nil }
            return UInt32(lo) | (UInt32(hi) << 16)
        }
        func readFixed(signed: Bool, intBits: Int, fracBits: Int) -> Float? {
            let total = intBits + fracBits + (signed ? 1 : 0)
            let raw: UInt32
            if total <= 8 {
                guard let b = readU8() else { return nil }
                raw = UInt32(b)
            } else if total <= 16 {
                guard let s = readU16() else { return nil }
                raw = UInt32(s)
            } else {
                guard let w = readU32() else { return nil }
                raw = w
            }
            var value = Float(raw) / Float(1 << fracBits)
            if signed {
                value -= Float(1 << intBits)
            }
            return value
        }
        func readUuid(blankIsNil: Bool = true) -> UUID? {
            guard cursor + 16 <= size else { return nil }
            let base = data.startIndex + cursor
            cursor += 16
            let uuid = UUID(uuid: (
                data[base], data[base + 1], data[base + 2], data[base + 3],
                data[base + 4], data[base + 5], data[base + 6], data[base + 7],
                data[base + 8], data[base + 9], data[base + 10], data[base + 11],
                data[base + 12], data[base + 13], data[base + 14], data[base + 15]
            ))
            if uuid == FaceAppearance.nullId
                || (blankIsNil && uuid == FaceAppearance.blankId) {
                return nil
            }
            return uuid
        }

        if size > legacyBlockSize {
            guard readU32() == sysSize else { return nil }
        }
        guard readU32() != nil, // crc ignored
              let partFlags = readU32(),
              let patternByte = readU8(),
              let maxAge = readFixed(signed: false, intBits: 8, fracBits: 8),
              let startAge = readFixed(signed: false, intBits: 8, fracBits: 8),
              let innerAngle = readFixed(signed: false, intBits: 3, fracBits: 5),
              let outerAngle = readFixed(signed: false, intBits: 3, fracBits: 5),
              let burstRate = readFixed(signed: false, intBits: 8, fracBits: 8),
              let burstRadius = readFixed(signed: false, intBits: 8, fracBits: 8),
              let burstSpeedMin = readFixed(signed: false, intBits: 8, fracBits: 8),
              let burstSpeedMax = readFixed(signed: false, intBits: 8, fracBits: 8),
              let burstPartCount = readU8(),
              let avX = readFixed(signed: true, intBits: 8, fracBits: 7),
              let avY = readFixed(signed: true, intBits: 8, fracBits: 7),
              let avZ = readFixed(signed: true, intBits: 8, fracBits: 7),
              let accX = readFixed(signed: true, intBits: 8, fracBits: 7),
              let accY = readFixed(signed: true, intBits: 8, fracBits: 7),
              let accZ = readFixed(signed: true, intBits: 8, fracBits: 7) else {
            return nil
        }
        // Blank/invisible particle textures stay real
        // (Android 3ef44567); a BoM sentinel masks to
        // nil in the spec init above. Target keeps
        // the existing null/blank-to-nil reading.
        let texId = readUuid(blankIsNil: false)
        let targetId = readUuid()
        if size > legacyBlockSize {
            guard readU32() != nil else { return nil }
        }
        guard let dataFlags = readU32(),
              let partMaxAge = readFixed(signed: false, intBits: 8, fracBits: 8),
              let sr = readU8(), let sg = readU8(), let sb = readU8(), let sa = readU8(),
              let er = readU8(), let eg = readU8(), let eb = readU8(), let ea = readU8(),
              let ssx = readFixed(signed: false, intBits: 3, fracBits: 5),
              let ssy = readFixed(signed: false, intBits: 3, fracBits: 5),
              let esx = readFixed(signed: false, intBits: 3, fracBits: 5),
              let esy = readFixed(signed: false, intBits: 3, fracBits: 5) else {
            return nil
        }

        var startGlow: Float = 0
        var endGlow: Float = 0
        if size > legacyBlockSize && (dataFlags & Self.dataFlagGlow) != 0 && (size - cursor) >= 2 {
            if let sgByte = readU8(), let egByte = readU8() {
                startGlow = Float(sgByte) / 255.0
                endGlow = Float(egByte) / 255.0
            }
        }
        // Blend extension follows glow (Android
        // Particles.kt:221): two sanitized factor
        // bytes, only in an extended block carrying
        // the flag with both bytes present; anything
        // else keeps the alpha defaults.
        var blendFuncSource = Self.blendFuncSourceAlpha
        var blendFuncDest = Self.blendFuncOneMinusSourceAlpha
        if size > legacyBlockSize
            && (dataFlags & Self.dataFlagBlendExtension) != 0
            && (size - cursor) >= 2 {
            if let srcByte = readU8(), let dstByte = readU8() {
                blendFuncSource = Self.sanitizeBlendFunc(
                    Int(srcByte),
                    fallback: Self.blendFuncSourceAlpha)
                blendFuncDest = Self.sanitizeBlendFunc(
                    Int(dstByte),
                    fallback: Self.blendFuncOneMinusSourceAlpha)
            }
        }

        return WorldParticleEmitterSpec(
            localId: localId,
            origin: origin,
            rotation: rotation,
            partFlags: partFlags,
            pattern: Int(patternByte),
            maxAge: maxAge,
            startAge: startAge,
            innerAngle: innerAngle,
            outerAngle: outerAngle,
            burstRate: burstRate,
            burstRadius: burstRadius,
            burstSpeedMin: burstSpeedMin,
            burstSpeedMax: burstSpeedMax,
            burstPartCount: Int(burstPartCount),
            angularVelocity: SIMD3<Float>(avX, avY, avZ),
            partAcceleration: SIMD3<Float>(accX, accY, accZ),
            textureId: texId,
            targetId: targetId,
            dataFlags: dataFlags,
            partMaxAge: partMaxAge,
            startColor: SIMD4<Float>(Float(sr) / 255, Float(sg) / 255, Float(sb) / 255, Float(sa) / 255),
            endColor: SIMD4<Float>(Float(er) / 255, Float(eg) / 255, Float(eb) / 255, Float(ea) / 255),
            startScaleX: ssx,
            startScaleY: ssy,
            endScaleX: esx,
            endScaleY: esy,
            startGlow: startGlow,
            endGlow: endGlow,
            blendFuncSource: blendFuncSource,
            blendFuncDest: blendFuncDest
        )
    }
}

/// Pure-Swift IEEE-754 binary16 (HALF4) HDR particle color encoder, scene-irradiance
/// modulator, velocity-aligned billboard basis solver, and soft-depth-fade gate.
enum ParticleHdrEncoder {
    static let particleGlowBloomGain: Float = 2.5
    static let minNonEmissiveIrradiance: Float = 0.08
    static let maxSceneIrradiance: Float = 4.0
    static let velocityAlignEpsilonSq: Float = 1e-6
    static let defaultSoftFadeDistanceMeters: Float = 0.5

    /// Encodes a 32-bit IEEE-754 float into IEEE-754 binary16 (half-precision) bits without
    /// heap allocations. Non-finite inputs are clamped cleanly (`NaN` -> `0.0`, `±Inf` or
    /// overflow -> `±65504.0`).
    static func floatToHalfBits(_ value: Float) -> UInt16 {
        if value.isNaN { return 0 }
        let bits = value.bitPattern
        let sign = UInt16((bits >> 16) & 0x8000)
        let absBits = bits & 0x7FFF_FFFF
        if absBits >= 0x477F_E000 {
            return sign | 0x7BFF
        }
        if absBits < 0x3300_0000 {
            return sign
        }
        let exp = Int(absBits >> 23) - 127
        let mantissa = absBits & 0x007F_FFFF
        if exp < -14 {
            let shift = (-14 - exp) + 13
            let fullMantissa = mantissa | 0x0080_0000
            let roundBit = UInt32(1) << (shift - 1)
            var halfMant = fullMantissa >> shift
            let remainder = fullMantissa & ((UInt32(1) << shift) - 1)
            if remainder > roundBit || (remainder == roundBit && (halfMant & 1) != 0) {
                halfMant += 1
            }
            return sign | UInt16(halfMant & 0x7FFF)
        }
        let halfExp = UInt32(exp + 15)
        var halfMant = mantissa >> 13
        let remainder = mantissa & 0x1FFF
        if remainder > 0x1000 || (remainder == 0x1000 && (halfMant & 1) != 0) {
            halfMant += 1
            if halfMant == 0x400 {
                halfMant = 0
                let nextExp = halfExp + 1
                if nextExp >= 31 {
                    return sign | 0x7BFF
                }
                return sign | UInt16(nextExp << 10)
            }
        }
        return sign | UInt16((halfExp << 10) | halfMant)
    }

    /// Decodes IEEE-754 binary16 bits back to a 32-bit float (used for validation and tests).
    static func halfBitsToFloat(_ bits: UInt16) -> Float {
        let raw = UInt32(bits)
        let sign = (raw & 0x8000) << 16
        let exp = (raw >> 10) & 0x1F
        let mant = raw & 0x03FF
        let floatBits: UInt32
        switch exp {
        case 0:
            if mant == 0 {
                floatBits = sign
            } else {
                var e = -14
                var m = mant
                while (m & 0x0400) == 0 {
                    m <<= 1
                    e -= 1
                }
                m &= 0x03FF
                floatBits = sign | (UInt32(e + 127) << 23) | (m << 13)
            }
        case 31:
            floatBits = sign | 0x7F80_0000 | (mant << 13)
        default:
            floatBits = sign | ((exp - 15 + 127) << 23) | (mant << 13)
        }
        return Float(bitPattern: floatBits)
    }

    /// Converts a single sRGB color channel in `[0, 1]` to linear light.
    static func srgbToLinearChannel(_ c: Float) -> Float {
        let clamped = c.isFinite ? min(max(c, 0), 1) : 0
        if clamped <= 0.04045 {
            return clamped / 12.92
        }
        return Float(pow(Double((clamped + 0.055) / 1.055), 2.4))
    }

    /// Computes linear scene irradiance `(ambient + sun * 0.5)` for non-emissive particle
    /// billboards, clamped to `[minNonEmissiveIrradiance, maxSceneIrradiance]`.
    static func computeSceneIrradiance(
        ambient: SIMD3<Float>,
        lightColor: SIMD3<Float>
    ) -> SIMD3<Float> {
        func channel(_ a: Float, _ l: Float) -> Float {
            let safeA = a.isFinite ? max(a, 0) : 0
            let safeL = l.isFinite ? max(l, 0) : 0
            return min(max(safeA + safeL * 0.5, minNonEmissiveIrradiance), maxSceneIrradiance)
        }
        return SIMD3<Float>(
            channel(ambient.x, lightColor.x),
            channel(ambient.y, lightColor.y),
            channel(ambient.z, lightColor.z)
        )
    }

    /// Computes linear HDR radiance for one particle RGB channel: converts sRGB to linear,
    /// modulates non-emissive particles by scene irradiance, and applies the HDR glow boost.
    static func computeHdrChannel(
        srgb: Float,
        emissive: Bool,
        irradiance: Float,
        glow: Float
    ) -> Float {
        let linear = srgbToLinearChannel(srgb)
        let lit: Float
        if emissive {
            lit = linear
        } else {
            let safeIrr = irradiance.isFinite ? max(irradiance, minNonEmissiveIrradiance) : minNonEmissiveIrradiance
            lit = linear * safeIrr
        }
        let safeGlow = glow.isFinite ? min(max(glow, 0), 1) : 0
        return lit * (1.0 + safeGlow * particleGlowBloomGain)
    }

    /// Resolves the orthonormal quad basis `(rotRight, rotUp)` in the camera plane. When
    /// `followVelocity` is true and the velocity projection onto `(right, up)` exceeds epsilon,
    /// aligns `+Y` (`rotUp`) with the projected velocity vector.
    static func resolveBillboardBasis(
        followVelocity: Bool,
        velocity: SIMD3<Float>,
        right: SIMD3<Float>,
        up: SIMD3<Float>
    ) -> (right: SIMD3<Float>, up: SIMD3<Float>) {
        if followVelocity {
            let projR = simd_dot(velocity, right)
            let projU = simd_dot(velocity, up)
            let lenSq = projR * projR + projU * projU
            if lenSq.isFinite && lenSq > velocityAlignEpsilonSq {
                let invLen = 1.0 / sqrt(lenSq)
                let dirR = projR * invLen
                let dirU = projU * invLen
                let rotR = right * dirU - up * dirR
                let rotU = right * dirR + up * dirU
                return (rotR, rotU)
            }
        }
        return (right, up)
    }

    /// Gates soft-particle depth fade to nominal/non-constrained budgets when a scene depth
    /// texture is available and neither Low Power Mode nor elevated thermal state is active.
    static func shouldEnableSoftDepthFade(
        lowPowerMode: Bool,
        thermalState: PbrMaterialUnifyPolicy.ThermalState,
        hasSceneDepthTexture: Bool
    ) -> Bool {
        hasSceneDepthTexture
            && PbrMaterialUnifyPolicy.allowLitBlend(
                lowPowerMode: lowPowerMode,
                thermalState: thermalState
            )
    }
}

/// Canonical Filament particle blend presets, Android
/// `FilamentParticleBlendPreset`: a compact material
/// set instead of a combinatorial blend matrix.
enum WorldParticleBlendPreset: Equatable {
    case transparent
    case add
    case multiply
    case screen
}

/// Which bundled particle material a batch draws
/// with (session 1922, Android
/// WorldRendererParticleDelegate preset mapping):
/// the blend preset picks the material, so
/// multiply/screen batches no longer fall through
/// to the alpha/add pair. The one iOSretention: an
/// emissive batch on the default alpha pair keeps
/// the additive material it has always drawn with
/// here; every non-default preset wins over the
/// emissive flag, exactly as Android.
enum WorldParticleMaterialSelection: Equatable {
    case particle
    case particleAdd
    case particleMultiply
    case particleScreen

    static func resolve(
        preset: WorldParticleBlendPreset,
        isAdditive: Bool
    ) -> WorldParticleMaterialSelection {
        switch preset {
        case .multiply: return .particleMultiply
        case .screen: return .particleScreen
        case .add: return .particleAdd
        case .transparent:
            return isAdditive ? .particleAdd : .particle
        }
    }

    /// Bundled `.filamat` resource name.
    var materialName: String {
        switch self {
        case .particle: return "particle"
        case .particleAdd: return "particle_add"
        case .particleMultiply:
            return "particle_multiply"
        case .particleScreen: return "particle_screen"
        }
    }
}

/// Grouping key for particle draw batches: one
/// renderable per (additive, packed blendMode,
/// texture), Android `(textureId, blendMode)`
/// batching. Emitters whose extended-block blend
/// factors differ never merge into one draw, even
/// on the same texture. `blendMode` defaults to the
/// alpha pair so pre-blend-ext call sites keep
/// their key.
struct WorldParticleBatchKey: Equatable, Hashable {
    var isAdditive: Bool
    var textureId: UUID?
    var blendMode: Int =
        WorldParticleEmitterSpec.defaultBlendMode

    /// Android `resolveFilamentParticleBlendPreset`:
    /// nearest canonical preset for the packed
    /// (source, dest) pair, independent of the
    /// emissive flag. Invalid factors sanitize via
    /// the unpack helpers, never reach a material.
    var blendPreset: WorldParticleBlendPreset {
        Self.resolveBlendPreset(blendMode: blendMode)
    }

    static func resolveBlendPreset(
        blendMode: Int
    ) -> WorldParticleBlendPreset {
        typealias Spec = WorldParticleEmitterSpec
        let src = Spec.unpackBlendFuncSource(blendMode)
        let dst = Spec.unpackBlendFuncDest(blendMode)
        if dst == Spec.blendFuncOne,
           src == Spec.blendFuncOne
            || src == Spec.blendFuncSourceAlpha
            || src == Spec.blendFuncSourceColor {
            return .add
        }
        if (src == Spec.blendFuncOne
                && dst == Spec.blendFuncOneMinusSourceColor)
            || (src == Spec.blendFuncOneMinusDestColor
                && dst == Spec.blendFuncOne)
            || (src == Spec.blendFuncOneMinusDestColor
                && dst == Spec.blendFuncOneMinusSourceColor)
            || (src == Spec.blendFuncSourceAlpha
                && dst == Spec.blendFuncOneMinusSourceColor) {
            return .screen
        }
        if (src == Spec.blendFuncDestColor
                && dst == Spec.blendFuncZero)
            || (src == Spec.blendFuncZero
                && dst == Spec.blendFuncSourceColor)
            || (src == Spec.blendFuncDestColor
                && dst == Spec.blendFuncOneMinusSourceAlpha)
            || (src == Spec.blendFuncDestColor
                && dst == Spec.blendFuncSourceColor)
            || (src == Spec.blendFuncZero
                && dst == Spec.blendFuncOneMinusSourceAlpha)
            || (src == Spec.blendFuncZero
                && dst == Spec.blendFuncOneMinusSourceColor) {
            return .multiply
        }
        return .transparent
    }
}

/// CPU-built billboard quad batch ready to upload into a 28-byte-stride Filament particle VB.
/// Interleaved vertex format: `float3` position (12 B) + unnormalized `half4` linear HDR RGBA (8 B) + `float2` UV0 (8 B).
struct WorldParticleDrawBatch: Equatable {
    static let vertexStrideBytes: Int = 28
    static let verticesPerQuad: Int = 4
    static let indicesPerQuad: Int = 6

    var key: WorldParticleBatchKey
    var quadCount: Int
    var vertexData: Data

    var indexCount: Int { quadCount * Self.indicesPerQuad }
}

/// Pure-Swift CPU particle simulator for Second Life in-world particle emitters.
final class WorldParticleSimulator {
    private struct LiveParticle {
        var position: SIMD3<Float>
        var velocity: SIMD3<Float>
        var age: Float
    }

    private struct EmitterState {
        var spec: WorldParticleEmitterSpec
        var particles: [LiveParticle]
        var sinceBurst: Float
        var systemAge: Float
        var rngState: UInt64
    }

    private var emitters: [Int64: EmitterState] = [:]
    private(set) var isPaused: Bool = false

    var activeEmitterCount: Int { emitters.count }
    var totalLiveParticleCount: Int {
        emitters.values.reduce(0) { $0 + $1.particles.count }
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
    }

    func reset() {
        emitters.removeAll()
    }

    /// Synchronizes active emitters from a scene snapshot, preserving live particles for
    /// continuing emitters and removing killed emitters.
    func syncEmitters(_ specs: [WorldParticleEmitterSpec], seedBase: UInt64 = 0x9E37_79B9_7F4A_7C15) {
        if specs.isEmpty {
            emitters.removeAll()
            return
        }
        var incomingIds = Set<Int64>()
        incomingIds.reserveCapacity(specs.count)
        for spec in specs {
            incomingIds.insert(spec.localId)
            if var existing = emitters[spec.localId] {
                // Android 9cce216f updateParams: update in
                // place, preserving live particles, burst
                // cadence, and RNG; for finite emitters
                // (maxAge > 0) reset local elapsed
                // systemAge only when maxAge or startAge
                // changes (LLViewerPartSourceScript::
                // unpackPSS). Non-age updates never reset.
                if spec.maxAge > 0
                    && (spec.maxAge != existing.spec.maxAge
                        || spec.startAge
                            != existing.spec.startAge) {
                    existing.systemAge = 0
                }
                existing.spec = spec
                emitters[spec.localId] = existing
            } else {
                let seed = seedBase ^ UInt64(bitPattern: spec.localId &* 0x517C_C1B7_2722_0A95)
                emitters[spec.localId] = EmitterState(
                    spec: spec,
                    particles: [],
                    sinceBurst: 0,
                    systemAge: 0,
                    rngState: seed == 0 ? 1 : seed
                )
            }
        }
        for existingId in Array(emitters.keys) where !incomingIds.contains(existingId) {
            emitters.removeValue(forKey: existingId)
        }
    }

    /// Advances all active emitters by `dt` seconds under the given thermal/LPM `budget`.
    func step(dt: Float, budget: WorldParticleAndTerrainBudget) {
        guard !isPaused, budget.allowParticles, !emitters.isEmpty else { return }
        let safeDt = min(max(dt.isFinite ? dt : 0, 0), 0.1)
        guard safeDt > 0 else { return }

        var globalCount = totalLiveParticleCount
        let sortedIds = emitters.keys.sorted()

        for id in sortedIds {
            guard var state = emitters[id] else { continue }
            let spec = state.spec
            let prevCount = state.particles.count
            state.systemAge += safeDt

            // Android 9cce216f: startAge is elapsed age
            // already spent, not a delay. Infinite
            // emitters (maxAge <= 0) emit immediately
            // whatever startAge says; finite emitters
            // emit while clamped startAge + local
            // elapsed stays within maxAge, so a
            // negative startAge cannot extend life and
            // startAge >= maxAge never emits. Existing
            // particles keep aging out either way.
            let active = spec.maxAge <= 0
                || max(spec.startAge, 0) + state.systemAge
                    <= spec.maxAge
            let effectivePartMaxAge = max(spec.partMaxAge, 0.05)

            // Integrate and expire existing particles first so freed slots are available immediately.
            let acc = spec.objectRelative ? spec.rotation.act(spec.partAcceleration) : spec.partAcceleration
            var kept: [LiveParticle] = []
            kept.reserveCapacity(state.particles.count)
            for var p in state.particles {
                p.age += safeDt
                if p.age > effectivePartMaxAge {
                    continue
                }
                p.velocity += acc * safeDt
                p.position += p.velocity * safeDt
                if spec.bounce && p.position.z < spec.origin.z {
                    p.position.z = spec.origin.z
                    p.velocity.z = -p.velocity.z * 0.5
                }
                kept.append(p)
            }
            globalCount -= (prevCount - kept.count)

            if active && spec.burstPartCount > 0 {
                state.sinceBurst += safeDt
                let rate = max(spec.burstRate, 0.01)
                var burstSteps = 0
                while state.sinceBurst >= rate && burstSteps < 8 {
                    state.sinceBurst -= rate
                    burstSteps += 1
                    for _ in 0 ..< spec.burstPartCount {
                        if kept.count >= budget.maxParticlesPerEmitter || globalCount >= budget.maxGlobalParticles {
                            break
                        }
                        kept.append(Self.spawnParticle(spec: spec, rngState: &state.rngState))
                        globalCount += 1
                    }
                }
            }

            // Trim excess if thermal budget tightened mid-flight.
            if kept.count > budget.maxParticlesPerEmitter {
                let excess = kept.count - budget.maxParticlesPerEmitter
                kept.removeFirst(excess)
                globalCount -= excess
            }

            state.particles = kept
            emitters[id] = state
        }
    }

    /// Builds camera-facing (or velocity-aligned) billboard quad batches grouped by
    /// `(isAdditive, blendMode, textureId)` with linear HDR `HALF4` vertex colors modulated by scene
    /// irradiance and emitter glow. Returns an empty array when no live particles exist.
    func buildBatches(
        cameraPose: WorldEngineCameraPose,
        budget: WorldParticleAndTerrainBudget,
        ambientColor: SIMD3<Float> = SIMD3<Float>(0.35, 0.38, 0.44),
        sunColor: SIMD3<Float> = SIMD3<Float>(1, 1, 1)
    ) -> [WorldParticleDrawBatch] {
        guard budget.allowParticles, !emitters.isEmpty, budget.maxBatches > 0 else { return [] }

        let forwardRaw = cameraPose.center - cameraPose.eye
        let forwardLen = simd_length(forwardRaw)
        let forward = forwardLen > 1e-4 ? (forwardRaw / forwardLen) : SIMD3<Float>(0, 1, 0)
        let rightRaw = simd_cross(forward, cameraPose.up)
        let rightLen = simd_length(rightRaw)
        let right = rightLen > 1e-4 ? (rightRaw / rightLen) : SIMD3<Float>(1, 0, 0)
        let up = simd_normalize(simd_cross(right, forward))
        let irradiance = ParticleHdrEncoder.computeSceneIrradiance(
            ambient: ambientColor,
            lightColor: sunColor
        )

        struct SpriteItem {
            var position: SIMD3<Float>
            var velocity: SIMD3<Float>
            var color: SIMD4<Float>
            var sizeX: Float
            var sizeY: Float
            var glow: Float
            var isEmissive: Bool
            var followVelocity: Bool
        }

        var grouped: [WorldParticleBatchKey: [SpriteItem]] = [:]
        let sortedIds = emitters.keys.sorted()
        for id in sortedIds {
            guard let state = emitters[id], !state.particles.isEmpty else { continue }
            let spec = state.spec
            let key = WorldParticleBatchKey(
                isAdditive: spec.isEmissive,
                textureId: spec.textureId,
                blendMode: spec.blendMode)
            let invMaxAge = 1.0 / max(spec.partMaxAge, 0.05)

            var items = grouped[key] ?? []
            items.reserveCapacity(items.count + state.particles.count)
            for p in state.particles {
                let t = min(max(p.age * invMaxAge, 0), 1)
                let color: SIMD4<Float> = spec.interpColor
                    ? (spec.startColor + (spec.endColor - spec.startColor) * t)
                    : spec.startColor
                let sizeX: Float = spec.interpScale
                    ? (spec.startScaleX + (spec.endScaleX - spec.startScaleX) * t)
                    : spec.startScaleX
                let sizeY: Float = spec.interpScale
                    ? (spec.startScaleY + (spec.endScaleY - spec.startScaleY) * t)
                    : spec.startScaleY
                let glow = spec.startGlow + (spec.endGlow - spec.startGlow) * t
                items.append(SpriteItem(
                    position: p.position,
                    velocity: p.velocity,
                    color: color,
                    sizeX: sizeX,
                    sizeY: sizeY,
                    glow: glow,
                    isEmissive: spec.isEmissive,
                    followVelocity: spec.followVelocity
                ))
            }
            grouped[key] = items
        }

        guard !grouped.isEmpty else { return [] }

        let sortedKeys = grouped.keys.sorted { lhs, rhs in
            if lhs.isAdditive != rhs.isAdditive { return !lhs.isAdditive }
            if lhs.blendMode != rhs.blendMode {
                return lhs.blendMode < rhs.blendMode
            }
            return (lhs.textureId?.uuidString ?? "") < (rhs.textureId?.uuidString ?? "")
        }

        var batches: [WorldParticleDrawBatch] = []
        batches.reserveCapacity(min(sortedKeys.count, budget.maxBatches))

        for key in sortedKeys.prefix(budget.maxBatches) {
            guard let sprites = grouped[key], !sprites.isEmpty else { continue }
            var data = Data()
            data.reserveCapacity(sprites.count * WorldParticleDrawBatch.verticesPerQuad * WorldParticleDrawBatch.vertexStrideBytes)
            var written = 0

            for s in sprites {
                let dist = simd_distance(s.position, cameraPose.eye)
                let nearFade = Self.nearCameraAlphaFactor(distance: dist)
                let alpha = min(max(s.color.w, 0), 1) * nearFade
                if alpha <= 0.004 { continue }

                let hx = min(max(s.sizeX.isFinite ? s.sizeX : 0.1, 0.02), 4.0) * 0.5
                let hy = min(max(s.sizeY.isFinite ? s.sizeY : 0.1, 0.02), 4.0) * 0.5

                let rHalf = ParticleHdrEncoder.floatToHalfBits(
                    ParticleHdrEncoder.computeHdrChannel(
                        srgb: s.color.x,
                        emissive: s.isEmissive,
                        irradiance: irradiance.x,
                        glow: s.glow
                    )
                )
                let gHalf = ParticleHdrEncoder.floatToHalfBits(
                    ParticleHdrEncoder.computeHdrChannel(
                        srgb: s.color.y,
                        emissive: s.isEmissive,
                        irradiance: irradiance.y,
                        glow: s.glow
                    )
                )
                let bHalf = ParticleHdrEncoder.floatToHalfBits(
                    ParticleHdrEncoder.computeHdrChannel(
                        srgb: s.color.z,
                        emissive: s.isEmissive,
                        irradiance: irradiance.z,
                        glow: s.glow
                    )
                )
                let aHalf = ParticleHdrEncoder.floatToHalfBits(alpha)

                let basis = ParticleHdrEncoder.resolveBillboardBasis(
                    followVelocity: s.followVelocity,
                    velocity: s.velocity,
                    right: right,
                    up: up
                )
                let rxH = basis.right * hx
                let uxH = basis.up * hy

                let bl = s.position - rxH - uxH
                let br = s.position + rxH - uxH
                let tr = s.position + rxH + uxH
                let tl = s.position - rxH + uxH

                Self.appendParticleVertex(&data, position: bl, r: rHalf, g: gHalf, b: bHalf, a: aHalf, u: 0, v: 0)
                Self.appendParticleVertex(&data, position: br, r: rHalf, g: gHalf, b: bHalf, a: aHalf, u: 1, v: 0)
                Self.appendParticleVertex(&data, position: tr, r: rHalf, g: gHalf, b: bHalf, a: aHalf, u: 1, v: 1)
                Self.appendParticleVertex(&data, position: tl, r: rHalf, g: gHalf, b: bHalf, a: aHalf, u: 0, v: 1)
                written += 1
            }

            if written > 0 {
                batches.append(WorldParticleDrawBatch(key: key, quadCount: written, vertexData: data))
            }
        }
        return batches
    }

    private static func nearCameraAlphaFactor(distance: Float) -> Float {
        if !distance.isFinite || distance <= 0.15 { return 0 }
        if distance >= 0.75 { return 1 }
        return (distance - 0.15) / 0.60
    }

    private static func nextRandomUnit(_ state: inout UInt64) -> Float {
        // xorshift64* deterministic PRNG
        state ^= state >> 12
        state ^= state << 25
        state ^= state >> 27
        let val = state &* 0x2545_F491_4F6C_DD1D
        return Float(val >> 40) / Float(1 << 24)
    }

    private static func spawnParticle(spec: WorldParticleEmitterSpec, rngState: inout UInt64) -> LiveParticle {
        let speed = spec.burstSpeedMin + nextRandomUnit(&rngState) * (spec.burstSpeedMax - spec.burstSpeedMin)
        var dir: SIMD3<Float>
        switch spec.pattern {
        case WorldParticleEmitterSpec.patternExplode, WorldParticleEmitterSpec.patternAngleConeEmpty:
            dir = randomUnitVector(&rngState)
        case WorldParticleEmitterSpec.patternAngle, WorldParticleEmitterSpec.patternAngleCone:
            dir = randomConeVector(inner: spec.innerAngle, outer: spec.outerAngle, rngState: &rngState)
        default:
            dir = .zero
        }
        if spec.objectRelative || spec.pattern != WorldParticleEmitterSpec.patternExplode {
            dir = spec.rotation.act(dir)
        }
        let offset = dir * spec.burstRadius
        return LiveParticle(
            position: spec.origin + offset,
            velocity: dir * speed,
            age: 0
        )
    }

    private static func randomUnitVector(_ rngState: inout UInt64) -> SIMD3<Float> {
        let z = nextRandomUnit(&rngState) * 2.0 - 1.0
        let phi = nextRandomUnit(&rngState) * 2.0 * Float.pi
        let r = sqrt(max(1.0 - z * z, 0))
        return SIMD3<Float>(r * cos(phi), r * sin(phi), z)
    }

    private static func randomConeVector(inner: Float, outer: Float, rngState: inout UInt64) -> SIMD3<Float> {
        let lo = min(inner, outer)
        let hi = max(inner, outer)
        let theta = lo + nextRandomUnit(&rngState) * max(hi - lo, 0)
        let phi = nextRandomUnit(&rngState) * 2.0 * Float.pi
        let s = sin(theta)
        return SIMD3<Float>(s * cos(phi), s * sin(phi), cos(theta))
    }

    private static func appendParticleVertex(
        _ data: inout Data,
        position: SIMD3<Float>,
        r: UInt16,
        g: UInt16,
        b: UInt16,
        a: UInt16,
        u: Float,
        v: Float
    ) {
        var px = position.x
        var py = position.y
        var pz = position.z
        var hr = r.littleEndian
        var hg = g.littleEndian
        var hb = b.littleEndian
        var ha = a.littleEndian
        var fu = u
        var fv = v
        withUnsafeBytes(of: &px) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &py) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &pz) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &hr) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &hg) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &hb) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &ha) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &fu) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &fv) { data.append(contentsOf: $0) }
    }
}
