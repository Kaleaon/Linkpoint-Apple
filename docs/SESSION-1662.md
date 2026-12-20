# Session 1662 — land c833 announcement plurals

CI: c2262aeb (s1661) lint-class failures only so far
(Swift Lint, strict, ShellCheck), builds unreported;
28ca9a9e simulator/macOS/guardrails/visionOS failures
are the pre-s1661 set (9 stale tests, 19 localization
passthroughs, vtool load-command space), device still
in progress. Android unchanged at 54183e81.

Landed the c833 iOS stage (Android 9802eb64): 5 counted
chat-announcement plurals x11 locales
(`shell.chat.announce_new_*_latest*`, catalog
4825 -> 4830, pre-existing entries asserted unchanged,
canonical order kept), 5 `L10n.Shell.Chat` keys +
allKeys, `AppLocalization.plural` gains
`stringArguments` (positional order: count, numeric
extras, then strings; existing callers unchanged), and
`ChatAnnouncementPluralLabels` appended to
AccessibleControls.swift. Burst sites wired with a
labels parameter defaulting `.english`:
formatCoalescedChatAnnouncement,
formatCoalescedGroupChatAnnouncement (with/without
group), LiveRegionChatCoalescer init + flush (all-chat,
all-group, mixed). No live caller resolves a locale
yet, so English copy is byte-identical for count != 1
and count == 1 gains Android's singular; conference
formatter awaits an iOS conference coalescer (none
exists). Degradation: blank/raw-key/specifier-carrying
or sender/body-dropping resolutions fall back to
English; placeholder-shaped bodies stay literal.

Verification: fragment 5x11 placeholder audit, catalog
parse + sorted + pre-existing-unchanged asserts,
swift_balance via vectors.py import on every touched
Swift file, no trailing whitespace. UNVERIFIED-ON-APPLE
(Linux sandbox, disk 56 GB, no downloads).
