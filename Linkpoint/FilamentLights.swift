// Linkpoint for iOS — Filament point/spot light entities (E-3, design §6).
//
// Swift-side mirror of the Android E-3 renderer remainder
// (Kaleaon/Linkpoint-Android remote main 022cacfc, local feca2e9,
// sessions 238/239: `core/scene/FilamentLights.kt`,
// `FilamentLightsTest` 17/17; `app/.../world/WorldRenderer.kt`
// `syncLights`). The pure mapping from the nearby-light selection
// to Filament light-entity specs, plus the sync model that decides
// which entities to create / re-issue / destroy each frame.
//
// This file is the model + the sync decision only — no Filament
// entity exists yet (renderer-pending). The Filament-on-Metal
// world view consumes `FilamentLightSyncAction` and owns the real
// `LightManager` calls (entity creation, `setPosition` /
// `setColor` / `setIntensityCandela` / `setFalloff` /
// `setDirection` / `setSpotLightCone`, entity destruction);
// see docs/E3-FILAMENT-LIGHTS-IOS.md.
//
// PRIMARY SOURCES (Android trunk, read 2026-12-01; the trunk's
// pins are the official viewer at cf58687 — spec-capture
// browser-task:1d2f0ed8 — and Filament 1.53.4 `LightManager.h`):
// - Selection: `selectNearbyLights` in deferred mode, farClip 256
//   (`RenderFarClip`), capped at 256 (`RenderLocalLightCount`
//   default), closest first.
// - Position: the drawable agent position, NO offset.
// - Spot direction: the prim −Z after the render rotation.
// - Spot cone: outer = fov/2, inner = outer (hard edge).
// - Intensity: calibrated candela (see
//   `filamentIntensityCandela`).
//
// TRAPS — do NOT "fix" these; they are the corrected rules from
// the session-228 raw read of the official viewer (cf58687):
// - `mCutoff` is unused in the deferred spot path (forward
//   hard-codes SpotCutoff 90 + SpotExponent 2); the cone comes
//   from the projection texture / FOV, never `mCutoff`.
// - Intensity is baked into RGB in C++ (`getLightLinearColor` =
//   RGB × alpha); Filament splits colour and intensity, so the
//   shell passes linear RGB as colour and the calibrated candela
//   as intensity — never multiply the colour by alpha here.
// - ×3.25 in all three deferred PBR shaders; the
//   `pbrCalcPointLightOrSpotLight` (×3.0) function is NOT called
//   by any deferred shader — the 3.25 is the calibration's
//   viewer-side factor, not 3.0.
// - `DEFERRED_LIGHT_FALLOFF` = 0.5f at `pipeline.cpp:240`;
//   size = radius × 1.5; the falloff uniform is the stored
//   value × 0.5.
// - 16-per-pass batching is a deferred-G-buffer artefact with no
//   forward analogue — the trunk's batching IS the selection +
//   256 cap (Filament clusters all scene lights; Engine max
//   2048).
//
// FADE-NOTE (pinned here, per mirror cycle 19):
// `LIGHT_FADE_TIME` = 0.2f. Fade scales colour ONLY in the
// forward path (`setupHWLights`); in the deferred path fade
// gates membership only. iOS already landed `NearbyLightFader`
// (mirror cycle 6, `LightFade.swift`) — the fader exists and
// `SessionBridge.syncFilamentLights` ticks it every frame, so
// the per-frame entity-intensity scaling IS this chunk's sync
// model (`intensityCandela × visibility`, the forward-path
// behaviour, exactly as the Android trunk does in
// `WorldRenderer.syncLights`). What is NOT this chunk: a
// separate deferred-membership fade — there is no deferred path
// on iOS, so there is nothing to gate.
//
// BASE STATUS (read-only; NOT modified): linkpoint-base decodes
// no 0x20/0x40 payloads (only `hasLight`) and its `SimObject`
// has no `light` / `lightImage`, so the shell registry is empty
// on the live grid until the base E-3 port lands. The specs
// below are therefore unexercised live until then — the sync
// model is verified by test vectors, not by a live light leg.
// Test vectors: docs/E3-FILAMENT-LIGHTS-IOS.md §Test vectors.
//
// NOT IN THIS CHUNK (open remainder): the material-side
// projection-texture term lives in the shared compiled
// `.filamat` set (the iOS renderer uses the same set as
// Android; the `.mat` source is the Android repo's) — the
// shell-side bind (`ProjectorMaterialBinding`) and the
// bound-projector selection + spot-entity suppression LANDED
// in mirror cycle 31 (`SpotProjector.swift`,
// `SessionBridge.syncFilamentLights`, `FilamentLightSync.sync`
// `suppressedLocalId:`), over the trunk's session 246
// (Android remote 1840ac32); sun shadows (the 4-split sun
// maps — LANDED in mirror cycle 40, `SunShadow.swift` + the
// bridge's `sunShadowOptions`; the Filament Metal application
// is the renderer remainder — see
// docs/E7-SUN-SHADOWS-IOS.md), per-frame fade as a separate
// deferred-membership step (see FADE-NOTE), HUD-attachment
// exclusion (no attach-point decode — a HUD light would
// illuminate from the avatar's position).
//
// SPOT SHADOWS (mirror cycle 25, design §6): the ≤ 2 winning
// spots cast shadows — `SpotShadow.swift` selects the winners
// per frame (`selectSpotShadowLights`, gated on shadow detail
// ≥ 2) and `FilamentLightSync` rebuilds an entity when its
// shadow slot flips (Filament 1.53.4 has no `setCastShadows`).
// The prim/terrain cast+receive flips are the Filament world
// view's piece (no `Drawn` / `Terrain` renderables exist in
// this tree yet); the environment dome keeps
// castShadows/receiveShadows false. See
// docs/SPOT-SHADOWS-IOS.md.
//
// SUN SHADOWS (mirror cycle 40, design §6, E-7): the sun's
// 4-split CSM — `SunShadow.swift` resolves the viewer split
// fractions + `BlurHappySize` map size, and the bridge's
// `syncSunShadow` decides re-apply (0.02 hysteresis, map-size
// change, first sync) + the `setShadowCaster` toggle (gate
// `shadowDetail ≥ 1`). The Filament Metal application —
// `LightManager.setShadowOptions` + `setCascadeSplitPositions`
// + `setShadowCaster` on the sun light's INSTANCE — is the
// renderer remainder: no Filament world view exists in this
// tree yet. Cast/receive audit AS LANDED (trunk): prims +
// terrain cast+receive; water, sky, clouds, stars, discs
// false/false (the viewer receives on water; the trunk does
// not — recorded deviation); particles cast false; HUD
// neither. See docs/E7-SUN-SHADOWS-IOS.md.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): Foundation only, no bridge. The
// Filament view's `LightManager` calls take Floats; this file
// works in Double (the Swift-side light convention, matching
// `LightParams`) and the view converts at the boundary. The
// feed point (`SessionBridge.updateLight`, rotation carried
// from the base `worldTransform`) must pin the base
// `SimObject.light` / `LightParams` export shapes first;
// those pins are TODO(first-Xcode-build) in the doc, not
// guessed here.

import Foundation

/// Far clip for the deferred-mode nearby selection
/// (`RenderFarClip`; featuretable high 256 / Scenegate 256).
let lightFarClip: Double = 256
/// Synced-entity cap = `RenderLocalLightCount` default (viewer)
/// — the trunk's batching.
let maxSyncedLights: Int = localLightCountDefault
/// Filament's silent minimum spot-cone half-angle, 0.5°
/// (`LightManager.h`).
let spotConeMinRad: Double = 0.00873
/// Filament's maximum spot-cone half-angle, π/2
/// (`LightManager.h`).
let spotConeMaxRad: Double = .pi / 2

/// Candela calibration constant (see `filamentIntensityCandela`):
/// d² / window at half the influence size =
/// 0.5625 / 0.87890625 = 0.64 exactly.
let filamentIntensityCalibration: Double = 0.64

/// One light as a Filament light entity (world space, linear
/// colour) — the Swift mirror of the trunk's
/// `FilamentLightSpec`. Positions and directions are [x, y, z]
/// triples in world space (Z up), matching the shell's
/// `LightCandidate` convention.
struct FilamentLightSpec: Equatable {
    let localId: Int64
    let isSpot: Bool
    let position: [Double]
    /// Spot direction (unit, world space); nil for point lights.
    let direction: [Double]?
    let colorR: Double
    let colorG: Double
    let colorB: Double
    /// Colour alpha = intensity (viewer: no separate intensity
    /// field); the projector's linear colour is colorRGB ×
    /// colorA (mirror cycle 29 — the trunk's `colorA`,
    /// `FilamentLights.kt`, session 244).
    let colorA: Double
    /// Luminous intensity in candela (Filament
    /// `intensityCandela`, before the frame's fade visibility
    /// is applied — the sync multiplies by visibility).
    let intensityCandela: Double
    /// Falloff distance = the viewer's discard radius
    /// (radius × 1.5, deferred size).
    let falloff: Double
    /// Viewer distance-attenuation falloff = stored
    /// `LightParams.falloff` × 0.5 (the deferred shader
    /// uniform); distinct from `falloff`, which is Filament's
    /// falloff distance (mirror cycle 29 — the trunk's
    /// `lightFalloff`, `FilamentLights.kt`, session 244).
    let lightFalloff: Double
    /// Light radius (the `LightParams` radius; the spot-shadow
    /// priority uses it — `SpotShadow.spotShadowPriority`).
    let radius: Double
    /// Spot cone half-angles in radians; equal (hard edge) for
    /// spots, 0 for points.
    let spotInner: Double
    let spotOuter: Double
    /// Projection texture id for the future projector pass;
    /// nil when none (a point light, or a spot whose image
    /// block carries the zero UUID — which is not a spot).
    let projectionTexture: UUID?
}

/// Luminous intensity in candela for a `LightParams`,
/// calibrated to the viewer at half the influence size
/// (the trunk's `filamentIntensityCandela`, verbatim):
/// viewer = 3.25 × `legacyDistanceAttenuation(0.5,
/// falloff×0.5)` × colour × alpha; Filament = candela / d² ×
/// (1 − (d/falloff)⁴)² with d = size/2, falloff = size, so the
/// window is (1 − 0.5⁴)² = 0.87890625 and d² =
/// (0.75×radius)² = 0.5625×radius²; 0.5625 / 0.87890625 =
/// 0.64 exactly. Colour is NOT included — Filament takes it
/// separately via `.color()`. The two reference points
/// (half-size and full radius) agree within ~7%, so the
/// constant is robust; the SHAPES differ (Filament
/// inverse-square + quartic window vs the viewer's legacy
/// ramp), so brightness diverges near the light (Filament
/// hotter as d→0) and at the edge — documented deviation,
/// not a bug.
func filamentIntensityCandela(params: LightParams) -> Double {
    let viewerAtHalf = 3.25
        * legacyDistanceAttenuation(distance: 0.5, falloff: params.falloff * deferredLightFalloff)
    return viewerAtHalf * filamentIntensityCalibration
        * params.radius * params.radius * params.intensity
}

/// Spot cone half-angles from a `LightImageParams`: outer =
/// `fov/2` (vertical half-angle; default `fov` π/2 → 45°),
/// inner = outer (hard edge — the viewer's cone test is
/// binary). Both clamped to Filament's documented range
/// `spotConeMinRad`...`spotConeMaxRad`. A nil image takes the
/// constructor-default `fov` π/2 (defensive; a real spot
/// always carries an image block). The viewer's cone is the
/// projection frustum — `fov` shapes the projection matrix
/// on the C++ side and the shader only tests the projected
/// texture coordinates, so the rectangular projector (aspect
/// = prim width/height) → circular Filament cone is a
/// documented deviation (vertical angle kept).
func spotConeAngles(image: LightImageParams?) -> (inner: Double, outer: Double) {
    let fov = image?.fov ?? (.pi / 2)
    let outer = max(spotConeMinRad, min(fov / 2, spotConeMaxRad))
    return (inner: outer, outer: outer)
}

/// Build one `FilamentLightSpec` if the light passes the viewer's
/// per-light render skips (radius > 0 and effective linear colour ×
/// intensity ≥ `lightMinIntensity`).
private func resolveFilamentLightSpec(
    localId: Int64,
    position: [Double],
    params p: LightParams,
    rotation: CameraQuat,
    image: LightImageParams?
) -> FilamentLightSpec? {
    guard p.radius > 0 else { return nil }
    let effective = max(p.colorR, p.colorG, p.colorB) * p.intensity
    guard effective >= lightMinIntensity else { return nil }
    let spot = image?.isSpotlight == true
    let (inner, outer) = spot ? spotConeAngles(image: image) : (inner: 0, outer: 0)
    let direction: [Double]? = spot
        ? directionVector(rotation: rotation)
        : nil
    return FilamentLightSpec(
        localId: localId,
        isSpot: spot,
        position: position,
        direction: direction,
        colorR: p.colorR,
        colorG: p.colorG,
        colorB: p.colorB,
        colorA: p.intensity,
        intensityCandela: filamentIntensityCandela(params: p),
        falloff: lightSize(radius: p.radius, deferred: true),
        lightFalloff: p.falloff * deferredLightFalloff,
        radius: p.radius,
        spotInner: inner,
        spotOuter: outer,
        projectionTexture: spot ? image?.texture : nil
    )
}

/// Map the (already closest-first) nearby lights to Filament
/// entity specs — the trunk's `resolveFilamentLights`,
/// verbatim. Applies the `maxSyncedLights` cap first — the
/// viewer caps `mNearbyLights` at `RenderLocalLightCount` before
/// the per-light render skips — then drops the lights the
/// viewer skips at render time: radius ≤ 0
/// (`renderDeferredLighting` skips `s ≤ 0.001`) and effective
/// linear colour × intensity < 0.001 (the intensity gate,
/// `calc_light_dist`, plus the colour~0 skip).
func resolveFilamentLights(nearby: [NearbyLight]) -> [FilamentLightSpec] {
    var out: [FilamentLightSpec] = []
    out.reserveCapacity(min(nearby.count, maxSyncedLights))
    for n in nearby.prefix(maxSyncedLights) {
        if let spec = resolveFilamentLightSpec(
            localId: n.localId,
            position: n.position,
            params: n.params,
            rotation: n.rotation,
            image: n.image
        ) {
            out.append(spec)
        }
    }
    return out
}

/// Map the faded nearby lights to Filament entity specs — the
/// trunk's `WorldRenderer.syncLights` mapping (`faded` →
/// `FilamentLightSpec`). Visibility is NOT folded into the spec:
/// the sync multiplies `intensityCandela × visibility` when it
/// issues the entity call, so a fade tick that moves only the
/// visibility is a one-field update (see
/// `FilamentLightSyncAction.intensityOnly`).
func resolveFilamentLights(faded: [FadedNearbyLight]) -> [FilamentLightSpec] {
    var out: [FilamentLightSpec] = []
    out.reserveCapacity(min(faded.count, maxSyncedLights))
    for f in faded.prefix(maxSyncedLights) {
        if let spec = resolveFilamentLightSpec(
            localId: f.localId,
            position: f.position,
            params: f.params,
            rotation: f.rotation,
            image: f.image
        ) {
            out.append(spec)
        }
    }
    return out
}

/// Spot direction from a render rotation: rotation × (0,0,−1),
/// normalised — the prim −Z after the render rotation
/// (`setupHWLights`, "this matches deferred rendering's object
/// light direction"). Returned as a [Double] triple; the
/// quaternion math itself is `CameraQuat.rotate` (Float, the
/// core `Quat.rotate` formula verbatim).
func directionVector(rotation: CameraQuat) -> [Double] {
    let d = rotation.rotate(CameraVec3(x: 0, y: 0, z: -1)).normalized()
    return [Double(d.x), Double(d.y), Double(d.z)]
}

/// One decision the Filament view must carry out for a light
/// entity — the `WorldRenderer.syncLights` reconcile, as data.
/// The view owns the real entities; the sync owns the decision
/// of what changes, so the decision is testable without
/// Filament. `castShadows` is part of every create (the trunk
/// sets it on the builder): `true` for one of the ≤ 2 spot
/// shadow winners this frame, `false` otherwise — a shadow-slot
/// flip rebuilds the entity, because Filament 1.53.4 has no
/// `setCastShadows` (see `SpotShadow.swift`).
enum FilamentLightSyncAction: Equatable {
    /// Create the entity (point or spot per `spec.isSpot`),
    /// with `intensityCandela × visibility` as its intensity
    /// and `castShadows(castsShadow)` — true only for a spot
    /// shadow winner this frame.
    case create(spec: FilamentLightSpec, visibility: Double, castsShadow: Bool)
    /// The spec changed but the type did not: re-issue every
    /// field (position, colour, `intensityCandela × visibility`,
    /// falloff; direction + cone for spots).
    case reissue(spec: FilamentLightSpec, visibility: Double)
    /// The spec is unchanged, only the fade visibility moved:
    /// re-issue the intensity only (`intensityCandela ×
    /// visibility`).
    case intensityOnly(localId: Int64, intensityCandela: Double)
    /// Destroy the entity (point↔spot flip's first half, a
    /// light that left the set, or teardown).
    case destroy(localId: Int64)
}

/// The applied-spec tracking for the Filament light entities
/// (design §6, E-3 renderer remainder): the trunk's
/// `WorldRenderer.syncLights` reconcile, as a pure state
/// machine over `FadedNearbyLight` frames. Only what moved is
/// re-issued; a point↔spot flip destroys + recreates (there
/// is no `LightManager.setType`); a shadow-slot flip destroys
/// + recreates too (there is no `LightManager.setCastShadows`
/// — see `SpotShadow.swift`); teardown destroys every
/// entity. One `sync` call per rendered frame, after the
/// fader tick — lights tick every frame, not on the 500 ms
/// object cadence.
final class FilamentLightSync {
    /// The spec last issued per local id.
    private var appliedSpecs: [Int64: FilamentLightSpec] = [:]
    /// The visibility last issued per local id.
    private var appliedVisibility: [Int64: Double] = [:]
    /// Whether the issued entity casts shadows per local id
    /// (mirror cycle 25): the shadow-slot state beside the spec,
    /// so a slot flip rebuilds the entity.
    private var appliedShadow: [Int64: Bool] = [:]

    /// How many light entities the view should hold right now.
    var lightsCount: Int { appliedSpecs.count }

    /// One frame of reconciliation. `faded` is the fader's
    /// per-frame output (closest first, visibility applied);
    /// `camera` is the renderer's camera in world space and
    /// `cameraAt` its lookAt direction (target − camera
    /// position, normalised — the Android trunk computes it the
    /// same way in `WorldRenderer.syncLights`); `shadowDetail`
    /// is the viewer's `RenderShadowDetail` (0...2, default 2).
    /// The ≤ 2 spot shadow winners are selected per frame
    /// (`selectSpotShadowLights`) and ride on the create action
    /// as `castsShadow`; the returned actions are in the order
    /// the view should carry them out (in-set creates/reissues
    /// first, then destroys for lights that left the set). The
    /// caller applies the actions and keeps the returned count
    /// as its `WorldStats.lights` analogue.
    /// `suppressedLocalId` (design §6, E-3 material pass,
    /// mirror cycle 31) is the bound projector's local id: its
    /// light IS the material-side `postLighting` term, not a
    /// Filament entity — it is skipped in the entity loop (so
    /// it never joins `keep`, and the stale sweep below
    /// destroys any entity it had) and excluded from the spot
    /// shadow winners (no shadow map exists for a suppressed
    /// entity). Nil (the default) suppresses nothing.
    func sync(
        faded: [FadedNearbyLight],
        camera: [Double],
        cameraAt: [Double],
        shadowDetail: Int,
        suppressedLocalId: Int64? = nil
    ) -> [FilamentLightSyncAction] {
        let specs = resolveFilamentLights(faded: faded)
        let shadowWinners = selectSpotShadowLights(
            specs: specs,
            camera: camera,
            cameraAt: cameraAt,
            shadowDetail: shadowDetail,
            excludingLocalId: suppressedLocalId
        )
        return sync(
            specs: specs,
            faded: faded,
            shadowWinners: shadowWinners,
            suppressedLocalId: suppressedLocalId
        )
    }

    /// Reconcile pre-resolved `specs` and `shadowWinners` for one
    /// frame without re-running `resolveFilamentLights` or
    /// `selectSpotShadowLights`. Callers that already computed both
    /// (e.g. `SessionBridge.syncFilamentLights`) pass them directly.
    func sync(
        specs: [FilamentLightSpec],
        faded: [FadedNearbyLight],
        shadowWinners: Set<Int64>,
        suppressedLocalId: Int64? = nil
    ) -> [FilamentLightSyncAction] {
        let visibilityById: [Int64: Double] = Dictionary(
            uniqueKeysWithValues: faded.map { ($0.localId, $0.visibility) }
        )
        var actions: [FilamentLightSyncAction] = []
        var keep: Set<Int64> = []
        keep.reserveCapacity(specs.count)
        for spec in specs {
            // Suppressed: the bound projector's light is the
            // material-side `postLighting` term — keeping the
            // entity would double-count it, and dropping the
            // term would leave the spot dark. Skipping it here
            // also leaves it out of `keep`, so the stale sweep
            // below destroys any entity it had.
            if spec.localId == suppressedLocalId { continue }
            keep.insert(spec.localId)
            let visibility = visibilityById[spec.localId] ?? 1
            let castsShadow = shadowWinners.contains(spec.localId)
            if appliedSpecs[spec.localId] == nil {
                actions.append(.create(spec: spec, visibility: visibility, castsShadow: castsShadow))
                appliedSpecs[spec.localId] = spec
                appliedVisibility[spec.localId] = visibility
                appliedShadow[spec.localId] = castsShadow
            } else if appliedSpecs[spec.localId] != spec || appliedShadow[spec.localId] != castsShadow {
                if appliedSpecs[spec.localId]!.isSpot != spec.isSpot || appliedShadow[spec.localId] != castsShadow {
                    // No LightManager.setType / setCastShadows: a
                    // point↔spot flip or a shadow-slot flip
                    // rebuilds the entity.
                    actions.append(.destroy(localId: spec.localId))
                    actions.append(.create(spec: spec, visibility: visibility, castsShadow: castsShadow))
                } else {
                    actions.append(.reissue(spec: spec, visibility: visibility))
                }
                appliedSpecs[spec.localId] = spec
                appliedVisibility[spec.localId] = visibility
                appliedShadow[spec.localId] = castsShadow
            } else if appliedVisibility[spec.localId] != visibility {
                // Fade tick only: the spec is unchanged, only the
                // visibility moved.
                actions.append(.intensityOnly(
                    localId: spec.localId,
                    intensityCandela: spec.intensityCandela * visibility
                ))
                appliedVisibility[spec.localId] = visibility
            }
        }
        // Collect first: destroys must not happen while the
        // in-set actions are still being decided.
        let stale = appliedSpecs.keys.filter { !keep.contains($0) }
        for localId in stale.sorted() {
            actions.append(.destroy(localId: localId))
            appliedSpecs.removeValue(forKey: localId)
            appliedVisibility.removeValue(forKey: localId)
            appliedShadow.removeValue(forKey: localId)
        }
        return actions
    }

    /// Destroy every entity (logout / region change / teardown):
    /// a light never survives into a region it does not belong
    /// to. Returns the destroy actions in local-id order; the
    /// view carries them out, then the sync is empty.
    func teardown() -> [FilamentLightSyncAction] {
        let actions = appliedSpecs.keys.sorted().map {
            FilamentLightSyncAction.destroy(localId: $0)
        }
        appliedSpecs.removeAll()
        appliedVisibility.removeAll()
        appliedShadow.removeAll()
        return actions
    }

    /// Forget all applied state without emitting actions (the
    /// entities are already gone — e.g. the Filament view was
    /// torn down out from under the sync). Prefer `teardown`
    /// whenever the view is still alive to carry the destroys.
    func reset() {
        appliedSpecs.removeAll()
        appliedVisibility.removeAll()
        appliedShadow.removeAll()
    }
}
