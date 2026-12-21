# Mirror cycle 853 (iOS): HUD cockpit gate policy

Origin: Android 2679861b per-cluster HUD visibility, whose
live gating is zen-first (chat bar: !zen && pick == nil &&
showBottomChatBar; top column: !zen && (showTopEssentialsBar
|| stats)). iOS landed the settings model + QuickPrefs
toggles (c850 8bffcf9c) and the hud_visibility_* catalog x11
(s1682 a62d8259); this lands the c852 staged gate policy.

- HudCockpitGatePolicy + HudCockpitGatePlan appended to
  HudOverlayLayoutPolicy.swift: zen suppresses every cluster
  and the restore chip; a pick suppresses only the bottom
  chat bar and never counts as a hidden primary; any
  flag-hidden primary outside zen shows a >=44pt restore
  chip (existing hud_visibility show-all label, no new
  catalog keys) whose tap is Show All with opt-in
  Mini-Map/Performance flags preserved; hidden clusters
  never shrink the safe area. iOS parameters: single-window
  touch cockpit, no menu bar to recover hidden chrome from.
- 7 XCTest appended to HudOverlayLayoutPolicyTests.swift.
- Policy seam only: live cockpit mounts are not yet gated
  on the plan and the restore chip is not yet rendered —
  disclosed, next wiring chunk. c851 share-friend stage not
  landed: share-picker status already localized on iOS
  under existing keys (s1685), duplicate.

Queued: live cockpit wiring + restore chip render,
declutter 8/5/3/11, Gestures aea0d64b, Chat Intelligence
aeaafdbe, tombstones 7792cb5c, MCP full-control,
BuildStudio 1436e802, declutter-12, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM).
