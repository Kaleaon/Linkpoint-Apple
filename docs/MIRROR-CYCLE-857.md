# Mirror cycle 857 (iOS): 256 pt Mini-Map corner canvas

Apple a86b25b8..cab231a4 is s1690 (Gestures manager
play gating, iOS-origin — contract out, nothing to
mirror in). Android 31c40108..3e5c11f2 is a tools-
namespace declaration plus PSS-soak verify tuning —
no shell contract. So this cycle advances the queued
D-U79-2 remainder c855 disclosed: the c855 mount was a
44 pt chip opening the minimap sheet; the design
square is a 256x256 canvas over the 3D view.

Landed (iOS parameters: single window, safe-area
top-trailing, touch-first, strict lifecycle):

- `HudMiniMapMountPolicy.canvasSide` = 256, clamped to
  available width minus the host's 8 pt padding each
  side (non-finite width = unconstrained); the mount
  plan carries it. Gate/slot/snapshot suppression
  unchanged from c855 (zen and sheets still hide it).
- `MinimapView(cornerOverlay: true)`: canvas only —
  same snapshot, tile backdrop, markers, range rings
  and tap-to-set-waypoint as the strip, same 1 s
  foreground-only poll (scenePhase-gated, stops on
  disappear). No zoom/waypoint/marker rows, no
  NavigationStack. Not-connected shows the existing
  localized line, never a fake map.
- Host replaces the chip row with the trailing
  256 pt canvas plus a 44 pt expand button (existing
  connected-minimap label) opening the full sheet.

UNVERIFIED-ON-APPLE (no Xcode here; Appetize/CI and
on-device owed). Catch-up: declutter 8/5/3/11/12,
Chat Intelligence aeaafdbe, tombstones 7792cb5c, MCP
full-control iOS, AO/map-More, RLVa verdict.
