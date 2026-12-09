# Layout Packs + Theme Support — iOS

Mirror cycle 35. The Swift mirror of the Android theme piece
(Kaleaon/Linkpoint-Android `4c7ea6f7`, "feat: implement configurable
layout packs and theme support", 11:56 CST Dec 1 2026), in iOS
parameters: a SwiftUI picker sheet + per-account persistence +
contrast enforcement, never an Android copy.

## What landed

- `Linkpoint/Theme.swift` — `LinkpointRGB` (0xAARRGGBB, sRGB),
  `ColorContrast` (WCAG 2.1 linearize / luminance / ratio / blend /
  `ensureMinContrast` / `ensureMinContrastAgainstBoth` / `bestOnColor`,
  16-iteration binary search), `NavChrome` (12 cases), `LayoutPack` +
  `LayoutPacks` (12 packs), `PaletteFamily` + labels, `PaletteDef`
  (tokens, `color(_:)`, `family` rule), `LinkpointScheme` (40 slots)
  + `buildLinkpointScheme`, `LinkpointExtraColors` +
  `buildLinkpointExtraColors`, `LinkpointTheme` (resolve by keys,
  `header(_:)` casing helper, `EnvironmentValues.linkpointTheme`),
  `AppearanceValue` (v1 text format), `AppearanceStore`
  (per-account `appearance.txt`).
- `Linkpoint/Palettes.swift` — the 30 Ktheme colour packs, generated
  from Android `Palettes.kt` @ `4c7ea6f7` (24) + `9caf359c` (6 more,
  cycle 80) (DO NOT EDIT BY HAND — regenerate, never retype).
- `Linkpoint/AppearanceViews.swift` — `AppearanceView` sheet:
  layout-pack tiles (2-column grid, `LayoutWireframePreview`
  schematic per chrome) + colour-pack rows (radio, 5 token swatches,
  name, light/dark marker, note) + family filter chips. A tap applies
  immediately and persists; there is no Apply button.
- Bridge wiring (`SessionBridge.swift`): published
  `appearanceLayoutKey` / `appearancePaletteKey` (defaults
  polished / ink), `appearanceTheme` (re-resolved live),
  `appearanceAccount` + `pendingPreLoginAppearance`, `loadAppearance`
  / `setLayout` / `setPalette` / `saveAppearance` /
  `rememberedAppearance`; loaded at init for a remembered account,
  at login for the logging-in account, reset at logout.
- App wiring (`LinkpointApp.swift`, `LoginView.swift`): the theme
  environment injected at `ContentView`; "Appearance" buttons +
  sheets on the login and connected screens; login field corners
  from `theme.layout.cornerMedium`; login + connected backgrounds
  from the scheme; connected title through `theme.header(_:)`.

## Decisions

- **D-LAY-1 — catalogue is the Android LANDED 8×30 = 240, not the
  design's 9×37 = 333.** (Cycle 80 grew it from 6×24 = 144: Android
  gained 6 palettes + 2 packs in `e71692c4`, Joe's Studio push.)
  The mirror target is the Android commit; the design doc is the
  catalogue's origin, not its mirror source.
  No pack or palette was invented: the 5 design-only layouts
  (frutiger_aero, art_deco, material3, cyberpunk, modern_glass)
  and 13 design-only palettes (lcars_blue, metro_zune,
  metro_magenta, cobalt, gold, lcars_tng, metro_cyan,
  stargate_atlantis, stargate_sg1, material_design,
  material_design_dark, liquid_glass, liquid_glass_dark) are NOT
  in the app. `polished` is the app's name for the glass pack
  (design `modern_glass`); `rule_rail` is app-only (no design
  counterpart). See T10.
- **D219 note (mirror cycle 152, Dec 4, 2026):** the display names
  now follow design D219 / Android `8a5f81cc` — the `lcars` pack
  shows as "LCARS" (was "Sweep Console") and `rule_rail` as
  "Art Deco" (was "Rule & Rail"); keys unchanged. "Pip-Boy" is
  the design repo's 10th layout pack (key `pipboy`, D159) and is
  in neither app's 8-pack table — a parity gap, not a rename.
  Caution: the design repo also carries a separate design-only
  `art_deco` layout key; the iOS `rule_rail` pack's *display
  name* is "Art Deco" but its key stays `rule_rail` — the two
  must not be conflated.
- **D-LAY-2 — persistence is per-account, diverging from Android's
  viewer-wide SharedPreferences.** The brief's iOS parameter, and
  the shell's settled pattern (language, Omnifilter, CmdLine,
  Director all persist per-account). A remembered account's stored
  appearance governs from launch; a logged-in account's from login;
  a pre-login change with no remembered account holds pending for
  the next login — the Language sheet's rule (D-LANG-5).
- **D-LAY-3 — the picker is a SwiftUI sheet, not a
  ModalBottomSheet.** NavigationStack + ScrollView, two-column tile
  grid, horizontal family-chip scroll. The wireframe preview is
  SwiftUI rectangles, not a Canvas draw.
- **D-LAY-4 — scheme slots are applied via the SwiftUI environment
  theme, not MaterialTheme.** `ContentView` injects
  `\.linkpointTheme`; views read it from the environment. There is
  no M3 default to bleed: every slot is set by the builder.
- **D-LAY-5 — nav chrome is a wireframe preview until the world
  view lands real nav shells (G-LAY-2).** The picker changes
  geometry, type and colour on the screens that exist today; the
  dock / rail / pivot bar in the 3D world view is a follow-up. The
  sheet says so in its own footnote.
- **D-LAY-6 — the contrast builders are a direct transliteration,
  fraction for fraction.** Blend fractions (priC 0.72, secContainer
  0.76/0.65, tertContainer 0.78/0.68, errContainer 0.84/0.72, outv
  0.55, surfLow 0.55, surfHighest 0.08/0.10, surfDim 0.06), the
  void overrides (bg black, surf 0E0E14, surf2 1A1A24; light
  palettes get ink F4F6FA / ink2 C2C9D6 under void), the
  prefer-light rule (bg luminance < 0.35), the 16-iteration search,
  the `bestOnColor` preferred → alternate → adjust chain — all
  identical to Android's `Theme.kt` / `ColorContrast.kt`. The
  Python transliteration in the vectors re-runs the same math and
  the full matrix passes at the Android test thresholds.
- **D-LAY-7 — defaults are polished / ink; `byKey` falls back to
  the default for unknown/null keys.** Same as Android
  (`LayoutPacks.DEFAULT` / `Palettes.ALL.first()`). A stored file
  with an unknown key never produces a broken theme.
- **D-LAY-8 — the file format is v1 text, version inside the
  file.** `# linkpoint-appearance v1` + `layout=` + `palette=`,
  one `appearance.txt` per account under Application Support
  `linkpoint/appearance/<grid>_<name>/` (sanitized, atomic writes).
  Parse is tolerant: unknown lines ignored, missing keys default.
- **D-LAY-9 — headline weight lives on the pack, not in a
  typography builder.** Android's `typographyFor` derives it from
  nav chrome (TOP_PIVOT → light, LCARS_SPLIT_FRAME /
  BOTTOM_TERMINAL → bold, rest → semibold); the Swift pack carries
  the derived weight as a field, pinned by the vectors.

## Test vectors

`hidden_files/test-vectors/cycle35-ios-layout-vectors.py` —
**276 checks, 0 failures** (Dec 1 2026):

- T1 palette catalogue: Android `Palettes.kt` vs shipped
  `Palettes.swift` token-by-token (24×23 + names/light/notes/order).
- T2 layout packs: Android `LayoutPacks.kt` pack geometry vs
  `Theme.swift` pins (corners, border, void, uppercase, fonts,
  spacing, tracking, headline-weight rule).
- T3 144-combo matrix: Python transliteration of the Swift builders
  — M3 purple bleed (none), void rule (LCARS pure-black bg + dark
  polarity), 19 text pairs ≥ 4.45, 8 chrome pairs ≥ 2.95. Worst
  text ratio 4.50 (emerald × metro onTertiaryContainer), worst
  chrome 3.00 (burgundy × lcars ok/surface) — both exactly on the
  WCAG floors, which is the enforcement working as designed.
- T4 family partition: Daylight 5 / Terminal & Neon 5 / Console &
  Amber 4 / Metal & Jewel 10; all Daylight light, all others dark.
- T5 persistence: `AppearanceValue` serialize/parse transliterated
  (round-trips, nil → defaults, unknown keys → defaults, unknown
  lines ignored, line-trim-only whitespace rule) + store
  path/sanitizer/atomic-write pins.
- T6 wiring pins: bridge published vars + methods + login/logout
  hooks, app environment injection + buttons + sheets, login field
  corners (5 sites) + background, picker taps + wireframe cases
  for all 6 chromes.
- T7 `cycle33-ios-check.py` exit 0 (balance 57 files 0 errors,
  pbxproj 133 ids 0 dangling, 57 Sources == disk).
- T8 cycle-30 regression 155/155.
- T9 local OpenSim probe HTTP 404 (grid listening).
- T10 design-vs-app catalogue delta (design 9×37 vs app 6×24;
  app palettes ⊆ design's 37; the 5 design-only layouts + 13
  design-only palettes enumerated).

## Gaps (honest)

- **G-LAY-1 — no Xcode proof.** No Xcode, macOS SDK or iOS
  simulator exists on the Linux VM where this was written.
  TODO(first-Xcode-build) pins: the sheet renders, tiles + rows
  tap to apply, the theme changes live under the sheet, the
  wireframe previews draw.
- **G-LAY-2 — no real nav shells yet.** The picker changes
  geometry, type and colour on the login and connected screens;
  the dock / rail / pivot bar in the 3D world view arrives with
  the renderer. The wireframe preview is a schematic, not the
  shell.
- **G-LAY-3 — no status-bar / nav-bar polarity wiring.** Android's
  `LinkpointTheme` sets light status/navigation bars from
  `extra.isLight` in a SideEffect; iOS sets no
  `preferredColorScheme` from the theme yet. A light palette
  currently leaves the system chrome on its default.
- **G-LAY-4 — no central Shapes object.** Android's `shapesFor`
  maps pack corners to M3 Shapes (extraSmall/small = cornerSmall,
  medium = cornerMedium, large/extraLarge = cornerLarge); iOS
  applies `cornerSmall` / `cornerMedium` / `cornerLarge` directly
  at each call site (login fields use `cornerMedium`). Same values,
  no single mapping point.
- **G-LAY-5 — `headerLetterSpacing` is points on iOS, sp on
  Android.** Same numeric value; on iOS the value is applied as
  points (== sp at default text scale). No scaling for Dynamic Type
  is wired.
- **G-LAY-6 — `LinkpointRGB` is opaque by construction.** Android's
  builders copy alpha = 1f on every colour; Swift has no alpha
  channel at all, so the two are equivalent — but any future
  translucent token would need an alpha field added.

## Open items

- O-LAY-1: theme the remaining screens as they land (Android
  restyled Map / More / People / World / Chat / ErrorRecovery /
  TeleportCrystal in the same commit; iOS applied the theme to
  Login + ConnectedView only).
- O-LAY-2: `preferredColorScheme` from `extra.isLight` (G-LAY-3).
- O-LAY-3: real nav shells with the renderer (G-LAY-2).
- O-LAY-4: Ktheme registry sync when the 13 design-only palettes /
  5 design-only layouts land in Android — regenerate
  `Palettes.swift` and re-run the vectors, never retype.

## Cycle 80 — catalogue delta re-verification (Dec 2, 2026)

Re-verified the cycle-35 pieces against the current reference
(Android remote main `9caf359c`; Windows bridge `8cbce1f3` still
24×6). Findings:

- The 24 original palettes are byte-identical to the reference
  (all 23 tokens + names / light flags / notes / order, 0 diffs);
  the 6 original packs match geometry-for-geometry. No token
  drift, no void-rule drift, no picker/persistence drift.
- Real drift found (landed this cycle): Android gained 6 palettes
  (`cyberv`, `phosphor`, `obsidian_copper`, `celestial`, `frost`,
  `parchment`) + 2 packs (`orbital`, `compact`) + 2 `NavChrome`
  cases in `e71692c4` (Joe's Studio push, shipped as v2.0.0.46).
  iOS now carries 30 palettes × 8 packs = 240 combinations, with
  the family-set extensions (`cyberv`/`phosphor` → Terminal &
  Neon, `obsidian_copper` → Console & Amber), `typographyFor`
  ORBITAL_HUD → Bold, and picker wireframes for both new chromes.
  Android's own `ThemeAndLayoutTest` pins 30 / 8 / 240.
- NOT landed (PR #7 follow-up): the `1440e2c4` theme-compliance
  change — `buildLinkpointExtraColors` now enforces ok/warn/info/
  badge chrome contrast against a third surface (`surf2`,
  the elevated panel container) via a `statusToken` pass, and
  `ThemedToolChrome` resolves matched on-colours for accent
  chrome via `ColorScheme.onColorFor` (fallback to `onPrimary`
  for primary/custom accents). `1440e2c4` changed no palette
  token values (verified by diffing `Palettes.kt` `4c7ea6f7` →
  `9caf359c`: pure addition). The V4 raw values pin the gap:
  aero pri vs bg = 2.11, solarpunk pri vs bg = 2.49 — raw
  ratios, below 3.0; effective ≥3.0 comes from the scheme
  builder's adjuster. The iOS builder still enforces against
  bg/surf only; the surf2 pass + `onColorFor` + V4 vectors
  land with PR #7 (see `mirror80-android-spec.md` §4/§6).
- [c79] HUD priority re-check: `WorldAccessibility.swift`
  `priority = (index > 0 ? 10 : 0) + frontZ` — child prims outrank
  the root, matching the corrected spec; VoiceOver sort is row
  bucket /24, then left, then higher priority first. VERIFIED,
  no re-land.
