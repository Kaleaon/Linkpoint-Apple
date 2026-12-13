// Killer Frost water prims — T turbulence on prim water
// (mirror cycle 96; Linkpoint-Android remote main
// 20ed52435f506029ec9a278738b070891ccfe800, tree
// 5f55d3f4358c7c95cfe87c00f4b56fefdb2b7c88, parent
// 1e424b26; trunk water.mat, blob
// 8f3546943a00734f1cfdec8c4f330a90c60444b9, 19,686 bytes;
// WaterTurbulenceMaterialTest.kt, blob
// a87a1325638c4f607ccee5f2075411534baea538, 4,402 bytes,
// exactly 4 @Test methods; WaterPrimRender.kt, blob
// 4baba386d781c460cc8faf86302725028104298b, 24,945 bytes;
// WaterPrimRenderer.kt, blob
// 165842ea94816ee03af940e2c59dad6b08cc3767, 26,760 bytes.)
//
// The Filament material consumer contract for the T
// turbulence, in pure Swift — no Filament, no UIKit —
// so the future Filament water material has a pinned
// consumer to satisfy, and the behaviour is pinned by
// the transliterated test vectors (vectors.py, R24).
// Cycle 94 landed the CPU side for S/W/O and this file
// rides the same per-sync seam: WaterPrimRenderer's
// `resolveUniforms` sets `uTurbulence` once per sync
// from the prim's already-parsed `T` key (WaterPrim.swift
// parses `T`, clamped 0–1; WaterPrimRender.swift carries
// it on `ResolvedWaterParams.turbulence` — this cycle
// wires it in, it does not re-parse it).
//
// The trunk's T rule (water.mat fragment, pinned
// verbatim from the fetched .mat blob — the spec gives
// the key and range but no formula, so this is a trunk
// choice, ported as a model fact):
// - `uTurbulence` float, range 0–1, default 0. Absent
//   = 0 = today's surface exactly.
// - Normal-mapped path (`uUseNormalMap > 0.5`): the
//   small-wave layers count relatively stronger —
//   `wavef = (wave1 + wave2 * 0.4 * (1 + T) + wave3 *
//   0.6 * (1 + T)) * 0.5`. A uniform scale of wavef
//   would be normalised away by `normal =
//   normalize(wavef)`, so T boosts the small waves
//   (littleA/littleB, the high-frequency chop) RELATIVE
//   to the big wave: at T = 0 the weights are today's
//   0.4/0.6 exactly; at T = 1 the small waves count
//   double. The surface normal and the IBL normal both
//   move (they derive from wavef); the per-layer
//   fresnel uses the raw layers, so it does not move
//   with T. The glint moves with T because its normal
//   (`puncN`) derives from the surface normal.
// - Analytic fallback (the `else` branch): the slope
//   scales by the same factor — `slope *= 1.0 + T` —
//   after the four-wave loop, before the normal is
//   built from it (`normal = normalize(vec3(-slope *
//   uNormalScale, 1.0))`). Scaling the slope changes
//   the normal's direction (slope vs the fixed 1.0 z),
//   so it survives the normalize(). T = 0 leaves
//   today's slope untouched. The fixed direction tables
//   (uDirection01/uDirection23) are NOT touched by T
//   beyond this slope rule: no direction is rotated,
//   no phase is shifted, no frequency is changed.
// - uTurbulence is read exactly three times in
//   water.mat: twice in the wavef line (one per
//   small-wave layer) and once in the analytic slope
//   — and no other consumer. The trunk test pins the
//   count (4/4 in WaterTurbulenceMaterialTest).
//
// THE EXCLUSIONS (trunk choice, ported as model facts):
// - Region water never sets uTurbulence and stays at
//   the .mat default 0 — it has no description, so no
//   `T` key exists for it. `regionWater` below is that
//   0, not a value a caller may raise.
// - underwater.mat has no wave terms and does not
//   consume T; the finite-box walls do not consume T
//   either. The underwater variant and the walls keep
//   drawing while T moves the surface.
// - Rejected on the trunk (recorded, not re-litigated):
//   scaling uNormalScaleMap (the `n` key) — that only
//   touches the IBL reflection normal, duplicates `n`'s
//   job, and never moves the surface or the glint; and
//   scroll jitter on the fetch coordinates — chaotic
//   phase, harder to pin at source level, risks
//   aliasing.
//
// No water.mat on iOS yet (D93.2, unchanged): this
// file is the consumer contract the material must
// satisfy when it lands, not a shader. No Filament
// entity on iOS yet — pure model + command seam,
// labelled so.
//
// Cycle 97 (D96-3 — the Windows bridge has no
// analytic fallback at all): the analytic four-wave
// fallback itself is pinned here, not just the (1 +
// T) factor on it. The wave tables, the footprint
// fade, the four-wave slope loop, the normal build
// and the analytic fresnel are read from the fetched
// water.mat blob (water.mat :222–254, same blob as
// cycle 96 — the trunk made no .mat change), and the
// wake slope is pinned as AFTER both branches, never
// scaled by T (water.mat :256–262). `WaterPrimRenderer`'s
// wave tables delegate to the tables below, so the
// constants exist once.

import Foundation

/// The Filament material consumer contract for the T
/// turbulence (spec §3; Phase 5 track, step (c)+(d)) —
/// the Swift mirror of the trunk water.mat T behaviour.
enum WaterTurbulence {
    /// The uniform name the material must satisfy.
    static let uniformName = "uTurbulence"

    /// The .mat default: a prim without the `T` key, and
    /// the region water (which has no description),
    /// render exactly as before.
    static let defaultValue: Float = 0

    /// The spec range for `T` (0–1). The parser
    /// (WaterPrim.swift) already clamps it on the way
    /// in; the clamp here is the trunk's second line of
    /// defence, not a re-parse.
    static let range: ClosedRange<Float> = 0 ... 1

    /// The region water's turbulence: always 0. Region
    /// water never sets uTurbulence and stays at the
    /// .mat default — this is a constant, not a value a
    /// caller may raise.
    static let regionWater: Float = 0

    /// The resolved turbulence for one sync: the prim's
    /// parsed `T` key (nil = key absent), clamped to
    /// 0–1, defaulting to 0 — today's surface exactly.
    static func resolved(_ turbulence: Float?) -> Float {
        min(max(turbulence ?? defaultValue, range.lowerBound),
            range.upperBound)
    }

    /// The (1 + T) factor: the whole T rule is this
    /// factor applied to the small-wave weights in the
    /// normal-mapped path and to the analytic slope in
    /// the fallback. At T = 0 the factor is 1 — the
    /// identity, today's surface exactly.
    static func scaleFactor(_ turbulence: Float) -> Float {
        1 + turbulence
    }

    /// One small-wave weight with T applied: the trunk's
    /// base weight (0.4 for wave2, 0.6 for wave3, from
    /// `WaterMaterialScroll`) times (1 + T). The big
    /// wave's weight stays 1 — the boost is relative,
    /// so a uniform scale that normalize() would erase
    /// is never what happens.
    static func smallWaveWeight(base: Float, turbulence: Float) -> Float {
        base * scaleFactor(turbulence)
    }

    /// The combined wave field for one fragment, as the
    /// shader computes it: `(wave1 + wave2 * 0.4 * (1 +
    /// T) + wave3 * 0.6 * (1 + T)) * 0.5`. Each wave is
    /// a vec3 (one sampled normal-map layer). At T = 0
    /// this is exactly the cycle-95 combination
    /// `(wave1 + wave2 * 0.4 + wave3 * 0.6) * 0.5`.
    static func combinedWave(
        wave1: [Float],
        wave2: [Float],
        wave3: [Float],
        turbulence: Float
    ) -> [Float] {
        let factor = scaleFactor(turbulence)
        let w2 = WaterMaterialScroll.wave2Weight * factor
        let w3 = WaterMaterialScroll.wave3Weight * factor
        return [
            (wave1[0] + wave2[0] * w2 + wave3[0] * w3)
                * WaterMaterialScroll.combinationScale,
            (wave1[1] + wave2[1] * w2 + wave3[1] * w3)
                * WaterMaterialScroll.combinationScale,
            (wave1[2] + wave2[2] * w2 + wave3[2] * w3)
                * WaterMaterialScroll.combinationScale,
        ]
    }

    /// The analytic fallback's slope with T applied:
    /// `slope *= 1.0 + T`, after the four-wave loop,
    /// before the normal is built from it. The slope is
    /// a vec2 (world XY). T = 0 returns the slope
    /// untouched — the direction tables, phases and
    /// frequencies are never altered by T.
    static func analyticSlope(
        _ slope: [Float],
        turbulence: Float
    ) -> [Float] {
        let factor = scaleFactor(turbulence)
        return [slope[0] * factor, slope[1] * factor]
    }

    /// The analytic four-wave fallback's wave tables
    /// (cycle 97, D96-3 — the Windows bridge has none;
    /// the trunk's `WaterPrimRenderer.create`, :312–317,
    /// from the web renderer's `WATER_WAVES` in sky.ts —
    /// the same constants `EnvironmentRenderer` sets on
    /// the region water). `WaterPrimRenderer`'s
    /// `waveFrequency` / `wavePhase` / `waveAmplitude` /
    /// `waveDirection01` / `waveDirection23` /
    /// `waveNormalScale` delegate to these, so the tables
    /// exist once. The directions are packed two per
    /// vec4, exactly as the material's `uDirection01` /
    /// `uDirection23` uniforms: direction[0] =
    /// `uDirection01.xy`, [1] = `.zw`, [2] =
    /// `uDirection23.xy`, [3] = `.zw`.
    static let analyticFrequency: [Float] =
        [17.951958, 12.566371, 8.975979, 15.707963]
    static let analyticPhase: [Float] = [1.73, 0.64, 1.27, 0.9]
    static let analyticAmplitude: [Float] = [0.5, 0.5, 0.3, 0.4]
    static let analyticDirection01: [Float] = [1, 0.3, 0.4, 0.75]
    static let analyticDirection23: [Float] = [-0.5, 0.7, 0.63, -0.3]
    static let analyticNormalScale: Float = 0.06

    /// One wave's world-XY direction, unpacked from the
    /// two packed vec4s (`analyticDirection01` /
    /// `analyticDirection23`): [0] = (1, 0.3), [1] =
    /// (0.4, 0.75), [2] = (-0.5, 0.7), [3] = (0.63, -0.3).
    static func analyticDirection(_ index: Int) -> [Float] {
        switch index {
        case 0: return [analyticDirection01[0], analyticDirection01[1]]
        case 1: return [analyticDirection01[2], analyticDirection01[3]]
        case 2: return [analyticDirection23[0], analyticDirection23[1]]
        default: return [analyticDirection23[2], analyticDirection23[3]]
        }
    }

    /// The ground footprint of one pixel, stretched at
    /// grazing angles (water.mat :234):
    /// `distanceToCamera * uPixelAngle / max(viewDir.z,
    /// 0.1)` — the 0.1 floor is the trunk's, not a clamp
    /// iOS invents. `viewDir` is the normalised
    /// fragment-to-camera direction (`(uCameraPos -
    /// vWorld) / max(distance, 0.0001)`, water.mat
    /// :140–142).
    static func analyticFootprint(
        distanceToCamera: Float,
        pixelAngle: Float,
        viewDirZ: Float
    ) -> Float {
        distanceToCamera * pixelAngle / max(viewDirZ, 0.1)
    }

    /// One wave's footprint fade (water.mat :237):
    /// `clamp(1.0 - footprint * frequency[i] / PI, 0, 1)`
    /// — a wave whose wavelength is shorter than two
    /// footprints fades out instead of aliasing into
    /// speckle. PI here is the trunk's 3.14159 literal.
    static func analyticWaveWeight(
        footprint: Float,
        frequency: Float
    ) -> Float {
        min(max(1 - footprint * frequency / 3.14159, 0), 1)
    }

    /// The analytic four-wave fallback's slope (water.mat
    /// :233–246), as a pure value: per wave i 0..3,
    /// `slope += direction[i] * amplitude[i] *
    /// frequency[i] * cos(arg) * weight` with `arg =
    /// dot(direction[i], worldXY) * frequency[i] +
    /// uTime * phase[i]`, then `slope *= 1.0 + T` (the
    /// cycle-96 `analyticSlope` rule — the (1 + T)
    /// factor rides the slope AFTER the loop, never a
    /// single wave). `timeSeconds` is the S-scaled uTime
    /// (`WaterPrimWind.scaledTime`, cycle 94), so S moves
    /// the analytic phase with everything else; `T` is
    /// the resolved turbulence (0–1). T = 0 reproduces
    /// today's surface exactly. No wake term lives here
    /// — see `applyWakeSlope`.
    static func analyticSlopeFourWave(
        worldXY: [Float],
        distanceToCamera: Float,
        pixelAngle: Float,
        viewDirZ: Float,
        timeSeconds: Float,
        turbulence: Float
    ) -> [Float] {
        let footprint = analyticFootprint(
            distanceToCamera: distanceToCamera,
            pixelAngle: pixelAngle, viewDirZ: viewDirZ
        )
        var slope: [Float] = [0, 0]
        for i in 0 ..< 4 {
            let direction = analyticDirection(i)
            let weight = analyticWaveWeight(
                footprint: footprint,
                frequency: analyticFrequency[i]
            )
            let arg = (direction[0] * worldXY[0]
                + direction[1] * worldXY[1])
                * analyticFrequency[i]
                + timeSeconds * analyticPhase[i]
            let term = analyticAmplitude[i] * analyticFrequency[i]
                * cos(arg) * weight
            slope[0] += direction[0] * term
            slope[1] += direction[1] * term
        }
        return analyticSlope(slope, turbulence: turbulence)
    }

    /// The analytic fallback's surface normal (water.mat
    /// :247): `normalize(vec3(-slope * uNormalScale,
    /// 1.0))` — the IBL normal is the same vector
    /// (`normalIbl = normal`, :248), so this one value
    /// serves both.
    static func analyticNormal(slope: [Float]) -> [Float] {
        let x = -slope[0] * analyticNormalScale
        let y = -slope[1] * analyticNormalScale
        let length = sqrt(x * x + y * y + 1)
        return [x / length, y / length, 1 / length]
    }

    /// The analytic fallback's fresnel (water.mat
    /// :250–253): `cosV = max(dot(normal, viewDir), 0)`;
    /// `f1 = clamp(uFresnelOffset - uFresnelScale *
    /// cosV, 0, 1)`; `reflectance = clamp(f1 * f1 * 4, 0,
    /// 1)`; `radianceScale = 1.0` — the analytic branch
    /// has no per-layer fresnel to scale, so the
    /// radiance is unscaled by definition. Returns
    /// [reflectance, radianceScale].
    static func analyticFresnel(
        normal: [Float],
        viewDir: [Float],
        fresnelOffset: Float,
        fresnelScale: Float
    ) -> [Float] {
        let cosV = max(normal[0] * viewDir[0]
            + normal[1] * viewDir[1]
            + normal[2] * viewDir[2], 0)
        let f1 = min(max(fresnelOffset - fresnelScale * cosV, 0), 1)
        return [min(max(f1 * f1 * 4, 0), 1), 1]
    }

    /// The whole analytic fallback branch (water.mat
    /// :222–254) as one pure value: the four-wave slope
    /// with the (1 + T) factor, the normal (+ IBL normal,
    /// the same vector), and the analytic fresnel. The
    /// wake slope is deliberately NOT a parameter — the
    /// trunk applies it AFTER both branches (water.mat
    /// :256–262), so the caller adds it with
    /// `applyWakeSlope` once the branch is chosen, never
    /// scaled by T. Returns (normal, normalIbl,
    /// reflectance, radianceScale).
    static func analyticSurface(
        worldXY: [Float],
        distanceToCamera: Float,
        pixelAngle: Float,
        viewDir: [Float],
        timeSeconds: Float,
        turbulence: Float,
        fresnelOffset: Float,
        fresnelScale: Float
    ) -> (normal: [Float], normalIbl: [Float], reflectance: Float, radianceScale: Float) {
        let slope = analyticSlopeFourWave(
            worldXY: worldXY, distanceToCamera: distanceToCamera,
            pixelAngle: pixelAngle, viewDirZ: viewDir[2],
            timeSeconds: timeSeconds, turbulence: turbulence
        )
        let normal = analyticNormal(slope: slope)
        let fresnel = analyticFresnel(
            normal: normal, viewDir: viewDir,
            fresnelOffset: fresnelOffset, fresnelScale: fresnelScale
        )
        return (normal: normal, normalIbl: normal,
                reflectance: fresnel[0], radianceScale: fresnel[1])
    }

    /// The displacer wake ripple (water.mat :256–262),
    /// applied AFTER both branches — never scaled by T,
    /// never folded into the slope loop: `normal =
    /// normalize(vec3(normal.xy + wakeSlope, normal.z))`
    /// (and the same for `normalIbl`). The wake slope
    /// itself comes from `displacerCut` with uTime only;
    /// T never touches it. A zero wake returns the
    /// normal untouched.
    static func applyWakeSlope(
        normal: [Float],
        wakeSlope: [Float]
    ) -> [Float] {
        let x = normal[0] + wakeSlope[0]
        let y = normal[1] + wakeSlope[1]
        let length = sqrt(x * x + y * y + normal[2] * normal[2])
        return [x / length, y / length, normal[2] / length]
    }

    /// The per-sync feed, from a prim's resolved
    /// uniforms: the `uTurbulence` value the material
    /// instance must receive — the prim's `T`, resolved
    /// once per sync by `resolveUniforms` (cycle 94
    /// seam), 0 when the description sets no `T`.
    static func turbulence(
        for uniforms: WaterPrimDrawUniforms
    ) -> Float {
        uniforms.turbulence
    }
}
