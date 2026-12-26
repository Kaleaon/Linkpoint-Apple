# Session 1981 (iOS) - Attach-to picker destination gate

Android d598552c..3d863901 ahead 90, a merge train; the
bounded genuine item taken is dc7a0d1c (RLVa detach lock
does not disable the Attach-to sheet entry; same-point
re-attach allowed, picker gates each destination, attach
gate still enforces detach on a move). CI 7f88f1f4 and
761d5250: all three workflows completed/failure, standing.

iOS audit at 7f88f1f4: the Outfits Move entry was already
not detach-gated (disabled only when live packets are
unavailable), and moveAttachment enforces detach with the
c1083 same-point skip. The gap was the picker itself:
AttachmentPointPickerSheet enabled every destination, so a
detach-locked item could pick a forbidden point and only
learn from the blocked notice after the sheet closed.

Landed: AttachmentMoveDetachPolicy.pickerEntryEnabled
(outfit-mutation state only) and destinationEnabled
(current point enabled under a lock, add-bit masked,
unknown/zero current enforces everywhere, unlocked all
enabled); WearablesController.attachmentDetachAllowed
resolving the link target exactly as moveAttachment does
(no transport reports allowed, the move surfaces the
not-connected notice); AttachmentPointPickerSheet
isDestinationEnabled (default all-enabled, so Inventory
Attach-to for unworn items is unchanged) disabling and
dimming gated rows; Outfits Move sheet wiring. XCTest
testAttachmentPickerDestinationGate1981.

Owed: segmented/chip tab-border hosts, SeeAVs host,
badge grouping, RentLease/InboundShare nil arms,
conference-invitation OfferKind, background-notification
host, on-device. Mac picker-destination seam owed at the
gate, staged-only.
UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).
