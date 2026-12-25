# Mirror cycle 1055 (iOS leg)

Target: queued Android 3bb852d4 dual-pane inventory
state sync + header collapse. The briefed ranges
were already landed by the Apple loop: Apple
d4145f94..2be61deb is s1940 pie token-carried HC,
and Android 8be52dca..7c693259 compact-height
sheet scrolling landed as s1941 99f81840. Android
has since advanced one test-only commit (5e7a8ab4
guardrail ceilings, no iOS contract).

Android contract (3bb852d4): dual-pane active
requires the side pane visible; the toggle keys
off active (enabled-but-hidden re-enables and
reveals instead of switching off); book / tabletop
/ portrait-stacked / wide-horizontal modes move
collapse into the inventory header (chevron-down
stacked, chevron-right otherwise, rail/bar toggle
suppressed, action only while the pane is
visible); the classic sticky toolbar stacks under
292 + 48 per host action when compact (<460) and
under 728 with a collapse action (else 680) when
not.

iOS audit at 99f81840: InventoryDualPanePolicy
carried only the width/size-class support gate and
move eligibility; no active/toggle sync, header
collapse, or toolbar stacking seam.

Landed InventoryDualPaneHostPolicy in
Linkpoint/InventoryTabsSharingPolicy.swift with
XCTest coverage in InventoryTabsSharingPolicyTests.

Host wiring still owed: the split host feeds
side-pane visibility into isDualPaneActive /
toggleOutcome, the inventory header renders the
collapse button only when headerCollapseVisible
fires (48pt frame, above the 44pt touch floor),
the rail toggle honours suppressRailToggle, and
the sticky toolbar asks stackToolbarActions.
Shell/body split unify (c9f1c854) and tablet shell
chrome (43da7d8d) from the same Android delta
remain queued, not folded in.

Verification: swift_balance ([], 0) on both Swift
files, python replica of the active/toggle/header/
stacking table, trailing whitespace 0, readback at
the landed commit. UNVERIFIED-ON-APPLE (Linux VM,
no Xcode). Mac seam owed at the staged-only gate.
