# Session 1464 — DestinationGuideStore JSON boolean guards

The store feed parser still read JSON booleans as the number 1
(the residue session 1463 fixed on the service side):
`visitor_count: true` became a visitor count of 1, `x: true`
a coordinate of 1, and `id: true` the identifier "1", because
booleans bridge to NSNumber/Int/Double.

`isBooleanValue` uses CF type identity
(`CFGetTypeID == CFBooleanGetTypeID`), which distinguishes
booleans from genuine 0/1 numbers, and `extractVisitorCount`,
`extractCoordinate`, and `intString` now skip boolean values
so a later valid key wins and defaults otherwise hold.

One XCTest parses a feed with boolean visitor count,
coordinates, and id alongside valid fallbacks and a genuine
`z: 1`.

UNVERIFIED-ON-APPLE: no Xcode/macOS SDK in this sandbox.
