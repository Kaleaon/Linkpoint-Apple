# Mirror cycle 892 (iOS) - Chat typing preference policy

Android bb49abfd..f7170708 is a pure CI refactor (constants/
command types extracted under file-size ceilings), no iOS
shell contract. Apple cce19645..8e6d296e is s1730 Sun/Moon +
projectors Filament summaries (contract out). This lands the
piece c891 owed: the preference store and session gating for
the three outgoing-typing toggles (Android 546aec92, all
default on). ChatTypingPreferences (Android Prefs keys
verbatim, missing keys default on) and
ChatTypingPreferencePolicy in ChatModernisation.swift: typing
start gated per channel, stop never gated (disable or
backgrounding can never trap an indicator), animation gated
by toggle + local typing, disable-mid-typing owes exactly one
stop per active channel plus animation stop, enabling owes
nothing. No new i18n keys (c891 labels), no packet sent here,
no protocol invented. iOS parameters: single-window Settings
form, 44 pt touch toggles, safe areas, VoiceOver title +
on/off summary from ChatTypingToggleLabels. Settings binding
+ SocialChatStore gating are the next wiring step, disclosed.
5 XCTest. UNVERIFIED-ON-APPLE (no Xcode here).
