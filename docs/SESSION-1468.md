# Session 1468 (iOS) — waypoint altitude bounds

`WaypointStore.parse` range-checked x/y (`0...256`) but not z.
`Double("inf")`, `Double("nan")`, and `Double("1e30")` all parse
successfully, so a corrupt or hand-edited `waypoint.txt` loaded
as a valid waypoint and then trapped in the waypoint row's
`Int(waypoint.z.rounded())` (`Minimap.swift`) and in
`NavigationCoordinator.teleportToWaypoint`'s `Int(waypoint.z)`
label. The same unclamped values could arrive in memory from
`setWaypointFromChatLink` / `setWaypointFromMapTap`, be
persisted, and trap before the next load ever rejected them.

Fix, at the model root:

- `MinimapWaypoint` gains an explicit initializer that
  normalizes coordinates — x/y clamp to the region-local
  `0...256` the waypoint file accepts, z to the SLurl
  `0...4095`, NaN lands on the lower bound — with the same
  signature as the former memberwise initializer.
- Custom `Decodable` rebuilds through that initializer, so
  persisted JSON cannot carry out-of-range coordinates past
  the clamp (synthesized Codable assigns fields directly).
- `WaypointStore.parse` now also rejects z outside
  `0...4095`, keeping the file format's all-or-nothing
  corrupt-record rule consistent across all three axes.
  In-range files, including z = 4095 and x/y = 256, parse
  exactly as before; `slurlDestination` clamping is unchanged.

One XCTest covers parse rejection (`inf`, `-inf`, `nan`,
`1e30`, `-1`, `4096`), boundary acceptance, construction
normalization, and decode normalization.

iOS shell hardening; nothing to mirror. UNVERIFIED-ON-APPLE:
no Xcode compile in this sandbox — verified by swift_balance,
a Python replica of the parse/clamp vectors, and readback.
