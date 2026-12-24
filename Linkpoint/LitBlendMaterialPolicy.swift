// Linkpoint for iOS — lit transparent blend PBR material policy
// (mirror cycle 519; staged behind Apple session 1170's lock,
// landed in cycle 520 once s1170/s1171 completed).
//
// Swift translation of Android PR #392, merge
// c4e8460f4aa1da2d3ee6bfca51ba1e86a6159d8c (head
// ad872d78150ab25c9401f892b96bda847a24210f, base
// 4d6b9f65d89ce55e1e03776508bd6e72abe76e0c, 16 files
// +709/-53), read exactly via PAT gh.py (GH_LIMIT=1000000).
// Non-fullbright AlphaMode.BLEND faces (glass, tinted windows,
// translucent hair/garments) route to lit transparent PBR
// materials (prim_lit_blend / prim_lit_skinned_blend) instead
// of unlit prim_blend, receiving IBL, normal maps, directional
// + projector light, analytic amblit and underwater fog, with
// a Battery Saver / CONSERVE-tier fallback to unlit.
//
// iOS parameters (translation, never Android/macOS copy):
// Swift/SwiftUI, Filament on Metal, base iosArm64 /
// iosSimulatorArm64 XCFramework; touch, single-window, safe
// areas owned by the shell, strict lifecycle. The .mat /
// .filamat assets and live Filament wiring are NOT in this
// slice (catch-up G-519-1: compile prim_lit_blend[.mat] +
// prim_lit_skinned_blend for Metal, register core/optional
// materials, bounded caches, fog/refog, destroy); this file
// is the pure routing/descriptor contract the shell binds to.
// UNVERIFIED-ON-APPLE (no Xcode; Appetize owed on landing).
//
// Credited prior work, not duplicated: GpuSkinningPolicy
// (cycle 429 — AlphaMode, skinned variants, cache keys; its
// .blend -> unlitSkinned routing is superseded by this policy
// when lit blend is allowed, see requiredSkinnedVariant),
// GltfPbrShadowPolicy (AlphaMode/cutoff), TextureEntry
// (fullbright/glow decode), FilamentRenderPolicy /
// MaterialBundlePolicy (material registration), cycle 514-516
// SSAO/AA/SSR battery+throttle gate precedent.
//
// Defects in the origin not copied: (1) transparency parsing
// silently defaulted unknown values and did not trim — here
// unknown is reported via `recognized`; (2) non-finite
// glow/alpha relied on comparison fallthrough — here inputs
// are sanitized explicitly with the same outcomes; (3) alpha
// multiplication was unclamped — effective/premultiplied
// values clamp to 0...1.

import Foundation

public enum LitBlendMaterialPolicy {
    public typealias AlphaMode = GpuSkinningPolicy.AlphaMode

    // MARK: - Lit variant (Materials.LitMaterial.litVariant)

    public enum LitVariant: Equatable {
        case unlit, opaque, masked, blend
    }

    /// Android decision order exactly: fullbright always
    /// unlit; MASK glows route unlit (llface.cpp:1192-1194,
    /// alpha list llvovolume.cpp:5972-5994), else masked;
    /// BLEND is lit-blend iff allowed, else unlit; OPAQUE is
    /// lit only when not blended and color alpha >= 0.99.
    public static func litVariant(
        fullbright: Bool,
        blend: Bool,
        alphaMode: AlphaMode = .opaque,
        colorAlpha: Float = 1,
        glow: Float = 0,
        allowLitBlend: Bool = true
    ) -> LitVariant {
        if fullbright { return .unlit }
        switch alphaMode {
        case .mask:
            return sanitizedGlow(glow) > 0 ? .unlit : .masked
        case .blend:
            return allowLitBlend ? .blend : .unlit
        case .opaque:
            return (!blend && sanitizedAlpha(colorAlpha) >= 0.99)
                ? .opaque : .unlit
        }
    }

    // MARK: - Face shader selection (WorldRenderOptimization)

    public enum ResolvedAlphaKind: Equatable {
        case hidden, opaque, mask, blend
        public var isBlended: Bool { self == .blend }
    }

    public enum FaceShader: String, Equatable {
        case hidden = "hidden"
        case opaqueLit = "prim_lit"
        case maskedLit = "prim_lit_mask"
        case blendLit = "prim_lit_blend"
        case unlitOpaque = "prim"
        case unlitBlend = "prim_blend"

        /// GPU-skinned counterpart material name.
        public var skinnedMaterialName: String {
            switch self {
            case .hidden, .maskedLit: return "prim_lit_skinned_mask"
            case .opaqueLit: return "prim_lit_skinned"
            case .blendLit: return "prim_lit_skinned_blend"
            case .unlitOpaque, .unlitBlend: return "prim_unlit_skinned"
            }
        }

        public var isTransparent: Bool {
            self == .blendLit || self == .unlitBlend
        }
    }

    /// HUD always unlit; HIDDEN masked-discard; BLEND lit iff
    /// not fullbright and allowed, else unlit blend.
    public static func selectFaceShader(
        resolvedAlpha: ResolvedAlphaKind,
        fullbright: Bool,
        glow: Float = 0,
        hud: Bool = false,
        allowLitBlend: Bool = true
    ) -> FaceShader {
        if hud {
            return resolvedAlpha.isBlended ? .unlitBlend : .unlitOpaque
        }
        switch resolvedAlpha {
        case .hidden:
            return .hidden
        case .opaque:
            return fullbright ? .unlitOpaque : .opaqueLit
        case .mask:
            return (fullbright || sanitizedGlow(glow) > 0)
                ? .unlitBlend : .maskedLit
        case .blend:
            return (!fullbright && allowLitBlend)
                ? .blendLit : .unlitBlend
        }
    }

    /// CPU skinning only when the needed skinned variant is
    /// unavailable; blend-lit may fall back to the unlit
    /// skinned material on GPU (PR #392 exactly).
    public static func faceRequiresCpuSkinning(
        shader: FaceShader,
        hasMaskedSkinnedShader: Bool = true,
        hasBlendSkinnedShader: Bool = true,
        hasUnlitSkinnedShader: Bool = true
    ) -> Bool {
        switch shader {
        case .hidden, .maskedLit: return !hasMaskedSkinnedShader
        case .blendLit:
            return !hasBlendSkinnedShader && !hasUnlitSkinnedShader
        case .unlitOpaque, .unlitBlend: return !hasUnlitSkinnedShader
        case .opaqueLit: return false
        }
    }

    /// Skinned variant name for a rigged face, superseding
    /// GpuSkinningPolicy's blend -> unlitSkinned when lit
    /// blend is allowed and the face is not fullbright.
    public static func requiredSkinnedMaterialName(
        alphaMode: AlphaMode,
        fullbright: Bool,
        allowLitBlend: Bool = true
    ) -> String {
        if alphaMode == .blend && !fullbright && allowLitBlend {
            return FaceShader.blendLit.skinnedMaterialName
        }
        return selectFaceShader(
            resolvedAlpha: alphaMode == .blend ? .blend
                : (alphaMode == .mask ? .mask : .opaque),
            fullbright: fullbright,
            allowLitBlend: allowLitBlend
        ).skinnedMaterialName
    }

    // MARK: - Allow gate (WorldRenderer.isLitBlendAllowed)

    public enum FallbackReason: Equatable {
        case none, lowPowerMode, conserveTier, thermalThrottled
    }

    public struct AllowDecision: Equatable {
        public let allowed: Bool
        public let reason: FallbackReason
    }

    /// Android: !batterySaver && tier != CONSERVE. iOS
    /// translation: Low Power Mode is the battery-saver
    /// analogue; thermal throttling (serious/critical, shell
    /// supplies the Bool) joins the same coherent gate as
    /// cycles 514-516, reason-only difference. Fragment
    /// overdraw is the cost being shed; the face still draws,
    /// unlit — never hidden.
    public static func allowLitBlend(
        lowPowerMode: Bool,
        conserveTier: Bool,
        thermalThrottled: Bool = false
    ) -> AllowDecision {
        if lowPowerMode {
            return AllowDecision(allowed: false, reason: .lowPowerMode)
        }
        if conserveTier {
            return AllowDecision(allowed: false, reason: .conserveTier)
        }
        if thermalThrottled {
            return AllowDecision(
                allowed: false, reason: .thermalThrottled
            )
        }
        return AllowDecision(allowed: true, reason: .none)
    }

    /// Resync tracking: re-apply face materials only when the
    /// allow state flipped under a blend-path face. Faces on
    /// the unlit Highlight Transparent diagnostic path do not
    /// depend on allowLitBlend and never rebind for it
    /// (Android 001ba9a6 shouldRebindForBlendTierChange).
    public static func needsResync(
        appliedAllowLitBlend: Bool,
        currentAllowLitBlend: Bool,
        appliedShaderPath: String
    ) -> Bool {
        appliedAllowLitBlend != currentAllowLitBlend
            && appliedShaderPath != highlightTransparentShaderPath
            && isBlendShaderPath(appliedShaderPath)
    }

    // MARK: - Blend-path recognition / priority / camera

    /// Unlit Highlight Transparent diagnostic shader path
    /// (Android 001ba9a6 SHADER_PATH_PRIM_BLEND_HIGHLIGHT).
    public static let highlightTransparentShaderPath =
        "prim_blend_highlight"

    /// Blend paths include the highlight diagnostic path, so
    /// highlighted entities take transparent priority and
    /// non-caster water masks like any other blend entity.
    public static func isBlendShaderPath(_ path: String) -> Bool {
        path == "prim_blend" || path == "prim_lit_blend"
            || path == "prim_lit_skinned_blend"
            || path == highlightTransparentShaderPath
    }

    /// Camera-inside-alpha hide set (PR #392): only the
    /// non-skinned blend paths, optionally with "hidden";
    /// at least one blend path must be present.
    public static func cameraInsideShouldHide(
        shaderPaths: [String]
    ) -> Bool {
        let blendPaths: Set<String> = ["prim_blend", "prim_lit_blend"]
        guard shaderPaths.allSatisfy({
            blendPaths.contains($0) || $0 == "hidden"
        }) else { return false }
        return shaderPaths.contains { blendPaths.contains($0) }
    }

    /// Blend-lit faces take transparent render priority
    /// (PRIORITY_TRANSPARENT_AND_PARTICLES on Android).
    public static func usesTransparentPriority(
        shaderPath: String
    ) -> Bool {
        isBlendShaderPath(shaderPath)
    }

    // MARK: - Highlight Transparent (Android 001ba9a6)

    /// Unified highlight predicate for the Highlight
    /// Transparent debug pass, so the cache check and bind
    /// step resolve eligibility identically through
    /// selectFaceShader without per-frame material churn.
    /// The caller supplies the resolved alpha kind (iOS has
    /// no AlphaResolver in this policy; resolution stays
    /// with the renderer). HUD and mirror probes never
    /// highlight; a translucent face alpha always does;
    /// hidden and blend shaders highlight, opaque and
    /// masked do not (fullbright MASK routes to unlit
    /// blend in selectFaceShader, so it highlights).
    public static func shouldHighlightTransparentFace(
        highlightTransparent: Bool,
        hud: Bool = false,
        isMirror: Bool = false,
        faceAlpha: Float = 1,
        resolvedAlpha: ResolvedAlphaKind,
        fullbright: Bool = false,
        glow: Float = 0,
        allowLitBlend: Bool = true
    ) -> Bool {
        if !highlightTransparent || hud || isMirror {
            return false
        }
        if faceAlpha < 0.99 {
            return true
        }
        switch selectFaceShader(
            resolvedAlpha: resolvedAlpha,
            fullbright: fullbright,
            glow: glow,
            hud: false,
            allowLitBlend: allowLitBlend
        ) {
        case .hidden, .blendLit, .unlitBlend:
            return true
        case .opaqueLit, .maskedLit, .unlitOpaque:
            return false
        }
    }

    /// Entity render priority class (Android
    /// FilamentRenderPolicy priority constants, as a class
    /// so no numeric value is invented on iOS).
    public enum EntityRenderPriority: Equatable {
        case opaqueWorld
        case transparentAndParticles
    }

    /// Water-reflection caster ownership for an entity.
    /// Mirror probes preserve their dedicated mirror layer
    /// ownership instead of taking a caster mask.
    public enum WaterCasterOwnership: Equatable {
        case caster
        case nonCaster
        case preserveMirrorOwnership
    }

    public struct EntityBlendRenderState: Equatable {
        public let hasBlend: Bool
        public let allBlend: Bool
        public let priority: EntityRenderPriority
        public let waterCaster: WaterCasterOwnership
    }

    /// Entity priority and water caster ownership from the
    /// applied per-face shader paths. Any blend face (the
    /// highlight path included) takes transparent priority;
    /// only an all-blend entity leaves the water caster
    /// set; an empty path list is opaque caster.
    public static func resolveEntityBlendRenderState(
        shaderPaths: [String],
        isMirror: Bool = false
    ) -> EntityBlendRenderState {
        var hasBlend = false
        var allBlend = !shaderPaths.isEmpty
        for path in shaderPaths {
            if isBlendShaderPath(path) {
                hasBlend = true
            } else {
                allBlend = false
            }
        }
        let waterCaster: WaterCasterOwnership
        if isMirror {
            waterCaster = .preserveMirrorOwnership
        } else if allBlend {
            waterCaster = .nonCaster
        } else {
            waterCaster = .caster
        }
        return EntityBlendRenderState(
            hasBlend: hasBlend,
            allBlend: allBlend,
            priority: hasBlend
                ? .transparentAndParticles : .opaqueWorld,
            waterCaster: waterCaster
        )
    }

    // MARK: - Material descriptor (prim_lit_blend.mat)

    public enum TransparencyMode: String, Equatable {
        case `default`
        case twoPassesOneSide
        case twoPassesTwoSides
    }

    public struct ParsedTransparency: Equatable {
        public let mode: TransparencyMode
        /// False when the raw value was unknown and defaulted
        /// (Android defaulted silently — not copied).
        public let recognized: Bool
    }

    /// MatFileParser `transparency` scalar ->
    /// MaterialBuilder.TransparencyMode. Accepts camelCase
    /// and snake_case, any case, surrounding whitespace.
    public static func parseTransparency(
        _ raw: String?
    ) -> ParsedTransparency {
        let key = (raw ?? "default")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch key {
        case "default", "":
            return ParsedTransparency(mode: .default, recognized: true)
        case "twopassesoneside", "two_passes_one_side":
            return ParsedTransparency(
                mode: .twoPassesOneSide, recognized: true
            )
        case "twopassestwosides", "two_passes_two_sides":
            return ParsedTransparency(
                mode: .twoPassesTwoSides, recognized: true
            )
        default:
            return ParsedTransparency(mode: .default, recognized: false)
        }
    }

    public struct MaterialDescriptor: Equatable {
        public let name: String
        public let shadingModel: String
        public let blending: String
        public let depthWrite: Bool
        public let transparency: TransparencyMode
        public let premultipliedAlpha: Bool
        public let requires: [String]
        public let isCoreMaterial: Bool
        public let maxCachedInstances: Int
    }

    /// prim_lit_blend: core material, lit/transparent,
    /// depthWrite false, premultiplied baseColor.
    public static let litBlendDescriptor = MaterialDescriptor(
        name: "prim_lit_blend", shadingModel: "lit",
        blending: "transparent", depthWrite: false,
        transparency: .default, premultipliedAlpha: true,
        requires: ["uv0", "tangents"],
        isCoreMaterial: true, maxCachedInstances: 256
    )

    /// prim_lit_skinned_blend: optional material for rigged
    /// translucent hair/garments, smaller cache bound.
    public static let litSkinnedBlendDescriptor = MaterialDescriptor(
        name: "prim_lit_skinned_blend", shadingModel: "lit",
        blending: "transparent", depthWrite: false,
        transparency: .default, premultipliedAlpha: true,
        requires: ["uv0", "tangents", "boneIndices", "boneWeights"],
        isCoreMaterial: false, maxCachedInstances: 128
    )

    // MARK: - Alpha math (applyLitParams + premultiply)

    /// TE alpha x glTF baseColorFactor alpha, clamped.
    public static func effectiveAlpha(
        textureEntryAlpha: Float, baseColorAlpha: Float
    ) -> Float {
        sanitizedAlpha(textureEntryAlpha)
            * sanitizedAlpha(baseColorAlpha)
    }

    /// material.baseColor = vec4(c.rgb * c.a, c.a) under
    /// Filament transparent blending (ONE,
    /// ONE_MINUS_SRC_ALPHA): diffuse scales with opacity,
    /// dielectric specular/IBL stays visible on clear glass.
    public static func premultipliedBaseColor(
        r: Float, g: Float, b: Float, a: Float
    ) -> (r: Float, g: Float, b: Float, a: Float) {
        let alpha = sanitizedAlpha(a)
        return (sanitizedAlpha(r) * alpha,
                sanitizedAlpha(g) * alpha,
                sanitizedAlpha(b) * alpha,
                alpha)
    }

    // MARK: - Cache key (MaterialCacheKeys blended flag)

    /// Lit instance identity must distinguish blend instances
    /// from opaque/masked ones sharing every other field.
    public struct LitInstanceKey: Hashable {
        public var blended: Bool = false
        public var masked: Bool = false
        public var colorR: Float
        public var colorG: Float
        public var colorB: Float
        public var colorA: Float
        public var textureNative: Int64
        public var roughness: Float
        public var metallic: Float
        public var doubleSided: Bool

        public static func ofBlend(
            colorR: Float, colorG: Float, colorB: Float,
            colorA: Float, textureNative: Int64,
            roughness: Float, metallic: Float,
            doubleSided: Bool
        ) -> LitInstanceKey {
            LitInstanceKey(
                blended: true, masked: false,
                colorR: colorR, colorG: colorG, colorB: colorB,
                colorA: colorA, textureNative: textureNative,
                roughness: roughness, metallic: metallic,
                doubleSided: doubleSided
            )
        }
    }

    // MARK: - Sanitizers

    public static func sanitizedAlpha(_ value: Float) -> Float {
        value.isFinite ? min(max(value, 0), 1) : 0
    }

    public static func sanitizedGlow(_ value: Float) -> Float {
        value.isFinite ? max(value, 0) : 0
    }
}

/// Android 95b6e7de (session 1868): split-specular packing
/// carries two source UUIDs (specular + specular-color). A
/// SPLIT material whose either slot holds the null UUID, a
/// Bakes on Mesh sentinel, or a built-in invisible texture
/// (IMG_INVISIBLE / IMG_TRANSPARENT) has no real source for
/// that channel: packing and GPU upload are refused without
/// fetching, and callers keep the progressive single-channel
/// fallback. iOS has no SplitSpecular pack/upload cache yet,
/// so this is the fail-closed seam that cache must consult
/// at getOrEnqueue / put / getOrUpload, exactly where
/// Android SplitSpecularPackCache and the Filament/GLES
/// upload caches refuse. Blank and default-avatar are
/// real fetchable textures and stay allowed in either
/// slot (Android a35df814 pin), matching the luminance-
/// bump caches' disallowed set.
public enum SplitSpecularSentinelPolicy {
    /// True for a source id that must never be fetched or
    /// packed as a split-specular source; mirrors Android
    /// isDisallowedSplitSpecularTextureId.
    public static func isDisallowedSplitSpecularTextureId(
        _ id: UUID
    ) -> Bool {
        id == AvatarTextureSlots.nullId
            || AvatarTextureSlots.isBomSentinel(id)
            || AvatarTextureSlots.isInvisibleTexture(id)
    }

    /// True when either source id is disallowed; mirrors
    /// Android SplitSpecularKey.hasDisallowedTextureId.
    public static func hasDisallowedTextureId(
        specularTextureId: UUID,
        specularColorTextureId: UUID
    ) -> Bool {
        isDisallowedSplitSpecularTextureId(specularTextureId)
            || isDisallowedSplitSpecularTextureId(
                specularColorTextureId)
    }

    /// Pack-cache admission (getOrEnqueue / put): refused
    /// keys are never fetched, packed, or stored.
    public static func mayPack(
        specularTextureId: UUID,
        specularColorTextureId: UUID
    ) -> Bool {
        !hasDisallowedTextureId(
            specularTextureId: specularTextureId,
            specularColorTextureId: specularColorTextureId)
    }

    /// GPU upload-cache admission (getOrUpload): a packed
    /// result keyed on a sentinel is never uploaded, even
    /// if a poisoned entry somehow exists.
    public static func mayUpload(
        specularTextureId: UUID,
        specularColorTextureId: UUID
    ) -> Bool {
        mayPack(
            specularTextureId: specularTextureId,
            specularColorTextureId: specularColorTextureId)
    }
}
