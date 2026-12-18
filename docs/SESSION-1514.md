# Session 1514 — keyword highlight + badge in chat

Fifth slice of the keyword-alert port (matcher 1510,
persistence 1511, chat-router cue 1512, settings UI
1513): matched messages now look matched.

- Pure `KeywordChatHighlightPolicy.spans` mirrors
  Android `LinkifiedMessageText`/`ChatScreen`:
  incoming lines only, matcher + scope required,
  enabled/watch gating inside `findMatches`.
- `ChatTranscriptView` takes matcher/scope/style as
  values (store-free, the `hideResidentNames`
  pattern): matched runs render bold in the style
  colour over a tint, the row gets a faint style
  wash (mention wash still wins), and a bell +
  "Keyword" capsule badge marks the match without
  relying on hue alone (Android `KeywordAlertBadge`,
  same `chat_keyword_alert_badge_<id>` identifier).
  When link formatting relabelled the display text,
  raw UTF-16 span offsets no longer line up, so
  inline spans are skipped and badge + wash still
  mark it; Android likewise never highlights inside
  link text.
- Hosts wired: IM thread (`.privateIm`), group /
  conference session (`.groupChat`), detached IM
  sheet (`.privateIm`) -- each compiles the matcher
  from `VoiceStore.keywordAlertConfig` + signed-in
  name, like Android's `remember` per surface.
- Local (nearby) chat row is its own themed view;
  wiring `.localChat` there is the next slice.
  Badge label verbatim pending catalog keys.

CI at session start: 081e91d8 Lint 50306735184
SUCCESS, Swift 50306735432 / Appetize 50306735402
FAILURE -- the standing pre-existing layers.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance +
Python replica only.
