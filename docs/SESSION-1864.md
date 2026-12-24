# Session 1864 - MeshLodStore null-UUID fail-closed

CI c1b04db1 pending x3; e3622892 Swift Lint cancelled,
Lint/Appetize queued. Android 8ada2dd6..933d4696 ahead
1: MeshFetcher fails closed on the null UUID
(request/peek/peekCached/peekNonBlocking/metadata/
failure, forceRetry included, no fetch issued).

iOS audit: no MeshFetcher type; MeshLodStore
(MeshLod.swift) is its documented mirror and had no
null-id guard -- request(null) would start a download
marker and the feed points would cache a poisoned
entry served to every "no mesh" caller.

Landed: private isNullId helper (Android isNullUuid
equivalent) guarding request (false, no marker), peek
(nil, both forms), failure (nil), and the feed points
noteDownloaded/noteDecoded/noteFailed (cache nothing
for the null id -- the iOS cache-entry adaptation of
Android never fetching/caching it). 1 XCTest covering
all entry points, zero counts, and a real id still
working. No pbxproj change (existing files).

Owed: mount HopHudHostView on the world screen with
controller ownership, land c994 hop panel presentation
+ sheet/host wiring, hop deep-link/QR, deselect
base-first, scene hooks, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM); disk 52 GB
below the 55 GB floor, source-only, no downloads.
