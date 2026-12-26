# Session 2005 - Region-debug transcript heights

CI 6400b344 (mirror cycle 1102) and 00009835: Lint /
Swift Lint / Appetize all completed/failure
(standing class). Android c03081c0..c10f2f32 ahead 4:
spotless imports, 127758d5 region-debug transcript
floor, c10f2f32 leading-signed badged tab offset for
RTL (Android now matches the s2002 leading-coordinate
verdict; no iOS change) plus ChatScreen reindent.

Taken: 127758d5. Under unified scroll the transcript
fixed height is
max(clampHeightBoundsToViewport(windowHeight,
minHeight = 120.dp).first, 72.dp) -- the clamp alone
measured 63/67/46dp on crushed viewports, below the
72dp compact min body floor, so the floor applies
after clamping even past the visible window (the
unified parent scroll absorbs it). Pinned branch:
viewportBoundedHeightIn(minHeight = 220.dp).

iOS audit at 6400b344: no region-debug console host
yet (code search 0); c1100 has the 56pt header
reserve, s1941 the clamp. Landed the verdict seam on
CompactChromeScrollContractPolicy in
SheetPaneTitlePolicy.swift:
regionDebugTranscriptUnifiedHeightPt (120 request
clamped to window, floored 72; unknown/non-finite
window keeps 120, negative floors to 72) and
regionDebugTranscriptPinnedBoundsPt (220 clamped to
available). 4 XCTest.

Host wiring owed: region-debug console sheet
consuming reserve + transcript heights + adaptive
list mode. Remaining queued: 2f76d674 frosted
labelProvider scope, cdf361c4 Frutiger/book-rail,
8da3b522 minimap/dialog-footer/chip-order, 15db9287
phototools footer, slider numeric-editor host,
IM close sibling host (c1102).

UNVERIFIED-ON-APPLE (no Xcode here); replica and
swift balance only. Disk 53G below floor,
source-only.
