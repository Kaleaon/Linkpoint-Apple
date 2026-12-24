# Mirror cycle 1019 (iOS)

Android `3b1e7b45` (efdff931..3b1e7b45) masks BoM sentinel
ids in texture preview fetches: Visual Lens prim-face
evaluation, the BoM preview coordinator, the wearable
texture thumbnail, and the inventory texture preview
dialog (null + BoM). Apple `423d4af3..71a2f3ca` is
s1893's gestures-enabled toggle lift, iOS-origin,
already landed, not duplicated.

iOS audit at `71a2f3ca`: no wearable-thumbnail or
BoM-preview-coordinator fetch seam exists in the shell
(ShapeStudio carries no thumbnail fetch), so those two
Android sites have no iOS counterpart to mask. The two
genuine seams:

- `VisualLensImageResolver.evaluatePrimFaceForTextureRead`
  refused nil/null/blank only; a BoM sentinel face
  texture passed to a direct read. Now BoM falls back
  as `.blankOrNullTexture`, matching Android.
- `CommerceInventoryStore.loadTexturePreview` fetched
  any asset id with a session; null/BoM ids now refuse
  with `.noAssetId` before session/fetch work.
  Blank/invisible stay fetchable, matching Android's
  preview mask (deliberately narrower than
  `CapabilityAssetSentinelPolicy.mayFetch`).

One XCTest assertion added (BoM face fallback).

UNVERIFIED-ON-APPLE (no Xcode on this VM).
