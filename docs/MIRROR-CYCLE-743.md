# Mirror cycle 743 (iOS) — region-restart handshake keeps warning

Android `59ac8a84..17b7da91` (1 commit,
`17b7da9183a12b516d85f0027d668fb1e77643ee`): entering or
re-handshaking with the restarting region itself must not
clear the restart warning via the vs-previous-region check.
Apple `8913d969..80b05631` is the s1505 payment cue (iOS
origin, already present).

iOS audit: `RegionRestartStateMachine.handshake` (c729)
already kept the state when the handshake name matched the
active restart, but it had no previous-region or region-id
inputs, and a blank handshake name cleared a named warning.
No host call site exists yet (policy + tests only), so this
chunk completes the policy contract the host will bind to,
in iOS parameters (pure value state, nothing retained
across backgrounding/disconnect beyond the state value;
the safe-area sheet/badge host wiring stays queued).

## What landed

- `handshake(current:regionName:previousRegionName:
  newRegionId:previousRegionId:)` in
  `SystemDialogPolicy.swift`: a non-blank handshake name
  matching the active restart (case-insensitive, trimmed)
  suppresses the vs-previous check; vs-previous still
  clears for a blank/unnamed restart on a genuine move;
  a changed region id clears regardless of name; blank
  names/ids never clear on their own. The legacy
  two-argument `handshake` delegates with no previous/id
  evidence (so an unnamed active warning no longer clears
  on a named handshake without previous-region evidence —
  matching Android, where blank restart names only clear
  via vs-previous or id change).
- Tests in `SystemDialogPolicyTests`: same-region
  handshake with a different previous region keeps the
  warning; blank-restart vs-previous clear/keep; blank
  handshake name keeps; changed id clears same-named.

## Verification

Linux sandbox only — UNVERIFIED-ON-APPLE. No Xcode here;
the XCTest has not run. Checks: `swift_balance`
(vectors.py import) on both changed Swift files, a Python
replica of the handshake truth table, trailing-whitespace
scan, post-push readback of every landed file.

## Catch-up

Region-restart host wiring (SessionBridge alert feed,
state ownership, safe-area sheet + badge, localized
strings) from c729; remaining cue seams (groupNotice
freshness, inventoryUnpacked, snapshotShutter, alert,
keywordAlert); l10n; G-708-1/G-702-1; on-device proof.
