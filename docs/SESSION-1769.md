# Session 1769 -- LayoutPackTile active-look chrome

Android delta since 1bbaa5f8 is two extraction/compile
commits (a6dae943, 5b5ac291) -- no iOS contract. This
session advances the owed LayoutPackTile wiring, with a
correction from the Android source read live @5b5ac291:
`LayoutPackTile` (AppearancePicker.kt:2009-2098) does
not tint by the tile pack's own surface/preview chrome
(that is the live preview card, cycle 921). It follows
the active look:

- Selected tile container = `subtleContainerTint(PRIMARY)`
  (Theme.kt:280-324): primaryContainer at up to 0.22
  alpha, binary-searched down over 10 rounds until
  onSurface/onSurfaceVariant/primary keep WCAG AA text
  contrast over surface and surfaceContainerHigh.
  Ported as `ContainerTone` + `SubtleContainerTint` +
  `LinkpointScheme.subtleContainerTint` in Theme.swift
  (all four tones, Android foreground sets verbatim).
- Unselected tile stays `surfaceContainerLow` (Android's
  LCARS branch resolves to the same slot).
- Border width: 2 selected, 0.5 under an active
  top-pivot/Metro layout, else active borderWidth
  floored at 1 (`LayoutPackTileChromePolicy` in
  AppearancePreview.swift, wired in AppearanceViews.swift;
  previously a flat selected-2/else-1 with no tint).

4 XCTest cases pin border widths, the 0.22 cap, zero/
negative alpha, AA search-down, and selected-only tint.

Still owed: titlebar action-button bevel grammar,
studio-plan wizard caller, base seed-features/
GridCapability token call sites, scene adapter/hooks,
on-device. UNVERIFIED-ON-APPLE (no Xcode in sandbox;
balance + replica only).
