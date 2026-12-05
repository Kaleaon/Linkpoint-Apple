# Mirror cycle 152 — Android D219 canonical layout display names (iOS)

Target: Linkpoint-Android remote main
`8a5f81cc4378b427c7f1da1724f3bc825fbd562e` (tree `744ae155`,
parent `d2b69dcfc6bad879376b6162e8d2c45f499ee256`), "feat(theme):
canonical layout display names per design D219 (W10)" (5 files,
+23/−7). Secondary item: parent `d2b69dcf`, "fix(ci): align
BugReport markdown test with shipped toMarkdown format". No base
work — both items are shell-side; no WORK-QUEUE claim,
base-seed untouched (U-67 in flight).

## What landed (iOS shell)

1. **D219 display names** (`Linkpoint/Theme.swift`) — the LCARS
   pack's display name is now "LCARS" (was "Sweep Console") and
   the Rule & Rail pack's is now "Art Deco" (was "Rule & Rail").
   Keys (`lcars`, `rule_rail`) are stable identifiers and
   unchanged, exactly as on Android. The picker UI
   (`AppearanceViews.swift`) reads `pack.name`, so the new names
   flow to the layout-pack tiles with no picker change. The
   other six packs keep their names (Polished / Glass, Terminal,
   Metro, Press, Orbital HUD, Compact Dock). No in-code comment
   named the old display names outside `Theme.swift` itself, so
   no other Swift file changed.
2. **Test pin** (`LinkpointTests/DiagnosticsAndShellTests.swift`)
   — `testLayoutDisplayNamesFollowDesignD219CanonicalNames`
   mirrors Android's
   `ThemeAndLayoutTest.layoutDisplayNamesFollowDesignD219CanonicalNames`:
   LCARS/lcars, Art Deco/rule_rail, Terminal, Metro, the other
   four names, and an explicit assert that neither "Sweep
   Console" nor "Rule & Rail" survives in the table.

## Pip-Boy resolution (explicit)

"Pip-Boy" appears in the D219 commit message and test comment
as one of the canonical JSON short forms (Metro, Pip-Boy,
Terminal, LCARS), but NO pack in Android's `LayoutPacks.kt` at
`8a5f81cc` is named "Pip-Boy", and the Android test pins only
LCARS / Art Deco / Terminal / Metro. In the design repo,
"Pip-Boy" is the 10th layout pack (key `pipboy`, "Pip-Boy Wrist
Terminal", D159, TABS nav) plus the "Pip-Boy Phosphor" Ktheme
palette (D158). It is in neither the Android nor the iOS
8-pack table, so there is NO iOS Pip-Boy rename to make. This
is a recorded parity gap (design has 10+ layout variations;
the apps carry 8), not a silent omission. Note: the design
repo also carries a separate design-only `art_deco` layout key
(LAYOUT-PACKS-IOS.md D-LAY-1) — the iOS `rule_rail` pack's
*display name* is now "Art Deco" per D219/Android, but its key
stays `rule_rail`; the design `art_deco` layout itself remains
unmirrored.

## Diagnostics (secondary item — checked, NOT changed)

Android `d2b69dcf` aligns a test with the shipped
`BugReportFormatter.toMarkdown`: the shipped format renders
one combined `## 3D Scene & Snapshot Attachments` section with
a `3D Scene Scope: N drawn / M scene objects captured` line
(verified from `BugReportModels.kt` at `d2b69dcf`, lines
582/584 — the brief's quote is accurate); the test had pinned
a never-emitted `## Attached 3D Viewport Snapshot` heading.
The iOS surface is DIFFERENT: `AutoBugReporter.markdown(for:)`
is a smaller SCHEMA-V1 export (Detail / Log Tail / Context
only) with no 3D scene section at all, and no iOS test pins a
3D snapshot heading. Nothing to align — changing nothing is
the correct mirror. The iOS 3D-scene markdown section itself
is still a gap (no scene surface on iOS yet).

## What did NOT land (scope guard)

- The `modifier-first lint` / CI halves of the Android commits
  have no Swift analogue — nothing to mirror.
- No new layout pack: `pipboy` (and `swiss` / `brutalist` /
  `skeuomorph`, D163) stay design-only until a platform lands
  them; this cycle renames only.
- No diagnostics change (see above).

## Verification

- Swift balance scan clean on `Theme.swift` and
  `DiagnosticsAndShellTests.swift` (vectors R57iT).
- Vectors R57iT tree-mode + R57iL --landed (see vectors.py).
- No Xcode compile on this VM — Apple proof pending.

## Push

- Code commit: local `e1c58184dd4ba6888291ffa6670d94f792ba2db0`
  → remote `acddff06aa2664292a7fdf5346c67f0192f8837d`
  (tree `403f916a59d8c48958b380abd35bbb21f86ebad0`, verified
  remote tree == local tree; parent remote `d0e487b4`).
- Record commit: local `7bff573625b7858c76981731ac2e68f026381ed6`
  → remote `22f0d89ad1d5097dccd57e535b3dd0c2b00428bd`
  (tree `b692721366aaf71262a007720e1673c2362cf979`, verified
  remote tree == local tree; parent remote `acddff06`).
- Parent: local `859d6f1` (cycle-151 follow-up) / remote
  `d0e487b4` (re-read immediately before pushing).
