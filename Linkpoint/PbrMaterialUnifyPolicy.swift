// Mirror cycle 570 — iOS translation of Android PR #527
// (merge acda9de9) "Unify static and GPU-skinned PBR
// materials with lit blending", at contract/policy level in
// iOS parameters: Swift + SwiftUI shell, Filament on Metal
// over the linkpoint-base iosArm64/iosSimulatorArm64
// XCFramework, single-window scene with strict lifecycle
// and background limits, iOS sandbox/entitlements — no
// Android or macOS shell code copied.
//
// Contract mirrored: static and GPU-skinned faces share the
// five canonical core prim materials (prim_lit,
// prim_lit_mask, prim_lit_blend, prim, prim_blend); the four
// duplicate *_skinned materials and their caches are retired
// (Filament compiles skinning variants automatically when
// variantFilter does not exclude skinning and vertexDomain
// stays object); shared GLSL lives in 8 materials/include/
// blocks expanded via //!include identically by the offline
// compile and the runtime fallback compiler; prim_lit_mask
// carries uGlow so glowing MASK faces stay MASKED_LIT instead
// of falling back to UNLIT_BLEND; non-fullbright BLEND and
// semi-transparent faces route to BLEND_LIT with a conserve
// tier fallback (allowLitBlend); the lit cache key splits
// cutoffOrGlow into separate cutoff and glow fields and the
// unlit key gains doubleSided; refog/forEach broadcasts cover
// opaque, masked AND blended lit instances; non-PBR rigged
// bodies keep the AVATAR_SKIN_PBR metallic = 0 fallback;
// diagnostics check prim_lit_blend for UNLIT_WHITE_UNTEXTURED
// without raising UNLIT_ALPHA_BLEND.
//
// iOS translation: Android's Battery Saver / CONSERVE tier
// maps to Low Power Mode and serious/critical thermal state
// (ProcessInfo), which is what withdraws allowLitBlend here;
// material warmup and any runtime .mat fallback compile run
// only while the scene is active — backgrounding suspends
// them, and a memory warning evicts blended instances first,
// then masked, never the opaque core. Bundled .filamat
// payloads live in the app sandbox; no material is fetched
// or compiled from outside it.
//
// Origin defects NOT copied (docs/MIRROR-CYCLE-570.md):
// expandIncludes is single-level (nested //!include inside an
// included block is left unexpanded), has no cycle or depth
// guard, and accepts ../ include names; litVariant indexes
// app.color[3] unchecked and lets NaN alpha fall through
// comparisons into BLEND/UNLIT silently; minimumAlpha passes
// an unvalidated cutoff through; the LitMaterial doc comment
// still describes the pre-#527 routing (glowing MASK unlit,
// BLEND unlit) that the code no longer implements;
// faceRequiresCpuSkinning still names hasMaskedSkinnedShader /
// hasBlendSkinnedShader / hasUnlitSkinnedShader parameters
// for materials the same PR retired; unrelated VoiceController
// churn rode the PR.

import Foundation

/// The five canonical core prim materials. Static and
/// GPU-skinned faces both draw through these; skinning is a
/// Filament variant of the same material, never a separate
/// *_skinned material.
enum PbrCoreMaterial: String, Equatable, CaseIterable {
    case primLit = "prim_lit"
    case primLitMask = "prim_lit_mask"
    case primLitBlend = "prim_lit_blend"
    case prim = "prim"
    case primBlend = "prim_blend"

    var isLit: Bool {
        switch self {
        case .primLit, .primLitMask, .primLitBlend: return true
        case .prim, .primBlend: return false
        }
    }
}

enum PbrMaterialUnifyPolicy {
    /// Materials retired by the unification. Requesting one is
    /// a programming error the plan rejects by name, so a stale
    /// call site fails loudly instead of silently loading a
    /// duplicate skinned bundle.
    static let retiredMaterialNames: [String] = [
        "prim_lit_skinned",
        "prim_lit_skinned_mask",
        "prim_lit_skinned_blend",
        "prim_unlit_skinned",
    ]

    /// Shared GLSL include blocks under materials/include/,
    /// expanded by //!include in prim_lit, prim_lit_mask and
    /// prim_lit_blend.
    static let sharedIncludeNames: [String] = [
        "pbr_lit_params.glsl",
        "pbr_lit_helpers.glsl",
        "pbr_lit_base_sample.glsl",
        "pbr_lit_channels.glsl",
        "pbr_lit_normal_and_post.glsl",
        "pbr_water_fog_params.glsl",
        "pbr_water_fog_helpers.glsl",
        "pbr_water_fog.glsl",
    ]

    /// Core materials warmed immediately after the material
    /// payloads build (terrain/sky ride along, as on Android).
    static let coreWarmupMaterialNames: [String] = [
        "prim_lit", "prim_lit_mask", "prim_lit_blend",
        "terrain", "sky",
    ]

    /// Filament must compile skinning variants of the canonical
    /// materials: variantFilter must not exclude skinning and
    /// vertexDomain stays at its object default. A .mat source
    /// that reintroduces either breaks GPU skinning silently,
    /// so the contract pins both.
    static func matSourceKeepsSkinningVariants(_ source: String) -> Bool {
        if source.contains("variantFilter") && source.contains("skinning") {
            return false
        }
        if source.contains("vertexDomain") && !source.contains("vertexDomain : object")
            && !source.contains("vertexDomain: object") {
            return false
        }
        return true
    }

    enum MaterialNameRejection: Equatable, Error {
        case retiredSkinnedMaterial(String)
        case unknownMaterial(String)
    }

    static func canonicalMaterial(named name: String) -> Result<PbrCoreMaterial, MaterialNameRejection> {
        if retiredMaterialNames.contains(name) {
            return .failure(.retiredSkinnedMaterial(name))
        }
        guard let material = PbrCoreMaterial(rawValue: name) else {
            return .failure(.unknownMaterial(name))
        }
        return .success(material)
    }
}

/// glTF alpha mode of a resolved PBR face.
enum PbrAlphaMode: Equatable {
    case opaque
    case mask
    case blend
}

/// Which canonical material family serves a face.
enum PbrLitVariant: Equatable {
    case unlit
    case opaque
    case masked
    case blend

    var coreMaterial: PbrCoreMaterial {
        switch self {
        case .unlit: return .primBlend
        case .opaque: return .primLit
        case .masked: return .primLitMask
        case .blend: return .primLitBlend
        }
    }
}

extension PbrMaterialUnifyPolicy {
    /// Face inputs the routing decision reads. Alpha and glow
    /// are validated here, once: Android indexes color[3]
    /// unchecked and lets NaN fall through comparisons.
    struct FaceRoutingInput: Equatable {
        var fullbright: Bool
        var alphaMode: PbrAlphaMode
        /// True when the face is in the blended (alpha) pool.
        var blendedPool: Bool
        var faceAlpha: Double
        var glow: Double
    }

    enum RoutingRejection: Equatable, Error {
        case nonFiniteAlpha
        case nonFiniteGlow
    }

    /// Lit variant routing, mirroring LitMaterial.litVariant:
    /// fullbright is always unlit; MASK stays masked even when
    /// glowing (prim_lit_mask carries uGlow); BLEND is lit
    /// unless the conserve tier withdraws allowLitBlend;
    /// OPAQUE is lit-opaque only when actually opaque
    /// (not in the blended pool and alpha >= 0.99), otherwise
    /// lit-blend or unlit under the conserve tier.
    static func litVariant(
        _ input: FaceRoutingInput,
        allowLitBlend: Bool
    ) -> Result<PbrLitVariant, RoutingRejection> {
        guard input.faceAlpha.isFinite else { return .failure(.nonFiniteAlpha) }
        guard input.glow.isFinite else { return .failure(.nonFiniteGlow) }
        if input.fullbright { return .success(.unlit) }
        switch input.alphaMode {
        case .mask:
            return .success(.masked)
        case .blend:
            return .success(allowLitBlend ? .blend : .unlit)
        case .opaque:
            let alpha = min(max(input.faceAlpha, 0), 1)
            if !input.blendedPool && alpha >= 0.99 { return .success(.opaque) }
            return .success(allowLitBlend ? .blend : .unlit)
        }
    }

    /// The viewer's minimum_alpha mapping: the cutoff only for
    /// MASK; OPAQUE and BLEND get -1, which can never discard.
    /// The cutoff is validated and clamped — Android passes it
    /// through raw.
    static func minimumAlpha(alphaMode: PbrAlphaMode, alphaCutoff: Double) -> Double {
        guard alphaMode == .mask, alphaCutoff.isFinite else {
            return alphaMode == .mask ? 0.5 : -1
        }
        return min(max(alphaCutoff, 0), 1)
    }

    /// Effective lit uColor: TE face colour times the resolved
    /// PBR baseColorFactor, alpha included so masked/blended
    /// faces honour baseColorFactor alpha. Non-finite channels
    /// sanitise to the identity factor instead of poisoning
    /// the uniform.
    static func resolveLitColor(faceColor: [Double], baseColor: [Double]) -> [Double] {
        (0 ..< 4).map { i in
            let face = i < faceColor.count && faceColor[i].isFinite ? faceColor[i] : 1
            let base = i < baseColor.count && baseColor[i].isFinite ? baseColor[i] : 1
            return face * base
        }
    }
}

/// Resolved alpha kind after the shared alpha resolution.
enum PbrResolvedAlphaKind: Equatable {
    case hidden
    case opaque
    case mask
    case blend
}

/// Final shader family for a face, HUD included.
enum PbrFaceShader: Equatable {
    case hidden
    case opaqueLit
    case maskedLit
    case blendLit
    case unlitOpaque
    case unlitBlend
}

extension PbrMaterialUnifyPolicy {
    /// Mirrors selectFilamentFaceShader: HUD faces are unlit
    /// (blend only when actually blended); hidden stays hidden;
    /// MASK is masked-lit unless fullbright; BLEND is lit-blend
    /// unless fullbright or the conserve tier withdraws it.
    /// Glow no longer reroutes MASK — uGlow lives in
    /// prim_lit_mask — so glow is validated, not branched on.
    static func faceShader(
        resolvedKind: PbrResolvedAlphaKind,
        resolvedIsBlended: Bool,
        fullbright: Bool,
        glow: Double,
        isHud: Bool,
        allowLitBlend: Bool
    ) -> Result<PbrFaceShader, RoutingRejection> {
        guard glow.isFinite else { return .failure(.nonFiniteGlow) }
        if isHud {
            return .success(resolvedIsBlended ? .unlitBlend : .unlitOpaque)
        }
        switch resolvedKind {
        case .hidden:
            return .success(.hidden)
        case .opaque:
            return .success(fullbright ? .unlitOpaque : .opaqueLit)
        case .mask:
            return .success(fullbright ? .unlitBlend : .maskedLit)
        case .blend:
            return .success(!fullbright && allowLitBlend ? .blendLit : .unlitBlend)
        }
    }

    /// CPU-skinning fallback for a rigged face, after
    /// unification: the question is whether the CANONICAL
    /// material the face routes to is available, not whether a
    /// retired *_skinned variant compiled. Opaque-lit never
    /// needs CPU skinning; blend-lit may fall back to the
    /// unlit blend material before CPU skinning.
    static func riggedFaceRequiresCpuSkinning(
        shader: PbrFaceShader,
        canonicalMaskedAvailable: Bool,
        canonicalBlendAvailable: Bool,
        canonicalUnlitAvailable: Bool
    ) -> Bool {
        switch shader {
        case .hidden, .maskedLit:
            return !canonicalMaskedAvailable
        case .blendLit:
            return !canonicalBlendAvailable && !canonicalUnlitAvailable
        case .unlitOpaque, .unlitBlend:
            return !canonicalUnlitAvailable
        case .opaqueLit:
            return false
        }
    }

    /// Non-PBR rigged bodies/clothing keep the AVATAR_SKIN_PBR
    /// fallback: lit routing with metallic forced to 0.
    static func avatarSkinMetallic(hasPbrMaterial: Bool, resolvedMetallic: Double) -> Double {
        if !hasPbrMaterial { return 0 }
        guard resolvedMetallic.isFinite else { return 0 }
        return min(max(resolvedMetallic, 0), 1)
    }
}

extension PbrMaterialUnifyPolicy {
    /// iOS conserve tier: Low Power Mode or a serious/critical
    /// thermal state withdraws lit blending, the translation
    /// of Android's Battery Saver / CONSERVE allowLitBlend.
    enum ThermalState: Equatable {
        case nominal
        case fair
        case serious
        case critical
    }

    static func allowLitBlend(lowPowerMode: Bool, thermalState: ThermalState) -> Bool {
        if lowPowerMode { return false }
        switch thermalState {
        case .nominal, .fair: return true
        case .serious, .critical: return false
        }
    }

    /// Scene-lifecycle gate: warmup and runtime fallback
    /// compiles run only while the scene is active; a memory
    /// warning evicts blended instances first, then masked,
    /// and never the opaque core.
    enum ScenePhase: Equatable {
        case active
        case inactive
        case background
    }

    struct MaterialLifecyclePlan: Equatable {
        var mayWarmUp: Bool
        var mayCompileFallback: Bool
        var evictionOrder: [PbrLitVariant]
    }

    static func lifecyclePlan(phase: ScenePhase, memoryWarning: Bool) -> MaterialLifecyclePlan {
        MaterialLifecyclePlan(
            mayWarmUp: phase == .active,
            mayCompileFallback: phase == .active,
            evictionOrder: memoryWarning ? [.blend, .masked] : []
        )
    }

    /// Refog / forEach broadcast scope: every lit instance —
    /// opaque, masked and blended. Dropping blended here was
    /// the pre-#527 fog bug shape.
    static let refogBroadcastVariants: [PbrLitVariant] = [.opaque, .masked, .blend]

    /// Diagnostics contract: prim_lit_blend is checked for
    /// UNLIT_WHITE_UNTEXTURED but must not raise
    /// UNLIT_ALPHA_BLEND — it is a lit material.
    static func diagnosticsChecks(for material: PbrCoreMaterial) -> [String] {
        switch material {
        case .primLitBlend:
            return ["UNLIT_WHITE_UNTEXTURED"]
        case .primBlend:
            return ["UNLIT_WHITE_UNTEXTURED", "UNLIT_ALPHA_BLEND"]
        case .primLit, .primLitMask, .prim:
            return []
        }
    }
}

/// Structural cache key for a lit material instance. Cutoff
/// and glow are separate fields (the retired cutoffOrGlow
/// overload made a masked face and a glowing face collide);
/// there is deliberately no skinned flag — static and rigged
/// faces share the key space because they share the material.
struct PbrLitMaterialKey: Equatable, Hashable {
    var masked: Bool
    var blended: Bool
    var cutoff: Double
    var glow: Double
    var doubleSided: Bool
    var textureNative: Int64
    var roughness: Double
    var metallic: Double
}

/// Structural cache key for an unlit material instance;
/// doubleSided joined the key in #527 so a double-sided face
/// never reuses a single-sided instance.
struct PbrUnlitMaterialKey: Equatable, Hashable {
    var blend: Bool
    var glow: Double
    var fullbright: Bool
    var doubleSided: Bool
    var textureNative: Int64
}

extension PbrMaterialUnifyPolicy {
    enum IncludeRejection: Equatable, Error {
        case missingInclude(String)
        case includeCycle([String])
        case includeTooDeep(String)
        case unsafeIncludePath(String)
    }

    static let maxIncludeDepth = 8

    /// Expands //!include "name" directives, recursively, with
    /// cycle detection, a depth cap, and sandbox-safe names
    /// (no absolute paths, no .. components). Android's
    /// expandIncludes is single-level with none of these
    /// guards; the offline compile and the runtime fallback
    /// must agree, so both consume this one expansion.
    static func expandIncludes(
        source: String,
        resolveInclude: (String) -> String?
    ) -> Result<String, IncludeRejection> {
        expand(source, resolveInclude: resolveInclude, stack: [])
    }

    private static func expand(
        _ source: String,
        resolveInclude: (String) -> String?,
        stack: [String]
    ) -> Result<String, IncludeRejection> {
        var out = ""
        let lines = source.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            guard let name = includeDirectiveName(line) else {
                out += line
                if index < lines.count - 1 { out += "\n" }
                continue
            }
            if name.hasPrefix("/") || name.split(separator: "/").contains("..") {
                return .failure(.unsafeIncludePath(name))
            }
            if stack.contains(name) {
                return .failure(.includeCycle(stack + [name]))
            }
            if stack.count >= maxIncludeDepth {
                return .failure(.includeTooDeep(name))
            }
            guard let content = resolveInclude(name) else {
                return .failure(.missingInclude(name))
            }
            switch expand(content, resolveInclude: resolveInclude, stack: stack + [name]) {
            case .failure(let rejection):
                return .failure(rejection)
            case .success(let expanded):
                out += expanded
                if !expanded.hasSuffix("\n") { out += "\n" }
                out += "\n"
            }
        }
        return .success(out)
    }

    /// A directive is a whole line: //!include "name" with
    /// optional surrounding whitespace. Inline mentions in
    /// code or comments are not directives.
    static func includeDirectiveName(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let prefix = "//!include"
        guard trimmed.hasPrefix(prefix) else { return nil }
        let rest = trimmed.dropFirst(prefix.count)
            .trimmingCharacters(in: .whitespaces)
        guard rest.hasPrefix("\""), rest.hasSuffix("\""), rest.count >= 2 else {
            return nil
        }
        let name = String(rest.dropFirst().dropLast())
        return name.isEmpty ? nil : name
    }
}

/// Filament variant warmup masks (mirror cycle 721, G-715-1):
/// iOS translation of Android 7afd2dcc "sync shader warmup
/// masks for water fog and PCSS". Bit values are Filament's
/// UserVariantFilterBit (bundled MaterialEnums.h): the mask
/// names the variant the renderer host must warm so the first
/// visible frame does not compile it on the spot. Two sync
/// fixes ride here: `water` warms the fog variant (it sat in
/// the unlit base group, so its fog specialization compiled
/// late), and lit scene materials gain the VSM bit only while
/// PCSS shadows are active — except prim_lit_blend_2pass,
/// which never takes VSM. Unlit groups ignore SSR/VSM.
/// Pure policy: the Metal renderer host consumption (and
/// verifying each bundled .mat fog declaration against this
/// table) stays with the G-693-1 renderer host chunk.
enum MaterialVariantWarmupPolicy {
    static let directionalLighting: UInt32 = 0x01
    static let dynamicLighting: UInt32 = 0x02
    static let shadowReceiver: UInt32 = 0x04
    static let skinning: UInt32 = 0x08
    static let fog: UInt32 = 0x10
    static let vsm: UInt32 = 0x20
    static let ssr: UInt32 = 0x40

    static let sceneVariantMask: UInt32 =
        directionalLighting | dynamicLighting | shadowReceiver | fog
    static let skinnedSceneVariantMask: UInt32 = sceneVariantMask | skinning
    static let unlitBaseVariantMask: UInt32 = 0
    static let unlitFogVariantMask: UInt32 = fog
    static let unlitSkinnedVariantMask: UInt32 = fog | skinning

    static func variantMask(
        for name: String, ssrEnabled: Bool = false, vsmEnabled: Bool = false
    ) -> UInt32 {
        let ssrBit: UInt32 = ssrEnabled ? ssr : 0
        let vsmBit: UInt32 = vsmEnabled ? vsm : 0
        switch name {
        case "prim_lit", "prim_lit_mask", "prim_lit_blend":
            return skinnedSceneVariantMask | ssrBit | vsmBit
        case "prim_lit_blend_2pass":
            return skinnedSceneVariantMask | ssrBit
        case "terrain", "prim_mirror":
            return sceneVariantMask | ssrBit | vsmBit
        case "prim", "prim_mask", "prim_blend", "prim_blend_2pass":
            return unlitSkinnedVariantMask
        case "sky", "clouds", "stars", "aurora_sky", "god_rays",
             "underwater", "probe_ggx_prefilter":
            return unlitBaseVariantMask
        case "water", "weather_precip", "beacon", "particle",
             "particle_add", "flat":
            return unlitFogVariantMask
        default:
            return sceneVariantMask | ssrBit | vsmBit
        }
    }
}

/// Water-fog Beer-Lambert spectral tint (session 1982,
/// Android 31de1ecd fixing 9aa1b237): the
/// `PBR_WATER_FOG_UNLIT` guard in pbr_water_fog.glsl covers
/// only the lit-only tail (underwater caustics, emissive
/// tint, postAdd tint). The baseColor tint sits AFTER the
/// guard's `//!endif`, so unlit prims/particles keep their
/// underwater spectral absorption; lit order is unchanged
/// (emissive/postAdd tinted inside, baseColor after).
/// Pure policy: the bundled .mat/.filamat set on iOS does
/// not yet carry the pbr_water_fog include (only the
/// shared-include name list above names it), so this pins
/// the contract the renderer host must verify against the
/// expanded material source when that include lands here.
enum WaterFogSpectralTintPolicy {
    /// RGB absorption coefficients: red attenuates fastest,
    /// green matches legacy -log(0.98) ~= 0.0202.
    static let beerCoefficients: [Double] = [0.045, 0.0202, 0.014]

    /// `spectralTint = beerTrans / max(D, 1e-4)` where
    /// `beerTrans = exp(-l * kd * coefficients)`,
    /// `l = max(depth, 0.1)`, D the largest transmittance
    /// channel (so the least-absorbed channel stays 1).
    /// Non-finite depth resolves to the 0.1 floor and
    /// non-finite density to 0 (neutral tint) rather than
    /// propagating NaN into baseColor.
    static func spectralTint(depth: Double, density: Double) -> [Double] {
        let l = max(depth.isFinite ? depth : 0.1, 0.1)
        let kd = density.isFinite ? density : 0
        let beer = beerCoefficients.map { exp(-l * kd * $0) }
        let d = max(beer.max() ?? 0, 0.0001)
        return beer.map { $0 / d }
    }

    /// Which terms the tint reaches: baseColor always
    /// (lit and unlit); emissive, postAdd and caustics
    /// are lit-only, inside the UNLIT guard.
    struct Application: Equatable {
        let baseColor: Bool
        let emissive: Bool
        let postAdd: Bool
        let caustics: Bool
    }

    static func application(lit: Bool) -> Application {
        Application(
            baseColor: true, emissive: lit,
            postAdd: lit, caustics: lit)
    }

    /// Source contract for the expanded pbr_water_fog
    /// include: the Beer-Lambert line is present, exactly
    /// one baseColor tint exists and it sits after the
    /// `//!endif` closing `//!ifndef PBR_WATER_FOG_UNLIT`,
    /// and the emissive/postAdd tints stay inside the
    /// guard. The pre-31de1ecd shape (baseColor tint
    /// inside the guard, stripped from unlit materials)
    /// fails this check.
    static func expandedSourceKeepsUnlitBaseColorTint(
        _ source: String
    ) -> Bool {
        let lines = source.split(separator: "\n").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard lines.contains(
            "vec3 beerTrans = exp(-l * kd * vec3(0.045, 0.0202, 0.014));"
        ) else { return false }
        guard let guardStart = lines.firstIndex(
            of: "//!ifndef PBR_WATER_FOG_UNLIT"),
            let guardEnd = lines[guardStart...].firstIndex(
                of: "//!endif")
        else { return false }
        let base = lines.indices.filter {
            lines[$0] == "material.baseColor.rgb *= spectralTint;"
        }
        guard base.count == 1, base[0] > guardEnd else {
            return false
        }
        for litOnly in ["material.emissive.rgb *= spectralTint;",
                        "postAdd *= spectralTint;"] {
            guard let idx = lines.firstIndex(of: litOnly),
                  idx > guardStart, idx < guardEnd
            else { return false }
        }
        return true
    }
}
