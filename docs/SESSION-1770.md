# Session 1770 -- Titlebar action-button bevel grammar

Android delta since 5b5ac291 is two extraction/compile
commits (4bd6c1fd, 04e4f759) -- no iOS contract. This
session lands the owed titlebar bevel grammar, read
live in Android LookResolver.kt @04e4f759
(FloaterActionButtonStyle L349-358, resolution
L1670-1704):

- `SheetActionButtonStyle` gains `.bevel` (Android
  order bevel/pill/outlined); titlebar head resolves
  bevel first, then sweep pill, else outlined.
  Win95 sheets previously rendered the dismiss
  button outlined -- the c919 test even pinned that.
- Plan gains the Android fields: visual size 28
  titlebar / 24 else (44 pt touch floor kept),
  corner radius 0 titlebar / 999 sweep / control
  radius else, border width 0 titlebar / 1 else,
  useBevel, window-surface background, opaque alpha.
- SheetChromeModifier dismiss label: bevel arm fills
  the window surface, foreground is
  bestOnColor(surface, onSurface, onBackground) at
  alpha 1, raised-bevel edges (light top/leading,
  dark bottom/trailing, 2 pt) replace the border
  stroke. Outlined arm now strokes at the plan's
  1 pt action border (was the 2 pt panel border).

Tests: win95 style expectation corrected to .bevel;
new grammar test pins all three arms.

Still owed: studio-plan wizard caller, base
seed-features/GridCapability token call sites, scene
adapter/hooks, host wire-index/bake-dispatch,
on-device. UNVERIFIED-ON-APPLE (no Xcode in
sandbox; balance + replica only).
