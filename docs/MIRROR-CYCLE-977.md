# Mirror cycle 977 (iOS)

Apple d8fed539..988c8aa7 verified genuine iOS origin:
s1842 other-prim promotion dispatch (3d207541) and
s1843 live scene TextureEntry supply (988c8aa7), not
duplicated. Android e423b15b..13627112 is one icon
registry migration, no iOS contract. CI 988c8aa7
pending/queued x3 at land.

Landed partial-dispatch honesty for local-texture
promotion, the follow-through of s1842/s1843 now that
other-prim dispatch runs live: the sheet claimed the
promoted status when ANY other prim dispatched, even
if the sheet target or another bound prim was skipped
(no scene entry) or failed, overwriting the honest
apply status. `boundOtherPrimCount` (distinct bound
other prims) and `promotionFullyDispatched` now gate
the status: every bound prim must have dispatched,
other-prim-only promotions can still claim, nothing
bound never claims. Also corrected the s1842 comment
claiming entries were not yet supplied (live s1843).
1 XCTest. Touch/single-window sheet only; no macOS
parameters copied.

Still owed: deselect verb+signal (base verb first,
c976 spec), scene adapter hooks, on-device.

UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror
out: macOS other-prim dispatch + entry supply +
partial-dispatch status owed at the mac gate, in
macOS parameters, never copied.
