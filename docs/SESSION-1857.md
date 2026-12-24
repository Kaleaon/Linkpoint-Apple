# Session 1857 (iOS): bulk undo host wiring

CI 4ca8cddd pending x3; 66b9987f Lint/Appetize queued, Swift Lint cancelled; 31d37bce Lint failure standing, Appetize cancelled, Swift Lint queued. Android 818574df..56b12ecd ahead1 icon migration, no iOS contract.

Landed the bulk recording half owed since s1853, over the c988 factories: `InventoryUndoCommand.bulkCommand(action:targets:succeededIds:destinationFolderId:destinationName:)` records exactly the succeeded targets in selection order (failed/blocked/never-attempted excluded, wear/detach/share and destination-less move record nothing), and `InventoryView.runBulkAction` tracks succeeded step ids and records before the cancellation early-return -- steps that succeeded before a cancel really happened, so they stay undoable -- using pre-execution targets for previous-parent return addresses and the pre-refresh snapshot for the destination name. One XCTest.

Still owed: applied/missing snackbar strings, hop controller/panel/HUD/QR/deep-link, deselect verb+signal (base first), scene hooks, on-device. UNVERIFIED-ON-APPLE (no Xcode here). Disk 55 GB at floor, source-only. Mirror out: mac bulk undo factories + host wiring + Edit-menu at gate.
