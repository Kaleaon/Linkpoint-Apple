# Mirror cycle 485 (iOS) — inline chat links + read-cursor unread

Android PR #276 "feat(chat): inline clickable SLURLs, web links,
and session read-cursor unread badges" (merge `657a6a79`, head
`938f199d`, base `d92d55df`; 10 files +806/-43, PAT-read; HEAD
form verified at Android `b28b84cb`, the PR #246 Spotless
tooling merge): pure-Kotlin `ChatLinkParser` detecting
`secondlife://`/`sl://`/`hop://`, `maps.secondlife.com` and
`(www.)slurl.com` SLURLs (scheme optional) via
`SlurlParser.parseUrl`, and `http(s)://` web links via
`LoadUrlValidator`, trimming trailing sentence punctuation
without breaking balanced parentheses; Compose `ChatLinkText`
wired into ChatScreen transcripts and WorldChatBar mini-feed,
SLURLs routing to the external-SLURL confirmation and web links
to the LoadURL caution modal; `ChatUnreadState` plus per-channel
message-id read cursors in ViewerSession (local / IM session /
group), recomputed on add/mute/mark-read, excluding outgoing,
self-echo, muted-sender and system lines, driving Chat sub-tab,
conversation-row and Tab.CHAT badges.

Credited: cycle 74 SlurlParser (`parseUrl` reused, no second
parser), cycle 434 NotificationCenterPolicy
(`validateLoadURL`, caution-record shape),
SessionBridge.handleExternalSlurl, ChatModernisation /
LocalChatModel / GroupChat. No prior iOS inline-link detector
or read-cursor policy existed — genuine gap, not a re-mirror.

iOS bounded chunk: `ChatLinkUnreadPolicy.swift`
(`InlineChatLinkParser` with UTF-16 spans, boundary-required
candidates, balanced ()/[]/{} trim, tap routing to SLURL
confirmation vs web caution, VoiceOver labels, 44 pt minimum
tap target; `ChatReadCursorState` value type owned on the main
actor, monotonic cursors with explicit high-water advance,
non-unread system-id pruning, reset on logout;
`ChatUnreadCounts485` with 99+ tab badge) + 8 XCTest behaviour
tests + pbxproj C485 ids. iOS translation: AttributedString
link runs in the single-window transcript, caution/confirmation
as sheets, safe-area tab badge, no persistence across accounts.

Defects not copied: scheme regex matching mid-word
(`xhttps://…`); unbalanced-`}` trim gap; `openWebLinkCaution`
falling back to the raw URL when validation fails (invalid
links get no record/open path here); nanoTime record id and
READ status before display; tab badge as `maxOf` two counters
(single cursor total here); mark-read on an empty channel
leaving cursor 0 so replayed history counts (explicit
high-water advance); source-string tests. Parity kept and
recorded: muting removes unread retroactively, so unmuting
resurrects counts past the cursor unless the host marks read.

UNVERIFIED-ON-APPLE: no Xcode/swift on VM; Appetize verdict owed.
Owed: SwiftUI transcript/mini-feed link rendering + tap wiring,
session-store cursor ownership (base U-67), badge mounting,
first-Xcode/Appetize run.
