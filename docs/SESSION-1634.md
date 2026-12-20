# Session 1634 — buy-land validation placeholder convention

CI on 85f0a604 (s1633): simulator sole failure
WorldToolsAndMuteListTests:505 timedOut != confirmed again
(4704 tests, 1 failure; same timing sync-wait seen on
eb5b93b8, untouched by s1633); macOS/device/visionOS still
in progress at audit; 6c71e3d5 macOS+device+simulator
SUCCESS. Guardrails failed at the localization lint step
with exactly 22 errors, all from s1633: the two formatted
buy-land validation keys used `%@` in all 11 locales, but
the catalog convention is `{var}` (748 brace-placeholder
keys; these were the only `%@` keys in the catalog).

Fix: `validation_insufficient_balance` now uses
`{shortfall}` and `validation_missing_group_power` uses
`{group}` in all 11 locales (scoped textual replacement,
key count unchanged); the English fallback templates in
BuyLandValidationLabels match, and interpolate() accepts
the brace tokens first while keeping `%1$@`/`%@` as legacy
fallbacks so a stale template still renders. Test comment
updated. Rendered summaries are unchanged.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified by
swift_balance, catalog JSON parse, and placeholder asserts.
