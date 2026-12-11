# MAP-SEARCH-TELEPORT-IOS — Mirror cycle 433 (STAGED)

Target: Android PR74 merge `d7d605503b313930b84bd6210ff3d46512be83dc`
"Interactive grid-aware world map, search inspector teleports, and
safe slash teleports" (parents bc125f74 + 841262a3, 13 files,
+2656/-273), read exactly via PAT gh.py GET GH_LIMIT=1000000
(STATUS 200, pinned android-d7d60550-commit.json). Base ecf69357
untouched (U-67); Apple remote 22510a82.

## Mirrored (pure policy, iOS touch translation)
- MapTiles: ratingName (+254 Offline/255 Water), isBlockOnline
  (non-blank name, access !=254/255), regionHandle/global handle,
  globalToLocal clamp 1..254, grid-aware tileURL from login
  map-server-url (sanitize http/https, no userinfo, zoom 1..8
  alignment, nil never falls back to Second Life), terrain band
  colors/water/footprint constants.
- Login map-server-url: String or list-first, sanitized, slash-strip.
- ParcelDirectoryInfo/EventDirectoryInfo derived grid/local/handle/
  maturity (flags 0x02 Adult > 0x01 Moderate > General; handle 0 iff
  both globals <=0; grid truncates toward zero).
- Wire IDs: ParcelInfo 54/55, EventInfo 179/180, JoinGroup 343/344,
  MapBlockRequest 407. Request field order: agentData then
  parcelId / eventId u32 / groupId; MapBlock: flags u32, estateId
  u32, godlike bool, minX/maxX/minY/maxY u16 clamped 0..65535.
  Reply field orders per Android Messages.kt patch (parcel: agent,
  parcel, owner, name str1, desc str1, areas s32, flags u8, global
  f32x3, simName, snapshot, dwell f32, sale/auction s32; event:
  agent, id u32, creator/name/category str1, desc str2, date str1,
  dateUtc/duration/cover/amount u32, simName, global vec3d, flags
  u32; join: agent, group, success bool).
- Session: 8s inspector/join/profile waits (timeout nil/false,
  prior wait cancelled, removed in finally); join success ->
  AgentDataUpdate + "Joined <label>", failure -> Error notice
  "Could not join group"; requestMapBlocks guards (connected, no
  pending MapName), normalized/clamped rect, 3s active window;
  MapBlock merge store x>0||y>0, lookup completion match/sentinel
  (0,0,blank)/no-target/empty-after-window; seed current block
  defaults; terrainVersion on LayerData/reset; appendSystemMessage
  trim/non-empty; state cleared on login/disconnect, waits cancelled.
- Viewport: screen<->grid (X east, Y north), pan points/regions
  clamp 0..65535, zoom clamp 48..280 (default 112), visible bounds
  padding 1, render bounds center-anchored half-span 12, resolveTap
  online/offline-water (current region always online, local clamp
  1..254, name/access fallbacks), LRU cache default 64.
- Search inspectors: Places->ParcelInfo, Events->EventInfo,
  Groups->GroupProfile+Join (fee confirm when open+fee>0+not member);
  teleport by regionHandle with label, else simName fallback, never
  parcel title as region; failure status = reason or
  "Could not teleport to <name>"; unavailable inspector messages.
- Safe slash /tp: runCatching, CancellationException rethrown,
  failure system message `Teleport to "<region>" failed: <reason|
  Region lookup failed>`, no-scope non-current ->
  `... could not be started`; same-region local teleport.

## Not mirrored / catch-up
G-433-1 s896 landing queue (...432 -> 433), needs Joe go-ahead.
G-433-2 Live wiring: base codecs/session (U-67), SwiftUI map canvas
(pinch/pan/tap, safe areas), search inspector sheets, terrain tile
render+PNG encode, LocalGridServer equivalents are Android-test-only
(not iOS product surface), PeopleScreens backdrop tile/terrain.
G-433-3 Xcode/XCTest/on-device proof (UNVERIFIED-ON-APPLE).
Android gaps mirrored as-is: directory grid truncates (negative
globals), maturity from low flag bits only, tileURL zoom alignment
can align below origin, inspector handle-0 simName fallback.
