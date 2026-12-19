# Session 1545 — eight Swift compile errors from Appetize

CI on 8120cfab (session 1544): Lint workflows SUCCESS (the
pbxproj id fix held), Swift Lint & Format FAILURE
(pre-existing), Appetize FAILURE (run 50422060649). The
Appetize SwiftPM emit-module step named 14 errors; this
session fixes eight, each against the actual definition:

- SessionLifecycleStore: `connectedRegionName` was read by
  the notification coordinator closure but never declared.
  Added as a computed property projecting
  `state`'s connected session region name (nil otherwise),
  matching `updateConnectedRegionName`.
- WorldRenderSceneSupport: `WorldBuiltMesh` does not exist;
  `buildHeightfieldTerrainMesh` returns
  `(vertices: [WorldLitVertex], indices: [UInt32])?`, so
  `rebuildIfNeeded`'s apply closure takes that tuple.
  `PrimMeshSupply` likewise does not exist; the supply type
  everywhere else (buildSubmeshes, revision lookup) is
  `WaterPrimMeshSupply`.
- Diagnostics: `DiagnosticsLogBuffer` has `add`, not
  `append`; startup transport-boundary log now calls `add`.
- ParcelVideoPolicy: Float volumes times Double
  `volumeScale`; computed in Double then converted to
  Float, mirroring ParcelAudioModel.
- RlvaRuntimeEnforcementCoordinator: the nonisolated macro
  gate called main-actor-isolated `runSitRestrictions`.
  The three static projections (`runSitRestrictions`,
  `cameraLimits`, `sitBlockedNotice`) are pure functions of
  a value-type store, so they are now `nonisolated`.
- SceneStore: `InventoryItemInfo` has no `linkedItemId`;
  candidate ids are item/resolved id + assetId (the caller
  already passes the resolved link target separately).
- InventoryStreamingPolicy: `RadarOutgoingMessage` has only
  `id` and `body`; dropped the extra `reliable`/`zerocoded`
  arguments from CopyInventoryFromNotecard construction.

Remaining Appetize layer: CommerceInventoryStore
rootFolderId + three missing await + non-exhaustive switch,
GridSearchView generic R + missing banner view,
InventoryShoppingToolsViews private mask, and the
linkpoint-base XCFramework Kotlin/Native failures.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode); verified by
swift_balance and readback.
