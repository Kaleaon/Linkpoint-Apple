# Mirror cycle 587 (iOS) — inline Buy L$ shortfall actions

Android PR #697, merge
`3fc17cbbb56911b9e271278c52e749f938899e01` (head
`763fd8458c9da40abea530a2dc50f7c7974d19f4`, 4 files
+250/-15), newest substantive landing in
`9997ca2a..3fc17cbb` (also #694 instanced bounds, #695
background audio suspend, #696 legacy normal-map UV0 —
queued). Direct tag `v2.0.0.583` 404 and no workflow run
for the merge head at read time: merged, not verified
shipped.

## Android semantics

The active grid's `buyCurrencyUrl`, validated https via
`BuyLandModalDefaults.validatedHttpsUrl`
(`LoginClient.sanitizeOptionalHttpsUrl`: https only,
non-blank host, no userinfo), is offered inline where a
shortfall blocks checkout: ObjectBuySheet's
insufficient-balance card and below late
`BuyObjectResult.InsufficientBalance` feedback;
LindenPaymentModal below the entry shortfall and below
the confirmation error, including late
`PaymentSubmissionResult.Rejected` with
`InsufficientBalance`. Outlined "Buy L$" button, 48dp
minimum, external-link icon; object-buy confirm stays
disabled while unaffordable; late-error state clears on
edit/submit/balance recovery.

## iOS audit and translation

At Apple `553ac31c`: `buyCurrencyUrl` /
`shouldOfferBuyLinden` code search 0/0. Credited, not
duplicated: `ObjectBuySheetLogic` (cycle 463),
`PaymentValidationResult` / `PaymentModalStep`, and the
balance-sheet Buy L$ button with its hardcoded
secondlife.com URL (correct only on Second Life grids).

`BuyLindenShortfallPolicy` + tests, contract level in
iOS parameters: grid URL only, never a hardcoded
fallback; validation inside the offer; four placements
with distinct accessibility identifiers
(`object_buy_buy_l_button`,
`object_buy_buy_l_button_late`,
`payment_entry_buy_l_button`,
`payment_confirm_buy_l_button`); full-width outlined
button in the single-window sheet's safe area, 44pt
touch height, Dynamic Type, SF Symbol
`arrow.up.right.square`, VoiceOver browser hint;
`openURL` out of app (no WKWebView, no entitlement);
single-flight launch; scene-active return refreshes
balance and re-evaluates, never auto-resubmits.

## Defects not copied

- Offer predicates checking only non-blank, trusting
  callers to have validated.
- Duplicate `object_buy_buy_l_button` tag on both
  object-buy placements.
- Late object-buy error cleared by an unknown balance
  or zero price; payment rejected reason cleared by
  any balance change. Here only a verified balance
  covering the amount clears a shortfall.
- Repeated taps launching repeated browser trips.

## Verification

swift_balance ([],0) policy+tests via vectors.py
import; python replica PASS. UNVERIFIED-ON-APPLE
(no Xcode; Appetize owed).

## Catch-ups

- G-587-1 live wiring: grid model gains
  `buyCurrencyUrl` (base/login), object-buy sheet +
  payment sheet render the offer and drive
  openURL/scenePhase return; balance-sheet button
  adopts the grid URL over the hardcoded constant.
- G-587-2 App Review check on external virtual-
  currency purchase link; Xcode/Appetize verdict.
- Queued: Android #694/#695/#696, #656/#657/#659/#613/
  #619, earlier queues.
