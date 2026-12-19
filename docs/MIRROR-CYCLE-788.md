# Mirror cycle 788 (iOS) - EEP slider + local-region entity l10n, LANDED s1598

Lock: s1596 START 2026-12-19 ~13:10 CST, heads.py claimed by
s1596 fetch. Zero push, heads.py untouched. Landed session 1598 on 83e2817b (after c785):
EepEditorDrawerView/LocalRegionView stage-base blobs were
byte-identical at the landing head; LocalizedStrings/tests
insertions re-applied onto the c785 head, fragment merged
into Localizable.xcstrings (29 keys x 11 locales).

Audit: Apple 54d5b3e8..d7c973d4 (2) = s1594/s1595 hostLifecycle
AnyView stages/chat-drop compile fixes, iOS origin, contract
out only (type-checker stage splitting; no Android surface).
Android 95c03b42..5cea9ecc (1): genuine 5cea9ecc i18n(eep,
settings) 34 keys x 11 locales.

Taken (wired iOS surfaces only, 29 keys): EepEditorDrawerView
had 26 hardcoded English slider labels + hardcoded "N hrs";
staged shell.ui.eep_slider_* typed keys in L10n.Shell.Ui
(+allKeys) resolved via .localized(in: locale), day-length
hours via AppLocalization {hours} placeholder (Android %1$d).
LocalRegionView TimedCopyButton subjects "login URL"/"invite
code" -> shell.local_region.entity_login_url/entity_invite_code
in L10n.Shell.LocalRegion (+allKeys), .localized(in: locale).
Values exact Android 5cea9ecc ar/de/en/es/fr/it/ja/ko/pt-BR/
ru/zh-Hans in Localizable.xcstrings.fragment.json. Touch/
single-window/safe-area parameters unchanged; slider ranges,
draft/preview behaviour, pasteboard behaviour unchanged.
+5 XCTest asserts in LocalizedStringsTests (existing file,
no pbxproj change).
Not taken: world_eep_slider_time_of_day_scrub/day_length
already localized (shell.ui.time_of_day_scrub/day_length);
3 settings_local_region_clipboard_* labels have no iOS
pasteboard-label surface (TimedCopyButton sets no label) -
queued, not invented/unwired.

Verify: swift_balance ([],0) x4 via vectors.py import,
replica 319/319 fragment values vs Android 5cea9ecc strings,
hardcoded labels/hrs absent, 26 localized slider refs, no
trailing whitespace. UNVERIFIED-ON-APPLE (no Xcode here).

Landing (when lock clears): copy staged .txt over
Linkpoint/EepEditorDrawerView.swift, Linkpoint/LocalRegionView.swift,
Linkpoint/LocalizedStrings.swift, LinkpointTests/LocalizedStringsTests.swift
(re-anchored if c785/s1596 landed); merge fragment into
Linkpoint/Localizable.xcstrings strings dict;
docs/MIRROR-CYCLE-788.md from this note. Re-read fresh head,
assert anchors, PATCH.
Catch-up: c785 MCP clipboard l10n stage; 3 local-region
clipboard labels when pasteboard-label surface exists;
appearance-bake sync epoch when iOS scheduler exists; PiP
sample-buffer; c769/c770/c774; @shownames audit; on-device.
