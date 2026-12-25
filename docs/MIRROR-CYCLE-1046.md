# Mirror cycle 1046 (iOS): unloaded-item move invalidation

Android head fa83565c (soft-key announce-once) has no iOS SoftKey
surface to translate (touch single-window shell), and fdf6eb49 is
test-gate adaptation. Taken from the queued list: fcf8348f
invalidate loaded destination folder on unloaded item moves.
Bulk-upload 9550d392, GLES retained f2247af9, AO 53f3391c and
audio c1b33db6 remain owed.

Android semantics (read live at fcf8348f): moving an item the local
state does not know into a loaded destination drops that folder
from `loaded`; if it is the last-opened folder a best-effort
background refresh is scheduled (guard re-checked at run time:
still open and still unloaded), and bulk move/trash defer and
coalesce those refreshes per folder until the batch ends.

iOS audit @b135ee27: InventorySnapshot carries `loaded`, but no
move-invalidation decision existed (no lastOpenedFolder /
invalidateLoaded seam). Landed InventoryUnloadedMoveInvalidationPolicy
in Inventory.swift: decision(itemKnownLocally:destinationLoaded:
destinationIsActive:inBulkOperation:), coalescedDeferredRefreshes,
and shouldRefreshActiveDestination guard, expressed for the single
open iOS inventory surface. XCTest x3.

Host wiring queued: move call sites consulting the policy and
scheduling the refresh. UNVERIFIED-ON-APPLE (no Xcode on this VM).
