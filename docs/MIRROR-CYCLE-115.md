# Mirror cycle 115 — iOS leg — collapsible preset groups in the appearance picker

Target: Linkpoint-Android remote main `c3c5a6e0`
(tree `db5ab016`, parent `6bb511b5`, committed
2026-12-03T22:17:08Z = 16:17:08 CST) — "feat(ui):
add collapsible preset groups to appearance picker".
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
trunk as on iOS. Full parity spec:
`docs/COLLAPSIBLE-PRESET-GROUPS-IOS.md`.

## Push

- Parent (cycle-112 head): `ba41fae7` (local HEAD
  `20dcd14`, tree `af099274`)
- Code: `8cf063d2f18fabb5740ef89a3c229238625117c6` (local
  `0d8cbd3a18be7f20c80db18ff226b8eeccf7ca50`, tree
  `d1f19567e0bd7cf9796290fde9356eaf068cbe94`)
- Record: `19fb9014ea1e7a63ecc78961cd30781f4accc56d` (local
  `58dcf2fb903f02ef1d8403159ffe49079cfb5a6d`, tree
  `535fe2744418bf450bfdf1e07a389761e7e2f472`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/Theme.swift` (+50) — `PaletteFamily.tagline`
  (five trunk taglines, verbatim),
  `PaletteFamily.presetGroupOrder` (Terminal & Neon,
  Console & Amber, Metal & Jewel, Daylight),
  `PaletteFamily.tagName` (snake-case names for the
  identifiers), `LinkpointTheme.presetGroupAccent(_:)`
  (All/Console & Amber → primary, Terminal & Neon →
  extra `info`, Metal & Jewel → tertiary, Daylight →
  secondary).
- `Linkpoint/AppearanceViews.swift` (+282/−14) — the
  Colour pack section is now collapsible preset
  groups: `@State expandedGroups` (empty at first),
  `groupsToRender`, "Colour Presets (30)" title with
  the Expand all / Minimize all button (44 pt),
  `ActivePresetSummaryCard`, and one
  `PresetGroupSection` (`DisclosureGroup` +
  `PresetGroupHeaderStrip`) per group. `PaletteRow`
  unchanged.
- No new Swift files — no `project.pbxproj` change
  (live max stays `...60227`).
- `docs/COLLAPSIBLE-PRESET-GROUPS-IOS.md` (NEW) —
  the collapsible-groups parity spec (F115/D115/
  O115, test vectors C1–C20).
- `docs/MIRROR-CYCLE-115.md` (this file) — the cycle
  record.
- `vectors.py` (Apple goal hidden_files, extended in
  place — not a repo file) — R32: target commit pin,
  trunk blob pins, trunk rule pins (empty default,
  AnimatedVisibility, testTags, ExpandLess/More,
  taglines, accent mapping, group order, preview
  rule), the trunk test transliterated + the
  consumer vectors C1–C20 + source pins, balance
  scan, pbxproj validation.

## Findings

- F115.1 trunk rule pinned from the fetched blobs
  (all groups start minimized; "Colour Presets (N)"
  + expand-all toggle; active summary card with the
  active palette's five tokens; 56 dp-min group
  header button with Expanded/Minimized state;
  `AnimatedVisibility` rows; header strip gains
  `expanded` / `activePresetName` / `previewColors`;
  count badge "$count presets").
- F115.2 iOS had no preset-group helpers and its
  picker was flat — both gaps closed this cycle.
- F115.3 family counts from the iOS catalogue via
  the family rule: Terminal & Neon 7, Console &
  Amber 5, Metal & Jewel 11, Daylight 7 — 30 total.
- F115.4 the trunk's new test is a source-grep test
  (1 new `@Test`, 3 total) — transliterated as
  source pins in R32 (C19).
- F115.5 trunk haptics (`CHIP_TAP`) not mirrored —
  iOS has no haptics infra (O115.1).
- F115.6 family chips' group-accent tint is a
  pre-existing gap, not this commit's diff (O115.2).
- F115.7 no base-seed touch (U-67 in flight), no
  WORK-QUEUE claim; s287 honoured (PR #6 never
  fetched); disk 53 GB, BELOW the 55 GB floor — no
  downloads, trunk blobs via the GitHub API only
  (already reported once — do not re-report).

## Verification

- Vectors: tree `1598 passed, 0 failed, 1 pending`
  (vectors.py R32, run before the push; the 1 pending
  is the standing superseded R7 pin, same class as
  cycle 112's); `--landed` TBD after the push.
- Swift brace/paren balance: clean on every file
  touched (vectors.py R32T balance + R3 balanceAll).
- pbxproj referential validation: passed (R4, live
  max `...60227` — no pbxproj change this cycle).
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 115 close (coordinator's).
- O115.1–O115.5 (carried); O112.1–O112.6;
  O111.1–O111.6; O110.1–O110.5; O105.1–O105.6;
  O104.1–O104.5; O97.1–O97.6; O96.1–O96.6;
  O95.1–O95.6; O92.2–O92.4; O87-4…O87-7; O90.1–
  O90.6; BF-89-1 + BF-87-1/2 + BF-85-1; O-SD-1/
  O-SD-2; O-MS-1/O-MS-2.
- First Xcode build + Simulator/device leg.
- macOS cycle-88 record `c40ef47` still stranded
  locally (branch `stranded-c88-record`), recovery
  conditional on Joe's go-ahead.
- U-67 IN PROGRESS (base-seed, NOT landed).
