# Mirror cycle 1087 (iOS) — chat detail inspector selection

Android 102a5a7f (queued inspector item): ChatDetailInspector
matched conference/group threads against the mixed chat stream
by session/group id; the fix reads conferenceChat/groupChat
keyed streams and derives the IM session id via
Messages.imSessionId (peer-id fallback when disconnected),
capped at the 8 most recent, chronological.

iOS audit at b1d6ce5c: ChatDetailSelection /
selectChatDetailMessages / draftStorageKey / ChatDetailInspector
/ imSessionId / conferenceChat all code-search 0 — genuine gap.
Apple origin range 3b75e05a..01429815 (s1982 water-fog tint)
and s1983 b1d6ce5c (HUD alpha) verified already-landed, not
duplicated.

Landed in ChatDirectReplyPolicy.swift (existing file, no
pbxproj change): ChatDetailSelection + draftStorageKey,
ChatDetailMessageInput/Message, ChatDetailMessageSelectionPolicy
.select. iOS parameters: presentation-free selection for a
single-window touch shell (iPad split secondary column /
compact sheet host still owed); the canonical IM session-id
derivation is a host-supplied closure, never invented here.

Defects not copied / flagged: Android peer-id fallback when
disconnected can match peer-keyed rows that are not the derived
session (preserved verbatim, host should prefer derived once
connected); limit<=0 silently empty; no dedupe/sort — streams
are trusted chronological, as on Android.

Verification: python replica 9/9, swift_balance ([],0) x2 via
vectors.py import, no trailing whitespace. UNVERIFIED-ON-APPLE
(no Xcode on this VM); CI pending at land.

Catch-up: inspector host wiring (split column/sheet, draft
store keyed by draftStorageKey, conference stream producer,
canonical imSessionId derivation), Zen ba2bfc4f, sheet
e0f244df, segmented/chip hosts, on-device.
