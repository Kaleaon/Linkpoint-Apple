# Session 1992: fit-rail four-pass solver

Android delta since `1f153b9a` is empty, so
this session takes the queued solver owed by
c1075 (trigger) and c1093 (font-scale metrics):
`computeFitRailMetrics` in Android
`ShellRailFitSolver.kt`, read live at
`1f153b9a`.

## Landed (Linkpoint-Apple only)

`CompressedRailItemLayoutPolicy.fitRailMetrics`
plus its `FitRailMetrics` result in
`Linkpoint/SheetPaneTitlePolicy.swift`, verbatim
passes: (1) item/sub-item heights scale
proportionally to the primary floors (48/44),
(2) gap shrinks to its floor (2), (3) header
shrinks to its floor (28), (4) non-pinned items
scale to the secondary floors (defaulting to
the primary floors) with `requiresScroll` when
content still overflows. Font scaling ceils base
heights and raises every positive floor by
`ceil(16 * (scale - 1))`; zero floors stay zero.
Pinned items compress with the rest through
pass 3 and hold that height through pass 4.
Defaults match Android (item 52, sub-item 48,
gap 4). Garbage heights resolve to 0; a
non-finite available height is pass 0.

iOS parameters: points, single window,
safe-area bounded; the host feeds measured
height and the effective text scale. No macOS
code or settings copied.

## Verification

Python replica of every XCTest vector,
`swift_balance` on both Swift files,
trailing-whitespace scan, remote readback.
UNVERIFIED-ON-APPLE (no Xcode here).

## Catch-up / defects

- Origin defect kept verbatim: the result does
  not carry the pinned height, yet
  `totalHeightPt` budgets pinned items at their
  pass-3 height while `itemHeightPt` is the
  compressible height -- a host rendering pinned
  items at `itemHeightPt` under-renders the
  total. Host wiring must record which height
  pinned rows use.
- The Pip-Boy telemetry-docking decision and
  the overflow-chevron host remain unlanded;
  rail hosts still do not consume the solver.
