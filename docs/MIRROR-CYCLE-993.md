# Mirror cycle 993 — iOS leg

Origin verified: Apple `9b8f4aaa` (s1861 hop HUD pill,
landed from the c992 stage; CI Appetize pending, Swift
Lint queued, Lint in progress at leg start). Hop HUD
host wiring (onStateChange / actions / cross-grid
alert / launch-cancel seams), xcstrings 19 keys, hop
panel/deep-link, deselect base-first, and scene hooks
remain owed — not taken this cycle.

Android delta taken: `11e281be` "Fail closed on the
null UUID in CapabilityAssetCache" — request (forceRetry
included), peek, and failure all refuse the null UUID
so a poisoned null-id entry can neither be created nor
served.

iOS audit: no CapabilityAssetCache production caller
exists yet; the seam is the policy family at the tail
of `StreamingCache.swift` (retry s1827, decode s1829).
No null-id guard existed there — a genuine gap, not
verified-already.

Landed: `CapabilityAssetNullIdPolicy` appended to
`StreamingCache.swift` (no pbxproj change) —
`isNullId`, `mayRequest(id:forceRetry:)` (forceRetry
never overrides), `mayServePeek`, `mayServeFailure` —
plus 2 XCTest in `BoundedSessionCachesPolicyTests.swift`.

Verification: Python replica of the policy logic,
swift_balance via vectors.py import on both edited
files, no trailing whitespace. No Xcode here —
UNVERIFIED-ON-APPLE. Disk 53 GB, below the 55 GB
floor: source-only, no downloads or heavy builds.

Catch-up owed: hop HUD host wiring, xcstrings 19
keys, hop panel/deep-link, deselect base-first, scene
hooks, CapabilityAssetCache production caller consuming
the retry/decode/null-id policies, on-device proof.
