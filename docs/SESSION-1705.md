# Session 1705 - grid splash live status/error i18n

CI e797bc24/539df3e5 Lint + Swift Lint + Appetize all
completed/failure. Apple unchanged e797bc24; Android
1aa3f431..63aac986 one commit (inventory-offer
asset-type label reusing notecard_asset_type_*; iOS
has neither those catalog keys nor a pending-offer
sheet surface, queued).

Took queued Android 3983c2bf (typed grid live
status/error kinds localized in splash panel):
shell_grid_splash_* 9 keys verbatim Android x11
(%1$d -> %1$lld, catalog 6065 -> 6074, pre-existing
unchanged), typed L10n.Shell.GridSplash + allKeys,
GridLiveStatusKind/GridLiveErrorKind and
GridSplashLabels in OpenSimGridInfo.swift matching
Android localizedGridStatusDescription/
localizedGridError (server descriptions and raw
exception detail verbatim, blank server status ->
nil, English byte-identical, per-field degradation),
4 XCTest.

iOS has no GridSplashPanel/GridLiveInfo live-status
surface yet, so the labels are the typed seam that
surface binds when it lands; no wiring is claimed.

UNVERIFIED-ON-APPLE (no Xcode here).
