# Mirror cycle 77 — L$ payment modal (iOS leg) — RECOVERED + LANDED 2026-12-02 ~16:30 CST

Target: L$ confirmed payment modal, mirror of Android Merge PR #3
(`a5a82c21`, 2026-12-02T20:56:51Z, "feat(payments): add confirmed L$
payment modal, PayPriceReply support, and tappable balance notices").
Reference: official viewer `llfloaterpay.cpp` / `llpayinfo.h`.

## Recovery note

The cycle-77 iOS leg was killed ~15:44 CST with no final response and
nothing pushed. Its work was recovered from the local tree in
`~/workspace/linkpoint-apple` (HEAD `77d3b0a`) and pushed by the
cycle-78 iOS leg as this commit. Recovery committed ONLY the payment
files/hunks, after reviewing each hunk with `git diff`:

- NEW `Linkpoint/LindenPaymentModal.swift` (943 lines)
- NEW `docs/PAYMENTS-IOS.md` (parity spec, F77.1–F77.10, D77.1–D77.10)
- `Linkpoint/LinkpointApp.swift` — payment hunks only (balance button,
  balance sheet mount, payment sheet mount on `bridge.paymentTarget`)
- `Linkpoint/SessionBridge.swift` — payment hunks only (`lindenBalance`,
  `paymentNotices`, `paymentTarget`, `selfId`, `openPaymentModal` /
  `dismissPaymentModal`, `refreshLindenBalance`,
  `requestObjectPayPrice` (`.pendingCoreVerb`), `paymentOwnerName`
  (nil), `submitConfirmedPayment` (`.transferGated`),
  `clearPaymentState` on login/logout)
- `Linkpoint/TextModeView.swift` — payment hunks only (local
  `paymentTarget`, Pay button per object row, full-id-gated)
- `Linkpoint.xcodeproj/project.pbxproj` — ids `...6014B` / `...6014C`
  for LindenPaymentModal.swift only (live max `...6014C`)

LEFT UNCOMMITTED (not leg output — pre-existing staged pieces, do not
sweep into this commit): `Linkpoint/PhotoTools.swift`,
`Linkpoint/PhotoToolsView.swift`, `Linkpoint/Poser.swift`,
`Linkpoint/PoserView.swift`, `docs/PHOTO-STUDIO-IOS.md`,
`docs/MIRROR-CYCLE-53.md` (the staged cycle-53 photo-studio record,
mtime ~00:08 CST — NOT the cycle-77 record). All four modified files'
diffs were payment-only, so no hunk-splitting was needed.

## What landed

- `LindenPaymentModal.swift` — Swift model (`PaymentTarget`,
  `ObjectPayPrice`, `PaymentValidationResult`, `PaymentValidator`,
  `PaymentDirection`, `PaymentStatus`, `PaymentNotice`,
  `PaymentSubmissionResult`, `PaymentPayPriceOutcome`,
  `LindenPaymentModalDefaults`), `LindenPaymentView` confirmed-payment
  sheet (ENTRY → CONFIRM) and `BalanceAndPaymentsView` balance +
  notices sheet. Presets: resident [1, 5, 10, 20]; object presets
  from PayPriceReply with PAY_HIDE (-1) / PAY_DEFAULT (-2) rules.
- Balance validation order (trunk `PaymentValidator.validate`):
  self-transfer → object payability → amount null/invalid → balance
  null → over-balance → Valid.
- Live transfers are Joe-gated: `submitConfirmedPayment` returns
  `.transferGated` and NEVER calls the base's `payResident` /
  `payObject` / `transferMoney`. No `MoneyTransferRequest` is sent
  from this shell.
- PayPriceReply (Low 162) / RequestPayPrice (Low 161) /
  MoneyTransferRequest (Low 311) / MoneyBalanceRequest (Low 313).
  The base has no `requestObjectPayPrice` verb yet (O-PAY-1), so the
  sheet shows the honest load-failed state with a retry.

## Verification (recovery leg)

- `iOS vectors.py` is MID-REWRITE by the interrupted leg (ends at the
  `fetch_android_blob` helper; 19 top-level defs, no `__main__` block)
  — NOT touched, NOT run.
- Swift balance on the committed files: LindenPaymentModal.swift
  `{`179/`}`179, `(`318/`)`318, `[`10/`]`10 (string/comment-stripped);
  added-only hunks in the three edited files 26/26 braces, 38/38
  parens, 3/3 brackets. SessionBridge.swift's whole-file imbalance
  is pre-existing (identical at HEAD, before the payment hunks).
- pbxproj referential validation: `...6014B` (BuildFile) /
  `...6014C` (FileReference) each defined and referenced; every
  BuildFile fileRef has a definition; LindenPaymentModal.swift is in
  the group children and the Sources build phase.
- See `docs/PAYMENTS-IOS.md` for the full findings (F77.1–F77.10),
  decisions (D77.1–D77.10), base follow-ups (O-PAY-1/2/3) and
  first-Xcode-build items (T77.1–T77.4).

## Still open

- No live transfer leg (Joe-gated); no PayPriceReply leg (base verb
  missing, O-PAY-1); no notices feed (base missing); no People/profile
  entry (no iOS view, O-PAY-3); first Xcode build; Simulator/device
  login; renderer remainder.
- Trunk test contradiction (F77.5, coordinator's attention):
  `LindenPaymentModalTest` asserts WorldActionSheet contains no
  `session.payObject(` — but committed WorldActionSheet.kt :502 still
  calls it inside the `showPay` inline drawer. iOS does NOT copy this.
