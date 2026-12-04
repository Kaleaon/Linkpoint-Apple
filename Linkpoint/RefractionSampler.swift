// Killer Frost water prims — refraction-map sampler spec
// (mirror cycle 136; Linkpoint-Android remote main
// a3349b9aded73d654e3cf62e0141fc949ce42918, tree
// 56f41e6a6477affc414fd008a5badc161db93e79, parent
// 8b9d7f38f0b1cb77c759a174587661fd094a0853, committed
// 2026-12-04T16:11:19Z = 10:11:19 CST; "perf: optimize memory
// management and texture sampling".)
//
// The trunk's `clampLinearSampler` (Materials.kt, blob
// 952fe7466b10fe180c36f4031035b9c888b9c397, 35,605 bytes):
// `TextureSampler(MinFilter.LINEAR, MagFilter.LINEAR,
// WrapMode.CLAMP_TO_EDGE)` — LINEAR minification because the
// refraction target is a SINGLE-LEVEL offscreen texture with
// no mipmap chain, LINEAR magnification, and CLAMP_TO_EDGE so
// refracted UVs near the viewport edges never wrap to the
// opposite side of the screen. The trunk binds it to
// `uRefractionMap` in exactly two places (EnvironmentRenderer.kt,
// blob 31694da3, 49,358 bytes; WaterPrimRenderer.kt, blob
// f6d22694, 33,306 bytes) and its WaterRefractionMaterialTest
// (blob a42a3510, 14,044 bytes) pins that NEITHER bind ever
// uses the repeating mipmap sampler (`materials.sampler`,
// REPEAT + LINEAR_MIPMAP_LINEAR) for that uniform again.
//
// iOS PARAMETERS: no Filament `TextureSampler` type exists on
// iOS yet (no Filament world view; first Xcode build pending),
// so this file is the pure-Swift spec the Filament-on-Metal
// view translates into a `TextureSampler` when it lands — the
// same scaffold pattern as `RefractionPassEngine`, whose
// closures own the Filament calls. The two iOS bind sites are
// `WaterPrimRenderer.bindRefractionMap` (prim water, via
// `resolveRefractionMapBind`) and
// `SessionBridge.syncRegionWaterRefractionMap` (region water,
// applied state the renderer reads when it lands); BOTH must
// bind `uRefractionMap` with this sampler and NEVER with a
// repeating mipmap sampler. The bind itself stays
// identity-gated (WaterRefractionBind.swift, cycle 118) — the
// sampler is a property of the uniform, not of the texture
// identity, so it does not change the rebind rule.
//
// The trunk's surface-change order (WorldRenderer.kt, blob
// 936cd3ee, 149,080 bytes, `surfaceChanged`, a3349b9a) is part
// of the same fix and is pinned here as the ordered step list
// the world view must follow when the viewport changes:
// unbind (null) BEFORE resizing, so no water material instance
// retains a reference to a texture destroyed inside
// `RefractionPass.resize()`; resize the mono pass, then both
// eye passes; then IMMEDIATELY rebind the new mono target
// instead of waiting up to ~1 s for the next throttled
// `syncEnvironment()`. On iOS there is no live surface-change
// caller yet (no Filament view) — `StereoRefractionPasses.resize`
// is the seam the view calls — so the order is a rule for that
// caller, not code that runs today. No Xcode compile — Apple
// proof pending.

import Foundation

/// The sampler for the screen-space refraction map
/// (`uRefractionMap`) — the trunk's `clampLinearSampler`,
/// translated to the Filament-on-Metal seam.
enum RefractionMapSampler {

    /// Minification filter: LINEAR. The refraction target is a
    /// single-level offscreen texture with no mipmap chain, so
    /// there is nothing to mipmap-filter — LINEAR_MIPMAP_LINEAR
    /// would sample a level that does not exist.
    enum MinFilter {
        case linear
    }

    /// Magnification filter: LINEAR.
    enum MagFilter {
        case linear
    }

    /// Wrap mode: CLAMP_TO_EDGE. Refracted UVs near the viewport
    /// edges must clamp to the edge texel, never wrap to the
    /// opposite side of the screen (the bug the trunk's fix
    /// closes).
    enum WrapMode {
        case clampToEdge
    }

    /// The uniform this sampler belongs to.
    static let uniformName = "uRefractionMap"

    /// The trunk's sampler, verbatim: LINEAR min, LINEAR mag,
    /// CLAMP_TO_EDGE wrap.
    static let minFilter = MinFilter.linear
    static let magFilter = MagFilter.linear
    static let wrapMode = WrapMode.clampToEdge

    /// False: the refraction target carries no mipmap chain (one
    /// RGBA8 level, half-res). A mipmapped sampler must never be
    /// bound to this uniform.
    static let mipmapped = false

    /// The repeating mipmap sampler the trunk replaced — kept
    /// here only so the prohibition is greppable: `uRefractionMap`
    /// must NEVER be bound with REPEAT wrap or a mipmap min
    /// filter (the trunk's `materials.sampler`).
    static let forbiddenWrapDescription = "REPEAT"
    static let forbiddenMinFilterDescription = "LINEAR_MIPMAP_LINEAR"
}

/// One step of the surface-change refraction rebind (trunk
/// `WorldRenderer.surfaceChanged`, a3349b9a). The world view
/// performs these in order when the viewport changes.
enum RefractionSurfaceChangeStep {
    /// Unbind first: `bindWaterRefractionMap(null)` — no water
    /// material instance may retain a reference to a texture
    /// the resize is about to destroy.
    case unbind
    /// Resize the mono refraction pass.
    case resizeMono
    /// Resize the left-eye pass (half its eye viewport).
    case resizeLeftEye
    /// Resize the right-eye pass (the remaining eye viewport).
    case resizeRightEye
    /// Rebind at once: `bindWaterRefractionMap` with the new
    /// mono target — never wait for the next throttled
    /// environment sync.
    case rebind

    /// The trunk's order, verbatim. Any other order risks a
    /// use-after-destroy (rebind before resize) or a stale
    /// frame (resize before unbind).
    static let orderedSteps: [RefractionSurfaceChangeStep] = [
        .unbind, .resizeMono, .resizeLeftEye, .resizeRightEye, .rebind,
    ]
}
