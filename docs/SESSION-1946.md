# Session 1946 — sheet/tab crush hardening (iOS)

CI fe47c3f1 (c1058 quick-actions placement) and
e04b5353: Lint, Swift Lint & Format and Appetize
all completed/failure (standing class). Android
a74f31fe..f65ca001 ahead 2, Spotless CI only, no
iOS contract. Taken instead: the bcb36ecf
layout-invariant contracts queued at c1058.

iOS audit at fe47c3f1: no sheet-header large-font
stack, sheet flow-action, or Winamp tab-label
seam (BoundedFlowActionRowPolicy is overflow-chip
partitioning, a different contract; UiFontScale
supplies the text-scale value but no header
decision). Landed in SheetPaneTitlePolicy.swift:

- SheetCrushHardeningPolicy.headerDecision:
  textScale >= 1.5 stacks the sheet header
  (title+close row, action below); below that,
  and for nil/NaN, the inline row stands with
  the title taking the remainder.
- flowActionDecision: horizontal spacing equals
  vertical (same token, garbage -> 8 pt),
  buttons keep intrinsic width and wrap instead
  of equal-weight crushing, 44 pt iOS height
  floor (Android 48 dp not copied).
- winampTabLabelDecision: always soft-wrap with
  tail truncation, rail labels two lines, others
  one, scrollable or not.

XCTest x1 in CockpitDragDropHostTests. Host
wiring owed: alt-monitor/post-unpack/spatial-pin
surfaces consult these decisions, Winamp tab
host applies label decision, archetype/camera-
HUD/split/dual-pane/compact-height/pie/group-
perm/legacy-bake/cold-start host, on-device.
UNVERIFIED-ON-APPLE (Linux, no Xcode):
swift_balance, Python replica, readback. Mac
crush-hardening seam owed at the staged-only
gate with desktop parameters, never this copy.
