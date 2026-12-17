# Mirror cycle 711 (iOS) -- inline transcript host

Android `9235d34d..b8da91cc` is one commit sorting
`login_disconnect_acknowledge` into catalog order in 11
locale files -- nothing genuine to mirror. The queued
biometric settings toggle and localized disconnect
strings landed meanwhile as Apple sessions 1449
(`a7d88ece`) and 1450 (`cb9a08cf`), and the retained-chat
strip as session 1451 (`f7ffa2f8`, G-698-1), so this leg
took the next queued remainder, G-689-1's inline
transcript host.

Chat session/invite failures
(`chat.session.closed_reason`, `chat.invite.failed`) are
routed `.inlineTranscript` / `persistsInTranscript` by
`LocalizedMessagePresentation`, but no transcript host
had adopted them: they rendered as dismiss-only banners
(cycle 689 catch-up). Now:

- `LocalizedMessageTranscriptRouting.inlineTranscriptItems`
  selects them in queue order; `visibleBannerItems`
  excludes them (a blocking alert still preempts every
  banner; unmapped notices keep the banner route, never
  lost).
- `LocalChatTranscriptView` renders them after the live
  lines as `InlineTranscriptNoticeRow`s -- read-only
  message, 44 pt dismiss (`common.dismiss` /
  `notices.dismiss`, the banner's existing keys, no new
  copy), stable `inline_transcript_notice_<id>` /
  `inline_transcript_dismiss_<id>` identifiers. They live
  in the shared notice queue, so they survive segment
  switches and banner dismissal until explicitly
  dismissed from the transcript.
- One XCTest pins the routing split, including alert
  preemption leaving transcript rows untouched.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified
by swift_balance (vectors.py import), exact anchors, and
a Python replica of the routing split. VoiceOver /
Dynamic Type run of the transcript rows still owed.
Next: G-702-1 texture/landmark, G-693-1 renderer host,
G-694-1 staged-file deletion host, G-701-1
BuyLand/SellLand, burst #1546.
