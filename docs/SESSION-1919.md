# Session 1919 - HUD bring-to-front retargets edit target

CI 9afe12d0 Lint and Swift Lint failure standing,
Appetize queued; ee88bcb2 all three failure
standing. Android b1a669e6..19b39f72 ahead 108
(Stitch/Dot merge train); queued slices remain
owed. Taken: 94b77668, fix(hud) update
activeEditHudId when bringing HUD to front.

Android verified live: MultiHudState.bringToFront
now returns true when the order OR the active edit
target changes, sets activeEditHudId even for an
already front-most HUD, and is a no-op only when
front-most and active (hidden/unknown also no-op;
manuallyHidden and durable revision untouched).
Its goldens pin promotion, front-most retarget,
repeat no-op, and survival across reconcile,
suppression, and restore.

iOS audit at 9afe12d0: VisibilityState.bringToFront
returned false for the front-most HUD and never
set activeEditHudId, so pan/pinch/reset after a
panel bring-to-front could target a background
HUD. The WorldRenderEngine caller already
invalidates virtual nodes on a true return.

Landed the Android semantics in
UnifiedHudPresentationPolicy.VisibilityState:
order/active change detection, activeEditHudId
set on any successful bring, suppression token
invalidated only on a real change, manual hides
untouched. Existing ordering test updated (front-
most retarget, background promotion sets active,
suppression restore keeps the promoted target)
plus a new XCTest mirroring the Android golden.
UNVERIFIED-ON-APPLE (no Xcode here).
