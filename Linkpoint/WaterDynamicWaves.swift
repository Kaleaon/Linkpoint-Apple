// Killer Frost water prims — Y dynamic waves on prim water
// (mirror cycle 105; Linkpoint-Android remote main
// e32ae6d3f62bfdd0ce5875e7cf920284583fb8de, tree
// 7984769a9235f85faf1725254d4c47d331a611b9, parent
// 3b0b7c70; trunk water.mat, blob
// 781e1434abeee6df78591a9c45639c629e391563, 21,397 bytes;
// WaterDynamicWavesMaterialTest.kt, blob
// 7ef323204e0892520c10e9501c9a134a641bf312, 5,558 bytes,
// exactly 5 @Test methods; WaterPrimRender.kt, blob
// 34a5df4e442e866aeb4e87e281f86aab2a62c4d0, 25,769 bytes;
// WaterPrimRenderer.kt, blob
// 275644ab65ef9ee6b4e44b7133eeffde6a7075c1, 27,386 bytes;
// EnvironmentRenderer.kt, blob
// cff4f24ac2c0127b18cd7ae9472fa5fee00e2ab3, 45,733 bytes;
// WaterNormalMapTest.kt, blob
// d717c4a391ea44eba2285726de2de392390a4e42, 6,032 bytes.)
//
// The Filament material consumer contract for the Y
// dynamic waves, in pure Swift — no Filament, no UIKit —
// so the future Filament water material has a pinned
// consumer to satisfy, and the behaviour is pinned by
// the transliterated test vectors (vectors.py, R27).
// Cycle 94 landed the CPU side for S/W/O and cycles 96–97
// the T contract + the analytic fallback; this file rides
// the same per-sync seam: WaterPrimRenderer's
// `resolveUniforms` sets `uDynamicWaves` once per sync
// from the prim's already-parsed `Y` key (WaterPrim.swift
// parses `Y`, 0/1; WaterPrimRender.swift carries it on
// `ResolvedWaterParams.dynamicWaves` — this cycle wires
// it in, it does not re-parse it).
//
// The trunk's Y rule (water.mat fragment, pinned
// verbatim from the fetched .mat blob — the spec gives
// the key but no formula, so this is a trunk choice,
// ported as a model fact):
// - `uDynamicWaves` float, range 0–1, default 1.0.
//   Absent = 1 = today's animated surface exactly.
// - Normal-mapped path (`uUseNormalMap > 0.5`): the
//   wave time is gated — `float t = materialParams.uTime
//   * 0.5 * materialParams.uDynamicWaves;` — so Y = 0
//   holds a static snapshot of the wave pattern: the
//   spatial terms still vary across the surface, only
//   the phase stops. Y = 1 reproduces the viewer's
//   phase time (`uTime * 0.5`) exactly.
// - Analytic fallback (the `else` branch): the phase
//   term is gated — `float arg = dot(direction[i],
//   vWorld.xy) * frequency[i] + materialParams.uTime *
//   materialParams.uDynamicWaves * phase[i];` — so Y = 0
//   freezes the analytic wave field at its t = 0 shape.
// - uDynamicWaves is read exactly twice in water.mat:
//   once in the wave-time line, once in the phase line
//   — and no other consumer. The trunk test pins the
//   count (5/5 in WaterDynamicWavesMaterialTest).
//
// THE EXCLUSIONS (trunk choice, ported as model facts):
// - The displacer wake is NOT gated: its call sites
//   pass raw `materialParams.uTime` (water.mat :154–157,
//   `materialParams.uTime, wakeSlope`), never the gated
//   value — so a wake keeps rippling against a frozen
//   surface. S still scales uTime itself, so S = 0
//   freezes everything including the wake while Y = 0
//   freezes only the waves. There is no wake-gating
//   function in this file on purpose: the wake slope
//   comes from `displacerCut` with raw uTime and is
//   applied AFTER both branches by
//   `WaterTurbulence.applyWakeSlope`, which never sees Y.
// - Region water sets uDynamicWaves 1 at creation (the
//   trunk's `EnvironmentRenderer`, waterMi
//   .setParameter("uDynamicWaves", 1f)): it has no
//   description, so it is always animated —
//   `regionWater` below is that 1, not a value a caller
//   may lower. (The .mat default is declared 1.0 as
//   well, but matc's reflection output does not expose
//   parameter defaults, so the region instance does not
//   rely on it.)
// - underwater.mat has no wave terms and does not
//   consume Y; the finite-box walls do not consume Y
//   either. The underwater variant and the walls keep
//   drawing while Y freezes the surface.
// - Rejected on the trunk (recorded, not re-litigated):
//   dropping the waves entirely at Y = 0 (a flat
//   normal) — the key reads as a motion toggle, and a
//   frozen pattern still reads as water; and gating the
//   glint/fresnel — they derive from the same normal,
//   so they freeze with it for free.
//
// No water.mat on iOS yet (D93.2, unchanged): this
// file is the consumer contract the material must
// satisfy when it lands, not a shader. No Filament
// entity on iOS yet — pure model + command seam,
// labelled so.

import Foundation

/// The Filament material consumer contract for the Y
/// dynamic waves (spec §3; Phase 5 track, step (c)+(d)) —
/// the Swift mirror of the trunk water.mat Y behaviour.
enum WaterDynamicWaves {
    /// The uniform name the material must satisfy.
    static let uniformName = "uDynamicWaves"

    /// The .mat default: a prim without the `Y` key, and
    /// the region water (which has no description),
    /// render exactly as before, animated.
    static let defaultValue: Float = 1

    /// The spec range for `Y` (0/1). The parser
    /// (WaterPrim.swift) already resolves it to a Bool on
    /// the way in; the gate here is the trunk's second
    /// line of defence, not a re-parse.
    static let range: ClosedRange<Float> = 0 ... 1

    /// The region water's dynamic waves: always 1. Region
    /// water never sets anything else and stays at the
    /// .mat default — this is a constant, not a value a
    /// caller may lower. iOS has no `EnvironmentRenderer`
    /// yet, so the region-water renderer sets this value
    /// at creation when it lands (the trunk's
    /// `waterMi.setParameter("uDynamicWaves", 1f)`).
    static let regionWater: Float = 1

    /// The resolved dynamic waves for one sync: the prim's
    /// parsed `Y` key (nil = key absent), as the trunk's
    /// `mi.setParameter("uDynamicWaves", if
    /// (p.dynamicWaves == false) 0f else 1f)` — false is
    /// the only value that freezes; nil and true both
    /// animate. The value is set unconditionally every
    /// sync like the other water uniforms.
    static func resolved(_ dynamicWaves: Bool?) -> Float {
        dynamicWaves == false ? 0 : 1
    }

    /// The wave-time gate, as a factor: any wave time
    /// (the S-scaled uTime) times `uDynamicWaves`. At Y =
    /// 1 the factor is 1 — the identity, today's
    /// animated surface exactly; at Y = 0 the wave time
    /// is 0 — the t = 0 shape.
    static func gatedTime(
        _ timeSeconds: Float,
        dynamicWaves: Float
    ) -> Float {
        timeSeconds * dynamicWaves
    }

    /// The normal-mapped path's gated wave time
    /// (water.mat :189): `float t = materialParams.uTime
    /// * 0.5 * materialParams.uDynamicWaves;` — the
    /// draw pool's phase time (`WaterMaterialScroll
    /// .scrollTime`) with the gate applied. Y = 1 is the
    /// viewer's phase time exactly; Y = 0 holds the
    /// scroll coordinates at their t = 0 positions.
    static func waveTime(
        uTime: Float,
        dynamicWaves: Float
    ) -> Float {
        uTime * WaterMaterialScroll.timeFactor * dynamicWaves
    }

    /// The analytic fallback's gated phase term
    /// (water.mat :261): `materialParams.uTime *
    /// materialParams.uDynamicWaves * phase[i]` — the
    /// time-driven part of one wave's `arg`. Y = 1 is
    /// today's phase exactly; Y = 0 drops the term, so
    /// the wave holds its t = 0 phase.
    static func analyticPhase(
        timeSeconds: Float,
        phase: Float,
        dynamicWaves: Float
    ) -> Float {
        timeSeconds * dynamicWaves * phase
    }

    /// One wave's full `arg` (water.mat :261): `dot
    /// (direction[i], vWorld.xy) * frequency[i] +
    /// uTime * uDynamicWaves * phase[i]`. The spatial
    /// term never moves with Y — only the phase stops.
    static func analyticArg(
        worldXY: [Float],
        direction: [Float],
        frequency: Float,
        timeSeconds: Float,
        phase: Float,
        dynamicWaves: Float
    ) -> Float {
        (direction[0] * worldXY[0] + direction[1] * worldXY[1])
            * frequency
            + analyticPhase(
                timeSeconds: timeSeconds, phase: phase,
                dynamicWaves: dynamicWaves
            )
    }

    /// The normal-mapped path's scrolling coordinates
    /// with Y applied: the three coordinate sets for a
    /// fragment at `worldXY`, from the S-scaled `uTime`
    /// and the wind-resolved `waveDir1` / `waveDir2` a
    /// sync produced — delegating to
    /// `WaterMaterialScroll.coordinates` with the gated
    /// uTime, so the scroll time inside is exactly
    /// `waveTime(uTime:dynamicWaves:)` above. Y = 0
    /// returns the t = 0 coordinates (the spatial terms
    /// still vary across the surface); Y = 1 returns
    /// today's coordinates.
    static func scrollCoordinates(
        worldXY: [Float],
        uTime: Float,
        waveDir1: [Float],
        waveDir2: [Float],
        dynamicWaves: Float
    ) -> WaterMaterialScroll.Coordinates {
        WaterMaterialScroll.coordinates(
            worldXY: worldXY,
            uTime: gatedTime(uTime, dynamicWaves: dynamicWaves),
            waveDir1: waveDir1, waveDir2: waveDir2
        )
    }

    /// The analytic four-wave fallback's slope with Y
    /// applied (water.mat :233–246): the four-wave loop
    /// with the gated phase term, then `slope *= 1.0 +
    /// T` (the cycle-96 rule — the (1 + T) factor rides
    /// the slope AFTER the loop, never a single wave).
    /// Delegates to
    /// `WaterTurbulence.analyticSlopeFourWave` with the
    /// gated time, so the tables, the footprint fade and
    /// the (1 + T) factor are the cycle-97 contract's,
    /// unchanged — Y only ever touches the phase term.
    /// `timeSeconds` is the S-scaled uTime
    /// (`WaterPrimWind.scaledTime`, cycle 94), so S
    /// moves the analytic phase with everything else;
    /// `dynamicWaves` is the resolved Y (0 or 1). Y = 1
    /// reproduces today's slope exactly. No wake term
    /// lives here — see `WaterTurbulence.applyWakeSlope`.
    static func analyticSlopeFourWave(
        worldXY: [Float],
        distanceToCamera: Float,
        pixelAngle: Float,
        viewDirZ: Float,
        timeSeconds: Float,
        turbulence: Float,
        dynamicWaves: Float
    ) -> [Float] {
        WaterTurbulence.analyticSlopeFourWave(
            worldXY: worldXY, distanceToCamera: distanceToCamera,
            pixelAngle: pixelAngle, viewDirZ: viewDirZ,
            timeSeconds: gatedTime(timeSeconds, dynamicWaves: dynamicWaves),
            turbulence: turbulence
        )
    }

    /// The whole analytic fallback branch (water.mat
    /// :222–254) with Y applied: the four-wave slope with
    /// the gated phase, the normal (+ IBL normal, the
    /// same vector), and the analytic fresnel. Delegates
    /// to `WaterTurbulence.analyticSurface` with the
    /// gated time — the glint/fresnel freeze with the
    /// normal for free (they derive from it), never by a
    /// separate gate. The wake slope is deliberately NOT
    /// a parameter — the trunk applies it AFTER both
    /// branches (water.mat :256–262), so the caller adds
    /// it with `WaterTurbulence.applyWakeSlope` once the
    /// branch is chosen, with raw uTime, never gated by
    /// Y. Returns (normal, normalIbl, reflectance,
    /// radianceScale).
    static func analyticSurface(
        worldXY: [Float],
        distanceToCamera: Float,
        pixelAngle: Float,
        viewDir: [Float],
        timeSeconds: Float,
        turbulence: Float,
        dynamicWaves: Float,
        fresnelOffset: Float,
        fresnelScale: Float
    ) -> (normal: [Float], normalIbl: [Float], reflectance: Float, radianceScale: Float) {
        WaterTurbulence.analyticSurface(
            worldXY: worldXY, distanceToCamera: distanceToCamera,
            pixelAngle: pixelAngle, viewDir: viewDir,
            timeSeconds: gatedTime(timeSeconds, dynamicWaves: dynamicWaves),
            turbulence: turbulence,
            fresnelOffset: fresnelOffset, fresnelScale: fresnelScale
        )
    }

    /// The per-sync feed, from a prim's resolved
    /// uniforms: the `uDynamicWaves` value the material
    /// instance must receive — the prim's `Y`, resolved
    /// once per sync by `resolveUniforms` (cycle 94
    /// seam), 1 when the description sets no `Y`.
    static func dynamicWaves(
        for uniforms: WaterPrimDrawUniforms
    ) -> Float {
        uniforms.dynamicWaves
    }
}
