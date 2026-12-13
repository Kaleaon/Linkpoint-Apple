# HUD slot coordinator / themed chrome — iOS (mirror cycle 474)

Catch-up for cycle 472 (iOS was blocked then by an execution-risk
flag on the checkout; it self-cleared in cycle 473). Mirrors
Android PR #238 merge `8741f096` (8f +700/-187) as pure policy in
`Linkpoint/HudSlotCoordinatorPolicy.swift`, translated to iOS
parameters — touch, single-window, safe areas, lifecycle — not
copied from Android or macOS (`b457c5aa`).

## What landed

- `HudSlotGeometry.topClearance` — max(measured, 58) + 8 gutter,
  plus safe-area top, clamped so the overlay fits the viewport.
- `HudOverlayState` — mutually exclusive transient overlays
  (tool drawer / pick / camera / hover / menu / edit /
  diagnostic / sharedMedia), one `dismissalOrder` list driving
  every query and transition; Zen reset.
- `HudSurfaceColors.resolve` — themed HUD surface foreground at
  WCAG AA against the alpha-composited background.
- Constants: minimap width 196, min touch target 48.
- 10 XCTest behaviour goldens
  (`LinkpointTests/HudSlotCoordinatorPolicyTests.swift`).

## Android defects not copied

Non-single-source coordinator, sharedMedia absent from the model,
no viewport clamp, contrast vs opaque reference instead of the
composited surface, brittle source-string tests (cycle 472 record).

## Credited / catch-up

Already on iOS: `ThemedHudChip`, `ColorContrast`,
`LinkpointScheme`, minimap views. Still owed: host wiring
(WorldCockpit adopting `HudOverlayState`, minimap 196 pt + 48 pt
targets at call sites, a `ThemedHudSurface` view over
`HudSurfaceColors`), Appetize verdict. UNVERIFIED-ON-APPLE.
