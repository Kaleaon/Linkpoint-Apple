// Linkpoint for iOS — water fog / underwater look (E-4, design §6).
//
// The pure-Swift mirror of the Android trunk's `WaterFog.kt`
// (Kaleaon/Linkpoint-Android remote main 06997212, local d137723,
// sessions 247/248, COMPLETE ~09:06 CST 2026-12-01): the viewer's
// `cameraUnderWater` + `getModifiedWaterFogDensity` +
// `waterFogKS` + the `getWaterFogViewNoClip` math in world space.
//
// PRIMARY SOURCES (Android trunk, read 2026-12-01; the trunk's
// pins are the official viewer at cf58687 — full
// cf5868712b8a6cad93f7bdca550206a318f6c7fa):
// - `waterFogF.glsl` (144 lines) — `getWaterFogViewNoClip`
//   (:40-73), `applyWaterFogViewLinear` (:103-110), `F = 0.98`
//   (:111).
// - `LLSettingsVOWater::applySpecial`
//   (`llsettingsvo.cpp:1063+`) — the per-sync fog uniforms.
// - `getModifiedWaterFogDensity`
//   (`llsettingswater.cpp:378-401`) — the underwater density
//   modifier, with the BUG-233797/233798 negative-density rule
//   (:394).
// - `cameraUnderWater` (`llviewercamera.cpp:700-721`).
// - `waterFogKS = 1 / max(light_dir.z, 0.3)`
//   (`llsettingsvo.cpp:1123`); `WATER_FOG_LIGHT_CLAMP`
//   (`llsettingsvo.h:149`, defined `llsettingsvo.cpp:916`).
// - `DEFAULT_WATER_HEIGHT` (`indra_constants.h:158`).
// - `applySkyAndWaterFog` callers: `fullbrightF.glsl:92`
//   IS_ALPHA, `materialF.glsl:419` BLEND, `alphaF.glsl:305`,
//   `pbralphaF.glsl:214`, `pbrmetallicroughnessF.glsl:318`
//   ALPHA_BLEND — the alpha passes ONLY, never the opaque lit
//   path, whose objects are fogged through the water surface's
//   framebuffer sample (`waterF.glsl:282-283`).
// - `srgb_to_linear` (`srgbF.glsl:26-42`) — the fog colour is
//   linearised in-shader (`waterFogF.glsl:73`).
//
// THE MODEL (verbatim from the trunk — do NOT "simplify" it):
// - Camera-under-water is strictly `eyeZ < waterHeight`
//   (the trunk has no mirror pass, so the viewer's mirror-pass
//   / no-region false branches do not apply).
// - Modified density: above water the raw density returns
//   unchanged; only underwater AND `fogMod > 0` does it
//   modify — the modifier is clamped to [0, 10], the density
//   is set to 1.0 if it is negative and the modifier is
//   non-integer, then `density = pow(density, fogMod)`.
// - `waterFogKS = 1 / max(lightDir.z, 0.3)`.
// - `getWaterFogViewNoClip` in world space (Z up): the
//   eye→fragment ray replaces the eye-space `pos`, the plane
//   is `z = waterHeight`, and `waterPlane.w > 0` (eye above)
//   becomes the ray–plane intersection while the eye-below
//   case starts the ray at the eye — the same two branches as
//   the viewer (`waterFogF.glsl:91`).
// - A fragment above the plane is returned unchanged (the
//   viewer would run `atmosFragLighting` there; the trunk has
//   no such term — E-2 CLOSED). Below it the colour is
//   multiplied by D and the linear fog colour × L is added.
// - Shoreline / depth fade is implemented via the shared sampleable
//   refraction depth buffer (`uRefractionDepthMap`, `uShoreFadeDepth`,
//   `uShoreFoamDepth`, `uShoreFoamStrength`) in `water.mat` and `water_lit.mat`.
//
// WHERE THE TERM LANDS (the shared compiled `.filamat` set —
// README "Stack"; the `.mat` source lives in the Android repo
// at committed d137723, never copied here):
// - `prim_blend.mat` (transparent unlit): the fog runs in
//   `material()` as `waterFog(finalColor, getWorldPosition())`
//   — a trunk adaptation, not the viewer's exact EOTF: the
//   unlit path is display-encoded end to end, so its fog
//   linearises the colour with pow 2.2 and re-encodes with
//   pow 1/2.2 (the same gamma pair the material already uses).
// - `prim_lit_mask.mat` (masked lit): the fog is Filament's
//   `postLighting` hook on the linear pre-tone-mapping colour,
//   so the viewer formula applies verbatim — multiply by D,
//   add the linear fog colour × L.
// - `prim_lit.mat` (opaque), `terrain.mat` and `prim.mat`
//   get NO term, viewer-faithfully. The masked-fullbright
//   faces share `prim.mat` (a recorded trunk gap — they take
//   no fog either).
// - The shell-side bind is `WaterFogBinding` below: the
//   `Materials.refog` analogue — the five fog uniforms the
//   Filament view pushes into every cached blend (unlit
//   transparent) and masked-lit instance every frame, with
//   the live eye position. Instances created after a bind
//   start with the material defaults until the next frame's
//   call — at most one frame of lag, the same contract as
//   the projector bind (`ProjectorMaterialBinding`).
// - OPEN FLAG (carried from the trunk, session 247): the
//   `postLighting` hook's order vs `postLightingColor` (the
//   s246 projector term) inside Filament 1.53.4 is not
//   pinned — a textured spot shining on an underwater masked
//   face may escape the fog.
//
// iOS parameters honoured (translation, never a copy of the
// Android code):
// - Double + `[Double]` triples, the Swift-side light
//   convention (`FilamentLightSpec` / `SpotProjector.swift`)
//   — the Filament view converts at the boundary. The trunk
//   works in Float for the bind and Double for the resolver;
//   the Double form is the iOS light files' convention, and
//   the test vectors transliterate it exactly in float64
//   Python.
// - The water settings (`fogColor` / `fogDensity` /
//   `fogMod` / `waterHeight`) arrive through
//   `SessionBridge.updateWaterSettings` — the base EEP
//   water-settings port's feed point (TODO first-Xcode-build
//   pin, same as the E-3 `updateLight` feed). Until the base
//   port lands, the defaults below (`Env.DEFAULT_WATER`) are
//   the settings, so the fog is computed, never guessed.
// - The light direction's z comes into `syncFilamentLights`
//   as `lightDirectionZ` (default 0.85 — the trunk's
//   `Materials.kt` default `fogKS = 1.0/0.85`); the Filament
//   view passes the scene light's z when it wires
//   `EnvironmentLight` (open item O-WF-1).
// - Touch input, single-window phone/tablet form factor: the
//   fog has no user-facing surface — no view, no settings
//   row. Sandbox / lifecycle: pure computation, no I/O, no
//   background execution — nothing to sandbox.
//
// NOT IN THIS CHUNK (pending, not landed — do NOT build
// them here): the `gUnderWaterProgram` surface variant and
// the PBR glint (`blurMultiplier` → roughness, including
// the ×2 bind). Both stay open after this chunk; the
// `blurMultiplier` field is part of the water settings the
// base port will carry, but no glint term is computed here.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): Foundation only, no bridge. The
// feed point (`SessionBridge.updateWaterSettings`) must pin
// the base `Env.Water` export shape first; that pin is
// TODO(first-Xcode-build) in the doc, not guessed here.
//
// LANDED IN THIS CHUNK (mirror cycle 32 — the E-4 water-fog
// term, Android trunk d137723, sessions 247/248): the
// `WaterFog` resolver (camera-under-water detection,
// modified density, waterFogKS, getWaterFogViewNoClip in
// world space) + the per-frame refog bind
// (`WaterFogBinding` — the `Materials.refog` analogue, the
// five fog uniforms the Filament view pushes into its blend
// and masked-lit instances) + the per-sync parameter resolve
// (`WaterFogParameters`, the `EnvironmentRenderer` fog feed)
// + the `SessionBridge` wiring (`waterFogBinding`
// refreshed in `syncFilamentLights`, cleared with the
// lights). The term itself lives in the shared compiled
// `.filamat` set (the iOS renderer uses the same set as
// Android; the `.mat` source lives in the Android repo —
// see docs/WATER-FOG-IOS.md).
//
// STILL OPEN: first Xcode build (binding application,
// interop pins, XCFramework link); Filament view wiring the
// light-direction z + the water-settings feed (O-WF-1 /
// O-WF-2); Simulator/device login + live fog leg
// (Joe-gated); the `postLighting` hook order vs
// `postLightingColor` (carried open flag); the
// gUnderWaterProgram surface variant + PBR glint (pending,
// not this chunk).
//
// Test vectors: docs/WATER-FOG-IOS.md §Test vectors
// (W1–W14, mirrored from the trunk's `WaterFogTest` 14/14;
// W15–W20 from `WaterFogMaterialTest` 6/6; W21–W25 pin the
// binding uniform list + the per-sync resolve).

import Foundation

/// Water fog — the underwater look for objects seen through
/// water (design §6, underwater bullet; session 247, E-4).
/// All positions are [x, y, z] triples in world space (Z up),
/// matching the shell's `FilamentLightSpec` convention.
enum WaterFog {
    /// The viewer's F constant (`waterFogF.glsl:111`, `F = 0.98`).
    static let fogF: Double = 0.98
    /// `WATER_FOG_LIGHT_CLAMP` (`llsettingsvo.h:149`, defined
    /// `llsettingsvo.cpp:916`).
    static let waterFogLightClamp: Double = 0.3
    /// `DEFAULT_WATER_HEIGHT` (`indra_constants.h:158`).
    static let defaultWaterHeight: Double = 20.0
    /// The default water fog colour (`Env.DEFAULT_WATER.fogColor`,
    /// sRGB as parsed from the water settings — the shaders
    /// linearise it, as the viewer does
    /// (`srgb_to_linear(kc.rgb)`, `waterFogF.glsl:73`).
    static let defaultFogColor: [Double] = [0.0156, 0.149, 0.2509]
    /// The default water fog density
    /// (`Env.DEFAULT_WATER.fogDensity`).
    static let defaultFogDensity: Double = 2.0
    /// The default fog modifier (`Env.DEFAULT_WATER.fogMod` —
    /// only changes the density underwater).
    static let defaultFogMod: Double = 0.25
    /// The stand-in light-direction z behind the trunk's
    /// `Materials.kt` default `fogKS = 1.0/0.85` — the value
    /// used until the Filament view passes the scene light's
    /// z into `syncFilamentLights` (O-WF-1). NOT a physical
    /// constant; do not "fix" it to the current sun angle.
    static let defaultLightDirectionZ: Double = 0.85

    /// Camera-below-water detection (`cameraUnderWater`,
    /// `llviewercamera.cpp:700-721`): mirror pass or no region
    /// → false in the viewer; otherwise `origin.z <
    /// region->getWaterHeight()`. The trunk has no mirror pass,
    /// so this is just the height comparison, strictly below.
    /// NOT ported: the viewer's `updateCameraLocation` keeps
    /// the camera 0.2 m (`MIN_DIST_TO_WATER`) above/below the
    /// surface — the trunk camera may sit exactly at the plane.
    static func cameraUnderWater(eyeZ: Double, waterHeight: Double) -> Bool {
        eyeZ < waterHeight
    }

    /// `getModifiedWaterFogDensity`
    /// (`llsettingswater.cpp:378-401`): above water the raw
    /// density is returned unchanged; only when underwater AND
    /// `fogMod > 0` does it modify — the modifier is clamped
    /// to [0, 10] (:384), the density is set to 1.0 if it is
    /// negative and the modifier is non-integer (:394,
    /// BUG-233797/233798), then `density = pow(density,
    /// fogMod)` (:398).
    static func modifiedWaterFogDensity(
        density: Double, fogMod: Double, underwater: Bool
    ) -> Double {
        if !underwater || fogMod <= 0 { return density }
        let mod = min(max(fogMod, 0), 10)
        var d = density
        if d < 0 && mod.truncatingRemainder(dividingBy: 1) != 0 { d = 1.0 }
        return pow(d, mod)
    }

    /// `waterFogKS = 1 / max(lightDir.z, 0.3)`
    /// (`llsettingsvo.cpp:1123`).
    static func waterFogKS(lightDirZ: Double) -> Double {
        1.0 / max(lightDirZ, waterFogLightClamp)
    }

    /// sRGB EOTF (display → linear) — the formula cmgen
    /// applies to the PNG on input (`DynamicSH.srgbToLinear`
    /// in the trunk; `srgbF.glsl:26-42` in the viewer). The
    /// fog colour is linearised with it, exactly as the
    /// viewer does (`waterFogF.glsl:73`,
    /// `srgb_to_linear(kc.rgb)`).
    static func srgbToLinear(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    /// The fog for one fragment: the linear fog colour scaled
    /// by L, and the D attenuation.
    struct Fog: Equatable {
        let rgb: [Double]
        let alpha: Double
    }

    /// `getWaterFogViewNoClip`, ported to world space
    /// (`waterFogF.glsl:40-73`). `fragPos`/`eyePos` are
    /// world-space positions (Z up); `density` is the
    /// (already modified) fog density; `ks` is `waterFogKS`;
    /// `fogColor` is the parsed sRGB fog colour — it is
    /// linearised here, exactly as the viewer does
    /// (`srgb_to_linear(kc.rgb)` at :73). Returns the linear
    /// fog colour times L, and D — the caller multiplies the
    /// fragment colour by D and adds the fog rgb
    /// (`applyWaterFogViewLinearNoClip` :94-100).
    ///
    /// World-space reading of the eye-space original: `view
    /// = normalize(pos)` is the eye→fragment ray; `es =
    /// -(dot(view, waterPlane.xyz))` is `-view.z` for the
    /// world up normal; `e0 = max(-waterPlane.w, 0)` is the
    /// eye depth below the surface, `max(waterHeight - eyeZ,
    /// 0)`; `int_v` is the ray–plane intersection when the
    /// eye is above, the eye itself when below; `depth` is
    /// the length from that entry point to the fragment and
    /// `l = max(depth, 0.1)`.
    static func waterFogViewNoClip(
        fragPos: [Double], eyePos: [Double], waterHeight: Double,
        density: Double, ks: Double, fogColor: [Double]
    ) -> Fog {
        let view = SceneMath.normalized([
            fragPos[0] - eyePos[0],
            fragPos[1] - eyePos[1],
            fragPos[2] - eyePos[2],
        ])
        let es = -view[2]
        let e0 = max(waterHeight - eyePos[2], 0)
        let intV: [Double]
        if eyePos[2] < waterHeight {
            intV = eyePos
        } else {
            let t = (waterHeight - eyePos[2]) / view[2]
            intV = [
                eyePos[0] + view[0] * t,
                eyePos[1] + view[1] * t,
                eyePos[2] + view[2] * t,
            ]
        }
        let depth = length([
            fragPos[0] - intV[0],
            fragPos[1] - intV[1],
            fragPos[2] - intV[2],
        ])
        let l = max(depth, 0.1)
        let kd = density
        let f = fogF
        let t1 = -kd * pow(f, ks * e0)
        let t2 = kd + ks * es
        let t3 = pow(f, t2 * l) - 1.0
        let light = pow(min(t1 / t2 * t3, 1.0), 1.0 / 1.7)
        let d = pow(f, l * kd)
        let linear = fogColor.map(srgbToLinear)
        return Fog(rgb: [linear[0] * light, linear[1] * light, linear[2] * light], alpha: d)
    }

    /// `applyWaterFogViewLinear` (`waterFogF.glsl:103-110`):
    /// a fragment above the water plane is returned
    /// unchanged; below it the NoClip fog applies
    /// (`color.rgb *= D; color.rgb += fogLinear * L`).
    /// `color` is the fragment colour in the caller's
    /// working space; the fog rgb is linear, as the viewer
    /// computes it. A fragment exactly at the plane is NOT
    /// above it, so the fog applies (depth 0 → l 0.1).
    static func applyWaterFog(
        color: [Double], fragPos: [Double], eyePos: [Double], waterHeight: Double,
        density: Double, ks: Double, fogColor: [Double]
    ) -> [Double] {
        if fragPos[2] > waterHeight { return color }
        let fog = waterFogViewNoClip(
            fragPos: fragPos, eyePos: eyePos, waterHeight: waterHeight,
            density: density, ks: ks, fogColor: fogColor
        )
        return [
            color[0] * fog.alpha + fog.rgb[0],
            color[1] * fog.alpha + fog.rgb[1],
            color[2] * fog.alpha + fog.rgb[2],
        ]
    }

    private static func length(_ v: [Double]) -> Double {
        sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
    }
}

/// The per-sync water-fog parameters (design §6, underwater
/// bullet; mirror cycle 32) — the Swift analogue of the
/// trunk's `Lighting` fog fields (`Materials.kt`, session
/// 247) as fed by `EnvironmentRenderer` (:334-348): the fog
/// colour (sRGB as parsed — the shaders linearise it), the
/// density already modified for the underwater state, KS,
/// and the region water height.
struct WaterFogParameters: Equatable {
    /// Water-fog colour, sRGB as parsed from the water
    /// settings. Default is `Env.DEFAULT_WATER.fogColor`.
    let fogColor: [Double]
    /// Water-fog density, already modified for the
    /// underwater state (`WaterFog.modifiedWaterFogDensity`).
    /// Default is `Env.DEFAULT_WATER.fogDensity` (2.0; the
    /// default fogMod 0.25 only changes it underwater).
    let fogDensity: Double
    /// `waterFogKS = 1 / max(lightDir.z, 0.3)`
    /// (`llsettingsvo.cpp:1123`).
    let fogKS: Double
    /// Region water height (RegionHandshake, default 20).
    let waterHeight: Double

    /// The defaults (`Env.DEFAULT_WATER` + the stand-in
    /// light-direction z 0.85): the eye-above-water
    /// parameters, density unmodified — resolved with the eye
    /// 10 m above the plane, so `cameraUnderWater` is false.
    static let `default` = WaterFogParameters(
        eyeZ: WaterFog.defaultWaterHeight + 10
    )

    /// Resolve the per-sync parameters from the water
    /// settings + the scene light direction + the live eye
    /// height — the `EnvironmentRenderer` fog feed
    /// (`EnvironmentRenderer.kt:334-348`, session 247): the
    /// eye-below test drives the modified density here, and
    /// the eye position itself is pushed per frame by the
    /// bind (`WaterFogBinding`), so the fog tracks the live
    /// camera rather than the ~1/s sync cadence.
    init(
        fogColor: [Double] = WaterFog.defaultFogColor,
        fogDensity: Double = WaterFog.defaultFogDensity,
        fogMod: Double = WaterFog.defaultFogMod,
        waterHeight: Double = WaterFog.defaultWaterHeight,
        lightDirectionZ: Double = WaterFog.defaultLightDirectionZ,
        eyeZ: Double
    ) {
        let eyeBelow = WaterFog.cameraUnderWater(eyeZ: eyeZ, waterHeight: waterHeight)
        self.fogColor = fogColor
        self.fogDensity = WaterFog.modifiedWaterFogDensity(
            density: fogDensity, fogMod: fogMod, underwater: eyeBelow
        )
        self.fogKS = WaterFog.waterFogKS(lightDirZ: lightDirectionZ)
        self.waterHeight = waterHeight
    }
}

/// The water settings the shell knows (design §6, E-4) —
/// the `Env.Water` fields the fog needs, as fed by
/// `SessionBridge.updateWaterSettings` (the base EEP
/// water-settings port's feed point). The `blurMultiplier`
/// field is carried here for the pending PBR-glint chunk
/// (it feeds roughness there) but no glint term is computed
/// in this chunk.
struct WaterFogSettings: Equatable {
    let fogColor: [Double]
    let fogDensity: Double
    let fogMod: Double
    let waterHeight: Double
    /// `Env.Water.blurMultiplier` — carried for the pending
    /// PBR-glint chunk only; unused by the fog term.
    let blurMultiplier: Double

    static let `default` = WaterFogSettings(
        fogColor: WaterFog.defaultFogColor,
        fogDensity: WaterFog.defaultFogDensity,
        fogMod: WaterFog.defaultFogMod,
        waterHeight: WaterFog.defaultWaterHeight,
        blurMultiplier: 0.04
    )
}

/// One material parameter the Filament view pushes into a
/// blend or masked-lit material instance — the
/// `Materials.refog` `setParameter` call, as data. The view
/// owns the real instances; the binding owns the values, so
/// the bind is testable without Filament.
enum WaterFogUniform: Equatable {
    case float(name: String, value: Double)
    case float3(name: String, value: [Double])
}

/// The per-frame water-fog bind (design §6, underwater
/// bullet; mirror cycle 32) — the Swift analogue of the
/// trunk's `Materials.refog` (`Materials.kt`, session 247):
/// the parameter values the Filament view pushes into every
/// cached blend (unlit transparent) and masked-lit material
/// instance, for the fog term in `prim_blend.mat` /
/// `prim_lit_mask.mat`. The iOS renderer uses the same
/// compiled `.filamat` set as Android (README "Stack"), so
/// the term itself is the shared material source — this
/// struct is the shell-side bind, not a second shader. The
/// view pushes the binding every frame — the fog's eye terms
/// (e0, the ray–plane entry) move with the camera, so the
/// ~1/s environment cadence would lag them. Instances
/// created after a bind start with the material defaults
/// until the next frame's call, at most one frame of lag.
/// The opaque lit instances take NONE: the viewer fogs no
/// opaque object directly (`materialF` non-BLEND never calls
/// `applySkyAndWaterFog`) — setting a parameter a material
/// does not declare would spam Filament's log every frame,
/// so the view must push these five uniforms ONLY into
/// blend + masked-lit instances, never into opaque lit,
/// terrain, or opaque unlit ones.
struct WaterFogBinding: Equatable {
    /// The per-sync fog parameters (density already
    /// modified for the underwater state).
    let parameters: WaterFogParameters
    /// The live eye (camera) position in world space — the
    /// `uEyePos` uniform, pushed per frame.
    let eye: [Double]

    /// The material parameters in the order the view pushes
    /// them — the `Materials.refog` assignment list (5,
    /// matching the 5 declarations the
    /// `WaterFogMaterialTest` pins in both fogged
    /// materials).
    var uniforms: [WaterFogUniform] {
        [
            .float3(name: "uWaterFogColor", value: parameters.fogColor),
            .float(name: "uWaterFogDensity", value: parameters.fogDensity),
            .float(name: "uWaterFogKS", value: parameters.fogKS),
            .float(name: "uWaterHeight", value: parameters.waterHeight),
            .float3(name: "uEyePos", value: eye),
        ]
    }
}

/// Default shoreline feathering and procedural shallow-water foam parameters
/// matching `materials/water.mat` and `materials/water_lit.mat`.
enum WaterShorelineDefaults {
    static let shoreFadeDepthMeters: Float = 0.35
    static let shoreFoamDepthMeters: Float = 0.65
    static let shoreFoamStrength: Float = 0.55
}

/// Pure-Swift directional shadow switching policy for water surfaces (`water.mat` vs `water_lit.mat`).
struct WaterShadowSwitchState: Equatable {
    let hasLitMaterial: Bool
    private(set) var useLitWater: Bool = false

    struct Decision: Equatable {
        let useLitWater: Bool
        let receiveShadows: Bool
        let materialChanged: Bool
    }

    init(hasLitMaterial: Bool) {
        self.hasLitMaterial = hasLitMaterial
    }

    mutating func resolve(shadowsActive: Bool, isUnderwater: Bool) -> Decision {
        let desiredLit = hasLitMaterial && shadowsActive && !isUnderwater
        let changed = desiredLit != useLitWater
        useLitWater = desiredLit
        return Decision(
            useLitWater: desiredLit,
            receiveShadows: desiredLit,
            materialChanged: changed
        )
    }
}
