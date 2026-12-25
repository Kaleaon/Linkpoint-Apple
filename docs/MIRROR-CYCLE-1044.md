# Mirror cycle 1044 (iOS leg)

Origin verified: Apple c7e5269e..3b5c0e10 is s1925 floater
elbow gate (a735b9a1, Android e66cc1a9/a8e48775) + s1926
shaded-floater clamp (3b5c0e10, Android b84744a4); neither
duplicated here. CI on both: Lint / Swift Lint / Appetize
all completed failure (standing).

Android a4ba470e..57ae3a3b (21 commits, mostly merge/CI
train). Taken: e9a43334 Art Deco metallic centralisation,
frame-owned border policy half. iOS audit at 3b5c0e10: no
SurfaceCornerFrame / ownsOuterBorder seam (code search 0).

Landed in ShellChromePanelPolicy.swift: SurfaceCornerFrame
(Android exact five cases; cyberpunk ticks unmapped until
an iOS cyberpunk NavChrome exists), ownsOuterBorder
(Stargate + Art Deco only), surfaceCornerFrame(navChrome:)
for the 17 iOS packs, frameOwnsOuterBorder,
chromeSurfaceBorderWidth (frame-owned or frosted suppresses
the flat border; Art Deco/Left Rail joining Stargate is the
e9a43334 behaviour change), hudFrameBorderPolicy (Stargate
surface nil, Art Deco keeps override width, rim dropped,
1 pt rim width; nil fall-through for non-owning packs).
XCTest x3 in ShellChromePanelPolicyTests.

Not taken: rememberThemedChromeSurfaceDecoration metallic
style resolution (needs the iOS metallic token + reduced
motion/high contrast host wiring; queued), bottom-sheet
480aef3f, GLES retained f2247af9, AO 53f3391c, audio-cache
c1b33db6, hypergrid COF 1fb1cd49, unloaded-move fcf8348f,
pipboy rail ef97aa45. UNVERIFIED-ON-APPLE (no Xcode).
