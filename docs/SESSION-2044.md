# Session 2044 - queued chat bubble policy

Android 9dc86623 wired chat display prefs and the Press
quiet style into QueuedChatBubble; iOS had the c1126 prefs
policy but no queued-bubble contract at all (QueuedChat
search 0). GLASS PAUSED HC badge ff470239 was audited
already-present on iOS and not duplicated. c1130 buy-land
caller a4cf1dc5 verified as head, not re-landed.

Landed QueuedChatStatus + QueuedChatBubblePolicy in
LocalChatModel.swift (Foundation-only, so colours stay
host-side): status keys + error-accent branch, cancel
guard (handler present, never while sending), quiet-card
surface (transparent/full-width, bottom rule floored at
1pt, 3pt start accent bar, host calibrates accent+rule
at the 3.0 chrome floor) vs bubble surface (0.50 border
alpha, 320pt cap), text size and header timestamp routed
through ChatDisplayPrefsPolicy with nil hiding the whole
separator+label. XCTest x3.

Still owed: queued-bubble SwiftUI host + transcript
wiring + catalog keys, chat-prefs settings host,
Frutiger/semantic-button/tab-badge/capsule hosts,
on-device proof.

UNVERIFIED-ON-APPLE: no Xcode here; swift balance +
replica checks only.
