# Session 1846 (iOS): worn-item delete / empty-trash guards

Android a19e6e13 ("Enforce worn-item guards across
destructive session and UI flows") extended the existing
worn-item Trash guard to permanent deletion and folder
emptying: `InventoryActionLogic.capabilitiesFor` now
takes `activeWornItemIds`, an actively worn item loses
`canDeletePermanentlyWithConfirm`, and a folder with a
worn descendant loses permanent-delete and
empty-Trash/Lost-and-Found. iOS `capabilitiesFor` had no
worn input at all, so a worn item in Trash still offered
permanent delete and Trash still offered Empty over a
worn descendant.

This session mirrors the capability contract in iOS
parameters: `InventorySnapshot.hasWornDescendant`
(subtree walk over loaded items, empty worn set is
false), `capabilitiesFor(..., activeWornItemIds:)`
defaulting empty so existing callers are unchanged,
folder delete + Empty Trash gated on no worn
descendant, item permanent delete gated on not
actively worn. Move-to-Trash capability is deliberately
not gated here, matching Android (the session guard
owns that path). Live wiring: the action sheet passes
`CommerceInventoryStore.activeWornItemIds` (worn
wearables + COF attachments, link targets resolved).
iOS has no separate empty-Lost-and-Found capability
field, so nothing was invented for it. Session-side
typed notices (`WornItemCannotDelete` etc.) belong to
the base session and are not duplicated in the shell.

1 XCTest (worn item, worn-descendant Trash empty,
descendant scope, sibling subtree unchanged).
UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror
out: macOS worn-item guards owed at the mac gate.
