# Session 1572 — audit-singles batch + c767 guard wiring

CI verdicts: s1571 head 359165ef — simulator 4613 tests / 30
failures (down from 34; the four production fixes held), Lint
workflows + guardrails FAILURE, Swift Lint FAILURE
(pre-existing). Mirror c778 head 8c4211ab — simulator 4619 /
32 (the same 30 plus a flaky teleport-inspector timeout pair),
Lint + guardrails FAILURE. Root cause of the lint/guardrails
failure on both: unreachable-file ratchet 18 > 17, the new
`Linkpoint/GroupNoticeSendGuardPolicy.swift` (c767) not yet
wired into any reachable file.

## Wiring (reachability + the c767 contract)

The composer does exist (`GroupChatView.submitNotice` ->
`SocialChatStore.publishGroupNotice`), contrary to the c767
policy header; `publishGroupNotice` had no disconnected check
at all. Now it consults `GroupNoticeSendGuardPolicy.decision`
(empty subject still falls through to validation, disconnected
returns the reconnecting copy directly, draft preserved by the
sheet), maps a disconnect-race failure carrying that exact
copy back to the reconnecting message via
`failurePresentation`, and the sheet dismisses only through
`shouldDismiss(sendSucceeded:)`.

## Audit singles cleared

- AppLocalization ratchet (3): `Text("\u{00D7}\u{2009}\(count)")`
  and `Text("\(area) m\u{00B2}")` x2 — the scanner's
  literal-only pass skips the backslash escape but leaks the
  hex letters (`D` from `00D7`), so symbol/unit literals read
  as words. Literal `×` / `m²` characters are exempt
  (no letters / exempt unit `m`).
- UiCopyHygiene (2): ParcelInfo read-only notice no longer
  names the internal base build; `shell.gestures.
  create_capability_missing` reworded in all 11 locales to
  drop the `NewFileAgentInventory` capability name.
- TouchTarget (2): Diagnostics status row 32 -> 44pt,
  shared-media face selector button 40 -> 44pt.
- UiFontScale (1): radar Canvas badge now uses
  `.font(UiFontScale.font(basePt: 11, scale: 1))` (Canvas needs
  a Text-returning font modifier) and the raw-font scanner
  exempts that compliant form.

Expected: Lint workflows + guardrails green again, simulator
failures 30 -> ~23. UNVERIFIED-ON-APPLE (Linux sandbox; CI is
the Apple proof). iOS shell only; nothing new to mirror
(Android already carries the guard contract and copy rules).
