# Mirror cycle 915 (iOS) - Pose preview renderer consumption

Origin verified-already: Apple c753a0e2..db543386
(s1761 Pose Stand offline local preview) is the
iOS-origin improvement; not duplicated. Its sheet
row showed the previewed stance but nothing fed
the renderer (`poseStandPreviewId` had no reader
outside the adapter/sheet). Android
4dd54464..1598cf9b (ahead 31, Liquid Glass /
Compact BOX UI merges + zen-toggle extraction)
carries no bounded iOS contract taken this cycle.

Landed: the preview id now reaches the existing
local-only self-avatar preview surface.

- `PoseStandPreviewRendererPolicy915` (pure):
  renderer id = mapped stance animation id while
  disconnected only; ownership-safe sync action
  (set idempotent, clear only when the renderer
  still shows the pose preview last applied, so
  an Animation Explorer preview set meanwhile
  survives pose teardown).
- `AvatarPoseCoordinator.setLocalPreviewAnimation`
  idempotent set/clear beside the existing toggle
  (zero UUID clears); dirty marking unchanged.
- `RenderingSettingsStore.syncPoseStandPreviewAnimation`
  applies the policy and tracks the last applied
  pose preview; `clearLocalPreviewAnimation`
  resets that tracking.
- Adapter exposes `poseStandRendererPreviewId`
  and `onPoseStandPreviewChanged`, notified after
  dispatched effects (incl. background-deferred
  flush) and on attach/detach. LinkpointApp wires
  it to the rendering store in
  `configureAutomationWiring` with an initial sync.

No AgentAnimation packet is sent for the preview;
connected stands keep the dispatched session path
and clear any pose preview from the renderer.
UNVERIFIED-ON-APPLE (no Xcode; balance + replica).
Owed: on-device/Appetize proof the stance poses
the self avatar offline; mac offline preview +
renderer consumption at the mac gate.
