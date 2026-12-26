# Session 1984 - segmented bar fit-or-scroll widths

CI 0ac4f337 (c1087 inspector, landed by its own leg
while this session waited on the lock) and b1d6ce5c:
all three workflows completed/failure, standing class.
Android cc004fa1..59a72fb7 ahead 8: genuine
b40805ca segmented-bar fill-tray widths and 0f2c8812
additive default-point attach bypassing removal locks
(queued, next), rest merges/CI/test routing.

iOS audit at 0ac4f337: computeSegmentedBarWidths
code-search 0; no segmented host yet (segmented/chip
hosts still queued). Landed the pure policy in
Theme.swift beside TabInteractiveBorderPolicy:
SegmentedBarWidthPolicy.widths exact Android table
(equal fit fills tray with leading remainder points,
uneven fit distributes leftover keeping intrinsics,
exact/overflow returns intrinsic for scrolling,
empty/non-positive-available edges, negative spacing
clamped as Android coerceAtLeast(0)) plus
usesFitOrScrollLayout (scroll only, pivot excluded).
iOS parameters: whole points, host rounds measured
intrinsics (Dynamic Type included); 44 pt tab height
floor is host-owned and separate. XCTest mirrors the
Android cases plus single-segment/negative-spacing/
pivot arms.

Defect flagged, not copied silently: negative
intrinsic widths are unsanitised at the Android
origin and here; host must never feed them.
Catch-up: segmented/chip host wiring consuming the
policy, 0f2c8812 attach-lock arm, playlist HLS
f8e0c37c, region-transition ea360ba8, Zen ba2bfc4f,
sheet e0f244df, on-device. UNVERIFIED-ON-APPLE
(no Xcode on this VM; replica 10/10, balance clean).
