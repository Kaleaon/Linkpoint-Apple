# Session 1904 - default-avatar sentinel in mesh/material/sculpt

CI 0a715416 Lint + Swift Lint failure standing, Appetize
queued; 776e730a all three failure (standing class).
Android 0210745b..ae0e158a ahead 2: genuine fcd9f46c
(default-avatar sentinel refused in MeshFetcher,
MaterialFetcher, SculptFetcher) plus a localization
test guardrail fix with no iOS contract.

iOS audit at 0a715416: the shared material predicate
`AvatarTextureSlots.isSentinelMaterialId` (the Android
MaterialFetcher mirror) was null/blank/invisible/BoM;
default-avatar was refused only on the prefetch path
(c1027 `isSentinelPrefetchAssetId`, whose test pinned
the material predicate unchanged) and sculpt refused
invisible/BoM only. A corrupt prim carrying the
default-avatar texture UUID in a mesh, material, or
sculpt slot would still enqueue a doomed fetch here.

Landed, Android scope verbatim:

- `isSentinelMaterialId` now includes
  `imgDefaultAvatar` (fcd9f46c). MeshLodStore inherits
  it exactly as Android MeshFetcher widened in the
  same commit; material peek/request seams,
  resolveUnownedTextureId, and the Build Studio
  material picker follow the shared predicate.
  `isSentinelPrefetchAssetId` is unchanged in body;
  its set now coincides with the material set.
- `SculptSentinelPolicy.isSentinelSculptId` now
  includes `imgDefaultAvatar`; the blank texture
  stays fetchable as a sculpt map, matching Android.
  WaterPrimMeshSupply inherits via the policy.
- Tests: default-avatar added to the Mirror999
  material sentinel list, the s1870 mesh/sculpt/water
  lists, and both s1900 snapshot lists; the c1027
  material-predicate-unchanged pin flipped to widened.

Owed: subsurface/post-unpack slices, morph Metal
wiring/eligibility, water uniform wiring, companion
host/session + catalog localization, resolver/bake/
TLS/editor/macro/hop/deselect/scene, on-device. Mac
default-avatar fetcher seam owed at gate (staged-only).
UNVERIFIED-ON-APPLE (no Xcode on this VM).
