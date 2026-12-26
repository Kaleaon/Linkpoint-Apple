# Session 1987 - additive-attach exemption keys on raw 0x80

CI 11720ccd (c1089 hover/bounds): Lint completed/failure
(standing), Swift/Appetize pending. 703537fd: Lint
failure, Appetize cancelled. 1b872de3: Lint + Swift
failure, Appetize queued. Android delta since 0a6567a1:
ahead 1, 46fded2d.

Android 46fded2d narrows 0f2c8812: exempting every
add=true default-point attach also exempted the
ambiguous attachmentPt=0/add=true form, which must stay
blocked for a worn item with unknown current point
under @remattach=n. Only the explicit 0x80 additive
form asserts a non-displacing stack.

iOS audit at 11720ccd: session 1985's
AttachmentMoveDetachPolicy.decision had exactly the
over-broad arm -- `add && destination & 0x7F == 0`
skipped the detach lock for destination 0 as well as
0x80, and its XCTest pinned destination 0 as skipping.

Landed: the skip now requires the raw 0x80 flag
(`destination & 0x80 != 0`) on top of add + base
point 0, mirroring Android's explicitAdditiveDefault
verbatim (including its arithmetic on out-of-byte
values). Destination 0/add, replace at 0 or 0x80, and
additive explicit-point moves enforce detach;
same-point skip unchanged; destinationEnabled and
moveAttachment inherit the verdict (both already pass
the raw point id and add flag through unmasked).
XCTest matrix updated to pin both forms.

Owed: playlist HLS f8e0c37c, region-transition
ea360ba8, sheet e0f244df, floaters host +
secondary-inventory lifecycle, segmented/chip hosts,
SeeAVs, badge grouping, background-notification host,
on-device. Mac additive-attach seam still owed at the
gate (staged-only), now including the raw-0x80
narrowing. UNVERIFIED-ON-APPLE (no Xcode on this VM;
replica + balance only).
