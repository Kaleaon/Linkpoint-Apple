# Session 1874 (iOS) — .oxp export audit sentinel policy

Android delta since 328100a5: one genuine commit,
1a6b296c "Ignore sentinel material and BoM texture
ids in .oxp export audit". OxpExportCoordinator
filtered only the null UUID when collecting PBR
material ids, legacy Blinn-Phong material ids,
embedded material textures, and referenced
face/light/sculpt textures, and the adapter's
fetchLegacyMaterials did the same: a blank/invisible/
BoM sentinel in a material slot was audited as a real
material (and could be prefetched or sent to
RenderMaterials), and a BoM sentinel in a texture
slot audited as a missing/blocked texture though it
names no asset.

iOS audit @d0b430a1: no OxpExportCoordinator or
export-audit type exists (the only export surface is
.glb), so this lands the policy seam that coordinator
must consume, in CapabilityAssetSentinelPolicy
(StreamingCache.swift, s1871/s1873):

- mayAuditMaterialId refuses the full sentinel set
  (null/blank/invisible/transparent/BoM) for
  collection, audit, prefetch, and legacy resolution.
- mayAuditTextureId refuses only null/BoM; blank,
  built-in invisible, and transparent textures stay
  auditable and bundled, matching the raw-export
  fetch refusal (s1873).
- mayIndexInventoryAssetIdForExport: an inventory
  record claiming the null UUID or a BoM sentinel
  never indexes as an eligibility match; blank and
  invisible records still index, exactly as Android's
  inventoryByAssetId.
- auditableMaterialIds / auditableTextureIds:
  sentinel-filtered, de-duplicated, first-seen order
  preserved (Android distinct()).

Two XCTests (Session1874OxpAuditTests appended to
EepSettingsPolicyTests.swift). CI at session start:
d0b430a1 Lint failure standing, Swift Lint/Appetize
pending; 1bb796af Lint failure, others queued.

UNVERIFIED-ON-APPLE (no Xcode on this VM); disk
50 GB below the 55 GB floor, source-only, no
downloads. Still owed: land c1002 diagnostics ARC
host stage + BugReportsView mount, hop deep-link/QR,
deselect base-first, scene hooks, bump-core API
reconciliation, world-Places mount, .oxp export
coordinator consuming this seam, on-device.
