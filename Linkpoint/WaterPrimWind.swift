// Killer Frost water prims — S/W/O renderer keys on prim water
// (mirror cycle 94; Linkpoint-Android remote main
// 1e424b26ef6464395488f6e66650c417434cf5bc, tree
// 976bd7b686ce878da051fed0e584913a4364a913; core
// WaterPrimWind.kt, blob
// 53acbf2264e3ca13c50ac2bf9bd49e49c4d12de1, 4,153 bytes;
// WaterPrimWindTest.kt, blob
// 52510f2c95f357333cba8294a9be75970b637946, 4,616 bytes.)
//
// The :core wind/time resolution for prim water, in pure Swift
// — no Filament, no UIKit — so the app renderer just applies
// what this returns, and the behaviour is pinned by the
// transliterated test vectors (vectors.py, R22). The trunk's
// choices (the spec gives the keys and ranges but no
// formulas) are ported verbatim:
// - **S (time scale, 0–4, default 1)** scales the elapsed time
//   before it reaches the shader: `uTime = timeSeconds * S`.
//   It moves every time-driven term in water.mat at once —
//   the normal-map scroll (`t = uTime * 0.5`), the analytic
//   four-wave phase (`uTime * phase`), and the displacer wake
//   ripple (`sin(... - time * 3)`). S = 0 freezes the water;
//   S = 2 doubles its animation rate.
// - **O (wind rotation, degrees, default 0)** rotates the
//   prim's wave directions in world frame, after the prim-yaw
//   rotation that turns them from prim-local to world.
//   Counterclockwise in XY viewed from +Z: O = 90 turns
//   (1, 0) into (0, 1).
// - **W (wind speed, 0.1–50, default 1)** scales the
//   magnitude of the world-frame wave directions. In the
//   normal-map path the scroll offset is `uWaveDir * t *
//   coeff`, so a longer direction scrolls faster — W = 2
//   scrolls twice as fast. The analytic fallback keeps the
//   fixed web-renderer wave tables (uDirection01/23), which
//   are not the description's wave directions, so W and O
//   move only the normal-mapped path; S moves both paths,
//   through uTime.
//
// Missing keys fall back to the no-change defaults (S = 1,
// W = 1, O = 0), so a prim without them renders exactly as
// before. Values are coerced to the spec ranges here as well
// as in the parser, so the resolver is safe on raw floats.
// (The parser in WaterPrim.swift already clamps them on the
// way in; the clamp here is the trunk's second line of
// defence, not a re-parse.)
//
// No water.mat on iOS yet (D93.2, unchanged): the resolved
// directions and scaled time exist only as the uniform-name
// + value contract (`uTime`, `uWaveDir1`, `uWaveDir2`) the
// material must satisfy when it lands. No Filament entity
// on iOS yet — pure model + command seam, labelled so.

import Foundation

/// The :core wind/time resolution for prim water (spec §3;
/// Phase 5 track, step (c)+(d)) — the Swift mirror of core
/// `WaterPrimWind`.
enum WaterPrimWind {
    /// One prim's wave directions after wind, plus its
    /// effective time scale.
    struct Resolved {
        /// Large-wave scroll direction, world frame,
        /// yaw-then-wind rotated and W-scaled.
        var largeDirection: [Float]
        /// Small-wave scroll direction, same treatment.
        var smallDirection: [Float]
        /// Effective time scale (S, default 1).
        var timeScale: Float
    }

    /// Resolve the shader's wave directions from the
    /// description's prim-local ones (`largeLocal` /
    /// `smallLocal`, spec §3 `w`/`v`). `rotation` is the
    /// prim's world rotation (yaw for a finite box);
    /// `windSpeed` (W), `windRotation` (O, degrees) and
    /// `timeScale` (S) are the resolved description values
    /// (nil = key absent).
    static func resolve(
        largeLocal: [Float],
        smallLocal: [Float],
        rotation: CameraQuat,
        windSpeed: Float?,
        windRotation: Float?,
        timeScale: Float?
    ) -> Resolved {
        let speed = min(max(windSpeed ?? 1, 0.1), 50)
        let angle = (windRotation ?? 0) * Float.pi / 180
        let cosA = cos(angle)
        let sinA = sin(angle)
        return Resolved(
            largeDirection: windDirection(
                largeLocal, rotation: rotation,
                cosA: cosA, sinA: sinA, speed: speed
            ),
            smallDirection: windDirection(
                smallLocal, rotation: rotation,
                cosA: cosA, sinA: sinA, speed: speed
            ),
            timeScale: min(max(timeScale ?? 1, 0), 4)
        )
    }

    /// Elapsed time scaled by S (nil = key absent = 1, no
    /// change).
    static func scaledTime(_ timeSeconds: Float, timeScale: Float?) -> Float {
        timeSeconds * min(max(timeScale ?? 1, 0), 4)
    }

    /// One direction through the chain: prim-local → world
    /// (the prim's yaw), then rotated by the wind angle,
    /// then scaled by the wind speed. The shader scrolls on
    /// world XY, so only x/y survive.
    private static func windDirection(
        _ local: [Float],
        rotation: CameraQuat,
        cosA: Float,
        sinA: Float,
        speed: Float
    ) -> [Float] {
        let world = rotation.rotate(CameraVec3(
            x: local[0], y: local[1], z: 0
        ))
        let x = world.x * cosA - world.y * sinA
        let y = world.x * sinA + world.y * cosA
        return [x * speed, y * speed]
    }
}
