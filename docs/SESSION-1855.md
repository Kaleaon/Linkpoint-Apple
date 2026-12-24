# Session 1855 - hop itinerary persistence codec

Date: 2026-12-23 (America/Chicago). CI at probe: 2c185de1
pending x3; bb1684f4 Lint completed/failure (standing),
Swift Lint cancelled, Appetize queued. Android
6232d6b6..41541445 ahead53 (OpenSim suitcase/hop/IAR train,
HUD look work, EventQueue recovery, merge repairs); no
bounded iOS contract taken from that train, so the queued
hop persistence chunk was taken instead.

## Landed

`HopItineraryPersistenceCodec` appended to
`Linkpoint/SlurlParser.swift` (no pbxproj change), mirroring
Android `HopItineraryStore.encode`/`decode` at 41541445
schema v1 field-for-field: DTO defaults (128/128/30,
PENDING), defaults encoded, nulls omitted, unknown keys
ignored, other schema versions refused, missing required
id/title/regionName (stop) or id/name (tour) refused.
Decode repairs match Android: blank ids get fresh UUIDs,
blank tour name -> "Hop Tour", blank stop title -> raw
region name, region trimmed, unknown status -> pending,
blank SLURL rebuilt via `canonicalSlurl`, active id and
pause survive only when the tour still exists. 4 XCTest in
`HopItineraryPersistenceCodecTests` (round-trip + null
omission, schema/garbage refusal, defaults+repairs,
valid active+pause).

## Still owed (iOS hop parity)

File store (account+grid-scoped placement, legacy
migration, clear/byte accounting), controller (bind/reset,
pre-login staged imports, cross-grid prompt, HUD state),
Places panel + HUD pill, QR scan/import sheet,
`linkpoint://tour` deep-link routing. Also: bulk undo
recording, applied-missing snackbar strings, deselect
verb+signal (base first), scene hooks.

## Verification

swift_balance ([],0) on both files via vectors.py import;
python replica of the decode-repair fixture; no trailing
whitespace. UNVERIFIED-ON-APPLE: no Xcode here. Disk 55 GB
at floor, source-only, no downloads.
