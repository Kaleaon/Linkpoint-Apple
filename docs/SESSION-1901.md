# Session 1901 - LegacyMaterialFetcher sentinel refusal

CI d111cba0: Lint + Swift Lint completed/failure
standing, Appetize queued at probe; 22f02fab all
failure standing. Android ee0d0f0f..36950850
ahead16: water LOD grid, shared morph buffer,
subsurface skin, and post-unpack triage feature
trains owed as their own slices; bounded genuine
contract 36950850 fail closed for sentinel ids in
LegacyMaterialFetcher (glTF MaterialFetcher already
refused null/blank/invisible/BoM; legacy refused
only null, so a sentinel legacy slot enqueued a
doomed RenderMaterials fetch and put() stored under
the sentinel id).

iOS audit @d111cba0: no LegacyMaterialFetcher type
(code search 0); legacy resolution behind the base
bridge. Landed the policy seam in
CapabilityAssetSentinelPolicy (StreamingCache.swift),
iOS parameters only, no production caller invented:
isSentinelLegacyMaterialId = isSentinelId verbatim
(null/blank/invisible+transparent/BoM), and gates
for all six Android per-id paths --
mayRequestLegacyMaterial, mayServeLegacyMaterialPeek,
mayReportLegacyMaterialPending,
mayServeLegacyMaterialFailure, mayStoreLegacyMaterial
(put), mayInvalidateLegacyMaterial (invalidate
refused exactly as Android scopes it). 2 XCTest
Session1901LegacyMaterialSentinelTests (Android
sentinel vectors + transparent, ordinary passes).

Owed: Android water LOD/morph/subsurface/post-unpack
slices, companion host/session wiring + catalog
localization, resolver/bake/TLS/editor/macro/hop/
deselect/scene, on-device. Mac legacy-material seam
owed at gate (staged-only, no push).
UNVERIFIED-ON-APPLE (no Xcode on this VM).
