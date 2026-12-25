# Session 1941 (iOS) - compact-height adaptive
sheet scrolling (Android 60f251cc + cb32bfda)

Android 8be52dca..7c693259 (ahead 13) is the
compact-height sheet train: 60f251cc defaults
compactHeightScrollAdaptive to true in
ThemedBottomSheet (both overloads) and
ThemedToolPanel instead of mirroring
scrollableBody, adds unified scroll to the
title-less branch when bounded height is under
480dp, and adds clampHeightBoundsToViewport so
hardcoded height floors cannot clip controls on
compact-height landscape or IME-open screens.
cb32bfda reconciles with main's bounded sheets:
independently scrolling bodies (bounded lazy
lists, pinned controls) opt out explicitly.

iOS audit at 2be61deb: no compact-height seam
(code search 0 for compactHeightScrollAdaptive /
clampHeightBoundsToViewport /
CompactChromeUnifiedScroll); SheetChromeModifier
carries no scroll or height policy.

Landed in Linkpoint/SheetPaneTitlePolicy.swift:
CompactHeightSheetScrollPolicy -
compactHeightThreshold 480, compactMinBodyHeight
72, resolveAdaptive (default true, explicit
opt-out wins), useUnifiedScroll (adaptive +
bounded finite height under threshold only),
enableVerticalScroll (body OR unified),
clampHeightBounds (max never past viewport, min
never past max, unbounded viewport unchanged;
negative bounds sanitise to 0 for SwiftUI), and
effectiveMinBodyHeight (floor clamped, never
forced). XCTest x3 in SheetPaneTitlePolicyTests.

Host wiring still owed: SheetChromeModifier /
sheet hosts measure bounded height, wrap the
body in one ScrollView only when useUnifiedScroll
fires, pass adaptive: false for bodies that
already scroll independently, and route frame
height bounds through clampHeightBounds. Dual-
pane inventory header collapse (3bb852d4),
shell/body split unify (c9f1c854), and tablet
shell chrome (43da7d8d) from the same Android
delta remain queued, not folded in.

Verification: swift_balance ([], 0) on both
Swift files, python replica 13/13 of the clamp /
unified-scroll / default table, trailing
whitespace 0, readback at the landed commit.
UNVERIFIED-ON-APPLE (Linux VM, no Xcode).
Mac seam owed at the staged-only gate.
