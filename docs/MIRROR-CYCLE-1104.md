# Mirror cycle 1104 (iOS)

Android 49e20380..ac460d73 (ahead 23) is a merge /
semantic-token guardrail train. Its one behavioural
arm, 52d1ba3f (worn RLVa picker: same-point replace
stays enabled under @detach=n, move to another point
stays locked), is already iOS behaviour:
`AttachmentMoveDetachPolicy` in
WearablesController.swift skips the detach check for
a same-point re-attach and enforces it for a move.
Verified already; not duplicated. The semantic-token
renames have no iOS contract (SwiftUI theme tokens
already resolve through LinkpointTheme).

Apple 6a2e6a8a..db5471d7 is s2007 (segmented label
frosted-host verdict), iOS-origin, verified already.
This cycle lands its queued host wiring:

- `EnvironmentValues.frostedBackdropHost` (default
  false) in Theme.swift.
- `SegmentedFrostedHostScopes` + `scopes(...)`
  resolving label and selector scopes together,
  including the PipBoy nav-chrome gate.
- `View.segmentedLabelFrostedHost(...)` publishing
  the label scope to the label subtree, reading the
  caller value from above the modifier.
- `View.segmentedSelectorFrostedHost(
  callerInFrostedHost:)` re-nesting the selector
  under the caller's original value.

Owed: the segmented host view applying these to its
label provider and selector in one view-update
scope, LiquidGlass book-rail (cdf361c4),
dialog-footer +2 / chip-order (8da3b522),
phototools footer (15db9287), slider/IM/
region-debug/Frutiger/minimap hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM; balance +
replica only).
