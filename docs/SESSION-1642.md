# Session 1642 — local-region timeout plurals

Android b6db794e converted `login_local_region_start_timeout`
to CLDR plurals in all 11 locales (the string s1641 had just
landed as a plain catalog entry). This session mirrors it:

- `shell.login.local_region_start_timeout` is now a plural
  variation entry x11, values verbatim from Android
  (`%1$d` -> `%1$lld`); catalog key count unchanged (4764),
  every other entry asserted unchanged.
- `LocalRegionStartFailureLabels.localized(in:)` captures the
  locale; `startTimeoutMessage(seconds:)` resolves the plural
  category via `AppLocalization.plural`, degrading to the
  template path on blank/raw-key results. Hand-built English
  labels render the singular for 1 second.
- XCTest: English singular, localized-en 1/10, localized-de 10.

Also audited: Android 0b4b2cfd logo TalkBack descriptions —
iOS already carries `shell.logo.default_description` /
`shell.logo.full_description` x11 with the same English copy,
so no change. b6db794e skirt/mic/BoM items are Android
test/UI-internal; mic-progress and capture-dialog remainders
stay queued. CI at audit: 572a4d6f lint/strict/ShellCheck
failure (known debt), builds unreported; 6d3efa33 guardrails
+ visionOS failure, simulator/macOS/device in progress.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
