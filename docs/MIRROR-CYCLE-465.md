# MIRROR-CYCLE-465 — iOS leg

Android PR #119 feature
c3e6f7b53b067e919d1a2a8a49add502b7393321 (merge a6144439,
17 files +256/-172, read exactly via PAT gh.py
GH_LIMIT=1000000, STATUS 200; HEAD form crediting
bb4ca31e/052ce1a2+): RegionInfo loses `position`
(static metadata only); new ViewerSession.agentPosition
StateFlow<Vec3?>; nil reset on connect + teardown;
enterSimulator initialPosition, AgentMovementComplete,
TeleportLocal and followOwnAvatar write it (wire size>=3
guard; follow jitter gate: all per-axis deltas <0.01 m
suppressed, seated/parented skipped, 100 ms cadence);
readers switched (minimap/autopilot, map, radar-scoped
people, MCP, sound, search, info, chat, renderer, core
internals); walking emits position with ZERO region
metadata emissions (SessionRobustnessTest). Reader
fallbacks (128,128,30), terraform/global z default 25.
Local parent tree 085b28c0 == remote head 4e013373 tree
before landing. Disk 66 GB. No Xcode: UNVERIFIED-ON-APPLE.

## Landed (iOS translation, never macOS copy)

- `AgentPositionPolicy.swift` (new, pure): Vec3 +
  RegionMetadata (deliberately NO position field);
  Channel reducer modelling the two decoupled channels
  (connect/teardown nil resets, handshake metadata-only,
  four update sources, short-wire guard, walking never
  sets regionChanged); followEmits per-axis 0.01 m gate +
  seated/parented skip; 100 ms followDue cadence; reader
  table (live subscribers minimap/autopilot +
  radar-scoped people; on-demand map/MCP/sound/search/
  info/chat/renderer/core) with iOS scoped-subscription
  contract (visible + foregrounded only, cancel on
  disappear/background — strict lifecycle); fallbacks.
- `AgentPositionPolicyTests.swift`: 6 XCTest (nil resets,
  walking emits position not region + jitter suppression
  mirroring the Android test values, sources/short-wire,
  seated/parented/cadence, fallbacks, scoped
  subscription). pbxproj IDs A1B2C3D4E5F603EC–EF.
- No view file: no new surface; existing Minimap/Radar
  code already takes self/my position as parameters, so
  the channel feeds those parameters when base lands.
- Verification: python vectors PASS; swift_balance
  ([],0) x2. No Xcode/Appetize run by this leg.

## Gaps / catch-up

- G-465-1: base ViewerSession/agentPosition channel +
  RegionInfo position removal are base-candidate work
  (U-67 untouched, no base edit by this leg) — policy is
  the contract; SessionBridge/minimap/radar wiring owed
  when base verbs land. Nothing faked.
- G-465-2: Appetize main runs keep failing in SwiftPM
  tests (latest seen 48900215127 on 576b78a7) —
  coordinator/Apple-loop diagnosis, not raced; verdict
  on this landing still owed.

Landed: remote 451914755c23632b7563e21a7d5b07349dd8a5c4
(parent 4e013373, tree fded9e2b verified equal to local,
4 files +419/-0), PATCH ref 200, fresh commit readback
verified.
