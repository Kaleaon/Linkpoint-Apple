# Session 1964 — Link Manager two-column layout policy

Android delta since 0b933686: ahead 2 — 1ae8a68c (Link Manager
reads adaptive sheet spec, two-column at studio widths) plus
371f5883 (CI executable-bit restore, no iOS contract). The Link
Manager contract is taken.

CI at c1070 head 0f04abd9 and s1963 c9e673dd: Lint, Swift Lint
& Format, and Appetize all completed/failure (standing).

iOS audit at 0f04abd9: InventoryLinkManagerSheetView is a
grouped List (Find and Broken folder-grouped, Replace flat)
with no AdaptiveSheet/twoColumn/window-width seam, so no host
wiring is invented. LinkManagerLayoutPolicy in
SheetPaneTitlePolicy.swift pins the Android math in iOS
parameters: columnCount 2/1 (bool and resolved-spec forms),
flat rows, grouped rows that never cross a folder boundary
with per-group odd-tail trailing spacer, first-index row
identity, non-positive/empty groups yield no rows. XCTest
covers pairing, spacers, grouping, and end-to-end resolved
studio/phone specs.

Host wiring owed: read the resolved creative-studio spec in
InventoryLinkManagerSheetView and render two-across rows in
all three tabs. Mac link-manager/persona-studio/person-id/
border-stroke/effective-scale seams owed at gate, staged-only.

UNVERIFIED-ON-APPLE: verified by swift_balance, a Python
replica of the policy logic, trailing-whitespace check, and
readback; no Apple compile/run in this sandbox.
