# Session 2007 - Segmented label frosted-host scope

CI 6a2e6a8a and 3ec46679: Swift Lint & Format, Lint
workflows and shell scripts, and Appetize package all
completed/failure (standing class). Android delta
since c10f2f32: ahead 1 (49e20380, WaterFogMaterialTest
pin alignment, test-only, no iOS contract).

Queued arm taken: Android 2f76d674 frosted
labelProvider scope (the inventory heading inset arm
of the same commit already landed in mirror cycle
1101, `headingInsetBudgetPt` in FocusRingPolicy.swift,
not duplicated). Read live: in
ThemedSegmentedSubViewBar, labelProvider runs inside
the frosted-host scope the selector renders in
(labelFrostedHost = inFrostedHost || (navChrome !=
PIP_BOY && seg == FILL && surfaceTreatment == FROSTED
&& glassEnabled)), the selector is nested back under
the caller's host value so it applies its own
liquid-glass container, and options + selector share
the provider scope so provider snapshot reads
invalidate the selector with fresh options.

iOS audit at 6a2e6a8a: no FrostedBackdrop environment
value (code search 0), SegmentedBarWidthPolicy has the
width verdicts only, SegStyle/SurfaceTreatment/
glassEffectsEnabled all exist. Landed
SegmentedLabelFrostedHostPolicy in Theme.swift: the
verbatim label-scope verdict, a keyed convenience
over SurfaceChromePolicy (unknown/nil never
promotes), and the selector-scope identity (caller
value verbatim). Reduce Transparency stays a
material-layer resolution, as on Android. 4 XCTest
cases pin promotion, caller-wins, every gate, and
the selector scope.

Owed: segmented host publishing a frosted-backdrop
environment value and evaluating its label provider
under this verdict (same view-update scope as the
selector), LiquidGlass book-rail (cdf361c4),
dialog-footer +2 / chip-order (8da3b522), phototools
footer (15db9287), slider/IM/region-debug/Frutiger/
minimap hosts, on-device. UNVERIFIED-ON-APPLE (no
Xcode on this VM; balance + replica only).
