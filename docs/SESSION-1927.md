# Session 1927 (iOS)

CI c0c10faa / 3b5c0e10: Lint / Swift Lint / Appetize
all completed failure (standing). Android
57ae3a3b..6ec7858c ahead 70, mostly Stitch/Dot merge
train. Taken: owed 480aef3f bottom-sheet top insets
(scrim gap removal).

Android semantics: sheet host zeroes content window
insets (scrim full-window, no gap), applies the top
safe-area inset as padding inside the sheet, bounds
height to window minus inset clamped at zero;
foldable pane owes only inset minus pane top offset
and bounds to pane height minus that remainder;
non-positive window/pane height means no bound.

Landed BottomSheetTopInsetPolicy in
SheetPaneTitlePolicy.swift: scrimIgnoresSafeArea /
topClearanceInsideSheet host contract, topClearance,
maxHeight(windowHeight:topSafeInset:) and pane form
with remainingTopClearance, non-finite/negative
sanitisation. XCTest x3 in SheetPaneTitlePolicyTests.

Host wiring queued: SwiftUI system sheets manage
their own safe area, so a custom sheet host must
adopt this where it owns presentation; applying it
over a system sheet would double-count the inset.
UNVERIFIED-ON-APPLE (no Xcode).
