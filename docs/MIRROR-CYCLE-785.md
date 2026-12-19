# Mirror cycle 785 (iOS) - MCP clipboard notice localization, LANDED s1597

Lock: s1589 START 2026-12-19 ~10:50 CST, heads.py holds its
BuildStudio/share-picker land (expected a45d5341). Zero push,
heads.py untouched. Landed session 1597 on 51c76142: stage-base blobs for all
three Swift files were byte-identical at the landing head, so
the staged files applied without re-anchoring edits; fragment
merged into Localizable.xcstrings (5 keys x 11 locales).

Audit: Apple 668eb445..a45d5341 (2 ahead/0 behind) = s1587
radar locale/thumbnail UIKit gate/PiP key ratchet + s1588
device/macOS Swift layer/teleport poll - iOS origin, nothing
to mirror in. Android fc7667de..709373c2 (6 ahead/0 behind):
2e47cf01 version roll 2.0.999->2.1.0 + benchmark (Android
versioning, not mirrored), 5e5f7a4b/89b77096 soak diagnostics,
80196c4c spotless, 709373c2 fr apostrophe resource escape
(Android-only), genuine bb13eebb i18n(mcp) clipboard labels
and copy notices (10 keys x 11 locales).

Taken (bounded to surfaces iOS has): McpControlCenterView
credentials section had 4 hardcoded English notices. Staged
5 typed keys in L10n.Shell.Mcp (+allKeys) -
bearer_token_rotated_notice, clipboard_label_bearer_token,
clipboard_label_client_json, clipboard_label_connection_block,
copied_notice - with Android bb13eebb exact values for
ar/de/en/es/fr/it/ja/ko/pt-BR/ru/zh-Hans in
Localizable.xcstrings.fragment.json (merge into the catalog
strings dict at landing; full catalog exceeds contents-API
size so no full copy staged). Android %1$s becomes iOS {label}
placeholder. View resolves label + template in the SwiftUI
environment locale via copiedNotice(labelKey:), so live
language switching applies; touch/single-window/safe-area
parameters unchanged, pasteboard behaviour unchanged.
Wording follows Android exactly: rotated notice drops the
iOS-only "in Keychain" suffix, copy notices use the shared
"<label> copied to clipboard" template. Remaining Android
keys (TLS fingerprint, MCP URL, relay token/notices, public
HTTPS/WSS notices) have no iOS surface yet - queued, not
invented. +1 XCTest in LocalizedStringsTests (existing file,
no pbxproj change).

Verify: swift_balance ([],0) x3 via vectors.py import,
replica 55/55 fragment values vs Android 709373c2 strings,
hardcoded notices absent, no trailing whitespace.
UNVERIFIED-ON-APPLE (no Xcode here).

Landing (when lock clears): copy staged .txt over
Linkpoint/McpControlCenterView.swift,
Linkpoint/LocalizedStrings.swift,
LinkpointTests/LocalizedStringsTests.swift; merge fragment
into Linkpoint/Localizable.xcstrings; docs/MIRROR-CYCLE-785.md
from this note. Re-read fresh head, assert anchors, PATCH.
Catch-up: PiP sample-buffer source; c769 parcel surface,
c770 registry, c774 agentZ/water; @shownames audit; remaining
bb13eebb keys when iOS surfaces exist; on-device.
