// Linkpoint for iOS — projection-texture projector pass (E-3, design §6).
//
// The pure-Swift mirror of the Android trunk's `SpotProjector.kt`
// (Kaleaon/Linkpoint-Android remote main 5831c426, local d4b2c77,
// sessions 244/245): the viewer's `setupSpotLight` +
// `gDeferredSpotLightProgram` frustum as a resolved projector —
// origin + orthonormal basis + tan(fov/2) + aspect — instead of
// the viewer's 4×4 `proj_mat`, which is what the material-side
// `postLighting` term needs per fragment.
//
// PRIMARY SOURCES (Android trunk, read 2026-12-01; the trunk's
// shader pins are raw-verified session 244 — direct raw reads of
// cf58687 `spotLightF.glsl` (500 lines) and `deferredUtil.glsl`
// (1194 lines)):
// - `projectToTc` mirrors `clipProjectedLightVars`
//   (`deferredUtil.glsl:254-285`) in world space; the focus
//   ramp, edge fade and radial falloff mirror
//   `getProjectedLightDiffuseColor` (:454-467),
//   `getTexture2DLodDiffuse` (:384-413) and
//   `getTexture2DLodAmbient` (:355-380).
// - `l_dist` for the focus ramp is `dot(pos − center, axis)` —
//   the signed distance along the beam from the LIGHT CENTER,
//   not the projector origin (`clipProjectedLightVars`:
//   `l_dist = −dot(center − pos, proj_n)`). The half-vector
//   light direction, by contrast, uses the ORIGIN
//   (`spotLightF.glsl:245`: `lv = proj_origin − pos`).
//   Distance attenuation uses the center-based distance, as in
//   `clipProjectedLightVars`.
// - FLAG (carried from the trunk, session 244): the s238/s241
//   `pipeline.cpp` / `llvovolume.cpp` line pins are STRUCK
//   pending a dedicated re-pinning pass — they did NOT survive
//   a direct raw re-read of cf58687 (spot-checks landed inside
//   unrelated functions). This file cites NO pipeline /
//   llvovolume line numbers; the formulas stand (corroborated
//   across captures and by the raw shader reads).
//
// THE MODEL (verbatim from the trunk — do NOT "simplify" it):
// - Basis form: origin + orthonormal basis right/up/axis +
//   tan(fov/2) + aspect + near/far/range + focus/ambiance/
//   projLod + linear colour × alpha + falloff + size. Same
//   frustum geometry as the viewer's `proj_mat`.
// - Guards (deliberate trunk deviations, kept verbatim):
//   fov/2 coerced into the Filament cone range, half-angle
//   capped just below π/2 so the float `tan(π/2)` sign-flip
//   cannot make `dist` negative; scale components coerced to
//   ≥ 1e-6; range clamped to ≥ 1e-3; `diffuseEdgeFade` with
//   projLod ≤ 0 / edge ≤ 0 returns 1.0 (lod 0 = sharpest, no
//   fade — the viewer's d/0 limit).
// - There is deliberately NO far clip in `projectToTc`: the
//   viewer never tests `z > 1`; the size clip bounds the
//   region instead. The cone test (`u`/`v` ∈ (0,1)) is
//   separate — see `insideCone`.
// - Texture V orientation is unconfirmed on screen (same
//   caveat as the moon texture, trunk s214): `v` increases
//   with +up in the rotated prim frame, which matches the
//   viewer's GL convention, but the fetch path has not been
//   proven against a real projected texture yet.
//
// iOS parameters honoured (translation, never a copy of the
// Android code):
// - Double + `[Double]` triples, the Swift-side light
//   convention (`FilamentLightSpec` / `SpotShadow.swift`) —
//   the Filament view converts at the boundary. The trunk
//   works in Float; the Double form is the iOS light files'
//   convention, and the test vectors transliterate it exactly
//   in float64 Python.
// - Rotation arrives as `CameraQuat` (the shell registry's
//   render rotation); the basis rotation below applies the
//   `CameraQuat.rotate` formula in Double (`rotateVector(_:by:)`)
//   so the resolver stays in one precision end to end.
// - Prim scale is an explicit parameter: the shell registry
//   (`LightCandidate` / `NearbyLight`) carries position +
//   rotation but NO prim scale, and the base exposes no scale
//   either — the Filament view supplies the object's scale
//   from the scene object when it wires the resolve (open
//   item O-SP-1). A zero scale is degenerate in the viewer;
//   the guard coerces components to ≥ 1e-6, never to a
//   guessed default.
// - Touch input, single-window phone/tablet form factor: the
//   projector has no user-facing surface — no view, no
//   settings row. The material-side term that consumes it
//   landed in mirror cycle 31 (`ProjectorMaterialBinding` +
//   `selectBoundProjector` — see
//   docs/SPOT-PROJECTOR-MATERIAL-IOS.md).
// - Sandbox / lifecycle: pure computation, no I/O, no
//   background execution — nothing to sandbox.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): Foundation only, no bridge. The
// feed point (`SessionBridge` prefetch seam) must pin the
// base `SimObject.light` / `LightParams` export shapes first;
// those pins are TODO(first-Xcode-build) in the doc, not
// guessed here.
//
// LANDED IN THIS CHUNK (mirror cycle 31 — the material
// pass, Android trunk 1840ac32, session 246): the
// bound-projector selection (`selectBoundProjector` — first
// resident textured spot in selection order) and the
// per-frame material bind (`ProjectorMaterialBinding` — the
// `Materials.reproject` analogue, the 18 `postLighting`
// parameters the Filament view pushes into its lit and
// lit-masked instances). The term itself lives in the shared
// compiled `.filamat` set (the iOS renderer uses the same set
// as Android; the `.mat` source lives in the Android repo —
// see docs/SPOT-PROJECTOR-MATERIAL-IOS.md). The Filament
// spot entity for the bound projector is suppressed in
// `FilamentLightSync.sync` / `SessionBridge.syncFilamentLights`
// (keeping the entity AND adding the term would double-count;
// suppressing without the term would make textured spots
// dark) and the bound projector is excluded from the spot
// shadow slots (no shadow map exists for it, so `uProjShadow`
// is always 1.0 — `spotLightF:319` multiplies the diffuse by
// shadow, `:330` leaves the ambiance unshadowed).
//
// STILL OPEN: texture V orientation unconfirmed on screen;
// on-screen look unverified (no device); live OpenSim proof
// unattempted; no specular lobe in the term (the viewer's
// `pbrPunctual` lobe has no forward analogue here yet);
// single projector only (other textured spots keep plain-cone
// entities).
//
// Test vectors: docs/SPOT-PROJECTOR-IOS.md §Test vectors
// (T1–T19, mirrored from the trunk's `SpotProjectorTest`
// 19/19).

import Foundation

/// A resolved spot-light projector (design §6, E-3 projection
/// texture / focus / ambiance) — the Swift mirror of the
/// trunk's `SpotProjector`. Positions and directions are [x, y,
/// z] triples in world space (Z up), matching the shell's
/// `FilamentLightSpec` convention.
struct SpotProjector: Equatable {
    let localId: Int64
    let texture: UUID
    /// Projector apex — the viewer's `setupSpotLight` origin.
    let origin: [Double]
    /// Unit beam direction (the rotated prim −Z, = the spec's
    /// direction).
    let axis: [Double]
    /// Unit right (the rotated prim +X).
    let right: [Double]
    /// Unit up (the rotated prim +Y).
    let up: [Double]
    /// tan(fov/2) after the Filament cone-range clamp.
    let tanHalfFov: Double
    /// scale.x / scale.y of the prim.
    let aspect: Double
    /// Distance origin → projector plane (= `dist` in
    /// `setupSpotLight`).
    let near: Double
    let far: Double
    /// far − near, clamped ≥ 1e-3.
    let range: Double
    let focus: Double
    let ambiance: Double
    /// log2(texture width); 0 when the width is ≤ 1.
    let projLod: Double
    /// Linear colour × alpha (the viewer's
    /// `getLightLinearColor`).
    let colorR: Double
    let colorG: Double
    let colorB: Double
    /// Distance-attenuation falloff for
    /// `calcLegacyDistanceAttenuation` (stored × 0.5).
    let falloff: Double
    /// Influence size = radius × 1.5.
    let size: Double
    /// Light position (the prim position = the viewer's light
    /// center).
    let center: [Double]
}

/// Projected texture coordinates; `clipped` when the viewer
/// would discard the fragment.
struct ProjectedTc: Equatable {
    let u: Double
    let v: Double
    let clipped: Bool
}

/// Half-angle cap just below π/2 so the float `tan(π/2)`
/// sign-flip cannot make `dist` negative.
private let halfFovMaxRad: Double = spotConeMaxRad - 1e-3

/// Scale components coerced to ≥ 1e-6 (aspect guard; a zero
/// scale is degenerate in the viewer).
private func coercedScale(_ scale: [Double]) -> [Double] {
    [max(scale[0], 1e-6), max(scale[1], 1e-6), max(scale[2], 1e-6)]
}

/// fov/2 coerced into the Filament cone range (same clamp as
/// `spotConeAngles`).
private func clampedHalfFov(_ fov: Double) -> Double {
    max(spotConeMinRad, min(fov / 2, halfFovMaxRad))
}

/// Rotate a `[Double]` triple by a `CameraQuat` — the
/// `CameraQuat.rotate` formula (u × v × 2, verbatim) in Double,
/// so the resolver stays in one precision end to end. The
/// trunk's `Quat.rotate` is the same formula in Float.
private func rotateVector(_ v: [Double], by q: CameraQuat) -> [Double] {
    let ux = Double(q.x), uy = Double(q.y), uz = Double(q.z), w = Double(q.w)
    // t = (u × v) * 2
    let tx = (uy * v[2] - uz * v[1]) * 2
    let ty = (uz * v[0] - ux * v[2]) * 2
    let tz = (ux * v[1] - uy * v[0]) * 2
    // v + t*w + u × t
    return [
        v[0] + tx * w + (uy * tz - uz * ty),
        v[1] + ty * w + (uz * tx - ux * tz),
        v[2] + tz * w + (ux * ty - uy * tx),
    ]
}

private func normalized(_ v: [Double]) -> [Double] {
    let l = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
    guard l > 1e-12 else { return [0, 0, 1] }
    return [v[0] / l, v[1] / l, v[2] / l]
}

/// Projector apex for a spot: the viewer's `setupSpotLight`
/// origin. `at_axis` = (0,0,−scaleZ/2) rotated by the prim
/// rotation; `np` = position + `at_axis`; `dist` =
/// (scaleY/2)/tan(fov/2); `origin` = `np` − `at_axis`·`dist`.
func projectorOrigin(position: [Double], rotation: CameraQuat, scale: [Double], fov: Double) -> [Double] {
    let s = coercedScale(scale)
    let at = rotateVector([0, 0, -s[2] * 0.5], by: rotation)
    let np = [position[0] + at[0], position[1] + at[1], position[2] + at[2]]
    let axis = normalized(at)
    let dist = (s[1] * 0.5) / tan(clampedHalfFov(fov))
    return [np[0] - axis[0] * dist, np[1] - axis[1] * dist, np[2] - axis[2] * dist]
}

/// Projector range: `far − near` where `near = dist` and
/// `far = radius×1.5 + dist − scaleZ`, so `dist` cancels and
/// the range is `radius×1.5 − scaleZ`, clamped to ≥ 1e-3
/// (far ≤ near is degenerate in the viewer).
func projectorRange(radius: Double, scaleZ: Double) -> Double {
    max(radius * 1.5 - max(scaleZ, 1e-6), 1e-3)
}

/// Project a world position into the projector's texture
/// space, mirroring `clipProjectedLightVars`: clipped when the
/// center-based distance is ≥ `size` or the point lies before
/// the near plane (`depth < near` — the viewer's
/// `projected_point.z < 0`). There is deliberately NO far
/// clip: the viewer never tests `z > 1`; the size clip bounds
/// the region instead. The cone test (`u`/`v` ∈ (0,1)) is
/// separate — see `insideCone`.
func projectToTc(projector: SpotProjector, worldPos: [Double]) -> ProjectedTc {
    let dx = worldPos[0] - projector.center[0]
    let dy = worldPos[1] - projector.center[1]
    let dz = worldPos[2] - projector.center[2]
    let centerDist = sqrt(dx * dx + dy * dy + dz * dz)
    if centerDist >= projector.size { return ProjectedTc(u: 0.5, v: 0.5, clipped: true) }
    let rx = worldPos[0] - projector.origin[0]
    let ry = worldPos[1] - projector.origin[1]
    let rz = worldPos[2] - projector.origin[2]
    let z = rx * projector.axis[0] + ry * projector.axis[1] + rz * projector.axis[2]
    if z < projector.near { return ProjectedTc(u: 0.5, v: 0.5, clipped: true) }
    let x = rx * projector.right[0] + ry * projector.right[1] + rz * projector.right[2]
    let y = rx * projector.up[0] + ry * projector.up[1] + rz * projector.up[2]
    let u = 0.5 + 0.5 * (x / (z * projector.tanHalfFov * projector.aspect))
    let v = 0.5 + 0.5 * (y / (z * projector.tanHalfFov))
    return ProjectedTc(u: u, v: v, clipped: false)
}

/// The shader cone test (`spotLightF.glsl:295-297`):
/// `proj_tc.x/y ∈ (0,1)`, strict, plus not clipped.
func insideCone(_ tc: ProjectedTc) -> Bool {
    !tc.clipped && tc.u > 0 && tc.u < 1 && tc.v > 0 && tc.v < 1
}

/// Focus ramp (`getProjectedLightDiffuseColor`,
/// `deferredUtil.glsl:454-467`): lod 0 while `lightDistance
/// ≤ focus`, ramping linearly to `projLod` at `focus + range`.
/// `lightDistance` is the `l_dist` from
/// `clipProjectedLightVars`. A non-positive range is degenerate
/// (the viewer divides by it); the limit is 1 when past focus,
/// 0 when not.
func focusLodFor(lightDistance: Double, focus: Double, range: Double, projLod: Double) -> Double {
    let diff: Double
    if range <= 0 {
        diff = lightDistance > focus ? 1 : 0
    } else {
        diff = max(0, min((lightDistance - focus) / range, 1))
    }
    return diff * projLod
}

/// Diffuse edge fade (`getTexture2DLodDiffuse`,
/// `deferredUtil.glsl:384-413`): `ret *= clamp(d/edge, 0, 1)`
/// with `dist = 0.5 − |tc−0.5|`, `det =
/// min(lod/(projLod·0.5), 1)`, `d = min(dist.x, dist.y)`,
/// `edge = 0.25·det`. lod 0 is the sharpest — no fade — so an
/// edge of 0 returns 1.0 (the viewer's d/0 limit for d > 0);
/// projLod ≤ 0 likewise.
func diffuseEdgeFade(u: Double, v: Double, lod: Double, projLod: Double) -> Double {
    if projLod <= 0 { return 1 }
    let det = min(lod / (projLod * 0.5), 1)
    let edge = 0.25 * det
    if edge <= 0 { return 1 }
    let dx = 0.5 - abs(u - 0.5)
    let dy = 0.5 - abs(v - 0.5)
    let d = min(dx, dy)
    return max(0, min(d / edge, 1))
}

/// Ambient radial falloff (`getTexture2DLodAmbient`,
/// `deferredUtil.glsl:355-380`): `ret *=
/// min(clamp((0.25−d)/0.25, 0, 1), 1)` where `d =
/// dot(tc−0.5, tc−0.5)`.
func ambientRadialFalloff(u: Double, v: Double) -> Double {
    let dx = u - 0.5
    let dy = v - 0.5
    let d = dx * dx + dy * dy
    return max(0, min((0.25 - d) / 0.25, 1))
}

/// `PROJECTOR_LOD` = log2(texture width); 0 for widths ≤ 1
/// (no texture yet).
func projectorLod(textureWidth: Int) -> Double {
    if textureWidth <= 1 { return 0 }
    return log2(Double(textureWidth))
}

/// Resolve a `FilamentLightSpec` + its `LightImageParams`
/// into a projector. Nil when the light is not a spot,
/// carries no projection texture, or the texture has not been
/// fetched yet (`textureWidth == nil` — `projLod` needs the
/// fetched width, and the material pass can only bind a
/// resident texture anyway). `scale` is the prim scale (the
/// viewer's `setupSpotLight` reading); the shell registry
/// carries no scale, so the caller supplies it — see the file
/// header (O-SP-1).
func resolveSpotProjector(
    spec: FilamentLightSpec,
    image: LightImageParams,
    rotation: CameraQuat,
    scale: [Double],
    textureWidth: Int?
) -> SpotProjector? {
    guard spec.isSpot else { return nil }
    guard let texture = spec.projectionTexture else { return nil }
    guard let width = textureWidth else { return nil }
    let s = coercedScale(scale)
    let right = normalized(rotateVector([1, 0, 0], by: rotation))
    let up = normalized(rotateVector([0, 1, 0], by: rotation))
    let axis = normalized(rotateVector([0, 0, -1], by: rotation))
    let tanHalf = tan(clampedHalfFov(image.fov))
    let dist = (s[1] * 0.5) / tanHalf
    let origin = projectorOrigin(position: spec.position, rotation: rotation, scale: scale, fov: image.fov)
    let size = spec.radius * 1.5
    let near = dist
    let far = size + dist - s[2]
    return SpotProjector(
        localId: spec.localId,
        texture: texture,
        origin: origin,
        axis: axis,
        right: right,
        up: up,
        tanHalfFov: tanHalf,
        aspect: s[0] / s[1],
        near: near,
        far: far,
        range: max(far - near, 1e-3),
        focus: image.focus,
        ambiance: image.ambiance,
        projLod: projectorLod(textureWidth: width),
        colorR: spec.colorR * spec.colorA,
        colorG: spec.colorG * spec.colorA,
        colorB: spec.colorB * spec.colorA,
        falloff: spec.lightFalloff,
        size: size,
        center: spec.position
    )
}

/// One textured spot as a projector candidate, in selection
/// (closest-first) order — the trunk's `ProjectorCandidate`
/// (`SpotProjector.kt`, session 246; mirror cycle 31).
struct ProjectorCandidate {
    let spec: FilamentLightSpec
    let image: LightImageParams
    let rotation: CameraQuat
    /// Prim scale (the viewer's `setupSpotLight` reading) —
    /// the Filament view supplies the scene object's scale
    /// (O-SP-1); a candidate with no scale is never built.
    let scale: [Double]
}

/// The bound projector for the material-side `postLighting`
/// term (design §6, E-3 material pass; mirror cycle 31): the
/// FIRST candidate in selection order whose projection
/// texture is resident — `textureWidth` returns its fetched
/// width, or nil while downloading / decoding / failed. A
/// forward material carries one projector, so only the
/// nearest textured spot gets the texture-modulated term; the
/// others keep their Filament spot entities (plain cone — a
/// documented deviation, better than dark). Nil when no
/// textured spot is resident yet. The trunk's
/// `selectBoundProjector` (`SpotProjector.kt`, session 246),
/// verbatim in Double — the texture check alone skips point
/// lights and textureless spots, because `resolveFilamentLights`
/// sets `projectionTexture` only for spots.
func selectBoundProjector(
    candidates: [ProjectorCandidate],
    textureWidth: (UUID) -> Int?
) -> SpotProjector? {
    for c in candidates {
        guard let texture = c.spec.projectionTexture else { continue }
        guard let width = textureWidth(texture) else { continue }
        return resolveSpotProjector(
            spec: c.spec, image: c.image, rotation: c.rotation,
            scale: c.scale, textureWidth: width
        )
    }
    return nil
}

/// One material parameter the Filament view pushes into a
/// lit material instance — the `Materials.reproject`
/// `setParameter` call, as data. The view owns the real
/// instances; the binding owns the values, so the bind is
/// testable without Filament.
enum ProjectorUniform: Equatable {
    case float(name: String, value: Double)
    case float3(name: String, value: [Double])
    case texture(name: String, id: UUID)
}

/// The per-frame material bind for the bound projector
/// (design §6, E-3 material pass; mirror cycle 31) — the
/// Swift analogue of the trunk's `Materials.reproject`
/// (`Materials.kt`, session 246): the parameter values the
/// Filament view pushes into every cached lit and lit-masked
/// material instance, for the `postLighting` term in
/// `prim_lit.mat` / `prim_lit_mask.mat`. The iOS renderer
/// uses the same compiled `.filamat` set as Android (README
/// "Stack"), so the term itself is the shared material
/// source — this struct is the shell-side bind, not a second
/// shader. `useProjector` 0 (the default) adds nothing; a
/// new material instance starts unbound until the next
/// frame's bind. The view pushes the binding every frame —
/// `.unbound` when no textured spot is resident, which
/// clears the term. Only the bound projector's light is
/// suppressed in `FilamentLightSync`; every other textured
/// spot keeps its Filament entity. `shadow` is always 1.0 in
/// this chunk: the bound projector is excluded from the spot
/// shadow slots, so no shadow map exists for it yet.
struct ProjectorMaterialBinding: Equatable {
    /// The resolved bound projector, or nil when unbound.
    let projector: SpotProjector?
    /// The bound projector's projection texture, or nil.
    let texture: UUID?
    /// Shadow factor for the diffuse term only
    /// (`spotLightF:319` multiplies the diffuse by shadow;
    /// `:330` leaves the ambiance unshadowed). Always 1.0 in
    /// this chunk — the bound projector is excluded from the
    /// spot shadow slots.
    let shadow: Double

    init(projector: SpotProjector?, texture: UUID?, shadow: Double = 1.0) {
        self.projector = projector
        self.texture = texture
        self.shadow = shadow
    }

    /// No projector bound — the term adds nothing.
    static let unbound = ProjectorMaterialBinding(projector: nil, texture: nil)

    /// The use flag the view pushes first (1 when bound, 0
    /// when not — the `uUseProjector > 0.5` gate).
    var useProjector: Double { projector != nil && texture != nil ? 1 : 0 }

    /// The material parameters in the order the view pushes
    /// them — the `Materials.reproject` assignment list (18
    /// when bound, matching the 18 declarations the
    /// `SpotProjectorMaterialTest` pins in both materials;
    /// the use flag alone when unbound). The view applies
    /// them to every cached lit and lit-masked instance each
    /// frame, with the texture bound through the view's
    /// sampler — instances created after this bind start
    /// unbound (the material default) until the next frame's
    /// call, at most one frame of lag.
    var uniforms: [ProjectorUniform] {
        var out: [ProjectorUniform] = [.float(name: "uUseProjector", value: useProjector)]
        guard let p = projector, let t = texture else { return out }
        out.append(.float3(name: "uProjOrigin", value: p.origin))
        out.append(.float3(name: "uProjAxis", value: p.axis))
        out.append(.float3(name: "uProjRight", value: p.right))
        out.append(.float3(name: "uProjUp", value: p.up))
        out.append(.float(name: "uProjTanHalfFov", value: p.tanHalfFov))
        out.append(.float(name: "uProjAspect", value: p.aspect))
        out.append(.float(name: "uProjNear", value: p.near))
        out.append(.float(name: "uProjRange", value: p.range))
        out.append(.float(name: "uProjFocus", value: p.focus))
        out.append(.float(name: "uProjAmbiance", value: p.ambiance))
        out.append(.float(name: "uProjLod", value: p.projLod))
        out.append(.float3(name: "uProjColor", value: [p.colorR, p.colorG, p.colorB]))
        out.append(.float(name: "uProjFalloff", value: p.falloff))
        out.append(.float(name: "uProjSize", value: p.size))
        out.append(.float3(name: "uProjCenter", value: p.center))
        out.append(.float(name: "uProjShadow", value: shadow))
        out.append(.texture(name: "uProjMap", id: t))
        return out
    }
}
