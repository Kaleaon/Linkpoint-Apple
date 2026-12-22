# Session 1785 - live Privacy Shield source + masked balance catalog

CI 523c6ebd (s1784) and 2951afd8 (s1783): Lint,
Swift Lint and Appetize all completed/failure
(standing class). Android d4f9ded9..610a3260 ahead 1
(MeshAssetIntegrityScannerPanel extraction only), no
iOS contract.

Landed the s1784-owed live shield feed:

- PrivacyShieldState in AccessibleControls.swift,
  mirroring Android PrivacyShieldState: persisted
  manual toggle (Prefs privacy_shield_manual_enabled,
  default false) OR live screen-recording state,
  never persisted. Screenshot-notice banner and the
  effective-visibility gates stay owed (no iOS
  consumers yet).
- LinkpointApp honours the manual pref via
  @AppStorage and feeds live UIScreen.isCaptured
  (capturedDidChangeNotification observer, same
  source SpokenReadoutCoordinator reads) into
  DesktopChromeRootView.isPrivacyShieldActive, so
  the desktop-chrome balance masks while recording
  or manually shielded. The manual toggle surface
  itself is still owed.
- Catalog shell.privacy_shield.masked_balance x11
  (6327 -> 6328, pre-existing unchanged): Android
  privacy_shield_masked_balance is
  translatable=false and absent from all 10 locale
  files, so every locale carries "L$ \u2022\u2022\u2022\u2022"
  verbatim. Typed L10n.Shell.PrivacyShield
  .maskedBalance + allKeys;
  PrivacyShieldMaskedBalanceLabels degrades blank/
  raw-key results to the bullet form, and
  balanceText now resolves it in-locale.
- 2 XCTest: isActive table + manual key, masked
  label degradation.

Owed: manual toggle surface, screenshot banner,
effective-visibility consumers, region maturity
feed, sitting-state feed, floater entries/dock
active, wizard app-root, scene adapter/hooks,
on-device. UNVERIFIED-ON-APPLE (no Xcode on this
VM; balance + replica + verbatim checks only).
