# Session 1434 — ObjectBuy ledger card + commerce CI fixes

CI on the two prior heads pinned the next layer exactly:

- `34a1fc17` (s1433): Lint green (G-698-1 reachability
  cleared), SwiftFormat green, SwiftLint strict failed
  with one serious violation — `nesting` at
  `CommerceConfirmationPolicy.swift:98` (`LedgerRow.Kind`
  nested two levels).
- `eed7e113` (cycle 701): Lint green, SwiftFormat failed
  with one `indent` error at
  `CommerceConfirmationPolicy.swift:186` (the overlay
  ternary continuation).

Fixes, semantics unchanged: `LedgerRow.Kind` de-nested to
top-level `CommerceLedgerRowKind` (Equatable + Hashable,
so SwiftUI `ForEach(id:)` and tests can key on it); the
warning-border height is a `let` before the modifier
chain instead of a multiline ternary inside `.frame`.

G-701-1 ledger card: the ObjectBuy sheet's
balance/remaining strip is now the three-row
Amount / Current Balance / Projected Balance card
(Android `CommerceLedgerBreakdownCard`) driven by
`CommerceConfirmationPolicy.ledgerRows(amount: price,
currentBalance: balance)` — signed L$, error rows red,
unknown balance an em dash, never invented. Labels are
catalog keys: new `shell.payment.ledger_amount` and
`shell.payment.projected_balance` in all 11 locales with
typed `L10n.Shell.Payment` accessors; Current Balance
reuses the existing `shell.payment.current_balance`.
The strip's polite status and
`object_buy_balance_strip` identifier are preserved;
each row is a combined VoiceOver element at 44pt with
its own `object_buy_ledger_*` identifier.

UNVERIFIED-ON-APPLE: no Xcode on this VM; SwiftFormat /
SwiftLint strict proof is owed on this head's CI.
