# Mirror cycle 941 (iOS) - ownerId provenance shell hops

Target verified live: Apple 2219200a..1a79e08e
ahead2 = s1794 posture Sit-chip enable/RLVa-lock
091af8a9 (Android 1b736aa3 helpers) + s1795
falling/jumping locomotion seam 1a79e08e
(Android inferPostureState) -- genuine iOS-origin
contracts, not re-landed. Android
c4bee9c5..32e38077 ahead1 = GroupsChat verbatim
extraction from ChatScreen, no iOS contract
(head moved on to abab49a8 by probe). CI
1a79e08e pending/queued x3; 091af8a9 Lint +
Swift Lint completed/failure, Appetize queued
(standing class).

Landed the c940-staged ownerId provenance recipe,
shell hops only, after tracing where the wire
OwnerID is dropped: base Messages decodes it
(ChatFromSimulator.ownerId) and ViewerSession
uses it for mute/omnifilter, but base ChatEntry
(Models.kt) has no ownerId field, so it never
reaches the shell -- that hop is a linkpoint-base
WORK-QUEUE claim, not an iOS invention, and rows
arrive nil until it lands. What the shell owned:

- LocalChatEntry.ownerId (defaulted init param,
  existing callers unchanged); a zero UUID is
  absent provenance and normalises to nil; the
  speaker id is never substituted.
- WorldViewportHostView bubble feed passes
  entry.ownerId into OverheadChatUtterance
  instead of hardcoded nil, so the c939
  object-owner mute purge fires once base feeds
  it; llSay-object anchoring stays with that.
- ChatScreenView announcedEntry reconstruction
  preserves ownerId instead of dropping it.
- 4 XCTest: object row keeps wire owner (not
  speaker), absent owner nil for object + avatar
  rows, zero UUID nil, avatar row keeps a
  carried owner.

No UI, strings, touch/safe-area/lifecycle change:
data provenance in the existing single-window
host. Owed: base ChatEntry ownerId + bridge
mapping (base claim), wizard coordinator
closures, scene adapter/hooks, bridge
AvatarAnimation inference caller, on-device.
UNVERIFIED-ON-APPLE (no Xcode; balance + replica
only).
