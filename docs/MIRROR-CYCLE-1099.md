# Mirror cycle 1099 (iOS leg)

Android cdf361c4 (in 54da1823..15db9287) fixed
`ScrollableShellRail` scrolling on initial
composition: bringing the initially selected tab
into view pushed merged rail headers/wordmarks
above the viewport. Only a later
unselected -> selected transition follows, and
only while scrollable (`maxValue in
1 until Int.MAX_VALUE`, so an unmeasured rail
does not count).

iOS audit at e04fde87: `HorizontalScrollStripPolicy`
(session 1994) covers focus-gain bring-into-view
for horizontal strips; no shell-rail selection
follow seam existed. Apple 285ee6dc..e04fde87 is
session 1999's scrollable segmented widths, not
duplicated. Session s2000 is concurrently on the
15db9287 chat-composer geometry; no overlap.

Landed `RailSelectionBringIntoViewPolicy` in
`UiInteractionCuePolicy.swift` with XCTest
vectors. iOS translation: vertical rail
`ScrollView` + `ScrollViewReader`, per-item
previous selection (nil until first evaluation),
record after every evaluation; touch drag never
triggers it, VoiceOver order unchanged.

UNVERIFIED-ON-APPLE (no Xcode here); replica
vectors and swift balance only.

Queued: cdf361c4 badged rail icon offset (-17),
Frutiger non-wide header collapse, LiquidGlass
book rail; 8da3b522 panel-header 380 / minimap
pill / bounded sheet scroll / dialog footer;
15db9287 phototools footer spacing (chat arm
with s2000); ellipsize/POS-LINK/LocalMesh hosts.
