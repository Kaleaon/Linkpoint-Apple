# Session 1957 - Chat transcript row border

Android unchanged at `ac74c12f`; Apple head
`dfd6c394` (c1066 HUD preview merged). CI
`dfd6c394`: Lint + Swift Lint completed/failure
standing, Appetize in progress; `1267f03e` all
failure. Took the queued chat wireframe/Pip-Boy
exact-token border arm.

Android `ChatTranscriptRowStyle.kt` final arm:
active-search under wireframe HUD chrome
(`CardStyle.BOX` + zero shadow elevation) is
exactly 1dp; other active-search rows and keyword
matches under command-prompt chrome floor the
control width at 2dp; the rest floor at 1dp. Under
command-prompt chrome and not active search, the
border is a raw BorderStroke preserving the exact
Pip-Boy runtime token colour (the contrast-clamping
route would clamp its alpha off the pinned value) --
including a keyword-alert colour, since Android's
condition checks chrome and active-search only;
flagged, not narrowed. Colour source order: active
search secondary, keyword historical/live, Pip-Boy
outgoing-historical/outgoing-live/incoming tokens,
historical-outgoing primary 0.24, historical
outlineVariant, outgoing primary 0.35, outlineVariant.

iOS had no chat-row border seam (search
ChatTranscriptRow / bubbleBorder /
usesWireframeHudChrome / isCommandPromptChrome: 0).
Landed `ChatTranscriptRowBorderPolicy` in
`WorldChatBarGeometry.swift` (width + colour source
+ exact/clamped route + wireframe derivation;
garbage control width sanitises before floors) with
XCTest `testChatTranscriptRowBorder1957`. QUIET/RULE
card arms return earlier on Android with no stroke
and are not this policy. Colour values stay
host/token-owned.

Owed: chat row host applying the plan (exact-token
stroke must bypass the host contrast clamp),
stargate strip exact 10, HUD preview/mixer/
entity-button/panel-width host, on-device.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
