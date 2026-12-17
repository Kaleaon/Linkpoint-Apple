# Session 1438 — G-695-1 IM/group announcer host

CI on entry: session 1437 `d8f227d6` Lint 50025479533 +
Swift Lint & Format 50025479627 both SUCCESS (the IM-chip
single-line fix proves SwiftFormat green again), Appetize
50025479492 in progress; cycle 703 `c7091990` Lint
50026342414 + Swift Lint & Format 50026342237 SUCCESS,
Appetize 50026342131 pending. `bd9ba42a` Appetize
50022607219 FAILURE final (known layers).

Landed the G-695-1 remainder pinned in session 1427: the
shared `ChatTranscriptView` now optionally binds a
`ConversationAnnouncerIdentity` with the same lifecycle
contract as the local-chat host (s1425) — start/replace
drops any stale burst and re-baselines scrollback
silently, keep preserves the pending burst, disappear
stops the announcer so nothing announces into the next
conversation, and new lines ingest on last-id change
with the coalescer's polite throttle.

- `ChatTranscriptLine` gains `fromId` (both conformers,
  `ImChatEntry` and `GroupChatEntry`, already carry it)
  and an `accessibleEntry` projection: kind `.im`,
  chatType 0, sender id preserved for the mute filter.
- Call sites: IM thread detail (`.im`, partner id),
  group session (`.group`, group id), detached IM sheet
  (`.im`, partner id). Identity changes rebind, so the
  IM/group switcher strips (s1436/s1437) never carry a
  pending burst across conversations.
- 2 XCTest cases: IM/group projection formatting and
  IM-to-group identity replacement.

No new literals or catalog keys; announcement text reuses
the c695 coalesced format. Muted-id filtering stays at
the coalescer default (none), matching the local host.
iOS shell wiring of the c695 policy; nothing to mirror.
UNVERIFIED-ON-APPLE: no Xcode on this VM.
