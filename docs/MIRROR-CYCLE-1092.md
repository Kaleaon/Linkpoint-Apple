# Mirror cycle 1092 (iOS): transient viewport clamping vs canonical floater rects

Android `1bd79f81` (fix(layout): separate transient viewport
clamping from persisted desktop rects), translated to iOS
parameters (rotation, Split View, Stage Manager; single window,
post-safe-area viewport). Android head at leg time `b216d926`
(delta since s1991's `f3e47e9f` is one CI-test commit, no
contract); Apple parent `032217b1` (s1991, 425aa110
seam-complete, not duplicated).

## Gap

`DockedSessionWindow.updateViewport` routed through the same
persisting `transition` as user gestures, so a transient shrink
persisted the shrunken viewport (and any narrow-rule changes),
and floater rects had no canonical copy to restore on expand.

## Landed

- `canonicalFloatRects` + never-shrinking `persistedViewport`,
  seeded from the initial state and reset on pack switch.
- `updateViewport` re-clamps displayed floater rects from their
  canonical rects and transitions with `persist: false` — zero
  saves on shrink, expand, or the first measured viewport after
  cold start; expanding restores the exact canonical rect.
- Persisting transitions update the canonical rect only for an
  explicit float/move, discard it on dock (V-O1-4), keep it on
  close for reopen (V-O1-3), and write the canonical state
  (canonical rects + persisted viewport) to `onStateChange`, so
  a gesture made while shrunk cannot overwrite other panels'
  canonical rects with clamped ones.
- XCTest x4 mirroring the Android vectors (shrink/expand zero
  saves, gesture-while-shrunk, explicit move while shrunk,
  dock discards).

## Defects / owed

- `onStateChange` no longer fires for viewport-only changes;
  hosts that used it as a re-render nudge rely on Observation of
  `state` (the view already reads it declaratively).
- Narrow-rule float/collapse on shrink remains non-reversible
  on expand (pre-existing bridge parity, unchanged).
- Persisted viewport only grows; a permanent move to a smaller
  device keeps the larger saved viewport as the load clamp
  context, with the first live `updateViewport` transiently
  clamping display — by design, matching Android canonical
  restore.
- UNVERIFIED-ON-APPLE (no Xcode; replica + balance only).

## Queue

CI verdict; Android delta since `b216d926` (888cdd06 fitRail,
Skeuomorph/Brutalist arms); CrowdDiet/swatch/persona hosts +
xcstrings; COF/segmented/SeeAVs/badge/background hosts;
on-device. Mac floater-canonical seam owed at gate, staged-only.
