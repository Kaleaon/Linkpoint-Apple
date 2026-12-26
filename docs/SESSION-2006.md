# Session 2006 — Frutiger Aero header collapse

Android cdf361c4 (fix(shells): liquid glass book
rail/dock, swiss badge/header, frutiger header),
Frutiger arm: Frutiger Aero collapses its header
to a single line on non-wide phones. In
ClassicAppShells.kt FrutigerAeroShell the verdict
compactPolicy.collapseHeaderToSingleLine ||
!state.isWide now drives the top bar vertical
padding (0 collapsed, 2dp otherwise), the header
collapseToSingleLine flag (new), and the header
row top/bottom padding (0 collapsed, 1dp
otherwise). collapseHeaderToSingleLine is
isCompactHeight && !mergeHeaderIntoRail
(ShellChromePrimitives.kt).

iOS audit at 6c2a7f46: no FrutigerAeroShell host,
no shell_frutiger_aero_topbar identifier;
frutigerAero is a look/palette only, and the iOS
collapseHeaderToSingleLine name is the PipBoy
forced-dock input (c1094), a different verdict.
Landed FrutigerAeroHeaderPolicy in
SheetPaneTitlePolicy.swift: collapseToSingleLine
(compact || !wide), topBarVerticalPaddingPt
(0/2), headerRowVerticalPaddingPt (0/1),
topBarIdentifier verbatim. 4 XCTest.

Host wiring owed: Frutiger shell header consuming
the verdict (single-line title, paddings,
identifier). Remaining queued: 2f76d674 frosted
labelProvider scope + inventory heading inset,
cdf361c4 LiquidGlass book-rail, 8da3b522
minimap/dialog-footer/chip-order, 15db9287
phototools footer, slider numeric-editor + IM
close sibling + region-debug hosts.

UNVERIFIED-ON-APPLE (no Xcode here); replica and
swift balance only. Disk 53G below floor,
source-only.
