# Mirror cycle 532 — iOS leg

Origin: Android PR #381 "Add Android RemoteInput inline
direct-reply to IM and group chat notifications" (merge
3bb6ed93c20416397c8834dbabe09b0ec6b39301, head d7ea1814,
7 files +1170/-26). Apple head at start d9ccf92c
(cycle 531). No prior iOS direct-reply coverage
(code-search DirectReply / UNTextInputNotificationAction
0 hits); categoryIdentifier precedent in
VoiceCallKitCoordinator / IncomingVoiceCallPolicy credited.

Semantics: inline reply action on 1-on-1 IM and group
chat notifications only (MessagingStyle card, semantic
reply action, showsUserInterface=false, generated
replies allowed, non-exported receiver); typed target
(peer/session for IM, group id for group chat); trimmed
non-blank reply; extras round-trip with channel
(private_im/group_chat), group-key and notification-id
defaults; dispatch resolves session-only IM to peer
(last incoming IM from that session), routes group chat
by group id; disconnected or send failure posts a
failure update ("Reply not sent — disconnected. Tap to
reconnect." / Reconnect) deep-linking with reconnect=true
(reconnecting -> retry recovery, disconnected ->
reset-if-exhausted + schedule auto-reconnect, else
no-op); sent reply appended to the tracked conversation
as outgoing without inflating unread, notification
re-posted in place (only-alert-once) to clear the reply
progress indicator, reply action re-attached.

Landed: `Linkpoint/ChatDirectReplyPolicy.swift` +
`LinkpointTests/ChatDirectReplyPolicyTests.swift`
(15 XCTest) + pbxproj C532 IDs + this doc. API-only
landing (local checkout untouched, execution-risk
precedent).

iOS translation: UNTextInputNotificationAction in
privateIm/groupChat categories WITHOUT .foreground
(replying never opens the single-window touch shell),
userInfo wire keys identical to Android extras,
threadIdentifier = conversation key (im:/group:),
disconnected category carries no text input (no reply
loop into a dead session), host owns category
registration, UNUserNotificationCenter, background-task
send under strict background limits, and localized
strings. No PendingIntent/RemoteInput/receiver copy.

Origin defects recorded, not copied: dispatcher Ignored
with no callback on unresolvable session peer (progress
indicator stranded) — here exactly one terminal callback
(sent/disconnected/unresolved) per request; only
IllegalStateException treated as disconnected — here any
send error is disconnected; group eligibility missing
destination check — here channel AND destination must
agree; channel/group extras untrimmed — trimmed here;
hardcoded English fallbacks — caller-supplied localized;
Kotlin hashCode request-code collisions over 100k span —
stable FNV-1a here, identifier is the conversation key.

Remainder: PR #381's VoiceController detachActiveSession
slice (+27/-7, non-suspend detach + async leave) not in
this slice — voice-mirror queue owns it. Android
MessagingStyle history rendering maps to iOS
communication-notification / INSendMessageIntent
donation, not attempted here.

Catch-up:
- G-532-1 (pure-Swift direct-reply notification wiring): **CLOSED** — `ChatDirectReplyPolicy` categories (`categoryPrivateIm`, `categoryGroupChat`, `categoryDisconnected` with non-foreground `UNTextInputNotificationAction`) are registered in `SessionBridge.swift`, `BackgroundSessionController.swift` populates `categoryIdentifier` + `userInfo` extras on IM and group notifications, `VoiceCallKitCoordinator.swift` multiplexes non-CallKit `UNUserNotificationCenterDelegate` responses to `SessionBridge.handleDirectReplyNotificationResponse` (`ChatDirectReplyDispatcher`, `ChatDirectReplyConversation`, `sentUpdatePlan`, `disconnectedUpdatePlan`, `chatDirectReplyReconnectDecision`), and all 4 localization keys (`notif_action_reply`, `notif_direct_reply_you`, `notif_direct_reply_disconnected_text`, `notif_direct_reply_disconnected_action`) are added to `Linkpoint/Localizable.xcstrings`.
- Remaining `linkpoint-base` FFI follow-up: resolving session-only IMs without `peerId` via a shared-core session-to-peer map once `linkpoint-base` exposes it; G-532-2 Xcode/Appetize verdict.
