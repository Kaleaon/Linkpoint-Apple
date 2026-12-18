# Mirror cycle 727 — iOS leg

Origin contracts: Apple 3940ed13..8a0db652 is iOS-origin
(@recvim s1475 + @sendim s1476 host consumption, already
landed here; Android @recvim/@sendim hosts are Android's
gap). Android e4d53fec..e0eab023 genuine contract is
e0eab023: saved-account biometric unlock fails closed when
authentication is unavailable (payment fallback unchanged)
plus `BiometricUnlockAttemptGuard`. The other Android
commits are CI/compile/format only. Head had moved to
cb483b86 (s1477 blocked-send notice, disjoint files) before
landing; this chunk parents on it.

iOS audit: no release site treated fallback as permission —
`LocalAuthenticationBiometricEvaluator` returns
`.unavailable` without reading the Keychain when
`.deviceOwnerAuthentication` cannot evaluate, and LoginView
already guards double-tap + stale account. Missing were the
explicit decision contract and an attempt guard on the
alt-switch path (`switchToSavedAccountAsync` could launch
overlapping prompts on a double-tap).

- `BiometricPaymentGateDecision.shouldProceedWithoutPrompt`
  (payment semantics) vs `blocksCredentialRelease`
  (saved-credential semantics: only `allowDirectly`
  releases), plus `evaluateSavedAccount(enabled:
  hasSavedCredential:capability:)`.
- `BiometricUnlockAttemptGuard` (generation + in-flight,
  account-key checked) in `BiometricUnlockFeedbackPolicy`.
- `SessionLifecycleStore.switchToSavedAccountAsync` begins
  the guard before preflight (completing it on the
  ineligible path so it never sticks), returns the new
  `.alreadyInFlight` outcome on a second tap without
  disturbing the first prompt, and completes the guard
  before applying any unlock outcome.
- 2 XTests: fail-closed matrix across capabilities and
  guard double-launch/stale/superseded vectors.

Catch-up: notecard residue, radar host, G-715-1, G-702-1,
G-701-1; on-device Face ID prompt proof.

UNVERIFIED-ON-APPLE (Linux VM, no Xcode): swift_balance +
source replica only.
