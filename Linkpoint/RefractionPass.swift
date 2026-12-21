// Killer Frost water prims — render-target pass scaffold (mirror cycle 117;
// Linkpoint-Android remote main
// 9ec76b8764c92d125aded992f11fd2628753b171, tree
// a36a4d0c2065b53e39a35979d047789099987372, parent
// 738b1860b69ba1c8903ce0e9b801bb9ae8277caf, committed
// 2026-12-03T22:59:31Z = 16:59:31 CST; trunk
// RefractionPass.kt, blob
// 09b1d31182f80ee555aa94c0afbb211d5b59e00a, 5,052 bytes;
// WorldRenderer.kt (pass hooks), blob
// 80a621817c6b9dc7c9f127b1b93fbab3a49f2d29, 143,756 bytes,
// +20 (pass field, main-View layer opt-in, resize hook,
// doFrame render-before-main, destroy);
// EnvironmentRenderer.kt (region water layer move), blob
// befb9893a8ad99d34112a6cffb8a0c8d3e353302, 46,069 bytes,
// +6/−1; WaterPrimRenderer.kt (walls + surfaces layer
// move), blob 16cc73270f4c7f3db2c61a2a05208b74c4414e5b,
// 29,622 bytes, +11/−2.)
//
// The refraction screen-sample pass (studio-plan water
// prims, Phase 5 track, step (c)+(d)): a second Filament
// View rendering the same Scene from the same Camera into
// an offscreen colour target, with the water layer
// deselected — so the target holds the scene behind the
// water, which water.mat will sample with the resolved
// R/D/P offset (see WaterPrimRefraction). In pure Swift —
// no Filament, no UIKit — so the pass shape (target size,
// layer selection, lifecycle) is pinned by the
// transliterated test vectors (vectors.py, R34) and the
// Filament-on-Metal view has a pinned pass to implement.
//
// The trunk's pass rule (RefractionPass.kt, pinned
// verbatim where the trunk states it):
// - the second View shares the main Scene and Camera, and
//   deselects the water layer bit (setLayerEnabled(1,
//   false)) — water entities live on the water layer only,
//   so deselecting that bit excludes them while layer 0
//   still renders. The default visible set is layer 0
//   only, so this is also the explicit form of the
//   default — it survives any later main-View layer
//   changes.
// - the target is half the viewport size (same aspect, so
//   the main Camera's projection stays valid) with its own
//   depth texture — the pass renders a full 3D scene, so
//   it needs depth testing, not just a colour attachment.
//   Colour: RGBA8, 1 level, SAMPLER_2D, usage
//   COLOR_ATTACHMENT | SAMPLEABLE. Depth: DEPTH24, 1
//   level, SAMPLER_2D, usage DEPTH_ATTACHMENT. The
//   RenderTarget binds COLOR0 + DEPTH; the View's
//   viewport is (0, 0, w, h).
// - resize is a no-op when the size is unchanged and a
//   target already exists; safe to call before the first
//   frame (the pass simply renders nothing until then).
// - render runs between beginFrame and endFrame and is a
//   no-op before the first resize. The caller owns the
//   camera pose — the pass shares the main Camera, so it
//   renders whatever the main view is about to render.
// - the world renderer creates the pass with
//   (engine, scene, camera), resizes it on surface change,
//   renders it in the frame loop BEFORE the main view,
//   and destroys it on teardown. The main View must opt
//   INTO the water layer (`WaterRenderLayers.mainViewLayers`,
//   setLayerEnabled(1, true)) or the water vanishes from
//   the main render — a View shows only layer 0 by default.
// - mono path only for the pass itself: the
//   stereoscopic preview gets its own passes in
//   `StereoRefractionPasses` (mirror cycle 119 — one
//   RefractionPass per eye, same scene and camera,
//   resized to the eye viewports, bound per eye before
//   each eye's main render); the 360° cubemap capture
//   still has no pass and samples the mono texture.
//
// Scope, proven against the trunk blobs, not assumed: the
// texture is NOT consumed by any shader yet — this chunk
// is the scaffold only (layer assignment + View + target
// + frame-loop hook). Shader consumption is the next
// chunk. There is no screen-sample readback anywhere in
// the trunk commit (no `readPixel` / `readPixels` string
// in any of the six blobs), and RenderTarget appears only
// in RefractionPass.kt. R/D/P still change no pixel until
// the consumption chunk lands. No Filament Engine /
// Scene / Camera / View / Texture / RenderTarget type
// exists on iOS yet (no Filament world view; first Xcode
// build pending), so the engine calls travel through
// `RefractionPassEngine` — closures the Filament-on-Metal
// view fills in when it lands. The colour texture handle
// is opaque `AnyObject`; the pass never samples the
// texture itself. The iOS seam adds one rule the trunk
// cannot state (its builder throws instead of failing):
// a failed target build leaves the pass not-ready and
// does NOT record the size, so the next resize retries
// instead of no-op-ing forever (D117.4).
//
// Post-processing OFF on the refraction View (mirror cycle 132;
// Linkpoint-Android remote main 6d1e7a7f, parent e5839404,
// committed 2026-12-04T11:59:21Z = 05:59:21 CST; trunk
// RefractionPass.kt +15, blob ad9a4c7a…; WaterRefractionMaterialTest.kt
// +19/−4, blob 46c707e4…; materials/water.mat +7/−5, blob 61320cc5…):
// the trunk's one-line fix — `view.isPostProcessingEnabled = false`
// in RefractionPass.init — because the refraction View ran Filament
// defaults (post ON, ACES_LEGACY tone mapping) while the main View
// runs post OFF (LINEAR = no tone mapping when glow is on), so the
// sampled scene carried a single misplaced ACES_LEGACY grade (+ FXAA
// on the half-res target) the directly-visible scene never gets.
// iOS pins the same rule through
// `RefractionPassEngine.setPostProcessingEnabled`, called with false
// in init — so the mono pass and both stereo eye passes
// (`StereoRefractionPasses` builds one `RefractionPass` per eye,
// same engine) inherit it. LINEAR would be the wrong fix
// (FXAA/dithering/gamma-encoding keep running on the target).
// No Xcode compile — Apple proof pending.
//
// iOS parameters: the pass renders into the same single
// window the main View uses (one WindowGroup, one
// viewport); the half-res target costs a quarter of the
// full-res pixels, which is the trunk's mobile trade
// (half res, same aspect). The pass holds no background
// work — it renders inside the frame loop only, so the
// strict app-lifecycle / background limits do not touch
// it. No Metal API is named here: the engine closures
// own the Filament-on-Metal calls.
//
// Unverified until a device/CI run proves it: no
// Filament entity for a water prim has ever rendered on
// screen. No Xcode compile — Apple proof pending.

import Foundation

/// The engine calls a `RefractionPass` needs — the
/// Filament-on-Metal view fills these in when it lands.
/// The target built by `createTarget` must be a half-res
/// RGBA8 colour attachment (SAMPLEABLE, so water.mat can
/// sample it later) plus a DEPTH24 depth attachment, with
/// the pass View's viewport set to (0, 0, w, h); the view
/// created by `createView` must share the main Scene and
/// Camera.
struct RefractionPassEngine {
    /// Create the second View on the given Scene and
    /// Camera (opaque handles the view supplies). Nil on
    /// any failure.
    var createView: (AnyObject, AnyObject) -> AnyObject?
    /// Enable or disable one layer bit on a view (the
    /// trunk's `View.setLayerEnabled`).
    var setLayerEnabled: (AnyObject, Int, Bool) -> Void
    /// Enable or disable post-processing on a view (the
    /// trunk's `View.isPostProcessingEnabled`). The
    /// refraction View must run with it OFF — see
    /// `RefractionPass.init` (mirror cycle 132, Android
    /// 6d1e7a7f).
    var setPostProcessingEnabled: (AnyObject, Bool) -> Void
    /// Build the offscreen target at the given size for
    /// the given view and return its colour texture with
    /// it: (target, colourTexture). The engine binds the
    /// target to the view and sets the view's viewport to
    /// (0, 0, w, h). Nil on any failure.
    var createTarget: (AnyObject, Int, Int) -> (AnyObject, AnyObject)?
    /// Optional target builder returning the offscreen target along with both its
    /// colour texture and sampleable depth texture (`DEPTH_ATTACHMENT | SAMPLEABLE`).
    /// When provided, `RefractionPass` prefers this closure over `createTarget`.
    var createTargetWithDepth: ((AnyObject, Int, Int) -> (target: AnyObject, colourTexture: AnyObject, depthTexture: AnyObject)?)? = nil
    /// Render one view into its target, between
    /// beginFrame and endFrame (the trunk's
    /// `Renderer.render(view)`).
    var renderView: (AnyObject) -> Void
    /// Detach the pass's own target from its view
    /// (`view.renderTarget = nil`) BEFORE the target is
    /// destroyed (Android PR #549, cycle 557). Receives
    /// (view, target); the engine detaches only that
    /// pair. Nil in engines that predate the contract —
    /// the live engine supplies it; other constructors
    /// are a recorded catch-up, not a silent default.
    var detachRenderTarget: ((AnyObject, AnyObject) -> Void)?
    /// Destroy a target (colour + depth textures with
    /// it).
    var destroyTarget: (AnyObject) -> Void
    /// Destroy a view.
    var destroyView: (AnyObject) -> Void
}

/// The refraction screen-sample pass — the second View +
/// offscreen target the water shader will sample (the
/// trunk's `RefractionPass`, app/.../world). The pass
/// owns the View and the target lifecycle; the world view
/// owns the frame loop (resize on surface change, render
/// before the main view, destroy on teardown).
final class RefractionPass {
    /// Half the viewport, rounded down, never below 1
    /// (the trunk's `(viewport / 2).coerceAtLeast(1)` —
    /// integer division, same aspect, so the main
    /// Camera's projection stays valid).
    static func targetSize(viewportWidth: Int, viewportHeight: Int) -> (width: Int, height: Int) {
        (width: max(viewportWidth / 2, 1), height: max(viewportHeight / 2, 1))
    }

    private let engine: RefractionPassEngine
    private var view: AnyObject?
    private var target: AnyObject?
    private var colourTexture: AnyObject?
    private var sampleableDepthTexture: AnyObject?
    private var targetWidth = 0
    private var targetHeight = 0

    /// The colour texture the pass renders into, or nil
    /// before the first resize.
    var texture: AnyObject? { colourTexture }

    /// The sampleable depth texture (`DEPTH24`, `DEPTH_ATTACHMENT | SAMPLEABLE`)
    /// attached to the offscreen render target, or nil before the first resize or
    /// when the engine does not supply a depth texture handle.
    var depthTexture: AnyObject? { sampleableDepthTexture }

    /// True once a target exists (i.e. after the first
    /// `resize`).
    var isReady: Bool { target != nil }

    /// Creates the second View on the scene + camera and
    /// deselects the water layer on it (so the target
    /// holds the scene behind the water). A nil view
    /// (engine failure) leaves the pass unusable — every
    /// later call is a no-op, never a crash.
    init(engine: RefractionPassEngine, scene: AnyObject, camera: AnyObject) {
        self.engine = engine
        guard let created = engine.createView(scene, camera) else { return }
        view = created
        engine.setLayerEnabled(created, WaterRenderLayers.waterLayer, false)
        // Post-processing OFF (mirror cycle 132, Android 6d1e7a7f):
        // this View renders into a half-res offscreen target that
        // water.mat samples raw. Filament's default is post ON
        // (View.h: "Enabled by default") with ACES_LEGACY tone
        // mapping (ColorGrading.h) — leaving it on would grade the
        // sample (+ FXAA on the half-res target) while the
        // directly-visible scene never gets that grade (the main
        // View runs post OFF, LINEAR = no tone mapping when glow
        // is on — see Glow.swift). View.h sanctions disabling it
        // "when using custom render targets (see RenderTarget)".
        // Setting LINEAR instead would be the wrong fix: it leaves
        // FXAA/dithering/gamma-encoding running on the target.
        // Same trunk convention as the main View and the HUD view:
        // materials already output display-ready colour.
        engine.setPostProcessingEnabled(created, false)
    }

    /// (Re)create the offscreen target at half the
    /// viewport size. No-op when the size is unchanged
    /// and a target already exists; safe to call before
    /// the first frame (the pass simply renders nothing
    /// until then). A failed build leaves the pass
    /// not-ready and does NOT record the size, so the
    /// next resize retries.
    func resize(viewportWidth: Int, viewportHeight: Int) {
        let size = Self.targetSize(viewportWidth: viewportWidth, viewportHeight: viewportHeight)
        if size.width == targetWidth && size.height == targetHeight && target != nil { return }
        guard let view else { return }
        destroyTarget()
        if let createWithDepth = engine.createTargetWithDepth {
            guard let built = createWithDepth(view, size.width, size.height) else { return }
            targetWidth = size.width
            targetHeight = size.height
            target = built.target
            colourTexture = built.colourTexture
            sampleableDepthTexture = built.depthTexture
            return
        }
        guard let (newTarget, newTexture) = engine.createTarget(view, size.width, size.height) else { return }
        targetWidth = size.width
        targetHeight = size.height
        target = newTarget
        colourTexture = newTexture
        sampleableDepthTexture = nil
    }

    /// Render the behind-water scene into the target.
    /// Must be called between beginFrame and endFrame;
    /// no-op before the first `resize`. The caller owns
    /// the camera pose — this pass shares the main Camera,
    /// so it renders whatever the main view is about to
    /// render. One instance serves the mono path; the
    /// stereo branch renders one instance per eye
    /// (`StereoRefractionPasses`); the cubemap capture
    /// renders the mono instance only.
    func render() {
        guard target != nil, let view else { return }
        engine.renderView(view)
    }

    private func destroyTarget() {
        if let target {
            // Detach before destroy (cycle 557): the view
            // must never reference a destroyed target,
            // on either the resize or the destroy path.
            if let view {
                engine.detachRenderTarget?(view, target)
            }
            engine.destroyTarget(target)
        }
        target = nil
        colourTexture = nil
        sampleableDepthTexture = nil
    }

    /// Destroy the target (colour + depth textures with
    /// it) and the View.
    func destroy() {
        destroyTarget()
        if let view {
            engine.destroyView(view)
        }
        view = nil
        targetWidth = 0
        targetHeight = 0
    }
}
