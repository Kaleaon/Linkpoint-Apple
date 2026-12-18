# Session 1513 — keyword-alert settings UI

Fourth slice of the keyword-alert port (matcher 1510,
persistence 1511, chat-router cue 1512): the settings
surface that can finally turn alerts on.

- `SoundSettingsView` gains a "Keyword alerts" section
  after master audio: master toggle, keyword list
  (vertical text field, comma/line separated per the
  matcher parser), include-avatar-name, whole-words,
  watch nearby/private/group toggles, highlight-style
  picker (all `KeywordHighlightStyle` cases), and a
  live preview message. Sub-controls disable while
  alerts are off. Every change persists immediately
  through `VoiceStore.updateKeywordAlertConfig` via a
  generic key-path binding.
- Preview: `KeywordAlertMatcher.findMatchesForPreview`
  (ungated, so the preview works while alerts are off
  or a scope is unwatched -- the empty-state line says
  so) feeding the new pure
  `KeywordAlertPreviewPolicy.segments`, which splits
  text into plain/matched UTF-16 segments with spans
  sorted, clamped and overlap-trimmed. Matched runs
  render bold in the chosen style colour. The same
  segmentation is what chat highlight rendering will
  consume next.
- Labels are verbatim English, following the
  shared-media domain fields in the same view: the
  string catalog has no keyword keys yet, and adding
  them across all 11 locales is its own slice (l10n
  audit queue).

CI at session start: ae4a32f8 Lint 50302987823
SUCCESS, Swift 50302988278 / Appetize 50302988403
FAILURE -- the standing pre-existing layers.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance +
Python replica only.
