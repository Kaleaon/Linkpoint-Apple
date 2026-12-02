# U-79 Live minimap + waypoints — iOS shell-side piece (mirror cycle 44)

## What landed

The U-79 shell-side piece in iOS parameters (Swift + SwiftUI,
Filament on Metal — the Metal world view does not exist yet, so
the minimap is the MAP-tab strip, not the M3 overlay):

- `Linkpoint/Minimap.swift` — the pure model + geometry: zoom
  spans, marker kinds (shapes-never-colour-only), north-up
  projection, edge clamping, bearings, direction words, the one
  waypoint slot, the snapshot the bridge publishes.
- `Linkpoint/WaypointStore.swift` — the per-account waypoint
  file, pinned: Application Support
  `linkpoint/map/<grid>_<name>/waypoint.txt`, format
  `# linkpoint-waypoint v1` (shell-owned — no base format exists).
- `Linkpoint/MinimapView.swift` — the SwiftUI strip + WAYPOINT
  row + status line + marker list: touch-first, safe-area aware,
  1 s poll only while visible, ROTATE shown disabled, TELEPORT
  TO WAYPOINT shown disabled.
- `Linkpoint/SessionBridge.swift` (Minimap section) — the
  snapshot publisher: reads `session.region` + `session.nearby`
  + `session.friends`, maps friend/other kinds, loads/saves the
  waypoint per account, clears on arrival (< 4 m).
- `Linkpoint/TextModeView.swift` — the MARKERS section (§10):
  waypoint row + marker rows with distance + bearing as numbers.
- `Linkpoint/LinkpointApp.swift` — the Minimap sheet off
  ConnectedView (until the shell grows a MAP tab).
- `Linkpoint/AccessibilitySettings.swift` — `.minimap` joins
  `m2CuesWithIOSHost`: the minimap is the first cue host on iOS
  (its markers paint through the radar friend/stranger cues).

## U-74 re-push — NOT this leg (already landed)

The cycle-43 U-74 iOS piece was recovered by the cycle-43
coordinator itself and is already on Kaleaon/Linkpoint-Apple
main: code at remote `68e8487f` (local leg commit `9867c07`,
tree `c173a3bc` == remote tree) + record `2c77c94f` (local
`366f648`, tree `b9a435e9` == remote tree). The brief's
preliminary step (re-push local `6d41352` onto `e6a9964f`) was
cancelled by the coordinator's correction before this leg
touched anything — `6d41352` no longer exists in the tree, and
pushing on `e6a9964f` would have risked clobbering the
recovered landing (push-race rule). Remote head verified fresh
this leg with `gh_head.py` + `git fetch`: `2c77c94f`. Local
HEAD `366f648` tree == remote head tree, so no sync commit was
needed — the U-79 commit chains directly onto `366f648` with
its local parent tree equal to the remote head tree.

## Base surface wired against (read-only)

Base-seed HEAD `9ab9dd4` (remote `f251ca87` per the coordinator
— U-67 still IN PROGRESS, NOT landed). All pins re-read live
this leg; the spec's line numbers hold exactly:

| Surface | Pin | What the shell uses |
|---|---|---|
| `ViewerSession._nearby` / `nearby` | `ViewerSession.kt:113–114` | The nearby feed (`StateFlow<List<NearbyAvatar>>`) — the minimap's avatar source |
| `ViewerSession.region` | `ViewerSession.kt:116` | `StateFlow<RegionInfo?>` — name / handle / self position |
| `ViewerSession.friends` | `ViewerSession.kt:112` | `StateFlow<List<Friend>>` — friend vs other kind |
| `ViewerSession.applyCoarse` | `ViewerSession.kt:3109` | Private — feeds `_nearby` from CoarseLocationUpdate; the shell reads the flow, never the message |
| `ViewerSession.avatarRootPosition` | `ViewerSession.kt:2654` | Private — the shell does NOT call it; `_nearby` already carries x/y/z + distance (the U-66 helper is the core's, not the shell's) |
| `ViewerSession.teleport` | `ViewerSession.kt:5058` | Name-based only, MapNameRequest round trip — NEVER used for the waypoint (D-U79-S6); the direct-handle verb does not exist |
| `ViewerSession.bodyYawRadians` | `ViewerSession.kt:5132` | Exists, compass convention UNVERIFIED — ROTATE + self arrow/wedge stay M3-gated |
| `ViewerSession.teleportToLandmark` | `ViewerSession.kt:2780` | Landmarks are inventory items — waypoints are not (never confused) |
| `Friend` / `SEE_ON_MAP` | `Models.kt:41` / `:60` | `Friend(id, name, online, rightsGiven, rightsHas)`; SEE_ON_MAP = bit 2 |
| `Friend.givenSeeOnMap` / `hasSeeOnMap` | `Models.kt:69` / `:75` | The party gating check (§8) — used when the U-78 party snapshot lands |
| `NearbyAvatar` | `Models.kt:80` | `(id, name, x, y, z, distance)` — x/y/z ints, z already ×4 to metres |
| `RegionInfo` | `Models.kt:82–94` | `(name, access, handle: Long, position: FloatArray?, waterHeight, terrain, simOwner, isEstateManager)` — self position is `position` |
| `MapTiles.around` / `tileUrl` | `tools/MapTiles.kt:8` / `:20` | `tileUrl` = `https://map.secondlife.com/map-1-$x-$y-objects.jpg` — NOT fetched in M2 (tile-host decision O-U79-4 open) |
| `MapTiles.WATER_COLOR` | `tools/MapTiles.kt:22` | `0xFF1B3A5C` — the vector-fallback water colour |
| `MapBlockInfo` | `net/Messages.kt:411` | `(x, y, name, access, regionFlags, waterHeight, agents, mapImageId)` — handle math `((x*256L)<<32)|(y*256L)` |
| `CoarseLocationUpdate` | `net/Messages.kt:1667` | The coarse feed (z ×4 — verified by T5) |
| `MapBlockReply` | `net/Messages.kt:1713` | The map-blocks feed |
| Waypoint / marker / ping types | — | ZERO in `commonMain` (re-grepped this leg): no `Waypoint`, no `WaypointStore`, no `MarkerKind`, no `MinimapPin`, no `PingPin`. No U-79 base half exists; no U-79 WORK-QUEUE item exists (G-U79-10). |

## iOS parameters (translation, never a copy)

- **Touch-first:** tap the canvas sets the waypoint (§6.2);
  tap a marker ROW selects it (name + distance on the canvas) —
  touch has no hover and no right-click, so selection through
  the row list is the iOS translation of "name on hover/select".
  Double-tap sets the waypoint only (§6.4) — the teleport half
  waits on the verb.
- **Single-window phone/tablet:** the strip is a square sized
  to the available width (max 480 pt), presented as a sheet off
  ConnectedView until the shell grows a MAP tab. No multi-window
  code (contrast macOS — never copied here).
- **Safe areas:** the strip never draws under the notch /
  Dynamic Island / Home indicator; only the background colour
  extends under it.
- **Lifecycle / background limits:** the 1 s poll (§4.7) runs
  only while the sheet is visible; nothing is polled in
  background. No background modes are declared.
- **Sandbox:** the waypoint file lives in Application Support
  (`linkpoint/map/<grid>_<name>/waypoint.txt`) — app-private,
  no file provider, no shared container, no iCloud sync.
- **VoiceOver:** the canvas is one accessibility element with a
  spoken summary (region, span, nearest marker, waypoint
  distance); every marker row is a labelled button; the
  WAYPOINT row and status line carry labels.
- **Text scale:** the strip reads the U-74 text-scale
  environment like every other sheet (via the app root).

## Marker kinds (spec §5 — shapes, never colour-only)

| Kind | Shape (iOS) | Colour cue (U-74) |
|---|---|---|
| Self | Filled circle + white ring + `YOU`, always centred (§5.1) | Yellow fill (SL shape); M2 plain dot — no arrow, no wedge |
| Friend | Filled circle (§5.2) | `.radarFriend` → bluishGreen #009E73 under the preset |
| Other resident | Hollow diamond (§5.3) | `.radarStranger` → vermillion #D55E00 under the preset |
| Party | Filled circle + double ring + `LEADER` word tag (§5.4) | Party shape wins over friend shape; leader tag is a word, never colour alone |
| Ping pin | Pin glyph + type word (§9) | Type word, never colour alone |
| Waypoint flag | Flag glyph + bearing line + `<N> m · <bearing>°` (§6) | White flag + dashed bearing line |
| Edge arrows | Triangle at the edge circle + `<N> m` (§5.5) | Label is the distance, not a name; waypoint/ping keep their glyph at the edge |

Altitude marks (§4.5): `^` / `v` at ±10 m PROPOSED (O353.3,
G-U79-2) — the mark rides the shape, never colour alone.

## The waypoint (spec §6)

- One slot, shared by U-75/U-79 (D-U79-S5). Four set paths:
  map tap (same-region only), full-map tap (current-region
  only — the iOS shell has no full-map canvas yet, so this path
  is specified and waits on it), chat SLURL link (any region —
  waits on the chat screen + teleport §4 resolver), promoted
  ping (waits on the U-75 ping surface).
- Clear / replace / arrival < 4 m (PROPOSED, O353.4, G-U79-3).
- Cross-region: region-name + bearing line, never a dot (§6.3).
  The bearing is a REGION bearing (from grid positions), the
  distance is the region-to-region distance — never more precise.
- Persistence: per-account file, pinned above (§6.6 proposal).
  CLAIM-DECIDES (O353.5, G-U79-4): if the claim decides
  session-only, flip `WaypointStore.isPersistenceEnabled` to
  false and the bridge keeps the waypoint in memory only. The
  waypoint is never persisted to a shared or grid-visible store.
- Sharing (§7): self-only unless shared by explicit action —
  share-to-party waits on the U-78 verb; send-as-ping waits on
  `lp_ping_send`. Nothing is broadcast on set.
- Beacon (§6.7): M3 — no 3D view, no beacon in M2.
- Spectator (§5.7, D-U79-9): the minimap centres on the
  spectated subject while spectating — the U-72 spec is silent
  on it, so this stays a spec note until U-72 lands on iOS
  (no spectator mode exists in this shell yet).

## What is NOT built (honest gaps)

- **M3 3D-view overlay** (D-U79-2): specified-not-built.
- **ROTATE + self arrow/wedge** (§4.3/§4.4, G-U79-12): no
  verified heading source; toggle shown disabled.
- **TELEPORT TO WAYPOINT + double-click teleport** (§6.5,
  G-U79-9): claim-gated on the direct-handle verb; never
  synthesised from `teleport(regionName, …)`.
- **Tile images** (§4.6, G-U79-8): vector fallback on every grid
  until the tile-host decision (O-U79-4) lands; `mapImageId`
  route out of M2 (needs the texture pipeline, U-27/U-29).
- **Party markers** (§5.4/§8): no U-78 party snapshot on iOS —
  the model supports the kind; the bridge feeds none. Gating
  rule pinned (§8: rightsHas 3 → located, else hidden;
  off-region members show no dot, ever).
- **Ping pins** (§9): no U-75 ping surface on iOS — the model
  supports the kind; the bridge feeds none. Transient 8 s,
  snapshot-never-track, promote-to-waypoint — all specified.
- **Muted-avatar dots** (§11, G-U79-7): no U-67 mute surface
  (U-67 still IN PROGRESS) — muted avatars render normally and
  the row says so. Blocked-member dots (G-U79-14) same.
- **Full-map tap path** (§6.2): no full-map canvas on iOS yet.
- **Chat-link path** (§6.2): no chat screen / SLURL resolver
  on iOS yet — `setWaypointFromChatLink` exists on the bridge
  for the trigger to call.
- **Minimap object blocks** (G-U79-11): no feed; out of v1.
- **Multi-region minimap** (G-U79-5): out of v1.
- **Off-region party dots** (G-U79-6, O353.7): the claim's.
- **C-ABI** (§12, G-U79-10): 0 names proposed this draft —
  PROPOSED-ONLY shape (0 events + 1 capabilities getter +
  3 actions, provisionally +4 → 177 / 243, NOT frozen).

## Corrections carried (spec §15, K-U79-1–6)

- K-U79-1: the design lead line is still wrong ("U-25 map data
  + U-14 radar surface" — U-25 is directory search, U-14 is
  group chat; the map data is core-net `MapBlocks` +
  `MapTiles`, the radar feed is `_nearby` / CoarseLocations).
  Landing owns the one-line fix; this doc is the record.
- K-U79-2: u78 :489 "still ABSENT, unsurveyed" is stale — U-79
  IS surveyed (session 353, Nov 30).
- K-U79-3: the map spec's "Never offers TELEPORT" is a
  claim-gated rule, not a permanent ban.
- K-U79-4: survey path citations are pre-move (`Messages.kt`
  is now `net/Messages.kt`; line numbers hold).
- K-U79-5: the helper is `avatarRootPosition`
  (`ViewerSession.kt:2654`), not "rootPosition" — and it is
  private, so the shell reads `_nearby` directly.
- K-U79-6: "two waypoint surfaces" is not a conflict — the
  U-75 WAYPOINT row IS the own-waypoint row.

## Test vectors (spec §14, T1–T16 — iOS face)

Survey vectors T1–T7 carried (42 checks — the harness
re-checks the ones with a UI face): T1 north-up mapping
(avatar (128,128), 200 px, span 256 → marker (192,64) at
(150,150)); T2 rotate-with-heading (M3 — recorded, toggle
disabled in M2); T3 zoom + edge clamp (span 64, marker 100 m
east → clamped at edge circle (200,100) "100 m"; 20 m east →
(162.5,100)); T4 bearing/distance ((128,128)→(200,200) =
101.82 m, 45° NE; due-west 270°); T5 CoarseLocation decode
(z ×4); T6 region handle (block (1000,1000) →
1099511628032000); T7 arrival + altitude (3.61 m → clear,
5 m → keep; +12 → `^`, −15 → `v`, +5 → dot).

Shell vectors, iOS face: T8 waypoint row (empty state text;
promoted-ping row; CLEAR returns to empty; TELEPORT disabled
with the honest line); T9 map-tap set (tap (200,200) → flag +
bearing line + `101.82 m · 45°`; full-map other-region tap
selects, never sets — no full-map canvas yet, so the second
half is specified); T10 chat-link set (waits on the chat
screen — the bridge function + cross-region row text are the
checked half); T11 arrival (3.61 m → clear, 5 m → keep);
T12 edge clamp (friend 100 m east → triangle + "100 m";
20 m east → filled circle); T13 party gating (rightsHas 3 →
dot; 1/2/0 → Elsewhere; off-region → no dot, ever — no party
feed yet, so the rule is checked against the model + bridge
mapping, not a live party); T14 muted dot (renders normally
in M2 + honest line — the dim/hide setting waits on the
claim); T15 text mode (MARKERS rows as numbers, no drawing);
T16 rotate disabled (toggle + honest line, minimap stays
north-up).

Harness: `hidden_files/test-vectors/cycle44-ios-minimap-vectors.py`
in the Apple goal (run: `python3 <file>`).

## Verification (this leg)

- Swift files brace/paren/bracket-balanced by a proper scanner
  (strings + comments handled) + reviewed; pbxproj
  structurally checked (all ids resolve; 3 new files in the
  Sources phase + the Linkpoint group).
- Vectors harness green (see the cycle record for the count).
- OpenSim leg: grid answering HTTP 404 on
  http://127.0.0.1:9000/ (listening, no login attempted — no
  live-socket MockGrid tests).
- No Xcode compile here — Apple proof pending. TODO items for
  the first Xcode build: the bridge's `.value_` reads
  (`session.region` / `session.nearby` / `session.friends`),
  `KotlinFloatArray.get(index:)` for `RegionInfo.position`,
  `Uuid.description` for the friend-id join, the `MinimapView`
  sheet presentation.
- Disk 52 GB free — BELOW the 55 GB floor; no downloads,
  source-only work.
- Base-seed untouched (read-only; U-67 in flight; Session 2
  flag still blocks base-seed ops). No WORK-QUEUE claim (none
  exists). No macOS code written (REPO RULE).
- Lock: Apple loop session 404 started 19:30 CST with no
  completion line at leg start — this leg staged its work in
  the goal's hidden files and landed only after the lock
  cleared (cycle-42 precedent). See the cycle record.
