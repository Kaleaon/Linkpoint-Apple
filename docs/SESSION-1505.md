# Session 1505 — payment event cue

Date: 2026-12-18 (CST). Base head:
`8913d9695ea5bb5ee7fb6e08546c26e6d6752936` (mirror cycle
742 scenePhase stopAll). CI at that head: Lint
50277838880 SUCCESS, Swift Lint & Format 50277839010
FAILURE, Appetize 50277838923 FAILURE — the
pre-existing SwiftFormat/XCFramework+guardrails layers,
unchanged from cc49c06d (Lint 50277385224 SUCCESS,
Swift 50277385121 / Appetize 50277385131 FAILURE).

## Chunk

Remaining `UiSoundEffect` seams after sessions
1503–1504 and cycle 742: groupNotice (freshness rule
still owed), payment, inventoryUnpacked,
snapshotShutter, alert, keywordAlert. This session
lands the payment seam; the others stay queued.

## What landed

- `UiSoundEventCuePolicy.effectForNewPayment` (pure):
  only a successful, non-zero transaction that appears
  after the silent first-emission seed and was not
  already seen returns `.payment`. The login ledger
  backlog is not news, a failed transfer never sounds
  the payment cue (failure wording belongs to the
  alert seam), and a zero-amount ledger row moved no
  money. Direction does not gate the cue — the effect
  is `payment`, not payment-received — so a confirmed
  outgoing payment and an incoming one both sound it.
- `SessionBridge` transaction-history flow wiring:
  content-derived keys (timestamp / amount / type /
  direction / counterpart / balance-after), because
  the mapped `PaymentTransactionRecord.id` is
  positional (`list.count - index`) and shifts as
  entries prepend. First emission seeds the seen set
  silently (same rule as the s1503 offers cue); one
  cue per emission; settings gate and per-effect
  cooldown stay in `UiInteractionCuePlayer.playEffect`.
  The seen set is bounded: past 1024 keys it is
  intersected with the keys still in the ledger.
  Cue state resets in `clearCoreCaches` (logout).
- One XCTest (`testEventCuePolicyPayment`) covering
  both amount signs cueing and the four silent cases
  (first emission, already seen, failed, zero).

## Verification

Linux sandbox only — UNVERIFIED-ON-APPLE. No Xcode,
no iOS simulator here; the XCTest has not run.
Checks run: `swift_balance` (vectors.py import) on
the three changed Swift files, a Python replica of
the policy truth table, trailing-whitespace scan,
and post-push readback of every landed file.

## Remaining cue seams

groupNotice (needs a freshness rule — fetched old
notices enter the same map), inventoryUnpacked,
snapshotShutter, alert, keywordAlert. Then the l10n
audit, @tplure offer surface, G-702-1, G-715-1
remainder, G-701-1 SellLand, burst #1546, on-device
proof.
