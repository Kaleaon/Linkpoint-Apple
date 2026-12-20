# Session 1638 — upload plural specifier fix

CI on 3de8f8e0: simulator and macOS failed
`AppLocalizationTests.testEveryPluralVariantCarriesNumericalSpecifier`
— every `shell.bug_report.upload_*` plural variant landed in
session 1636 used `%1$lld`, which does not contain the `%lld`
substring the test (and Xcode's catalog compile) requires.
87 variants across `upload_sent_many`,
`upload_sent_some_queued`, and `upload_failed_many` (11 locales,
CLDR categories) rewritten `%1$lld` -> `%lld` in
`Localizable.xcstrings`; English fallbacks and the unformatted-
template guard in `BugReportUploadLabels` updated to match.
Rendered text unchanged (`AppLocalization.plural` formats the
single count argument either way; `{queued}` placeholder
untouched). Catalog-wide audit after the change: every plural
variant carries `%lld` (22 positional stringUnit templates
elsewhere keep `%1$lld`/`%2$lld`).

Android delta since cycle 815 (fda2e712 picker loader bound,
744f3da9 ellipsis/cache+bug-report plurals, e2a1a1ba PiP
TalkBack announcement) queued for the mirror cycle; PiP
announcement and cache ellipsis are the wireable candidates.

UNVERIFIED-ON-APPLE (Linux sandbox; swift_balance + catalog
parse only). CI verdict on this commit is the proof.
