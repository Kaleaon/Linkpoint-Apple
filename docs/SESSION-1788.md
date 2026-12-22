# Session 1788 - Privacy Shield effective visibility

CI 9894ea48 (s1787) and d97d51a4 (s1786): Lint,
Swift Lint and Appetize all completed/failure
(standing class). Android 3781a242..58a8f0b7 ahead1:
BuildStudioTextureTab extraction only, no iOS
contract.

Landed the s1785-s1787-owed effective-visibility
consumers for hover text and nameplates, mirroring
Android PrivacyShield.kt:

- PrivacyShieldState.effectiveShowHoverText /
  effectiveShowAvatarNameplates /
  effectiveShowChatBubbles / effectiveHideLocation,
  verbatim Android truth tables (saved pref AND RLVa
  AND shield inactive; location hidden iff RLVa OR
  shield). Bubble/location consumers themselves stay
  owed; the policy is pinned by tests now.
- privacyShieldActive environment value (default
  false) injected once in LinkpointApp from the live
  manual-pref-or-capture state.
- WorldBillboardLabelSettings.effective(
  privacyShieldActive:) suppresses hover text and
  name tags on a copy; saved settings never mutate.
  RLVa @shownames is still not fed to the billboard
  projector -- disclosed, unchanged.
- Engine: privacyShieldActive + effectiveNameTagSettings
  on the protocol and BaseWorldRenderEngine;
  hasVisibleInWorldLabels and the Metal HUD overlay
  projector both read the effective settings.
- WorldViewportHostView reads the environment value,
  syncs it into the engine, and re-syncs on change.
- 3 XCTest: hover/nameplate gates, bubble/location
  gates, billboard effective copy keeps saved.

Owed: chat-bubble and location/minimap consumers,
region maturity/sitting-state feeds, floater
entries/dock active, wizard coordinator closures,
scene adapter/hooks, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM; balance +
replica checks only).
