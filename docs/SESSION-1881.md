# Session 1881 - BoM sentinel snapshot/insignia masking

CI 78d0ec20 pending x3; 01382074 Lint + Appetize
cancelled, Swift Lint queued. Android
f5f5fca1..fa01a9f7 ahead35: Stitch/Dot overlay-
alpha, map-tier, chat-width, command-palette,
progress-guardrail and retained-world trains, and
one genuine contract, aaaafdc8 "Mask BoM sentinel
snapshot/insignia ids like the null UUID"
(parcel/pick/classified snapshot + group insignia
wire encode, Places/ParcelInfo/Pick/Classified/
GroupProfile/AvatarGroupsReply parse, parcel
draft snapshot/media; blank/invisible kept).

iOS audit @78d0ec20: SocialModels pick/classified
snapshot inits masked only the null UUID, group
insignia was raw, GridSearchModels group insignia
+ classified snapshot were raw, GroupChat
GroupInfoEditDraft insignia + GroupOwnedParcelRow
snapshot were raw, SearchActionsPolicy group
modal insignia was raw, and the normalized
pick/classified outbound drafts copied a
post-init-assigned snapshot verbatim.
ParcelEditDraftPolicy has no snapshot/media id
fields, so no parcel-draft layer exists to mask;
the base gateway zero-checks feed these model
inits, which are now the choke point.

Landed: CapabilityAssetSentinelPolicy
.snapshotOrInsigniaId (texture rule: nil/null/BoM
to nil, blank/invisible/transparent kept)
consumed by ResidentProfilePick/Classified/Group,
ResidentProfilePickDraft/ClassifiedDraft inits +
normalizedPick/normalizedClassified,
GridSearchGroupResult, GridSearchClassifiedResult,
GroupInfoEditDraft (validate reconstructs through
it), GroupOwnedParcelRow, and GroupModalProfile.
3 XCTest Session1881SnapshotInsigniaTests.

Still owed: preprocessor + unprocessed-codec +
editor-sheet adoption, Library-folder skip,
baked-upload client, hop deep-link/QR, deselect
base-first, scene hooks, bump-core, world-Places
mount, on-device. UNVERIFIED-ON-APPLE (no Xcode
on this VM); disk 59 GB, source-only.
