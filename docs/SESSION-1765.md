# Session 1765 - per-palette desktopAdaptation table

CI: 99506443 (s1764) and 66762ec5 (c917) Lint, Swift
Lint and Appetize all completed/failure, standing
class. Android 98db7e43..36df09fa ahead 1: FolderRow /
ItemRow extraction from InfoScreens, no iOS contract
(head churned to c485a5b5 mid-session; the palette
table below was generated from that head).

Chunk: the c917 DesktopAdaptation contract had only
the schema default; every sheet planned from it
regardless of palette. Android resolves
paletteDesktopAdaptation ?: layout.desktopAdaptation
(LookResolver.resolve), and all 64 canonical palettes
in GeneratedCanonicalPalettes.kt carry a full
24-field adaptation, collapsing to 18 distinct
variants. This session ports that table verbatim:

- DesktopAdaptation.paletteKeys: the 64 Android keys
  in generated order. iOS Palettes.swift ships 56 of
  them; the other 8 (vaporwave, retro_os, cassette,
  bauhaus, midcentury, vaulttec, lcars_blue,
  metro_magenta) are tabled anyway so a synced or
  future palette key resolves instead of defaulting.
- forPaletteKey(_:) maps each key to one of 18
  generated paletteVariantN values (dp/sp/float
  literals, enum cases and shadow ARGB colours
  transliterated field for field; shadow alpha is
  the ARGB alpha byte over 255, colour is the RGB
  triple). Unknown, custom and nil keys return the
  schema .default, matching Android's null-palette
  fallback to the layout table, which iOS does not
  carry yet.
- SheetChromeModifier now plans with
  .forPaletteKey(theme.palette.key), so panel and
  control radii, title-bar height and the LCARS
  elbow bar (showElbowBar true only for the lcars
  palette group) follow the selected palette.

4 XCTest. Layout-pack desktopAdaptation tables and
the remaining plan hardcodes (borderWidth 2/1,
titleLetterSpacingEm 0.14) remain owed.
UNVERIFIED-ON-APPLE (Linux VM, no Xcode).
