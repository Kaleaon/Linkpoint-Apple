# Session 1546 — remaining eight Swift compile errors from Appetize

CI on 87995067 (session 1545): Lint workflows SUCCESS,
Swift Lint & Format FAILURE (pre-existing), Appetize
FAILURE (run 50424166392). The simulator job named eight
distinct errors; this session fixes all eight:

- CommerceInventoryStore: `InventorySnapshot` has `rootId`,
  not `rootFolderId`; Marketplace-dismissal refresh now
  falls back to `rootId`.
- CommerceInventoryStore: the async
  `refreshInventorySnapshot() async -> InventorySnapshot`
  overload shadows the sync no-op inside async functions,
  so the three paste paths now `_ = await` it (the
  established spelling elsewhere in the file).
- CommerceInventoryStore: `mapSnapshotUploadError` switch
  missed `missingProfileFeedCapability`,
  `missingSendPostcardCapability`, and
  `invalidRecipientEmail`. The snapshot-share cases map to
  `AssetUploadBridgeError.invalidPayload` carrying the same
  messages `SnapshotUploadError.errorDescription` uses.
- NotecardEmbeddedItemsPolicy: `unrestrictedNextOwnerMask`
  was private but read by the notecard attachment picker in
  InventoryShoppingToolsViews; now internal.
- GridSearchView: `Group { switch ... }` failed generic
  inference (`R` could not be inferred). The switch moved
  into a `@ViewBuilder inspectorContent`; `body` applies
  the task/onChange modifiers to it. Same view tree.
- GridSearchView: `EventReminderNotificationsDeniedBanner`
  was defined in CalendarEventComposerView.swift, which
  Package.swift excludes from the SwiftPM target that
  includes GridSearchView. The banner struct moved to
  GridSearchView.swift verbatim; the Xcode app target
  compiles both files either way, and Calendar/GroupChat
  call sites are unchanged.

Remaining Appetize layers: linkpoint-base XCFramework
Kotlin/Native failures, visionOS SDK availability, and
whatever the compiler names next once these clear.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode); verified by
swift_balance and readback.
