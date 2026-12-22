# Mirror cycle 902 (iOS) - legacy bake-hash param scoping 

Staged under s1745 lock, landed after it completed
010408e7 (avatar-prefetcher store starter, not duplicated).
Apple parent 010408e7, Android 027232a9.

Taken instead, queued and non-overlapping: Android c69a200d
"Scope legacy bake cache hashes to layer-contributing visual
parameters". Prefix v2 -> v3; per layer only contributing
wearables' visual-param wire indices (distinct, sorted) enter
the hash, framed big-endian Int32 index + param byte, truncated
arrays skipped safely. Shape/physics edits keep all 11 hashes;
shirt changes UPPER only; skin HEAD/UPPER/LOWER only.

iOS gap verified at 56c2267b: code search computeCacheHash 0,
wireIndicesFor only in docs/MIRROR-CYCLE-893.md;
AvatarTextureSlotRegistryPolicy still bakeHashVersionPrefix
v2 with BakedTextureChannel.contributingKinds present.

Staged LegacyBakeHashScopePolicy + XCTest: injected
wire-index table (no invented indices), distinct/sorted
contributor-only selection, Android byte framing,
empty/truncated/negative safety, affected-channel contract.
Landing owed: bump bakeHashVersionPrefix to v3, host/base
wire-index table, MD5 hasher caller, pbxproj/append decision,
re-verify gap + fresh head before PATCH.

UNVERIFIED-ON-APPLE (no Xcode). Disk 54 GB below floor,
source-only, no downloads.
