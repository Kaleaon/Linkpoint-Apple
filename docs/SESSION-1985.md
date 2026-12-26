# Session 1985 - additive default-point attach bypasses removal locks

CI e23fa7cd: Lint + Swift completed/failure (standing
class), Appetize in progress. 0ac4f337: all three
completed/failure. Android delta since 59a72fb7: none
(ahead 0).

Took queued Android 0f2c8812: canAttachInventoryItem /
canAttachWorldObject treated an additive attach at the
default point (1-arg form, 0x80) of an already-worn
item as a move, so @remattach/@remoutfit blocked a
re-attach that detaches and displaces nothing. iOS
audit at e23fa7cd: AttachmentMoveDetachPolicy.decision
had no add/base-point arm, so destination 0 always
enforced detach (guard destination > 0), and
moveAttachment gated on it. Landed: Decision gains
.skipAdditiveDefault; decision(current:destination:add:)
returns it when add && base point == 0 (add bit masked,
so 0x80 counts), before the unknown-current arm;
replace at default and additive explicit-point moves
still enforce. moveAttachment passes its add flag and
gates on != .enforceDetach; destinationEnabled gains
add (default false, existing callers unchanged) and
the Outfits Move picker passes its addMode, so a
future default-point row inherits the verdict.
XCTest mirrors the matrix.

Not folded: the Android try-on arm (detach gate before
attach gate so a blocked revert reports the current
point as the blocked slot) has no iOS host yet - no
TryOnBlocked/blockedSlot surface exists (code-search
0); recorded owed with the try-on revert host.
World-object attach likewise has no iOS canAttach
host; the policy arm is shared when it lands.
Catch-up: playlist HLS f8e0c37c, region-transition
ea360ba8, Zen ba2bfc4f, sheet e0f244df, segmented/
chip hosts, SeeAVs, badge grouping, background-
notification host, on-device. UNVERIFIED-ON-APPLE
(no Xcode on this VM; replica 8/8, balance clean).
