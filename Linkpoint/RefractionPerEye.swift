// Killer Frost water prims — per-eye refraction passes
// (mirror cycle 119; Linkpoint-Android remote main
// e58394041d5319640d519e59696e6ad06ffdc13e, tree
// f368666b3596184676f617d183c1c574193129cb, parent
// 11b5e5d232e541f457659d74e1d92e80a34f52e5, committed
// 2026-12-04T01:48:08Z = 19:48:08 CST Dec 3; trunk
// RefractionPass.kt, blob
// 887c04e0c853f366dc9a21ebc2d90d44056f6497, 5,157 bytes;
// WorldRenderer.kt (pass hooks), blob
// 5baee35d28948dcde5980a9a2eb6c61711c954cf, 148,701 bytes;
// materials/water.mat, blob
// 7c2c0a51e6bd6ecaea609b7df6ec77d455e89bf9, 27,342 bytes.
// The commit CLOSES the cycle-118 known-unverified point
// "stereo samples the last mono-pass texture"; the other
// two (possible double tone-mapping, transparent-blend
// ghost at low opacity) stay open.)
//
// The per-eye refraction passes for the stereoscopic
// preview (studio-plan water prims, Phase 5 track, step
// (c)+(d)): the stereo preview no longer samples the last
// mono-pass texture — each eye renders its own
// behind-water scene and the matching texture is bound
// before that eye's main render. In pure Swift — no
// Filament, no UIKit — so the pass shape (eye viewport
// split, bind order, mono restore, cubemap carve-out) is
// pinned by the transliterated test vectors (vectors.py,
// R36) and the Filament-on-Metal view has a pinned frame
// loop to implement.
//
// The trunk's per-eye rule (WorldRenderer.kt at
// e5839404, pinned verbatim where the trunk states it):
// - WorldRenderer owns two more RefractionPass instances
//   (left/right), sharing the mono pass's scene and
//   camera — the pass reads whatever pose the shared
//   camera holds when it renders, so each eye's pass
//   renders from its eye's pose.
// - surfaceChanged resizes them to the eye viewports:
//   left (width/2, height), right (width − width/2,
//   height) — the odd pixel goes to the right eye, so
//   the two halves tile the full width exactly.
//   RefractionPass halves internally, so each eye target
//   is half its eye viewport — the same half-res rule as
//   the mono pass, at the stereo aspect (halfW / height)
//   the camera is projected with in doFrame. No-op once
//   sized; the passes are ready whenever the mono pass
//   is, so the stereo branch never binds a null eye
//   texture.
// - doFrame's stereo branch, per eye, in order:
//   set the eye viewport, lookAt the eye pose, render
//   that eye's pass, bind that eye's texture, render the
//   main view. The binds land after update() and before
//   each main render, so they win over the ~1/s mono bind
//   syncEnvironment applies for that frame. A null eye
//   texture (pass not yet resized) leaves the current
//   bind alone instead of switching refraction off for
//   that eye.
// - leaving stereo restores the mono texture in the mono branch
//   instead of waiting up to a second for the next
//   syncEnvironment — the water materials still hold the
//   right-eye texture otherwise.
// - the 360° cubemap capture has no per-eye pass and
//   keeps sampling the mono texture.
// - water.mat carries no shader change — only the stale
//   stereo comment is corrected to the per-eye rule.
//
// Scope, proven against the trunk blobs, not assumed:
// the two eye passes are the same RefractionPass class
// as the mono pass (same scene, same camera, water layer
// deselected, half-res RGBA8 + DEPTH24 target); no new
// unit test exists on the trunk for this wiring (frame-
// loop wiring, compile-verified only), so the iOS
// vectors are the Python mirrors of the arithmetic +
// bind decisions plus source checks, not transliterated
// trunk tests. No Filament Engine / Scene / Camera /
// View / Texture / RenderTarget type exists on iOS yet
// (no Filament world view; first Xcode build pending),
// so the passes travel through `RefractionPassEngine` —
// closures the Filament-on-Metal view fills in when it
// lands — and the binder closure below is the trunk's
// `WorldRenderer.bindWaterRefractionMap` (region water +
// every prim-water instance), supplied by the world view
// when it lands. The colour texture handle is opaque
// `AnyObject`; the passes never sample the texture
// themselves.
//
// iOS parameters: the stereo preview is the OpenXR-ready
// side-by-side preview in the same single window the main
// View uses (one WindowGroup, one viewport, split in
// two); the two eye targets cost two quarter-res targets
// extra, which is the trunk's mobile trade carried over.
// The passes hold no background work — they render
// inside the frame loop only, so the strict app-lifecycle
// / background limits do not touch them. No Metal API is
// named here: the engine closures own the
// Filament-on-Metal calls.
//
// Be honest: no live stereo preview exists in the iOS
// shell yet — this piece is the contract + bind wiring +
// doc, not a runnable stereo leg. The world view that
// calls it does not exist yet (first Xcode build pending).
//
// Unverified until a device/CI run proves it: no
// Filament entity for a water prim has ever rendered on
// screen. No Xcode compile — Apple proof pending.

import Foundation

/// Which eye of the stereoscopic preview a refraction
/// pass belongs to (the trunk's `refractionPassLeft` /
/// `refractionPassRight`).
enum StereoRefractionEye {
    /// The left half: viewport (0, 0, width/2, height).
    case left
    /// The right half: viewport (width/2, 0,
    /// width − width/2, height).
    case right
}

/// Bind one refraction texture to the region water and
/// every prim-water instance (the trunk's
/// `WorldRenderer.bindWaterRefractionMap` — the
/// `EnvironmentRenderer.bindRefractionMap` +
/// `WaterPrimRenderer.bindRefractionMap` pair). The world
/// view supplies this closure when it lands; until then
/// the frame loop has nothing to call. A nil texture
/// follows the cycle-118 bind policy (white placeholder
/// + `uUseRefraction` 0).
typealias StereoRefractionBinder = (AnyObject?) -> Void

/// The per-eye refraction passes for the stereoscopic
/// preview — the trunk's two extra `RefractionPass`
/// instances plus the frame-loop contract that binds
/// them. The mono pass is borrowed (the world view owns
/// it, cycle 117); the two eye passes are owned here.
/// The world view owns the frame loop: resize on surface
/// change, render + bind per eye in the stereo branch,
/// restore the mono texture on leaving stereo, destroy
/// on teardown.
final class StereoRefractionPasses {
    /// The eye viewport for one eye of the split screen
    /// (the trunk's `surfaceChanged` split: left
    /// width/2, right width − width/2 — the odd pixel
    /// goes to the right eye, so the halves tile the
    /// full width exactly). The stereo branch runs only
    /// when the viewport is at least 2 wide (the trunk's
    /// `stereoPreviewEnabled && viewportWidth >= 2`
    /// guard); below that the left width is 0 and the
    /// caller must not render the stereo branch.
    static func eyeViewportSize(
        viewportWidth: Int, viewportHeight: Int, eye: StereoRefractionEye
    ) -> (width: Int, height: Int) {
        switch eye {
        case .left:
            return (width: viewportWidth / 2, height: viewportHeight)
        case .right:
            return (width: viewportWidth - viewportWidth / 2, height: viewportHeight)
        }
    }

    /// The offscreen target size for one eye (the
    /// trunk's half-res rule, via `RefractionPass`:
    /// half the eye viewport, same aspect, never below
    /// 1 — so the left target of a 375-wide viewport is
    /// 93 wide and the right is 94).
    static func eyeTargetSize(
        viewportWidth: Int, viewportHeight: Int, eye: StereoRefractionEye
    ) -> (width: Int, height: Int) {
        let eyeSize = eyeViewportSize(
            viewportWidth: viewportWidth, viewportHeight: viewportHeight, eye: eye
        )
        return RefractionPass.targetSize(
            viewportWidth: eyeSize.width, viewportHeight: eyeSize.height
        )
    }

    private let mono: RefractionPass
    private let left: RefractionPass
    private let right: RefractionPass

    /// The colour texture the 360° cubemap capture
    /// samples — the mono texture, never an eye texture
    /// (the trunk's cubemap branch has no per-eye pass).
    var monoTexture: AnyObject? { mono.texture }

    /// The sampleable depth texture for the mono pass, or nil before resize.
    var monoDepthTexture: AnyObject? { mono.depthTexture }

    /// The sampleable depth texture for a specific stereo eye pass, or nil before resize.
    func depthTexture(for eye: StereoRefractionEye) -> AnyObject? {
        switch eye {
        case .left:
            return left.depthTexture
        case .right:
            return right.depthTexture
        }
    }

    /// True once all three passes hold a target (i.e.
    /// after the first `resize`).
    var isReady: Bool { mono.isReady && left.isReady && right.isReady }

    /// Creates the two eye passes on the mono pass's
    /// scene and camera (the trunk builds two
    /// RefractionPass instances on the same
    /// engine/scene/camera). A nil eye view (engine
    /// failure) leaves that eye unusable — its render
    /// is a no-op and its texture stays nil, so the bind
    /// for that eye is left alone, never switched off.
    init(engine: RefractionPassEngine, scene: AnyObject, camera: AnyObject, mono: RefractionPass) {
        self.mono = mono
        left = RefractionPass(engine: engine, scene: scene, camera: camera)
        right = RefractionPass(engine: engine, scene: scene, camera: camera)
    }

    /// (Re)create the offscreen targets: the mono pass
    /// at the full viewport, then the eye passes at
    /// their eye viewports (the trunk's `surfaceChanged`
    /// order). No-op when the size is unchanged and a
    /// target already exists; safe to call before the
    /// first frame.
    func resize(viewportWidth: Int, viewportHeight: Int) {
        mono.resize(viewportWidth: viewportWidth, viewportHeight: viewportHeight)
        let leftSize = Self.eyeViewportSize(
            viewportWidth: viewportWidth, viewportHeight: viewportHeight, eye: .left
        )
        left.resize(viewportWidth: leftSize.width, viewportHeight: leftSize.height)
        let rightSize = Self.eyeViewportSize(
            viewportWidth: viewportWidth, viewportHeight: viewportHeight, eye: .right
        )
        right.resize(viewportWidth: rightSize.width, viewportHeight: rightSize.height)
    }

    /// Render one eye's behind-water scene, then bind
    /// that eye's texture before the eye's main render
    /// (the trunk's stereo branch, per eye, in order:
    /// eye viewport, lookAt the eye pose, render the
    /// eye pass, bind the eye texture, render the main
    /// view — the camera pose is the caller's duty, the
    /// pass renders whatever pose the shared camera
    /// holds). A null eye texture (pass not yet resized)
    /// leaves the current bind alone — the binder is
    /// NOT called, so refraction is never switched off
    /// for that eye.
    func renderEye(_ eye: StereoRefractionEye, binder: StereoRefractionBinder) {
        switch eye {
        case .left:
            left.render()
            if let texture = left.texture { binder(texture) }
        case .right:
            right.render()
            if let texture = right.texture { binder(texture) }
        }
    }

    /// Render one eye's behind-water scene, then bind both its colour and
    /// sampleable depth textures before the eye's main render.
    func renderEye(_ eye: StereoRefractionEye, binder: (AnyObject?, AnyObject?) -> Void) {
        switch eye {
        case .left:
            left.render()
            if let texture = left.texture { binder(texture, left.depthTexture) }
        case .right:
            right.render()
            if let texture = right.texture { binder(texture, right.depthTexture) }
        }
    }

    /// Leaving the stereo preview: restore the mono
    /// texture now instead of waiting up to a second
    /// for the next syncEnvironment (the trunk's mono
    /// branch — the water materials still hold the
    /// right-eye texture otherwise). The mono pass is
    /// resized in the same surfaceChanged as the eyes,
    /// so it holds a real texture whenever the eyes do;
    /// a nil mono texture follows the cycle-118 bind
    /// policy (placeholder + flag 0), exactly as the
    /// trunk passes its nullable mono texture through.
    func leaveStereo(binder: StereoRefractionBinder) {
        binder(mono.texture)
    }

    /// Leaving the stereo preview: restore both the mono colour and depth textures.
    func leaveStereo(binder: (AnyObject?, AnyObject?) -> Void) {
        binder(mono.texture, mono.depthTexture)
    }

    /// Destroy the two eye passes (their targets with
    /// them). The mono pass is the world view's to
    /// destroy, not this object's.
    func destroy() {
        left.destroy()
        right.destroy()
    }
}
