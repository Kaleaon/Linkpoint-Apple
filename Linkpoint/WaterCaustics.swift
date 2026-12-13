// Killer Frost water prims — C caustics shimmer on the refracted colour
// (mirror cycle 109; Linkpoint-Android remote main
// 73c9bdb648564af3bf0ea0b6becd46f7c68d2e20, tree
// 1771fe1792935f38df5a7146370ca482fb9bb8b5, parent
// 41e8d244d48eb6e84b59aa0bc7e46e0b4be058fb, committed
// 2026-12-03T17:32:16Z = 11:32:16 CST; trunk water.mat, blob
// d7b21ddab8959d16ef8a027b6cf93e65d70db609, 22,874 bytes;
// WaterCausticsMaterialTest.kt, blob
// 351a11e0f74dfb5e4e3200cc26db6f7f47b1c620, 5,307 bytes,
// exactly 5 @Test methods; core WaterPrimRender.kt, blob
// af308e547a08a882f1a16b97b25b5c28cada24dd, 25,900 bytes; app
// WaterPrimRenderer.kt, blob
// 0facc9bde99dfc841129b5412f7b3c9585dd53b7, 27,970 bytes;
// water.filamat, blob
// 1583d8d8b0551635c3d8bb736d000833bfe38df4, 31,745 bytes,
// recompiled with matc 1.81, same flags.)
//
// The Filament material consumer contract for the C
// caustics, in pure Swift — no Filament, no UIKit —
// so the future Filament water material has a pinned
// consumer to satisfy, and the behaviour is pinned by
// the transliterated test vectors (vectors.py, R28).
// This cycle wires it in (WaterPrim.swift already
// parses `C`, clamped 0–10; WaterPrimRender.swift
// already carries it on `ResolvedWaterParams.caustics`
// — it does not re-parse it).
//
// The trunk's C rule (water.mat fragment, pinned
// verbatim from the fetched .mat blob — the spec
// gives the key and range but no formula, so this
// is a trunk choice, ported as a model fact):
// - `uCaustics` float, range 0–10, default 0.0.
//   Absent = 0 = today's colour exactly.
// - The floor-projection form (light focused onto
//   the floor below the surface) needs a
//   light-projection pass the trunk does not have,
//   so this is a SURFACE form: the refracted colour
//   is brightened where the wave field tilts the
//   surface normal —
//   `float caustic = pow(clamp((1.0 - normal.z) *
//   4.0, 0.0, 1.0), 2.0);` (water.mat :328) — so
//   flat water (normal.z = 1) is untouched and the
//   tilted facets shimmer as the waves move. The
//   strength scales with C/10 —
//   `refracted *= 1.0 + materialParams.uCaustics *
//   0.1 * caustic;` (water.mat :329) — so C = 0 is
//   today's colour exactly and C = 10 doubles the
//   refracted colour at full tilt.
// - The caustic term is computed ONCE, after both
//   wave paths, from the FINAL surface normal
//   (post-wake, so the wake tilt moves it too) —
//   one code site, both paths, no new texture
//   fetches. The refracted colour is defined at
//   water.mat :312–313, the caustic at :328, the
//   modulation at :329.
// - ONLY the refracted colour is modulated — the
//   sky reflection and the glint are not.
//   `materialParams.uCaustics` is read exactly once
//   in water.mat (the modulation line; the
//   declaration carries the bare name).
// - Rejected on the trunk (recorded, not
//   re-litigated): a caustic pattern from the
//   interference of the two small-wave layers — it
//   would need its own pinned pattern and would
//   only exist in the normal-mapped path, leaving
//   the analytic fallback without one.
// - Region water never sets it and stays at the
//   .mat default 0; underwater.mat and the
//   finite-box walls have no wave terms and do not
//   consume C.
//
// No water.mat on iOS yet (D93.2, unchanged): this
// file is the consumer contract the material must
// satisfy when it lands, not a shader. No Filament
// entity on iOS yet — pure model + command seam,
// labelled so.

import Foundation

/// The Filament material consumer contract for the C
/// caustics (spec §3; Phase 5 track, step (c)+(d)) —
/// the Swift mirror of the trunk water.mat C behaviour.
enum WaterCaustics {
    /// The uniform name the material must satisfy.
    static let uniformName = "uCaustics"

    /// The .mat default: a prim without the `C` key, and
    /// the region water (which has no description),
    /// render exactly as before.
    static let defaultValue: Float = 0

    /// The spec range for `C` (0–10). The parser
    /// (WaterPrim.swift) already clamps it on the way
    /// in; the clamp here is the trunk's second line of
    /// defence, not a re-parse.
    static let range: ClosedRange<Float> = 0 ... 10

    /// The region water's caustics: always 0. Region
    /// water never sets anything and stays at the .mat
    /// default — this is a constant, not a value a
    /// caller may raise. iOS has no `EnvironmentRenderer`
    /// yet, so the region-water renderer sets nothing
    /// when it lands (the trunk's `EnvironmentRenderer`
    /// has no `uCaustics` call at all).
    static let regionWater: Float = 0

    /// The resolved caustics for one sync: the prim's
    /// parsed `C` key (nil = key absent), as the trunk's
    /// `mi.setParameter("uCaustics", p.caustics ?: 0f)` —
    /// absent is 0, today's colour exactly. The value is
    /// set unconditionally every sync like the other
    /// water uniforms.
    static func resolved(_ caustics: Float?) -> Float {
        min(max(caustics ?? 0, 0), 10)
    }

    /// The caustic factor from the final surface normal's
    /// z (water.mat :328): `pow(clamp((1.0 - normal.z)
    /// * 4.0, 0.0, 1.0), 2.0)`. Flat water (normalZ = 1)
    /// gives 0 — untouched; a normal tilted to
    /// normalZ = 0.75 or below gives 1 — full shimmer.
    /// The normal is the FINAL one, after both wave
    /// paths and after the wake — whichever path built
    /// it, the same normalZ gives the same caustic, so
    /// both paths feed this one site.
    static func caustic(normalZ: Float) -> Float {
        pow(min(max((1 - normalZ) * 4, 0), 1), 2)
    }

    /// The refracted colour with C applied (water.mat
    /// :329): `refracted *= 1.0 + materialParams
    /// .uCaustics * 0.1 * caustic;` — per component, so
    /// the hue is preserved and only the brightness
    /// moves. C = 0 returns the input unchanged (the
    /// factor is exactly 1); C = 10 at full tilt
    /// (caustic = 1) doubles it. The sky reflection
    /// and the glint are NOT parameters here — they
    /// are never modulated.
    static func modulatedRefracted(
        _ refracted: [Float],
        normalZ: Float,
        caustics: Float
    ) -> [Float] {
        let factor = 1 + caustics * 0.1 * caustic(normalZ: normalZ)
        return refracted.map { $0 * factor }
    }

    /// The per-sync feed, from a prim's resolved
    /// uniforms: the `uCaustics` value the material
    /// instance must receive — the prim's `C`, resolved
    /// once per sync by `resolveUniforms` (cycle 94
    /// seam), 0 when the description sets no `C`.
    static func caustics(
        for uniforms: WaterPrimDrawUniforms
    ) -> Float {
        uniforms.caustics
    }
}
