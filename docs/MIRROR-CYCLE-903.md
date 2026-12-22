# Mirror cycle 903 (iOS) - MD5 bake-hash caller

Apple 055d1399..6038e17a is s1746 alone (background
cache engine creation): iOS-origin contract out,
verified-already here, nothing re-landed. Android
90dcdc67..06182b08 is one cam/fly action-cluster
extraction refactor, no iOS contract; live Android
has since moved (Stitch theme/merge churn), not
taken this cycle.

Landed the MD5 caller half owed since c902, plus a
genuine contributor defect it exposed: iOS head
listed .hair as a contributing kind, but Android
BakedTextureLayer.HEAD @06182b08 is skin/tattoo/
universal/alpha only (hair bakes on the hair
channel; Android pins hair edits keeping the HEAD
cache hash stable). Head contributingKinds no longer
includes .hair (orderedSlots unchanged - the hair
slot never baked onto head), and the c902 scoped-
indices test now expects head [0, 2, 7].

LegacyBakeHashScopePolicy.computeCacheHash is
byte-for-byte Android LegacyBakeHasher: v3 prefix,
bake-index byte, per contributing kind each worn
wearable's WearableType.code (now TextureWearableKind
.wireCode, verbatim Models.kt) + effective id
(assetId, itemId when assetId is null) as 16
big-endian bytes, then c902 scoped param framing;
CryptoKit Insecure.MD5 digest bytes become the UUID.
computeAllHashes returns all 11 channels in wire
order. Host still supplies the wire-index table
from its shape-params source - no indices invented,
and no bake-dispatch caller is claimed.

UNVERIFIED-ON-APPLE (no Xcode here; disk 54 GB
below floor, source-only).
