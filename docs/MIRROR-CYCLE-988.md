# Mirror cycle 988 (iOS) - bulk undo command factories

Date: 2026-12-23 (America/Chicago). Target verified:
Apple 2c185de1..31d37bce = s1855 hop persistence codec
(ahead1/behind0, 3f +336/-0, not duplicated); s1856 then
landed hop file store 66b9987f during this leg, so this
chunk lands on top of it (its files untouched by s1856).
Android 6232d6b6..818574df ahead198 Stitch/OpenSim
suitcase-hop-IAR train; no bounded iOS contract in it
outranked the queued bulk-undo item (s1855/s1856 also
took none from that train).

## Landed

`InventoryUndoCommand.bulkMoveCommand` /
`bulkTrashCommand` appended to
`Linkpoint/InventoryTabsSharingPolicy.swift` (no
pbxproj change): the multi-select recording factories
session 1853 left owed. One command per completed bulk
action, selection order preserved, duplicate ids keep
first occurrence, root folders dropped (no parent to
return to), bulk move drops already-in-destination
targets, nil when nothing recordable remains.
Permanent deletion is never recorded, as on Android.
The plan/executor from cycle 985 + s1853 already handle
bulk commands once recorded (bulk-as-sequential-singles
on iOS, no bulk verb). 2 XCTest in
`InventoryUndoStateTests` (factory filtering/order/nil
cases; recorded bulk trash plans one `trashBulk`
action on redo).

## Still owed

Bulk host wiring (multi-select move/trash call sites
record on success via these factories), applied/missing
snackbar strings, hop controller/panel/HUD/QR/deep-link,
deselect verb+signal (base first), scene hooks,
on-device proof. Mirror: macOS bulk undo factories +
Edit-menu wiring owed at the mac gate, in macOS
parameters.

## Verification

swift_balance ([],0) on both files via vectors.py
import; python replica of the filtering rules 5/5; no
trailing whitespace. UNVERIFIED-ON-APPLE: no Xcode
here. Disk 55 GB at floor, source-only, no downloads.
