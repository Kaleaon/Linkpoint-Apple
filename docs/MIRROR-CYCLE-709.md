# Mirror cycle 709 (iOS) — Face ID payment gate host (G-708-1)

Origin deltas this cycle:

- Apple `32f10124..09a704a1` is session 1446's region-health
  badge at destination rows — already iOS, nothing to mirror
  back into iOS.
- Android `10b9dccd..1d748ee8` is one commit: the stylus hover
  label is hidden from TalkBack (`clearAndSetSemantics`, test
  tag kept) plus a ground-sit test awaiting the full reset.
  iOS already hides its Pencil hover reticle from VoiceOver
  (`CockpitPencilHoverReticle` is `accessibilityHidden`, with
  hit-testing off), and the test half has no iOS counterpart —
  nothing genuine to mirror.

Queued parity landed instead: G-708-1, the Face ID dismissal
gate host owed since cycle 708 (Android `10b9dccd`).

- `BiometricPaymentGate.swift` — pure policy mirroring Android
  `BiometricGatePolicy.evaluatePaymentGate` (opt-in enabled
  flag, threshold default L$100 clamped 0...100000, 0 gates
  every payment, unenrolled hardware falls back to transmitting
  without prompting instead of dead-ending), the generation
  attempt guard from `10b9dccd` (superseded or post-dismissal
  callbacks never transmit), a persisted preference seam
  (defaults off, so behaviour is unchanged until the settings
  toggle lands), and a `LocalAuthentication` host evaluating
  `.deviceOwnerAuthentication` (Face ID / Touch ID with
  passcode fallback, the same policy as the saved-password
  unlock; `NSFaceIDUsageDescription` already declared, no new
  entitlement).
- `LindenPaymentView` wiring — Confirm evaluates the gate;
  while the prompt is up the sheet locks dismissal
  (`canDismiss` false, Escape routes to blocked feedback per
  cycle 708, Close/Back/Confirm disabled), a required-prompt
  notice shows on the confirm step, dismissal/disposal/target
  change invalidates the attempt guard, and only a current
  attempt's success (or not-available fallback) transmits.
  Cancel/failure surface in the existing confirm-error banner.
- 7 XCTest: disabled/below/at/zero threshold, unenrolled
  fallback, clamp bounds + presets, attempt-guard vectors.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified by
swift_balance, exact anchors, a python replica of the policy
and guard, and CI on the landed head.

Catch-up: settings toggle + threshold picker writing the
preference keys (gate stays opt-in/off until then), localized
biometric strings (plain English precedent in this sheet until
catalog keys land), G-702-1 texture-face/landmark hosts (still
blocked on the picked-face modify seam and landmark region
data), on-device Face ID run.
