# Session 1683 (iOS): world-chat channel label i18n

Android 45070505 localized the world chat bar's active
channel label (world_chat_channel_label) and input
content description (world_chat_input_description_cd);
iOS had no channel surface in WorldChatBar at all.

- Localizable.xcstrings: 2 keys x11 verbatim Android
  45070505 strings_world.xml (%1$d -> %1$lld,
  %2$s -> %2$@), textual sorted insertion, pre-existing
  entries asserted semantically unchanged.
- Typed L10n.World.chatChannelLabel /
  chatInputDescriptionCd + allKeys.
- WorldChatChannelLabels + WorldChatChannelLabelPolicy
  appended to WorldChatBarGeometry.swift: active-channel
  resolution (/1, /-42, else 0), effective range from
  /shout /whisper /say on channel 0, per-field template
  degradation to English. Range short labels stay
  English (no catalogued iOS range labels yet).
- WorldChatBar shows the channel label beside the range
  toggle (hidden from VoiceOver; the input's
  accessibility label now carries the localized channel
  + range description instead of the placeholder).

Queued: slash-usage i18n 67ace9f6, teleport defaults
4df79d87, share-picker status e3891584, declutter
8/5/3, Gestures sheet aea0d64b, Chat Intelligence
aeaafdbe, tombstones 7792cb5c, MCP full-control,
BuildStudio 1436e802, declutter-12, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM).
