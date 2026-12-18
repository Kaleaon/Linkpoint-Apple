# Session 1503 (iOS) — per-event UiSound call sites

CI on 05f59f38 (s1502): Lint 50271025199 SUCCESS — the
RegionHandoff host wiring returned reachability to green
(35 -> 34, no allowlist change). Swift Lint & Format
50271024828 and Appetize 50271024958 FAILURE, the
pre-existing SwiftFormat / XCFramework+guardrails layers.

## Audit

`UiInteractionCuePlayer.playEffect` (s1501 host entry over
the c740 pooled player) had zero call sites: the eleven
Android event cues could play, but nothing ever asked.
The first-sight chat loop in `SessionBridge` (the same
loop that decides `@recvim=n` and owner-say suppression)
and the pending-offers flow are the natural seams.

## Landed

- `UiSoundEventCuePolicy` (pure, in the already-reachable
  `UiSoundCachePublishPolicy.swift`): incoming local /
  object-IM chat -> `chatMessage`, incoming IM (group IM
  included) -> `imReceived`; outgoing, history replay,
  RLVa-suppressed and system entries are silent. A newly
  surfaced pending offer -> `offerReceived`, except the
  first offers emission of a session, which seeds the
  seen set silently so a login backlog stays quiet.
- `SessionBridge` chat flow: cue decided at first sight,
  after both RLVa suppressions, so a blocked sender or an
  owner-say command never sounds. Settings come from
  `voiceStore.soundAudioSettings`; gate and per-effect
  cooldown live in the player, so a burst collapses there.
  The owner-say guard became an if-let with identical
  semantics so the cue check runs for every first-seen
  entry, not only local/object-IM ones.
- `SessionBridge` offers flow: cue keyed on the surfaced
  non-dialog offer set (`allById`), so script dialogs and
  busy-auto-declined lures/requests never cue. Seen ids
  reset with the other core caches on logout.
- 1 XCTest covering chat/offer policy decisions.

Remaining cues without call sites yet: `groupNotice`,
`payment`, `inventoryUnpacked`, `teleport`,
`snapshotShutter`, `friendOnline`, `alert`,
`keywordAlert` — each needs its own event seam audit
(notice summaries, balance changes, unpack, teleport
arrival, snapshot capture, presence, system alerts,
keyword list) rather than a guessed hook.

iOS shell wiring of the shared Android cue contract;
nothing to mirror. UNVERIFIED-ON-APPLE.
