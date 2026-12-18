# Session 1511 (iOS): keyword-alert settings persistence

CI on s1510's 5f392bd9: Lint 50296649538 SUCCESS,
Swift Lint & Format 50296649334 / Appetize
50296649324 FAILURE -- the pre-existing layers.

## Chunk

Second slice of the keyword-alert port (s1510
matcher + cue decision). Android persists the
config in `Prefs` (`keyword_alerts_*` keys,
`loadKeywordAlertConfig`); iOS now mirrors it:

- `KeywordAlertSettingsStore` in the already
  app-reachable `UiSoundCachePublishPolicy.swift`
  (a new policy file would break the reachability
  ratchet): load/save over `UserDefaults` with
  `linkpoint.keywordAlerts.*` keys, following the
  `linkpoint.sound.*` namespace precedent. Same
  defaults as Android: disabled, empty list,
  avatar name on, whole words on, all scopes
  watched, amber highlight.
- Per-field fallback: a missing or mistyped value
  resolves to that field's default only; an
  unknown highlight style goes through `fromKey`
  to amber. A corrupt store can never silently
  turn alerts on.
- `VoiceStore` owns the loaded
  `keywordAlertConfig` (loaded once, beside
  `soundAudioSettings`) and
  `updateKeywordAlertConfig(_:)` replaces +
  persists it, mirroring
  `updateSoundAudioSettings`.
- 1 XCTest: empty-store defaults, full round-trip,
  bogus style key, mistyped enabled/list values
  (isolated defaults suite, cleaned up).

Following slices: settings UI (toggles, keyword
list editor, style picker, live preview via
`findMatchesForPreview`), badge/highlight
rendering, and the chat-router wiring that plays
`.keywordAlert` on a matched incoming message
(own/outgoing/history exclusion there).

## Verification

swift_balance ([], 0) on all three edited Swift
files (vectors.py import), Python replica of the
load/save fallback semantics PASS, no trailing
whitespace. UNVERIFIED-ON-APPLE: no Xcode here;
the XCTest runs only on Apple CI/device.
