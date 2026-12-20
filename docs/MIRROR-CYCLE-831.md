# Mirror cycle 831 (iOS) — transaction receipt i18n

Apple baffc1eb..855beeec is s1658's transcript slice,
already landed here (not re-landed). Android
a1be594d..d3a5be0e (+b5e0d8df mid-leg) is grid-console
download-export errors plus placeholder-escape fixes:
the export strings name Android MediaStore/Downloads,
which have no iOS equivalent (sandbox + share sheet), so
they are not copied; the escape fix confirms the literal
rendering already used by iOS label structs.

Landed the queued Android fa17743b receipt facet: the
eight `transactions_receipt_*` keys in
`Localizable.xcstrings` as `transactions.receipt_*`
(Android translations verbatim x11, `%1$s`->`%1$@`,
pt-rBR->pt-BR, zh-rCN->zh-Hans), typed
`L10n.Transactions.receipt*` accessors + allKeys, and
`SharedStateSimStatsPolicy.ReceiptLabels` wired into
`formatReceiptText` with English defaults, so existing
callers and tests are unchanged; live receipt call sites
pass `localized(in:)` in the in-app locale when they
adopt labels (no fake caller). The balance argument
keeps the iOS `L$ <n>` rendering inside the template.

Degradation follows cycles 822/830: blank/raw-key/
stray-`%`/placeholder-missing-or-duplicated/control
templates fall back to English per field; rendering is
single-pass literal substitution. Android's
String.format placeholder-less drop is not copied.

Remaining queued: graphics backend/shadow summaries
(540193f7, OpenGL ES wording needs Metal translation),
local-grid status (fa17743b remainder), SharedMedia
refactor, grid-console export (iOS share-sheet form),
live strip/transcript/receipt label adoption, macOS
facets (staged gate).

UNVERIFIED-ON-APPLE (no Xcode here; CI is the proof).
