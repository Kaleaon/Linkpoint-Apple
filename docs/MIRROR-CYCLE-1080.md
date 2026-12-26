# Mirror cycle 1080 (iOS): nil UUID is no resident-mute identity

Apple de4f373b..cac898ef is s1974 + s1975 (nil
notification identity, nil contact-set member) --
already landed, not duplicated. CI cac898ef at leg
start: Lint completed/failure (standing), Appetize
in progress, Swift Lint queued -- not green.

Android c15dd273..197bfeed ahead6: 75386678 legacy
Blinn-Phong materials into StudioPlanRezzer (large
core-scene + wizard + i18n; queued, not one bounded
iOS chunk) and 4c91bf99 nil UUID is no identity in
GroupChatSilenceCodec / SpatialPinCodec /
NotificationDeepLink (decode and encode gates,
partial-zero kept), plus merges.

iOS audit at cac898ef: no group-silence, spatial-pin
or notification-deep-link codec/host exists. The
live analog is ResidentMuteStore
(SocialActionsGateway.swift): mute(nil) stored and
persisted a nil entry named by its own uuidString,
load decoded it back, reconcileFromGrid kept it,
and isMuted(nil) matched it -- so every nil-sender
local/group/IM row was filtered as muted, and the
entry re-saved on every edit.

Landed, Android contract in iOS parameters (touch
single-window shell unchanged; no host/UI change):
isMuted never matches the nil UUID (name arm
unchanged), mute(nil) stores nothing and drops any
legacy nil entry (returned record unpersisted,
signature unchanged), reconcileFromGrid skips nil,
load drops persisted nil, persist never encodes
nil. Partial-zero UUIDs kept throughout. unmute(nil)
still removes a legacy entry. XCTest x1.

Catch-up: legacy-materials rezzer contract,
SeeAVs host, other-pack/segmented/chip tab-border
hosts, ContactSetBadgesRow grouping decision,
radar hosts, on-device. Mac resident-mute nil seam
owed at the staged-only gate, desktop parameters,
never this copy.

UNVERIFIED-ON-APPLE (no Xcode; balance/replica
proof only, CI pending).
