# Session 1999 - scrollable segmented widths stay intrinsic

CI 285ee6dc: lint/guardrails completed/failure
(standing), builds in progress at probe; 08fa372e all
completed/failure standing. Android 54da1823..cdf361c4
ahead 2 genuine geometry commits (8da3b522 density/
sheet/chat/overlay, cdf361c4 shells).

Taken: 8da3b522 scrollable segmented tabs. Android's
scroll layout no longer fill-distributes leftover tray
width through `computeSegmentedBarWidthsPx` (the
function stays defined and tested there, uncalled by
the layout): distributing made compact tabs wider than
standard ones, inverting density monotonicity. Target
widths are the intrinsic, density-scaled widths floored
at 64 dp.

iOS audit at 285ee6dc: `SegmentedBarWidthPolicy` (s1984)
mirrored the old fill distribution and had no scroll
target-width verdict; no production caller yet (tests
only), so no host behaviour changes silently.

Landed:

- `SegmentedBarWidthPolicy.minSegmentWidth = 64` and
  `scrollLayoutWidths(intrinsicWidths:)`: intrinsic
  widths floored at 64 pt, leftover never distributed,
  tray width/spacing do not enter the verdict. Hosts
  use it whenever `usesFitOrScrollLayout` is true.
- Policy doc updated: `widths` stays the verbatim
  Android compute function; scroll hosts must not use
  it to fill a scrollable bar.
- XCTest: intrinsic preservation, compact-vs-standard
  density monotonicity, 64 pt floor, empty input.

Still queued from 8da3b522/cdf361c4: chat channel
badge yields below 680, panel-header compact
breakpoint 340 -> 380, minimap collapsed pill strip,
bounded-height sheet scroll, dialog footer +2,
LiquidGlass book rail, rail bring-into-view on later
selection only, badged rail icon offset. Plus earlier
ellipsize/segmented-enabled/flow-wrap arms, POS/LINK
producer, LocalMesh host, on-device.

UNVERIFIED-ON-APPLE (no Xcode on this VM).
