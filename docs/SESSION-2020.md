# Session 2020 - outbound OOC packet splitting

CI 448cb6bb pending x3; a527a72c Lint failure,
Swift cancelled, Appetize queued. Android
69271683..6add60f4 ahead68; 3050e14e + b3c9f077
taken (OOC delimiters on every chat packet;
impossible limits fail closed). iOS had no outbound
splitter at all (ChatOutbound search 0).

Landed in LocalChatModel.swift (existing file, no
pbxproj change):

- OocBracketStyle (( )) / [[ ]], ChatOutboundOptions
  split/wrap subset (autoSplit, maxUtf8Bytes 1023,
  wrapOutgoingOoc, style).
- splitAtUtf8Limit: Android algorithm scalar-wise,
  whitespace-preferring, never splits a scalar;
  sub-4-byte limit fails closed empty instead of
  Android's require crash.
- splitForTransmission: long channel-0 wrapped OOC
  reserves the 4 delimiter bytes, splits the body,
  re-wraps every packet; bodyLimit < 4 returns []
  (b3c9f077); script channels split plainly.
- applyExplicitOocWrap (blank /me already-wrapped
  unchanged) + prepareOutbound wrap-then-split.
- XCTest with Android's numbers verbatim: 24x
  cafe/CJK/party payload at 48 bytes both styles,
  manual-wrap equivalence, channel-9 plain split,
  limits 4...7 fail closed, basics.

Not ported/faked: auto-close-OOC and MU* pose
transforms, send-path host wiring (SocialChatStore
sendChatLine still sends unsplit), options UI.
UNVERIFIED-ON-APPLE (no Xcode on this VM).
