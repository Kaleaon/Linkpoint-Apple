# Session 1868 (iOS): split-specular sentinel source ids

Android f5a70d75..95b6e7de is 27 commits of Stitch merge
train plus one genuine head commit, 95b6e7de: refuse
null / BoM / invisible split-specular source ids.
SplitSpecularKey carries two source UUIDs, but the pack
cache fetched both unconditionally and the Filament/GLES
upload caches accepted any key; now
isDisallowedSplitSpecularTextureId /
SplitSpecularKey.hasDisallowedTextureId refuse such keys
at getOrEnqueue / put / getOrUpload without fetching, and
callers keep the progressive single-channel fallback.

iOS audit: no SplitSpecular type, pack cache, or upload
cache exists yet (search splitSpecular / SpecularChannelMode
/ packSplit = 0), and AvatarTextureSlots had no
IMG_TRANSPARENT constant at all — Android
isInvisibleTexture covers IMG_INVISIBLE and
IMG_TRANSPARENT, so the cycle 997 luminance-bump
predicate was also narrower than Android. Landed:
AvatarTextureSlots.imgTransparent
(8dcd4a48-2d37-4909-9f78-f7a9eb4ef903, verbatim Android)
plus isInvisibleTexture / isBomSentinel helpers mirroring
Android; the luminance-bump predicate now composes them
(IMG_TRANSPARENT diffuse ids refused too);
SplitSpecularSentinelPolicy appended to
LitBlendMaterialPolicy.swift (no pbxproj change) as the
fail-closed seam the future iOS pack/upload caches must
consult (mayPack / mayUpload, either slot). One XCTest
covers all four sentinel classes in either slot, ordinary
ids unaffected, and the widened luminance predicate.

CI at session start: 30323f76 Lint failure standing,
Swift Lint / Appetize queued; 70ca9cdb Lint failure,
Appetize / Swift Lint cancelled; 47e1e97e Lint + Swift
Lint failure, Appetize cancelled.

UNVERIFIED-ON-APPLE (no Xcode); disk 51 GB below the
55 GB floor, source-only, no downloads. Still owed:
bump-core API reconciliation (proceduralTexture /
luminanceTexture / destroyAll undefined), world/Places
mount HopHudHostView + HopPanelHostView, hop
deep-link/QR, deselect base-first, scene hooks,
split-specular pack/upload cache consuming this policy,
on-device.
