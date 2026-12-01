# Mirror cycle 40 — iOS E-7 sun shadows (LAND CODE)

## Result

**LANDED** — E-7 sun-shadow piece pushed to Kaleaon/Linkpoint-Apple
main (remote head + tree verified after the push; see below).

## Lock (checked first)

Apple STATE.md sessions 395 (started 15:10 CST) + 396 (started
16:02 CST) have NO completion lines in STATE.md or
`~/memory/2026-12-01.md`. At this leg's start (16:48 CST) both
markers were past the 45-minute rule (395: 98 min, 396: 46 min);
the local tree was CLEAN (`git status --porcelain` empty, HEAD
`e5222d1`); session 396's entire observed footprint was
`hidden_files/` only (`hidden_files/session396/` base-source
snapshots + `test-vectors/session396-appetize-pin-vectors.py`,
last write ~16:12 CST, ~36 min of silence before this leg) with
ZERO repo-tree touches since 15:10 CST, and nothing anywhere in
the Apple goal or repo had been written in the last ~26 min. By
the standing rule (marker <45 min old + no completion = in
flight) neither session was in flight at leg start, and by the
cycle-36 session-390 precedent a hidden-files-only session does
not block a live-tree landing. The leg LANDED. The marginal call
(396 at 46 min, barely past the rule) is recorded here, not
hidden.

## Sync (before landing)

Local HEAD `e5222d1` was behind remote `38243967` (loop work:
Appetize pin, OmnifilterViews guard fixes, SessionBridge /
CmdLine / TeleportSession / AccountCreation / ScriptDialog
updates). Synced via the GitHub API (`/tmp/e7_sync.py`): 8 files
changed, every downloaded blob sha-verified; staged tree
`a6bb6183` == remote `38243967` tree.

RE-CHAIN (push gate, ~17:05 CST): the remote head had moved
`38243967` → `87cdc9e2` (5 loop commits, "First-compile fixes
round 4": `SessionBridge` core-construction + StateFlow reads,
`CameraView` formatting, lights fixes) between the sync and the
push. The gate STOPPED the push per the cycle-36 rule. The 5
changed files were re-fetched blob-sha-verified; the 4
non-overlapping files were taken verbatim, and
`SessionBridge.swift` was 3-way merged (`git merge-file`,
base = the sync-time blob, mine = E-7 version, other = new
remote blob) — clean, 0 conflicts: the merge took the loop's
37 replacement lines (new `ViewerSession(...)` construction +
`.value` StateFlow reads) and kept all 16 E-7 markers; the only
lines the merge dropped from the remote side were the 6 old
`shadowDetail` KDoc lines the E-7 edit replaces. Vectors
re-run after the merge: 155/155. The local commits were then
squashed into ONE commit on `e5222d1` (tree = `87cdc9e2` +
E-7), so the pushed history carries no revert-dance.

RE-CHAIN 2 (push gate, ~17:10 CST): the remote head had moved
AGAIN, `87cdc9e2` → `349b18e4` (1 loop commit, "First-compile
fixes round 5: StateFlow `value_` reads cast to their element
types", `SessionBridge.swift` only), between the squash and
the push. The gate STOPPED the push again. The new blob was
re-fetched sha-verified and 3-way merged the same way (base =
the `87cdc9e2` blob) — clean, 0 conflicts: the merge took the
loop's round-5 replacements and kept all 16 E-7 markers; the
only lines dropped from the remote side were again the 6 old
`shadowDetail` KDoc lines. Vectors re-run after the merge:
155/155. The merged file was amended into the single commit
(tree = `349b18e4` + E-7). Remote head re-read fresh before
pushing (gate, separate step).

## What landed

- `Linkpoint/SunShadow.swift` (new, 13.8 KB) — pure-Swift
  mirror of trunk `SunShadow.kt` (633acd27): split formula
  verbatim (Float), `blurHappySize`, gate, cap rule, options
  resolver, hysteresis.
- `Linkpoint/SessionBridge.swift` — `sunShadowOptions` /
  `sunShadowsActive` published state + applied memories +
  `syncSunShadow(...)` decision; `shadowDetail` KDoc flipped;
  all cleared in `clearLights()`.
- `Linkpoint/SpotShadow.swift` — all three "later gap" notes
  flipped; level-1 note is now "The sun casts the 4-split
  shadow map".
- `Linkpoint/SpotShadowView.swift` — sheet notes flipped; the
  SHADOW MAPS footer is now the live sun state (on/off + map
  size + fractions once the sync has run).
- `Linkpoint/FilamentLights.swift` — sun note flipped + SUN
  SHADOWS paragraph (decision, 1.81 traps, audit AS LANDED).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  `SunShadow.swift` (fresh ids `…00DB` / `…00DC`).
- `docs/SPOT-SHADOWS-IOS.md` — two stale bullets updated (the
  "Level 1 is a no-op" deviation + the "Sun shadows" remainder
  now point at the E-7 landing).
- `docs/E7-SUN-SHADOWS-IOS.md` (new parity spec) + this record
  + README status line.

## Verification

`hidden_files/test-vectors/cycle40-ios-e7-vectors.py` — **155/155
pass** (cycle-39 harness re-run against the landed Swift, T10
flipped to post-landing expectations; first run 155/155 — the
T10 expansion added ~50 post-landing checks over the cycle-39
104/105). Swift balance check: all 62 files balanced (T10
balance checks on the 5 touched files); pbxproj 124 `.swift in
Sources` occurrences, ids unique, 0 dangling, all files in
Sources. Wire guard: zero 430/431 tokens in Swift code
tree-wide (comments stripped). OpenSim leg: grid answering
HTTP 404. No Xcode compile here — Apple proof pending (O-E7-1).
No live leg — Joe-gated.

## Still open

- O-E7-1 first Xcode build; O-E7-2 Filament Metal application
  (renderer remainder); O-E7-3 on-device bias tuning; O-E7-4
  live sun-shadow leg (Joe-gated).
- Unchanged: U-67 IN PROGRESS in base; F383.2 stale-KDoc;
  O-SD-1/O-SD-2; O-GL-1 rebuilt `.filamat` set; Vercel ingest
  deploy.
- Disk: 52 GB free (below the 55 GB floor; source-only, no
  downloads).
