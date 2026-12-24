# Session 1856 — hop itinerary file store (iOS)

CI: 31d37bce pending x3; 2c185de1 Lint failure (standing),
Swift Lint + Appetize cancelled. Android 41541445..818574df
ahead 145, Stitch merge train; no bounded iOS contract taken.

## Landed

`HopItineraryFileStore` appended to `Linkpoint/SlurlParser.swift`
(no pbxproj change), mirroring Android `HopItineraryStore`'s
file layer placement-for-placement, on top of the s1855
schema-v1 persistence codec:

- Canonical scopes (`<gridCacheKey>_<64-hex-sha256>`, grid part
  re-sanitized via `GridWebDataStorePolicy.sanitize`, the iOS
  `GridCacheKey.sanitize` mirror) land at
  `<storage>/<grid>/<accountHash>/itineraries.json`; default
  storage is Application Support/linkpoint/hop_itineraries.
- Non-canonical scopes use a truncated SHA-256 directory name
  (first 16 digest bytes, Android `accountDirName`) so raw
  account names never reach disk; blank scopes resolve to nil
  and load as an empty snapshot.
- Legacy flat `itineraries_<24hex>.json` files (first 12 digest
  bytes of the lowercased scope, `default` when blank) migrate
  into the canonical location on first load via move, falling
  back to copy-through-tmp; a successful save removes the
  legacy file.
- Save writes through `itineraries.json.tmp` + rename with a
  direct-write fallback; saving an empty snapshot with no
  active tour deletes primary + legacy and prunes empty
  parents up to (never past) the storage root.
- `clearAccount` / `clearGrid` (blank key rejected, so the
  default namespace is never purged) / `clearAllGrids`, plus
  `perGridBytesOnDisk` / `sharedLegacyBytesOnDisk` /
  `totalBytesOnDisk` byte accounting and `matchesGrid`,
  all serialized on one lock as on Android.

6 XCTest in `ViewerUriParserTests.swift` (canonical placement
+ round-trip, hashed non-canonical directory, empty-save
deletion, legacy migration, clear account/grid/all with the
blank-grid guard, matchesGrid/canonical parse).

## Still owed (iOS hop parity)

Controller (bind/reset, pre-login staged imports, cross-grid
prompt, HUD state), Places panel + HUD pill, QR scan/import
sheet, `linkpoint://tour` deep-link routing. Also: bulk undo
recording, applied-missing snackbar strings, deselect
verb+signal (base first), scene hooks.

## Verification

swift_balance ([],0) on both files via vectors.py import;
python replica of the hash-prefix/parse rules; no trailing
whitespace. UNVERIFIED-ON-APPLE: no Xcode here. Disk 55 GB
at floor, source-only, no downloads.
