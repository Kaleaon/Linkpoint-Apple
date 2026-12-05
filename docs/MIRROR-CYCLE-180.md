# Mirror cycle 180 (iOS): on-device local region simulator (Android PR #23)

## Status: LANDED — simulator rules translated to iOS parameters, on Apple main (remote sha below)

Mirror cycle 180 iOS leg. Lock: Apple loop session 668 carries
a completion line (~14:00 CST) and session 669 started ~14:10
CST (Appetize verdict watch, read-only w.r.t. the tree) — the
lock did not apply; this leg touched none of session 669's
files and did not edit the shared Apple STATE.md (append race
— the STATE.md entry is left out per the brief, the record
here is the cycle's account). Appetize run 144's verdict on
`8360813c` is the next loop session's read, not this leg's.

Code commit: local `016be74` → remote
`3eef91294fe569f7207f1614d1f18858d458eb22` (tree
`f23a024f908440b885bd8638c94add2a71fad233`, parent
`8360813c`, verified §6). Fill commit: this record updated to
name the code commit's remote shas; the fill commit's own shas
are in the repo log and in the coordinator's cycle record.

## 1. Target (verified, not taken on trust)

Android PR #23 "Add on-device local region simulator", merge
`b9b7629c` (parents `e70ddb41` + `1b814082`), authored
2026-12-05, merged after Android v2.0.0.96 (`e70ddb41`).
Verified by reading the compare `e70ddb41...b9b7629c` via
`gh.py` (GH_LIMIT=1000000): 11 files, +1115/−36. First parent
confirmed `e70ddb41` by direct commit readback.

What it changes on Android:
- `LocalGridServer.kt` (new, 655 lines): the single-region
  simulator — HTTP 19000 / UDP 19001, region "Linkpoint
  Local" (1000, 1000), flat 24 m terrain, 20 m water, 4
  starter prims, XML-RPC `login_to_simulator`, seed caps,
  8 s event-queue long-poll (empty events), inventory
  skeleton + 3 starter items, UDP circuit (UseCircuitCode,
  CompleteAgentMovement, AgentUpdate movement, ChatFromViewer
  broadcast, LogoutRequest), deterministic resident UUIDs,
  invite-code gate via `LoginClient.hashPassword`.
- `LocalGridService.kt` (new, 158 lines): foreground service,
  device-only (127.0.0.1) vs LAN (0.0.0.0 + private IPv4 +
  invite code), persistent notification.
- `Login.kt`: `Grid.LOCAL` preset (key `local`, login
  `http://127.0.0.1:19000/login`); legacy `mock` key migrates
  to it; local grid always offered (DEBUG-only MOCK gating
  removed).
- `XmlRpc.kt`: `methodResponse` + `parseMethodCall`
  (XXE-hardened `parseDocument` shared with `parseResponse`).
- `Prefs.kt`: `localGridEnabled` / `localGridShareable` /
  `localGridAccessCode` (8-digit, secure storage).
- `MoreScreens.kt`: "Your Local Region" settings panel
  (run toggle, Device-only / Share-on-Wi-Fi/LAN radio, login
  URL + Copy, invite code + Copy, trusted-network warning).
- `LoginScreen.kt`: preset list is `Grid.ALL` (no DEBUG
  MOCK).
- Tests: `LocalGridServerTest.kt` (new, 167 lines — XML-RPC
  round-trip, stable resident + persistence, LAN invite-code
  gate + UDP stream with flat terrain 23.9–24.1 m and
  objects > 0), `LoginTest.kt` (+7 — local replaces legacy
  mock).

## 2. iOS translation (what landed)

This leg creates the iOS local-region shell surface in iOS
parameters — never a copy of Android Compose UI, never macOS
shell code (different parameters rule). Three new files, all
pure Swift unless noted:

- `Linkpoint/LocalRegion.swift` (new) — the simulator's
  rules as pure Swift: constants (ports 19000/19001, region
  "Linkpoint Local" 1000/1000, terrain 24 m, water 20 m),
  `normalizeName` (Android order: trim, strip, trim,
  take 31), pure-Swift MD5 + `nameUUID` (Java
  `UUID.nameUUIDFromBytes` semantics — MD5 + version/variant
  bits), deterministic agent/inventory-root/child-folder ids,
  inventory skeleton + starter items, 4 scene prims,
  `applyMovement` (0.35 m walk / 1 m run, clamp 1…255,
  z = terrain+1), `isPrivateLanAddress`, grid-info XML,
  `LocalRegionSettings` (UserDefaults switches + Keychain
  8-digit invite code), `LocalRegionStatus`,
  `LocalRegionRuntime`. The MD5 K-table and shift table were
  mechanically re-derived from the file and match
  `floor(abs(sin(i+1)) * 2^32)`; the round logic was
  transliterated to Python and matches hashlib on six
  inputs.
- `Linkpoint/LocalRegionView.swift` (new) — the Settings
  "Your Local Region" panel as a SwiftUI Form: description,
  Run toggle (DISABLED until the engine lands — see below),
  Device-only / Share-on-Wi-Fi/LAN segmented picker, login
  URL + Copy, invite code + Copy when shareable, the
  trusted-Wi-Fi warning. Excluded from the LinkpointCore SPM
  target in `Package.swift` (UIPasteboard), like the other
  app-only views.
- `LinkpointTests/LocalRegionTests.swift` (new, 17 tests) —
  mirrors the Android tests as pure-logic vectors: stable
  agent/root ids, region id, child folder ids, avatar local
  id (12397 for "Ada Resident"), MD5 vectors, name cleaning
  + 31-char cap, skeleton shape + types, starter-item ids,
  scene prims, walk/run steps + clamping, grid preset
  values, grid-info XML, LAN gating, invite-code format.
- `Linkpoint/SessionBridge.swift` — local grid preset
  (always offered, NOT DEBUG-only: the region is hosted on
  the device, so 127.0.0.1:19000 is the host on Simulator
  and on a physical device alike), `migratedGridKey`
  (`mock` → `local`), stored-key migration persisted at
  bridge init, `isVectorGrid` gains `"local"` (no map tiles).
- `Linkpoint/Minimap.swift` — comment only (vector-grid
  list note).
- `Linkpoint/LoginView.swift` — stored-key migration at
  init.
- `Linkpoint/LinkpointApp.swift` — "Local Region" button +
  sheet in the settings menu.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — refs
  `…60292`–`…60297` (live max now `…60297`, next claim from
  `…60298`).

NOT in this leg (never claimed as done): the embedded
HTTP/UDP server engine — the panel's Run toggle is disabled
with the reason on screen, and `LocalRegionRuntime` stays
`.stopped` until the engine lands (BF-180-2). The renderer
remainder (flat-terrain LayerData decode through the Metal
world view, the 4 starter prims as visible objects) rides
the same next chunk. The XML-RPC parse/respond halves are
BF-180-3 (base halves). Full surface table, test vectors
and base follow-ups: `docs/PR23-LOCAL-REGION-IOS.md`.

Real today: the `local` grid on the login screen; a stored
`mock` key migrates; logging into a region hosted by
another Linkpoint on the same LAN works through the
existing login path (invite code as password); the settings
panel, access picker and Keychain invite code are live.

## 3. Verification

- Swift balance 0 on all 7 new/changed Swift files
  (vectors.py `swift_balance`, run on the working tree).
- R62i targeted tree-mode vectors run: 25/0/0 (the
  full-suite run was killed after 9+ minutes with no output —
  the targeted run is the per-leg verification, as in
  cycle 178).
- MD5 K-table + shifts mechanically re-derived; round
  logic transliterated to Python, matches hashlib on 6
  inputs (empty, "abc", the three name-UUID seeds, the
  56-byte fox string).
- pbxproj referential validation: every PBXBuildFile
  fileRef resolves, ids unique, new refs `…60292`–`…60297`
  in all six places (build files, file refs, both group
  children lists, both Sources phases).
- OpenSim leg re-verified (root HTTP 404 — the expected
  no-route response; `/get_grid_info` answers "Linkpoint
  Test Grid").
- No Xcode compile here — Apple proof is the Appetize run
  on the new head (verdict: next loop session's read).
- No live-socket tests; no base-seed touch (U-67 in
  flight; Session 2 flag blocks base-seed ops). No
  WORK-QUEUE claim. Disk: 59 GB free at close — above the
  55 GB floor.
- s287 honoured (PR #6 never fetched). No macOS code.
  `api_push_generic.py` named in the brief does not exist
  in this workspace — the Apple push used the established
  `api_push_linkpoint_apple.py` (same script cycles
  137–179 used).

## 4. What remains catch-up (not this leg)

- BF-180-1 — LocalGridServer belongs in linkpoint-base
  commonMain (Android put it in its own core module; the
  other shells cannot reuse it).
- BF-180-2 — iOS embedded server engine + renderer
  remainder (next chunk).
- BF-180-3 — XML-RPC `methodResponse` / `parseMethodCall`
  in the iOS login path (base halves).
- BF-180-4 — base C ABI surface for the UDP packet codec
  if the engine goes the base route.
- O180-1 — First Xcode build of the new files (Appetize
  run on the new head — verdict pending, next loop
  session).
- O180-2 — Live LAN login leg (iOS device into an
  Android-hosted local region on the same Wi-Fi) — needs
  two devices, Joe-gated.
- O180-3 — The invite code is shared, not per-account
  (Android documents this; the panel repeats it).
- O180-4 — Android main has since moved to `c6c98df0`
  (atmospheric aurora + god rays) — the next mirror
  target.
- Appetize run-144 verdict (head `8360813c`) — next loop
  session's read.
- The coordinator's cycle-180 close (other four legs) —
  this record covers iOS only.

## 5. Push record

- Remote head re-read immediately before pushing
  (heads.py, `hidden_files/test-vectors/heads-cycle180-ios.txt`,
  exit 0): Apple `8360813c` (tree `a64cbba6…` == local HEAD
  `4bb3240` tree — in sync); Android `c6c98df0`
  (aurora/god-rays — past PR #23, next target); base
  `f251ca87` (U-67 still in flight); pc `21e6984a`; mac
  `074715d9` (cycle-180 fill already landed); linux
  `e70df9ba` (cycle-180 verification record landed).
- api_push created remote commit
  `3eef91294fe569f7207f1614d1f18858d458eb22` (tree
  `f23a024f908440b885bd8638c94add2a71fad233` == local HEAD
  tree); patch_ref main → `3eef9129` PATCH 200; readback
  confirms sha/tree/parent (`8360813c`)/message + 11 files.
- Fill commit: this record updated with the code commit's
  remote shas; pushed the same way (parent = local code
  commit, remote parent = `3eef9129`).
