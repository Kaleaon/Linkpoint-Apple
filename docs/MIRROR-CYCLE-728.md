# Mirror cycle 728 (iOS): biometric feedback persistence + announce-once

Android `9924e50a` ("Persist biometric unlock feedback with
announce-once token", c726 audit item 3) mirrored in iOS
parameters. Apple `3940ed13..1099b9a9` was iOS-origin
(@recvim/@sendim hosts, blocked-IM wording, c727 biometric
guard) — nothing to re-mirror inbound; Android
`e4d53fec..9924e50a` newest genuine delta is this commit
(rest of the burst: HDR gainmaps, region-restart evacuation,
AISv3 thumbnails, compile-hang decomposition — catch-up).

## What landed

- `BiometricUnlockFeedbackPolicy.feedback(forMessageKeyRawValue:)`
  restores feedback from its persisted message-key raw value;
  unknown/absent restores to no feedback.
- `nextAnnouncementToken(current:)` is monotonic, never 0,
  wraps `Int.max`/negative to 1; `shouldAnnounce(token:
  restoredToken:)` is true only for feedback created in this
  scene instance.
- `LoginView` persists only the message-key raw value and
  token in `@SceneStorage` (the iOS translation of Android
  `rememberSaveable`; no password or error detail stored).
  First appearance restores the banner silently
  (`announceInitial: false` via the new default-true
  `AccessibleStatusBanner` parameter); a genuinely new
  failure — including an identical repeat — mints a fresh
  token, keys a new banner node (`.id(token)`), and
  re-announces polite/assertive per banner role. Existing
  reset events clear feedback and, via `onChange`, the
  persisted value.
- XCTest vectors mirror Android's three new tests.

Reconnect banner keeps plain `@State` (Android has no
equivalent surface); persisting it is catch-up if wanted.

UNVERIFIED-ON-APPLE (no Xcode here; swift_balance + replica
only). On-device VoiceOver/scene-restoration proof owed.
