# Collapsible preset groups in the appearance picker — iOS parity spec (mirror cycle 115)

Target: Linkpoint-Android remote main `c3c5a6e0`
(tree `db5ab016`, parent `6bb511b5`, committed
2026-12-03T22:17:08Z = 16:17:08 CST) — "feat(ui): add
collapsible preset groups to appearance picker —
Introduce expandable sections for theme palettes with
color previews and toggle controls to improve
organization in the appearance settings". The trunk
change: every colour preset group in the appearance
picker starts minimized behind a tappable header
(label, tagline, preview swatches, preset count,
expand/collapse chevron), an Expand all / Minimize
all toggle flips every visible group, and an
always-visible active-preset summary card shows the
active palette even when all groups are minimized.
Trunk source (SHA-verified by recomputing the git
blob hash of the fetched content — the compare
`6bb511b5...c3c5a6e0` is exactly 1 commit, 3 files
+257/−30): `AppearancePicker.kt` (blob `6dcb1fe6…`,
29,427 bytes, +179/−19), `SettingsThemeStyle.kt`
(blob `ba8b27ee…`, 16,943 bytes, +56/−11), test
`SettingsThemeStyleTest.kt` (blob `e2a1a10a…`,
3,608 bytes, +22/−0, 3 `@Test` methods, 1 new).
Tests on the trunk: `SettingsThemeStyleTest` (the
new source-grep test + the 2 pre-existing tests).
Unverified until a device/CI run proves it, on the
trunk as on iOS. Full record:
`docs/MIRROR-CYCLE-115.md`.

## What landed on iOS this cycle (cycle 115)

- `Linkpoint/Theme.swift` (+50) — the preset-group
  helpers iOS did not have: `PaletteFamily.tagline`
  (the five trunk `presetGroupTagline` strings,
  verbatim), `PaletteFamily.presetGroupOrder`
  (Terminal & Neon, Console & Amber, Metal & Jewel,
  Daylight — the trunk `PRESET_GROUP_ORDER`),
  `PaletteFamily.tagName` (snake-case names for the
  accessibility identifiers, matching the trunk
  testTags), and `LinkpointTheme.presetGroupAccent(_:)`
  (the trunk `presetGroupAccent` mapping: All and
  Console & Amber → primary, Terminal & Neon →
  extra `info`, Metal & Jewel → tertiary, Daylight →
  secondary).
- `Linkpoint/AppearanceViews.swift` (+282/−14) — the
  Colour pack section is now collapsible preset
  groups: `@State expandedGroups: Set<PaletteFamily>`
  (empty at first — all groups start minimized),
  `groupsToRender` (all four in trunk order, or the
  single selected family), the "Colour Presets (30)"
  title with an Expand all / Minimize all button
  (44 pt min height), the always-visible
  `ActivePresetSummaryCard` (active palette's five
  token swatches bg / surf / pri / sec / sec2, its
  name, its group label, the expand hint), and one
  `PresetGroupSection` per group — a `DisclosureGroup`
  whose label is the `PresetGroupHeaderStrip`
  (accent mark, label, active-preset badge, tagline,
  minimized preview swatches, "N presets" count
  badge) over the palette rows. `PaletteRow` itself
  is unchanged: a tap still selects and persists
  immediately.
- No new Swift files, so no `project.pbxproj` change
  (live max stays `...60227`).
- `docs/COLLAPSIBLE-PRESET-GROUPS-IOS.md` (this file)
  — the collapsible-groups parity spec (F115/D115/
  O115, test vectors C1–C20).

## Findings (F115)

- **F115.1** — The trunk rule is pinned from the
  fetched blobs: `expandedGroupKeys` starts as
  `emptyList` (all minimized); the header row is
  "Colour Presets (N)" + the expand-all toggle;
  the summary card shows the active palette's five
  tokens; each group header is a 56 dp-min tappable
  button with `stateDescription` Expanded/Minimized;
  the rows appear under `AnimatedVisibility` (fade +
  expand); the header strip gains `expanded`,
  `activePresetName`, `previewColors`; the count
  badge reads "$count presets".
- **F115.2** — iOS had no preset-group helpers at
  all (no tagline, no group accent, no group order)
  and its picker was flat (family filter chips +
  rows, no group headers). Both gaps are closed by
  this cycle's `Theme.swift` additions and the
  `AppearanceViews.swift` restructure.
- **F115.3** — The family counts come from the iOS
  catalogue through the existing family rule
  (light → Daylight; the two named key sets;
  everything else Metal & Jewel): Terminal & Neon
  7, Console & Amber 5, Metal & Jewel 11, Daylight
  7 — 30 total. Computed from `Palettes.swift`,
  not assumed; the vectors re-derive them.
- **F115.4** — The trunk's new test is a
  source-grep test (it reads the two source files
  and asserts markers), not a behaviour test. It
  is transliterated as source pins in `vectors.py`
  R32, with the Swift-side equivalents named
  (C19): `AnimatedVisibility` → `DisclosureGroup`,
  Compose `testTag` → SwiftUI
  `accessibilityIdentifier`, ExpandLess/More icons
  → the `DisclosureGroup`'s native chevron.
- **F115.5** — The trunk commit also wires haptics
  (`CHIP_TAP` on group toggle, expand-all, and
  palette select). iOS has no haptics helper
  anywhere in its tree, so there is nothing to
  call — not mirrored (O115.1).
- **F115.6** — The family filter chips on the trunk
  already used the group accent before this commit
  (not part of this diff). iOS chips still tint
  with the primary when selected — a pre-existing
  gap, not this cycle's target (O115.2).
- **F115.7** — No base-seed touch (U-67 in flight),
  no WORK-QUEUE claim (no shared-core work), no
  macOS code (its own subagent, its own repo).

## Decisions (D115)

- **D115.1** — `DisclosureGroup` is the iOS
  translation of the trunk's custom Surface +
  `AnimatedVisibility` group card: the native
  expand/collapse control, with its own chevron
  and VoiceOver-visible expanded state. No custom
  chevron is drawn and no `AnimatedVisibility`
  replica is built.
- **D115.2** — Expansion is `@State`, never
  persisted: the trunk's `rememberSaveable` state
  survives a sheet re-creation, and so does iOS
  `@State` within the sheet's lifetime; neither
  writes expansion to the account file. Only the
  selected palette persists.
- **D115.3** — The Expand all / Minimize all button
  is 44 pt min height (the iOS touch target), not
  the trunk's 48 dp; the group header keeps the
  trunk's 56 pt min height.
- **D115.4** — Accessibility identifiers use the
  trunk's testTag spellings via `PaletteFamily.tagName`
  (`preset_group_toggle_terminal_neon`, …) so the
  two shells share one identifier vocabulary.
- **D115.5** — The header strip keeps one accent
  dot for every layout pack. The trunk draws
  per-layout decorations (LCARS pill, "::",
  rail bar) — Compose chrome with no iOS
  counterpart in this file; if a layout pass wants
  them, that is O115.4.
- **D115.6** — No haptics (F115.5): a bounded chunk
  does not invent a haptics subsystem to mirror
  three `CHIP_TAP` calls.
- **D115.7** — No new Swift files: the helpers land
  in `Theme.swift` beside `PaletteFamily` and the
  groups land in `AppearanceViews.swift`. No
  pbxproj churn, no new-file wiring to verify.

## Open items (O115)

- **O115.1** — Haptics on group toggle, expand-all,
  and palette select, when iOS gains a haptics
  helper (trunk: `HapticEffect.CHIP_TAP`).
- **O115.2** — Family filter chips tinted with the
  group accent (trunk parity, pre-existing gap).
- **O115.3** — First Xcode build: the sheet renders,
  groups expand/collapse, rows select and persist,
  the summary card follows the active palette.
- **O115.4** — Per-layout header-strip decorations
  (LCARS pill, "::", rail bar) if a layout pass
  wants them (D115.5).
- **O115.5** — Dynamic Type / VoiceOver pass over
  the new groups (first-Xcode-build item).

## Test vectors (C1–C20)

- **C1** — All groups start minimized:
  `expandedGroups` is empty at first; no group
  renders its rows until tapped.
- **C2** — Group order with the All filter is
  Terminal & Neon, Console & Amber, Metal &
  Jewel, Daylight (`presetGroupOrder`).
- **C3** — A single-family filter renders only
  that family (one group, still collapsible).
- **C4** — Family counts: Terminal & Neon 7,
  Console & Amber 5, Metal & Jewel 11, Daylight
  7 — 30 total (`Palettes.all.count`).
- **C5** — The section title reads
  "Colour Presets (30)".
- **C6** — Expand all expands every visible group
  and the button reads "Minimize all"; Minimize
  all collapses them and the button reads
  "Expand all".
- **C7** — The active summary shows the active
  palette's five tokens (bg / surf / pri / sec /
  sec2), "Active: \<name\>", and "\<group label\> ·
  Tap any preset group below to expand".
- **C8** — The group holding the active preset
  shows the active preset's name as a badge in
  its header; other groups show none.
- **C9** — Minimized preview swatches: the active
  group shows the active palette's five tokens;
  every other group shows its first six palettes'
  "pri" tokens.
- **C10** — An expanded group shows no preview
  swatches (`previewColors` is empty while
  expanded).
- **C11** — The count badge reads "N presets":
  "7 presets", "5 presets", "11 presets",
  "7 presets".
- **C12** — Group accents: All → primary,
  Terminal & Neon → extra `info`, Console &
  Amber → primary, Metal & Jewel → tertiary,
  Daylight → secondary.
- **C13** — Taglines verbatim: All "All curated
  colour packs across every preset group",
  Terminal & Neon "High-contrast telemetry,
  phosphor & neon dark themes", Console & Amber
  "LCARS, warm amber, crimson & tactical command
  palettes", Metal & Jewel "Deep jewel tones
  paired with gold, silver, bronze & platinum",
  Daylight "High-legibility paper, aero, civic &
  glacial light themes".
- **C14** — Group header min height 56; Expand
  all / Minimize all min height 44.
- **C15** — Tapping a palette row still selects
  and persists it immediately (`bridge.setPalette`,
  unchanged behaviour).
- **C16** — Group card: expanded → surface
  container, minimized → surface container low;
  border is the group accent at 1.5 pt and 0.72
  alpha when the group holds the active preset
  or is expanded, else the outline variant at
  1 pt.
- **C17** — Identifiers:
  `preset_group_toggle_terminal_neon`,
  `preset_group_toggle_console_amber`,
  `preset_group_toggle_metal_jewel`,
  `preset_group_toggle_daylight`,
  `colour_presets_expand_all_toggle`,
  `colour_presets_active_summary`.
- **C18** — The expand/collapse chevron is the
  `DisclosureGroup`'s own; no custom chevron is
  drawn, and the expanded state is
  VoiceOver-visible without a `stateDescription`.
- **C19** — Trunk test transliteration: the trunk
  test's six source assertions hold in Swift form
  (empty default, `DisclosureGroup`, the three
  identifiers, the native chevron in place of
  ExpandLess/More).
- **C20** — Scope: no haptics (O115.1), no
  base-seed touch, no macOS code, no new Swift
  files (no pbxproj change).
