# Session 1928 - Pip-Boy stacked rail telemetry

CI 7e6681a8 Lint/Swift Lint failure standing,
Appetize pending; 1ce180de all failure standing.
Android head unchanged 6fa6975a. Taken from the
queued list: ef97aa45 pipboy rail telemetry.

Android semantics (read live at ef97aa45): rail
telemetry cells POS / LINK gauge / L$ / CRT stack
label over value (full width, leading, single
line, ellipsis) instead of label-beside-value, so
long values (128,128,24, 255,255,4096, L$ 42,500)
have zero visual overflow; stacked padding
h6/v3 vs row v4; fixed rail chrome budget header
28 and telemetry block 168 (was 128) x font scale
+ divider + 2 x base gap.

iOS audit @7e6681a8: PipBoyShellStyle had no rail
telemetry budget/labels and PipBoyTelemetryCellView
only the bottom-bar adaptive form; the rail itself
has no telemetry block and DesignPackShellContext
carries no position/CRT/link values, so no values
were invented for host wiring.

Landed in DesignPackShells.swift: rail header/
telemetry heights, stacked padding, ordered rail
labels, cellVerticalPadding(stacked:),
railChromeHeights(fontScale:divider:baseGap:)
with sanitised inputs, and a stacked form of
PipBoyTelemetryCellView (label over value, leading
full width, combined accessibility label). XCTest
x2. Bottom-bar cells unchanged.

Host wiring queued: context position/CRT/link
values + rail block + LINK gauge cell adopting the
stacked form. Bulk-upload 9550d392, GLES retained
f2247af9, AO 53f3391c, audio c1b33db6 and unloaded
fcf8348f remain owed. UNVERIFIED-ON-APPLE (no
Xcode on this VM).
