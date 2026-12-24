# Session 1870 (iOS): mesh + sculpt sentinel refusal

Android 38736071 (Refuse sentinel texture ids in
MeshFetcher and SculptFetcher), audited at
Linkpoint-Apple 59105452. Android delta since
790bde89 was 52 commits, mostly Stitch merges; the
head commit is the genuine contract. iOS gaps:
MeshLodStore (the MeshFetcher mirror) refused only
the null UUID (s1864), Sculpt.swift had no fetcher
seam at all, and WaterPrimMeshSupply accepted any
asset id including null/invisible/BoM.

Landed, iOS parameters (per-session stores, no UI
surface; no fetch is the point):

- MeshLodStore.isSentinelId delegates to
  AvatarTextureSlots.isSentinelMaterialId (c999:
  null/blank/invisible/transparent/BoM), guarding
  request/peek/failure and the noteDownloaded /
  noteDecoded / noteFailed feed points. The
  transient-capability eviction stays unguarded for
  poison cleanup.
- SculptSentinelPolicy appended to Sculpt.swift (no
  pbxproj change): isSentinelSculptId is invisible
  or BoM only -- the blank texture stays fetchable
  as a sculpt map, verbatim Android -- with
  mayRequest/mayServePeek/mayServeFailure also
  refusing null (Android refuses it in the cache
  layer beneath SculptFetcher).
- WaterPrimMeshSupply refuses the common set
  (null/invisible/BoM) at request, noteSupplied,
  supplySculptTexture (false, no failure tombstone),
  noteFailed, peek/peekSkin/peekTriangulated/
  peekLocalBounds/revision, and hasFailed. Blank
  stays allowed in this shared mesh+sculpt id
  space; a blank mesh id is refused by MeshLodStore,
  which knows it is a mesh.

Three XCTests (Session1870SentinelTests). CI at
session start: 59105452 Lint failure standing,
Appetize / Swift Lint pending; 6d6acbdd Lint
failure, Swift Lint / Appetize queued.

UNVERIFIED-ON-APPLE (no Xcode on this VM); disk
51 GB below the 55 GB floor, source-only, no
downloads. Still owed: diagnostics-sheet ARC
caller, bump-core API reconciliation, world/Places
mount HopHudHostView + HopPanelHostView, hop
deep-link/QR, deselect base-first, scene hooks,
future SculptFetcher/MaterialFetcher port boundary
refusal, on-device.
