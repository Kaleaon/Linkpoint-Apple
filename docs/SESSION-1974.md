# Session 1974 (iOS): notification nil-id identity

Android 7435e2e9..ad29d934 ahead172 merge train;
taken 4dd19a0c (notifications do not offer
profile/callback for nil ids: notificationIdentityUuid
routes friend-presence, missed-call session and
caller parses; nil/blank/non-UUID carry no identity).

iOS audit at de4f373b: NotificationKind has no
friend-presence or missed-voice-call kinds yet, so
no profile/callback host exists to gate. The same
defect class was live in storage, though: the
web-link sender gate compared against the nil UUID
case-sensitively (an uppercase nil UUID was stored
as a sender), alert/offer records stored senderId
verbatim (nil UUID and blank included), the offer
Block gate and typing-peer tracking likewise only
excluded the lowercase nil UUID.

Landed: NotificationCenterPolicy.identityUUID (the
Android contract, for the profile/callback hosts
when those kinds land) and storedSenderId (nil/
blank/nil-UUID any case store as nil; real and
legacy non-UUID values kept exactly), routed
through alert/web-link/offer record factories,
offerBlockable and typingPeers, with XCTest.

UNVERIFIED-ON-APPLE (no Xcode; balance/replica
proof only, CI pending).
