# Session 1510 (iOS): keyword-alert matcher port

CI on s1509's a11b8a61: Lint 50293405390 SUCCESS,
Swift Lint & Format 50293405458 / Appetize
50293406503 FAILURE -- the pre-existing layers.

## Chunk

First slice of the keyword-alert feature port
(s1509 audit: iOS had no keyword feature at all,
and `keywordAlert` is the last unwired
`UiSoundEffect` cue). Android
`KeywordAlertMatcher.kt` (head 33059635) ported
semantics-for-semantics into the already
app-reachable `UiSoundCachePublishPolicy.swift`
(a new policy file would break the reachability
ratchet, which forbids new unwired policies):

- `KeywordAlertScope` (localChat/privateIm/
  groupChat), `KeywordHighlightStyle`
  (amber/primary/tertiary/error, `fromKey`
  trim + case-insensitive, amber default),
  `KeywordAlertConfig` (same defaults),
  `KeywordMatchSpan` (UTF-16 offsets, matching
  Android char spans and NSRegularExpression).
- `KeywordAlertMatcher`: parseKeywords (comma/
  newline split, trim, blank-skip, case-
  insensitive dedupe preserving order); compile
  adds the avatar name plus its legacy
  " Resident" base; one escaped-literal
  alternation, longest-first, case-insensitive,
  whole-word lookarounds only where the term
  edge is a word character; matches/findMatches
  gated on enabled + scope, findMatchesForPreview
  ungated for the Settings preview; equality is
  config + effective keywords, as on Android.
- `UiSoundEventCuePolicy.effectForKeywordMatch`:
  matched -> `.keywordAlert`, else silent.
- 3 XTests mirroring Android
  `KeywordAlertMatcherTest` cases (parse, whole-
  word vs substring, avatar suffix, scope gates,
  disabled preview, regex escapes, exact spans)
  plus style-key and cue decisions.

Following slices: settings persistence + UI,
badge/highlight rendering, chat-router wiring
that plays the cue on a matched incoming
message (own/outgoing/history exclusion there).

## Verification

swift_balance ([], 0) on both edited Swift
files (vectors.py import), Python replica of
the matcher semantics PASS, no trailing
whitespace. UNVERIFIED-ON-APPLE: no Xcode here;
the XTests run only on Apple CI/device.
