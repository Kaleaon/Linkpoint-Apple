# Session 2009 - Dialog footer clearance + camera chip order

CI 082c159b all completed/failure (standing);
9a212370 no runs visible. Android delta since
c1376e30 ahead 0, so this takes the queued
8da3b522 arms: ThemedDialog footer start/end
padding dialogPad -> dialogPad + 2 (end-cutout
clearance) and WorldToolsMenuSheet camera chips
leading their grid with terrain sculpt moved
from first to last.

iOS audit at 082c159b: no ThemedDialog host, no
dialogPad, no terrain-sculpt chip (code search
0/0/0). Landed pure verdicts in
SheetPaneTitlePolicy.swift + 4 XCTest:
ThemedDialogFooterPolicy (pad = spacingUnit
clamped 12...20, footer leading/trailing pad+2,
top max(pad/2, compactSpacing), bottom pad;
garbage sanitises, never NaN) and
WorldToolsCameraChipOrderPolicy (Android
testTags verbatim, terrain last, never leads).
No fake chip rendered.

Owed: ThemedDialog host consuming the footer
verdict, terrain-sculpt chip + snapshot/camera-
presets chips in WorldToolsMenu, phototools
footer compactSpacing (15db9287), LiquidGlass
book/compact producers + shell host,
segmented/slider/IM/region-debug/Frutiger/
minimap hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM;
balance + replica only).
