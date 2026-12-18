# Session 1483 — @shownames IM/group/detached transcripts

CI on 6bac1c3c / 3b349bf6 / 4add998d: Lint SUCCESS,
Swift Lint & Format + Appetize FAILURE on all three —
the pre-existing SwiftFormat / XCFramework+guardrails
layers, unchanged.

Audit: s1481 gated radar + docked location, s1482
nearby chat. The shared IM/group transcript
(`ChatTranscriptView`), the Messages list/thread, the
detached IM sheet, and the group session still rendered
real resident names under `@shownames=n` /
`@shownametags=n`, including VoiceOver announcer
entries, typing indicators, mention badges/completion,
profile titles, and inline-link sender names.

Landed:

- `ChatTranscriptView.hideResidentNames` (value-threaded,
  default false): incoming senders display/announce as
  "Resident" in sender header, mention badge, and the
  coalesced announcer entries; the real-name fallback is
  never consulted while held; outgoing lines keep the
  signed-in name. IM/group entries carry no object-sender
  flag, so every incoming sender anonymises (conservative
  vs local chat's object exemption).
- Messages list: partner names, conference invite/session
  titles (participant names), last-entry sender, typing
  indicator, preview sender, and profile a11y gated.
- IM thread: header/switcher/empty/fallback/typing/
  composer hint gated, mention completion suppressed,
  inline-link sender nil while held, profile title gated;
  transcript flag passed.
- Detached sheet: same gating (title, empty, typing,
  hint, profile a11y/title, inline-link sender).
- Group session: transcript flag from the live store,
  profile title + inline-link sender gated; group name
  itself stays (not a resident name). Conference title
  passed from Messages becomes "Conference" while held.
- XCTest for the pure display-name gate.

Display only: ids, profile resolution, stored
transcripts, and send paths keep real names. iOS shell
wiring of the s1481/s1482 contract; nothing to mirror
(Android @shownames hosts are their own gap).
UNVERIFIED-ON-APPLE.

Remainder: group list/notices/offers sender names,
3D nametags, showloc telemetry/SLURL/minimap, @tplure
offer surface, G-702-1, G-715-1, G-701-1 SellLand,
burst #1546, on-device.
