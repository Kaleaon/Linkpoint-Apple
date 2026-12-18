# Session 1515 — keyword highlight + badge in local chat

Sixth slice of the keyword-alert port (matcher 1510,
persistence 1511, chat-router cue 1512, settings UI
1513, IM/group highlight 1514): nearby chat now
shows matches too, completing the three watched
scopes.

- Pure `KeywordChatHighlightPolicy.localChatSpans`:
  only genuine local lines are watched; object IM
  and system lines in the same transcript never
  alert, matching the 1512 cue scope mapping.
- Rendering extracted from `ChatTranscriptView`
  into `KeywordChatHighlightRendering` +
  `KeywordAlertBadgeView` in
  `SharedChatComponents.swift`, so IM/group and
  local rows render matches identically (style
  colour, bold/tinted spans, bell badge, same
  `chat_keyword_alert_badge_<id>` identifier); the
  transcript helpers now delegate.
- `LocalChatRowView` takes matcher/style as values;
  spans match against `displayText` (what the row
  renders and link-parses, so offsets line up),
  badge sits in the sender header, matched text
  gets the style wash (mention wash still wins).
  Host compiles the matcher from
  `VoiceStore.keywordAlertConfig` + signed-in name;
  `VoiceStore` is root-injected in `LinkpointApp`.
- Badge label still verbatim pending catalog keys
  for the keyword section/badge (next slice).

CI at session start: 5a2dc8ce runs 50312247090 /
50312247097 / 50312247110 all still queued, so no
verdict yet; prior pattern Lint SUCCESS, Swift /
Appetize FAILURE on pre-existing layers.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance +
Python replica only.
