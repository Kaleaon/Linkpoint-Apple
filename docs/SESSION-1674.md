# Session 1674 — declutter slice 9: More hub section collapse

CI: 06511086 (s1673) and e00c0450 (c843) Swift Lint +
ShellCheck failure class, Appetize cancelled. Apple head
moved 06511086 -> 03d6df19 (41 Stitch merges: script-fetch
redirect guard, Inventory Create New menu, Metal renderer
policy wiring, encrypted offline outbox, landmark folder
tree, parcel privacy gates, BVH encoder consolidation) —
iOS-origin, contract out. Android a708fd60 -> b6198ed2
(2 internal: composable decomposition, shell catalog sort)
— no shell contract.

Taken queued declutter slice 9 (Android e2997c0d): More
hub sections toggle from their headers, system section
collapsed by default. iOS: MoreHubSectionCollapsePolicy
(default collapsed = viewerSystem), header button with
chevron + localized expanded/collapsed accessibility
value (existing shell.accessibility.state_* keys, no new
catalog keys), searching forces all sections expanded.

Disclosed iOS adaptation: Android keeps Settings as a
quick tile while SYSTEM_AND_ACCOUNT is collapsed; iOS
quick tiles are Inventory/Outfits/Groups/Grid search, so
the Settings row stays visible inside the collapsed
Viewer & System section instead. Diagnostics hides until
expanded. The MCP agent card remains outside the sections
(always visible, like Android's pending-outbox row).
Declutter slices 4 (side pane) and 12 (Settings panels)
remain queued. UNVERIFIED-ON-APPLE (no Xcode here).
