# Mirror cycle 987 (iOS leg) - hop itinerary snapshot + reducer

Date: 2026-12-23 (America/Chicago). Target (a): Android
17c6509c..6232d6b6, Apple c816ce0c..bb1684f4. s1853 undo live
wiring (e03cd8e2) and s1854 hop-tour codec (bb1684f4) verified
landed, not duplicated. CI at probe: bb1684f4 pending x3,
e03cd8e2 Appetize cancelled / Swift Lint queued / Lint in progress.

## Landed

`HopItinerarySnapshot` + `HopItineraryReducer` appended to
`Linkpoint/SlurlParser.swift` (no pbxproj change), mirroring
Android `viewer-data/.../HopItineraryStore.kt` reducer at
6232d6b6 transition-for-transition: create (blank name -> "Hop
Tour", prepend, 50 cap), rename (blank no-op), move (clamped),
duplicate (suffix, fresh ids, stops reset pending, inserted after
source), delete (clears deleted active + pause), restore (refuses
duplicate id, clamped index, active restore only into empty slot),
add/remove/restore/move stop (64 cap, restore refuses duplicate
stop id), toggle visited, markArrivalVisited (preferred stop wins
when region-compatible, blank region matches preferred only,
case-insensitive region), deferStopAndSelectNextOpen (deferred +
next pending), importTour (blank name -> shared-tour default,
fresh ids, pending reset, caps). 6 XCTest in
`HopItineraryReducerTests`.

Choice note: this is the smallest genuine queued chunk - pure
state transitions the store/controller/panel all consume, ahead
of persistence or UI. Bulk undo, deselect (base-first), and scene
hooks remain queued; no smaller Android contract gap was taken
from the 17c6509c..6232d6b6 train.

## Still owed (iOS hop parity)

File persistence (account+grid-scoped JSON, schema v1, legacy
migration), controller (bind/reset, pre-login staged imports,
cross-grid prompt, HUD state), Places panel + HUD pill, QR
scan/import sheet, `linkpoint://tour` deep-link routing. Import
sheet must be single-window, 44pt, safe-area aware, never
auto-teleport across background/foreground. Also: bulk undo
recording, applied-missing snackbar strings, deselect verb+signal
(base first), scene hooks.

## Verification

swift_balance ([],0) on both files via vectors.py import; python
replica of the reducer transitions; no trailing whitespace.
UNVERIFIED-ON-APPLE: no Xcode here. Disk 55 GB at floor,
source-only, no downloads.
