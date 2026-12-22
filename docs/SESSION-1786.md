# Session 1786 - manual Privacy Shield toggle surface

CI 02e1f386 (c933 iOS wizard app-root seam) and
6fe476c8 (s1785): Lint, Swift Lint and Appetize all
completed/failure (standing class). Android
610a3260..3781a242 ahead 25 (Stitch merges,
extractions, binaural DSP, hardware-PTT i18n), no
bounded iOS contract taken.

Landed the s1785-owed manual toggle, mirroring
Android QuickPrefsDrawer:

- Catalog world_quick_prefs_privacy_shield_title /
  _summary / _recording_summary x11 verbatim from
  Android strings_world.xml (6328 -> 6331,
  pre-existing unchanged); typed
  L10n.World.quickPrefsPrivacyShield* + allKeys.
- PrivacyShieldToggleLabels in AccessibleControls:
  checked = isActive (either reason), enabled =
  !screenRecordingActive, recording summary while
  capture forces the shield on, per-field English
  degradation on blank/raw-key results.
- QuickPrefsView privacyShieldSection after Presence:
  @AppStorage on the shared
  privacy_shield_manual_enabled key (same value
  LinkpointApp honours), live UIScreen.isCaptured +
  capturedDidChangeNotification feed (never
  persisted), AccessibleSwitchRow 48pt,
  quick_prefs_privacy_shield identifier (Android
  testTag verbatim).
- 2 XCTest: checked/enabled table, summary
  selection + degradation.

Owed: screenshot banner, effective-visibility
consumers (hover/nameplates/bubbles/location),
header pill, region maturity/sitting-state feeds,
floater entries/dock active, wizard coordinator
closures, scene adapter/hooks, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM; balance +
replica + verbatim checks only).
