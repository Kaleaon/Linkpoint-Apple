# Mirror cycle 935 (iOS) — minimap Privacy Shield gates

Apple head 29bd6ab7 (s1788 effective visibility),
Android 4e060ee1. Owed closure picked: the
location/minimap effective consumer.

Android contract (WorldMinimapHud.kt):
rlvaCanShowLocation = !privacyShield
.effectiveHideLocation(rlvaHidesLocation:) and
rlvaCanShowNames = canShowNames && !shield.isActive.

iOS landing:
- RlvaUiGateDecision.applyingPrivacyShield(active:)
  (RlvaSharedFolderPolicy.swift): shield-active copy
  with hideNames/hideLocation true; inactive returns
  self unchanged, so RLVa-only gates restore exactly
  and an RLVa-hidden location/name is never un-hidden.
- MinimapView reads the session-1788
  privacyShieldActive environment value and applies
  it to its gate decision, so the region label,
  VoiceOver region summary, elevation badge, and
  resident-name surfaces hide while the shield is
  active. Display only; snapshot/waypoint/session
  state keep real values. iOS parameters unchanged
  (touch sheet/corner overlay, safe areas).
- 3 XCTest (MinimapPrivacyShield935Tests).

c934 staged screenshot banner discarded: s1787
landed it (9894ea48), stage was duplicate.

Still owed: chat-bubble effective consumer, RLVa
@shownames billboard feed, wizard coordinator
closures, scene adapter/hooks, on-device proof.
UNVERIFIED-ON-APPLE (no Xcode).
