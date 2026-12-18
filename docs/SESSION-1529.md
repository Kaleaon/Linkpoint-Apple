# Session 1529 — localized settings subtitles

Session 1528 localized the 25-entry settings search catalog
titles/sections and left subtitles verbatim English. Audit: no
subtitle had an exact-English catalog key except Auto-Replace
(`shell.auto_replace.enable_subtitle`, reused); the
notifications/connection hub rows show live dynamic subtitles
(`NotificationsConnectionSettingsPolicy`), so their static
catalog subtitles surface only in More-hub search results.

Landed: `SettingsSearchItem.subtitleKey` +
`localizedSubtitle(in:)`; 24 new `shell.app_shell.*_subtitle`
keys x11 locales (machine-quality, no passthroughs), typed
constants + `allKeys`; More-hub result rows show the localized
subtitle; the 22 static `UnifiedSettingsHubView` row subtitles
resolve through the same keys; search fields keep the English
subtitle and add the localized one, and `matchesSetting` now
also folds in the catalog English + localized
title/subtitle/section, so an English query still matches in
the hub after its rows localized (1528 gap).

CI at audit: e4c10738 Lint SUCCESS, Swift/Appetize cancelled
(superseded); f1b11f05 (c755) Swift/Appetize cancelled, Lint
queued; head 8dba2e8b (Stitch #409) pending.

Verification: anchor assertions, swift_balance, catalog
parse-parity (pre-existing entries unchanged), replica.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
