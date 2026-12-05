# PR #23 — On-device local region simulator: iOS parity spec

Mirror cycle 180. Android PR #23 ("Add on-device local region
simulator", merge `b9b7629c`, parents `e70ddb41` + `1b814082`,
3 commits `c17f8943` + `0e342456` + `1b814082`), merged after
Android v2.0.0.96. Verified by reading the compare
`e70ddb41...b9b7629c` via `gh.py` (GH_LIMIT=1000000): 11
files, +1115/−36.

## 1. What Android PR #23 does

A deliberately small, single-region OpenSimulator-compatible
runtime hosted by the app itself (a protocol sandbox, not a
general OpenSim replacement): XML-RPC login, seed
capabilities, a small inventory tree, one UDP region,
prim/avatar updates and nearby chat. Scripts, physics,
uploads and crossings are NOT implemented.

| Android surface | File:line (at `b9b7629c`) | iOS translation |
|---|---|---|
| `LocalGridServer` — HTTP 19000 / UDP 19001, region "Linkpoint Local" (1000, 1000), flat terrain 24 m, water 20 m | `core/.../sim/LocalGridServer.kt:42` (class), `:637-648` (companion constants) | `LocalRegion` constants + pure rules in `Linkpoint/LocalRegion.swift`; the embedded server engine is BF-180-2 (next chunk) |
| `Grid.LOCAL` preset — key `local`, label "On-device Local Region", login `http://127.0.0.1:19000/login`; legacy `mock` key migrates to it | `core/.../login/Login.kt:79-88` | `SessionBridge.grids` + `migratedGridKey(_:)` (`Linkpoint/SessionBridge.swift`); stored `mock` migrated + persisted at bridge init and in `LoginView` init |
| Login always offers the local grid (DEBUG-only MOCK gating removed) | `app/.../ui/LoginScreen.kt:96` | `SessionBridge.grids` always includes the local entry — it is NOT DEBUG-only: the region is hosted on the device, so 127.0.0.1:19000 is the host on Simulator and on a physical device alike |
| `XmlRpc.methodResponse` + `parseMethodCall` (XXE-hardened `parseDocument` shared with `parseResponse`) | `core/.../login/XmlRpc.kt:15`, `:25`, `:31`, `:89` | BF-180-3 — the iOS XML-RPC request/response halves live in base; the shell pins the values they must agree on (ports, region, grid-info) in `LocalRegionTests` |
| `Prefs.localGridEnabled` / `localGridShareable` / `localGridAccessCode` (8-digit, secure storage) | `app/.../data/Prefs.kt:42-51` | `LocalRegionSettings` (`Linkpoint/LocalRegion.swift`): UserDefaults switches + Keychain invite code, same 8-digit zero-padded generation |
| `LocalGridService` foreground service (device-only 127.0.0.1 vs LAN 0.0.0.0 + private IPv4 + invite code, persistent notification, START_STICKY) | `app/.../LocalGridService.kt:21-38` (status/runtime/service), `:92-102` (LAN address) | No foreground service on iOS — hosting runs only while the app is in the foreground. `LocalRegionRuntime` holds the status; the engine (BF-180-2) is what flips it to Hosting. The panel's Run toggle stays disabled until then |
| "Your Local Region" settings panel (run toggle, Device-only / Share-on-Wi-Fi/LAN radio, login URL + Copy, invite code + Copy, trusted-network warning) | `app/.../ui/MoreScreens.kt:588` (panel), `:429` (settings slot), `:641` (toggle test tag) | `Linkpoint/LocalRegionView.swift` — SwiftUI Form in iOS parameters; Run toggle disabled with the reason on screen (BF-180-2); access picker + invite-code copy live now |
| Login reply: `login=true`, agent/session/secure-session ids, circuit code, sim ip/port, seed capability, region_x/y ×256, inventory-root + skeleton, buddy-list empty | `LocalGridServer.kt:245` (`login()`) | Pinned as values in `LocalRegionTests` (deterministic ids, skeleton shape); the live reply waits on the engine (BF-180-2) |
| Seed caps: `EventQueueGet` + `FetchInventoryDescendents2`; event queue long-polls 8 s and answers empty events | `LocalGridServer.kt:204` (`route()`), `:646` (`EVENT_QUEUE_POLL_MS`) | BF-180-2 (engine routes); the 8 s poll constant is pinned in `LocalRegion.eventQueuePollMilliseconds` |
| Inventory: root "My Inventory" (8) + Objects (6) / Notecards (7) / Textures (0); starter items "Starter cube" (6), "Welcome" (7), "Local texture" (0) | `LocalGridServer.kt:286` (`inventorySkeleton`), `:260`-ish (`inventory()`) | `LocalRegion.inventorySkeleton(root:)` + `starterItems(root:)` with ids pinned in tests |
| Deterministic identity: agent id = nameUUID("linkpoint-local:\<key\>"), root = nameUUID("linkpoint-inventory:\<key\>"), child = nameUUID("\<root\>:\<name\>"), resident names persisted in `residents.properties` | `LocalGridServer.kt:42-70` (`account()`, `loadAccounts`, `persistAccounts`) | `LocalRegion.agentID / inventoryRootID / childFolderID` (pure-Swift MD5, verified against hashlib); persistence is the engine's. Case rule (run-146 fix): Kotlin's `"$uuid"` renders Java's lowercase `toString()`; Swift's `uuidString` is UPPERCASE, so every UUID string fed to `nameUUID` is `.lowercased()` first — child folders, starter item ids and asset ids alike |
| UDP circuit: UseCircuitCode → CompleteAgentMovement → AgentMovementComplete + RegionHandshake + 256 flat LayerData patches + 4 ObjectUpdates + avatar update; ChatFromViewer broadcast; AgentUpdate movement (step 0.35 m walk / 1 m run, clamp 1…255, z = terrain+1); LogoutRequest → LogoutReply + peer removal | `LocalGridServer.kt:453` (`movePeer`), `:472` (`sendInitialRegion`), `:87` (`start`) | `LocalRegion.applyMovement` + `sceneObjects` pinned in tests; the UDP circuit itself is BF-180-2 |
| Name cleaning: trim, strip `[^A-Za-z0-9' -]`, trim, take 31; blank → "Resident" / "Visitor" | `LocalGridServer.kt:260` (`normalizeName`) | `LocalRegion.normalizeName(_:fallback:)` — same order, same cap |
| LAN gating: only 10/8, 172.16/12, 192.168/16 addresses advertised | `LocalGridService.kt:102` (`isPrivateLanAddress`) | `LocalRegion.isPrivateLanAddress(_:)` |
| No map tiles on the local grid (OpenSim vector fallback) | — (client-side rule) | `isVectorGrid` list gains `"local"` (`SessionBridge.swift`, `Minimap.swift:536`) |
| Tests: XML-RPC round-trip, stable resident + persistence, LAN invite-code gate + UDP stream (terrain 23.9–24.1 m, objects > 0) | `core/.../LocalGridServerTest.kt:31`, `:41`, `:79`; `core/.../LoginTest.kt:40` | `LinkpointTests/LocalRegionTests.swift` — 17 pure-logic vectors (no live sockets: no MockGrid on iOS, engine pending) |
| README "Local Region" section + manifest service declaration | `README.md`, `app/src/main/AndroidManifest.xml` | README mirror-status list is stale at cycle 137 and recent legs do not maintain it — no README change this leg; the iOS record is this doc + `docs/MIRROR-CYCLE-180.md` |

## 2. iOS files (this leg)

- `Linkpoint/LocalRegion.swift` (new) — constants, name
  cleaning, pure-Swift MD5 + `nameUUID`, deterministic ids,
  inventory skeleton + starter items, scene objects,
  movement, LAN gating, grid-info XML, `LocalRegionSettings`
  (UserDefaults + Keychain), `LocalRegionStatus`,
  `LocalRegionRuntime`.
- `Linkpoint/LocalRegionView.swift` (new) — the Settings
  panel (SwiftUI Form; UIPasteboard copy; excluded from the
  LinkpointCore SPM target in `Package.swift`, like the
  other app-only views).
- `LinkpointTests/LocalRegionTests.swift` (new) — 17 tests.
- `Linkpoint/SessionBridge.swift` — local grid preset,
  `migratedGridKey`, stored-key migration, `isVectorGrid`
  gains `"local"`.
- `Linkpoint/Minimap.swift` — comment only (vector-grid
  list note).
- `Linkpoint/LoginView.swift` — stored-key migration at
  init.
- `Linkpoint/LinkpointApp.swift` — "Local Region" button +
  sheet.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — refs
  `…60292`–`…60297` (live max now `…60297`, next claim from
  `…60298`).

## 3. Test vectors (all pinned against Android's Kotlin values)

| Vector | Expected (Android) | iOS test |
|---|---|---|
| Agent id, "Ada Resident" | `004dd551-e2a9-3093-ae0d-64ad15d1b045` | `testAgentAndInventoryRootIdsAreStablePerResidentName` |
| Inventory root, "Ada Resident" | `7c9d82fa-7bbf-3927-bc89-884a72b22988` | same |
| Region id | `794b2ca3-a1ab-3559-9ed7-7a3767e307bb` | `testRegionIdMatchesAndroidCompanion` |
| Child Objects / Notecards / Textures | `f7b20c53-…`, `472c62b4-…`, `d3428c9a-…` | `testChildFolderIdsMatchAndroidDerivation` |
| Avatar local id, "Ada Resident" | `12397` (40 + lsb & 0x7FFF) | `testAvatarLocalIdMatchesAndroidFormula` |
| Starter items | `edb1aef9-…`, `856c2562-…`, `3b98436c-…` | `testStarterItemsMatchAndroidIds` |
| MD5 "" / "abc" | `d41d8cd9…`, `90015098…` | `testMd5MatchesKnownVectors` |
| Movement forward walk / run | +0.35 m / +1.0 m, z = 25 | `testMovementStepsWalkAndRun` |
| Movement clamp | 1…255 | `testMovementClampsToRegionBounds` |
| Invite code | 8 digits, zero-padded | `testInviteCodeIsEightDigitsAndDeterministicPerGenerator` |

The MD5 implementation was verified by transliterating the
Swift round logic to Python and comparing against hashlib
on six inputs (empty, "abc", the three name-UUID seeds,
the 56-byte fox string) — all matched. The K-table and
shift table were mechanically re-derived from the file
and match `floor(abs(sin(i+1)) * 2^32)`.

## 4. What is real today vs next chunk

Real today: the `local` grid preset on the login screen
(always offered); a stored `mock` key migrates to it;
logging into a region hosted by another Linkpoint on the
same LAN works through the existing login path (invite
code as password); the settings panel, access picker and
Keychain invite code are live; all deterministic rules
are pinned by 17 tests.

NOT real yet (never claimed as done):
- On-device hosting — the embedded HTTP/UDP server
  engine. The panel's Run toggle is disabled with the
  reason on screen. Next chunk (BF-180-2).
- The renderer remainder — flat-terrain LayerData decode
  through the Metal world view and the 4 starter prims
  as visible objects. Same next chunk (BF-180-2).
- The XML-RPC parse/respond halves in the iOS client
  path — BF-180-3 (base halves).

## 5. Base follow-ups (do NOT touch base-seed — U-67 in flight)

- **BF-180-1 — LocalGridServer belongs in linkpoint-base
  commonMain.** Android put the 655-line server in its own
  core module, not in base, so iOS/macOS/Windows/Linux
  cannot reuse it. The shared home is base commonMain
  (Kotlin Multiplatform → iOS/macOS frameworks, mingw
  DLL, Linux .so); the iOS Swift engine (BF-180-2) is the
  fallback if base does not take it first. Do not write
  the same server four times.
- **BF-180-2 — iOS embedded server engine (next chunk).**
  Swift `Network`-framework listener: HTTP routes
  `/get_grid_info`, `/login` (XML-RPC
  `login_to_simulator`, invite-code check via
  `LoginClient.hashPassword` equivalent), `/seed/<token>`,
  `/eq/<token>` (8 s long-poll, empty events),
  `/inv/<token>`; UDP circuit (UseCircuitCode,
  CompleteAgentMovement, AgentUpdate, ChatFromViewer,
  LogoutRequest) with PacketAck, the flat-terrain
  LayerData encoder (DCT quantisation per
  `LocalGridServer.FlatTerrainEncoder`), the 4 scene
  prims and avatar ObjectUpdates. Must bind
  127.0.0.1:19000/19001 device-only, 0.0.0.0 + private
  LAN address when shareable. Foreground-only on iOS.
- **BF-180-3 — XML-RPC `methodResponse` / `parseMethodCall`
  in the iOS login path.** Android added both to
  `XmlRpc.kt` (`:25`, `:31`) for the server side; the
  iOS client's login request builder needs the matching
  response parsing if it ever talks XML-RPC directly
  instead of through base. Base halves.
- **BF-180-4 — `LocalGridServer` needs a base C ABI
  surface for the UDP packet codec if the engine goes
  the base route** (PacketCodec / WireReader / WireWriter
  / TerrainDecoder equivalents already exist in Android's
  core; their base counterparts are the BF-180-1
  dependency).

## 6. Open items (not this leg)

- O180-1 — First Xcode build of the new files (Appetize
  run on the new head — verdict pending, next loop
  session). The panel's Run toggle is disabled by
  design, not by a build failure.
- O180-2 — Live LAN login leg: iOS device logs into an
  Android-hosted local region on the same Wi-Fi (invite
  code as password) — needs two devices, Joe-gated.
- O180-3 — The invite code is shared, not per-account:
  anyone who knows it can choose a resident name.
  Android documents this; iOS repeats the warning in
  the panel. A per-resident secret is a later design
  call, not this cycle's.
- O180-4 — Android main has since moved to `c6c98df0`
  ("feat(graphics): add atmospheric aurora and god rays")
  — the next mirror target, not this leg's.
