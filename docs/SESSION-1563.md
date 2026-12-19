# Session 1563 - last SwiftPM test stale-API batch

CI 38769b0d (s1562): Lint workflows SUCCESS, Swift Lint
FAILURE (pre-existing), Appetize FAILURE. Simulator SwiftPM
test compile: 10 unique Swift errors, down from 29 (s1562
ten-file batch cleared). macOS/iOS-device/visionOS jobs still
fail in the base XCFramework Kotlin/Native compile.

## Landed (test files only)
- InventoryShoppingTools: capabilities(for:) ->
  capabilitiesFor(state: InventorySnapshot(), target:) (the
  visibility row derives canOwnerModify from the item itself).
- LindenSpendGuardrail: overflow fixture split into typed
  sub-expressions (compiler type-check timeout); onBuyObject
  returns .sent(destinationFolderId:notice:) with a fresh
  folder UUID and nil notice.
- LiveTaskInventory: setBaseCapabilities ->
  applyBaseCapabilities(.allLive).
- NotecardEmbeddedItems: inventorySnapshot assignment ->
  applyInventorySnapshot(...) (private(set) setter).
- PredictivePreload: markResidentFull ->
  markResidentFullForTest(_:resident: true).
- ShapeStudio: onLinkNewShapeToCof closure returns Void,
  not nil.
- WearablesController: AgentMatch .matches -> .selfAgent.

Expected next: simulator test target compiles; runtime test
failures (if any) become visible for the first time.
UNVERIFIED-ON-APPLE (no Xcode in sandbox; simulator owed).
