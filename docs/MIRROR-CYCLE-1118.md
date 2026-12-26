# Mirror cycle 1118 — iOS leg

Target: Android `7aa9bb7e` (newest in `5d7e7fad..7aa9bb7e`),
"propagate high-contrast floors in tab-row and button gloss
resolvers". Apple delta `b5e520e0..e10e81e8` is s2026 pooled
`isFullyTransparent` rig-builder plumbing — origin leg, not
duplicated.

Android change: `resolveThemedTabRowStyle` (frosted nested
envelope, frosted envelope, gloss, plain arms) and the gloss
primary/tonal arms of `resolveThemedButtonColors` replaced
hardcoded WCAG AA ratios with `textFloor(highContrast)`
(4.5 / 7.0) and `chromeFloor(highContrast)` (3.0 / 4.5).

iOS audit at `e10e81e8`: floor helpers and gloss/frosted pie
consumers exist in `Theme.swift`; no tab-row or button colour
resolver seam existed. Landed
`ThemedTabRowButtonContrastPolicy` in `Theme.swift` (existing
file, no new policy file): `tabRowColors` over
frosted-envelope / gloss / plain surfaces plus gloss
`buttonContent`, with XCTest coverage. iOS parameters:
single-window tab row in the safe area, touch labels,
high-contrast fed from accessibility settings; host supplies
resolved look colours and the frosted composite envelope
(nested host+inset concatenated host-side, as Android).

Defects flagged, not copied silently: Android pivot/text tab
styles bypass the resolver (transparent container, unfloored
content) and the plain arm returns the divider unensured;
both are documented in-code — such colours must arrive
producer-floored. Non-gloss button content is likewise
producer-floored passthrough, Android-verbatim.

Host owed: themed tab-row host and primary/tonal button host
consuming this seam with look colours, specular highlight,
frosted envelope and the accessibility high-contrast feed.
UNVERIFIED-ON-APPLE (no Xcode here).
