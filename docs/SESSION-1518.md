# Session 1518 — @tplure offer surface

`canAcceptTeleportLure` and the decision's
`lureAcceptBlocked` had no host consumer: a lure
under `@tplure=n` still showed a live Accept button
in both offer surfaces. This slice wires the gate
the same way the other RLVa notices were wired
(sessions 1473-1491).

- `RlvaUiGateDecision.teleportLureBlockedNoticeKey`
  + string form (optional locale; exact English
  without one), per-sender `@tplure:<uuid>=add`
  exception honoured, nil while RLVa is disabled.
- New catalog key `shell.rlva.teleport_lure_blocked_notice`,
  all 11 locales (machine-quality, native review
  owed, `(@tplure)` literal), typed constant +
  `allKeys` entry; pre-existing catalog entries
  unchanged (parse compare).
- Hosts: `PendingOffersBannerView` and the
  notification drawer's offer card show the notice
  and disable Accept for a blocked `.lure`;
  Decline stays available. Teleport requests are
  not lures (accepting one sends a lure) and are
  never gated. The drawer row gains the commerce
  store + locale environments the app root already
  injects into every scene.
- 1 XCTest: disabled/enabled/exception/lifted,
  decision flag, key + locale forms.

CI at session start: s1517 head c7f28020 runs
pending; 3b0d640e runs cancelled (superseded);
Stitch #351 landed baa8582d during the session.
Prior pattern Lint SUCCESS, Swift / Appetize
FAILURE on pre-existing layers.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance
+ catalog parse/parity replica only.
