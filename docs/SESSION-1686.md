# Session 1686 (iOS): live HUD cockpit gate wiring

Cycle-853 catch-up: HudCockpitGatePolicy landed as a
policy seam; WorldViewportHostView still gated every
cluster on zen alone, so the QuickPrefs HUD-visibility
toggles (c850/s1682) changed nothing live.

- WorldViewportHostView binds the visibility flags via
  @AppStorage on the same UserDefaults keys QuickPrefs
  writes (hud_show_* / minimap_visible / show_lag_meter;
  render-stats and performance-monitor keys already
  bound), so toggles and the restore chip observe each
  other with no new store.
- hudGatePlan = HudCockpitGatePolicy.plan(settings,
  zenActive, pickActive: selectedPick != nil) now gates
  the live mounts: Essentials cockpit (top bar),
  movement pad, bottom-end action cluster, bottom chat
  bar (isChatBarVisible; pick now suppresses it per
  Android), and the performance/stats overlay.
- Restore chip renders in the top row while any primary
  is flag-hidden outside zen (and not snapshot-suppressed):
  localized hud_visibility show-all label, >=44pt via
  HudCockpitGatePolicy.restoreChipMinHeight,
  world_hud_restore_chip identifier; tap sets the four
  primary flags true (Show All), opt-in Mini-Map /
  Performance flags preserved.
- 2 XCTest: decode->plan gating + chip, zen hides chip
  but keeps hidden count, restore re-shows.

Disclosed gaps: no live Mini-Map mount exists in the
host yet (plan value computed, nothing to gate); drawers,
Landmark bar, and the seated Stand band stay zen-gated
only (not primary clusters in the Android policy).
Queued: declutter 8/5/3/11, Gestures aea0d64b, Chat
Intelligence aeaafdbe, tombstones 7792cb5c, MCP
full-control, BuildStudio 1436e802, declutter-12,
on-device. UNVERIFIED-ON-APPLE (no Xcode on this VM).
