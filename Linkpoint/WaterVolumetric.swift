// Killer Frost water prims — V volumetric lighting (mirror cycle 111;
// Linkpoint-Android remote main
// 09a2beda811f9676d60a2cea76c6423896288893, tree
// b5f4218fe78e41ab2ffbcfeb5c7d909c83b23a8b, parent
// 7d63ca8866496bdad2d3310f23c0bf5748b45fd0, committed
// 2026-12-03T19:51:15Z = 13:51:15 CST; trunk underwater.mat, blob
// b04a2dcefbef0f82aa01025820a5834671d71f15, 6,247 bytes;
// WaterVolumetricMaterialTest.kt, blob
// 076d04f87b6a34a60a235aeb0fa57337574a6098, 5,995 bytes,
// exactly 5 @Test methods; core WaterPrimRender.kt, blob
// 1a7fa38495d4138742f43164602c7eea44331214, 26,045 bytes; app
// WaterPrimRenderer.kt, blob
// 6bf64893d36f6f397f5b70ab2c21d02865f0f502, 29,013 bytes;
// underwater.filamat, blob
// 74fd49299f4e90f0789a42f156eae03979a3754c, 19,173 bytes,
// recompiled with matc 1.81, same flags.)
//
// The Filament material consumer contract for the V
// volumetric lighting, in pure Swift — no Filament, no UIKit —
// so the future Filament underwater material has a pinned
// consumer to satisfy, and the behaviour is pinned by
// the transliterated test vectors (vectors.py, R30).
// This cycle wires it in (WaterPrim.swift already
// parses `V`, 0/1; WaterPrimRender.swift already
// carries it on `ResolvedWaterParams.volumetricLighting`
// — it does not re-parse it).
//
// The trunk's V rule (underwater.mat fragment, pinned
// verbatim from the fetched .mat blob — the spec
// gives the key and range but no formula, so this
// is a trunk choice, ported as a model fact):
// - `uVolumetric` float, range 0/1, default 0.0.
//   Absent = 0 = today's fog exactly. `uLightDir`
//   float3 rides beside it, set by the prim renderer
//   every sync, like uLightColor.
// - A true light-shaft pass (a screen-space ray march
//   through the volume) is out of scope for this chunk,
//   so this is a SURFACE form: the underwater fog is
//   brightened where the eye looks toward the sun —
//   `float volumetric = 0.0;`
//   `if (materialParams.uVolumetric > 0.5) {`
//   `    volumetric = pow(max(dot(view,`
//   `        normalize(materialParams.uLightDir)),`
//   `        0.0), 2.0);`
//   `}` (underwater.mat :105–108) — so looking
//   straight at the sun doubles the fog contribution
//   at V = 1 and looking away leaves it untouched.
//   `view` is the eye→fragment ray (underwater.mat
//   :77, `view = -viewDir` where `viewDir` is the
//   normalised fragment→camera direction — the same
//   ray `WaterFog.waterFogViewNoClip` already
//   computes as `normalized(fragPos - eyePos)`);
//   `uLightDir` is the scene light direction TOWARD
//   the sun (`EnvironmentLight.lightDirection` —
//   `st.lightDirection` on the trunk), so the dot is
//   1 when the eye looks straight at the sun.
// - The fog term is scaled —
//   `color = color * fogD + fogLinear * fogL *`
//   `    (1.0 + materialParams.uVolumetric *`
//   `    volumetric);` (underwater.mat :109) — after
//   the fog terms are computed (fogL :86, fogD :87,
//   fogLinear :88). V = 0 reproduces today's fog
//   exactly (the factor is 1.0).
// - ONLY the fog term is modulated — the refracted
//   surface tint (`color * fogD`) is not.
// - The term is gated on uVolumetric: the region
//   water never sets the uniform (its .mat default
//   is 0) and its uLightDir stays unset, so the
//   normalize only ever runs when the prim renderer
//   has set a real sun direction beside
//   uVolumetric = 1. The gate threshold is 0.5 —
//   the value is 0 or 1, never in between.
// - `materialParams.uVolumetric` is read exactly
//   twice in underwater.mat (the gate line and the
//   modulation line; the declaration carries the
//   bare name).
// - Rejected on the trunk (recorded, not
//   re-litigated): brightening the whole colour
//   (the surface tint is not the volume, and the
//   fog is what the eye is looking through); and a
//   caustics-style tilt term (the underwater
//   material has no wave field to tilt).
// - Region water never sets it and stays at the
//   .mat default 0; water.mat (the surface) and the
//   finite-box walls have no fog term of their own
//   and do not consume V.
//
// No underwater.mat on iOS yet (D93.2, unchanged): this
// file is the consumer contract the material must
// satisfy when it lands, not a shader. No Filament
// entity on iOS yet — pure model + command seam,
// labelled so.

import Foundation

/// The Filament material consumer contract for the V
/// volumetric lighting (spec §3; Phase 5 track, step
/// (c)+(d)) — the Swift mirror of the trunk
/// underwater.mat V behaviour.
enum WaterVolumetric {
    /// The uniform name the material must satisfy.
    static let uniformName = "uVolumetric"

    /// The sun-direction uniform name, set beside
    /// `uVolumetric` every sync.
    static let lightDirUniformName = "uLightDir"

    /// The .mat default: a prim without the `V` key, and
    /// the region water (which has no description),
    /// render exactly as before.
    static let defaultValue: Float = 0

    /// The gate threshold in the shader
    /// (underwater.mat :106): the term only computes
    /// when `uVolumetric > 0.5` — the value is 0 or 1,
    /// never in between, so the gate is exact, not a
    /// blend.
    static let gateThreshold: Float = 0.5

    /// The region water's volumetric lighting: always 0.
    /// Region water never sets anything and stays at the
    /// .mat default — this is a constant, not a value a
    /// caller may raise. iOS has no `EnvironmentRenderer`
    /// yet, so the region-water renderer sets nothing
    /// when it lands (the trunk's `EnvironmentRenderer`
    /// has no `uVolumetric` call at all).
    static let regionWater: Float = 0

    /// The resolved volumetric lighting for one sync: the
    /// prim's parsed `V` key (nil = key absent), as the
    /// trunk's `uwMi.setParameter("uVolumetric", if
    /// (p.volumetricLighting == true) 1f else 0f)` —
    /// absent is 0, today's fog exactly. The value is
    /// set unconditionally every sync like the other
    /// water uniforms.
    static func resolved(_ volumetricLighting: Bool?) -> Float {
        volumetricLighting == true ? 1 : 0
    }

    /// The volumetric factor from the eye→fragment ray
    /// and the sun direction (underwater.mat :107):
    /// `pow(max(dot(view, normalize(lightDir)), 0.0),
    /// 2.0)`. Both inputs are unit vectors — `view` is
    /// unit by construction (`-viewDir` in the shader,
    /// `normalized(fragPos - eyePos)` in
    /// `WaterFog.waterFogViewNoClip`); the light
    /// direction is normalised here, exactly as the
    /// shader normalises it. Looking straight at the
    /// sun gives 1; 90° and beyond gives 0; the square
    /// is the soft falloff. A zero light direction (the
    /// neither-up case never reaches a prim renderer
    /// with V = 1 — the gate below is off then — but a
    /// direct caller may pass one) normalises to zero,
    /// so the factor is 0, never NaN.
    static func volumetric(view: [Float], lightDir: [Float]) -> Float {
        let n = normalized(lightDir)
        let dot = view[0] * n[0] + view[1] * n[1] + view[2] * n[2]
        let clamped = min(max(dot, 0), 1)
        return clamped * clamped
    }

    /// The gated volumetric factor (underwater.mat
    /// :105–108): 0 unless the resolved V is above the
    /// gate threshold, so the normalize only ever runs
    /// on a real sun direction beside uVolumetric = 1 —
    /// the region water (V = 0) never computes the term.
    static func gatedVolumetric(
        view: [Float], lightDir: [Float], volumetric: Float
    ) -> Float {
        guard volumetric > gateThreshold else { return 0 }
        return self.volumetric(view: view, lightDir: lightDir)
    }

    /// The fog term with V applied (underwater.mat
    /// :109): `fogLinear * fogL * (1.0 + uVolumetric
    /// * volumetric)` — per component, so the hue is
    /// preserved and only the brightness moves. V = 0
    /// returns the input unchanged (the factor is
    /// exactly 1); V = 1 looking straight at the sun
    /// doubles it. The refracted surface tint is NOT a
    /// parameter here — it is never modulated.
    static func modulatedFog(
        _ fogTerm: [Float],
        view: [Float],
        lightDir: [Float],
        volumetric: Float
    ) -> [Float] {
        let factor = 1 + volumetric * gatedVolumetric(
            view: view, lightDir: lightDir, volumetric: volumetric
        )
        return fogTerm.map { $0 * factor }
    }

    /// The per-sync feed, from a prim's underwater
    /// uniforms: the `uVolumetric` value the material
    /// instance must receive — the prim's `V`, resolved
    /// once per sync by `resolveUnderwaterUniforms`
    /// (cycle 92 seam), 0 when the description sets no
    /// `V`. The sun direction rides beside it in the
    /// same uniforms (`uLightDir`).
    static func volumetric(
        for uniforms: WaterPrimUnderwaterUniforms
    ) -> Float {
        uniforms.volumetric
    }

    /// Normalise a 3-vector; a zero vector stays zero
    /// (the neither-up light direction `(0, 0, -1)` is
    /// never zero, but a direct caller may pass one —
    /// the factor is then 0, never NaN).
    private static func normalized(_ v: [Float]) -> [Float] {
        let n = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
        guard n > 1e-12 else { return [0, 0, 0] }
        return [v[0] / n, v[1] / n, v[2] / n]
    }
}
