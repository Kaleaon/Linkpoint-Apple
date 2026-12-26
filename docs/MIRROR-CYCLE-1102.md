# Mirror cycle 1102 (iOS) - IM thread close sibling

Android 694f98d6..c03081c0 is one chat composable
brace fix (then spotless/import merge to 8780353e):
no iOS contract. Apple f97af631..00009835 is session
2004's slider numeric-editor focus-return policy,
already landed, not duplicated. CI 00009835 and
f97af631: Lint / Swift Lint / Appetize all
completed/failure (standing class).

Queued arm taken from Android `2f76d674`: the IM
thread close button is a sibling of its selectable
chip, never trailing content nested inside it - a
nested clickable merges into the chip semantics
node, so activating the chip could close the thread
instead of switching to it.

iOS audit at 00009835: the IM switcher strip in
`MessagesView` renders `BoundedFlowActionRow` chips
with no close control, and no close-thread store
action or `chat_im_close` string exists yet. Landed
the verdict seam in `BoundedFlowActionRowPolicy.swift`
(`ImThreadCloseSiblingPolicy`): sibling placement
with separate accessibility elements, Android's
48 pt close target / 16 pt glyph, chip/close
identifiers mirroring the Android test tags,
.isSelected only on the chip, disjoint tap routing
(chip switches, close closes), overflow rows
switch-only (a Menu row is one Button; nesting a
close there re-creates the defect), and no close
for blank/nil-UUID ids. 5 XCTest.

Host wiring owed: close sibling button beside each
inline IM switcher chip in `MessagesView`, a
close-thread store action, the localized
close-thread accessibility label, and a close path
for overflow-folded threads. Remaining `2f76d674`
arm: frosted labelProvider scope.

UNVERIFIED-ON-APPLE (no Xcode here); replica and
swift balance only. Disk 54G below floor,
source-only.
