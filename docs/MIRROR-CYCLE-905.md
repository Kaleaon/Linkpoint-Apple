# Mirror cycle 905 (iOS) - HUD mouselook gate caller

Apple 3d0f4720..fb29e3fd is s1747 (Show HUDs in
mouselook toggle + policy + labels, Android PR #3003
277d7070) and s1748 (c904 LocalTypingProducerState
landed): iOS-origin contracts out, verified already
present, not duplicated. CI fb29e3fd: Lint completed/
failure, Swift Lint + Appetize queued at probe time.

s1747 left the render/pick gate caller owed: the
toggle persisted and the policy existed, but nothing
hid worn HUDs in mouselook. This cycle wires it,
following the existing snapshot/RLVa/user suppression
pattern exactly:

- WorldHudLayoutState.suppressedByMouselook hides
  visibleHudRootIds without mutating displayed/
  show-all/scale state; hasVisibleHuds and
  visibleHudRenderPlans honour it, so Filament HUD
  entities, Metal HUD plans, hover plans, and both
  pick paths (render plans + layout root ids) close
  together. RLVa and user suppression stay independent
  flags; lifting mouselook restores prior display.
- WorldRenderEngine.setHudSuppressedByMouselook with
  a no-op protocol-extension default (mocks/other
  conformers keep compiling), Base implementation
  guard + overlay revision + virtual-node invalidation,
  Filament override marking hudEntitiesDirty.
- Host caller syncHudMouselookSuppression: policy
  suppressedByMouselook(isMouselook: camera mode,
  showHudsInMouselook: store) applied at engine
  creation, in syncFromStore, and on the 0.25 s
  live-scene sync, so entering/leaving touch
  mouselook and flipping the Controls toggle both
  take effect without recreating the engine. iOS
  parameters: single window, safe-area HUD overlay
  unchanged, no new chrome.

Still owed, disclosed: hidden-notice surface
(labels landed s1747), typing producer composer/
session caller, Pose Stand, wire-index host caller,
scene adapter/hooks, TrustedGridDomains consumers.

UNVERIFIED-ON-APPLE (no Xcode here; disk below floor,
source-only).
