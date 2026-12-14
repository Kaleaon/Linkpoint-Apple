# Mirror cycle 569 (iOS) — docked viewport host

Android origin: PR #531 "Promote QuickPrefs and Camera Controls to
unified draggable docked viewport host" (merge `4f85235d`, head
`8f945567`, 23 files). Read exactly via the PAT API (PR body + file
patches, incl. `DockedViewportDetentMath` in `WorldHudCoordinator.kt`
and its `WorldToolHostSplitTest` vectors).

## Mirrored contract

- QuickPrefs and Camera Controls mount in the non-modal docked
  viewport host: no scrim, upper 3D viewport stays interactive.
  Non-visual tools (tools menu, AO, voice mixer, RLVA audit,
  Lovense control) stay modal sheets.
- Three detents: peek (112 default, 72 floor), compact 36%
  (180 floor), expanded 56% (240 floor); no-geometry fallbacks
  280/420.
- Velocity-aware snap at 600/s, tap-to-cycle handle with three
  indicator dots, peek toggle restoring the last non-peek detent,
  header chevron synchronised with peek.
- Action-sheet max height is viewport-proportional (56%, 240
  floor, 420 fallback).

## iOS translation (not a copy)

`Linkpoint/DockedViewportPolicy.swift` + XCTest vectors, as a
contract/policy slice: heights are computed against the
safe-area/keyboard-available height of the single window (notch /
Dynamic Island top inset; keyboard covers the home-indicator
inset, so the larger is subtracted, never both); handle and
chevron touch targets are the iOS 44pt minimum (Android: 48dp);
the handle plan carries a VoiceOver label/value for an adjustable
action instead of TalkBack descriptions. No Android or macOS
shell code was copied; macOS repo untouched.

## Origin defects not copied

1. Floors can exceed a short viewport (expanded 240 of a 300
   window covers 80% of the scene the dock exists to preserve).
   Here heights cap at the available height and
   peek <= compact <= expanded always holds.
2. NaN/infinite height or velocity propagates through comparisons
   and lands on expanded. Here non-finite input is sanitised
   (velocity -> slow release, height -> compact).
3. Fling threshold mixes px/s velocity with dp heights, so the
   effective threshold varies with display density. Here pt/s
   against pt heights.
4. Tap cycle jumps peek -> expanded, skipping compact. Here
   peek -> compact -> expanded -> peek.
5. Peek restore defaults to expanded when no non-peek detent was
   recorded. Here compact, the opening detent.

## Verification

`swift_balance` via `vectors.py` import on both Swift files;
python replica of the detent/snap/cap math against the Android
test vectors (800 -> 112/288/448, snap and fling cases) plus the
iOS safe-area/keyboard/short-viewport cases. No Xcode on this VM:
UNVERIFIED-ON-APPLE, Appetize verdict pending.

## Catch-ups

- G-569-1 live wiring: SwiftUI docked host consumes
  `DockedViewportHostPlan` in the existing
  DockedPanelHostViews (DragGesture with velocity, VoiceOver
  adjustable action, safe-area/keyboard geometry from the scene,
  QuickPrefs/Camera Controls mounted docked, chevron sync,
  action-sheet cap applied).
- G-569-2 Xcode/Appetize compile + XCTest run.
