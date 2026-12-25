# Session 1952 — PanelContentWidthPolicy (iOS)

Android delta audited: 5ed1153d..4b275535 (72 commits,
mostly HUD-snapshot merge train). Genuine contract taken:
3ea46a8c shared PanelContentWidthPolicy — READING keeps
look measure + 760 cap, WIDE_GRID bypasses the measure
(explicit cap still applies), FULL_WORKSPACE bypasses
both; Places wide-tile at >=600, full-width wins.

iOS audit at 184d8061: contentColumn measure and the
content-reader archetype clamp existed apart, no shared
panel-width policy. Landed PanelContentWidthPolicy in
SheetPaneTitlePolicy.swift (defaultMaxWidthPt,
respectLookMeasure, resolvePanelReadingMeasurePt,
effectiveResponsiveMaxWidthPt, placesPanelWidthPolicy,
placesDrawerMaxWidthPt 720/420) + XCTest
testPanelContentWidthPolicy1952. Garbage widths
sanitise to nil (iOS Double hosts), never collapse.

Owed: host call sites (area-search/controller/grid/
parcel full-workspace, Places tile, offline hub tabs),
M3-rail/liquid-glass start-inset 4800e5bb and compact-
dock standard surface 62512540 from the same Android
train, wave36 remainder, phototools/pie/radar/entity-
header/crush/quick-actions hosts, on-device.

Verification (Linux, no Xcode): swift_balance, Python
replica, readback. UNVERIFIED-ON-APPLE. Mac panel-width
seam owed at the staged-only gate.
