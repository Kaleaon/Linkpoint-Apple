# Mirror cycle 664 (iOS) — G-663-1 finals + G-528-1 stand band

## CI verdicts (G-663-1 finals)

- `ea8a93cf` (cycle 663): Lint `49793109795` + Swift Lint &
  Format `49793109618` SUCCESS; Appetize `49793109681`
  **cancelled** (superseded by s1380 before any job ran) —
  no macOS-gate proof from this head itself.
- `f0dfd29c` (s1378): Appetize `49790559945` completed
  failure, but the layers it carried are proven past:
  simulator `153405556758` **SUCCESS** (UiFontScale exact
  at Dynamic Type .large), iphoneos `153405556781`
  **SUCCESS**, macOS `153405556755` FAILURE sole layer
  TeleportProgressView milestone colours (fixed s1380
  `578831ac`), visionOS `153405556855` XCFramework failure
  (known non-blocking), CI gate failure, publish success.
  Both lints SUCCESS.
- `578831ac` (s1380, parent of this commit): both lints
  SUCCESS; Appetize `49797998834` in progress at check —
  macOS job `153422984291` completed FAILURE but the app
  target is past the milestone-colours layer: sole
  failures are two audit tests
  (AccessibleLoadingAuditTests:340,
  AccessibleHeadingAuditTests:172) asserting an
  `#if canImport(SwiftUI) && canImport(UIKit)` guard in
  AccessibleControls.swift. s1380 removed the only two
  such guards (the milestone colours); the loading/heading
  primitives themselves live under plain
  `#if canImport(SwiftUI)` and always did — the audits
  passed only because the milestone guards existed
  somewhere above them. visionOS failure known
  non-blocking; iphoneos/simulator still building at
  check (G-664-1 finals owed).

## Landed: audit-guard fix (578831ac macOS layer)

Both audit tests now assert the guard the primitives
actually live under (`#if canImport(SwiftUI)`), with
messages to match; no production code changes. Replica:
guard found, all six named primitives present after it.

## Landed: G-528-1 stand-button bottom-slot consumer

The world host now places a bottom-center Stand band when
seated (hidden in Zen like the other bottom controls),
solved from `HudMeasuredSlotLayout.solveBottomSlots`
`standButtonBounds` / `standButtonBottomPadding` with live
viewport, safe areas, pad style, flying, worn-HUD and
chat-bar inputs — the same proxy coordinates as the cycle
662/663 consumers. The button takes the solved 128x48 pt
bounds and centre; on compact phones the solved padding
lifts it above both bottom clusters (390 pt portrait,
34 pt home indicator: 246 pt inside the safe area), on
wide viewports it sits at the bottom clearance (700/1024
pt: 70 pt). The bottom safe-area inset the solver already
counted is dropped from the padding so the band sits the
solved distance from the full-viewport bottom. Degenerate
geometry falls back to the solver's 128 pt width at the
effective bottom clearance. It shares the one extracted
`standUp()` action with the cockpit Stand pill (distinct
accessibility id `world_stand_up_bottom_button`). iOS
parameters only: touch, single-window, safe areas; no
macOS code/settings copied.

## Not done here

- Minimap-bounds consumer remains G-528-1 remainder: there
  is still no minimap overlay in the world host, and the
  existing `MinimapView` is a full strip (ScrollView,
  waypoint/SLurl inputs, 1 s foreground poll, map-visible
  navigation flag) — embedding it as an overlay would be
  wrong. It needs a compact overlay view first, sized by
  the solved `minimapBounds`; that is its own chunk.
- Appetize finals on `578831ac` and this commit (G-664-1).
- UNVERIFIED-ON-APPLE: no Xcode on this VM; balance/replica
  only. CI is the Apple proof.
