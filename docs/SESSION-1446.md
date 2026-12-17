# Session 1446 — health badge at destination rows

CI verdicts read this session:

- `32f10124` (cycle 708): Lint 50056539775 SUCCESS;
  Swift Lint & Format 50056539970 SUCCESS; Appetize
  50056539836 pending.
- `ccd419e1` (session 1445): Lint 50054075535 SUCCESS;
  Swift Lint & Format 50054075667 SUCCESS — SwiftFormat
  and SwiftLint strict green over the recovery raise;
  Appetize 50054075586 in progress, known layers
  (simulator localization/SwiftUI lint, visionOS
  XCFramework, macOS SwiftPM tests; iphoneos running).
- `efd27bdf` (session 1444): Appetize 50050412062
  FAILURE final, the known four build layers.

Landed (G-692 catch-up): region-health badge rendering
at destination rows, closing the last presentation
remainder from cycle 692 / session 1423.

- `TeleportRegionHealth.showsDestinationBadge` — only
  a proven verdict badges; unknown renders nothing
  rather than a guessed label on every row.
- `TeleportStore.regionHealth(forRegion:)` — the same
  held map-block data and 120 s freshness bound as the
  dispatch pre-check; capacity is never held, so full
  is never claimed from map data alone.
- `TeleportRegionHealthBadge` — icon + catalog label
  (`teleport.region.health.*`, landed session 1423),
  never colour alone, capsule matching the maturity
  chip. Wired into Destination Guide rows (region from
  the parsed destination) and Teleport History rows
  (entry region name; visual only there, the row
  button keeps its existing VoiceOver label).
- 2 XCTest: unknown without map blocks, badge table.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified
by swift_balance, exact anchors, and CI on the landed
head.

Catch-up: recovery raise for home/landmark/handle
targets when their retry verbs exist; landmark-row
badge when landmark region data exists; G-698-1
post-disconnect sheet+strip; G-693-1 renderer host;
G-689-1 inline transcript; G-694-1 staged-file
deletion host; G-701-1 remainder BuyLand/SellLand;
G-708-1 biometric gate; burst #1546.
