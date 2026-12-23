// Mirror cycle 467 (iOS): pure policy mirror of Android PR #121
// feature 738da60bec156a6c8f8e36a5c28d9eff4d0ab29c "Add glTF 2.0
// PBR shaders and Sun/Moon PCF shadows to OpenGL ES renderer"
// (merge 08aa6ce9, 8 files +1100/-77), HEAD form at Android
// a7bec95a48a79b0d348fcc7a0e575b97a5371775 (themed-token/plural
// CI fix credited, no renderer change). Android form: ES 3.0
// Cook-Torrance GGX PBR (cotangent-frame normals, 4 texture
// slots, KHR_texture_transform per slot, AlphaMode
// opaque/mask/blend, doubleSided) with ES 2.0 Blinn-Phong
// fallback, plus a single-map directional Sun/Moon depth map
// with 4-tap PCF, battery-saver gate, and ShadowBackendCapability
// UI gating (projectors Filament-only on GLES).
//
// iOS translation (never an Android/macOS copy): Filament on
// Metal already evaluates metallic-roughness PBR and shadow
// maps natively, so no GLES GLSL and no GLES/Vulkan .filamat
// is ported. This policy pins the shared parameters the Metal
// renderer and settings UI must agree on, expressed for
// touch/single-window/safe-area iOS with strict lifecycle
// (Low Power Mode == battery-saver gate; no shadow work in
// background). Credit cycle 466 (20 Metal .filamat from
// canonical materials/, incl. prim_lit / prim_lit_mask /
// prim_lit_skinned PBR variants) and the existing Filament
// renderer / FilamentRenderPolicy sun-shadow surface.
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM.
import Foundation

public enum GltfPbrShadowPolicy {
    // MARK: - glTF 2.0 PBR slots (PR #121 ResolvedPbr)

    /// The four resolved texture slots, Android order. Each
    /// carries its own KHR_texture_transform; the metallic-
    /// roughness map is ORM-packed (R = occlusion,
    /// G = roughness, B = metallic) and multiplies the factors.
    public enum TextureSlot: String, CaseIterable, Equatable {
        case baseColor
        case normal
        case metallicRoughness
        case emissive
    }

    public static let slots: [TextureSlot] = TextureSlot.allCases
    public static let perSlotKhrTextureTransform = true
    public static let ormChannelOrder = "R=occlusion,G=roughness,B=metallic"

    public enum AlphaMode: String, CaseIterable, Equatable {
        case opaque
        case mask
        case blend
    }

    /// Factor defaults/clamps exactly as PR #121 draws them:
    /// metallic 0, roughness 0.85 when unresolved; roughness
    /// clamped [0.04, 1], metallic [0, 1]; dielectric F0 0.04.
    /// Filament applies the same GGX model on Metal — these
    /// constants feed material instances, not a shader copy.
    public static let defaultMetallic = 0.0
    public static let defaultRoughness = 0.85
    public static let minRoughness = 0.04
    public static let dielectricF0 = 0.04
    public static let directLightScale = 2.2

    public static func clampRoughness(_ v: Double) -> Double {
        min(1.0, max(minRoughness, v))
    }

    public static func clampMetallic(_ v: Double) -> Double {
        min(1.0, max(0.0, v))
    }

    /// ORM texel multiplies the resolved factors (PR #121:
    /// roughness = clamp(mr.g * factor), metallic likewise).
    public static func effectiveRoughness(factor: Double, ormG: Double) -> Double {
        clampRoughness(ormG * factor)
    }

    public static func effectiveMetallic(factor: Double, ormB: Double) -> Double {
        clampMetallic(ormB * factor)
    }

    /// Alpha resolution: face alpha x baseColor alpha, clamped;
    /// OPAQUE forces 1; MASK uses the material alphaCutoff;
    /// BLEND cutoff 0. Jelly (placeholder) faces are never PBR
    /// and carry zero emissive (PR #121 isJelly gate).
    public static func effectiveAlpha(
        mode: AlphaMode, faceAlpha: Double, baseColorAlpha: Double
    ) -> Double {
        if mode == .opaque { return 1.0 }
        return min(1.0, max(0.0, faceAlpha * baseColorAlpha))
    }

    public static func alphaCutoff(mode: AlphaMode, materialCutoff: Double) -> Double {
        mode == .mask ? materialCutoff : 0.0
    }

    public static func isPbr(hasMaterial: Bool, isJelly: Bool) -> Bool {
        hasMaterial && !isJelly
    }

    public static func emissive(isJelly: Bool, resolved: [Double]) -> [Double] {
        isJelly ? [0, 0, 0] : resolved
    }

    /// doubleSided disables back-face culling in both the
    /// colour and shadow-depth passes (PR #121 wantCull).
    public static func cullBackFaces(doubleSided: Bool) -> Bool {
        !doubleSided
    }

    // MARK: - Sun/Moon PCF shadow policy (PR #121)

    /// Settings tiers: 0 None, 1 Sun/Moon, 2 Sun/Moon +
    /// Projectors. iOS is Filament/Metal, so — like Android's
    /// Filament backend, unlike its GLES backend — projectors
    /// are enabled and no tier is downgraded; the GLES
    /// single-map limit and "Filament only" badge never show.
    public static let shadowDetailOptions = [0, 1, 2]
    public static let defaultShadowDetail = 1
    public static let defaultShadowResolutionScale = 1.0
    public static let projectorsEnabled = true
    public static let sunMoonSummary =
        "4-cascade PCF directional Sun/Moon shadow maps"
    public static let projectorsSummary =
        "Directional CSM + contact shadows + spot projectors"
    public static func effectiveSelectedDetail(_ raw: Int) -> Int {
        shadowDetailOptions.contains(raw) ? raw : defaultShadowDetail
    }

    /// Mobile limits, PR #121 numbers: map size from the larger
    /// viewport dimension clamped [512, 2048], scaled, then
    /// clamped [256, 2048]; ortho half-extent 48 m around the
    /// focus, light distance 96 m, near 2 m, far 2.5x light
    /// distance; polygon offset (2, 4) depth bias equivalent.
    public static let shadowMapMinSize = 256
    public static let shadowMapMaxSize = 2048
    public static let shadowBaseDimMin = 512
    public static let shadowHalfExtentMetres = 48.0
    public static let shadowLightDistanceMetres = 96.0
    public static let shadowNearMetres = 2.0
    public static var shadowFarMetres: Double {
        shadowLightDistanceMetres * 2.5
    }

    public static let shadowPolygonOffsetFactor = 2.0
    public static let shadowPolygonOffsetUnits = 4.0

    public static func shadowMapSize(
        viewportWidth: Int, viewportHeight: Int, resolutionScale: Double
    ) -> Int {
        let base = min(shadowMapMaxSize,
                       max(shadowBaseDimMin, max(viewportWidth, viewportHeight)))
        let scaled = Int((Double(base) * resolutionScale).rounded())
        return min(shadowMapMaxSize, max(shadowMapMinSize, scaled))
    }

    /// PCF sampling: 4 taps at (+/-0.5, +/-0.5) texel, bias
    /// max(bias * (1 - ndl), bias * 0.35) with bias 0.0025,
    /// strength 0.68, texel fallback 0.001 when no map.
    /// Filament's PCF on Metal is configured to match; the
    /// GLSL itself is not ported.
    public static let pcfTapCount = 4
    public static let pcfTapOffsetTexels = 0.5
    public static let shadowBias = 0.0025
    public static let shadowBiasFloorFraction = 0.35
    public static let shadowStrength = 0.68
    public static let shadowTexelFallback = 0.001
    public static func pcfBias(ndl: Double) -> Double {
        max(shadowBias * (1.0 - ndl), shadowBias * shadowBiasFloorFraction)
    }

    public static func shadowTexel(mapSize: Int) -> Double {
        mapSize > 0 ? 1.0 / Double(mapSize) : shadowTexelFallback
    }

    /// Lit fraction from the 4 taps, mixed by strength x fade;
    /// inactive shadow returns fully lit (1.0).
    public static func pcfLitFraction(
        active: Bool, litTaps: Int, fade: Double
    ) -> Double {
        guard active else { return 1.0 }
        let lit = Double(min(pcfTapCount, max(0, litTaps))) / Double(pcfTapCount)
        return 1.0 + (lit - 1.0) * (shadowStrength * fade)
    }

    /// Frame gate: detail >= 1, battery saver (iOS Low Power
    /// Mode) off, light elevation ratio > 0.03 (below that the
    /// Sun/Moon is effectively set), non-degenerate direction.
    /// Backgrounded app renders no shadow pass (strict
    /// lifecycle); terrain casts with culling off, rigged
    /// casters use the skinned depth variant.
    public static let minLightElevationRatio = 0.03
    public static let minLightDirectionLength = 0.0001
    public static let upVectorSwitchAbsDirZ = 0.96
    public static func shadowActive(
        detail: Int, lowPowerMode: Bool, appActive: Bool,
        lightDirZ: Double, lightDirLength: Double
    ) -> Bool {
        guard detail >= 1, !lowPowerMode, appActive else { return false }
        guard lightDirLength >= minLightDirectionLength else { return false }
        return lightDirZ / lightDirLength > minLightElevationRatio
    }

    /// Texel snapping of the light-view translation suppresses
    /// shimmer: snap down to whole shadow texels in world units.
    public static func texelWorldSize(mapSize: Int) -> Double {
        (shadowHalfExtentMetres * 2.0) / Double(max(1, mapSize))
    }

    public static func snappedTranslation(_ v: Double, mapSize: Int) -> Double {
        let t = texelWorldSize(mapSize: mapSize)
        return (v / t).rounded(.down) * t
    }
}

// MARK: - SunMoonProjectorSummaryLabels (s1730)

/// Android backend-capability summaries, Filament
/// variants only (iOS is Filament/Metal; the GLES
/// single-map summary, ES2 summary, and Filament-only
/// badge never show here). Per-field English
/// degradation on blank / raw-key / Android-key /
/// placeholder / control values.
struct SunMoonProjectorSummaryLabels: Equatable {
    var sunMoonSummary =
        "4-cascade PCF directional Sun/Moon shadow maps"
    var projectorsSummary =
        "Directional CSM + contact shadows "
            + "+ spot projectors"

    static let english = SunMoonProjectorSummaryLabels()

    static func localized(
        in locale: Locale
    ) -> SunMoonProjectorSummaryLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> SunMoonProjectorSummaryLabels {
        func field(
            _ key: L10nKey, _ androidKey: String,
            _ fallback: String
        ) -> String {
            plain(localized(key), rawKey: key.rawValue,
                  androidKey: androidKey) ?? fallback
        }
        let e = english
        return SunMoonProjectorSummaryLabels(
            sunMoonSummary: field(
                L10n.Shell.Graphics
                    .backendSunMoonSummaryFilament,
                "settings_graphics_backend_sun_moon_"
                    + "summary_filament",
                e.sunMoonSummary
            ),
            projectorsSummary: field(
                L10n.Shell.Graphics
                    .backendProjectorsSummaryFilament,
                "settings_graphics_backend_projectors_"
                    + "summary_filament",
                e.projectorsSummary
            )
        )
    }

    private static func plain(
        _ value: String, rawKey: String,
        androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != rawKey,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.contains("{"),
              trimmed.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}
