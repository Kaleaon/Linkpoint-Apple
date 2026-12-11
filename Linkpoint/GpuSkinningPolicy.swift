// Linkpoint for iOS — GPU skinning eligibility / compaction
// (mirror cycle 429, STAGED).
//
// Swift translation of Android PR #73 merge
// bc125f746fff99584c5265a09986681705402681 ("Enable GPU skinning
// for alpha/BoM/fullbright/Bento meshes and eliminate dynamic
// vertex buffer churn", 19 files), read exactly from the pinned
// commit JSON beside this file (PAT gh.py GET, GH_LIMIT=1000000,
// STATUS 200) plus shouldHideTransparentFace /
// canUseOpaqueGpuSkinning read at the same commit. Landing
// BLOCKED on s896 flag — staged only, not landed to
// Kaleaon/Linkpoint-Apple. No Xcode here — Apple proof pending,
// UNVERIFIED-ON-APPLE.
//
// iOS parameters (translation, never Android/macOS copy):
// Swift/SwiftUI, Filament on Metal, base iosArm64 /
// iosSimulatorArm64 XCFramework; touch, single-window, safe
// areas owned by shell. The GLES leg of PR73 (ES3 cap 56 / ES2
// cap 24, GlesWorldRenderer compaction wiring) is Android-only;
// what travels is the intent: per-face joint compaction under a
// backend bone cap, variant-complete skinned materials so
// alpha/BoM/fullbright faces no longer force CPU skinning, and
// zero steady-state dynamic vertex-buffer allocation. Filament
// on Metal takes the same .mat sources (boneIndices/boneWeights
// attributes, object vertex domain); the bone cap that binds
// here is Filament's 255 (ubyte indices), so compaction is a
// no-op fast path until a lower Metal uniform cap is measured —
// the policy keeps maxBones a parameter, exactly as core does.
//
// Honest scope: the iOS shell has no avatar renderer surface
// yet (no RenderableManager/setBones/MeshFace in app sources at
// staging), so this is contract-only: pure policy + cache keys
// + buffer-pair allocator model. Core AvatarRig +109
// (compactFaceJoints/flattenCompactedPalette) is a base
// candidate; U-67 is in flight, base untouched — this file
// mirrors the contract so the shell is ready when it lands.

import Foundation

public enum GpuSkinningPolicy {

    // MARK: - Material variants (PR73 .mat additions)

    /// Skinned material variants. Raw values are the Filament
    /// material names Android ships; iOS compiles the same .mat
    /// sources for Metal at landing (G-429-2).
    public enum Variant: String, Equatable {
        /// Pre-existing opaque lit skinned material.
        case litSkinned = "prim_lit_skinned"
        /// New: lit, masked blending, maskThreshold 0.5 default,
        /// requires uv0/tangents/boneIndices/boneWeights,
        /// vertexDomain object. Alpha-cutout, BoM cutout, PBR
        /// MASK, hidden faces (cutoff 1.0).
        case litSkinnedMask = "prim_lit_skinned_mask"
        /// New: unlit, transparent blending, depthWrite false,
        /// same requires/domain. Alpha-blended and fullbright
        /// rigged faces; uFullbright mixes light to 1.
        case unlitSkinned = "prim_unlit_skinned"
        /// Hidden face: litSkinnedMask with INVISIBLE_APPEARANCE
        /// and cutoff 1.0 (Android shader path "hidden").
        case hidden = "hidden"
    }

    public enum AlphaMode: Equatable {
        case opaque, mask, blend
    }

    /// Default alpha-cutoff for masked skinned faces (Android
    /// faceLitSkinnedMasked default; PBR alphaCutoff overrides).
    public static let defaultMaskCutoff: Float = 0.5
    /// Cutoff that discards every fragment (hidden faces).
    public static let hiddenCutoff: Float = 1.0
    /// Filament bone-index ceiling: indices are ubyte, palette
    /// count must be in 1...255 (canUseOpaqueGpuSkinning).
    public static let filamentMaxBones = 255
    /// Dynamic vertex stride: position 12 + tangent quat
    /// (4 x int16) 8 + uv 8.
    public static let dynamicStride = 28
    /// Skin attribute stride: bone indices 4 x ubyte + weights
    /// 4 x float32.
    public static let skinStride = 20

    // MARK: - Hidden-face rule (pre-existing, pinned at bc125f74)

    public static func shouldHideTransparentFace(
        hud: Bool,
        isInvisibleTexture: Bool,
        alpha: Float,
        isBom: Bool,
        pbrAlphaMode: AlphaMode?,
        textureFullyTransparent: Bool = false
    ) -> Bool {
        if hud { return false }
        if isInvisibleTexture { return true }
        if pbrAlphaMode == .opaque { return false }
        if alpha <= 0.01 { return true }
        return !isBom && textureFullyTransparent
    }

    // MARK: - Eligibility (WorldRenderOptimization, PR73)

    /// The skinned variant a rigged face needs, in Android's
    /// exact decision order. A face falls back to CPU skinning
    /// only when that variant's shader failed to compile / is
    /// unavailable — alpha, BoM, fullbright, hidden and PBR
    /// MASK/BLEND no longer force CPU by themselves.
    public static func requiredVariant(
        fullbright: Bool,
        alpha: Float,
        isInvisible: Bool,
        isBom: Bool,
        textureHasAlpha: Bool,
        textureFullyTransparent: Bool,
        alphaMode: AlphaMode? = nil,
        glow: Float = 0
    ) -> Variant {
        let hidden = shouldHideTransparentFace(
            hud: false,
            isInvisibleTexture: isInvisible,
            alpha: alpha,
            isBom: isBom,
            pbrAlphaMode: alphaMode,
            textureFullyTransparent: textureFullyTransparent
        )
        if hidden { return .hidden }
        if isBom {
            let pbrOpaque = alphaMode == .opaque
            if !pbrOpaque && alpha < 0.99 { return .unlitSkinned }
            if textureHasAlpha && !textureFullyTransparent {
                return .litSkinnedMask
            }
            return .litSkinned
        }
        if fullbright { return .unlitSkinned }
        switch alphaMode ?? .opaque {
        case .mask:
            return glow > 0 ? .unlitSkinned : .litSkinnedMask
        case .blend:
            return .unlitSkinned
        case .opaque:
            return (alpha < 0.99 || textureHasAlpha)
                ? .unlitSkinned : .litSkinned
        }
    }

    /// Exact mirror of faceRequiresCpuSkinning: CPU only when
    /// the needed variant is unavailable. Note the BoM branch
    /// precedes fullbright, as on Android — a fullbright BoM
    /// face with no alpha stays lit-skinned.
    public static func faceRequiresCpuSkinning(
        fullbright: Bool,
        alpha: Float,
        isInvisible: Bool,
        isBom: Bool,
        textureHasAlpha: Bool,
        textureFullyTransparent: Bool,
        alphaMode: AlphaMode? = nil,
        glow: Float = 0,
        hasMaskedSkinnedShader: Bool = true,
        hasUnlitSkinnedShader: Bool = true
    ) -> Bool {
        switch requiredVariant(
            fullbright: fullbright, alpha: alpha,
            isInvisible: isInvisible, isBom: isBom,
            textureHasAlpha: textureHasAlpha,
            textureFullyTransparent: textureFullyTransparent,
            alphaMode: alphaMode, glow: glow
        ) {
        case .hidden, .litSkinnedMask:
            return !hasMaskedSkinnedShader
        case .unlitSkinned:
            return !hasUnlitSkinnedShader
        case .litSkinned:
            return false
        }
    }

    /// Whole-mesh opaque GPU gate (pre-existing, pinned):
    /// boneCount in 1...255, all faces rigged, none CPU-bound.
    public static func canUseOpaqueGpuSkinning(
        gpuSkinningEnabled: Bool,
        materialReady: Bool,
        cpuSkinRequired: Bool,
        boneCount: Int,
        allFacesRigged: Bool,
        anyFaceRequiresCpu: Bool
    ) -> Bool {
        gpuSkinningEnabled && materialReady && !cpuSkinRequired
            && (1...filamentMaxBones).contains(boneCount)
            && allFacesRigged && !anyFaceRequiresCpu
    }

    // MARK: - Per-face joint compaction (core AvatarRig +109)

    public struct CompactedFace: Equatable {
        /// Remapped joint indices, 4 per vertex, into
        /// 0..<activeJointIndices.count.
        public let remappedJoints: [Int]
        /// Original joint indices in first-weighted-use order.
        public let activeJointIndices: [Int]
        public var boneCount: Int { activeJointIndices.count }
    }

    /// Compact a face's weighted joints into a contiguous local
    /// palette so a Bento face in a >cap skeleton still GPU-
    /// skins when the face itself references at most maxBones
    /// distinct joints. Nil (CPU fallback for that face) when
    /// unrigged/short arrays, skinJointCount <= 0, maxBones
    /// <= 0, vertexCount <= 0, or distinct weighted joints
    /// exceed maxBones. Weights <= 1e-6 and out-of-range joints
    /// are ignored; a face with no weighted joints compacts to
    /// the single joint 0. Remapped slots for ignored entries
    /// are 0. Exact Android semantics, incl. first-use order.
    public static func compactFaceJoints(
        joints: [Int]?,
        weights: [Float]?,
        vertexCount: Int,
        skinJointCount: Int,
        maxBones: Int
    ) -> CompactedFace? {
        guard let joints, let weights else { return nil }
        if skinJointCount <= 0 || maxBones <= 0 || vertexCount <= 0 {
            return nil
        }
        if joints.count < vertexCount * 4
            || weights.count < vertexCount * 4 { return nil }

        var oldToNew = [Int](repeating: -1, count: skinJointCount)
        var active: [Int] = []
        active.reserveCapacity(min(skinJointCount, maxBones))

        for v in 0..<vertexCount {
            let base = v * 4
            for k in 0..<4 {
                if weights[base + k] <= 1e-6 { continue }
                let orig = joints[base + k]
                if orig < 0 || orig >= skinJointCount { continue }
                if oldToNew[orig] < 0 {
                    if active.count >= maxBones { return nil }
                    oldToNew[orig] = active.count
                    active.append(orig)
                }
            }
        }
        if active.isEmpty {
            oldToNew[0] = 0
            active = [0]
        }

        var remapped = [Int](repeating: 0, count: joints.count)
        for v in 0..<vertexCount {
            let base = v * 4
            for k in 0..<4 {
                if weights[base + k] > 1e-6 {
                    let orig = joints[base + k]
                    if orig >= 0 && orig < skinJointCount
                        && oldToNew[orig] >= 0 {
                        remapped[base + k] = oldToNew[orig]
                    }
                }
            }
        }
        return CompactedFace(
            remappedJoints: remapped, activeJointIndices: active)
    }

    /// Gather active joints from a full palette (16 column-major
    /// floats each) into a contiguous array. Reuses scratch when
    /// it is large enough (returned as-is, possibly longer than
    /// needed — Android semantics); out-of-range active indices
    /// leave the destination slot untouched.
    public static func flattenCompactedPalette(
        fullPalette: [[Float]],
        activeJointIndices: [Int],
        scratch: [Float]? = nil
    ) -> [Float] {
        let needed = activeJointIndices.count * 16
        var dst: [Float]
        if let scratch, scratch.count >= needed {
            dst = scratch
        } else {
            dst = [Float](repeating: 0, count: needed)
        }
        for (i, srcIdx) in activeJointIndices.enumerated() {
            if srcIdx >= 0 && srcIdx < fullPalette.count {
                let src = fullPalette[srcIdx]
                for j in 0..<min(16, src.count) {
                    dst[i * 16 + j] = src[j]
                }
            }
        }
        return dst
    }

    // MARK: - Dynamic vertex-buffer churn elimination

    /// Model of GpuFace.nextDynamicVertexBuffer: two persistent
    /// buffers alternate (xor 1) so async uploads never race
    /// the next frame's CPU write; both reallocate only when
    /// absent or undersized, resetting the alternation.
    /// Steady state = zero allocations. The iOS landing backs
    /// slots with MTLBuffer / Filament BufferObject storage;
    /// this policy pins slot choice + allocation counting.
    public final class DynamicBufferPair {
        public private(set) var capacities: [Int]? = nil
        public private(set) var allocationCount = 0
        private var nextIndex = 0

        public init() {}

        /// Returns the slot to write this frame.
        @discardableResult
        public func next(byteCount: Int) -> Int {
            if capacities == nil || capacities![0] < byteCount {
                capacities = [byteCount, byteCount]
                allocationCount += 2
                nextIndex = 0
            }
            let slot = nextIndex
            nextIndex ^= 1
            return slot
        }

        /// GpuFace.destroy drops the pair.
        public func destroy() {
            capacities = nil
            nextIndex = 0
        }
    }

    // MARK: - Cache keys (MaterialCacheKeys / SharedGeometryKey)

    /// Lit skinned instance key; PR73 adds masked + cutoff so
    /// masked and opaque instances never collide. Remaining
    /// fields mirror Android's data class exactly (exact Float
    /// equality, texture identity as native handle).
    public struct LitSkinnedKey: Hashable {
        public var masked: Bool = false
        public var cutoff: Float = 0
        public var glow: Float
        public var colorR: Float
        public var colorG: Float
        public var colorB: Float
        public var colorA: Float
        public var textureNative: Int64
        public var repeatU: Float
        public var repeatV: Float
        public var offsetU: Float
        public var offsetV: Float
        public var rotation: Float
        public var roughness: Float
        public var metallic: Float
        public var baseColorR: Float
        public var baseColorG: Float
        public var baseColorB: Float
        public var baseColorA: Float
        public var emissiveR: Float
        public var emissiveG: Float
        public var emissiveB: Float
        public var normalNative: Int64
        public var mrNative: Int64
        public var emissiveNative: Int64
        public var doubleSided: Bool
    }

    /// New in PR73: unlit skinned instance key (fullbright is
    /// part of identity; no PBR fields).
    public struct UnlitSkinnedKey: Hashable {
        public var colorR: Float
        public var colorG: Float
        public var colorB: Float
        public var colorA: Float
        public var glow: Float
        public var fullbright: Bool
        public var textureNative: Int64
        public var repeatU: Float
        public var repeatV: Float
        public var offsetU: Float
        public var offsetV: Float
        public var rotation: Float
        public var doubleSided: Bool
    }

    /// Shared rigged-geometry key; PR73 adds maxBonesLimit
    /// (default 255 = Filament) so geometry compacted for a
    /// lower cap never serves a higher-cap request or vice
    /// versa. On iOS the limit stays 255 unless a Metal cap is
    /// measured lower.
    public struct RiggedGeometryKey: Hashable {
        public var assetID: UUID
        public var lod: String
        public var maxBoneIndex: Int
        public var maxBonesLimit: Int = 255
    }
}
