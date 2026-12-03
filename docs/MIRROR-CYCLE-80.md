# Mirror cycle 80 — iOS leg: theme re-verification / delta mirror

Dec 2, 2026 ~18:00 CST. Reference: Android remote main `9caf359c`
(full `9caf359ce24528bc7b901e052edf98807b25efc1`, tree
`0e82c4c3df26c9e21e79f0ed584fe894793307b8`); Windows bridge
`8cbce1f3` (`8cbce1f3d291143cf9ea38a583b78c5260da6db6`, "Theming:
land the staged theme system (24 palettes x 6 layouts, Android
parity)") — still 24×6, so iOS at 30×8 now leads Windows on the
catalogue (Windows catch-up is the Windows leg's / coordinator's).

## Verdict: LANDED (catalogue delta) + VERIFIED-ALREADY (rest)

Cycle 35 landed 24 palettes × 6 packs on iOS. Re-verification
against the CURRENT reference found the 24 original palettes
byte-identical (all 23 tokens + names / light flags / notes /
order, 0 diffs) and the 6 original packs geometry-identical —
no token drift, no void-rule drift, no picker/persistence drift.
Real drift found and landed: the catalogue grew.

## What changed on Android since cycle 35

- `Palettes.kt`: 6 NEW palettes appended (pure addition —
  `4c7ea6f7` → `9caf359c` diff is only `32a33,38`):
  `cyberv` (Cyber Violet), `phosphor` (Phosphor Matrix),
  `obsidian_copper` (Obsidian Copper), `celestial` (Celestial
  Sapphire), `frost` (Nordic Frost, light), `parchment`
  (Parchment Warm, light). Introduced by `e71692c4` (Joe's
  Studio push, Dec 2 16:42 CST, shipped as v2.0.0.46).
  No existing token value changed.
- `LayoutPacks.kt`: 2 NEW packs (`orbital` / Orbital HUD,
  `compact` / Compact Dock) + 2 `NavChrome` cases
  (`ORBITAL_HUD`, `COMPACT_DOCK`); `typographyFor` maps
  ORBITAL_HUD → Bold; family sets extended (`cyberv`,
  `phosphor` → Terminal & Neon; `obsidian_copper` →
  Console & Amber). Also `e71692c4`.
- `Theme.kt`: ONLY the `1440e2c4` change — `statusToken`
  enforces ok/warn/info/badge chrome contrast against a third
  surface (`surf2`, the elevated panel container). NOT landed
  (PR #7 follow-up, see below).
- `ColorContrast.kt`: unchanged since `4c7ea6f7` (same blob
  `47279c60f66786308179702f7d77d7a4060624c4`).
- `AppearancePicker.kt`: only doc comments + wireframe branches
  for the 2 new chromes.
- `Prefs.kt`: defaults unchanged (`palette` → `ink`,
  `layout` → `polished`).
- Android's own `ThemeAndLayoutTest` pins 30 palettes / 8 packs
  / 240 combinations.

## What landed on iOS (this leg)

- `Linkpoint/Palettes.swift`: 6 new `PaletteDef` entries,
  generated from `Palettes.kt` @ `9caf359c` (never retyped),
  appended after `solarpunk` (Android order). 30 palettes now.
- `Linkpoint/Theme.swift`: `NavChrome.orbitalHud` /
  `.compactDock`; `LayoutPacks.orbital` / `.compact` with
  verbatim geometry (orbital 14/20/26, border 1, uppercase,
  spacing 10, tracking 1.0, Bold; compact 6/10/14, border 0.75,
  spacing 8, tracking 0.2, Semibold); `all` = 8 packs;
  `PaletteDef.family` sets extended for the new keys.
  Header + catalogue comments updated (8×30 = 240).
- `Linkpoint/AppearanceViews.swift`: wireframe branches for
  `.orbitalHud` (muted top capsule / surface body / accent
  bottom capsule) and `.compactDock` (thin muted / surface /
  thin accent bars), translated from Android's Canvas draws;
  orbital joins the rounded-preview group (Android uses
  roundRects for it).
- `Linkpoint/LinkpointApp.swift`: Appearance comment updated
  (8×30).
- `README.md`: theme paragraph updated (8×30 = 240, cycle 80).
- `docs/LAYOUT-PACKS-IOS.md`: D-LAY-1 + file list + cycle-80
  section.
- No new files, no pbxproj change (the 3 theme files were
  already wired).

## NOT landed — PR #7 follow-up

The `1440e2c4` theme-compliance change
("Theme compliance for Dec features", parent `51102370`):
`buildLinkpointExtraColors` now enforces ok/warn/info/badge
against `surf2` as well as bg/surf (measured worst 1.97:1 —
ok, forest × polished — before the fix; post-fix worst 3.05:1
vs the real panel container), and `ThemedToolChrome` resolves
matched on-colours for accent chrome (worst 1.73:1 → 3.92:1
at 90% alpha). Evidence the iOS builder lacks it: no
`statusToken` in `Theme.swift`; raw solarpunk pri vs bg = 2.49
(vs surf2 = 2.27) and solarpunk ok vs surf2 = 2.11 — both below
the 3.0 chrome floor before enforcement. The 1440e2c4 values are
builder-side, not token-side — no iOS token differs from the
reference. Land with PR #7.

## [c79] HUD priority re-check (secondary)

`WorldAccessibility.swift:368-369`:
`priority = (index > 0 ? 10 : 0) + frontZ` — child prims (+10)
outrank the root, matching the corrected [c79] spec
(`HudRenderer.kt:247`). VoiceOver sort: row bucket /24, then
left, then higher priority first. `compareWorldNodeHitPriority`:
HUD beats scene, higher hitPriority, smaller rect wins.
VERIFIED — no re-land.

## Verification

`hidden_files/vectors.py` (cycle-80 section, R7–R8 on top of
the cycle-78 R1–R6 regression baseline): palette byte-equality
(30×23 tokens), pack geometry (8), family partition
(Daylight 7 / Terminal & Neon 7 / Console & Amber 5 /
Metal & Jewel 11), defaults + unknown-key fallback,
240-combo WCAG matrix at the 4.45/2.95 test tolerance,
LCARS void rule, 1440e2c4 expected-absent verdict,
picker/persistence pins, [c79] pins, balance scan,
pbxproj/tree/git-status, OpenSim HTTP 404 leg.
No Xcode compile — Apple proof pending, as always.

## Push

- Code: remote `8858bbb1` (full
  `8858bbb153c7fd7cd590ee69407e8411cc81e885`, local `32357ab`,
  tree `85a3a4883e8f818aedc435b542023a40efec909f`, parent
  `66da1f8d` re-read fresh immediately before pushing;
  remote tree verified == local tree; ref PATCHed after the
  expected 422).
- Record: remote `40725d44` (full
  `40725d4409c06c8af7b0a8fa9575eb7f2245ca27`, local `42b8c0b`,
  tree `e9e8eaa1bffd486041575973bbd6db78497be576`, parent
  `8858bbb1` re-read fresh immediately before pushing;
  remote tree verified == local tree; ref PATCHed after the
  expected 422).
- Remote Apple head before this leg: `66da1f8d`
  (`66da1f8d082aff3f0137624c0683992107a75507`, tree
  `4bcefdb942c747c44f624d3bd506b08fd64eab65`).
- Staged pieces untouched (PhotoTools/Poser + docs,
  cycle-51–64 + 67 + 69 — the Apple loop's, landing in order).
- Disk 53 GB (below the 55 GB floor; source-only, no downloads).
