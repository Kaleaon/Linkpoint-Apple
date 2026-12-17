# Session 1441 — G-702-1 Pencil hover reticle host

CI on s1440 head `509eb18c`: Lint 50036229467 +
Swift Lint & Format 50036229388 SUCCESS — the
no-`#if`-in-a-modifier-chain fix is proven green.
Appetize 50036229488 FAILURE, same four known
layers (iphoneos Release build, visionOS
XCFramework, macOS SwiftPM tests, simulator
localization/SwiftUI lint); 24e656b0 Appetize
cancelled, 2ffeeeb0 Appetize FAILURE same layers.

G-698-1 post-disconnect strip checked first: iOS
has no post-disconnect sheet host to wire (no
DisconnectedSheet/reconnect sheet in the tree),
so that remainder stays queued on the sheet
itself rather than inventing one here.

Landed instead, G-702-1 Pencil hover remainder:
`CockpitPencilHoverReticle` in
CockpitDragDropHost.swift — `onContinuousHover`
(iOS 16+, deployment target 17) reports Pencil /
trackpad hover location over the world viewport
without intercepting touch; the cycle-702 policy
throttles re-targeting (<= 30 Hz, > 3 pt), and
VoiceOver exploration (`accessibilityVoiceOver
Enabled`) suppresses and clears the reticle.
Reticle is a 28 pt accent ring + centre dot,
hit-testing off, accessibility-hidden. Wired via
the unconditional `cockpitPencilHoverHost()`
modifier (inert off iOS) in
WorldViewportHostView's hostLifecycle chain.
Hover policy already has XCTest coverage
(testHoverThrottleAndVoiceOverPrecedence); the
SwiftUI host itself is not unit-testable here.

Still queued: Pencil squeeze / double-tap
primary action (needs the context-menu host),
G-702-1 texture/landmark, G-698-1 post-disconnect
sheet + strip, Xcode/VoiceOver proof.

iOS shell wiring of the c702 policy; Android
already has its stylus reticle, nothing to
mirror. UNVERIFIED-ON-APPLE.
