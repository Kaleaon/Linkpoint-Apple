# Mirror cycle 1100 (iOS)

Android 6c272961..6f7c1114 (ahead 14, mostly
merge train): genuine d9231275 shared
compact-height sheet / docked-panel scroll
contract (CompactChromeScrollContract.kt),
plus already-known d3296add/d1224999 fixes.
Apple 07c3a158..613f447e is s2001 panel-header
(origin extraction, not duplicated). CI
613f447e + 07c3a158: all completed/failure
standing.

New Android verdicts landed as
`CompactChromeScrollContractPolicy` in
`SheetPaneTitlePolicy.swift` (s1941 already had
the 72pt floor, unified verdict and height
clamp): effective compact min body height =
72 + fixed body-header reserve (emoji picker
124pt, region debug 56pt; unspecified/garbage
defaults, negatives coerce to 0), adaptive
list/grid mode (lazy pinned, non-lazy column /
chunked rows under unified scroll), and the
unified grid column formula. XCTest vectors
cover defaults, reserves, garbage, modes and
columns.

iOS parameters: dp -> pt 1:1, measured
safe-area-bounded sheet heights, fixed-header
reserve is the in-body search/tab strip, never
the navigation bar. Host wiring owed: emoji /
region-debug sheets declaring reserves,
adaptive containers in sheet hosts, terrain
docked scrollable body (Android opt-in only
when camera controls collapsed).

UNVERIFIED-ON-APPLE (no Xcode here); replica
11/11 and swift balance only.

Queued: cdf361c4 badged-icon offset / Frutiger
header / LiquidGlass book rail; 8da3b522
minimap pill / dialog footer +2 / inventory
heading / chip order; 15db9287 phototools
footer; ellipsize/POS-LINK/LocalMesh/
segmented hosts; panel-header two-row host.
