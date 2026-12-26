# Mirror cycle 1084 (iOS) - background alert classification

Android range 1019c887..be9266cd, head since d598552c:
genuine caa09829 (companion background alerts aligned
with foreground mute/payment rules) and 41d38dd5
(Material You preview / high-contrast extra colours,
Android dynamic-colour specific, queued); the rest is
CI file-size re-baselines, a test-factory route
(be9266cd), signing-key trust (c0a40497, already
audited) and merges. Apple 447ad7d4..761d5250 is
s1980 (Try-On temp/moved), origin, not duplicated.

caa09829 contract: the companion/background path now
classifies group notices, offers and payment notices
through AlertEventClassifier instead of blanket DND
suppression. A muted sender (group id for notices,
from-agent for offers, incoming counterparty for
RECEIVED payments) drops the alert; CONFIRMED payments
bypass in-world DND and are never mute-filtered; SENT /
FAILED payments alert never; payments ride the
inventory-offers preference/channel, not world alerts;
the payment line gains direction/system formatting,
privacy name fallback and newline flattening.

iOS gap: no companion/background notification host and
no classification policy at all (search: no
AlertEventClassifier / companionAlert / payment line).
Landed the pure policy half in
`Linkpoint/NotificationCenterPolicy.swift`:
BackgroundAlertChannel/Classification,
classifyGroupNoticeBackground / classifyOfferBackground
/ classifyPaymentNoticeBackground,
shouldDeliverBackgroundAlert (foreground, channel
preference, respect-DND, muted-sender with canonical
UUID compare, nil sender never muted) and
paymentNoticeLine. XCTest
BackgroundAlertClassification1084Tests.

Owed: UNUserNotificationCenter background host +
per-channel preferences + localised payment strings
(Android keys notif_payment_*; iOS catalog has none
yet), conference-invitation offer kind (Android
classifies it world-alerts; iOS OfferKind lacks it),
41d38dd5 Material You arm (no iOS dynamic-colour
host), segmented/chip tab-border hosts, SeeAVs host,
badge grouping, RentLease/InboundShare nil arms,
radar hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).
