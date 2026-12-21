# Mirror cycle 856 (iOS) - chat-trigger mute

Android eb3506e4..31c40108 is one verify-fix commit
(gestures modifier order, plurals ignores, passthrough
cognates, test pins) with no iOS shell contract; the
plurals-ignore toy(s) wording is not copied.

Advanced the s1689 disclosed remainder instead: the
gestures_enabled master toggle (quick-play sheet,
default on) gated sheet playback but a typed chat
trigger still expanded and played through
LocalChatPipeline step 4. Android's session gates
playGesture/playGestureItem on areGesturesEnabled()
with a disabled notice; iOS now suppresses step-4
expansion itself, so the line sends verbatim with no
matched gesture id and CmdLine sees the unexpanded
text. Chat-type/channel triggers (/shout etc.) and
the /lua macro step are unaffected. SessionBridge
reads the same gestures_enabled UserDefaults key the
sheet's @AppStorage writes (absent = on, matching
Android's default). Manager (GesturesView) play
gating remains owed, disclosed not faked.

UNVERIFIED-ON-APPLE (no Xcode here).
