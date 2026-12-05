# Mirror cycle 184 (iOS): Radar parity — slash commands, Teleport Back/Forward, Auto-Pilot + Follow, friends, Set Home / Landmark, tappable Map

**Target:** Android commit `c1c850b5`
(`c1c850b5bcc1471af72180ad7959924179673be6`, Kaleaon/Linkpoint-Android,
2026-12-05T21:53:03Z, parent exactly `591704cf`):
"feat(chat): add slash command support to composer". Verified from
the remote commit object + the full compare (`591704cf...c1c850b5`,
16 files, +2227/−111) via `gh.py` (STATUS 200), not from the brief
alone. Authoritative audit:
`~/workspace/goals/linkpoint-viewer-new-version-continual-development/hidden_files/s474-c1c850b5-audit.md`
(session 474). Shipped GREEN as v2.0.0.100 (CI #89 + Publish #100
success).

**What Android does:** slash commands in both composers, Teleport
Back/Forward history, Auto-Pilot walk-to + Follow-Avatar, friend
add/remove + rights, Set Home, Landmark creation, TeleportRequest
offers, tappable 5×5 Map, radar tap-to-TP / walk-to, the aurora
inverse-transpose normal fix, and a LocalGrid test resend workaround.

## iOS repo state at cycle start (verified, not assumed)

- Remote Apple head `e252520d` (full
  `e252520dc5a40824ff1019315d727b8bef2e8564`, tree `5e8f0c76`,
  parent exactly `16a0d99c`, message "Mirror cycle 183 (iOS): fill
  record push shas") — fresh `gh.py` read.
- Local HEAD `21af490` (tree `2052bc34`), parent `2acfe3f` (tree
  `5e8f0c76` == remote head tree): the local tree is one commit
  ahead of remote — the lx/ly warning cull from the Apple loop's
  session 674, committed locally 21:57:08Z but NOT yet pushed.
- **Apple STATE.md lock HELD: session 674 START ~15:52 CST, in
  progress, no completion line** (run-151 verdict watch + the
  lx/ly cull). Per the mirror brief, this leg therefore did the
  parity/spec/test-vector part that does not touch locked files
  (AuroraAtmosphere.swift, STATE.md) and did NOT commit or push.
  Landing is deferred — see "Pending landing" below. The shared
  Apple STATE.md was NOT edited by this leg (append race).
- Disk 58 GB free, above the 55 GB floor. No downloads this cycle.
- Base-seed untouched (U-67 in flight; Session 2 flag blocks
  base-seed ops) — read-only reference only. No WORK-QUEUE claim.
  No macOS code.

## Platform-equivalent statement (the honest translation)

The iOS shell has LoginView + SessionBridge + AnimeshPreferences +
SignerGate — NO chat/map/radar UI exists yet, so there is no radar
view to add buttons to and no session surface for the teleport /
follow / friend verbs. Copying Android's Compose screens or
inventing a fake UI would be fake parity. The mirror lands the
parts that are real on iOS: the portable core rules as testable
pure Swift units (the cycle-180/181 pattern), reusing the
existing `SlurlParser`, `MinimapGeometry.regionHandle`, and
`GeometryNormals.transformNormal` instead of duplicating them.
Full spec: `docs/RADAR-PARITY-IOS.md`.

## What landed this cycle (working tree, uncommitted — see lock note)

- `Linkpoint/RadarParity.swift` (new, 933 lines): `RadarChatRange`
  (whisper 0 / say 1 / shout 2); `SlashCommandParser` (all slash
  forms, incl. the fallthroughs); `TeleportHistoryState` (32-entry
  cap, 1 m dedupe, forward cleared on departure); `AutoPilotEngine`
  (100 ms tick, manual/teleport cancel, steering math);
  `RadarFriendRights` + `RadarFriendList` echo mapping;
  `RadarWireWriter` / `RadarWireReader` (little-endian field codec)
  + `RadarWire` builders/decoders pinned verbatim (TerminateFriendship
  Low 300, GrantUserRights Low 320, ChangeUserRights Low 321,
  CreateInventoryItem Low 305, SetStartLocationRequest Low 324,
  UpdateCreateInventoryItem Low 267 constant only — no decoder);
  `RadarTeleportRequest` (IM dialog 26, fresh session UUID,
  accept → lure / refuse → no packet); `RadarMapGeometry` (tile-tap
  Y-flipped 1..254, radar canvas round-trip, avatar hit-testing,
  teleport-to-avatar 1.5 m offset); `RadarHomeLandmark` (Set Home /
  Landmark parameter rules).
- `LinkpointTests/RadarParityTests.swift` (new, 588 lines, 30 tests):
  parser vectors mirrored from WorldChatBarTest; history / autopilot
  state-machine tests; byte-exact wire round-trips mirrored from
  SocialTest; map/radar geometry mirrored from
  MapRadarLogoAccessibilityTest; the aurora degenerate-normal guard.
- `docs/RADAR-PARITY-IOS.md` (new): parity spec, iOS parameters,
  the 5 audit follow-ups, the queued 7c1b7849 delta, remainder.
- `docs/MIRROR-CYCLE-184.md` (this file).

## Deliberately NOT ported

- The 7c1b7849 delta (PR #24 merge: `.let` UDP fix +
  `nrmLen` → `transformedLength`): QUEUED for cycle 185 once CI is
  green. Recorded as the rule in `docs/RADAR-PARITY-IOS.md`.
- c1c850b5's LocalGrid test resend workaround: NOT copied as a
  design (the `.let` fix is the real repair).
- No UI, no `RadarTeleportDialog` (Joe's named dialog component is
  a separate piece; a MEMORY.md note added Dec 5 from a side chat
  records it built against an Android snapshot, NOT pushed).
- The 5 audit §4 follow-ups are recorded in
  `docs/RADAR-PARITY-IOS.md`, NOT fixed silently.

## Verification actually run (this leg)

- Android target pinned from the remote commit object + the full
  compare via `gh.py` (16 files, +2227/−111).
- `vectors.py` `swift_balance` on both new Swift files: BALANCED
  (`([], 0)` each). No Swift toolchain exists on this VM — the
  balance scan is the strongest local check, as in cycle 183.
- No Xcode compile — Apple proof pending; the Appetize run is the
  Apple loop's read, not this leg's.
- No commit, no push this leg (lock held — see below).

## Pending landing (NOT this leg's to do while session 674 holds the lock)

1. **Wait for session 674 to complete and push `21af490`** (the
   lx/ly cull). Then re-read the remote Apple head fresh; the
   landing commit's parent must be that head, with its tree equal
   to the remote head tree (push gate).
2. **Add both new files to the Xcode project** (NOT edited this
   leg — `project.pbxproj` is tracked and another session is in
   flight). Next free IDs in the `A1B2C3D4E5F6xxxx` family after
   cycle 183's `...6029C`–`...6029F`: `RadarParity.swift` fileRef
   `A1B2C3D4E5F602A0` / build file `A1B2C3D4E5F602A1`;
   `RadarParityTests.swift` fileRef `A1B2C3D4E5F602A2` / build
   file `A1B2C3D4E5F602A3`. Insert after the SignerGate lines:
   2 file refs, 2 build files, 2 group entries (Linkpoint group /
   LinkpointTests group), 2 Sources entries. No `Package.swift`
   change needed — the SwiftPM target auto-discovers new files
   under `Linkpoint/`, and neither new file imports UIKit/SwiftUI/
   `linkpoint_base`, so both compile in `LinkpointCore`.
3. **Commit + push via `api_push_linkpoint_apple.py`** (NOT
   `api_push_generic.py`): read the remote head fresh immediately
   before pushing, verify the local parent tree == remote head
   tree, PATCH the ref for main, verify the remote tree == local
   tree after. Then fill the record shas in this file (local commit
   + remote sha, code + record-fill).
4. **Appetize run 152** (run 151 belongs to the cycle-183 head):
   step 7 should read 145/0, step 13 146/0 — run-150 baseline
   115/0 + 116/0, plus the 30 new RadarParityTests in both
   harnesses. Warning census 15 sites + any new RadarParity
   warnings. The Apple loop owns the verdict read.
5. Pre-existing untracked files untouched:
   `Linkpoint/PhotoTools.swift`, `Linkpoint/PhotoToolsView.swift`,
   `Linkpoint/Poser.swift`, `Linkpoint/PoserView.swift`,
   `docs/MIRROR-CYCLE-53.md`, `docs/PHOTO-STUDIO-IOS.md`
   (staged backlog pieces, not leg output).

## Push record

- Local commit: `e6a8774` (full `e6a87743be0aba2a9e48b34e14ff599a73c19ddc`, tree `43c076bc`, parent exactly `21af490`).
- Remote sha: `80736b4c` (full `80736b4c9ba601417b7d3b21924a1c8f6e4e61fb`, tree `43c076bc` == local tree, parent exactly `d76529e9`) — LANDED session 676.
- Record-fill commit: see Apple STATE.md session 676 (local + remote shas there).
- Remote head before work: `e252520d`, tree `5e8f0c76`.
- Local parent at cycle start: `2acfe3f`, tree `5e8f0c76` (==
  remote head tree); local HEAD `21af490`, tree `2052bc34`
  (session 674's unpushed cull — landed as `d76529e9` by session 675).
