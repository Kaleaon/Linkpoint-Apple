# Session 1897 - refuse BoM sentinel geometry keys

CI f47f7ce7 and 2d516c9d: Lint, Swift Lint and
Appetize all failure (standing). Android
`c074f03a..26a3c533` ahead 1, genuine `26a3c533`:
geometry residency kept a null-only rule while
texture put/get/peek/streaming already failed
closed for null/BoM - a Mesh/Sculpt/RiggedMesh key
carrying a BoM sentinel assetId was stored by
putGeometry (and attach via it) and served by
getGeometry/getOrPutFaces, so every avatar face
bound to a sentinel slot could share one poisoned
geometry entry. SplitSpecularPackCache.get also
refuses disallowed keys Android-side.

iOS audit at `f47f7ce7`: same null-only geometry
rule (`isNullGeometryKey`, get/put callers;
getOrPutFaces/attachMetalPacked inherit). No iOS
SplitSpecular pack cache exists yet - its admission
policy (s1868) already refuses disallowed keys, so
the get-side guard has no iOS seam.

Landed, iOS parameters only:
`isNullGeometryKey` -> `isNonFetchableGeometryKey`
(mesh/sculpt/riggedMesh asset ids via
`isNonFetchableTextureId`; prim keys unaffected,
blank/invisible/ordinary pooled), wired into
getGeometry (nil, no hit/miss stats) and
putGeometry (unstored candidate). Removal paths
stay unguarded. The s1894 test's null-only geometry
assertion is flipped and extended with Android's
three BoM geometry keys (head mesh, upper sculpt,
rigged mesh), getOrPutFaces build-once, and zero
geometry count/bytes/hits/misses.

UNVERIFIED-ON-APPLE (no Xcode here; CI pending).
