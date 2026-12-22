# Session 1760 (iOS) - client-AO TYPING override bind

Apple bab580e6 unchanged at start (CI Lint + Swift
Lint completed/failure standing class, Appetize
in_progress; a9464fcf all three failure). Android
fa03eb6d..6ab1686d ahead1 is a WorldQuickTouchControls
extraction refactor only; no iOS contract taken.

Landed the client-AO TYPING override bind owed since
s1750, when SocialChatStore.typingAnimationIdProvider
was left unbound and every local-typing animation fell
back to LocalTypingWire.defaultAnimationId
(ANIM_AGENT_TYPE). Android 546aec92 binds
ViewerSession.typingAnimationOverrideProvider in
ViewerHost: when the AO profile is enabled and the
runtime has not yielded to a HUD AO, the active set's
TYPING slot animation at the selected index wins,
falling back to the first entry; otherwise nil (the
built-in typing animation).

iOS now mirrors that exactly:
ClientAoTypingOverridePolicy.animationId(profile:
yieldedToHudAo:selectedIndex:) in ClientAo.swift,
ClientAoSessionAdapter.typingAnimationId(profile:)
feeding runtime.yieldedToHudAo and the controller's
selectedIndexForSlot(.typing), and LinkpointApp
binding bridge.socialChatStore
.typingAnimationIdProvider in
configureAutomationWiring, the one place that owns
both the AO store/adapter and the social store. The
provider is re-read on every composer typing edge
(s1750), so enabling the AO, switching sets, or a
HUD yield takes effect on the next keystroke; an
already-playing typing animation is never swapped
mid-edge, matching Android's activeTypingAnimationId
capture. 4 XCTest.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode;
swift_balance + replica only.
