# Session 2045 - RLVa offer name redaction

Android 2688ebba anonymizes resident inventory-offer
senders under RLVa @shownames=n in the offer dialog and
on notification cards, preserving task/object giver
names and group/conference subtitles. iOS had no
NotificationOfferSubtype, no anonymous-resident label
and no redaction policy (search 0/0), and its
notification cards rendered item.subtitle verbatim.

Landed NotificationOfferSubtype (Android's six cases,
raw values matching) stamped by offerRecord, an
optional offerSubtype field on NotificationRecord
(legacy persisted records decode as nil, pinned by
test), and RlvaOfferNameRedactionPolicy in
NotificationCenterPolicy.swift: dialog arm anonymizes
every offer except a task inventory offer, blank sender
falls back to a dash when not redacted; card arm
redacts only inventory/lure/teleport-request/friend
subtypes from non-object senders, never group,
conference, subtype-less or non-offer records, and a
blank subtitle stays blank. XCTest x3 mirroring the
Android RlvaUiGatesTest vectors.

Still owed: host adoption (offer sheet + notification
card subtitle call sites pass hideNames and the
localized anonymous label; catalog key
system_dialog_anonymous_resident), conference
invitation OfferKind, on-device proof. Android delta
since 30c1fcbc was one shard-1 raw-error fix (273fe162,
no iOS contract); inventory picker dbf052c3, reconnect
watermark 62dbc26b, mesh/terrain occluder
cb6fda10/6b415d96 and RLVa showinv 8c03489f remain
queued genuine.

UNVERIFIED-ON-APPLE: no Xcode here; swift balance +
replica checks only.
