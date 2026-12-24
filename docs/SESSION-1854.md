# Session 1854 (iOS) - hop-tour share/import codec (c986 staged, landed)

Date: 2026-12-23 (America/Chicago). Platform: Kaleaon/Linkpoint-Apple
only. Parent: e03cd8e2 (s1853 inventory undo live wiring).

## Why

Mirror cycle 986 staged this slice while s1853 held the lock; iOS had
no hop-itinerary code at all (HopItinerary/HopTour search: 0 hits),
while Android ships HopItineraryCodec.kt. SlurlParser.swift was
verified unchanged since c816ce0c (only s1853 inventory files moved),
so the stage landed as written.

## Landed

- HopStopStatus / HopItineraryStop / HopItinerary (counts,
  isCompleted, pending-then-deferred nextActionableStop) /
  DecodedHopTour / HopTourShareCodec appended to
  Linkpoint/SlurlParser.swift (already in pbxproj, no project edit):
  canonicalSlurl, encodePlainText, encodeQrPayload, decodeQrUri,
  decode. Formats mirror Android: linkpoint://tour, ~ / ; separators,
  URLEncoder %20 semantics, 2200-byte QR cap, 64-stop import cap,
  default name "Shared Hop Tour". Reuses SlurlParser.parse and its
  default/min/max constants.
- 7 XCTest cases appended to ViewerUriParserTests.swift as
  HopTourShareCodecTests.

## Still owed

Hop store/reducer (account+grid scoping, persistence), controller
(bind/reset, visited-on-arrival, defer-on-full, cross-grid prompt,
undo tokens), Places panel + HUD pill, QR scan/import sheet,
linkpoint://tour deep-link routing. Import sheet must be
single-window, 44pt, safe-area aware, never auto-teleport across
background/foreground. Also: bulk undo recording, applied-missing
snackbar strings, deselect verb+signal (base first), scene hooks.

## Verification

swift_balance ([],0) on both files via vectors.py import; stage
replica 6/6 at c986; no trailing whitespace. CI e03cd8e2
queued/pending x3, c816ce0c Lint+Swift Lint completed/failure
standing class. Android 7c2e8aa5..69f44d41 ahead 82 Stitch train, no
bounded iOS contract taken. UNVERIFIED-ON-APPLE: no Xcode here.
Disk 55 GB at floor, source-only.
