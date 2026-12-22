# Session 1787 - Privacy Shield pill + screenshot banner

CI d97d51a4 (s1786) queued/in_progress at session
start; 02e1f386 Lint, Swift Lint and Appetize all
completed/failure (standing class). Android unchanged
at 3781a242 (compare 0/0).

Landed the s1785/s1786-owed header pill and
screenshot banner, mirroring Android
PrivacyShieldBanner.kt / PrivacyShield.kt / Root.kt:

- Catalog shell.privacy_shield.screenshot_banner_* (3)
  and topbar_* (7) x11 verbatim from Android
  strings_shell.xml (6331 -> 6341, pre-existing
  unchanged); typed L10n.Shell.PrivacyShield.* +
  allKeys. Dismiss reuses common.dismiss (Android
  reuses its disconnect dismiss cd).
- PrivacyShieldState.screenshotNoticeVisible
  (transient, never persisted) +
  PrivacyShieldNoticePolicy: banner iff notice &&
  !active, screenshot no-op while active/visible,
  enable/recording clear the notice, header-pill tap
  outcome table (noOp / disabledManual /
  showRecordingLockedNotice).
- PrivacyShieldBannerLabels with per-field English
  degradation; pill state/action label selection by
  recording state.
- PrivacyShieldHeaderPillView (48pt,
  topbar_privacy_shield_pill),
  PrivacyShieldScreenshotBannerView (460 max width,
  enable/dismiss identifiers verbatim Android
  testTags), PrivacyShieldRecordingLockedView.
- LinkpointApp: userDidTakeScreenshotNotification
  feed (after-the-fact, never blocking -- disclosed),
  top overlay pill/banner/locked notice, enable
  writes the shared manual pref, pill tap disables
  manual or shows the locked notice without touching
  the pref, notice cleared on manual-enable/capture.
- 3 XCTest: tap table, notice transitions, label
  selection + degradation.

Owed: effective-visibility consumers
(hover/nameplates/bubbles/location), region
maturity/sitting-state feeds, floater entries/dock
active, wizard coordinator closures, scene
adapter/hooks, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM; balance +
replica + verbatim checks only).
