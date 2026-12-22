# Session 1789 - RLVa @shownames billboard feed

CI 762fbf6b (c935): Lint + Swift Lint
completed/failure, Appetize in progress; 29bd6ab7
(s1788) all completed/failure (standing class).
Android 4e060ee1..7a2d3112 ahead18: Stitch merge
train, test-loader retargets, GLES sampler fix,
MapScreen extraction; no iOS contract taken.

Chat-bubble consumer checked first: iOS has no
overhead chat-bubble label kind or surface yet
(WorldBillboardLabelKind is avatarNameTag +
hoverText only), so that consumer stays owed
until the bubble surface itself lands; the
effectiveShowChatBubbles policy from s1788 is
unchanged. Took the other owed feed instead:

- WorldBillboardLabelSettings.effective(
  privacyShieldActive:rlvaHideNames:) -- name tags
  suppress when the shield is active OR RLVa
  @shownames/@shownametags hides names (Android
  effectiveShowAvatarNameplates truth table);
  hover text suppresses on the shield only, as
  Android hover has no RLVa term. Saved settings
  never mutate; lifting one gate never un-hides
  what the other still hides. The RLVa term
  defaults false, so existing callers keep the
  s1788 shield-only behaviour.
- Engine: rlvaHideNames on the WorldRenderEngine
  protocol and BaseWorldRenderEngine (overlay
  revision bump on change, like the shield);
  effectiveNameTagSettings passes both gates, so
  hasVisibleInWorldLabels and the Metal HUD
  overlay projector inherit the RLVa gate.
- WorldViewportHostView syncs the live
  RlvaUiGateDecision.hideNames into the engine in
  syncHostFromStores, which already re-runs on
  rlvaRestrictions change.
- 3 XCTest: RLVa-only, shield+RLVa compose/
  restore, default-term compatibility.

Owed: overhead chat-bubble surface + its
effective consumer, wizard coordinator closures,
scene adapter/hooks, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM; balance
+ replica checks only).
