# Session 1532 — @fartouch blocked-touch notice localized

Session 1531 wired the touch-reach seam with the cycle-754
notice wording verbatim, pending catalog keys. This session
closes that: the notice now resolves through the catalog in
the host's locale, like every other RLVa blocked-action
notice (sessions 1490/1518 pattern).

- New key `shell.rlva.far_touch_blocked_notice`
  ("Touch is blocked by RLVa beyond {distance} m.") in all
  11 locales, machine-quality, no English passthroughs;
  catalog 4613 -> 4614 keys, pre-existing entries
  parse-unchanged.
- Typed constant `L10n.Shell.Rlva.farTouchBlockedNotice`
  plus its `allKeys` entry.
- `farTouchBlockedNotice` gains `locale: Locale? = nil`:
  with a locale the catalog string formats the limit (one
  decimal, as shipped) into `{distance}`; without one the
  exact English from `SharedMediaTouchNoticePolicy` stands,
  so non-UI callers and existing tests keep their text. The
  limit is always known on this path (an unset limit never
  blocks), so the distance-free shared-media wording needs
  no key here; that core policy stays pure Foundation.
- Both host call sites (quick-touch dispatch, pick-card /
  desktop-menu Touch gate) pass their environment locale.

CI at audit: 00f6cbb2 (1531) Lint-workflows FAILURE,
Appetize cancelled, Swift queued; 070b9eea (1530) Lint
SUCCESS, Swift/Appetize cancelled (superseded). Head had
moved to Stitch #404 (4747d5d4) before this session.

Verification: anchor assertions, swift_balance, catalog
parity + pre-existing-unchanged replica. UNVERIFIED-ON-APPLE
(Linux, no Xcode).
