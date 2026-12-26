# Mirror cycle 1101 (iOS): heading inset budget

Android `2f76d674` (in `6f7c1114..694f98d6`): the inventory
filter heading inset budget totals 16 dp per side instead of
stacking the focusable header's 6 dp inner padding on the
sheet column's screen padding, which crushed the heading
text constraint at narrow widths. The segmented arm of the
same Android commit was already taken by iOS session 2003
(`a0a9e3f6`, fit-or-scroll verdict) and is not duplicated.

iOS audit at `a0a9e3f6`: `linkpointFocusableHeader` had no
content padding at all and no heading-budget seam
(`headingHorizontalPadding` / `screenPadding` absent).

Landed in `FocusRingPolicy.swift`:

- `focusableHeaderHorizontalPadding` 6 pt /
  `focusableHeaderVerticalPadding` 4 pt (Android
  `FOCUSABLE_HEADER_*_PADDING`).
- `headingInsetBudgetPt` 16 and
  `headingHorizontalPadding(screenPaddingPt:)` =
  clamp(16 - screenPadding, 0, 6); non-finite screen
  padding falls back to the full 6 pt default.
- `linkpointFocusableHeader` (both overloads) now applies
  sanitised horizontal/vertical content padding inside the
  focus ring, defaulting to 6/4 pt; hosts inside a padded
  sheet column pass `headingHorizontalPadding(...)` so the
  total inset stays within the 16 pt budget.

iOS parameters: whole points, leading/trailing symmetric
(RTL-safe), safe area remains the host sheet's own inset
and is not counted in the budget, 44 pt touch targets
unchanged (padding only grows the header). No macOS copy
implied; macOS mirrors separately at its gate.

Host wiring owed: inventory filter sheet heading passing
its screen padding through `headingHorizontalPadding`.

UNVERIFIED-ON-APPLE (no Xcode here); replica 8/8 and
swift balance only. Disk 54G below floor, source-only.
