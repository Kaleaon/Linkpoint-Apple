# Session 1449 -- biometric payment settings

CI verdicts first: 17e5b573 (cycle 710) and 3a725b59
(session 1448) both Lint + Swift Lint & Format SUCCESS --
the session-1448 SwiftFormat fixes are proven and the kicked
banner host is format/lint clean. Appetize failed on both
heads with the same four known layers (iphoneos Release,
macOS SwiftPM tests, simulator localization/SwiftUI lint,
visionOS XCFramework); publish skipped, no new layer at
step level. 81e809e6 Appetize is likewise final-failure on
those layers.

Chunk: the cycle-709 catch-up that stayed queued behind the
cycle-710 genuine delta -- the settings toggle + threshold
picker for the biometric payment gate, writing the
session-1448 `BiometricPaymentGatePreference.save` seam.

- `BiometricPaymentSettingsView` (in BiometricPaymentGate.swift,
  no new target file): opt-in `AccessibleSwitchRow` with
  localized title/summary, threshold `AccessibleRadioRow`
  presets (0 = every payment, 50/100/250/500/1000 L$),
  disabled while the gate is off, identifiers
  `settings_biometric_payment_toggle` /
  `settings_biometric_threshold_<amount>`. Every change
  saves immediately; no draft. When the device cannot
  authenticate, a localized note says payments will not be
  blocked (the gate's clean fallback), instead of pretending
  the toggle protects anything on that device.
- `BiometricPaymentGatePolicy.thresholdOptions(current:)`
  keeps the presets plus a stored non-preset threshold, so a
  value written by another build never renders as nothing
  selected or gets silently snapped. +1 XCTest.
- Hub wiring: new `SettingsDestination.paymentSecurity`
  (23rd destination) in Controls, Voice & Privacy with a
  faceid row, destination view embedded in the hub stack,
  and the MoreHubSearch catalog entry (keywords: biometric,
  face id, touch id, passcode, payment, confirm, security,
  linden); catalog count tests 22 -> 23.
- Localization: 6 new `shell.payment.biometric_*` keys x 11
  locales (xcstrings 3375 -> 3381) + typed
  `L10n.Shell.Payment` accessors. Hub row title/subtitle
  follow the existing English-literal row pattern.

The gate still defaults off; turning it on now prompts on
the Linden payment confirm step at/above the threshold
(cycle 709 host). iOS shell wiring of an Android-origin
policy -- nothing to mirror.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified by
swift_balance, exact anchors, a Python replica of the
options helper, xcstrings JSON + locale-parity asserts, and
CI on the landed head. On-device Face ID + VoiceOver check
of the new settings screen still owed. Next: localized
disconnect strings, G-698-1 retained-chat strip, G-702-1
texture/landmark, G-693-1 renderer host, G-689-1 inline
transcript, G-694-1 staged-file deletion host, G-701-1
BuyLand/SellLand, burst #1546.
