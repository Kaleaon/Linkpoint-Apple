# Mirror cycle 1066 (iOS) - HUD preview merged semantics

Android `a58795fc..ac74c12f` is one test-only soak
fixture change, no iOS contract. Apple
`8cb19c54..1267f03e` is s1956 (caller border +
entity-button text layout), verified already landed.
Took the queued HUD-preview merged-semantics arm.

Android `HudOverlayLayoutPreview`
(HudOverlayLayoutControls.kt) puts
`semantics(mergeDescendants = true)` on the preview
container with one content description from, in
order: orientation label, visible cluster count,
global scale percent, horizontal/top/bottom padding
percents, live cluster total last. iOS had the
count policy (s1950) but no merged-element plan.

Landed `HudLayoutPreviewMergedSemanticsPolicy` in
`SemanticLookPrimitivesPolicy.swift`: one merged
VoiceOver element, schematic children hidden,
identifier `<tagPrefix>_preview` on the container
(nil for a blank prefix; Android's bare `_preview`
flagged, not copied), description inputs in Android
argument order, counts sanitised through
`HudLayoutPreviewCountPolicy`, percents floored at
zero with no invented upper cap, blank orientation
nil. XCTest `testHudPreviewMergedSemantics1066`.

Owed: preview host view applying the plan (merged
element + localised description + 104 pt canvas),
chat wireframe/Pip-Boy exact-token border, stargate
strip exact 10, panel-width/phototools/mixer/
entity-button host, on-device.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
