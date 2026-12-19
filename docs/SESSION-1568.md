# Session 1568 — Notecard CRLF parse fix + localization allowlist

CI f6e63b02: Lint workflows + guardrails FAILURE (localization
lint 10 errors), Swift Lint FAILURE (pre-existing SwiftFormat),
Appetize FAILURE. Simulator SwiftPM tests now compile and run
(s1567 import guard held): 19 assert lines / 17 failing tests,
then a Fatal error Index out of range in
NotecardEmbeddedItemsPolicyTests
testModifiedEmbeddedItemsRoundTripPreservesUntouchedEntriesByteExact
(items[0] after count assert 0 != 1), truncating the suite.
macOS/iOS-device/visionOS still base XCFramework Kotlin/Native.

Fixes:

1. Notecard CRLF (production): embeddedItemNames and
   parseSingleEmbeddedEntry split the decoded block with
   split(whereSeparator: { $0 == "\n" }). Swift treats "\r\n"
   as a single grapheme cluster, so that separator never matches
   inside a CRLF block: names came back [] and parseEmbeddedItems
   returned 0 items for CRLF entries (LF fixtures passed). Both
   parsers now normalize CRLF/CR to LF in the decoded copy
   before splitting; raw entry bytes (byte-exact round-trip)
   are untouched. This also removes the suite-truncating crash.

2. Localization lint: shell.minimap.bearing_elevation_badge
   "{bearing} \u00b7 {badge}" is placeholder-only, identical in
   every locale by construction; added to the global
   passthrough allowlist (sorted), same class as
   shell.minimap.distance_meters / waypoint_row_*.

Replica CRLF name extraction PASS, allowlist re-parsed sorted,
swift_balance clean. UNVERIFIED-ON-APPLE; CI is the proof.
Remaining runtime clusters: accessibility audits 2,
AppLocalization ratchet 3 literals, LocalizedStrings count,
AppLanguage autonym, Diagnostics persisted session, EEP +
ExtEnvironment, Filament 3, GroupInfo 2, sound 2,
LiveRegions trim.
