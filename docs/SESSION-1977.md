# Session 1977 (iOS): nil UUID is no outfit folder

CI at session start: b8acf389 and f9b49932 all
completed/failure (Lint, Swift Lint & Format,
Appetize -- standing). Not green.

Android 241d0abb..b70f95be ahead1: nil UUID is
no identity in lease, lookbook and direct-share
ids. iOS has no RentLease or InboundShare /
DirectShare host (code search 0), so those arms
have no iOS surface yet. The lookbook arm is
live: OutfitLookbookStore parsed nil-stem
thumbnail and .asset_id sidecar file names back
to the nil UUID, so a nil-stem file listed as an
outfit folder (offline entries, thumbnail
collection, orphan prune), a persisted nil pin
loaded and saved back, and a thumbnail could be
saved for the nil folder.

OutfitLookbookStore now gates every arm on
isNilFolderId / validFolderId (partial-zero ids
kept): folderId(fromThumbnailFileName:) and
folderId(fromSidecarFileName:) return nil for a
nil stem; isPinned / togglePin / setPinned
refuse the nil folder (toggle returns false);
saveThumbnailDataInternal refuses it, covering
both save entry points; both pinned-id readers
drop a persisted nil pin and persistPinnedIds
never writes one back. Nil-stem files on disk
are skipped by listing/prune, not deleted --
matching Android's listing exclusion.

XCTest covers the helper, both file-name
parsers, pin/save refusal, and legacy persisted
nil-pin load. UNVERIFIED-ON-APPLE (no Xcode;
balance/replica proof only, CI pending).
