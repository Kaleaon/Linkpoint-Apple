# Session 1489 — localized biometric failure-reason categories (iOS)

2026-12-17 ~23:10 CST. CI on c733 head 9b4b46b0: Lint
50228594574 SUCCESS, Swift Lint & Format 50228594396
FAILURE, Appetize 50228594462 FAILURE — the pre-existing
SwiftFormat/XCFramework+guardrails pattern, nothing
c733-introduced evident.

## Audit

Android 3c2d6b85 maps its biometric prompt error code to
localized lockout/timeout/hardware/generic categories and
keeps vendor error text diagnostics-only. iOS never showed
vendor text in the unlock path (feedback already rendered
localized keys), but every prompt failure collapsed into
one generic `.failed` message: a biometry lockout and a
simple mismatch read identically, and `.userFallback`
(fallback button tapped) also landed in generic failure
while the payment gate already treated it as cancelled.

## Change (iOS terms, not an Android copy)

- `BiometricUnlockFailureReason` (lockout / mismatch /
  generic); `BiometricUnlockOutcome.failed` now carries it.
  Hardware absence stays `.unavailable`; LocalAuthentication
  has no timeout code — interruptions arrive as
  `.systemCancel` and stay `.cancelled`.
- Evaluator mapping: `.biometryLockout` -> lockout,
  `.authenticationFailed` -> mismatch, `.userFallback`
  joins the cancelled set, everything else generic. No
  vendor text is carried into the outcome or UI.
- Feedback policy: lockout/mismatch get their own
  localized keys (`shell.login.biometric_unlock_lockout`,
  `shell.login.biometric_unlock_mismatch`, all 11 locales);
  generic keeps the existing failed key. All categories
  stay assertive + retryable (retrying a lockout presents
  the device-passcode fallback) + password-focus, and
  restore from their persisted message key.
- Hosts updated for the associated value (LoginView,
  SessionLifecycleStore alt-switch); tests updated plus a
  lockout/mismatch key/restore test.

UNVERIFIED-ON-APPLE: no Xcode here; verified by
swift_balance, catalog parity/round-trip checks, and a
python replica of the category mapping. New translations
are machine-quality and want native-speaker review, same
class as the existing shell catalog.

Catch-up: localized notices, @tplure offer surface,
G-702-1, G-715-1 remainder, G-701-1 SellLand, burst
#1546, on-device Face ID lockout/mismatch proof.
