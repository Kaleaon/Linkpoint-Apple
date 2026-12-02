// Linkpoint for iOS — glow / bloom (E-5, design §6).
//
// Pure-Swift mirror of the Android trunk's glow/bloom model
// (Kaleaon/Linkpoint-Android, core/scene/Glow.kt — READ-ONLY reference,
// session 256, UNVERIFIED: that session timed out during verification
// and the trunk tree is dirty; the legs here pin design §6, NOT
// Glow.kt, and flag any divergence). Authority is design §6 as
// written by session 256: pinned official viewer cf58687
// (spec-capture browser-task:29bf4cd3) + Filament 1.81 BloomOptions
// (`filament/include/filament/Options.h`, v1.81.0, raw read 19:36 CST).
//
// Viewer chain (`indra/newview/pipeline.cpp`, 11,561 lines — there is
// no `llpipeline.cpp` at this commit): `renderFinalize` (`:8027`)
// runs `generateLuminance` (`:8054`), `generateExposure` (`:8055`),
// `tonemap` (`:8061`), then `generateGlow(&mPostPingMap)` (`:8076`)
// and `combineGlow(source, target)` (`:8081`) unconditionally every
// frame; the gate is inside `generateGlow` (`:7370`,
// `if (sRenderGlow)` — else it just clears `mGlow[1]`, so the
// combine adds black, a no-op). `sRenderGlow` is set in
// `LLViewerShaderMgr::setShaders()` (`llviewershadermgr.cpp:579`)
// from the `RenderGlow` setting, and forced false if the glow
// shaders fail to load.
//
// `generateGlow` (`:7367–7475`): the extract reads the TONEMAPPED
// final image (`mPostPingMap`, bound as `DIFFUSE_MAP`, `:7405–7408`)
// — NOT the deferred emissive buffer directly — and writes
// `mGlow[2]`; the blur ping-pongs `mGlow[0]`/`mGlow[1]` with
// `gGlowProgram`, first pass reading `mGlow[2]`, horizontal delta on
// even passes, vertical on odd, ending in `mGlow[1]`; `combineGlow`
// (`:7812–7831`) binds `DEFERRED_DIFFUSE` = the tonemapped image and
// `DEFERRED_EMISSIVE` = `mGlow[1]` and draws a screen triangle
// through `gGlowCombineProgram`. The combine shader is
// `class1/interface/glowcombineF.glsl` (38 lines, all lowercase —
// the `class1/effects/glowCombineF.glsl` path 404s at cf58687) and
// is a pure per-pixel addition: `frag_color = texture(diffuseRect,
// tc) + texture(emissiveRect, tc)` — no strength, clamping or
// tonemapping.
//
// Extract (`class1/effects/glowExtractF.glsl`, 63 lines): `lum =
// smoothstep(minLuminance, minLuminance + 1, dot(col.rgb,
// lumWeights))`, `warmth` the same shape over the max weighted
// channel; `frag_color.a = max(col.a, mix(lum, warmth,
// warmthAmount) * maxExtractAlpha)`. The `minLuminance` uniform is
// HARDCODED to 9999 (`pipeline.cpp:7381`) — the
// `RenderGlowMinLuminance` setting (default 9999,
// `settings.xml:9018`) is never read and is effectively inert — so
// at the defaults lum and warmth are 0 and the extract alpha is just
// the image alpha. The brightness auto-glow path never triggers at
// the defaults; the glow that reaches the blur is the image alpha,
// which the separate PASS_GLOW pass sets from the per-face TE glow
// (see below). The noise/dither path binds `mTrueNoiseMap` — a
// PROCEDURAL 128×128 texture (`ll_frand()*2-1`, `GL_RGB16F`,
// `TFO_POINT`), created in `createGLBuffers` — not an asset and not
// IMG_BLOOM1, so there is no default UUID for it; it is on by
// default (`RenderGlowNoise` = 1).
//
// Object side: a face registers into PASS_GLOW (or PASS_GLTF_GLOW)
// when `!is_alpha && sRenderGlow && te->getGlow() > 0.f`
// (`llvovolume.cpp:6941–6948`) — glow does NOT need fullbright. The
// TE glow becomes the alpha of the per-vertex emissive attribute
// (`LLColor4U(0, 0, 0, glow)`, `llface.cpp:2133–2151`, glow scaled
// 0–255), and `rebuildGeom` (`llvovolume.cpp:5917–5920`) adds
// MAP_EMISSIVE to every vertex mask when any TE glows, to preserve
// batching. The PBR opaque path does NOT consume TE glow:
// `pbropaqueV.glsl` has no emissive vertex input and
// `pbropaqueF.glsl:103–104/:119–120` emissive is material
// `emissiveColor * emissiveMap` only (alpha 0) — TE glow's rendering
// path is the separate glow pass, not the PBR emissive output.
// (Which shader consumes the TYPE_EMISSIVE vertex alpha into the
// final image alpha — candidates `gDeferredEmissiveProgram` /
// `gPBRGlowProgram` — and the exact formula were NOT line-verified
// at cf58687; recorded, not guessed.)
//
// Filament route DECIDED (design §6 — this closes the "Filament
// post-processing route" open question): Filament 1.81's built-in
// bloom (`View.setBloomOptions`, `Options.h:271–383` at v1.81.0),
// NOT a custom extract/blur/combine chain. Mapping, all from the
// viewer defaults below:
// - `RenderGlow` → `BloomOptions.enabled` (+ the post-processing
//   gate — bloom only runs with post-processing on, so the view is
//   post-processed iff glow is on, exactly like the viewer's
//   `sRenderGlow` gate inside `generateGlow`).
// - `RenderGlowStrength` 0.325 → `strength` (Filament range 0–1).
// - `RenderGlowResolutionPow` 9 → `resolution` =
//   `glowBufferResolution` = 512 (Filament: minor-axis resolution,
//   silently clamped to `[2^levels, min(original, 4096)]`).
// - `RenderGlowIterations` 2 → `levels` = kernel passes = 4
//   (Filament: "number of successive blurs", 3–12; the trunk
//   clamps into that range).
// - Combine is pure addition → `blendMode` ADD (Filament:
//   "modulated by the strength parameter and added to the scene").
// - `threshold` = true: Filament applies "a threshold at 1.0 on the
//   source image" (`Options.h:251–253`). That is what makes the
//   mapping work: the trunk's unlit materials already add `uGlow`
//   to the fragment colour (`prim.mat:54`, `c.rgb * light + c.rgb *
//   uGlow`), so a glowing face exceeds 1.0 and the threshold picks
//   it up — the analogue of the viewer's alpha-driven extract,
//   which has no Filament counterpart. The mismatch is recorded
//   honestly: Filament blooms ANY pixel over 1.0, not only glow
//   faces, while the viewer blooms only the glow alpha (auto-glow
//   inert at the defaults). The trunk's materials tone-map
//   in-shader (`toneMapSky`) and stay ≤ 1.0 without the `uGlow`
//   additive, so in practice the threshold fires on glowing faces;
//   on-device tuning is owed, not faked.
// - `RenderGlowWidth` 1.3 has NO Filament analogue — Filament's
//   blur spread comes from `resolution` + `levels`, not a sample
//   width; the viewer `delta = width / glow_res` (halved when
//   `pow < 9`) is kept here for the record and for the mirror
//   shells.
// - `RenderGlowHDR` 0 → the viewer glow buffers are `GL_RGBA`;
//   Filament bloom works on its own HDR buffer — no trunk action.
// - The noise/dither path has no Filament analogue (no noise input
//   on `BloomOptions`) and is dropped.
// - Tone mapping: the trunk's materials already output
//   display-ready colour, so the view uses `ToneMapping.LINEAR`
//   when post-processing is on — the post chain must not tone-map
//   twice.
// - `RenderGlowMinLuminance` is inert in the viewer (hardcoded
//   9999) and is carried here only as the default, so a future
//   settings UI cannot "fix" it into doing something the viewer
//   does not do.
//
// This file is the model + the pure resolvers only — no renderer
// consumes it yet (renderer-pending). The Filament-on-Metal world
// view wires it through `SessionBridge.syncGlow` (see
// docs/GLOW-BLOOM-IOS.md): the bridge publishes the resolved
// `GlowBloomOptions` + the post-processing gate, and the view
// applies them. The settings toggle lives in
// `GlowSettingsView.swift` (Settings → Graphics → Glow / bloom).
//
// BASE STATUS (read-only; base-seed local HEAD 9ab9dd4, U-67 in
// flight there, NOT modified): linkpoint-base does NOT have E-5 —
// there is no Glow model in base commonMain. The only glow in base
// is the per-face TE glow attribute (`TextureEntry.glow`,
// `core/scene/TextureEntry.kt:12`, parsed `:100–103` — the 0–1
// per-face value the viewer turns into PASS_GLOW alpha). This
// model is therefore a pure-Swift mirror of the Android trunk's
// `Glow.kt`, not a mapping off a base type. If base ever gains a
// Glow model, the shell reads it directly and this file becomes a
// thin mapping — until then, do NOT invent a base surface here.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): this file imports Foundation only and
// bridges nothing — it is pure Swift over plain Float triples, so
// it compiles standalone. There is no base type to pin yet.
//
// DIVERGENCE — DECIDED (Apple loop session 407, ~20:40 CST, revised
// from its ~20:38 keep-per-account call; implemented in the staged
// files by mirror cycle 46): ALIGN TO GLOBAL AS INTERIM. The
// cycle-45 brief said per-account, but the landed evidence is
// 3× global-interim — the Android trunk persists it GLOBALLY
// (`Prefs.glowOn`, `data/Prefs.kt:65`, `sp.getBoolean("glow_on",
// GLOW_DEFAULT)`), macOS landed a single global key
// (`linkpoint.glowSettings`, verified by API blob read at
// `67c42a239`), Windows landed a single `glowOn` property in the
// shell settings file (verified by API blob read at `3ee3d8b7`),
// and the viewer's `RenderGlow` is likewise viewer-wide, not
// per-account. iOS per-account would be the sole outlier. The
// scope question itself is explicitly left UNDECIDED (O-LOD-UI-4)
// — the interim convention does NOT decide it; it stays Joe's.
// `GlowPreferences` below is therefore the global form: one fixed
// `linkpoint.glowOn` key, no grid/name parameters.

import Foundation

/// A 3-component Float vector (the trunk's `Vec3`): the glow
/// weights and colours are triples, and Swift has no shared Vec3
/// in this tree yet (`EnvironmentLight` uses `[Double]` triples;
/// this file keeps its own small type so the model stays
/// self-contained and pure-Swift).
struct GlowVec3: Equatable {
    var x: Float
    var y: Float
    var z: Float

    init(_ x: Float, _ y: Float, _ z: Float) {
        self.x = x
        self.y = y
        self.z = z
    }

    func dot(_ other: GlowVec3) -> Float {
        x * other.x + y * other.y + z * other.z
    }
}

/// The viewer's `RenderGlow` default (`settings.xml:8970`, cf58687).
let glowDefault = true

/// The viewer's `RenderGlowIterations` default (`settings.xml:8981`).
let glowIterationsDefault = 2

/// The viewer's `RenderGlowLumWeights` default (`settings.xml:8992`).
let glowLumWeightsDefault = GlowVec3(1, 0, 0)

/// The viewer's `RenderGlowMaxExtractAlpha` default
/// (`settings.xml:9007`).
let glowMaxExtractAlphaDefault: Float = 0.25

/// The viewer's `RenderGlowMinLuminance` default
/// (`settings.xml:9018`). INERT: `generateGlow` hardcodes 9999
/// (`pipeline.cpp:7381`) and never reads the setting — carried as
/// the default only (see the file header).
let glowMinLuminanceDefault: Float = 9999

/// The viewer's `RenderGlowResolutionPow` default
/// (`settings.xml:9029`).
let glowResolutionPowDefault = 9

/// The viewer's `RenderGlowHDR` default (`settings.xml:9040`).
let glowHDRDefault = false

/// The viewer's `RenderGlowStrength` default (`settings.xml:9051`).
let glowStrengthDefault: Float = 0.325

/// The viewer's `RenderGlowWarmthAmount` default
/// (`settings.xml:9062`).
let glowWarmthAmountDefault: Float = 0

/// The viewer's `RenderGlowWarmthWeights` default
/// (`settings.xml:9073`).
let glowWarmthWeightsDefault = GlowVec3(1, 0.5, 0.7)

/// The viewer's `RenderGlowWidth` default (`settings.xml:9088`).
let glowWidthDefault: Float = 1.3

/// The viewer's `RenderGlowNoise` default (`settings.xml:9099`).
let glowNoiseDefault = true

/// The twelve `RenderGlow*` settings, all at their viewer defaults.
/// The trunk exposes only `enabled` in its UI (the toggle); the
/// other eleven are fixed at these defaults — there is no width
/// knob, no noise path, and no minLuminance control (see the file
/// header: each is inert or has no Filament analogue).
struct GlowSettings: Equatable {
    var enabled: Bool = glowDefault
    var iterations: Int = glowIterationsDefault
    var lumWeights: GlowVec3 = glowLumWeightsDefault
    var maxExtractAlpha: Float = glowMaxExtractAlphaDefault
    var minLuminance: Float = glowMinLuminanceDefault
    var resolutionPow: Int = glowResolutionPowDefault
    var hdr: Bool = glowHDRDefault
    var strength: Float = glowStrengthDefault
    var warmthAmount: Float = glowWarmthAmountDefault
    var warmthWeights: GlowVec3 = glowWarmthWeightsDefault
    var width: Float = glowWidthDefault
    var noise: Bool = glowNoiseDefault
}

/// The Filament-side bloom options for one sync. `levels` is the
/// viewer kernel pass count clamped into Filament's 3–12 range;
/// `threshold` is always true (see the file header — the 1.0
/// threshold is the mechanism that selects glowing faces);
/// `blendAdditive` is always true (the viewer's combine is a pure
/// addition).
struct GlowBloomOptions: Equatable {
    var enabled: Bool
    var strength: Float
    var resolution: Int
    var levels: Int
    var threshold: Bool
    var blendAdditive: Bool
}

/// Filament's `BloomOptions.levels` range (`Options.h:219–225`,
/// v1.81.0).
let glowFilamentLevelsMin = 3
let glowFilamentLevelsMax = 12

/// The viewer's glow-buffer resolution (`createGLBuffers`,
/// `pipeline.cpp`): `glow_res = llmax(1, llmin(512, 1 <<
/// RenderGlowResolutionPow))`. NOTE: `generateGlow` itself clamps
/// to 1024 (`:7421–7422`) — the buffers are allocated at the
/// 512-clamped size, so the buffer clamp is the one the trunk uses;
/// the 1024 clamp only feeds the blur `delta` (see
/// `glowBlurDelta`).
func glowBufferResolution(resolutionPow: Int) -> Int {
    max(1, min(512, 1 << min(max(resolutionPow, 0), 30)))
}

/// The viewer's blur kernel pass count (`generateGlow`,
/// `pipeline.cpp:7424`): `kernel = RenderGlowIterations * 2` — 4
/// passes at the default.
func glowBlurPassCount(iterations: Int) -> Int {
    iterations * 2
}

/// The viewer's blur sample delta (`generateGlow`,
/// `pipeline.cpp:7425–7431`): `delta = RenderGlowWidth /
/// glow_res`, halved when `glowResPow < 9`. `glow_res` here uses
/// the `generateGlow` clamp (1024), not the buffer clamp (512) —
/// at the default pow 9 both are 512, so the delta is `1.3 / 512`.
func glowBlurDelta(width: Float, resolutionPow: Int) -> Float {
    let glowRes = max(1, min(1024, 1 << min(max(resolutionPow, 0), 30)))
    let delta = width / Float(glowRes)
    return resolutionPow < 9 ? delta * 0.5 : delta
}

private func glowSmoothstep(edge0: Float, edge1: Float, x: Float) -> Float {
    let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
    return t * t * (3 - 2 * t)
}

/// The extract's luminance term (`glowExtractF.glsl:48`): `lum =
/// smoothstep(minLuminance, minLuminance + 1, dot(col.rgb,
/// lumWeights))`. At the default `minLuminance` 9999 this is 0 for
/// any real colour — the auto-glow path never triggers (see the
/// file header).
func glowExtractLuminance(colour: GlowVec3, lumWeights: GlowVec3, minLuminance: Float) -> Float {
    glowSmoothstep(edge0: minLuminance, edge1: minLuminance + 1, x: colour.dot(lumWeights))
}

/// The extract's warmth term (`glowExtractF.glsl:49`): `warmth =
/// smoothstep(minLuminance, minLuminance + 1, max(col.r *
/// warmthWeights.r, max(col.g * warmthWeights.g, col.b *
/// warmthWeights.b)))`. Also 0 at the default `minLuminance`.
func glowExtractWarmth(colour: GlowVec3, warmthWeights: GlowVec3, minLuminance: Float) -> Float {
    glowSmoothstep(
        edge0: minLuminance,
        edge1: minLuminance + 1,
        x: max(colour.x * warmthWeights.x, max(colour.y * warmthWeights.y, colour.z * warmthWeights.z))
    )
}

/// The extract's output alpha (`glowExtractF.glsl:61`):
/// `frag_color.a = max(col.a, mix(lum, warmth, warmthAmount) *
/// maxExtractAlpha)`. At the defaults (`minLuminance` 9999 → lum =
/// warmth = 0) this is just the image alpha — the glow that reaches
/// the blur is the PASS_GLOW alpha.
func glowExtractAlpha(
    imageAlpha: Float,
    luminance: Float,
    warmth: Float,
    maxExtractAlpha: Float,
    warmthAmount: Float
) -> Float {
    let mixed = luminance + (warmth - luminance) * warmthAmount
    return max(imageAlpha, mixed * maxExtractAlpha)
}

/// The app-side resolver: viewer `RenderGlow*` settings → the
/// Filament bloom options the view applies (see the file header for
/// the mapping and its honest mismatch). Pure — the app decides
/// whether the result is worth re-applying.
func resolveGlowBloom(enabled: Bool, settings: GlowSettings = GlowSettings()) -> GlowBloomOptions {
    GlowBloomOptions(
        enabled: enabled,
        strength: min(max(settings.strength, 0), 1),
        resolution: glowBufferResolution(resolutionPow: settings.resolutionPow),
        levels: min(max(glowBlurPassCount(iterations: settings.iterations), glowFilamentLevelsMin), glowFilamentLevelsMax),
        threshold: true,
        blendAdditive: true
    )
}

// MARK: - Global persistence (UserDefaults, interim)

/// The shell's glow preference: the one value the toggle edits —
/// whether glow / bloom is on. The other eleven `RenderGlow*`
/// settings are fixed at their viewer defaults (`GlowSettings`)
/// and are NOT persisted: there is no UI for them, and persisting
/// them would let a future settings screen "fix" `minLuminance`
/// into doing something the viewer does not do.
///
/// Persistence is GLOBAL (interim — see the file header): one
/// fixed `linkpoint.glowOn` key in UserDefaults, like
/// `shadowDetail`. The scope question is explicitly UNDECIDED
/// (O-LOD-UI-4) — the interim convention does NOT decide it; it
/// stays Joe's. macOS (`linkpoint.glowSettings`) and Windows (a
/// single `glowOn` property) landed the same interim shape, and
/// the trunk's `Prefs.glowOn` is global too, so this is the
/// parity form, not a local invention. There is no per-account
/// binding and no `glowAccount` in the bridge — the stored
/// preference SURVIVES logout; only the live binding is dropped
/// (see `SessionBridge.logout`).
struct GlowPreferences: Codable, Equatable {
    var enabled: Bool

    /// The viewer default — glow on (`RenderGlow`, default 1).
    static let `default` = GlowPreferences(enabled: glowDefault)

    init(enabled: Bool) {
        self.enabled = enabled
    }

    /// The single global key. Fixed — not per grid, not per
    /// account — until O-LOD-UI-4 is decided.
    private static let key = "linkpoint.glowOn"

    /// Load the preference; a missing or malformed blob falls
    /// back to the viewer default (never crashes, never invents
    /// a value).
    static func load() -> GlowPreferences {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(GlowPreferences.self, from: data) else {
            return .default
        }
        return decoded
    }

    /// Save the preference. A failed encode leaves the stored
    /// blob untouched (the in-memory value stays live).
    @discardableResult
    static func save(_ prefs: GlowPreferences) -> Bool {
        guard let data = try? JSONEncoder().encode(prefs) else { return false }
        UserDefaults.standard.set(data, forKey: key)
        return true
    }

    /// Clear the stored preference (account removal / reset).
    /// The stored preference otherwise SURVIVES logout — only the
    /// live binding is dropped (see `SessionBridge.logout`).
    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
