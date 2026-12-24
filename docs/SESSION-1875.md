# Session 1875 (iOS)

- CI: da0c55c3 queued/pending x3; 104899de Lint
  failure standing, Swift Lint queued, Appetize
  pending. Android 27ad84c5..d4287f77 ahead33
  Stitch merges only.
- Chunk: Android 27ad84c5 (sentinel task-asset ids
  masked, sentinel task/item ids refused) mirrored
  to iOS. Audit @da0c55c3: no fetchTaskAssetBytes,
  BulkScriptRecompiler, or OxpExportCoordinator on
  iOS, and CommerceInventoryStore's notecard-save
  readable-asset check treated only the null UUID
  as unreadable.
- Landed: CapabilityAssetSentinelPolicy gains
  readableAssetId (nil for missing/sentinel),
  taskTransferRefusal (verbatim Android messages,
  task checked first), effectiveTaskOwnerId
  (sentinel/missing owner falls back to the agent),
  effectiveTaskAssetId (masked to the null UUID),
  bundledContentAssetId (item id when masked, never
  a sentinel), and taskContentFetchRoute
  (masked/script/notecard task-transfers with a
  readable task; sentinel task/item never
  transfers, readable asset raw-fetches).
  mayIndexInventoryAssetIdForExport widened from
  null/BoM to the full sentinel set per 27ad84c5,
  with the s1874 assertion updated.
  CommerceInventoryStore readableAssetId now
  consumes the policy. 2 XCTest
  Session1875TaskAssetTests.
- UNVERIFIED-ON-APPLE (no Xcode on this VM); disk
  below the 55 GB floor, source-only, no downloads.
