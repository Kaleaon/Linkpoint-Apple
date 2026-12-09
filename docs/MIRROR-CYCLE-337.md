# Mirror cycle 337 — iOS leg (Android a60b1d1c theme data)

Status: **LANDED** — theme data only (the D220 pattern). Remote Apple head
at push time `45b34c63` (re-read fresh before pushing); local parent tree
== remote head tree (`5689f6b2`), so the sync gate passed. No Xcode here —
Apple proof pending (Appetize run to prove, as run 159 did for cycle 234).

## 1. Target

Android `a60b1d1c` "feat(viewer): add new UI layout packs and movement
preferences" (parent `cea65f1a`; shipped as release v2.0.0.106
"Linkpoint 2.0.4", remote Android main now `d7557524`, docs-only README
commit). This leg mirrors the THEME DATA only: 10 new palettes (41→51)
+ 4 new layout packs (8→12), combos 328→612 (51×12). Source blobs
fetched via `gh.py` contents API (STATUS 200, `GH_LIMIT=100000`):

- `theme/Palettes.kt` @ `a60b1d1c` (blob
  `7c14e8c395e95dce156e04ff30721f8f3140a6f2`, 31,927 B)
- `theme/LayoutPacks.kt` @ `a60b1d1c` (blob
  `3d6acd3799498e0a8359a0214f93708bdc496a80`, 14,455 B)

D243 values are still absent from the new Palettes.kt — D243 NOT landed.
No D-item in the commit message; design branch still D309, so no design
contract to mirror.

## 2. What landed

- `Linkpoint/Palettes.swift` — regenerated with the fixed
  `gen_palettes.py` (Apple goal hidden_files) from Palettes.kt @
  `a60b1d1c`, never retyped. Pure append: the existing 41 defs are
  byte-identical to the 9e8e10e9 generation (verified by diff), plus
  the 10 new defs in Android order: pipboy_green, pipboy_amber,
  pipboy_blue, pipboy_white, synthwave, cyber_ice, lcars_picard,
  stargate_destiny, pipboy_manual (light), liquid_sky (light). The
  D220 session-746 header line is preserved; the cycle-337 note is
  appended after it.
- `Linkpoint/Theme.swift` — NavChrome gains 4 cases (pipBoy,
  stargateCommand, liquidGlass, m3Expressive); LayoutPacks gains 4
  packs (pipboy, stargate, liquid_glass, m3_expressive) with geometry
  verbatim from LayoutPacks.kt @ a60b1d1c, translated to iOS
  parameters (Font.Design for FontFamily; headlineWeight per
  Android's `typographyFor`: PIP_BOY / STARGATE_COMMAND /
  M3_EXPRESSIVE → bold, LIQUID_GLASS → semibold); `all` is now 12;
  `PaletteDef.family` key sets gain the 8 new dark keys (5 Terminal
  & Neon, 3 Console & Amber — pipboy_manual / liquid_sky are light,
  so Daylight by rule); family counts 16 / 12 / 12 / 11; catalogue
  comments 8×41=328 → 12×51=612.
- `Linkpoint/AppearanceViews.swift` — the exhaustive NavChrome
  switch in `LayoutWireframePreview` gains 4 cases (notched-tab CRT,
  7-chevron strip, capsule dock, bold pill indicator); header counts
  8×41 → 12×51.
- `Linkpoint/AccessibleControls.swift`, `Linkpoint/LayoutModel.swift`
  — stale count comments (328 / 8 packs) updated to 612 / 12 packs.
- `LinkpointTests/DiagnosticsAndShellTests.swift` — count asserts
  41→51, 8→12; new `testCycle337TenNewPalettesAndFourNewPacks`
  pins the 10 new palettes (key/name/light/pri/bg, 23 tokens each),
  the 4 new packs (key/name/chrome/corners/border/void/uppercase/
  fonts/spacing/tracking/headlineWeight + byKey), family spot
  checks, unique keys/names, unchanged defaults (ink / polished),
  and 51×12=612. The D220 test's family counts move to 16/12/12/11.
- `docs/LAYOUT-PACKS-IOS.md` — NavChrome (8 cases) / LayoutPacks
  (8 packs) → 12 / 12.

## 3. Verification (strongest this sandbox allows)

- Cross-check script (`/tmp/c337_verify.py`, scratch, not a kept
  helper): all 51 Swift palettes match the fetched Kotlin blob
  key/name/light/note + all 23 tokens — **0 mismatches**; all 12
  Swift packs match the fetched Kotlin blob field-for-field
  (name/subtitle/chrome/corners/border/void/uppercase/fonts/
  spacing/letter-spacing/headlineWeight) — **0 mismatches**; family
  partition identical for all 51 keys (16/12/12/11).
- Brace/paren/bracket balance 0 on all 6 touched Swift files.
- All 6 touched Swift files already referenced in
  `Linkpoint.xcodeproj/project.pbxproj` (4 refs each) — no new
  files, no pbxproj change needed.
- No swift/swiftc and no Xcode exist on this VM — no compile was
  possible and none is claimed. Apple proof pending: an Appetize
  run over this head, as run 159 proved cycle 234.

## 4. NOT mirrored this cycle (queued follow-ups, cycles 338+)

Movement preferences, VirtualTouchJoystick.kt, AO/presence,
ChatLogStore, SavedAccountProfiles, shopping tools,
QuickPrefsDrawer, login changes, WorldScreen rework, core
ViewerSession changes — all of a60b1d1c except the theme data.
No macOS code was written (separate repo, separate leg).

## 5. Next chunk

Cycle-338 follow-ups from a60b1d1c (movement preferences /
touch joystick first — D307's "no touch-joystick" gap may be
closed on Android; needs a coordinator call on which piece is
next), else U-67 if it lands, else the next design-main item /
D249 finding-2 / PR #158 CUSTOMIZE once an Android port lands.
