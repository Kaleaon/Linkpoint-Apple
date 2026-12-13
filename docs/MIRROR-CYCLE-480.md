# Mirror cycle 480 (iOS) — AISv3 batch links / bounded-parallel COF sync

Android PR #259 merge `d92d55df` (9f +1130/-213, PAT-read):
`AisLinkRequest`, `createLinks` chunked at 50 (one
`POST /category/{folderId}` per chunk, LLSD `links` array),
`_embedded.links` JSON/LLSD matching by `target_id`/`linked_id`,
`deleteItems` bounded at 6 concurrent AIS deletes with strictly
sequential UDP fallback (absent AIS / 405 / 501), concurrent
outfit+COF folder fetch, COF stale+folder-link deletes in one
pass and item+base-folder links in one batch. Round trips
`2 + D + N + 1` -> `1 + ceil(D/6) + ceil(N/50)`.

iOS bounded chunk: `AisBatchCofSyncPolicy.swift` pure contract +
8 XCTest. Live AIS/UDP/session verbs are base U-67; LLSD entry
parsing is base-supplied, JSON forms parsed here. No new surface:
the outfit sheet keeps its 44pt touch floor and single-window
form; lifecycle keeps one COF serial queue (credited
AgentWearablesCofSyncPolicy), no duplicate background deletes.

Defects not copied: PR-body `syncCof=false` claim absent from the
merge diff; positional fallback on subset responses; unspecified
UUID-keyed map order; no partial delete results. See header.

UNVERIFIED-ON-APPLE: no Xcode on VM; Appetize verdict owed.
Owed: base createLinks/deleteItems/wearOutfitFolder verbs,
first-Xcode/Appetize run.
