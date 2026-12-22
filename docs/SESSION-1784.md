# Session 1784 -- desktop chrome balance/fps feed

CI 2951afd8 (s1783) and 88b7cd86 (c931 wizard):
Lint, Swift Lint and Appetize all
completed/failure (standing class). Android
unchanged at d4f9ded9 (delta 0/0).

Landed the live telemetry feed owed by s1783:

- DesktopChromeRootView gains balanceLinden,
  fps and isPrivacyShieldActive inputs.
  balanceText mirrors Android
  PrivacyShield.formatBalance (Root.kt:751-754,
  PrivacyShield.kt:65-77): masked bullets under
  Privacy Shield, grouped "L$ 4,250" otherwise,
  nil "L$ --", bidi-isolated. Grouping reuses
  ObjectBuySheetLogic.formatLinden; its
  balanceFormatted no-space shape stays the
  buy-sheet form.
- LinkpointApp feeds
  commerceInventoryStore.lindenBalance and
  bridge.sceneDiagnostics?.fps (Int, published
  by the live viewport into
  RenderingSettingsStore). The telemetry
  presentation already gates fps to
  connected-and-positive.
- 2 XCTest: balance text (grouped/zero/nil/
  masked) and fps telemetry gating.

Owed: a live iOS Privacy-Shield-active source
bound at the app root (isPrivacyShieldActive
stays false there) plus the localized
privacy_shield_masked_balance catalog entry,
region maturity feed, sitting-state feed for
toggleSit and dock SIT active state (Android
Root.kt:1346-1362; iOS locomotion flags are
specified-but-unfed), balance/cam-HUD taps,
floater entries, scene adapter/hooks,
on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM;
balance + replica only).
