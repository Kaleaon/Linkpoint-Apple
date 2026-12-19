# Session 1592 — device error layer past the sheet bodies

CI at 9e088593: guardrails + ShellCheck success; Swift Lint
failure is the pre-existing format debt; visionOS fails on the
unknown `visionossimulator` platform (infra); simulator still
running at audit. The s1591 decomposition cleared the
diagnostic-less share-picker / retained-chat bodies on device,
which exposed the next layer: 20 errors across 6 files. macOS
still reports a diagnostic-less failure at the share-picker
body. At 554625d2 the simulator suite finished 4647/0, then
failed the app build on the same share-picker body.

Fixes, each against the real definition in tree:

- `CockpitDragDropHost`: SwiftUI's `PencilSqueezeGesturePhase`
  is discrete — `.ended` is the only phase reported (no
  `.began` / `.cancelled`). The ended event is the rising
  edge for the cycle-702 policy.
- `MessagesView`: declare the `SessionLifecycleStore`
  environment the conference sheet already read as
  `lifecycleStore.selfId` (the embedding screens already
  provide it; the thread detail required the commerce store
  the same way).
- `MetalHudOverlayRenderer`: `PrimParams` field is
  `profileHollow`, not `hollow`.
- `MetalWorldRenderer` offscreen capture: priority tier is
  `TexturePriorityTier.otherAvatarOrHud` (Int constants, no
  implicit member), and the fallback buffers are the existing
  `cubeVertexBuffer` / `cubeIndexBuffer` / `cubeIndexCount`.
- `WorldViewportHostView`: no `.camera` cockpit tool exists
  (camera sheet is separate view state; the controller does
  not track its expansion, matching `isBlockingOverlayOpen`'s
  `false`); domain matcher takes `url:` not `host:`;
  `session.regionName` optional unwrapped before trimming;
  controller gains a `viewportSize` accessor over
  `lastViewportSize` for snapshot dimensions; `createPrim`
  label is `at:` not `position:` (s1589 rename).
- Type-checker load: the 19-modifier `hostSheets` chain
  (body timed out) is split into three staged builders, and
  the share-picker body into two stages for the macOS
  diagnostic-less failure. Modifier order unchanged.

UNVERIFIED-ON-APPLE: Linux-side checks only (swift_balance
clean on all six files, no trailing whitespace). iOS/macOS
shell only — nothing to mirror.
