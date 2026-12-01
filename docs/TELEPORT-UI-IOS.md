# Teleport progress UI — iOS shell

Mirror cycle 17, 2026-12-01. The shell UI layer on top of the
cycle-15 retry-teleport epoch-guard pieces (`TeleportSession.swift`
+ `TeleportSessionStore` + the `SessionBridge` teleport section).
iOS landing: remote main TBD (see the cycle-17 STATE.md entry).

## Corrections applied this cycle (Android spec, cycle 17)

Four corrections from the Android spec arrived mid-cycle; each is
applied below and reported in the handoff.

1. **Phases are the TRUNK enum — the brief's list was stale.**
   Verified by direct read of remote linkpoint-base main
   `b23b359b`: `Models.kt:105-113` is INITIATING, CONTACTING,
   PREPARING, ARRIVING, COMPLETED, FAILED, CANCELLED. There is NO
   LOOKING_UP phase (the map-name lookup runs inside `teleport()`
   while the phase is INITIATING), NO REQUESTED phase
   (`sendTeleportRequest` is instant; the nearest observable phase
   is CONTACTING), and NO IN_PROGRESS phase (PREPARING then
   ARRIVING). The cycle-15 `TeleportSession.swift` already mirrors
   the trunk enum exactly (verified unchanged this cycle — see the
   pins below), so **no enum correction was needed**; the view's
   display labels map the seven trunk cases one-to-one, and the
   vectors assert the three ghost phases are absent (V10).
2. **COMPLETED auto-clear is DECIDED, not open.** The trunk clears
   a completed session after a literal `delay(500)`
   (`ViewerSession.kt:794`, remote main `b23b359b`; unnamed
   literal). The 500 ms is NOT presented as undecided and is NOT
   changed. OPEN is only whether FAILED / CANCELLED should also
   auto-clear, and at what value (`TeleportAutoClear.
   failedCancelledMilliseconds` is `nil` — no value chosen).
   The shell mirror runs no timer: the core flow clears the
   session and `refreshTeleportSession` observes the nil.
3. **RETRY IS GATED TO FAILED.** Android found the retry affordance
   rendering always, including mid-flight — a real hardening gap.
   The iOS Retry button is enabled only while the phase is FAILED
   (`TeleportProgressLogic.canRetry`, V2 asserts all seven phases).
   A disconnected retry stays enabled while FAILED: the s236
   synchronous rule fails it deterministically with "Not connected
   to Second Life" and launches no async work.
4. **LANDMARK RETRY IS PENDING, never faked.** There is no
   session-level landmark teleport verb in the trunk, and the shell
   does not retain the landmark id a retry would need —
   `retryTeleport` re-launches "Home" only. Nuance recorded: the
   base remote main DOES carry `teleportToLandmark(landmarkId:)`
   (`ViewerSession.kt:2325`), so the bridge's existing landmark
   verb call is pinned at the Kotlin level; the RETRY launch for a
   landmark is the pending half, and no call is fabricated for it.

## What the base surface actually is (correction to the brief)

The brief said "the core teleportSession StateFlow does not exist
yet in base". That is WRONG for the landed surface, verified by
direct read of remote linkpoint-base main `b23b359b` (contents API,
2026-12-01):

- `teleportSession: StateFlow<TeleportSessionState?>` EXISTS
  (`ViewerSession.kt:135-136`), as does the state type
  (`Models.kt:386+`). What does NOT exist in the core is the s236
  epoch guard: no `attemptId` field anywhere in `Models.kt`,
  `failTeleportSession(reason)` takes no attempt id, and
  `retryTeleport()` (`ViewerSession.kt:806`) is still the old shape
  (no synchronous disconnected fail, no attempt capture). The
  base s236 port is the base loop's job, NOT landed — the shell
  mirror stays AHEAD of the core on the guard until it lands.
- `cancelTeleportSession()` exists (`ViewerSession.kt:799`).
- `delay(500)` completed auto-clear exists (`ViewerSession.kt:794`).
- `teleportToLandmark(landmarkId: Uuid)` exists
  (`ViewerSession.kt:2325`).
- The local base-seed tree (`b05cee6`, U-62 WIP) matches remote
  main on every teleport line: the U-62 diff touches 0 teleport
  lines in `Models.kt` and only a context line in
  `ViewerSession.kt`.

## iOS surface table (this landing)

| Piece | iOS | Line |
|---|---|---|
| `TeleportProgressView` (phase + destination + elapsed + retry / cancel / dismiss) | `Linkpoint/TeleportProgressView.swift` | 1–end |
| `TeleportAutoClear` — completed 500 ms DECIDED, failed/cancelled `nil` OPEN | `Linkpoint/TeleportProgressView.swift` | 40–58 |
| `TeleportPhase.displayName` / `.isTerminal` (7 trunk cases) | `Linkpoint/TeleportProgressView.swift` | 60–84 |
| `TeleportProgressLogic` (`canRetry` / `canCancel` / `canDismiss` / `destinationDisplay` / `elapsedText` / `attemptDebugText`) | `Linkpoint/TeleportProgressView.swift` | 86–134 |
| Sheet wiring (presents while `teleportSession != nil`; swipe-dismiss clears via the bridge) | `Linkpoint/LinkpointApp.swift` | ConnectedView sheet |
| Bridge: `refreshTeleportSession()` + `teleportSessionState(from:)` + `teleportPhaseValue(from:)` | `Linkpoint/SessionBridge.swift` | teleport section |
| Bridge: `cancelTeleportSession()` now also calls the core cancel | `Linkpoint/SessionBridge.swift` | teleport section |
| Bridge header note updated (UI exists; flow observed via refresh) | `Linkpoint/SessionBridge.swift` | ~167–180 |
| pbxproj: `TeleportProgressView.swift` file ref + build file + Sources entry | `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` | ids `...60087` / `...60088` (fresh, above the verified max `0x86`) |

## Cycle-15 piece verified unchanged first

Before building on it, the cycle-15 piece was re-read with
file:line pins — all stand exactly as `docs/TELEPORT-SESSION-
IOS.md` records:

- `TeleportPhase` `Linkpoint/TeleportSession.swift:32`,
  `TeleportSessionState` `:54`, `TeleportAttemptEpoch` `:79`,
  `TeleportSessionStore` `:96`, `startTeleportSession` `:106`,
  `updateTeleportProgress` `:124`, `failTeleportSession` `:167`,
  `completeTeleportSession` `:201`, `cancelTeleportSession` `:220`,
  `clearSession` `:226`, `retryTeleport` `:249`.
- Bridge: `@Published teleportSession` `:443`, store `:445`,
  logout clear `:725-726`, `teleportToLandmark` stamp `:1286`,
  `teleportHome` stamp `:1385`, `retryTeleport` `:1401-1412`
  (pre-existing; the cycle-17 cancel change is below it).
- `git status` before the push showed only the four intended
  entries (3 modified + 1 new Swift file); `TeleportSession.swift`
  is byte-identical to remote `0756caee`.

## The converter (`refreshTeleportSession`)

Wired (not stubbed): the export shape IS pinned against the landed
base surface (remote main `b23b359b` — flow `:135-136`, state
`Models.kt:386+`, phases `Models.kt:105-113`). It mirrors
`refreshCameraState()` in shape, with two deliberate differences:

- **attemptId is 0, never fabricated.** The core state carries no
  epoch until the base s236 port lands, so an observed core state
  maps to an unstamped mirror (`attemptId: 0`, the cycle-15 legacy
  value). The refresh REPLACES the mirror — the shell's stamped id
  downgrades to 0 — which is the safe direction: a guarded failure
  with any id then no-ops instead of clobbering.
- **No fabricating default on the phase.** `teleportPhaseValue`
  is an exhaustive switch over the seven trunk cases with NO
  default arm (contrast `cameraModeValue`'s `.thirdPerson`
  default): a future eighth core phase fails the build and must be
  decided by a human, never silently mapped to a wrong phase. A
  nil core value clears the mirror — that is how the trunk's 500 ms
  completed auto-clear reaches the shell — never a fabricated
  phase.

TODO(first-Xcode-build) pins on the converter (same class as the
camera/voice converters): the `teleportSession` `.value` read, the
`TeleportSessionState` / `TeleportPhase` Swift spellings (Kotlin
`Int` → `Int32`, `Long` millis → `Int64`, enum cases
lowerCamelCase), and the nullable `String?` / `Long?` mappings,
against the built framework's generated header. A live StateFlow
collector is the follow-up; the refresh runs when the sheet
appears.

## Behaviour rules (all vector-tested)

- **Retry:** enabled ONLY while FAILED (V2 — all seven phases
  asserted). Disconnected + FAILED stays enabled (s236 sync rule).
- **Cancel:** enabled only while non-terminal (V3). Calls the
  core's `cancelTeleportSession()` (nulls the core session, resets
  its retry bookkeeping) AND clears the shell mirror. It does NOT
  abort the grid-side teleport: no abort verb is pinned in the
  base, so an in-flight request runs to completion/failure on the
  grid and the session state then reflects it through the observed
  flow.
- **Dismiss:** shown only for terminal states (V4) — an explicit
  user clear of a finished teleport. FAILED / CANCELLED stay until
  dismissed (no auto-clear decided for them).
- **Destination:** region name once known, else the starting
  destination — a region name, a landmark name, or "Home" (V5).
  The region gets its own row when it differs from the
  destination (a landmark teleport arriving in its region).
- **Elapsed:** `m:ss`, minutes unbounded, never negative (V6),
  ticking once a second via `TimelineView`; the end is
  `completedAt` for a finished attempt, else now.
- **Attempt id:** debug display only (V7) — `#N` while stamped,
  "unstamped (core)" for a core-observed state (id 0).
- **VoiceOver:** labels on every row and button; phase, progress
  percent, status, error, elapsed, and attempt id are all
  labelled; the disconnected hint is labelled.

## Known presentation caveat

The teleport verbs live in the Text Mode sheet, and iOS shows one
modal at a time — started from inside that sheet, this progress
sheet may not surface until the Text Mode sheet is dismissed. The
live-leg / first-Xcode-build pass decides whether the progress
view moves inline into `TextModeView` or the verbs move out. The
view itself is a standalone `View` usable in either place.

## Test vectors

Verified numerically by a Python transliteration of the exact
Swift logic (`hidden_files/test-vectors/
cycle17-ios-teleport-ui-vectors.py`) — **77/77 checks pass**:
V1 phase labels + terminal membership, V2 retry gate (all 7
phases + nil), V3 cancel gate, V4 dismiss gate, V5 destination
display, V6 elapsed formatting, V7 attempt debug text, V8
auto-clear constants (completed 500 decided, failed/cancelled
OPEN), V9 converter mapping (millis → seconds, attemptId 0, nil
core → nil, all 7 phases convert), V10 trunk has no LOOKING_UP /
REQUESTED / IN_PROGRESS.

## Verification (this cycle)

- All 23 Swift files brace/paren/bracket-balanced by the proper
  scanner (strings with interpolation + comments handled;
  `hidden_files/test-vectors/cycle17-ios-check.py` — a copy of the
  cycle-15 scanner); pbxproj referentially validated — 61 ids by
  the check script's regex (it undercounts the 14 non-`isa`
  definitions, as cycle 16 recorded), 62 definitions / 62 unique
  by the authoritative cycle-16 scan (`cycle16-ios-pbxproj-scan.py`,
  0 duplicated, 0 dangling, 0 unreferenced, max suffix `0x88`);
  phase check (`cycle16-ios-pbxproj-phase.py`) — 23 Sources
  entries, names == the 23 Swift files on disk, ids == the 23
  build-file ids.
- Vectors V1–V10: 77/77 pass
  (`hidden_files/test-vectors/cycle17-ios-teleport-ui-vectors.py`).
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 =
  grid listening); no live login leg — Joe-gated.
- Disk: 54 GB free at start and end (BELOW the 55 GB floor; no
  downloads by this cycle — source-only).

## NOT verified (needs real Apple tooling)

No Xcode compile here — the `TimelineView` / sheet-binding /
`@Published` wiring, the `linkpoint_base.TeleportSessionState` /
`TeleportPhase` spellings, the `session.teleportSession.value`
read, and the `cancelTeleportSession` call shape are
TODO(first-Xcode-build) pins; XCFramework not built; no
Simulator/device login run or live teleport leg. Apple-side status
UNVERIFIED-ON-APPLE.

## Honest gaps (recorded, not hidden)

- **No live teleport leg.** The sheet renders the shell mirror;
  the core flow is observed only when the sheet appears (refresh),
  not continuously — the live collector is the follow-up.
- **Landmark retry pending** (correction 4 above) — no session-level
  landmark verb in the trunk; the shell retains no landmark id.
- **Named-region retry launch from Swift pending** — the core
  `teleport(regionName:)` verb exists in the base
  (`ViewerSession.kt:4678` local tree), but no Swift-side call is
  made until the KMP export is confirmed at first Xcode build.
  The base's own `retryTeleport()` already handles named-region
  retries via `lastTeleportRequest` / `teleport(dest)` — when the
  base s236 port lands, the shell retry can delegate to the core
  verb and the mirror becomes a pure observer.
- **Lookup-failure call sites:** the store's guarded fail exists
  and is vector-tested; the callers arrive with the region-lookup
  verb (live-leg follow-up). The guarded-failure rule stands:
  a stale-attempt lookup failure is a no-op, never a visible error
  for the current session.
- **FAILED / CANCELLED auto-clear:** OPEN (whether + value).
- **Nested-sheet presentation** (see caveat above).
- **No orbit / teleport-target controls** (U-66 territory).

## Still open

First Xcode build (framework name + interop pins + XCFramework
link), Simulator/device login + live teleport leg, the live
`teleportSession` collector, named-region + landmark retry launch,
region-lookup verb + its guarded failure call sites, FAILED /
CANCELLED auto-clear (OPEN), the nested-sheet presentation
decision, renderer remainder (Filament world view replacing
ConnectedView).
