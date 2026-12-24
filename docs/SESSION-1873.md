# Session 1873 (iOS): raw .oxp export sentinel policy

Android 1200901f (Refuse sentinel ids in raw .oxp
export fetches, keep real blank/invisible
textures), audited at Linkpoint-Apple 1bb796af.
iOS has no raw-export fetcher yet (no
fetchRawTextureBytesForExport /
fetchRawAssetBytesForExport equivalent; the only
export surface is .glb), so this lands the policy
seam that fetcher must consume, in
CapabilityAssetSentinelPolicy (StreamingCache.swift,
s1871), gated before any disk-cache serve or
HTTP/UDP fetch so a poisoned sentinel cache entry
is never served.

The texture rule is deliberately narrower than
mayFetch: blank, built-in invisible, and
transparent are real texture assets a face can
legitimately carry, so mayFetchRawTextureForExport
refuses only the null UUID and Bakes on Mesh
sentinels. mayFetchRawAssetForExport dispatches on
Android's texture-typed asset types (0, 12, 15, 18,
19, verbatim) to that rule; every non-texture type
(sound/notecard/script/animation/material)
refuses the full sentinel set via mayFetch,
matching s1872.

Two XCTests (Session1873RawExportTests appended to
EepSettingsPolicyTests.swift). CI at session start:
1bb796af Lint failure standing, Swift Lint/Appetize
pending; 284d1aba Lint failure, others cancelled.

UNVERIFIED-ON-APPLE (no Xcode on this VM); disk
50 GB below the 55 GB floor, source-only, no
downloads. Still owed: diagnostics host wiring,
hop deep-link/QR, deselect base-first, scene
hooks, bump-core API reconciliation, world-Places
mount, raw-export fetcher consuming this seam,
on-device.
