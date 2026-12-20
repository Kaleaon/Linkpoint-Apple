# Session 1641

CI: 6d3efa33 lint/strict/ShellCheck FAILURE (known debt),
build checks not yet reported at audit. 19c8f7c8 simulator
FAILURE was the plural catalogValue bug fixed in s1640;
macOS/device still in progress, guardrails/visionOS
FAILURE as before. Android delta since e2a1a1ba:
0ec2935b Privacy Shield redacted spoken readout and
badab971 local-texture-removed quote escaping — neither
has an iOS surface (no Privacy Shield/spoken readout, no
local-texture flow), both queued; 087d4c53 ktlint is
Android-only.

Landed Android 11bfb72d local-region start failures,
wireable subset (2 of 3):
- `LocalRegionStartFailureLabels` (english/localized,
  blank/raw-key degrade, negative seconds clamp) +
  catalog `shell.login.local_region_background_start` /
  `shell.login.local_region_start_timeout` 2x11 verbatim
  Android (%1$d -> %1$lld), typed L10n.Shell.Login keys
  + allKeys. Catalog 4762 -> 4764, pre-existing entries
  asserted unchanged.
- Background-start wired at both SessionBridge
  defer-until-foreground sites (login + reconnect),
  replacing hardcoded English, resolved in the in-app
  locale.
- Start timeout is real behaviour, not just copy:
  `ensureReadyForLocalLogin` now bounds the wait at
  Android's 10 s and returns the localized timeout
  failure instead of hanging a login on a stuck engine;
  the underlying start keeps running and may still flip
  to hosting for the next attempt (Android status-flow
  parity). `start()` refactored onto a synchronous
  `beginStart` so status is `.starting` before any
  suspension — polling can never mistake a stale
  `.failed` for this attempt, and coalescing is
  unchanged.
- XCTest: labels (english/timeout/clamp/degrade) and a
  hung-engine ensure-ready timeout (fake delay injected;
  runtime stopped after, generation guard discards the
  late completion).

Queued: foreground-service failure (no iOS equivalent),
Privacy Shield spoken readout, local-texture flow,
capture-dialog/mic remainders, Experiences, poser/
sell-land, slash kinds, on-device.

UNVERIFIED-ON-APPLE (no Xcode here; disk 56 GB above floor).
