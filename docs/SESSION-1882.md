# Session 1882 - BoM sentinel profile/FL image masking

CI 0473b8e5 queued/pending x3; 78d0ec20 Lint
failure standing, Swift Lint cancelled, Appetize
queued. Android fa01a9f7..c033b24f ahead1 genuine
c033b24f "mask BoM sentinel profile/FL image ids
like null" (AvatarPropertiesReply parse +
AvatarPropertiesUpdate encode through
textureIdOrNull; blank/invisible kept).

iOS audit @0473b8e5: ResidentProfileDetails stored
imageId/firstLifeImageId raw, ResidentProfile and
ResidentProfileEditDraft masked only the null UUID,
and AgentProfileUpdateCodec.encodeLlsdXml copied
the mutable draft ids verbatim, so a BoM sentinel
could display as a profile/FL photo and be sent
back outbound.

Landed: CapabilityAssetSentinelPolicy.profileImageId
(texture rule: nil/null/BoM to nil,
blank/invisible/transparent kept) consumed by
ResidentProfileDetails, ResidentProfile,
ResidentProfileEditDraft init, and re-masked in
encodeLlsdXml for post-init assignment.
2 XCTest Session1882ProfileImageTests.

Still owed: land c1008 preprocessor +
unprocessed-codec stage, macro engine/lowerers/
editor-sheet adoption, Library-folder skip,
baked-upload client, hop deep-link/QR, deselect
base-first, scene hooks, bump-core, world-Places
mount, on-device. UNVERIFIED-ON-APPLE (no Xcode
on this VM); disk 58 GB, source-only.
