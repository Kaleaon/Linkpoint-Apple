# Radar parity — iOS

**Target:** Android commit `c1c850b5`
(`c1c850b5bcc1471af72180ad7959924179673be6`, Kaleaon/Linkpoint-Android,
2026-12-05T21:53:03Z, parent exactly `591704cf`, tree verified from
the remote compare via `gh.py`: 16 files, +2227/−111):
"feat(chat): add slash command support to composer". Shipped GREEN
as v2.0.0.100 (CI #89 + Publish #100 success). Authoritative audit:
`~/workspace/goals/linkpoint-viewer-new-version-continual-development/hidden_files/s474-c1c850b5-audit.md`.

**What Android does:** slash commands in both composers, Teleport
Back/Forward history, Auto-Pilot walk-to + Follow-Avatar, friend
add/remove + rights, Set Home, Landmark creation, TeleportRequest
offers, tappable 5×5 Map, radar tap-to-TP / walk-to, the aurora
inverse-transpose normal fix, and a LocalGrid test resend workaround
for a server `.also` bug.

## iOS state at cycle start

The iOS shell has LoginView + SessionBridge + AnimeshPreferences +
SignerGate — NO chat/map/radar UI exists yet (the `ChatComposer`
bar exists as a classifier + view, but it routes through the core's
`sendChatLine`; there is no radar view, no map screen, no session
surface for teleport/follow/friend verbs). So this leg lands the
portable core rules as testable pure Swift units
(`Linkpoint/RadarParity.swift`, `LinkpointTests/RadarParityTests.swift`,
30 tests), NOT a fake UI — the cycle-180/181 pattern. The live
wiring is the remainder below.

Reused, not duplicated: `SlurlParser.parseUrl` (SLurl/hop:// forms),
`MinimapGeometry.regionHandle` (the LL region-handle formula), and
`GeometryNormals.transformNormal` (the inverse-transpose rule,
cycle 178).

## Parity spec (what landed, in iOS parameters)

1. **Slash parser** — `SlashCommandParser.parse(_:range:)` mirrors
   Android `parseViewerSlashCommand` + `parseLocalChatCommand` +
   `parseTeleportCommandArg` exactly, including the fallthroughs:
   `/tp` (local coords, `Region/x/y/z`, `Region x y [z]`, SLurl /
   hop://, bare region at 128/128/25), `/home` / `/gth`, `/sethome`,
   `/landmark` / `/lm`, `/follow`, `/lookat`, `/stop`, `/shout`,
   `/whisper`, `/say`, `/me`, `/<channel>`; plain text → SendChat
   with the composer's range. Chat types are the `ChatFromViewer`
   byte: whisper 0, say 1, shout 2. A known word with unexpected
   args (`/home extra`) falls through to verbatim chat, and an
   unknown `/word` is chat — Android's actual behaviour, pinned by
   test. `nil` means "nothing happened" (blank line, missing
   argument); the composer keeps the text. The `/lua` macro prefix
   still wins first — that precedence lives in `ChatComposer` and
   is untouched by this parser.
2. **Teleport history** — `TeleportHistoryState`: 32-entry cap,
   1 m dedupe (same handle, within 1 m on every axis), forward
   cleared on every new departure, Back/Forward pop/push
   symmetrically with `recordHistory=false` (the step functions do
   not record departures).
3. **Auto-Pilot + Follow** — `AutoPilotEngine`: 100 ms tick, manual
   non-zero movement cancels, teleport cancels. Walk-to clamps to
   the region (z defaults to the avatar's altitude, stop distance
   0.8...10 m); follow resolves the target from scene, else coarse,
   and returns false when neither has it. Steering: yaw =
   atan2(dy, dx) when the horizontal distance exceeds 0.05 m else
   the body yaw; fly when |dz| > 4 m, climb/descend when |dz| > 2 m;
   forward while beyond the stop distance; fast beyond 8 m; arrive
   when within the stop distance and |dz| <= 3.5 m. Within follow
   distance the avatar faces the target and pauses.
4. **Friend ops + Set Home / Landmark** — wire codecs pinned
   VERBATIM (Lumiya-heritage pins from the s474 audit; the
   byte-exact tests are the proof):
   - `TerminateFriendship` Low 300 (`0xFFFF012C`): AgentData +
     ExFriendID; decoder skips SessionID only when 32+ bytes remain.
   - `GrantUserRights` Low 320 (`0xFFFF0140`): AgentData + u8(1) +
     friendId + s32(mask); mask clamped to 1|2|4 by the caller.
   - `ChangeUserRights` Low 321 (`0xFFFF0141`): AgentID + u8 count +
     (uuid, s32) pairs; the echo mapping updates `rightsGiven` when
     the message agent is us, `rightsHas` when it is the friend.
   - `CreateInventoryItem` Low 305 (`0xFFFF0131`): CallbackID /
     FolderID / TransactionID / NextOwnerMask / Type / InvType /
     WearableType / Name / Description; landmark uses assetType 3,
     invType 3, nextOwnerMask `0x0008E000`.
   - `SetStartLocationRequest` Low 324 (`0xFFFF0144`): SimName /
     LocationID (default 1 = Home) / LocationPos / LocationLookAt.
   - TeleportRequest IM dialog 26 (0x1a), fresh session UUID per
     request; accept sends a lure, refusal sends no packet.
   - Field codec: little-endian (`RadarWireWriter` / `RadarWireReader`,
     mirroring Android `WireWriter` / `WireReader`): u32/s32/f32
     little-endian, UUIDs as 16 raw bytes most significant first,
     `str1` = u8 length (including the NUL) + UTF-8 bytes + NUL.
   - Set Home parameters: defaults 128/128/30, lookAt from body
     yaw (cos, sin, 0); nil when there is no region or the name is
     blank. Landmark name: custom name, else "Parcel, Region
     (x, y, z)", else "Region (x, y, z)"; description
     "Region (x, y, z)".
5. **Map / radar coord mapping** — `RadarMapGeometry`: tile tap Y
   flipped (north at top), coords clamped 1..254; region handle via
   `MinimapGeometry.regionHandle` (`(gridX*256 shl 32) |
   (gridY*256)`); radar canvas round-trip (region ↔ canvas, north
   up); avatar hit-testing within a pixel radius (ties go to the
   later avatar, Android's `dist <= bestDist`); teleport-to-avatar
   with the 1.5 m personal-space offset toward the viewer, clamped
   1..255 (z 1..4095), scene precision preferred over coarse.
6. **Aurora bit** — c1c850b5 restored `transformNormal` in all 4
   lit/rigged GLSL shaders with the guard `nrmLen > 1e-5 ?
   rawNrm / nrmLen : vec3(0, 0, 1)`. iOS already has this rule on
   the CPU side: `GeometryNormals.transformNormal` (cycle 178,
   PR #21) is the inverse-transpose with the determinant-sign term
   and a zero-length fallback to +Z (threshold 1e-12). This leg
   adds one test pinning the guard equivalence (a degenerate matrix
   falls back to +Z) and records the Metal rule: when the Metal
   world view lands, its vertex shader MUST use the inverse
   transpose (`transformNormal`), never `float3x3(model) * normal`.
   No GLES shader is copied. The 7c1b7849 rename of the GLSL local
   `nrmLen` → `transformedLength` is QUEUED for cycle 185 — NOT
   ported here, and nothing is renamed here.

## Deliberately NOT ported

- **The 7c1b7849 delta** (PR #24 merge: `.let` UDP fix in
  LocalGridServer + `nrmLen` → `transformedLength`): queued for
  cycle 185 once CI is green. Recorded as the rule only: the real
  UDP fix is `.let { existing -> …; active }` — resolve the peer by
  the stored agent id instead of `.also` on a placeholder — and the
  GLSL local is named `transformedLength` there.
- **c1c850b5's LocalGrid test resend workaround** (resend
  UseCircuitCode every 400 ms until acked): NOT copied as a design.
  The server still acks the first UseCircuitCode to the placeholder
  address; the `.let` fix above is the real repair.
- **No UI**: no radar view, no map screen, no composer hook, no
  `RadarTeleportDialog` (Joe's named dialog component is a separate
  piece — see the MEMORY.md note added Dec 5 from the side chat;
  it was built against an Android snapshot and is NOT pushed).
  The parser, history, autopilot, codecs, and geometry here are the
  units that UI will call.

## Known follow-ups (audit §4 — recorded, NOT fixed)

1. **Landmark synthetic item never reconciled**: `createLandmarkHere`
   inserts a local item with id = transaction UUID; nothing handles
   the sim's `UpdateCreateInventoryItem` reply (Low 267 constant
   exists as `RadarWire.updateCreateInventoryItemId`, NO decoder),
   so the phantom id stands until an inventory refresh and actions
   on it would target a nonexistent item id. Fix: add the decoder
   + replace txId with the real item id.
2. **teleportToAvatar coarse tz = max(coarseZ, myZ)**: a user flying
   above the target teleports to their own altitude above the
   target, then falls. `computeDistanceToAvatar` uses raw coarse z
   (inconsistent). Should be the target's z (or terrain height),
   not max(target, mine). Pinned in
   `RadarMapGeometry.teleportToAvatarDestination` via the explicit
   `targetIsCoarse` flag so the rule is visible at the call site.
3. **teleportBack/Forward mutate history before the attempt**: a
   failed attempt still consumes the step. Move the mutation after
   success (or restore on failure).
4. **Auto-Pilot has no stall/timeout**: an unreachable target is
   walked toward forever. Add a stall detector or a timeout.
5. **`/follow` / `/lookat` with no name match silently do nothing**
   (input cleared). Surface a "Resident not nearby" notice like
   `startFollowAvatar` does.

## Remainder (next chunks, not this leg)

- **Live wiring**: a radar/map SwiftUI view (touch-first, safe-area
  aware) calling `RadarMapGeometry` + the session's teleport verbs;
  a composer hook routing parsed `SlashCommandAction`s to the
  session (the `/lua` precedence in `ChatComposer` stays first);
  the session sends themselves — `SessionBridge` exposes
  `sendInstantMessage` but no dialog-26 / friend / SetHome /
  landmark verbs yet, and the base framework owns the wire. The
  `RadarWire` builders are the contract that surface must match.
- **Metal renderer**: apply the inverse-transpose normal transform
  in the Metal vertex shader when the world view lands (see §6).
- **Follow-ups 1–5** above, in that order (1 first: it is the only
  one that can target a nonexistent item id).
- **Cycle 185**: the 7c1b7849 delta (`.let` UDP semantics +
  `transformedLength` naming) once CI is green.

## Verification

- Android target pinned from the remote commit object + the full
  compare (`591704cf...c1c850b5`, 16 files, +2227/−111) via `gh.py`.
- `vectors.py` `swift_balance` on both new files: BALANCED (see
  `docs/MIRROR-CYCLE-184.md`).
- No Xcode compile on this VM — Apple proof pending; the Appetize
  run is the Apple loop's read. Expected counts at landing: step 7
  145/0, step 13 146/0 (run-150 baseline 115/0 + 116/0, plus the 30
  new RadarParityTests in both harnesses).
