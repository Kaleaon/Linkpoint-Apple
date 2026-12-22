# Session 1756 - Pose Stand dispatcher mount

Apple head ec175068 (c911) unchanged at session start;
CI Lint failure (pre-existing), Swift Lint/Appetize
pending. Android c2cd80c3..aa1240dd ahead31 is Stitch
UI merges (adaptive action bar, bevel frame, Pip-Boy
telemetry) - no bounded iOS contract taken.

The c910/c911 arbitration + dispatch types had no
caller: PoseStandSheetView drove the adapter directly.
This session mounts them in ClientAoSessionAdapter,
not the sheet - the adapter outlives sheet dismissal,
so the caller-monotonic sequence never resets on
re-present and a background-deferred plan flushes on
foreground with no sheet up.

- Adapter owns PoseStandController (from the c909
  preferences store), PoseStandDispatcher910, and the
  sequence counter. Mapped presets (7 stances) route
  start/select/stop through controller transitions;
  effects apply in c910 order: AO suspend, animation
  stop/start (legacy stopAllAnimations pulse preserved
  before the stance start on activate), AO restore,
  local preview, persist last.
- The 4 unmapped legacy presets keep the direct
  adapter path and never write a stance; switching
  mapped -> unmapped deactivates the controller first,
  unmapped -> mapped activates over it.
- Host scenePhase feeds setPoseStandSceneActive:
  background defers + coalesces, foreground flushes
  exactly once. Sheet Auto-Stand toggle routes through
  setPoseStandAutoStand so controller state and the
  persisted value never split.
- Offline behaviour unchanged (fail closed, toggle
  disabled); preview id is recorded, no preview surface
  claimed. Detach clears controller/dispatcher/preview.

Catch-up: Shape Studio auto-stand consumption
(onBodyShapeStudioOpened/Closed caller), local-preview
surface, GridCapabilityProfile session wiring, legacy
ClientAo sheet owner arbitration at presentation,
on-device. UNVERIFIED-ON-APPLE (no Xcode here).
