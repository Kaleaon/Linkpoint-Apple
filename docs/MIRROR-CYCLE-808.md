# Mirror cycle 808 (iOS) - buy-land validation labels (partial land)

Android a9d51b36 localized buy-land validation reasons
(11 commerce_buy_land_validation_* keys x11 +
validationSummary wired at 3 call sites). Landed in session
1633 the nine reasons the iOS buy-land sheet can actually
derive, adapted to shell.buy_land.validation_* (values
verbatim Android x11):

- BuyLandValidationReason.derive(...) in
  BuyLandCovenantPurchaseErrorPolicy.swift: sheet-top-to-bottom
  precedence (not-for-sale, restricted buyer, negative price,
  balance unavailable, insufficient balance with formatted
  shortfall, no eligible group, missing land-deed power with
  group name, covenant not loaded, covenant not accepted).
  A zero price is a legitimate free parcel: balance checks
  only apply above zero.
- BuyLandValidationLabels + localized(in:) via typed
  L10n.Shell.BuyLandValidation keys; blank/raw-key catalog
  values degrade to English, missing %@ never traps.
- BuyLandSheetView: validation banner (icon + text, polite
  VoiceOver status) in the bottom safe area above the action
  bar, and submit now gates on validationReason == .valid
  (previously balance-unavailable / not-for-sale / restricted
  buyer did not block inside the sheet). selfId is passed in
  from ParcelInfoView for the authorized-buyer check.

Still queued, no iOS surface (staged fragment retained):
no_parcel (sheet always has a parcel) and pass_not_enabled
(no access-pass purchase surface).

UNVERIFIED-ON-APPLE (no Xcode on this VM).
