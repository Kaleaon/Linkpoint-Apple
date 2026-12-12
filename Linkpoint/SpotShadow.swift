// Linkpoint for iOS — spot shadow-map assignment (E-3, design §6).
//
// The pure-Swift mirror of the Android trunk's `SpotShadow.kt`
// (Kaleaon/Linkpoint-Android remote main 5c28af5b, local 22095e8,
// sessions 241/242): the viewer's 2 spot shadow maps, gated by
// `RenderShadowDetail` > 1, with the 2 winners picked by projected
// screen pixel area.
//
// PRIMARY SOURCES (Android trunk, read 2026-12-01; the trunk's
// pins are the official viewer at cf58687 — spec-capture
// browser-task:f45bf288 + raw-read follow-up):
// - Allocation: 2 spot maps when `RenderShadowDetail > 1`
//   (`allocateShadowBuffer`, `pipeline.cpp:1004–1010`); 4 sun maps
//   when detail > 0 (`:981–990`) — the sun maps are the E-7
//   chunk (`SunShadow.swift`, mirror cycle 40), NOT this one.
// - Selection: `LLVOVolume::updateSpotLightPriority`
//   (`llvovolume.cpp:3334–3352`) scores `mSpotLightPriority =
//   gPipeline.calcPixelArea(pos, LLVector3(r,r,r), *camera)`
//   (`:3352`), evaluated at a doubly-offset point
//   (`llvovolume.cpp:3342–3350`): `pos = light position +
//   (spot direction × r) − (camera at-axis × r)` — first pushed
//   forward along the beam by the radius (`:3345–3347`), then
//   pulled back along the camera's forward axis by the same
//   radius (`:3349–3350`). `getSpotLightPriority` is `:3329–3331`;
//   the update early-returns during cube snapshots (`:3336–3339`).
// - Slots: `setupSpotLight` (`pipeline.cpp:9126`, `:9195–9245`)
//   insertion-sorts into the 2-slot `mTargetShadowSpotLight` by
//   priority — the two largest projected pixel areas win; ties
//   keep insertion order. Slot/fade via `PROJECTOR_SHADOW_INDEX`
//   (`:9205`) / `PROJECTOR_SHADOW_FADE` (`:9207–9213`).
// - The setting: `RenderShadowDetail`, `settings.xml:9452`, S32,
//   default 2; UI 0 None / 1 Sun/Moon / 2 Sun/Moon + Projectors;
//   sun ≥ 1, spot ≥ 2 (`pipeline.cpp:981` vs `:1004`;
//   `llviewershadermgr.cpp:818–828` `SUN_SHADOW` ≥ 1,
//   `SPOT_SHADOW` ≥ 2). Level 3 keeps colour writes
//   (`pipeline.cpp:9555`, variance shadow mapping — inference,
//   not a documented level); the shell clamps to 0...2 and never
//   offers 3.
//
// THE MODEL (verbatim from that source — do NOT "simplify" it):
// - Priority is the `calcPixelArea` score with the constant
//   screen factor divided out, so ranking by this value is
//   ranking by pixel area for a fixed frame: `(radius /
//   distance)²` at the doubly-offset point. `distance` is
//   clamped to `minShadowDistance` so a camera sitting on the
//   evaluation point scores finite instead of infinite.
// - Only spots win: the viewer's 2 maps are spot maps only
//   (`mShadowSpotLight[2]`), and a point light has no projection
//   frustum to shadow-map. A huge close point light still loses
//   to a small far spot.
// - Slot changes SNAP: the viewer's `PROJECTOR_SHADOW_FADE`
//   cross-fade has no Filament analogue — Filament 1.53.4
//   `LightManager` has no `setCastShadows` (only
//   `Builder.castShadows`, `LightManager.h:465`), so winning or
//   losing one of the 2 slots rebuilds the entity (the same
//   rebuild as a point↔spot flip). `LightFade` still fades the
//   light's intensity; only the shadow appears/disappears with
//   the slot. Recorded deviation, not a bug.
// - The trunk is FORWARD and the viewer has NO forward-path spot
//   shadows (`generateSunShadow` returns if `!sRenderDeferred`,
//   `pipeline.cpp:9915`), so this is a deliberate forward
//   analogue, not viewer parity: Filament's native
//   shadow-casting spot lights (`LightManager.Builder.castShadows`)
//   stand in for the viewer's 2 deferred spot maps. The
//   selection rule is ported exactly; the sampling (5-tap
//   `pcfSpotShadow`, `shadowUtil.glsl:73–95`) has no Filament
//   analogue — Filament does its own PCF.
// - Level 1 enables the sun's 4-split CSM (`SunShadow.swift`,
//   mirror cycle 40, E-7); level 0 behaves like the viewer
//   with all maps unallocated, and level 0/1 behaves like the
//   viewer with spot maps unallocated.
//
// iOS parameters honoured (translation, never a copy of the
// Android code):
// - The setting is GLOBAL, not per-account: the viewer's
//   `RenderShadowDetail` is a viewer-wide setting, so iOS keeps
//   it in `UserDefaults` under `linkpoint.shadowDetail`
//   (`SessionBridge.Prefs`), the same global-preference precedent
//   as the grid key / remembered name — never a per-account file.
// - Touch input, single-window phone/tablet form factor: the
//   three levels live in their own Shadow Detail sheet from the
//   connected view — the same sheet-per-section pattern as Camera
//   / Text Mode / LOD / Voice moderation / Privacy / Motion
//   Smoothing / Language, because there is no unified Settings
//   screen in the iOS shell yet. SwiftUI Picker, no UIKit. Safe
//   areas / notch are the sheet's own.
// - Sandbox: `UserDefaults` is app-private storage — the value
//   never leaves the sandbox.
// - No background execution: the value is read at bridge init
//   while the app is foregrounded and written on every settings
//   edit while the app is foregrounded; the sync reads the
//   bridge's published value per frame, never from disk.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): Foundation only, no bridge. The
// Filament view's `LightManager` calls take Floats; this file
// works in Double (the Swift-side light convention, matching
// `LightParams` / `FilamentLightSpec`) and the view converts at
// the boundary. The `cameraAt` the sync takes is the Filament
// view's lookAt direction (target − camera position,
// normalised) — exactly as the Android trunk computes it in
// `WorldRenderer.syncLights` — and the default `[0, 0, -1]`
// (looking down −Z) is the test-vector convention, never a
// guessed camera.
//
// NOT IN THIS CHUNK (open remainder): projection texture /
// focus / ambiance (no Filament light-cookie API — a spot
// renders as a plain cone; the texture id rides in the spec
// for the future projector pass), sun shadows (the 4-split sun
// maps — LANDED in mirror cycle 40, `SunShadow.swift`; the
// Filament Metal application is the renderer remainder),
// prim/terrain
// cast+receive flips (the iOS tree has no `Drawn` / `Terrain`
// renderables yet — the Filament world view owns them when it
// lands; see docs/SPOT-SHADOWS-IOS.md), HUD-attachment
// exclusion (no attach-point decode — a HUD light would cast
// from the avatar's position).
//
// Test vectors: docs/SPOT-SHADOWS-IOS.md §Test vectors
// (T1–T12, mirrored from the trunk's `SpotShadowTest` 12/12).

import Foundation

/// The viewer allocates exactly 2 spot shadow maps
/// (`pipeline.cpp:1004–1010`).
let maxSpotShadows: Int = 2

/// Spot shadows turn on at `RenderShadowDetail` ≥ 2 (viewer
/// `> 1` ≡ `≥ 2`).
let spotShadowDetailMin: Int = 2

/// The viewer's `RenderShadowDetail` default
/// (`settings.xml:9452`).
let shadowDetailDefault: Int = 2

/// The highest shadow-detail level the shell offers. The viewer
/// has a level 3 (variance shadow mapping, `pipeline.cpp:9555`
/// — inference, not a documented level); the shell clamps to
/// 0...2 and never offers it.
let shadowDetailMax: Int = 2

/// The distance clamp for the priority computation: a camera
/// sitting on the evaluation point scores finite instead of
/// infinite.
let minShadowDistance: Double = 0.001

/// One shadow-detail level, under the viewer's own UI labels
/// (`settings.xml` / the viewer's Shadows combo): 0 None,
/// 1 Sun/Moon, 2 Sun/Moon + Projectors. Level 1 enables the
/// sun's 4-split shadow map (`SunShadow.swift`) — and its row
/// says so.
struct ShadowDetailLevel {
    let value: Int
    let label: String
    let note: String
}

/// The three levels, in viewer order, with their viewer labels
/// and honest notes. The view renders these rows verbatim —
/// never paraphrase the labels.
let shadowDetailLevels: [ShadowDetailLevel] = [
    ShadowDetailLevel(value: 0, label: "None", note: "No shadows"),
    ShadowDetailLevel(
        value: 1, label: "Sun/Moon",
        note: "The sun casts the 4-split shadow map"
    ),
    ShadowDetailLevel(
        value: 2, label: "Sun/Moon + Projectors",
        note: "Spot lights cast shadows"
    ),
]

/// Clamp a stored / incoming shadow-detail value to the
/// offered range 0...2. A value read from storage that is out
/// of range (a hand-edited default, a future level 3) fails
/// safe to the nearest offered level, never to an unbuilt one.
func shadowDetailClamped(_ value: Int) -> Int {
    max(0, min(value, shadowDetailMax))
}

/// The doubly-offset evaluation point
/// (`llvovolume.cpp:3342–3350`): `position + direction × radius
/// − cameraAt × radius` — forward along the beam, back along
/// the camera axis. All three inputs are world-space [x, y, z]
/// triples (Z up), matching the shell's `FilamentLightSpec`
/// convention; `direction` is nil for point lights (never
/// reached — the priority returns 0 for non-spots first) and
/// defaults to (0, 0, −1) when absent.
func spotShadowEvalPoint(spec: FilamentLightSpec, cameraAt: [Double]) -> [Double] {
    let direction = spec.direction ?? [0, 0, -1]
    return [
        spec.position[0] + direction[0] * spec.radius - cameraAt[0] * spec.radius,
        spec.position[1] + direction[1] * spec.radius - cameraAt[1] * spec.radius,
        spec.position[2] + direction[2] * spec.radius - cameraAt[2] * spec.radius,
    ]
}

/// Projected-area priority of one spot spec as seen from
/// `camera` looking along `cameraAt` (the camera's forward
/// axis, unit length): the `calcPixelArea` score with the
/// constant screen factor divided out, so ranking by this value
/// is ranking by pixel area for a fixed frame.
///
/// The evaluation point is the viewer's doubly-offset point
/// (`llvovolume.cpp:3342–3350`): `position + direction × radius
/// − cameraAt × radius`. `distance` is clamped to
/// `minShadowDistance` so a camera sitting on the evaluation
/// point scores finite instead of infinite.
func spotShadowPriority(spec: FilamentLightSpec, camera: [Double], cameraAt: [Double]) -> Double {
    guard spec.isSpot, spec.radius > 0 else { return 0 }
    let dirX: Double
    let dirY: Double
    let dirZ: Double
    if let direction = spec.direction {
        dirX = direction[0]
        dirY = direction[1]
        dirZ = direction[2]
    } else {
        dirX = 0
        dirY = 0
        dirZ = -1
    }
    let radius = spec.radius
    let evalX = spec.position[0] + dirX * radius - cameraAt[0] * radius
    let evalY = spec.position[1] + dirY * radius - cameraAt[1] * radius
    let evalZ = spec.position[2] + dirZ * radius - cameraAt[2] * radius
    let dx = evalX - camera[0]
    let dy = evalY - camera[1]
    let dz = evalZ - camera[2]
    let distance = max(sqrt(dx * dx + dy * dy + dz * dz), minShadowDistance)
    let r = radius / distance
    return r * r
}

/// The localIds of the spot lights that cast shadows this frame:
/// spots only, the `maxSpotShadows` highest priorities, gated on
/// `shadowDetail` ≥ `spotShadowDetailMin`. Ties keep input order
/// — matching the viewer's insertion sort in `setupSpotLight`
/// (and Kotlin's stable sort in the trunk). Empty when the gate
/// is off — level 0/1 behaves like the viewer with spot maps
/// unallocated (the sun maps the level-1 half buys are the
/// 4-split CSM — `SunShadow.swift`, mirror cycle 40).
///
/// `excludingLocalId` optionally skips one light (such as the
/// bound projector) without requiring callers to allocate a
/// filtered copy of `specs`.
///
/// Point lights never win: the viewer's 2 maps are spot maps only
/// (`mShadowSpotLight[2]`), and a point light has no projection
/// frustum to shadow-map.
func selectSpotShadowLights(
    specs: [FilamentLightSpec],
    camera: [Double],
    cameraAt: [Double],
    shadowDetail: Int,
    excludingLocalId: Int64? = nil
) -> Set<Int64> {
    guard shadowDetail >= spotShadowDetailMin else { return [] }
    // Single O(S) pass for `maxSpotShadows` (2) winners; strict `>`
    // preserves input order on ties without allocating or sorting.
    var firstId: Int64?
    var firstPriority: Double = -.infinity
    var secondId: Int64?
    var secondPriority: Double = -.infinity

    for spec in specs {
        guard spec.isSpot, spec.localId != excludingLocalId else { continue }
        let priority = spotShadowPriority(spec: spec, camera: camera, cameraAt: cameraAt)
        if firstId == nil || priority > firstPriority {
            secondId = firstId
            secondPriority = firstPriority
            firstId = spec.localId
            firstPriority = priority
        } else if secondId == nil || priority > secondPriority {
            secondId = spec.localId
            secondPriority = priority
        }
    }

    var winners = Set<Int64>()
    winners.reserveCapacity(maxSpotShadows)
    if let firstId { winners.insert(firstId) }
    if let secondId { winners.insert(secondId) }
    return winners
}
