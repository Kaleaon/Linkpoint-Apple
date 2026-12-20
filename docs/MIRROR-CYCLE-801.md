# Mirror cycle 801 - iOS leg

Android `d6b0eda3..9d549ec1`: `ea836b9a` localizes slash-command
dispatch statuses/errors (23 keys x11) and `9d549ec1` localizes the
voice participant mixer state for TalkBack (muted / speaking /
silent, muted wins), adding `social_voice_badge_silent` x11.
Apple `f7c4753e..df8dbc25` is s1617 blank-line lint only.

iOS gap: `VoiceParticipantRow` hardcoded English "Speaking" /
"muted" and showed nothing when silent, in both the compact
moderation row and the mixer row. Landed in iOS parameters (touch
list rows, VoiceOver reads the same visible badge, single window):

- `voice.badge.muted/speaking/silent` in Localizable.xcstrings,
  11 locales, translations verbatim from Android.
- Typed `AppLocalization.CoreKey.voiceBadgeMuted/Speaking/Silent`.
- `VoiceParticipantRow.participantStateKey`, Android precedence
  muted > speaking > silent, replacing `speakingText`/`mutedTag`;
  mute stays unattributed (K3).
- Both rows render the one localized state; XCTest precedence pin.

Slash-command statuses queued: iOS WorldChatBar has no slash
dispatch surface, so no unwired keys added. SoundRadar (c800),
composer history (c799), estate tools not duplicated.

UNVERIFIED-ON-APPLE (no Xcode; disk below floor, no downloads).
Verification: swift_balance via vectors.py import, catalog
replica 3x11 exact, precedence replica 4/4.
