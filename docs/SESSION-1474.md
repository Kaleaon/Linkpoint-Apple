# Session 1474 — @touchall world-object host

Cycle 725 landed 3532c88d (map label scrim composite AA) during
this session; CI on s1473's c0d7fb4b: Lint 50188187760 SUCCESS,
Swift Lint & Format 50188187810 FAILURE, Appetize 50188187409
FAILURE — the same pre-existing SwiftFormat / XCFramework +
guardrails layers, not s1473.

Chunk: session 1473 gated HUD-prim touches but left
`@touchall=n` unhosted for world objects, and both quick-touch
paths (AppKit + UIKit) called `touchObject` with no RLVa gate
at all — a quick touch could bypass even the HUD lock.

- `RlvaRestrictionStore.canTouchWorldObject()`: blocked only by
  `@touchall=n` while enabled; `@touchhud`/`@showhud` are
  HUD-only, and `@touchhud:<uuid>=add` excepts that HUD only.
- `RlvaUiGateDecision.worldTouchBlockedNotice(store:)`.
- Host `touchBlockedNotice(for:)` dispatches HUD vs world and
  now gates activate-HUD, pick-card Touch, desktop Touch, and
  both quick-touch paths; blocked = status banner, never wire.
- XCTest: disabled allows, touchall blocks + notice, per-HUD
  exception does not except world, HUD-only locks allow.

UNVERIFIED-ON-APPLE (Linux VM, no Xcode): swift_balance +
replica only. iOS shell wiring; nothing to mirror (Android
canTouchHud already folds touchall for HUDs; its world-object
touchall host is a separate Android-side gap to note).
