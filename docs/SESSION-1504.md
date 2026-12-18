# Session 1504 (iOS) — friendOnline + teleport cues

CI on 242692cf (s1503) and 11f02dcb (c741): Lint
50274364535 / 50273670082 SUCCESS; Swift Lint & Format
50274364412 / 50273670078 and Appetize 50274364450 /
50273670125 FAILURE — the pre-existing SwiftFormat /
XCFramework+guardrails layers, unchanged.

## Audit

Of the eight cues left without call sites by s1503, two
have clean transition seams in `SessionBridge` today:

- `session.friends` carries per-friend known/unknown
  online state (`friend.online?.boolValue`).
- `session.teleportSession` carries a phase whose
  `.completed` entry is the arrival.

`groupNotice` was audited and deferred: the notices map
also receives individually fetched old notices
(`requestGroupNotice`), so a new map key is not proof a
notice just arrived; it needs a freshness rule, not a
guessed hook. `payment`, `inventoryUnpacked`,
`snapshotShutter`, `alert` and `keywordAlert` likewise
still await their own seam audits.

## Landed

- `UiSoundEventCuePolicy.effectForFriendOnline` (pure):
  only a known offline -> known online transition cues.
  First sight (login roster, newly added friend) and
  unknown presence on either side stay silent.
- `UiSoundEventCuePolicy.effectForTeleportCompletion`
  (pure): only entering `.completed` from a known
  non-completed phase cues; stale completed state at
  first emission and repeated completed emissions stay
  silent; failed/cancelled never cue.
- `SessionBridge` friends flow: last known online state
  per friend (unknown never overwrites it), at most one
  `friendOnline` cue per emission; settings from
  `voiceStore.soundAudioSettings`, gate/cooldown in the
  player as before.
- `SessionBridge` teleport flow: previous-completed
  tracking beside `latestCoreTeleportSession`, reset on
  a nil emission; both cue states reset with the other
  core caches on logout.
- 1 XCTest covering both transition policies.

Remaining cues without call sites: `groupNotice`
(freshness rule needed), `payment`, `inventoryUnpacked`,
`snapshotShutter`, `alert`, `keywordAlert`.

iOS shell wiring of the shared Android cue contract;
nothing to mirror. UNVERIFIED-ON-APPLE.
