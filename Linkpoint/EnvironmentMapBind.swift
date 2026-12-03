// Killer Frost water prims — reflections cubemap bind
// (mirror cycle 91; Android 0985e441, core
// EnvironmentMapBind.kt, blob 37b1c087c1cddc4bf6a5258b45e272c0cf4bf048,
// +59 lines; test goldens: EnvironmentMapBindTest.kt,
// blob 1aa113eeb4faf410d5fbe8cfe03caa5469e0a081, +66 lines,
// 7/7 on Android).
//
// Which reflections-cubemap texture a water material instance
// samples (design §6, W-3 — the class2 single-`environmentMap`
// form; Killer Frost water prims, Phase 5 track, step (c)+(d)).
//
// The viewer binds one environment map per water surface;
// Linkpoint's reflections cubemap is rebuilt as a fresh texture
// object when the SH fingerprint moves, so texture IDENTITY is
// the rebind trigger — the same object passed every sync in
// between costs nothing, and the water uses the previous sync's
// cubemap for one sync after a rebuild (the same sky either
// way, no pop). A null bind restores the white placeholder and
// flips `uUseEnvironmentMap` back to 0, so the analytic
// atmosphereColor path resumes.
//
// The resolver is generic over the texture type so the pure
// model stays Filament-free: the app passes Filament Texture
// objects, tests pass stand-in objects. The caller owns the
// applied state — it stores the texture it last passed in, and
// applies the result only when `changed` is true.
//
// iOS notes:
// - Swift has no `===` on an unconstrained generic, so the
//   resolver constrains `Texture: AnyObject` — the trunk's
//   Kotlin `===` reference identity, verbatim. A value-type
//   handle (a UUID, as the normal-map gate uses) would compare
//   equal-by-value and is NOT a substitute here: two different
//   cubemap rebuilds must rebind even if some id happened to
//   match, and the same object must never rebind.
// - No Filament Texture type exists on iOS yet (no Filament
//   world view; first Xcode build pending), so the renderer
//   and the bridge carry the handle as opaque `AnyObject` —
//   the Filament-on-Metal view supplies the real reflections
//   texture when it lands, and the texture itself is never
//   sampled from this file. The per-instance flag rides in
//   `WaterPrimDrawUniforms.useEnvironmentMap`; the texture
//   handle rides on the renderer (`appliedEnvironmentMap`).
// - `WaterPrimRenderer.bindEnvironmentMap` is the consumer
//   (the trunk's `WaterPrimRenderer.bindEnvironmentMap`);
//   `SessionBridge.syncWaterPrimEnvironmentMap` is the feed
//   point (the trunk's `WorldRenderer.syncEnvironment` call
//   site, beside the region-water bind).
//
// Unverified until a device/CI run proves it: no Filament
// entity for a water prim has ever rendered on screen. No
// Xcode compile — Apple proof pending.

import Foundation

/// Which reflections-cubemap texture a water material instance
/// samples (the trunk's `:core` `EnvironmentMapBind<T>`).
struct EnvironmentMapBind<Texture> {
    /// The instance's parameters must move this sync; false
    /// writes nothing.
    var changed: Bool
    /// Texture to bind to `uEnvironmentMap` when `changed` is
    /// true; nil restores the white placeholder (the unbind).
    /// Meaningless when `changed` is false.
    var texture: Texture?
    /// Set `uUseEnvironmentMap` 1 when `changed` is true; false
    /// keeps the analytic path. Meaningless when `changed` is
    /// false.
    var useEnvironmentMap: Bool
}

/// Decide the reflections-cubemap bind for one water material
/// instance from the incoming texture and the one currently
/// applied to it (the trunk's `:core`
/// `resolveEnvironmentMapBind`).
///
/// - same identity (including null-to-null) → no change: the
///   instance already shows the right thing, and the flag is
///   never re-set;
/// - a real texture → bind it and set `uUseEnvironmentMap` 1;
/// - null after a real texture → restore the placeholder and
///   set the flag 0 (the analytic path resumes).
///
/// A fresh instance resolves against "nothing applied"
/// (`applied = nil`): with a cubemap already bound it takes
/// the cubemap at once, with none it stays on its
/// white-placeholder defaults — so a prim that appears after
/// the cubemap lands never shows the analytic path until a
/// (possibly never-coming) rebind.
func resolveEnvironmentMapBind<Texture: AnyObject>(
    texture: Texture?,
    applied: Texture?
) -> EnvironmentMapBind<Texture> {
    if texture === applied { return EnvironmentMapBind(changed: false, texture: nil, useEnvironmentMap: false) }
    if let texture {
        return EnvironmentMapBind(changed: true, texture: texture, useEnvironmentMap: true)
    }
    return EnvironmentMapBind(changed: true, texture: nil, useEnvironmentMap: false)
}
