# Mirror cycle 793 (iOS) — bug-report GitHub-opened status notices

Android `175d781e` localized the bug-report status notices
(`shell_bug_report_opened_github_*`, 13 strings × 11 locales).
The iOS bug-reports sheet still hardcoded the four GitHub-opened
notices it actually shows, in English, in `DiagnosticsViews.swift`.

Landed here, translated to iOS parameters (touch sheet, `@Environment`
locale, typed `L10n.Shell.Diagnostics` keys):

- `shell.diagnostics.opened_github_report_copied` — manual report,
  truncated payload (full report on the clipboard).
- `shell.diagnostics.opened_github_prefilled` — manual report,
  pre-filled issue.
- `shell.diagnostics.opened_github_fingerprint_copied` — per-report
  send, truncated (`{v1}` = report id).
- `shell.diagnostics.opened_github_fingerprint_markdown` — per-report
  send, full Markdown copied (`{v1}` = report id).

All four × 11 locales in `Localizable.xcstrings` (catalog
4679 → 4683), values taken from Android's translations with the
repo name adapted to `Kaleaon/Linkpoint-Apple` and `%1$s` mapped
to the iOS `{v1}` placeholder. Exact-value asserts in
`LocalizedStringsTests`.

Also audited this cycle, no change needed:

- Apple `d6bfac22..f673f8d0` is s1604/s1605 InventoryView
  type-check split + SwiftLint re-indent — iOS-origin compile/lint
  work, nothing to mirror out.
- Android `678987b5` ExtEnvironment cleartext gate is already
  present on iOS: `ExtEnvironmentLlsdCodec.validatedCapabilityURL`
  runs `EndpointSecurityPolicy.requireHttpsOrLoopback` before any
  PUT, loopback allowed only under `.allowLocal`.
- Android's remaining notice strings (endpoint cleared/saved,
  mesh-scan summary, saved-locally variants) have no iOS surface
  yet — queued, not added unwired. The EEP live-region trim half
  of `678987b5` likewise has no iOS equivalent surface audited yet.

UNVERIFIED-ON-APPLE: no Xcode/simulator on this VM; verified by
swift_balance, catalog replica sweep, and exact-value test asserts
for CI/Appetize to execute.
