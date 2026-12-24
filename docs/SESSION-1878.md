# Session 1878 (iOS)

- Apple head before: 9d06e289 (mirror cycle 1005
  sentinel asset-upload completion masking). CI
  9d06e289 queued/pending x3; e0acc30f Lint
  failure (standing), Appetize cancelled, Swift
  Lint queued.
- Android 5d5a7f98..d89a4e53 ahead52: Stitch
  merge train plus genuine head d89a4e53, masking
  BoM sentinel ids in legacy baked-texture upload
  replies. uploadLegacyBakedTexture normalized
  only the null UUID, so an IMG_USE_BAKED_*
  sentinel returned as new_asset/asset_id was
  committed as the baked layer id in
  AgentSetAppearance and lastBakedTextures with
  its bake hash cached, rendering the BoM
  placeholder and never re-uploading. BoM
  completion ids now mask like the null UUID: the
  asset_id fallback runs, then the UDP upload,
  whose returned id gets the same guard;
  blank/invisible stay real texture assets.
- iOS audit @9d06e289: no legacy baked-upload
  client (no UploadBakedTexture/uploadLegacy
  seam; AssetUpload.swift notes baked-appearance
  work as a separate chunk), so this lands as the
  policy seam that port consumes, beside the
  cycle-1005 upload-completion masking in
  CapabilityAssetSentinelPolicy
  (Linkpoint/StreamingCache.swift).
- Landed: legacyBakedTextureUploadId(newAsset:
  assetId:) -- first of new_asset/asset_id that
  names a minted bake under the texture rule
  (null/BoM/missing masked, blank/invisible/
  transparent kept), nil when both are masked so
  the caller runs the UDP upload instead of
  committing a sentinel layer -- and
  legacyBakedTextureUdpUploadId, the same guard
  on the UDP fallback's returned id (nil commits
  nothing and caches no bake hash). 3 XCTest
  Session1878LegacyBakedTests.
- UNVERIFIED-ON-APPLE (no Xcode on this VM);
  disk below the 55 GB floor, source-only, no
  downloads. Catch-up: legacy baked-upload client
  consuming this seam, editor sheet/include
  resolver consumers, hop deep-link/QR, deselect
  base-first, scene hooks, bump-core, world-Places
  mount, on-device.
