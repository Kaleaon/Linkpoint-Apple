// Killer Frost water prims — R/D/P refraction resolution (mirror cycle 112;
// Linkpoint-Android remote main
// d7fb4747f2787d99e12f6a0d13d64e91679d8c0c, tree
// da2c1c12b1fdd2b6f3e1d56aa7ad6728efbf1b4e, parent
// 09a2beda811f9676d60a2cea76c6423896288893, committed
// 2026-12-03T20:41:11Z = 14:41:11 CST; trunk
// WaterPrimRefraction.kt, blob
// a255a7ebb861391049b0d30356aa1460d4a2bc40, 4,769 bytes;
// WaterPrimRefractionTest.kt, blob
// 88f27b1e3e4900438ab6c0a4a207485b5d03ce6d, 4,056 bytes,
// exactly 10 @Test methods; core WaterPrimRender.kt, blob
// 90851560e70bcf647799826f1bdd61829c72a783, 26,174 bytes.)
//
// The :core refraction resolution for prim water, in pure Swift —
// no Filament, no UIKit — so the future screen-sample pass has a
// pinned contract to implement, and the behaviour is pinned by
// the transliterated test vectors (vectors.py, R31). This cycle
// wires it in (WaterPrim.swift already parses `R`/`D`/`P`/`a`/`b`;
// WaterPrimRender.swift already carries them on
// `ResolvedWaterParams` — it does not re-parse them).
//
// The trunk's R/D/P rule (spec §3 keys R/D/P plus the refraction
// scales a/b; Phase 5 track, step (c)+(d)):
// - `R` (refraction mode, `i` / `s`, default SIMPLE) — IOR mode
//   bends the ray by Snell's law with water's index of refraction
//   (IOR = 1.33, eta = 1/1.33 air-to-water above the surface,
//   1.33 water-to-air below it — cycle 118, Android 11b5e5d2,
//   the eye side picks the direction); SIMPLE mode offsets
//   the sample by the wave normal scaled by the refraction scale,
//   with no Snell computation (eta is nil). Absent R is SIMPLE:
//   the simple offset is what a first render-target pass can draw.
// - `a` / `b` (refraction scale above / below water, 0–3) — the
//   offset scale for the sample. Which one is active depends on
//   which side of the surface the eye is on: `a` above, `b` below.
//   The values arrive already resolved (description over EEP
//   scaleAbove/scaleBelow, see WaterPrimRender.resolveParams);
//   the EEP defaults are 0.0299 above / 0.2 below.
// - `D` (refraction depth, 0.1–50 m, default 1.0) — the assumed
//   depth of the water column the refracted ray travels, for the
//   fog/attenuation the sample is put through. The spec gives no
//   default and EEP has none; 1.0 m is the shallow-water default.
// - `P` (dispersion, 0–1, default 0) — the per-channel spread of
//   the sample offset: channelScales is (1 + P, 1, 1 − P), so P = 0
//   samples all channels at the same offset (no split) and P = 1
//   spreads red and blue to twice / zero offset around green.
//
// Scope, proven by grep on the trunk blobs at 11b5e5d2, not
// assumed: the screen sample NOW exists on the trunk — the
// render-target pass (cycle 117) renders the scene behind
// the water and water.mat samples its texture with the plan
// this returns (see WaterRefractionBind / the .mat comment
// for the trunk choices). On iOS the pass exists too
// (RefractionPass, cycle 117) and the bind + per-sync plan
// land this cycle — but there is still no water.mat /
// underwater.mat on iOS yet (D93.2, unchanged), so no shader
// consumes the plan on this platform: this file is the
// consumer contract the material must satisfy when it lands,
// not a shader. No Filament entity on iOS yet — pure model
// + command seam, labelled so.
//
// No water.mat / underwater.mat on iOS yet (D93.2, unchanged):
// this file is the consumer contract the material must satisfy
// when it lands, not a shader. No Filament entity on iOS yet —
// pure model + command seam, labelled so.

import Foundation

/// The :core refraction resolution for prim water (spec §3;
/// Phase 5 track, step (c)+(d)) — the Swift mirror of the
/// trunk `WaterPrimRefraction`.
enum WaterPrimRefraction {
    /// Water's index of refraction (Snell's law, air to water).
    static let ior: Float = 1.33

    /// Default refraction depth (m) when D is absent — shallow water.
    static let defaultDepthMeters: Float = 1.0

    /// One prim's refraction parameters, ready for the
    /// screen-sample pass.
    struct RefractionPlan: Equatable {
        /// Resolved mode (R, default SIMPLE).
        var mode: WaterPrimRefractionMode
        /// Active offset scale: `a` above the surface, `b`
        /// below it (0–3).
        var offsetScale: Float
        /// Assumed water depth for the refracted ray
        /// (D, 0.1–50 m).
        var depthMeters: Float
        /// Dispersion (P, 0–1).
        var dispersion: Float
        /// Eye-side-aware eta for IOR mode: 1/1.33 above the
        /// surface (air-to-water), 1.33 below it
        /// (water-to-air, cycle 118); nil for SIMPLE.
        var eta: Float?
        /// Per-channel offset multipliers (r, g, b) from P:
        /// (1 + P, 1, 1 − P).
        var channelScales: [Float]
    }

    /// Resolve the refraction plan. `refractionAbove` /
    /// `refractionBelow` are the already-resolved a/b scales
    /// (description over EEP); `mode` (R), `depth` (D) and
    /// `dispersion` (P) are the resolved description values
    /// (nil = key absent). `eyeBelowWater` picks which scale
    /// is active: the eye looks through the surface from
    /// above with `a`, from below with `b`.
    static func resolve(
        refractionAbove: Float,
        refractionBelow: Float,
        mode: WaterPrimRefractionMode?,
        depth: Float?,
        dispersion: Float?,
        eyeBelowWater: Bool
    ) -> RefractionPlan {
        let resolvedMode = mode ?? .simple
        let p = min(max(dispersion ?? 0, 0), 1)
        return RefractionPlan(
            mode: resolvedMode,
            offsetScale: min(max(
                eyeBelowWater ? refractionBelow : refractionAbove, 0
            ), 3),
            depthMeters: min(max(depth ?? defaultDepthMeters, 0.1), 50),
            dispersion: p,
            eta: resolvedMode == .ior ? (eyeBelowWater ? ior : 1 / ior) : nil,
            channelScales: [1 + p, 1, 1 - p]
        )
    }

    /// The per-sync feed, from a prim's already-resolved
    /// params: the refraction plan the screen-sample pass
    /// consumes — the a/b scales arrive resolved
    /// (description over EEP) on `ResolvedWaterParams`, the
    /// R/D/P keys ride beside them, and `eyeBelowWater`
    /// picks the active scale AND the IOR eta direction
    /// (1/1.33 above, 1.33 below — cycle 118). The trunk
    /// shader consumes this plan today; on iOS the pass
    /// exists (RefractionPass, cycle 117) and the bind +
    /// per-sync uniforms land this cycle, but no water.mat
    /// exists yet to sample the texture — the plan is the
    /// contract the material implements, computed once per
    /// sync from values already in hand.
    static func plan(
        for params: WaterPrimResolvedParams,
        eyeBelowWater: Bool
    ) -> RefractionPlan {
        resolve(
            refractionAbove: params.refractionAbove,
            refractionBelow: params.refractionBelow,
            mode: params.refractionMode,
            depth: params.refractionDepth,
            dispersion: params.dispersion,
            eyeBelowWater: eyeBelowWater
        )
    }
}
