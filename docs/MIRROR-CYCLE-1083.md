# Mirror cycle 1083 (iOS) — RLVa same-point move skips detach lock

Android origin: 707b050b (AttachmentRlvaGate) — attaching an already-worn
item enforces the detach check only when the destination point differs
from its current point or the current point is unknown; a same-point
re-attach skips it so it keeps working under `@detach=n`.

iOS gap at 2cec02d4: `moveAttachment` always required `canDetach`, and
the OutfitsView picker already knew `movingAttachmentCurrentPointId`
but discarded it before the call.

Landed: `AttachmentMoveDetachPolicy` (mask 0x7F, zero/garbage/unknown
enforces, never same-point), `moveAttachment(currentPointId:)` wired
through the picker caller, XCTest matrix. Existing unknown-current
behaviour (enforce) is unchanged for other callers.

iOS parameters: touch picker sheet supplies the current point; no
macOS/Android shell code copied. UNVERIFIED-ON-APPLE (no Xcode;
balance/replica only). Owed: segmented/chip tab-border hosts, SeeAVs
host, badge grouping, RentLease/InboundShare nil arms (no host),
legacy-materials rezzer, on-device.
