# Session s2016 (iOS) - authoring/estate error specs

Android f016491c..7be14e1c is ahead 68 (mostly snapshot/test
and merge traffic). The genuine iOS contract in it is
d7141451, which localizes material, pathfinding and
region-debug-console errors through typed error-to-spec
mapping; the LLUDP number alignment (a8f10700) belongs to
linkpoint-base, not this shell, and inventory link filters
(4a01bbe6) stay queued behind their host.

Landed the typed spec layer in LocalizedMessage.swift:
MaterialAuthoringErrorKind (15 cases), PathfindingErrorKind
(12) and RegionDebugConsoleErrorKind (6), each resolving to
a LocalizedMessage with Android's branch rules (trimmed
non-blank name/detail picks the named/detail variant, HTTP
status picks the status variant), the material/pathfinding
fallback keys and log tags, and the build-studio pathfinding
resolution order (host message, last typed error, fallback).
All 43 emitted keys were missing from Localizable.xcstrings;
added them in all 11 locales with values taken
programmatically from Android res at 7be14e1c (473 values,
positional %1$s/%2$d converted to the catalog's named
{name}/{detail}/{capability}/{status} placeholders, JSON
re-parsed 6485 -> 6528 keys). XCTest pins the branch rules;
a replica asserts the Swift-emitted key set equals the
catalogued set exactly.

Owed: material-editor / estate-pathfinding / region-debug
host call sites adopting the specs, inventory link
visibility filters, outfits/terrain/particle-chip hosts,
on-device. UNVERIFIED-ON-APPLE (Linux, no Xcode).
Mac authoring/estate seam owed at gate, staged-only.
