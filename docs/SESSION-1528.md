# Session 1528 \u2014 localized settings catalog titles + sections

The 25-entry settings search catalog (`MoreHubSearch
.allSettingsItems`) carried verbatim English titles/sections:
More-hub search results displayed them directly, a localized
query could not match a title, and `UnifiedSettingsHubView`
rows were likewise verbatim (only Auto-Replace and the section
headers were localized). Session 1526 left this as the gap.

Audit: 18 of 25 titles and all 6 section titles already had
`shell.app_shell.*` catalog keys; 4 of the remaining 7 titles
had exact-English keys elsewhere (`more_sound_label`,
`shell.connected.voice_moderation`, `shell.help.title`,
`more_developer_settings_label`) whose localizations are
reused. Only payment security, spend guardrails and presence
& auto-reply needed authored translations (machine-quality).

Landed: `SettingsSearchItem.titleKey`/`sectionTitleKey` +
`localizedTitle(in:)`/`localizedSectionTitle(in:)`; search
fields keep the English title/section (English query works in
any locale, mirroring `matches(screen:)`) and add the
localized pair; More-hub result rows show the localized
title; all 24 verbatim `UnifiedSettingsHubView` row titles
resolve through the same keys; locale threaded into
`normalizedTokens`/`matchesSetting` at both hubs (1526
leftover). 7 new `shell.app_shell.*` keys x11 locales, typed
constants + `allKeys`, catalog comment 24 -> 25. Subtitles
remain verbatim English \u2014 next slice.

CI at audit: e6b3c507 Swift/Appetize pending, Lint queued;
972b37d4 Lint FAILURE, Appetize cancelled, Swift queued.

Verification: audit assertions, swift_balance, catalog
parse-parity (pre-existing entries unchanged), replica.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
