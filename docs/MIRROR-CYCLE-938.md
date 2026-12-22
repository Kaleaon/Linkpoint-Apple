# Mirror cycle 938 (iOS)

Android delta b40c5d4a..871a483d (12 commits):
Mac Aqua chat-bar transparency, panel-chrome
spacing, CI hardening, Ctrl/Shift desktop mouse
camera, verbatim MapScreen/Chat extractions. No
new iOS contract taken from that delta (desktop
mouse modifiers are a mac/iPad-pointer seam, not
touch iOS); s1792 had already taken @recvchat.

Landed the queued overhead chat-bubble consumer
seam: OverheadChatBuffer appended to
WorldBillboardLabelSystem.swift, mirroring
Android core OverheadChatBuffer.kt @871a483d --
2 lines/speaker ring, 64-speaker access-order
LRU, 128-char sanitize/truncate, typing (4/5)
and debug (6) exclusion, expiry snapshot with
object filtering, mute purge, clear -- plus a
settings seam consuming the c937 effective
showChatBubbles/showObjectChatBubbles/fade
seconds (gate off retains the buffer).

Defects flagged, not copied: Android head-only
expiry pruning, sanitize doc/behaviour mismatch
(no whitespace collapsing), UTF-16 vs Character
cap. UNVERIFIED-ON-APPLE (no Xcode).

Owed: host/projector feed (record on local chat,
project .chatBubble labels), wizard coordinator
closures, scene adapter/hooks, on-device.
