# Mirror cycle 44 — iOS leg — U-79 live minimap + waypoints

## Result

**LANDED** — U-79 live minimap + waypoint slot, iOS shell-side piece,
pushed to Kaleaon/Linkpoint-Apple main at remote `a0ea2f3f554eee05504e06fa4a3c28cf106b1f74`
(local `62c5509`, tree `6a4f88c43852fc267c89a88834f82c2ecdf64271` == remote tree, verified by
independent API readback; parent `2c77c94f`, remote head re-read
fresh before pushing, ref PATCHed, head re-read after).

**Lock:** Apple loop session 404 (started 19:30 CST) was IN FLIGHT
at leg start, and session 405 (started 19:53 CST, gate re-verify)
was IN FLIGHT when staging finished — this leg staged its work in
the goal's hidden files (`hidden_files/cycle44-staged/`) and landed
only after the lock cleared (cycle-42 precedent). No repo-tree
write was made while a loop session was in flight.

**U-74 re-push — NOT this leg (already landed):** the cycle-43 U-74
iOS piece was recovered by the cycle-43 coordinator itself and was
already on remote before this leg started: code `68e8487f` (local
`9867c07`, tree `c173a3bc` == remote tree) + record `2c77c94f`
(local `366f648`, tree `b9a435e9` == remote tree). The brief's
preliminary step (re-push local `6d41352` onto `e6a9964f`) was
cancelled by the coordinator's correction before this leg touched
anything. Remote head verified fresh this leg with `gh_head.py` +
`git fetch`: `2c77c94f`. Local HEAD `366f648` tree == remote head
tree, so no sync commit was needed.

## What landed (11 files)

- `Linkpoint/Minimap.swift` (new) — pure model + geometry: zoom
  spans 64/128/256 (default MEDIUM), marker kinds, north-up
  projection, edge clamping, bearings, direction words, the one
  waypoint slot, the snapshot.
- `Linkpoint/WaypointStore.swift` (new) — per-account waypoint
  file, pinned: Application Support
  `linkpoint/map/<grid>_<name>/waypoint.txt`, format
  `# linkpoint-waypoint v1` (shell-owned — no base format exists).
- `Linkpoint/MinimapView.swift` (new) — the SwiftUI strip +
  WAYPOINT row + status line + marker list: touch-first,
  safe-area aware, 1 s poll only while visible, ROTATE shown
  disabled, TELEPORT TO WAYPOINT shown disabled.
- `Linkpoint/SessionBridge.swift` (Minimap section) — snapshot
  publisher over `session.region` + `session.nearby` +
  `session.friends`; waypoint set/clear; arrival < 4 m; per-account
  load on login, clear on logout.
- `Linkpoint/TextModeView.swift` — MARKERS section (§10).
- `Linkpoint/LinkpointApp.swift` — Minimap sheet off ConnectedView.
- `Linkpoint/AccessibilitySettings.swift` — `.minimap` joins
  `m2CuesWithIOSHost` (first cue host on iOS).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — 3 new files
  (ids `...600E3`–`...600E8`).
- `docs/MINIMAP-IOS.md` (new) — parity spec: base-surface table,
  iOS parameters, marker table, waypoint rules, gaps, vectors.
- `docs/MIRROR-CYCLE-44.md` (this file) — cycle record.
- `README.md` — U-79 status line.

## Verification

- `hidden_files/test-vectors/cycle44-ios-minimap-vectors.py`
  **104/104** in `--landed` mode (staged run: 88/88 + 1 pending
  for the landed-only checks; the pending checks are L1–L6:
  bridge seam, text-mode section, app sheet, cue host, pbxproj,
  exact git-status set).
- Swift files brace/paren/bracket-balanced by a proper scanner
  (strings + comments handled); pbxproj structurally checked
  (all ids resolve; 3 new files in Sources + group).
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
- Base-seed untouched (read-only; U-67 in flight; Session 2 flag
  still blocks base-seed ops). No WORK-QUEUE claim (none exists).
  No macOS code written (REPO RULE).

## What stays pending (honest gaps)

- First Xcode build (module name, `.value_` reads, Uuid/FLoatArray
  spellings, XCFramework link, Simulator/device login).
- M3 3D-view corner overlay (D-U79-2) — specified-not-built.
- ROTATE + self arrow/wedge (G-U79-12) — no verified heading source.
- TELEPORT TO WAYPOINT (G-U79-9) — claim-gated direct-handle verb.
- Tile images (G-U79-8, O-U79-4) — vector fallback until the
  tile-host decision lands.
- Party markers (U-78 snapshot) + ping pins (U-75 surface) — model
  supports the kinds; no feed on iOS yet.
- Muted/blocked dots (G-U79-7/G-U79-14) — U-67 still IN PROGRESS.
- Full-map tap + chat-link set paths — no full-map canvas / chat
  screen on iOS yet (bridge functions are the landing points).
- Waypoint persistence decision (O353.5, G-U79-4) — the claim
  decides; the file + format are pinned for it.
- C-ABI (§12) — PROPOSED-ONLY shape, not frozen.
