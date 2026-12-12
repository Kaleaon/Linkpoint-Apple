// Linkpoint for iOS — PBR water glint + the underwater surface variant
// (E-4, design §6).
//
// The pure-Swift mirror of the Android trunk's E-4 remainder (sessions
// 249/250, Kaleaon/Linkpoint-Android remote main 95f6a0fc, "PBR glint
// (blurMultiplier → roughness, incl. the ×2 bind) + gUnderWaterProgram
// surface variant"): the `WaterGlint.kt` CPU side (the bind, the probe
// mip, the WATER_SPECULAR colour, the distance-flattened punctual
// normal, the GGX `pbrPunctual` reference) + the `EnvironmentRenderer`
// bind (the three glint uniforms + the eye-crossing material swap
// onto the underwater variant) + the `underwater.mat` uniform list.
//
// PRIMARY SOURCES (Android trunk, read 2026-12-01; the trunk's pins
// are the official viewer at cf58687 — full
// cf5868712b8a6cad93f7bdca550206a318f6c7fa):
// - `core/.../env/WaterGlint.kt` (95f6a0fc) — `glintRoughness`,
//   `probeLod`, `waterSpecular`, `punctualNormal`, `pbrPunctualSpec`.
// - `core/.../env/DynamicCubemap.kt` (95f6a0fc) — `levelsFor(size)`
//   (`log2(size) + 1`; 7 for the 64px default); the probe-mip max
//   level is `levelsFor() - 1`.
// - `materials/water.mat` (95f6a0fc) — the three glint uniforms
//   (`uRoughness`, `uReflectionLod`, `uSpecular`), the `textureLod`
//   probe sample, the GGX `pbrPunctual` port (no Blinn-Phong
//   exponent anywhere in the water path), the punctual clamp to 10.
// - `materials/underwater.mat` (95f6a0fc, new) — the stripped
//   `gUnderWaterProgram` port: 7 uniforms, the refracted fog colour
//   + the WaterFog fog term, no reflection, no glint, no fresnel.
// - `app/.../world/EnvironmentRenderer.kt` (95f6a0fc) — the bind
//   order (uRoughness, uReflectionLod, uSpecular) + the underwater
//   uniforms riding every sync + the eye-crossing swap.
// - `class1/deferred/deferredUtil.glsl:457-517` (`pbrPunctual`),
//   `class3/environment/waterF.glsl:321` (the sun term call),
//   `:289-291` (`perceptualRoughness = blurMultiplier`),
//   `lldrawpoolwater.cpp:254` (the `fmaxf(0, blurMultiplier) * 2`
//   bind — the only `blurMultiplier` occurrence in the pool),
//   `class3/deferred/reflectionProbeF.glsl:749-750` (`lod =
//   (1.0-glossiness)*reflection_lods`, consumed via `textureLod`),
//   `class3/environment/underWaterF.glsl` (87 lines, the stripped
//   variant), `waterFogF.glsl:40-73` (the fog term, ported in
//   `WaterFog.swift` — reused here, not re-derived).
//
// THE MODEL (verbatim from the trunk — do NOT "simplify" it):
// - Effective roughness: `2 * max(0, blurMultiplier)`, clamped to
//   [0, 1] (the viewer puts no upper clamp on the bind; the trunk
//   clamps because a perceptual roughness is definitionally 0..1
//   and the probe-lod computation needs a bounded value — a setting
//   above 0.5 saturates there; no stock water setting does).
// - Probe mip: `lod = roughness * (levels - 1)` with `levels - 1 = 6`
//   for the 64px/7-level cubemap (the trunk's cubemap mip chain IS
//   the roughness chain; the analytic `atmosphereColor` fallback
//   takes no lod). `class2/deferred/reflectionProbeF.glsl` has NO
//   lod at all — its water function samples `texture(environmentMap,
//   env_vec)` with no LOD (:47-52); that is the probes-disabled
//   form. The trunk applies the class3 formula to its single
//   cubemap anyway.
// - WATER_SPECULAR: `light_diffuse` normalised (only when its
//   length is > 0 — zero light stays zero) and scaled by `1.5 + 6 *
//   ground_proj_sq`, where `ground_proj_sq` is the squared
//   horizontal length of the NORMALISED light direction. 1.5x
//   overhead, 7.5x at the horizon.
// - Punctual normal: `normalize(wavef + up * max(dist, 32.0) / 32.0
//   * (1.0 - vdu))` with `vdu = clamp(2 * viewDirZ, 0, 1)` —
//   overhead there is no flattening; grazing it grows with
//   distance. The viewer's `dist = max(dist, 5.0)` clamp (:426)
//   does not affect the factor (`max(dist, 32.0)` dominates), so it
//   is not reproduced here — exactly as in the trunk.
// - `pbrPunctual` (metallic 1.0, so diffuseColor = 0 and the term
//   is purely specular): Schlick Fresnel (pow 5 on 1 - VdotH),
//   Smith-Schlick-GGX occlusion, GGX / Trowbridge-Reitz
//   distribution, `spec = F * G * D / (4 * NdotL * NdotV)`;
//   roughness floored at 8/255 (`deferredUtil.glsl:468`); `nl =
//   NdotL`; the shader clamps the punctual term to 10
//   (`waterF.glsl:323`) — the CPU reference returns the unclamped
//   term, the clamp lives in the material (see the bind note).
// - The underwater variant is STRIPPED: no PBR, no atmospherics,
//   no fresnel, no blur, no reflection probes, no depth/shoreline
//   fade — just the refracted fog colour plus the WaterFog fog term
//   in-shader. The trunk has no screenTex framebuffer copy and no
//   exclusionTex, so there is nothing for the bump distortion to
//   distort and no mask — the variant has no bump fetch at all.
//   The viewer's water pass runs with blending DISABLED; the trunk
//   keeps transparent blending (it has no screen sample to
//   overwrite with) and reuses water.mat's fog-density opacity —
//   recorded deviation, carried here.
//
// WHERE THE TERMS LAND (the shared compiled `.filamat` set —
// README "Stack"; the `.mat` source lives in the Android repo at
// committed 95f6a0fc, never copied here):
// - `water.mat`: the glint uniforms + the `textureLod` probe sample
//   + the GGX port. The shell-side bind is `WaterGlintBinding`
//   below: the `EnvironmentRenderer` bind order (uRoughness,
//   uReflectionLod, uSpecular), pushed into the water material
//   instance at the ~1/s sync cadence.
// - `underwater.mat`: the stripped variant. The shell-side bind is
//   `WaterUnderwaterBinding` below: the 7 uniforms in declaration
//   order, riding EVERY sync (so the swap never shows stale values)
//   + the eye-crossing swap itself — the water entity swaps material
//   instances when the eye crosses the plane (the viewer's pool
//   selects `&gUnderWaterProgram` vs `&gWaterProgram` per frame;
//   the trunk swaps at the ~1/s sync cadence; the bridge publishes
//   `waterUnderwater` for the view to swap on).
// - OPEN FLAG (carried from the trunk, 95f6a0fc): the rebuilt
//   `water.filamat` (32746 bytes at 95f6a0fc, up from 30550) and the
//   new `underwater.filamat` (20273 bytes) are the material sources
//   these binds target. Until the shared compiled set is rebuilt
//   from `water.mat` / `underwater.mat` at 95f6a0fc, the water
//   material does NOT declare uRoughness / uReflectionLod /
//   uSpecular and there IS no underwater material to swap to —
//   setting an undeclared parameter spams Filament's log every
//   frame, so the view must push the glint uniforms ONLY once the
//   rebuilt set is in hand, and must not swap to the underwater
//   variant until `underwater.filamat` exists. The binds below are
//   computed, never guessed — but their APPLICATION is gated on
//   the rebuilt set (O-GL-1).
//
// iOS parameters honoured (translation, never a copy of the
// Android code):
// - Double + `[Double]` triples, the Swift-side light convention
//   (`FilamentLightSpec` / `SpotProjector.swift` / `WaterFog.swift`)
//   — the Filament view converts at the boundary. The trunk works
//   in Float for the bind and Double for the resolver; the Double
//   form is the iOS light files' convention, and the test vectors
//   transliterate it exactly in float64 Python.
// - The water settings (`blurMultiplier`) arrive through
//   `SessionBridge.updateWaterSettings` — the base EEP
//   water-settings port's feed point (TODO first-Xcode-build pin,
//   same as the E-4 fog feed). Until the base port lands, the
//   defaults stand (`WaterFogSettings.default`, blurMultiplier
//   0.04 → roughness 0.08), so the glint is computed, never guessed.
// - The scene light (`lightDiffuse` / `lightDirection` / ambient)
//   arrives as the new optional `syncFilamentLights` parameters —
//   the view passes the `EnvironmentLight` resolve when it wires it
//   (O-WF-1); until then the bindings stay unbound (nil), never
//   computed from a guessed light.
// - Touch input, single-window phone/tablet form factor: the glint
//   and the underwater variant have no user-facing surface — no
//   view, no settings row. Sandbox / lifecycle: pure computation,
//   no I/O, no background execution — nothing to sandbox.
//
// NOT IN THIS CHUNK (pending, not landed — do NOT build them
// here): the rebuilt shared `.filamat` set (O-GL-1 — a build step,
// not a Swift change); the Filament world view itself (no view
// exists to push these bindings into yet — the bindings are
// computed and published, the application waits on the view, as
// with the fog bind); a live glint / underwater leg (Joe-gated).
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): Foundation only, no bridge. The feed
// points (`SessionBridge.updateWaterSettings`, the new
// `syncFilamentLights` light parameters) must pin the base `Env.
// Water` export shape first; that pin is TODO(first-Xcode-build)
// in the bridge, not guessed here.
//
// LANDED IN THIS CHUNK (mirror cycle 37 — E-4 remainder,
// Android trunk 95f6a0fc, sessions 249/250): the `WaterGlint`
// resolver (×2 bind, probe mip, WATER_SPECULAR, punctual normal,
// GGX reference) + `cubemapLevels` + the per-sync glint
// parameters (`WaterGlintParameters`, the `EnvironmentRenderer`
// glint feed) + the per-sync glint bind (`WaterGlintBinding` —
// the three uniforms in bind order) + the underwater variant
// bind (`WaterUnderwaterBinding` — the 7 uniforms in declaration
// order) + the eye-crossing swap state (`waterUnderwater`,
// published by the bridge, refreshed in `syncFilamentLights`,
// cleared with the lights). The cycle-32 water-fog half stays
// untouched (`WaterFog.swift` — the fog term is reused, not
// re-derived).
//
// STILL OPEN: first Xcode build (binding application, interop pins,
// XCFramework link); the rebuilt shared `.filamat` set (O-GL-1);
// the Filament view wiring the scene light + applying these binds
// (O-WF-1); Simulator/device login + live glint / underwater leg
// (Joe-gated).
//
// Test vectors: docs/WATER-GLINT-IOS.md §Test vectors
// (G1–G11 from the trunk's `WaterGlintTest` 11/11; G12–G16 from
// `WaterGlintMaterialTest` 5/5; G17–G20 from
// `WaterUnderwaterMaterialTest` 4/4; G21–G25 the bind + swap pins).

import Foundation

/// PBR water glint (design §6, water bullet; session 249, E-4).
/// All positions are [x, y, z] triples in world space (Z up),
/// matching the shell's `FilamentLightSpec` convention.
enum WaterGlint {
    /// `pbrPunctual` roughness floor (`deferredUtil.glsl:468`).
    static let roughnessFloor: Double = 8.0 / 255.0
    /// The default reflection-cubemap edge (`DynamicCubemap.
    /// BASE_SIZE`): 64px, 7 mip levels, max probe level 6.
    static let defaultCubemapSize = 64

    /// The effective perceptual roughness: the C++ bind
    /// (`lldrawpoolwater.cpp:254`) is `2 * max(0,
    /// blurMultiplier)`. The viewer puts no upper clamp on it, but
    /// a perceptual roughness is definitionally 0..1 and the
    /// trunk's probe-lod computation needs a bounded value, so the
    /// trunk clamps to [0, 1] — a setting above 0.5 would saturate
    /// there (recorded deviation; no stock water setting does).
    static func glintRoughness(blurMultiplier: Double) -> Double {
        min(max(2.0 * max(0.0, blurMultiplier), 0.0), 1.0)
    }

    /// Mip levels for a cubemap of edge `size` (`log2(size) + 1`;
    /// 7 for the 64px default) — the probe-mip max level is
    /// `cubemapLevels() - 1` (design §6, PBR glint; session 249).
    /// A non-power-of-two size is a programmer error, not a
    /// runtime shape — the trunk `require`s it, so does this.
    static func cubemapLevels(forSize size: Int = defaultCubemapSize) -> Int {
        precondition(size >= 1 && size & (size - 1) == 0, "cubemap size must be a power of two >= 1, got \(size)")
        // 32-bit semantics, as in the trunk's `Integer.
        // numberOfLeadingZeros` — a 64-bit `leadingZeroBitCount`
        // would count the wrong width (64 → 57, not 25).
        return 31 - Int32(size).leadingZeroBitCount + 1
    }

    /// The reflection-probe mip level (`reflectionProbeF.glsl:749`):
    /// `lod = (1 - gloss) * reflection_lods` with `1 - gloss =
    /// roughness` and `reflection_lods` the cubemap's max level,
    /// `levels - 1`.
    static func probeLod(roughness: Double, levels: Int) -> Double {
        precondition(levels >= 1, "cubemap levels must be >= 1, got \(levels)")
        return roughness * Double(levels - 1)
    }

    /// The viewer's `WATER_SPECULAR` (`lldrawpoolwater.cpp`
    /// `renderPostDeferred`): `light_diffuse` normalised (only when
    /// its length is > 0 — zero light stays zero) and scaled by
    /// `1.5 + 6 * ground_proj_sq`, where `ground_proj_sq` is the
    /// squared horizontal length of the NORMALISED light direction.
    /// So 1.5x overhead, 7.5x at the horizon.
    static func waterSpecular(lightDiffuse: [Double], lightDirection: [Double]) -> [Double] {
        let len = sqrt(lightDiffuse[0] * lightDiffuse[0] + lightDiffuse[1] * lightDiffuse[1] + lightDiffuse[2] * lightDiffuse[2])
        guard len > 0.0 else { return [0.0, 0.0, 0.0] }
        let dirLen = sqrt(lightDirection[0] * lightDirection[0] + lightDirection[1] * lightDirection[1] + lightDirection[2] * lightDirection[2])
        let groundProjSq: Double
        if dirLen > 0.0 {
            let x = lightDirection[0] / dirLen
            let y = lightDirection[1] / dirLen
            groundProjSq = x * x + y * y
        } else {
            groundProjSq = 0.0
        }
        let scale = (1.5 + 6.0 * groundProjSq) / len
        return [lightDiffuse[0] * scale, lightDiffuse[1] * scale, lightDiffuse[2] * scale]
    }

    /// The distance-flattened punctual normal (`waterF.glsl:321`):
    /// `normalize(wavef + up * max(dist, 32.0) / 32.0 * (1.0 - vdu))`
    /// with `vdu = clamp(-dot(viewVec, up) * 2, 0, 1)` (`:398`,
    /// `:411`), `viewVec` the eye->surface vector and `up` the world
    /// +Z. In trunk terms (`viewDir` is surface->camera, so
    /// `-viewDir` is the eye->surface vector and `up = (0, 0, 1)`):
    /// `vdu = clamp(2 * viewDirZ, 0, 1)`, `dist` the eye distance.
    /// Overhead (`viewDirZ = 1`) there is no flattening; grazing
    /// (`viewDirZ = 0`) it grows with distance.
    static func punctualNormal(normal: [Double], distance: Double, viewDirZ: Double) -> [Double] {
        let vdu = min(max(2.0 * viewDirZ, 0.0), 1.0)
        let factor = max(distance, 32.0) / 32.0 * (1.0 - vdu)
        let x = normal[0]
        let y = normal[1]
        let z = normal[2] + factor
        let len = sqrt(x * x + y * y + z * z)
        return [x / len, y / len, z / len]
    }

    /// One GGX punctual evaluation: the spec term and `nl`
    /// (`pbrPunctual`).
    struct Punctual: Equatable {
        let spec: [Double]
        let nl: Double
    }

    /// CPU reference of `pbrPunctual` (`deferredUtil.glsl:457-517`)
    /// for the water case (`metallic = 1.0`, so `diffuseColor = 0`
    /// and the term is purely specular): `specularColor` is the
    /// LINEAR specular colour (`specular_linear`),
    /// `perceptualRoughness` the effective roughness, `n`/`v`/`l`
    /// the flattened normal, surface->camera and surface->light
    /// directions. Returns `spec = F * G * D / (4 * NdotL * NdotV)`
    /// and `nl = NdotL`. The roughness floor (`:468`) applies here
    /// too. The shader clamps the punctual term to 10
    /// (`waterF.glsl:323`); this reference returns the unclamped
    /// term — the clamp lives in the material, not here.
    static func pbrPunctualSpec(
        specularColor: [Double], perceptualRoughness: Double,
        n: [Double], v: [Double], l: [Double]
    ) -> Punctual {
        let rough = max(perceptualRoughness, roughnessFloor)
        let alphaRoughness = rough * rough
        let reflectance = max(max(specularColor[0], specularColor[1]), specularColor[2])
        let reflectance90 = min(max(reflectance * 25.0, 0.0), 1.0)
        let h = normalized([l[0] + v[0], l[1] + v[1], l[2] + v[2]])
        let nDotL = min(max(dot(n, l), 0.001), 1.0)
        let nDotV = min(max(abs(dot(n, v)), 0.001), 1.0)
        let nDotH = min(max(dot(n, h), 0.0), 1.0)
        let vDotH = min(max(dot(v, h), 0.0), 1.0)
        // Schlick Fresnel (pow 5 on 1 - VdotH).
        let fresnelPow = pow(1.0 - vDotH, 5.0)
        let f = (0 ..< 3).map { specularColor[$0] + (reflectance90 - specularColor[$0]) * fresnelPow }
        // Smith-Schlick-GGX geometric occlusion.
        let r = alphaRoughness
        let attL = 2.0 * nDotL / (nDotL + sqrt(r * r + (1.0 - r * r) * (nDotL * nDotL)))
        let attV = 2.0 * nDotV / (nDotV + sqrt(r * r + (1.0 - r * r) * (nDotV * nDotV)))
        let g = attL * attV
        // GGX / Trowbridge-Reitz microfacet distribution.
        let roughnessSq = alphaRoughness * alphaRoughness
        let ff = (nDotH * roughnessSq - nDotH) * nDotH + 1.0
        let d = roughnessSq / (Double.pi * ff * ff)
        let denom = 4.0 * nDotL * nDotV
        return Punctual(spec: (0 ..< 3).map { f[$0] * g * d / denom }, nl: nDotL)
    }

    private static func dot(_ a: [Double], _ b: [Double]) -> Double {
        a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
    }

    private static func normalized(_ v: [Double]) -> [Double] {
        let len = sqrt(dot(v, v))
        return [v[0] / len, v[1] / len, v[2] / len]
    }
}

/// The per-sync PBR-glint parameters (design §6, water bullet;
/// mirror cycle 37) — the Swift analogue of the trunk's
/// `EnvironmentRenderer` glint feed (`EnvironmentRenderer.kt`,
/// session 249): the effective roughness (2x the blurMultiplier
/// setting), the probe mip level (roughness * (levels - 1)) and the
/// WATER_SPECULAR colour (the scaled light colour).
struct WaterGlintParameters: Equatable {
    /// The effective perceptual roughness (`2 * blurMultiplier`,
    /// clamped to [0, 1]).
    let roughness: Double
    /// The reflection-probe mip level (`roughness * (levels - 1)`).
    let reflectionLod: Double
    /// The WATER_SPECULAR colour (the scaled light colour).
    let specular: [Double]

    /// Resolve the per-sync parameters from the water settings +
    /// the scene light — the `EnvironmentRenderer` glint feed.
    /// `levels` is the reflection cubemap's mip count (7 for the
    /// 64px default — the trunk's `DynamicCubemap.levelsFor()`).
    init(
        blurMultiplier: Double = WaterFogSettings.default.blurMultiplier,
        lightDiffuse: [Double],
        lightDirection: [Double],
        levels: Int = WaterGlint.cubemapLevels()
    ) {
        let rough = WaterGlint.glintRoughness(blurMultiplier: blurMultiplier)
        self.roughness = rough
        self.reflectionLod = WaterGlint.probeLod(roughness: rough, levels: levels)
        self.specular = WaterGlint.waterSpecular(lightDiffuse: lightDiffuse, lightDirection: lightDirection)
    }
}

/// One material parameter the Filament view pushes into the water
/// material instance — the `EnvironmentRenderer` `setParameter`
/// call, as data. The view owns the real instance; the binding owns
/// the values, so the bind is testable without Filament.
enum WaterGlintUniform: Equatable {
    case float(name: String, value: Double)
    case float3(name: String, value: [Double])
}

/// The per-sync PBR-glint bind (design §6, water bullet; mirror
/// cycle 37) — the Swift analogue of the trunk's
/// `EnvironmentRenderer` glint bind (session 249): the parameter
/// values the Filament view pushes into the water material instance
/// at the ~1/s sync cadence. The term itself lives in the shared
/// compiled `.filamat` set (the iOS renderer uses the same set as
/// Android; the `.mat` source lives in the Android repo — see
/// docs/WATER-GLINT-IOS.md). The view must push these three uniforms
/// ONLY into the water instance, and ONLY once the rebuilt set (O-GL-1)
/// declares them — setting an undeclared parameter spams Filament's
/// log every frame.
struct WaterGlintBinding: Equatable {
    /// The per-sync glint parameters (roughness, probe lod, specular).
    let parameters: WaterGlintParameters

    /// The material parameters in the order the view pushes them —
    /// the `EnvironmentRenderer` assignment order (3).
    var uniforms: [WaterGlintUniform] {
        [
            .float(name: "uRoughness", value: parameters.roughness),
            .float(name: "uReflectionLod", value: parameters.reflectionLod),
            .float3(name: "uSpecular", value: parameters.specular),
        ]
    }
}

/// The per-sync underwater-variant bind (design §6, water bullet;
/// mirror cycle 37) — the Swift analogue of the trunk's
/// `EnvironmentRenderer` underwater bind (session 249): the
/// parameter values the Filament view pushes into the underwater
/// material instance. The 7 uniforms ride EVERY sync (so the swap
/// never shows stale values), in `underwater.mat` declaration
/// order. The variant is STRIPPED (no reflection, no glint, no
/// fresnel) — these are the only uniforms it declares; pushing a
/// glint uniform into it would spam Filament's log. The view must
/// push these ONLY into the underwater instance, and ONLY once the
/// rebuilt set (O-GL-1) provides `underwater.filamat`.
struct WaterUnderwaterBinding: Equatable {
    /// The per-sync fog parameters (density already modified for the
    /// underwater state — the eye is below the plane while this
    /// material is bound).
    let fogParameters: WaterFogParameters
    /// The live eye (camera) position in world space — the
    /// `uCameraPos` uniform, pushed per sync (the fog's eye terms
    /// move with the camera).
    let eye: [Double]
    /// The surface ambient (`EnvironmentLight.ambient`) — the
    /// `uSurfaceAmbient` uniform.
    let surfaceAmbient: [Double]
    /// The scene light colour (`EnvironmentLight.lightDiffuse`) —
    /// the `uLightColor` uniform.
    let lightColor: [Double]

    /// The material parameters in the order the view pushes them —
    /// the `underwater.mat` declaration order (7).
    var uniforms: [WaterGlintUniform] {
        [
            .float3(name: "uFogColor", value: fogParameters.fogColor),
            .float(name: "uFogDensity", value: fogParameters.fogDensity),
            .float(name: "uFogKS", value: fogParameters.fogKS),
            .float(name: "uWaterHeight", value: fogParameters.waterHeight),
            .float3(name: "uCameraPos", value: eye),
            .float3(name: "uSurfaceAmbient", value: surfaceAmbient),
            .float3(name: "uLightColor", value: lightColor),
        ]
    }
}
