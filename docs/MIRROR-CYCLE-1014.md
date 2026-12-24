# Mirror cycle 1014 (iOS) — Build Studio sentinel material ids

Android `3735bf31` (fix(buildstudio): skip sentinel ids in
offline asset resolver) mirrored to Linkpoint-Apple only.
Android range `3a5e26db..3735bf31` ahead 23: HUD layout/
snapshot Stitch merges (no iOS contract), `3a68b82a` COF
await (test-only flake fix, no contract), `38c528d0`
avatar-prefetch sentinels (landed s1888 `42277614`), and
this commit.

## Audit

iOS has no `BuildStudioAsyncAssetResolver` peek/collect
seam; mesh (`MeshLod`) and streaming-cache paths already
refuse the wider `isSentinelMaterialId` set, and
`PredictiveTexturePreloader` guards `peekMaterial` the
same way. The unguarded Build Studio seam was material
resolution: `resolveFaceMaterialId` returned BoM/
invisible/blank ids as assigned base materials (NIL-only
guard), and `resolveInspectionFaceIndex` preferred a
sentinel face as first assigned — the Android defect in
iOS parameters.

## Landed

- `BuildStudioAssetPickerPolicy.isSentinelMaterialId`
  (null/blank/invisible/BoM via `AvatarTextureSlots`,
  exactly Android's peekBaseMaterial refusal set).
- `resolveInspectionFaceIndex`: first non-sentinel face.
- `BuildStudioTextureLogic.resolveFaceMaterialId`:
  sentinel faces resolve to nil; real ids unchanged.
- Tests: `testMirror1014SentinelMaterialIdsResolveToNil`
  with Android's BoM/invisible vectors verbatim, blank id,
  real id kept, inspection-face preference.

iOS parameters: pure policy/logic only — touch sheet,
single-window, safe areas and lifecycle unchanged; no
entitlement or file-access widening.

## Owed

Async studio resolver proper (peek/collect pending
material/mesh/sculpt queue) when the offline Build Studio
host lands; legacy-bake explicit-save audit (`c3c21b5d`);
iOS TLS identity, companion alt, editor-sheet wiring,
macro engine, hop deep-link/QR, deselect base-first,
scene hooks, on-device.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
