# Mirror cycle 622 — iOS leg (origin platform)

Origin range `9f61b26b..75c04208` (62 commits, ahead 62 / behind 0):
three substantive Stitch merges — PR #194 `032a5d62` More Hub routing
unified across SessionShellHost/DockedSessionHost with capability-gated
docked tool hosts (areaSearch/objects/blocked routes, interactive Photo
Tools / Material Editor hosts); PR #213 `d9ee55e7` unified Settings hub
(18 SettingsDestination cases, Cycle 545 notifications/connection split
wired, duplicate social views consolidated); PR #209 `01640086`
localization linter hardened to 100% catalog validation, legacy Android
keys pruned, top 15 SwiftUI views migrated to typed L10n (en/fr/ja),
hardcoded-literal ratchet added — plus s1311 `75c04208` test-only
AccessibleHeading/AccessibleTextField audit fixes. Nothing shipped to
Joe from this range; Appetize 49553710815 on 75c04208 was still in
progress and Swift Lint & Format 49553710848 failed (generic
annotations) at survey time.

Defect found in the origin landing (G-621-1 follow-through): PR #194
changed `DockedSessionHost.panelBuilders` to a multiline signature with
extra parameters, but DockedPanelWiringAuditTests still searched for
the old one-line `panelBuilders(session: ConnectedSession)` needle, so
the extractor XCTFailed and returned no ids — every registry/migrated/
legacy assertion then reported all panels unwired. Fixed the needle to
`static func panelBuilders(`. Replica at parent: 35 wired builder ids,
all 28 migrated ids wired, no unwired legacy registry panels.

UNVERIFIED-ON-APPLE (no Xcode; Appetize verdict owed on the landing).
Gaps: G-622-1 Appetize/SwiftFormat verdict + remaining runtime layers
(localization ratchet after #209, ChatLogStore importFailed);
G-622-2 on-device docked-panel proof.
