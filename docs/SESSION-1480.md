# Session 1480 — @showinv / @showworldmap host consumption

`canOpenInventory()` / `canOpenWorldMap()` and the
`inventoryLocked` / `worldMapLocked` decision fields had exactly
one consumer: the RLVa audit sheet. The shell itself never gated
either surface, so `@showinv=n` / `@showworldmap=n` changed
nothing the resident could see. (Same audit found
`canAcceptTeleportLure` / `lureAcceptBlocked` consumerless too,
but there is no incoming teleport-offer surface in the iOS shell
to gate yet — that stays queued with SellLand.)

## What landed

- `RlvaUiGateDecision.inventoryBlockedNotice` /
  `worldMapBlockedNotice` — nil when disabled or unlocked,
  restriction wording otherwise (same pattern as the
  `@sendim` / `@recvim` notices, sessions 1475-1479).
- `InventoryView` renders the blocked banner instead of the
  workspace while `@showinv=n` stands, on every surface that
  embeds it (modal tool, docked panel, desktop window, split
  cockpit); the sheet title falls back to "Inventory" so a
  folder name cannot leak, and the appear-refresh / folder
  fetch do not run while locked. Lifting the lock restores the
  workspace in place; navigation path and filter state are
  untouched.
- `MapTabView` renders the blocked banner instead of
  `WorldMapView` in world-map mode while `@showworldmap=n`
  stands. Minimap, landmarks, destinations, and history modes
  are separate surfaces and stay available; the mode switcher
  stays usable. `MapTabView` now reads
  `CommerceInventoryStore` from the environment, as
  `InventoryView` already does on the same surfaces.
- 1 XCTest covering disabled/enabled/lift-one-lock behaviour
  for both gates, notices, and decision fields.

## Verification

swift_balance + Python replica of the notice logic; no trailing
whitespace. UNVERIFIED-ON-APPLE: no Xcode/macOS SDK/iOS
simulator on this Linux VM — the banner layout, environment
injection on every `MapTabView` surface, and VoiceOver
announcement need a real Apple build to prove.

iOS shell wiring of the existing RLVa contract; nothing to
mirror (Android hosts own their `@showinv`/`@showworldmap`
gaps). Queued: `@tplure` incoming-offer surface, `@shownames` /
`@showloc` hosts, G-702-1 texture/landmark, G-715-1 remainder,
G-701-1 SellLand, burst #1546, on-device.
