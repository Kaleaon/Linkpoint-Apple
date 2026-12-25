# Session 1958 - Nil-UUID group identifiers

CI `039ac054` and `dfd6c394`: all three workflows
completed/failure standing. Android
`ac74c12f..71cc31be` ahead 1: no id-derived group
test tags for nil-UUID groups (`groupIdTestTag` /
`testTagForGroupId` across GroupListCard and the
group chat list).

iOS audit at `039ac054`: `GroupRowAccessibilityPolicy`
guarded only a blank group id, but the host passes
`conversation.id.uuidString`, so a nil-UUID group
emitted `group_chat_item_00000000-...` -- colliding
across every nil-id group, the exact Android defect.
Worse, the host fallback `group_chat_item_unknown`
re-collided every blank-id row the policy had
correctly left untagged, and the active-tag badge
built its identifier inline with no guard at all.

Landed: `GroupRowAccessibilityPolicy.identifier(
prefix:groupId:)` (nil for blank prefix, blank id,
or the nil UUID in either case; a partially-zero
UUID is a real id and keeps its exact identifier,
matching Android's test), `plan` routed through it,
host row and badge identifiers routed through it
with an empty-string omission instead of a shared
fallback. XCTest x3.

Owed: other inline id-derived group identifiers in
GroupChatView (thread switcher, notice card) routed
through the helper, stargate strip exact 10,
chat-row/HUD-preview/mixer/entity-button/panel-width
host, on-device. UNVERIFIED-ON-APPLE (no Xcode in
this sandbox); empty accessibilityIdentifier is the
host omission form, to confirm on device.
