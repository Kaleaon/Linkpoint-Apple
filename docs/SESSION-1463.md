# Session 1463 - Destination Guide service feed hardening

The live Destination Guide service merged in PR #270 parsed
traffic counts through `NSNumber.intValue` with no boolean
guard: a JSON `true` bridged to a traffic count of 1, huge
counts truncated instead of saturating, and fractional counts
truncated instead of rounding like the store's feed parser
(session 1462). The byte cap also still admitted tens of
thousands of minimal entries into the guide list.

Fix in iOS parameters: `extractTrafficCount` skips JSON
booleans (CF type identity, so 0/1 numbers still count) and
routes numbers through the same `saturatingRoundedCount`
semantics as the store parser; `maxFeedItems` (1000) bounds
both the JSON and HTML-fallback parse paths. Two XTests cover
boolean/huge/fractional/negative/string counts and the cap.
The store parser's own `extractVisitorCount` still lacks the
boolean guard - recorded as residue, not silently widened.

Verified: swift_balance via vectors.py import, python
replica x8, exact anchors, no trailing whitespace.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
