# Session 1926 - shaded floater clamp by title bar

CI a735b9a1 Lint failure standing, Swift Lint/
Appetize queued; c7e5269e all failure standing.
Android 6f8dd890..2cfec577 ahead28 merge train
(Art Deco metallic frame e9a43334, compact book
chrome 0777751d, group-notice cache 79fb7757 owed
as slices). Taken owed b84744a4: clamp shaded
desktop floaters by visible title bar height.
Bottom-sheet 480aef3f, GLES retained f2247af9,
unloaded-move fcf8348f, pipboy rail ef97aa45
remain queued.

Android contract: clampFloatRect takes an
effectiveHeightDp; shaded floaters clamp y
against the header (default 26 dp) while
preserving the stored unshaded height; unshading
re-clamps full-height.

iOS audit at a735b9a1: clampFloatRect/enforce/
resolve/compose all clamped by full stored
height, so a shaded floater (visible height
44 pt in DockedPanelHostViews) was pushed up as
if fully expanded. Landed effectiveHeightDp on
clampFloatRect + floatPanel (nil = full height,
existing callers unchanged), shaded/headerHeight
on enforceFloaterRect + resolveFloaterRect
(default header 44, the iOS touch floor, not
Android 26), compose passes each panel's shaded
state, drag-end enforcement passes entry.shaded
(resize is unshaded-only). XCTest
ShadedFloaterClamp1926Tests x3. UNVERIFIED-ON-APPLE.
