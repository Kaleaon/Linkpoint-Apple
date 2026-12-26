# Session 2003 -- segmented fit-or-scroll verdict

Android 6f7c1114..bcfc3197 ahead 3 (2f76d674 shard-2
layout/segmented/frosted/focus/chat-chip, 06d34af6
harness, bcfc3197 region transcript floor). The
segmented arm landed on iOS; the rest stays queued
(inventory heading inset budget, slider focus return,
IM chip close sibling, region transcript fixed floor,
frosted labelProvider scope).

`SegmentedBarWidthPolicy.fitOrScrollWidths`
(Theme.swift): intrinsic widths floored at 64 pt
first. Explicitly scrollable bars keep floored
widths, leftover never distributed (s1999 density
monotonicity). Bars that only scroll because the
panel is narrow fill the measured inner tray via the
existing `widths` fill distribution when segments
fit, and keep floored intrinsic widths on overflow
so scrolling preserves full labels. Unmeasured or
non-positive tray never fills. `scrollLayoutWidths`
is now documented as the explicit arm only.

iOS parameters: whole points, host measures inner
tray width (tray minus inner padding both sides)
and passes explicit-scrollable from its bar config;
44 pt tab height floor unchanged. Host wiring owed:
segmented hosts feeding measured width + explicit
flag. No macOS copy implied; macOS mirrors
separately at its gate.

UNVERIFIED-ON-APPLE (no Xcode here); replica 8/8
and swift balance only. Disk 54G below floor,
source-only, no downloads.
