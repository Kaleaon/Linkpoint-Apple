# Session 1588 — device/macOS next Swift layer + teleport poll

CI on fbefc67d: Lint workflows SUCCESS (PiP ratchet cleared),
Swift Lint FAILURE pre-existing, visionOS infra failure,
simulator tests ran with one failure
(testTeleportStoreInspectorResolutionTimeoutAndDisconnectCancellation,
fixed 120 ms sleep vs 50 ms timeout), device 6 errors,
macOS 8 errors.

Fixes:
- DockedPanelHostViews: area-search metadata is non-optional
  (`objectPropertiesByLocalId[...] ?? obj.worldMetadata`), so
  `meta?.` becomes `meta.` (fields stay optional).
- CommerceInventoryStore: `hasActiveSession` private ->
  private(set) for the docked take-eligibility reader.
- SharedMediaSheetView: `.linkpointFont(.title)` has no such
  LinkpointTextStyle case; use `.title2`.
- SessionBridge: radar display name falls back to
  "Unknown resident" when RLVa @shownames hides it
  (displayResidentName returns String?); avatar-distance
  closure annotated `(UUID?, Int64) -> Double?` and the
  non-existent `linkpoint_base.SceneObject` annotation dropped
  (element type inferred from scene.get/snapshot);
  group `acceptNotices` is KotlinBoolean? -> `?.boolValue ?? false`;
  dynamic byte-array conversion inlined (Self.data(from:) is
  private to CachingHttpBridgeAdapter); Uuid parse label
  `s:` -> `text:`.
- LinkpointApp: panelBuilders argument order
  onOpenAreaSearch before onOpenInventory.
- LoginView: RetainedChatSheetView row extracted to
  retainedLineRow (body failed to produce diagnostic).
- Teleport inspector timeout test polls up to 5 s instead of
  a fixed 120 ms sleep.

UNVERIFIED-ON-APPLE (Linux sandbox; CI is the compiler).
