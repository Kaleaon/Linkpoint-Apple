# Mirror cycle 1093 (iOS): fit-rail font scaling

Android delta `b216d926..1f153b9a` is test-only
(SessionYawSyncTest collector drain), so this leg
takes the queued genuine contract from Android
`888cdd06` (fitRail solver overhaul for font
scaling, insets, and rail compression).

## Landed (Linkpoint-Apple only)

Extension on `CompressedRailItemLayoutPolicy`
(c1074 layout, c1075 trigger) in
`Linkpoint/SheetPaneTitlePolicy.swift`:

- `safeFontScale`: floored at 1, non-finite
  resolves to 1.
- `fontScaledHeightPt`: `ceil(base * scale)` above
  scale 1, base verbatim at scale 1, 0 for a
  non-positive/non-finite base.
- `scaledFloorPt`: floor plus
  `ceil(16 * (scale - 1))`; a zero/garbage floor
  stays 0 at every scale.
- `classicLabelMaxLines`: Win95/PSP rail labels
  drop to one line compressed, two otherwise; the
  generic rail cap stays two in both states.
- `overflowThresholdPt`: 2pt once the rail
  requires scroll, 12pt otherwise.
- `appliedTopSpacerPt`: spacer stands only at
  compression pass 0, reclaimed completely once
  compression is needed.
- Font-scale arm of the c1075 `isCompressed`
  trigger: item height is font-scaled before the
  fit check, so raising text scale compresses a
  rail that fit at scale 1 instead of silently
  clipping labels.

iOS parameters: touch rail in the single window,
safe-area bounded; the host feeds the explicit
shell text scale / effective Dynamic Type scale
and its measured height. No macOS code or
settings copied.

## Verification

Replica checks of the formulas, `swift_balance`
on both Swift files, trailing-whitespace scan,
remote readback. UNVERIFIED-ON-APPLE (no Xcode).

## Catch-up / defects

- The full four-pass height solver (proportional
  compression, pinned items, sub-items), the
  Pip-Boy telemetry-docking decision, and the
  overflow-chevron host are not yet on iOS; the
  trigger + metrics contract lands first.
- Origin defect kept verbatim: a font scale below
  1 never shrinks rail metrics (floored), so
  small-text users get no rail space back.
- Host wiring (feeding the effective scale into
  the rail hosts) remains owed.
