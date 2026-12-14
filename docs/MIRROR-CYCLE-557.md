# Mirror cycle 557 (iOS) — Android PR #549 Filament handle lifecycles + FOV-on-resize

Origin: Android PR #549 (merge 0a17ce48, head 82901461, base a6065da3,
7 files +374/-62) — first substantive unmirrored item in the Stitch queue
#549/#554/#542/#541/#520/#519/#517. Mirrored in iOS parameters (Filament
on Metal via the ObjC++ bridge, single-window touch shell, drawable =
bounds × screen scale, strict foreground lifecycle; no Android/macOS copy).

Landed:

- `FilamentHandleLifecyclePolicy` (+ 12 XCTest, pbxproj C557): skybox
  attach gate (`shouldAttachToScene` — no iOS Studio Backdrop yet, gate
  pinned before it lands), transition/backdrop-removal/teardown step
  orderings, refraction detach-only-own-target, water geometry
  allocate→bind→swap→destroy-old plan, partial buffer-pair cleanup,
  resize projection preserving current FOV with validation.
- Live: `ReflectionsManager` gains `activeSkybox` (single source of
  truth, already the only skybox field) and RETIRES the old skybox on
  install/uninstall instead of destroying it; `destroyRetired` destroys
  it after the caller repoints the scene — closing divergence D93.2
  (scene never points at a destroyed skybox).
- Live: `RefractionPass` detaches `view.renderTarget` before destroying
  its target on both resize and destroy paths, via a new
  `detachRenderTarget` engine closure wired in
  `FilamentWorldRenderEngine` (`bridge.setRenderTarget(nil, on:)`).
- Verified-already: FOV on resize — the engine re-applies
  `pose.fovDegrees` every frame and resize touches only viewport +
  refraction target, so no 60° reset exists on iOS; teardown already
  nulls `scene.skybox` before destroying handles.

Defects in the origin not copied: dead-instance geometry swap advancing
positions (stale geometry never retried), unconditional render-target
detach stealing another binding, `attachToScene` defaulting true,
unvalidated FOV/zero-width aspect, rethrow-into-frame-loop retry churn.

UNVERIFIED-ON-APPLE (no Xcode here; Appetize owed). Catch-up:
G-557-1 Studio Backdrop itself (attach gate + restore order ready);
G-557-2 water geometry swap at the view layer that owns GPU buffers
(iOS WaterPrimRenderer emits draw commands only); G-557-3 non-live
RefractionPassEngine constructors supplying detachRenderTarget;
G-557-4 Appetize + on-device rotation/resize FOV check.
