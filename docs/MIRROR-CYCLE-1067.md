# Mirror cycle 1067 (iOS)

Android ac74c12f..72cbb7ec ahead 2: 71cc31be
(nil-UUID group tags, landed iOS s1958 a0f3941a)
and 72cbb7ec (segmented tab touch height floored
at 48dp for explicit heights too). The latter is
verified-already on iOS: s1949
PhototoolsCompactBodyPolicy.segmentedTabTouchHeightPt
already floors density and explicit inputs at
48pt (the Android explicit branch defect was
flagged and not copied then; Android has now
fixed it the same way). Apple dfd6c394..a0f3941a
= s1957 chat-row border + s1958 nil-UUID group
identifiers, verified-already.

Landed: the remaining inline id-derived
accessibility identifiers in GroupChatView --
group thread switcher, group notice summary and
card, and the notice actions (save calendar,
remind me, notifications denied/settings, export
ICS, accept/decline attachment) -- now route
through GroupRowAccessibilityPolicy.identifier,
so a nil-UUID group or notice yields an empty
identifier instead of a colliding
prefix_00000000-... tag. Real ids keep their
exact previous identifiers. The thread switcher
passes empty, not nil: BoundedFlowActionRow
falls back to the item id, which for a nil-UUID
group is the nil UUID itself.

Participant/roster person-id identifiers are a
separate surface, not folded. Chat-row host
apply, stargate strip exact 10, panel/phototools/
mixer/entity/HUD-preview host wiring remain owed.
UNVERIFIED-ON-APPLE (no Xcode here).
