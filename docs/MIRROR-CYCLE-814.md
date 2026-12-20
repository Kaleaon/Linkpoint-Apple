# Mirror cycle 814 (iOS) — login failure labels localized

Android 5c6bde22 localized login failure messages
(login_failed_* 4 keys x11); 11bfb72d localized local-region
start failures (3 keys — queued, no iOS on-device
local-region surface, no fake caller).

Landed session 1637 on the staged c814 subset, adapted to
shell.login.failed_* (%1$s -> %1$@), catalog 4755 -> 4759
keys x11 verbatim Android, pre-existing entries asserted
unchanged, sorted:

- `LoginFailureLabels` in LoginProfile.swift with
  `localized(in:)` via typed `L10n.Shell.Login.failed*`
  keys + allKeys; blank/raw-key values degrade to English.
- ToS-only disabled reason in LoginView renders
  `tosRequiredMessage(gridLabel:)` (validator precedence
  puts name/password first, so this is exactly the
  tos-not-accepted case); blank grid label degrades to
  check-details instead of a dangling possessive.
- Blank custom-grid name/URI save renders
  `invalidInputMessage(detail: nil)` instead of silently
  returning.
- A blank core login failure renders
  `connectionErrorMessage(detail: nil)` (could-not-connect
  + unknown error) in the existing assertive VoiceOver
  failure banner; a non-blank server message still shows
  verbatim — wrapping it would mislabel auth failures.
- XCTest: tos interpolation/degrade, invalid-input detail,
  connection unknown fill, blank-label English fallback,
  allKeys; LoginLocalizationTests expected/parameterized
  key lists extended.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode/simulator;
swift_balance + catalog/replica checks only.
