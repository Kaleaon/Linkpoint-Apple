# Session 1947 — pane-aware entity-header stacking (iOS)

CI 641cad57 (s1946 crush hardening) and fe47c3f1:
Lint, Swift Lint & Format and Appetize all
completed/failure (standing class). Android
f65ca001..ba59d461 ahead 1: ba59d461 stacks
entity-header trailing content by measured pane
width, not window width — in a narrow split pane
at a 600 dp window the trailing slot starved the
weighted title column to 0 dp.

iOS audit at 641cad57: no entity-header /
narrow-pane seam (code search 0). Landed
EntityHeaderTrailingStackPolicy in
SheetPaneTitlePolicy.swift:

- Effective ultra-compact = window width < 360 pt
  OR measured pane width < 360 pt OR textScale
  >= 1.5 (s1946 threshold).
- Stacked layout only when ultra-compact AND
  trailing content exists; leading stays with the
  title row, trailing takes its own full-width
  row, title keeps the remainder either way.
- Garbage widths (nil, <= 0, NaN, infinite /
  unbounded pane) never stack on width alone.

XCTest x1 in CockpitDragDropHostTests. Host
wiring owed: entity-header surfaces measure the
local pane width and consult this decision;
crush/camera-HUD/HUD-preview/archetype/split/
dual-pane/compact-height/pie/group-perm/legacy-
bake/cold-start host, on-device.
UNVERIFIED-ON-APPLE (Linux, no Xcode):
swift_balance, Python replica, readback. Mac
entity-header seam owed at the staged-only gate
with desktop parameters, never this copy.
