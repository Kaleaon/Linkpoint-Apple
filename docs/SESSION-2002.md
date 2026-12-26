# Session 2002 -- rail badge offset + initial-selection scroll guard

Android cdf361c4 (ShellChromePrimitives.kt, queued from
the c1099/c1100 catch-up list) landed on iOS as pure
policy in `CompressedRailItemLayoutPolicy`
(SheetPaneTitlePolicy.swift), with XCTest:

- `badgedIconLeadingOffsetPt(badgeCount:)`: -17pt when
  badgeCount > 0, else 0. Android shifts badged
  vertical-rail icons 17dp start-ward so the top-end
  badge clears the centered label at enlarged font
  scales. The iOS value is signed in leading
  coordinates; the host flips the physical sign under
  RTL. Android's absolute offset(x = -17.dp) does not
  flip, so in RTL it shifts into the badge side --
  that defect is not copied.
- `shouldScrollRailItemIntoView(previousSelected:
  selected:isScrollable:)`: only a recorded
  false -> true selection transition on a scrollable
  rail scrolls. First composition (nil previous)
  never scrolls the initially selected tab into view,
  which on Android had pushed merged rail
  headers/wordmarks above the viewport.

iOS parameters: dp -> pt 1:1, touch rail, Dynamic
Type label below the icon. Host wiring owed: railItem
hosts applying the offset (layoutDirection-aware) and
a ScrollViewReader rail recording previous selection
per item. No macOS window copy is implied; macOS
mirrors separately.

UNVERIFIED-ON-APPLE (no Xcode here); replica 10/10
and swift balance only.

Queued: cdf361c4 Frutiger header collapse / LiquidGlass
book rail + ultra-compact dock padding; 8da3b522
minimap pill / dialog footer / inventory heading /
chip order; 15db9287 chat composer 680 threshold /
phototools footer spacing; ellipsize/POS-LINK/
LocalMesh/segmented hosts; panel-header two-row host.
