# Session 2046 - reconnect restore watermark

Android 62dbc26b enforces the reconnect restore
watermark in foreground alerts and the group-notice
chat-log collector: restored snapshot entries must not
replay chimes, spoken alerts, chat-log appends or
background notifications, while new entries after the
watermark still fire. iOS had no watermark type at all
(reconnectWatermark / lastSounded / seenNoticeIds
search 0). Android head was unchanged since 273fe162,
so this queued genuine item was taken; CI 394910d4
pending x3, 624f29d3 cancelled x3.

Landed ReconnectRestoreWatermark + WatermarkChatEntry +
ReconnectWatermarkPolicy in NotificationCenterPolicy.swift:
fromSnapshot maxima (IM/group ignore historical,
conference includes it, notice ids full set, EMPTY
maxChatId -1), effective high-water marks (chat advances
only for a non-negative ahead mark, channel takes max
with missing = no mark), strict-past shouldAlert, notice
seen-set seeding, notice emission verdicts (empty clears,
first seeds, later processes), and the notice chat-log
shape (group_<uuid> key, blank/dash label fallback,
[Notice] subject - body line). XCTest x4 with the
Android 10/20/30 restored, 11/21/31 fresh vectors.

Still owed: host wiring (session snapshot publish before
restored flows re-emit, alert + notice-log observers
consume the policy), on-device proof. Inventory picker
dbf052c3, mesh/terrain occluder cb6fda10/6b415d96 and
RLVa showinv 8c03489f remain queued genuine.

UNVERIFIED-ON-APPLE: no Xcode here; swift balance +
replica checks only.
