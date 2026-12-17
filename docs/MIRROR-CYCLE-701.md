# Mirror cycle 701 (iOS): LindenPayment confirmation adoption

Origin deltas are internal, nothing new to mirror:

- Android 896ee84b..084bb47d: one commit, sync-branch
  workflow assembly split (CI only).
- Apple 73af03a0..3920a63f: session 1432 c697 conformance
  fix (SwiftFormat + catalog keys), already iOS.

So this leg advances the G-700-1 remainder: adopt the
cycle-700 commerce-confirmation contract in the next
existing iOS commerce surface, `LindenPaymentView`
(BuyLand/SellLand iOS surfaces do not exist yet).

## iOS translation

- Two-step flow, iOS parameters: amount entry is not a
  confirmation, so it keeps the ordinary sheet swipe;
  the confirm step is the irreversible L$ surface, so
  swipe-down (the iOS backdrop analogue) never dismisses
  it and the 2pt warning top border shows. Leaving the
  confirm step is the explicit Close/Back tap; submit is
  synchronous in this shell, so there is no in-flight
  submitting state to gate.
- `CommerceConfirmationPolicy.dismissal` gains
  `isConfirmation` (default true, so ObjectBuy is
  unchanged); the host modifier takes the same flag and
  only draws the warning border on the confirmation step.
- Confirm summary now itemizes Amount / Current Balance /
  Projected Balance with signed L$ formatting from the
  policy (`-L$ X` when the payment overdraws, unknown
  balance stays `L$ —`); the current-balance label reuses
  the existing `shell.payment.current_balance` catalog
  key, no new literals.

## Verification

UNVERIFIED-ON-APPLE (no Xcode on this VM): swift_balance
via vectors.py import, Python replica of the dismissal
vectors, tree readback after push. Swipe-dismiss and
VoiceOver behaviour on a simulator/device are still owed.

## Catch-up

- G-701-1: BuyLand/SellLand adoption when those iOS
  surfaces land; full ledger card on ObjectBuy (needs
  Amount/Projected catalog keys in 11 locales); Escape
  host wiring; Xcode run.
- G-699-1, G-698-1 remainder, PR #1252 (cockpit
  drag-drop/stylus) and PR #1546 (reconnect preservation)
  iOS analogues remain open.
