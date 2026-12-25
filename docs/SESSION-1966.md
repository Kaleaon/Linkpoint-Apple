# Session 1966 (iOS)

Android 6062776a..e2b93f2c (ahead 19, mostly
merge/format/benchmark/test integration): the
genuine UI contract taken is 4555a03e, shared-
media canvas caps width at two-column widths.
SharedMediaSheet is CREATIVE_STUDIO, so at
>=840dp it gets two-column studio widths, but
its 16:9 media canvas stretched full width (and
ballooned in height with it) and the file sat on
the invariant-18 CREATIVE_STUDIO_SINGLE_COLUMN_
SHEET_ALLOWLIST. Android now reads
LocalAdaptiveSheetSpec.current and caps the
canvas at 75% of the sheet content width,
centered, when two-column; single-column
presentations are unchanged, and the allowlist
entry is retired (pinned in the invariant test).

The iOS host (SharedMediaSheetView) has no
canvas seam yet: the web view fills the sheet
(frame maxWidth/maxHeight infinity) with no 16:9
canvas, aspect ratio, or adaptive-spec read. So
this session lands the pure width contract as
SharedMediaCanvasLayoutPolicy in
SheetPaneTitlePolicy.swift:
canvasWidthFraction(twoColumn:) is Android's
sharedMediaCanvasWidthFraction exactly (0.75
two-column, 1.0 single-column),
isCenteredHorizontally is true in both
presentations (Android's CenterHorizontally
alignment is unconditional), canvasWidthPt is
the fraction of the measured content width --
not the spec max width, matching fillMaxWidth
(fraction) -- with a spec-reading overload, and
canvasHeightPt/canvasSizePt carry the 16:9
aspect. Garbage content widths yield nil rather
than an invented canvas. Host wiring -- spec
read plus a centered capped canvas frame in
SharedMediaSheetView -- stays owed, never faked
here.

Also in the Android delta, 538294b4 fixes the
routine studio form cap ordering (widthIn cap
before fillMaxWidth, single-column and
Dp.Unspecified stay full width; 640dp wide form
asserts 480dp). The s1965 iOS policy already
returns nil single-column; the ordering itself
is a host-modifier obligation when
RoutinesAndRulesView wires the cap: apply the
maxWidth cap as the bounding frame, never
fill-then-cap. No iOS code change for it here.

UNVERIFIED-ON-APPLE: verified by swift_balance,
a Python replica of the policy logic,
trailing-whitespace check, and readback; no
Apple compile/run in this sandbox.
