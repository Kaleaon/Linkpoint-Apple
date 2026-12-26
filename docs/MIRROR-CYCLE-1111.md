# Mirror cycle 1111 (iOS): corrected LLUDP message numbers

Android `d03fd759..7be14e1c` (ahead 12, mostly test/CI
stabilisation) carries one genuine protocol contract:
`a8f10700` aligns six LLUDP message numbers with the
Second Life viewer `message_template.msg` (cf58687),
renames `UpdateScriptTask` to `ScriptDataRequest`
(Low 337), and makes the `ScriptRunningReply` Mono
flag optional (SL UDP Low 244 ends after Running;
some grids append Mono).

Corrections: ParcelOverlay High 24 -> Low 196,
ScriptRunningReply Low 245 -> 244, SetScriptRunning
Low 244 -> 245, LeaveGroupRequest/Reply Low 393/394
-> 347/348, LinkInventoryItem Low 429 -> 426.

iOS audit at `6e8d5659` (s2016 landed mid-leg; this
leg rebased onto it, no file overlap): this shell has
no Msg/message-ID table, Minimap already documents
ParcelOverlay as Low 196, script/group/inventory
actions are host callbacks, and ScriptRunningReply /
LeaveGroupRequest / LeaveGroupReply /
ScriptDataRequest return zero code-search hits. No
iOS copy of the defect exists; `ScriptWireIdPolicy`
now pins the corrected table, literal wire bytes,
directions, legacy-wrong-ID rejection, and the
optional-Mono reply tail so base-session bridge
wiring cannot re-import the old numbers.

CI for parent `6c7f3e37`: all gates completed/failure
(standing class), Appetize skipped. No Xcode here:
replica + swift_balance only. UNVERIFIED-ON-APPLE;
CI for this commit pending at land, not claimed.

Owed: estate/material host call-site migration,
outfits/terrain/particle-chip hosts, logTag logging,
live bridge wiring consuming these pins, on-device.
