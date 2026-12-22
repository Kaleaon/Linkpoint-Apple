# Mirror cycle 904 (iOS) - local typing producer policy

Staged by mirror cycle 904 (s1747 held heads.py,
Apple head 3d0f4720); landed by session 1748 on
2026-12-22 onto 91f501f8 (s1747 Show HUDs in
mouselook): policy appended to
Linkpoint/ChatModernisation.swift, tests appended
to the chat test file carrying the c892 policy
tests, this doc added as docs/MIRROR-CYCLE-904.md.

Android 6bb97379..1090f3c9 (ahead 29) is mostly the
Pose Stand merge train (e3a4ba89) plus refactors;
Pose Stand is a larger surface than one bounded leg
and stays queued. This leg instead advances the
queued typing parity: s1732 wired sendIm into
SocialChatStore but disclosed that sendLocal and
playAnimation gate nothing on iOS because no local
producer exists. Android 546aec92 ViewerSession is
the contract: independent gates, deduped starts,
stop only for started state, disable-mid-typing owes
the matching stop.

LocalTypingProducerState is that producer as a pure
state machine. The session caller (still owed at
landing) maps actions onto ChatFromViewer
START_TYPING/STOP_TYPING channel 0 and AgentAnimation
start/stop, supplying the animation id (client-AO
TYPING override or default typing animation); no
protocol behaviour or UUID is invented here, and no
new i18n keys are needed (c891 labels x11 stand).

Flagged, not copied: Android updateTypingSettings
clears localTypingIndicatorSent before checking
circuit/RLVA, so a blocked stop is silently lost;
here it stays owed (localStopOwed) and flushes on
the next typing edge. Android also gates the typing
animation on RLVA canSendChat; iOS gates it on
connection only.

iOS parameters: single-window local-chat composer,
touch-keyboard focus drives setTyping, backgrounding
sends the stop while transport is up. Caller wiring
(composer focus/text edges, preference-change and
disconnect hooks in SocialChatStore/session) remains
owed after landing. UNVERIFIED-ON-APPLE (no Xcode).
