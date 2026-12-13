// Killer Frost water prims — C94-1: the W/O consumer
// (mirror cycle 95, O94.1-adjacent; Linkpoint-Android
// remote main 1e424b26ef6464395488f6e66650c417434cf5bc,
// tree 976bd7b686ce878da051fed0e584913a4364a913;
// trunk water.mat, blob
// 293ad0ba984d74660db56ec4f1b41a32380986ff, 17,743 bytes,
// UNCHANGED in 1e424b26 — the shader already consumes
// uTime/uWaveDir on the normal-map scroll path.)
//
// The Filament material consumer contract for the W/O
// normal-map scroll, in pure Swift — no Filament, no
// UIKit — so the future Filament water material has a
// pinned consumer to satisfy, and the behaviour is
// pinned by the transliterated test vectors (vectors.py,
// R23). Cycle 94 landed the CPU side: WaterPrimWind
// resolves the directions and resolveUniforms sets
// uTime to the S-scaled time and uWaveDir1/uWaveDir2
// to the resolved directions, once per sync. This file
// is the MATERIAL side: what the shader must do with
// those uniforms, and the boundary where it must not.
//
// The trunk's normal-map scroll recipe (water.mat,
// fragment, `uUseNormalMap > 0.5` branch — viewer
// waterV.glsl:101-104, waterF.glsl:142-160, 208), pinned
// verbatim:
// - `t = uTime * 0.5` — the draw pool's phase time,
//   elapsed * 0.5. S scales uTime before it arrives
//   (cycle 94), so S moves the scroll rate too: S = 0
//   freezes the scroll, S = 2 doubles it.
// - Three scrolling coordinate sets per map, from world
//   XY: bigWave = worldXY * (0.04, 0.04) +
//   uWaveDir1 * t * 0.055; littleA = worldXY *
//   (0.45, 0.9) + uWaveDir2 * t * 0.13; littleB =
//   worldXY * (0.1, 0.2) + uWaveDir1 * t * 0.1.
//   The scroll offset is `uWaveDir * t * coeff`, so a
//   longer direction scrolls faster — W = 2 scrolls
//   twice as fast — and O rotates the scroll direction.
// - Six fetches (each layer mixed current/next by
//   uWaterBlend), combined (wave1 + wave2 * 0.4 +
//   wave3 * 0.6) * 0.5. The fetch + mix + combine happen
//   in the shader after sampling; the weights are pinned
//   here as contract constants, not recomputed — there
//   is no texture to sample in the model.
// - The main surface normal is the unscaled field
//   (waterF:230); normScale touches only the reflection
//   normal (waterF:226-228), via uNormalScaleMap.
//
// Uniform names + types the material must satisfy
// (water.mat parameters block):
// - uTime float — S-scaled elapsed time (cycle 94 seam).
// - uWaveDir1 float2, uWaveDir2 float2 — the resolved
//   world-frame wave directions (cycle 94 seam).
// - uNormalMap sampler2d, uNormalMap2 sampler2d — the
//   description's single normal map in both slots;
//   uWaterBlend float stays 0 (no cross-fade).
// - uNormalScaleMap float3 — the reflection-normal
//   scale (normScale touches only the reflection
//   normal).
// - uUseNormalMap float — the gate: > 0.5 selects this
//   path, else the analytic fallback.
//
// THE BOUNDARY (trunk choice, ported as a model fact):
// the analytic four-wave fallback (the `else` branch)
// uses the fixed web-renderer wave tables
// (uDirection01/uDirection23), which are NOT the
// description's wave directions — W and O move only
// the normal-mapped path. S moves both paths, through
// uTime. `coordinates(for:worldXY:)` returns nil on
// the fallback, so a caller cannot accidentally apply
// a W/O scroll to it: the scroll coordinates exist
// only when the normal map is bound.
//
// No water.mat on iOS yet (D93.2, unchanged): this
// file is the consumer contract the material must
// satisfy when it lands, not a shader. No Filament
// entity on iOS yet — pure model + command seam,
// labelled so.

import Foundation

/// The Filament material consumer contract for the W/O
/// normal-map scroll (spec §3; Phase 5 track, step
/// (c)+(d)) — the Swift mirror of the trunk water.mat
/// normal-map branch.
enum WaterMaterialScroll {
    /// The phase-time factor: `t = uTime * 0.5`
    /// (water.mat; the draw pool's phase time).
    static let timeFactor: Float = 0.5

    /// bigWave base scale (world XY), per component.
    static let bigWaveScale: (x: Float, y: Float) = (0.04, 0.04)
    /// bigWave scroll coefficient (uWaveDir1 * t * coeff).
    static let bigWaveCoefficient: Float = 0.055

    /// littleA base scale (world XY), per component.
    static let littleAScale: (x: Float, y: Float) = (0.45, 0.9)
    /// littleA scroll coefficient (uWaveDir2 * t * coeff).
    static let littleACoefficient: Float = 0.13

    /// littleB base scale (world XY), per component.
    static let littleBScale: (x: Float, y: Float) = (0.1, 0.2)
    /// littleB scroll coefficient (uWaveDir1 * t * coeff).
    static let littleBCoefficient: Float = 0.1

    /// Combination weights (shader-side, after sampling):
    /// wavef = (wave1 + wave2 * 0.4 + wave3 * 0.6) * 0.5.
    static let wave2Weight: Float = 0.4
    static let wave3Weight: Float = 0.6
    static let combinationScale: Float = 0.5

    /// The three scrolling coordinate sets for one
    /// fragment, in the trunk's order (bigWave, littleA,
    /// littleB). Each is a world-XY texture coordinate.
    struct Coordinates {
        /// Large-wave coordinates (uWaveDir1, coeff 0.055).
        var bigWave: [Float]
        /// First small-wave coordinates (uWaveDir2, 0.13).
        var littleA: [Float]
        /// Second small-wave coordinates (uWaveDir1, 0.1).
        var littleB: [Float]
    }

    /// The phase time: `t = uTime * 0.5`. uTime already
    /// carries S (cycle 94), so S = 0 freezes the scroll
    /// and S = 2 doubles its rate.
    static func scrollTime(uTime: Float) -> Float {
        uTime * timeFactor
    }

    /// The three scrolling coordinate sets for a fragment
    /// at `worldXY`, from the S-scaled `uTime` and the
    /// wind-resolved `waveDir1` / `waveDir2` a sync
    /// produced. The scroll offset on each layer is
    /// `uWaveDir * t * coeff` — W = 2 scrolls twice as
    /// fast, O rotates the scroll direction.
    static func coordinates(
        worldXY: [Float],
        uTime: Float,
        waveDir1: [Float],
        waveDir2: [Float]
    ) -> Coordinates {
        let t = scrollTime(uTime: uTime)
        return Coordinates(
            bigWave: [
                worldXY[0] * bigWaveScale.x
                    + waveDir1[0] * t * bigWaveCoefficient,
                worldXY[1] * bigWaveScale.y
                    + waveDir1[1] * t * bigWaveCoefficient,
            ],
            littleA: [
                worldXY[0] * littleAScale.x
                    + waveDir2[0] * t * littleACoefficient,
                worldXY[1] * littleAScale.y
                    + waveDir2[1] * t * littleACoefficient,
            ],
            littleB: [
                worldXY[0] * littleBScale.x
                    + waveDir1[0] * t * littleBCoefficient,
                worldXY[1] * littleBScale.y
                    + waveDir1[1] * t * littleBCoefficient,
            ]
        )
    }

    /// The analytic-fallback boundary: the scroll
    /// coordinates for a prim's resolved `uniforms` at
    /// `worldXY`, or nil when the normal map is not
    /// bound — the analytic fallback uses the fixed
    /// uDirection01/23 tables and must never receive a
    /// W/O scroll. `uniforms.timeSeconds` is already
    /// the S-scaled uTime and `waveDir1`/`waveDir2` the
    /// wind-resolved directions (cycle 94 seam), so this
    /// is the whole consumer: coordinates in, nil out
    /// on the fallback.
    static func coordinates(
        for uniforms: WaterPrimDrawUniforms,
        worldXY: [Float]
    ) -> Coordinates? {
        guard uniforms.useNormalMap else { return nil }
        return coordinates(
            worldXY: worldXY,
            uTime: uniforms.timeSeconds,
            waveDir1: uniforms.waveDir1,
            waveDir2: uniforms.waveDir2
        )
    }
}
