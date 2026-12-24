# Session 1900 - sentinel loadedMeshes/loadedSculpts snapshots

CI d9d5a123 queued/pending x3; a8882f33 Lint failure
standing, Appetize + Swift Lint cancelled.
Android e485827a..94f1341e ahead 1, genuine:
94f1341e fail closed for sentinel ids in
loadedMeshes/loadedSculpts bulk snapshots (per-id
peek/request/failure already refused; a legacy
poisoned entry still reached snapshot consumers).

iOS audit @d9d5a123: no loadedMeshes/loadedSculpts
or completedEntries seam existed. MeshLodStore feed
points already refuse the full sentinel set
(null/blank/invisible/BoM, s1870) and SculptSentinel
Policy refuses null/invisible/BoM (blank kept, real
texture asset), but there was no bulk snapshot seam
for diagnostics/offline consumers to read safely.

Landed:
- MeshLodStore.loadedMeshes() -> [MeshLodKey:
  DecodedMeshRecord], filtering sentinel asset ids
  (LOD distinction preserved, unlike Android per-id
  map; removal/clear unguarded).
- SculptSentinelPolicy.mayServeInSnapshot +
  loadedSculpts(from:) generic completed-entries
  filter (null/invisible/BoM dropped, blank kept).
- 2 XCTest Session1900SnapshotSentinelTests
  (Android snapshot-empty vector + ordinary/blank
  kept).

Owed: companion host/session wiring + catalog
localization, resolver/bake/TLS/editor/macro/hop/
deselect/scene, on-device. Mac companion start gate
owed at gate (staged-only, no push).
UNVERIFIED-ON-APPLE (no Xcode on this VM).
