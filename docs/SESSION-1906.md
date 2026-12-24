# Session 1906 (iOS) - default-avatar sentinel in BuildStudio asset paths

CI 2658c2fd and 5fe9b648: Lint / Swift Lint /
Appetize all completed/failure (standing class).
Android 56a3bedc..e42c15fc ahead 50 (icon parity,
poser, group-notice digest, companion caps, water
quad, subsurface, BuildStudio cache bound, and
more; the rest owed to later audits). Taken slice:
890fdbc, default-avatar sentinel refused in
BuildStudioAsyncAssetResolver, LegacyMaterialFetcher,
OxpExportCoordinator's material predicate, and
isSentinelTextAssetId.

iOS audit at 2658c2fd: three of the four already
inherit the refusal -- isSentinelLegacyMaterialId
delegates to isSentinelId, the Oxp material
collection filters !isSentinelId, and every text
door (notecard/landmark/LSL) gates on
CapabilityAssetSentinelPolicy.mayFetch; all reach
isSentinelMaterialId, widened to imgDefaultAvatar
in session 1904. The genuine gap was BuildStudio:
BuildStudioAssetPickerPolicy.isSentinelAssetId was
still null/invisible/BoM only, so peekMesh,
peekSculpt, and collectPendingAsyncAssets would
serve or queue a default-avatar mesh/sculpt id
(peekBaseMaterial already refused it via the
material set). Blank stays kept for mesh/sculpt,
exactly as Android scopes it; Oxp's texture
predicate likewise unchanged.

Landed:

- imgDefaultAvatar added to isSentinelAssetId, with
  the material/asset comments naming it.
- Mirror-1015 test extended verbatim-style: project
  provider would bundle default-avatar, yet
  peekBaseMaterial/peekMesh/peekSculpt return nil
  without consulting it, and collect queues neither
  the default-avatar material nor mesh/sculpt ids.
- Legacy-material comment in StreamingCache names
  default-avatar and the inheritance route.

iOS parameters: single-window touch app; BuildStudio
sheet is session-scoped behind the one scene; no
safe-area/lifecycle/entitlement surface touched.
Owed: Android delta remainder past 890fdbc (poser,
group-notice digest, companion caps, water quad,
subsurface known-skin, BuildStudio cache LRU, icon
parity), subsurface/post-unpack, morph Metal
wiring/eligibility, water uniform wiring, companion
host/session + catalog localization, resolver/bake/
TLS/editor/macro/hop/deselect/scene, on-device.
Mac BuildStudio default-avatar seam owed at gate
(staged-only). UNVERIFIED-ON-APPLE (no Xcode here).
