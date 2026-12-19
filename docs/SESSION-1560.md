# Session 1560 — SwiftPM test stale-API clusters: RadarPolarScope + BuildStudioPrimAndGizmo

CI on 5289e648 (s1559 audit log): simulator SwiftPM test compile
69 unique Swift errors, down from 80 (GroupInfoAdminHub cleared).
Largest clusters were RadarPolarScopeTests (10) and
BuildStudioPrimAndGizmoTests (10); both fixed here, test files only.

## RadarPolarScopeTests

- `altitudeMark: .same` x5 -> `.none`: `MinimapAltitudeMark`
  (Minimap.swift) is none/above/below; same-altitude is `.none`.
- `kind: .resident` x2 -> `.other`: `MinimapMarkerKind` cases are
  selfMarker/friend/other/party/...; a non-friend resident is
  `.other` (RadarScreenTests precedent).
- The three `Equatable has no member` errors (.avatar/.object/
  .whisper) were cascades from the failed RadarResident
  constructions above; the production types
  (RadarPolarHitTarget, RadarDistanceBand) already carry those
  cases.

## BuildStudioPrimAndGizmoTests

- `onDeRezObjects` closure 2 -> 3 params and `onMoveGrabbedObject`
  closure 2 -> 4 params, matching the CommerceInventoryStore
  handler types (the arity mismatch was the ambiguous-expression
  error).
- `createPrim(preset:position:)` -> `createPrim(preset:at:)`.
- `moveGrabbedObject(localId:delta:)` ->
  `moveGrabbedObject(localId:offset:position:)` with Float arrays
  (ObjectGrabUpdate shape).
- `store.hasActiveSession = true` -> `bindSession(gridKey:name:
  agentId:)` (private(set) session flag); the prim-verbs test now
  also binds a session, since every verb guards hasActiveSession
  and would otherwise return false at runtime.
- `InventoryItemInfo` arguments reordered to the memberwise order
  (description before assetId/invType; remaining fields default).
- `BaseWorldRenderEngine.rigidAttachmentModelMatrix` x2 ->
  `WorldAvatarRigBuilder.rigidAttachmentModelMatrix`, where the
  function actually lives (WorldRenderEngine.swift).

swift_balance ([],0) both files, no trailing whitespace, stale
scan clean. Test files only, nothing to mirror.
UNVERIFIED-ON-APPLE (no Xcode in sandbox); CI simulator verdict
next session.
