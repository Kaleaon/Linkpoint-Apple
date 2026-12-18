# Session 1527 \u2014 gesture loaded-metadata item+asset guard

Android 4e5eec5d ("Guard batch gesture loads by asset as well as
item") added `GestureEngine.mergeLoadedActiveGestures`: a loaded
gesture replaces an active entry only when BOTH itemId and
assetId still match, so a gesture deactivated or replaced while
its fetch was in flight is not resurrected/overwritten, and the
existing list is returned unchanged when nothing matched.

iOS audit: there is no active-gesture list or batch load to merge
into (`activeGestureIds: Set<UUID>` plus per-item fetch in the
editor). The equivalent stale-load surface is
`gestureMetadataByItemId`, keyed by item only and written
unconditionally after `fetchGestureAsset` in
`GestureEditorSheetView.loadExistingAssetIfNeeded` \u2014 a fetch
for a since-replaced asset would overwrite the current item's
trigger/shortcut badges.

Landed: pure `GestureLoadedMetadataPolicy` in
GestureAssetCodec.swift (`shouldCacheLoadedMetadata` +
batch `mergeLoadedMetadata`, unchanged-cache return),
`CommerceInventoryStore.cacheGestureMetadata(itemId:
fetchedAssetId:from:)` guarding against the item's current
assetId (removed item = no cache), editor fetch path wired to
it. Authored documents (create/save/initial draft) keep the
unguarded cache \u2014 they are the newest state. The fetched
document still opens in the editor even if the guard drops its
metadata, matching Android's return-even-when-inactive note.
4 XCTest mirroring Android GestureMergeLoadedTest cases.

CI at audit: 972b37d4 Lint-workflows FAILURE, Appetize
cancelled, Swift queued; head moved 558e7c2d -> 541a2262 during
audit (Stitch merges).

Verification: audit assertions, swift_balance, python replica.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
