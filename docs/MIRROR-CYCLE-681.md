# Mirror cycle 681 (iOS)

Origin: Android `19c87d5a..ba6ec021` (68 commits; PRs
#1164-#1245). Apple `514dde99..dc303ceb` was already on iOS
(PR #233 base write verbs, PR #260 spatial audio, Revyl
recipe) — nothing copied from it.

Mirrored slice: Android PR #1245 per-account L$ spend
guardrails, pure half.

- `LindenSpendGuardrailPolicy.swift`: `SpendGuardrailMode`
  (soft warning / hard block, Android wire names),
  `LindenSpendGuardrailConfig` (daily cap, single-payment
  threshold, duplicate window; clamping and the same JSON
  keys Android persists), `SpendGuardrailEvaluation`, and
  `LindenSpendGuardrailEvaluator` (today's outgoing outflow
  excluding failed/incoming/other-day notices, rapid
  duplicate detection by UUID or case-insensitive name,
  daily-cap strict-greater and single-threshold inclusive
  semantics, Int32 saturation matching Android `Int`).
- `LindenPaymentModalDefaults.spendGuardrailEvaluation`
  delegates to the evaluator so the policy has a live
  caller in the payment-sheet defaults.
- 6 XCTest cases mirroring the Android contract.

Queued (G-681-1): touch payment-sheet binding (warning
banner, explicit-confirmation step, hard-block state),
per-account config persistence/settings UI, local L$ ledger
store; CI/Appetize verdicts on this head. Rest of the
Android burst (haptics, Offline Companion Hub, radar/group
sort, presence autoresponse, beacons, Build Studio strips)
remains queued parity. UNVERIFIED-ON-APPLE: no Xcode here;
swift_balance + python replica only.
