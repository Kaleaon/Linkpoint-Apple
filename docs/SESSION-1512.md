# Session 1512 — keyword-alert chat-router cue

Third slice of the keyword-alert port (matcher 1510,
persistence 1511): the cue call site.

- `UiSoundEventCuePolicy.keywordAlertScope(forChat:
  isGroupSession:)`: local chat -> `.localChat`, IM ->
  `.groupChat` for a group session else `.privateIm`;
  object IMs and system lines are unwatched, so a
  scripted object cannot trigger a user's keyword
  alert.
- `effectForKeywordChatEntry`: matched + incoming +
  non-history + unsuppressed only -- the same
  exclusions as the plain chat cue, so `@recvim` /
  owner-say suppressed entries stay silent.
- `SessionBridge` chat ingest: group-session test
  reuses the existing `recvimGroupIds` set; the
  matcher is compiled once and cached, recompiled
  only when `VoiceStore.keywordAlertConfig` or the
  signed-in avatar name changes (cache cleared on
  logout with the other cue state). A keyword match
  cues `.keywordAlert` instead of the plain
  chatMessage/imReceived cue -- one cue per message,
  the keyword sound is the more specific signal.
- Inert until enabled: the persisted config defaults
  disabled and there is no settings UI yet, so
  `matcher.matches` is false for every entry today.
  Settings UI (toggles/list/style/preview) and
  badge/highlight rendering are the following slices.

CI at session start: 223487b1 Lint 50300064415
SUCCESS, Swift 50300064453 / Appetize 50300063938
FAILURE; d885b818 Lint 50299431464 SUCCESS, Swift
50299431489 / Appetize 50299431522 FAILURE -- the
standing pre-existing layers.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance +
Python replica only.
