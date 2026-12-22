# Session 1766 - layout-pack desktopAdaptation resolution

CI: 799d333a (s1765) and 99506443 (s1764) Lint, Swift
Lint and Appetize all completed/failure, standing
class. Android unchanged at c485a5b5 (compare 0/0).

Chunk: s1765 left "layout-pack desktopAdaptation
tables" owed. Verified live in Android
GeneratedCanonicalLayoutPacks.kt at c485a5b5: there is
no per-layout table to port. All 21 canonical packs
(terminal .. mac_aqua) carry
`desktopAdaptation = DEFAULT_DESKTOP_ADAPTATION`, and
that default is DesktopAdaptation.default field for
field (titleBarHeight 26, panelRadius 10, menuBar
28/11/0.06 uppercase, taskbar 40/8 left, sweep
30/10 primary elbow on; shadow alphas 0x80/0x66/0x4D
= 128/102/77 over 255). Inventing 21 variants would
have been fabrication; instead this session lands the
resolution contract Android actually runs:

- DesktopAdaptation.layoutKeys: the 21 Android keys
  in generated order. iOS LayoutPacks ships 17 of
  them; swiss, brutalist, skeuomorph and cyberpunk
  are tabled anyway (pack catch-up unchanged).
- forLayoutKey(_:) returns .default for every key,
  matching both the canonical packs and Android
  LayoutPacks.byKey's unknown-key default-pack
  fallback. A future per-layout variant slots in
  here without touching callers.
- resolved(paletteKey:layoutKey:) implements
  LookResolver.resolve precedence
  (paletteDesktopAdaptation ?: layout.desktopAdaptation):
  a canonical palette key wins outright; an
  unknown/custom palette (Android null adaptation)
  falls through to the layout pack.
- SheetChromeModifier now plans with
  .resolved(paletteKey: theme.palette.key,
  layoutKey: theme.layout.key) instead of the
  palette-only lookup.

4 XCTest. Plan hardcodes (borderWidth 2/1,
titleLetterSpacingEm 0.14) remain owed.
UNVERIFIED-ON-APPLE (Linux VM, no Xcode).
