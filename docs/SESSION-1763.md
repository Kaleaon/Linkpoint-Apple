# Session 1763 (iOS) - studio-plan plural selection

CI 193a841f (c916) and d96dcff6 (s1762): Lint, Swift
Lint, and Appetize all completed/failure, the standing
class. Android 89544f1b..2f3707b9 ahead 2: a WorldScreen
extraction refactor and the c916 Android mirror of the
iOS Pose Stand local-preview row; no new iOS contract.

Estate terrain and studio-plan wizard caller wiring were
checked first: iOS has no raw-terrain transfer surface
(RegionEstateView/Policy carry no terrain xfer) and no
Rez Studio Plan wizard in BuildStudioSheetView, so no
caller was invented. The c916 catch-up that is real in
the seam itself: count-aware plural selection.

Defect: StudioPlanFailureLabels.resolve() filled both
the One and Other fields of each plural from the same
localized() read, so localized labels rendered the
Other template for quantity 1 and never selected
few/many/two/zero categories; message(for:) chose
one/other by count == 1 alone.

Fix, following the TextureRefreshLabels.status(count:
locale:) precedent:

- AppLocalization.plural gains countPosition (default
  1, existing callers unchanged): the quantity selects
  the CLDR category while format arguments stay in
  template order. Studio templates put the quantity
  second (%1$lld leading, %2$lld quantity), matching
  Android's quantity args primCount/totalPrims.
- StudioPlanFailureLabels.message(for:locale:)
  overloads for parse and interruption render the
  three plural cases through AppLocalization.plural
  with the same malformed-render guards as
  TextureRefreshLabels, falling back to the one/other
  message(for:) on any catalog miss. Non-plural cases
  delegate unchanged.

4 XCTest (en one/other for all three plurals, ru
few/many distinct with argument order preserved,
non-plural delegation). Wizard caller wiring remains
owed on a wizard surface existing. UNVERIFIED-ON-APPLE.
