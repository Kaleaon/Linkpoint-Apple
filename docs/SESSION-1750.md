# Session 1750 (iOS) - local typing producer caller

Apple head b68ee498 (s1749 HUD notice); CI Lint
completed/failure, Appetize + Swift Lint queued;
a18001a0 all three completed/failure. Android
7c0617c7 at start, no delta; head moved to 2ec95a65
under Stitch churn during the session, no bounded
iOS contract taken from it.

Wired the c904 LocalTypingProducerState caller, owed
since s1748: SocialChatStore now owns the producer,
dispatching sendLocalStart/Stop and animation
start/stop through callbacks SessionBridge binds to
the sends it already owns (ChatFromViewer
START_TYPING=4 / STOP_TYPING=5 on channel 0, empty
text, matching Android ChatType in ImDialog.kt;
AgentAnimation start/stop pair). The default typing
animation is Android AvatarAnimations.TYPE_ANIM_ID
(ANIM_AGENT_TYPE c541c47f-e0c0-058b-ad1a-d6ae3a4584d9,
read live from AvatarAppearance.kt); a client-AO
TYPING override provider seam exists but no AO
override is bound yet, disclosed. The gate provider
reports live-session connected and RLVa sendchat
canSendChat, so offline starts stay unmarked and
retry on the next keystroke, and a blocked stop
stays owed (c904 contract). Disabling sendLocal or
playAnimation mid-typing now flushes the matching
stop through setChatTypingPreferences; logout reset
drops producer state. Both local composers drive it:
WorldChatBar and the ChatScreenView local composer
(channel 0 only) report typing while the draft is
non-empty, and stop on focus loss, draft clear
(including after send), and disappear.

3 XCTest (dispatch once, offline retry + disable
mid-typing, wire constants). UNVERIFIED-ON-APPLE
(no Xcode here; disk 53 GB below floor, source-only).
