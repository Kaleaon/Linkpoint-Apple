# Mirror cycle 1117 (iOS): solved rail item height enforcement

Android 5f39e892 (ShellChromePrimitives.kt, both
AdaptiveShellRailScope railItemModifier impls): when the
fit solver compressed the rail (compressionPass > 0) and
says it fits without scrolling, the solved item height is
enforced exactly (heightIn min == max == solved), because
intrinsic tab content taller than the allocation pushes
the last destinations off-rail. Pass 0 and the
requiresScroll arm keep minimum-only semantics;
applyMinHeight == false opts out.

iOS: CompressedRailItemLayoutPolicy.railItemHeightBounds
in SheetPaneTitlePolicy.swift, beside the s1992 fit-rail
solver whose FitRailMetrics it consumes (metrics overload
included). Points, single window, safe-area bounded; the
host maps .exact to a fixed frame height, .minimumOnly
to minHeight, .none to no constraint. Garbage solved
height resolves to 0 (solver safe() arm), flagged
divergence from Android Dp propagation.

Host owed: rail item host applying the bounds per item /
sub-item / header solved height. UNVERIFIED-ON-APPLE.
