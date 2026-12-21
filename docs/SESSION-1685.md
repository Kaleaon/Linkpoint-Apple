# Session 1685 (iOS): slash-command usage errors i18n

Android 67ace9f6 localized validateSlashCommandError
(world_chat_error_usage_* / invalid_*, 18 keys); iOS had
no slash-validation error surface (CmdLinePreferences
usage strings differ in wording and are not this seam).

- Localizable.xcstrings: 18 keys x11 verbatim Android
  67ace9f6 strings_world.xml (%1$s -> %1$@), textual
  sorted insertion, pre-existing entries asserted
  semantically unchanged.
- Typed L10n.World.chatError* keys + allKeys.
- SlashCommandUsageLabels appended to
  WorldChatBarGeometry.swift: per-field template
  degradation to English, Android token dispatch
  (prefixed usage, tp/follow/lookat fixed, shout/
  whisper/say, channel-number, invalid-command, calc
  detail pass-through). Policy seam only — no call site
  wired, disclosed; share-picker e3891584 and map/More
  51942e02 already localized on iOS under existing keys
  (friend online/friend subtitles), not duplicated.

Queued: declutter 8/5/3/11, Gestures aea0d64b, Chat
Intelligence aeaafdbe, tombstones 7792cb5c, MCP
full-control, BuildStudio 1436e802, declutter-12,
on-device. UNVERIFIED-ON-APPLE (no Xcode on this VM).
