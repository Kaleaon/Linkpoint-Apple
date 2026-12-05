# Mirror cycle 146 — Shout ring 96 → 100 m (iOS)

Target: Firestorm source, not a pc commit. The cycle-141 leg
landed the minimap Shout ring at 96 m as-shipped from
linkpoint-pc `be19cf5b` slice 4 (`Minimap.kt:323-327`), with
Firestorm-source confirmation owed (D141.1). This cycle is
that confirmation + fix. No base work — the ring value is
shell-side UI (minimap draw); no WORK-QUEUE claim, base-seed
untouched (U-67 in flight).

## The source (verified this leg, not cited second-hand)

Fetched from FirestormViewer/phoenix-firestorm @ master head
`847bfc54c3b7d1fb7801a755e4ef5bb3b03744c3` via the GitHub API
(PAT route, `gh.py` contents API, decoded blobs saved to
`/tmp/c146-ios-fs-*.cpp`):

- `indra/newview/lfsimfeaturehandler.cpp:39-41` — constructor
  defaults: `mSayRange(20), mShoutRange(100),
  mWhisperRange(10)`.
- `indra/newview/lfsimfeaturehandler.cpp:105-107` — the
  SimFeatures extras override: `say-range` default 20,
  `shout-range` default 100, `whisper-range` default 10.
- `indra/newview/lfsimfeaturehandler.cpp:263-265` — the reset
  defaults: 20 / 100 / 10.
- `indra/newview/lfsimfeaturehandler.h:96-98` — the
  `sayRange()` / `shoutRange()` / `whisperRange()` accessors.
- `indra/newview/llnetmap.cpp:880-894` — the minimap draws
  each chat-range ring from
  `LFSimFeatureHandler::getInstance()->shoutRange()` (etc.);
  the old hardcoded `drawRing(100.0, ...)` is commented out
  at :891.

Note on the coordinator's pre-check: GitHub code search for
`CHAT_SHOUT_RANGE` / `SHOUT_RANGE` returned three files
(`llregioninfomodel.cpp`, `llfloatergodtools.cpp`,
`llfloaterregioninfo.cpp` @ the same ref `847bfc54`) whose
fetched blobs contain no match — the search index is stale
for this query. The constant lives in
`lfsimfeaturehandler.cpp`, not in those files; this leg found
it by fetching the minimap + chat-range files directly and
following the call chain (`llnetmap.cpp` → `shoutRange()` →
`LFSimFeatureHandler`).

Corroboration: the official viewer (secondlife/viewer @
develop) defines no chat-range constants in
`llviewerchat.cpp` / `llchatbar.cpp` — the range is enforced
server-side and the viewer reads it from SimFeatures, which
is exactly the Firestorm path above. The SL wiki's 100 m
agrees. The pc's 96 appears nowhere in either viewer tree.

Caveat, carried forward: the value is sim-advertised — a
region/grid may advertise a different `shout-range` via
SimFeatures (OpenSim does), and this shell's ring is a static
display of the default. Wiring a live SimFeatures feed is a
later chunk, not this one.

## What landed (code commit)

- `Linkpoint/Minimap.swift` — `minimapRangeRings`: Shout
  `96` → `100` (Whisper 10 / Chat 20 unchanged); the file
  header + the `MinimapRangeRing` doc comment now carry the
  Firestorm citation and the resolution (D141.1).
- `Linkpoint/MinimapView.swift` — the "range rings draw"
  comment: Shout 100 m, the 96-vs-100 question resolved.
- `docs/MINIMAP-RANGE-RINGS-IOS.md` — D141.1 rewritten as
  RESOLVED with the full file:line citation + the
  code-search-staleness note + the SimFeatures caveat; the
  "What landed" line and the "Still open" entry updated; a
  Cycle 146 (R55i) section added.
- `README.md` — Mirror status, cycle 146 entry; the cycle-141
  entry now says the ring was 96 as-shipped and is 100 after
  cycle 146.

No geometry, toggle, wedge, or paint change — the radius /
visible / bearing / wedge functions are untouched, and the
ring still hides at CLOSE/MEDIUM spans exactly as before
(100 m at span 64 is 468.75 px > 150 px; at span 256 it is
117.2 px ≤ 150 px, so it draws). No new Swift files, so no
pbxproj change and no new id claims (the O144-1 collision is
the Apple loop's work, not this cycle's).

## Vectors

- R55i targeted tree-mode: 12/0/0 (`run_r55_ios_tree`).
- R55i record-tree `--landed`: 11/0/0 (5 remote blobs + 6
  chain checks) — run by the leg against the follow-up tree
  created by the API before the ref PATCH (vectors.py
  run_r55_ios_landed, constants filled in vectors.py).
- R50i's Swift pin updated 96 → 100 in the same change (the
  cycle-141 `--landed` 11/0/0 stands as history against the
  old tree); the `c141_visible_rings` Python mirror now lists
  Shout 100.0. The pc-trunk pins (R50i.trunkRings, 96.0 in the
  `be19cf5b` blob) and the macOS cycle-141 pins are untouched
  — they pin the pc commit and the mac tree as they stand.

## Pushes (PAT + Git Database API)

- Code: local `d8a3064` (tree `d99a8d49`) → remote
  `cbe3b7f3abbe5ba11bdc6f360c4a886a2695e9d6` (parent exactly
  `6f76e909`, tree `d99a8d49`).
- Record: local `9326260` (tree `6fc125d4`) → remote
  `d6e92439fd53706c63607701ac6157dda6ceb0d4` (parent exactly
  code remote, tree `6fc125d4`).
- Follow-up: local TBD (tree TBD) → remote TBD (parent exactly
  record remote, tree TBD).
- Chain verified by gh.py compare: exactly 3 ahead / 0 behind
  `6f76e909`.

## Verification

- Firestorm blob fetches (lfsimfeaturehandler.cpp/.h,
  llnetmap.cpp, llviewerchat.cpp, llchatbar.cpp @ 847bfc54)
  + official-viewer llviewerchat.cpp / llchatbar.cpp @ develop
  (no range constants — SimFeatures path, as above).
- gh.py compare readbacks (code 1 ahead / 0 behind, chain 2
  ahead / 0 behind, final 3 ahead / 0 behind, all parents exact
  + trees matched).
- Targeted R55i tree-mode TBD/0/0 + record-tree `--landed`
  TBD/0/0.
- Swift balance scan on all touched files (inside R55iT).
- Local tree-hash equality (iOS TBD == remote follow-up tree;
  working tree clean except the 6 pre-existing untracked) +
  OpenSim HTTP 404 + df (62 GB).
- No Xcode compile — Apple proof pending.
- No live Shout-range leg: two avatars at 96–100 m is not
  feasible in this sandbox — recorded as not run, not faked.

## Still open

- Cycle 146 (coordinator's — iOS LANDED; Android/Windows/macOS/
  Linux legs pending; the other four shells fix their 96 the
  same way).
- Apple proof: first Xcode build (Shout ring at 100 m on the
  strip), Simulator/device run, live minimap leg.
- The wedge feed (D141.3 — wiring `cameraYawRadians` once a
  verified heading source exists, same claim item as ROTATE).
- The live SimFeatures feed for chat ranges (a region
  advertising a different `shout-range`) — a later chunk.
- (Standing list carried from cycle 145: LoginView catalogue
  wiring + the case-alignment decision (D143.2); SwiftPM unit
  tests (LinkpointCore) failing on the Appetize workflow since
  run 50 — investigate before the shell can be re-proven green
  at the current head; WinUI build failure diagnosis (Windows
  leg, run `47439887394` step 5); the renderer leg (wire
  `feedAdaptiveFpsSample` from the Metal world view's frame
  loop, ~2/sec, main thread per D142.9); O-136-1
  snapshot-under-pressure audit; F136-B1/F136-B2 base follow-ups;
  F120-B2 still open; O-SL-1 first Xcode build; O-SL-2 the .anim
  player; macOS cycle-88 record `c40ef47` still stranded locally,
  recovery conditional on Joe's go-ahead; XR step-2 / `6fbb043`
  still unlanded (loop's); catalogue divergence; F383.2 base half;
  U-67 IN PROGRESS; U-68 claim once U-67 lands; iOS U-51 +
  cycle-51–64 + cycle-67 + cycle-69 staged pieces landing in
  order (PhotoTools/Poser still untracked); first Xcode build,
  Simulator/device login, renderer remainder (Filament world view
  replacing ConnectedView; water draw on screen nowhere yet —
  O117.6: render the pass live once the view exists); O105.1–
  O105.6; O104.1–O104.5; O97.1/O97.2/O97.3/O97.4/O97.5/O97.6;
  O96.1/O96.2/O96.3/O96.4/O96.5/O96.6; O95.1–O95.6; O92.2/O92.3/
  O92.4; O87-4…O87-7; O90.1–O90.6; BF-89-1 + BF-87-1/2 + BF-85-1;
  O-SD-1/O-SD-2; O-MS-1/O-MS-2; bug-report transport — LIVE now
  (Worker deployed, automated puller, big-report hook; email
  fallback only); base-seed refresh (voice-gate `5569886f`)
  owed to the main session; shared-vectors.py ruling; BugReports
  production race (flushAsync prune timing) — diagnostics-owner
  follow-up.)
