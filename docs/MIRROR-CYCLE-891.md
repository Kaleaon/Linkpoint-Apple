# Mirror cycle 891 (iOS) - Chat typing toggle labels

Android 546aec92 added three outgoing-typing
preference toggles (play typing animation, send
local-chat typing status, send IM typing
notifications; all default on, matching official
viewer PlayTypingAnim / Firestorm FSSendTypingState)
with 9 settings_chat_* strings x11 locales. iOS had
only the legacy settings.send_typing key and no
playTypingAnimation/sendLocalTyping surface, so this
lands the label seam: catalog
settings.chat_play_typing_animation_* /
chat_send_local_typing_indicators_* /
chat_send_im_typing_indicators_* 9x11 verbatim
Android @546aec92 (6244->6253, pre-existing
unchanged, 99/99), typed L10n.Settings.chat*Typing*
+ allKeys, ChatTypingToggleLabels in
ChatModernisation.swift (title + on/off summary per
toggle, per-field English degradation on blank /
raw-key / Android-key / placeholder / control
values). iOS parameters: single-window Settings
form, 44pt touch toggles, safe areas, VoiceOver
title+summary; seam only, no caller claimed - the
preference store and session wiring (stop packet on
disable mid-typing) are owed, never faked.
4 XCTest. CI at a827e2ae: Lint, Swift Lint,
Appetize all completed/failure (standing).
UNVERIFIED-ON-APPLE (no Xcode here).
