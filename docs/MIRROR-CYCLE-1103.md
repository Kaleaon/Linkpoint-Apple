# Mirror cycle 1103 (iOS leg) — minimap collapsed pill

Android 8780353e..c10f2f32 genuine arms were already
mirrored (s2005 region-debug transcript heights;
c10f2f32 RTL badge sign matches s2002, no iOS change).
Apple 6400b344..6c2a7f46..3ec46679 (s2005/s2006) not
duplicated. Took queued Android 8da3b522 minimap arm.

Android WorldMinimapOverlay.kt collapsed pill
(~:930-945 at 8da3b522): showTopStrip = false (the
decorative strip squeezed the 48 dp close button
below touch target in the pill budget) and stacked
collapsed-header vertical padding 4 -> 2 dp.

iOS audit at 3ec46679: no showTopStrip/collapsed-pill
seam, no world_minimap_overlay identifier;
minTouchTarget already 48 pt.

Landed MinimapCollapsedPillPolicy in
SheetPaneTitlePolicy.swift: overlay identifier,
showTopStripInCollapsedPill = false, 48 pt close
target, 2 pt/side stacked-header padding (4 pt
insets), stackedHeaderHeightPt (nil for
unmeasured/non-positive/non-finite content),
fitsCloseTouchTarget (unknown never fits). XCTest
x4. Pure policy seam only — minimap overlay host,
close-button wiring and safe-area placement owed.
UNVERIFIED-ON-APPLE (no Xcode here; CI pending).
