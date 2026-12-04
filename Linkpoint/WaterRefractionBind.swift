// Killer Frost water prims — refraction texture bind
// (mirror cycle 118; Android 11b5e5d2, core
// WaterPrimRefraction.kt, blob
// 5504fd3a67cef1f1baef247f4b0d7338e4a22945, 4,810 bytes;
// WaterPrimRender.kt, blob
// 3e8e7061f2303b2f39911b170f6416def632b66a, 26,281 bytes;
// app WaterPrimRenderer.kt, blob
// 3148b86faec56037a0efbdb7b14457a50c7c1796, 33,284 bytes;
// EnvironmentRenderer.kt, blob
// b150854e50d22cba0b98cca490eb989389855aab, 49,325 bytes;
// materials/water.mat, blob
// 5570e66d15dcb4172d45c4f6cce0a9a1822470fd, 27,281 bytes;
// WaterRefractionMaterialTest.kt, blob
// df3321043d27537bf13cc05bc3db7a37d4edc9cc, 10,823 bytes,
// 11/11 on Android).
//
// Which refraction-pass texture a water material instance
// samples (design §6, water; Killer Frost water prims,
// Phase 5 track, step (c)+(d)).
//
// The viewer binds one refraction texture per water
// surface: the RefractionPass colour texture (the scene
// behind the water, water entities excluded), rendered
// by the second View into the half-res offscreen target
// (see RefractionPass). The texture is rebuilt as a fresh
// object when the pass retargets, so texture IDENTITY is
// the rebind trigger — the same object passed every sync
// in between costs nothing, and the water uses the
// previous sync's texture for one sync after a rebuild
// (the same scene either way, no pop). A null bind
// restores the white placeholder and flips
// `uUseRefraction` back to 0, so the analytic fog tint
// resumes as the refracted colour.
//
// The resolver is generic over the texture type so the
// pure model stays Filament-free: the app passes Filament
// Texture objects, tests pass stand-in objects. The
// caller owns the applied state — it stores the texture
// it last passed in, and applies the result only when
// `changed` is true. This is the same shape as the
// reflections-cubemap resolver (`EnvironmentMapBind`,
// cycle 91) — the trunk's two binds are the same policy
// on different uniforms — so the two resolvers read
// alike on purpose; only the uniform names differ.
//
// iOS notes:
// - Swift has no `===` on an unconstrained generic, so
//   the resolver constrains `Texture: AnyObject` — the
//   trunk's Kotlin `===` reference identity, verbatim. A
//   value-type handle (a UUID, as the normal-map gate
//   uses) would compare equal-by-value and is NOT a
//   substitute here: two different pass retargets must
//   rebind even if some id happened to match, and the
//   same object must never rebind.
// - No Filament Texture type exists on iOS yet (no
//   Filament world view; first Xcode build pending), so
//   the renderer and the bridge carry the handle as
//   opaque `AnyObject` — the Filament-on-Metal view
//   supplies the real refraction texture when it lands,
//   and the texture itself is never sampled from this
//   file. The per-instance flag rides in
//   `WaterPrimDrawUniforms.useRefraction`; the texture
//   handle rides on the renderer (`appliedRefractionMap`).
// - `WaterPrimRenderer.bindRefractionMap` is the consumer
//   (the trunk's `WaterPrimRenderer.bindRefractionMap`);
//   `SessionBridge.syncWaterPrimRefractionMap` is the feed
//   point (the trunk's `WorldRenderer.syncEnvironment` call
//   site, beside the region-water bind).
// - The region water has no iOS renderer yet (no
//   EnvironmentRenderer equivalent — D117.3, unchanged),
//   so the trunk's `EnvironmentRenderer.bindRefractionMap`
//   is mirrored as applied state on the bridge
//   (`SessionBridge.syncRegionWaterRefractionMap`) the
//   renderer reads when it lands — the same pattern as
//   the region-water cubemap bind (cycle 93).
//
// Unverified until a device/CI run proves it: no Filament
// entity for a water prim has ever rendered on screen. No
// Xcode compile — Apple proof pending.

import Foundation

/// Which refraction-pass texture a water material instance
/// samples (the trunk's `:core` refraction bind, as the
/// `WaterPrimRenderer.bindRefractionMap` /
/// `EnvironmentRenderer.bindRefractionMap` pair).
struct RefractionMapBind<Texture> {
    /// The instance's parameters must move this sync; false
    /// writes nothing.
    var changed: Bool
    /// Texture to bind to `uRefractionMap` when `changed` is
    /// true; nil restores the white placeholder (the unbind).
    /// Meaningless when `changed` is false.
    var texture: Texture?
    /// Set `uUseRefraction` 1 when `changed` is true; false
    /// keeps the analytic path. Meaningless when `changed` is
    /// false.
    var useRefraction: Bool
}

/// Decide the refraction-texture bind for one water material
/// instance from the incoming texture and the one currently
/// applied to it (the trunk's identity-gated bind).
///
/// - same identity (including null-to-null) → no change: the
///   instance already shows the right thing, and the flag is
///   never re-set;
/// - a real texture → bind it and set `uUseRefraction` 1;
/// - null after a real texture → restore the placeholder and
///   set the flag 0 (the analytic path resumes).
///
/// A fresh instance resolves against "nothing applied"
/// (`applied = nil`): with a texture already bound it takes
/// the texture at once, with none it stays on its
/// white-placeholder defaults — so a prim that appears after
/// the pass produced its first texture never shows the
/// analytic path until a (possibly never-coming) rebind.
func resolveRefractionMapBind<Texture: AnyObject>(
    texture: Texture?,
    applied: Texture?
) -> RefractionMapBind<Texture> {
    if texture === applied { return RefractionMapBind(changed: false, texture: nil, useRefraction: false) }
    if let texture {
        return RefractionMapBind(changed: true, texture: texture, useRefraction: true)
    }
    return RefractionMapBind(changed: true, texture: nil, useRefraction: false)
}
