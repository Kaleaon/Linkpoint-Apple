# Session 1439 — G-702-1 RLVa state into chat host

CI at session start: head `4768984d` Lint +
Swift Lint & Format SUCCESS, Appetize pending;
`d6b242c1` lints SUCCESS, Appetize in progress;
`c7091990` lints SUCCESS, Appetize FAILURE (known
build layers). Landmark insertion stays queued:
`InventoryItemInfo` carries no region/position, so a
landmark SLURL cannot be built without inventing one.

Landed the RLVa remainder of G-702-1 for the chat host:

- `CockpitDragDropPolicy.restrictions(fromRlvaStore:)`
  maps live `RlvaRestrictionStore` state to drop
  restrictions with Android PR #1252's host wiring:
  `rez`/`edit`/`share` via `isRestricted`, outfit via
  `canAddOutfit()`. iOS has no `canAddAttach()` gate
  yet, so `addattach` reads the store's generic
  restriction record. A disabled store maps to
  allow-all, matching every store query's own guard.
- The IM thread drop host now routes against
  `commerceInventoryStore.rlvaRestrictions` instead of
  an empty restriction set, so an RLVa `@share=n`
  rejects the drop before any confirmation is shown.
- Confirm re-checks live state: a share restriction
  arriving while the alert is up stops the send; the
  give verb's own permission guards still run at send.
- 1 XCTest: all five gates map from an enabled store,
  share-blocked chat drop rejects, disabled store is
  allow-all.

Catch-up G-702-1 remainder: landmark insertion (needs
landmark target data on the item/payload), world drop
verb host (rez/texture/wear, now able to consume the
same restrictions mapping), Pencil hover/squeeze host,
Xcode/VoiceOver proof. G-698-1 post-disconnect strip
and G-701-1 remainders remain. UNVERIFIED-ON-APPLE.
