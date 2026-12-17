# Session 1445 — genuine TeleportFailed raises recovery sheet

CI verdicts read this session:

- `efd27bdf` (session 1444): Lint 50050412224 SUCCESS;
  Swift Lint & Format 50050411946 SUCCESS — SwiftFormat
  fixes proven and SwiftLint strict green over the
  squeeze and double-tap Pencil hosts; Appetize
  50050412062 in progress.
- `57a2b7db` (cycle 707): Appetize 50048602911 FAILURE
  final, the known build layers.

Landed (G-692 catch-up): a genuine TeleportFailed now
raises the recovery sheet, not only a pre-check block.

- `TeleportRecoveryPolicy.recoveryCode(forClassifiedReasonCode:)`
  maps the cycle-612 classified codes the sheet can
  honestly retry: `no_response` -> transfer timeout,
  `no_host` -> region unreachable, `region_full` ->
  region full. Access/maturity/payment/cancelled and
  unclassified failures map to nil and keep the
  progress-sheet failure only.
- `TeleportStore.raiseRecoveryForGenuineFailure` raises
  only for a named-region target (retry re-dispatches by
  name with retained coordinates); home/landmark/handle
  targets keep the progress failure until their retry
  verbs exist. The classified message is shown, never a
  raw simulator token.
- Wired at both genuine-failure arrivals: the core
  session transition into `.failed` in
  `applyCoreTeleportSession` (once per transition, a
  dismissed sheet is not re-raised by a repeat emission)
  and the named-region handler failure. The sheet
  attempt follows the in-flight dispatch attempt.
- 3 XCTest: mapping table, core no-response raise +
  no re-raise after dismiss, access-denied raises none.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified
by swift_balance, exact anchors, and CI on the landed
head.

Catch-up: health badge rendering at destination rows;
recovery raise for home/landmark/handle targets when
their retry verbs exist; G-698-1 post-disconnect
sheet+strip; G-693-1 renderer host; G-689-1 inline
transcript; G-694-1 staged-file deletion host;
G-701-1 remainder BuyLand/SellLand; burst #1546.
