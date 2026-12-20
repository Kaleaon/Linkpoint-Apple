# Session 1643 — CI failure fixes (timeout plurals, es cognate)

CI verdicts read this session:

- `6d3efa33`: simulator, macOS and device builds SUCCESS;
  guardrails/visionOS/lint/strict/ShellCheck FAILURE.
- `572a4d6f`: lint/strict/ShellCheck FAILURE, builds unreported.
- `1a18c4e5` (s1642 timeout plurals): simulator FAILURE — every
  failure annotation is `AppLocalizationTests:510`
  `testEveryPluralVariantCarriesNumericalSpecifier` on
  `shell.login.local_region_start_timeout` plural variants
  carrying `%1$lld`, which lacks the required `%lld` substring
  (same class as the s1638 upload plurals). Guardrails FAILURE
  with exactly one localization-lint error:
  `shell.bug_report.manual_general` (es) is an unallowlisted
  English passthrough. macOS/device were still in progress.
- `88658392` (mirror c819): checks queued at audit.

## Fixes

- Catalog: the 29 plural variants of
  `shell.login.local_region_start_timeout` (x11 locales) now
  carry `%lld` instead of `%1$lld`, scoped textually to that
  entry; all other 4767 entries asserted unchanged, 4768 keys.
  Rendered copy is identical (single numeric argument).
- `LocalRegionStartFailureLabels.english` fallback template and
  its doc comment match (`%lld`); the interpolation token list
  still accepts `%1$lld` for hand-built templates.
- Allowlist: Spanish "General" is the correct cognate for
  `shell.bug_report.manual_general` (Android verbatim), added
  to `perLocale.es` in
  `scripts/localization-passthrough-allowlist.json` (sorted;
  global and other locales asserted unchanged) rather than
  inventing a divergent translation.

## Verification

Catalog JSON parse; 0 plural variants without `%lld` across
the whole catalog; only the timeout entry changed;
`swift_balance` delta 0 via vectors.py import; replica
timeout rendering 1/10/0 seconds. UNVERIFIED-ON-APPLE —
simulator/guardrails verdicts on this commit are next
session's first check.
