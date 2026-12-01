# Retry-teleport race hardening — iOS shell-side mirror

Mirror cycle 15, 2026-12-01. Base/Android landing: Linkpoint-Android
remote main `37e6d3af` (Android sessions 236/237; local trunk `98bcf30`,
same tree). iOS landing: remote main `6643cb0b` (local `90e5a22`,
same tree `04ce6700`, parent remote head `c939319f` re-read into a
variable immediately before pushing AND remote tree verified ==
local parent tree `c8347378` before pushing; ref PATCHed, no 422;
remote main re-verified after, tree == local, parent correct).

## What the base/Android landing is

The s203 flake, fixed: `retryTeleport()` used to launch an async
attempt that threw at `requireConnected()` before doing any work and
failed the freshly-started INITIATING session before the caller could
observe it (once, under ~94% CPU contention). The fix is session-state
determinism only — it does not change what the grid sees, and the
async teleport path itself is unchanged.

- **Teleport-attempt epoch guard.** Every `TeleportSessionState` is
  stamped with the `attemptId` its attempt started under; a stale
  attempt's async failure can neither clobber a newer retry's session
  nor resurrect a session teardown already cleared.
- **`retryTeleport()` fails synchronously when disconnected.** No
  coroutine is launched on that path, so the post-call state is
  deterministic. It also keeps the `home` branch from throwing
  `teleportHome()`'s own `requireConnected()` out into the UI caller.
- **Attempt-id threading on the lookup-failure paths.** `teleport()`
  captures the attempt id from `startTeleportSession` and passes it to
  both lookup-failure `failTeleportSession` calls.

## Base/Android surface table (remote 37e6d3af, verified by raw fetch)

| Piece | Base/Android | Line |
|---|---|---|
| `teleportAttemptIds` (`AtomicLong(0)`) | `ViewerSession.kt` | 85 |
| `nextTeleportAttemptId()` | `ViewerSession.kt` | 86 |
| `startTeleportSession(destination:)` | `ViewerSession.kt` | 290–301 |
| `updateTeleportProgress(...)` (fresh state when nil gets a new id; copy keeps it) | `ViewerSession.kt` | 303–330 |
| `failTeleportSession(reason, attemptId = null)` — guarded when an id is given, legacy unguarded otherwise | `ViewerSession.kt` | 340–361 |
| `completeTeleportSession(regionName:)` — COMPLETED at 100%, session cleared after a 500 ms delay from the core scope | `ViewerSession.kt` | 363–375 |
| `cancelTeleportSession()` — nulls the session (+ core retry bookkeeping) | `ViewerSession.kt` | 377–382 |
| `retryTeleport()` — synchronous disconnected fail; connected path captures the new attempt id and passes it to the catch's `failTeleportSession` | `ViewerSession.kt` | 385–418 |
| `teleport(regionName, …)` — captures the attempt id, passes it to both lookup-failure calls | `ViewerSession.kt` | 1013–1035 |
| `teleportHome()` — `startTeleportSession("Home")` before the request | `ViewerSession.kt` | 1037–1041 |
| `TeleportSessionState.attemptId: Long = 0` | `Models.kt` | 118–136 (field 135) |
| `TeleportPhase` (INITIATING, CONTACTING, PREPARING, ARRIVING, COMPLETED, FAILED, CANCELLED; `wireName` = lowercase) | `Models.kt` | 105–115 |
| Tests: `TeleportSessionLifecycleTest` 5/5 | `TeleportSessionLifecycleTest.kt` | 22–173 |

## iOS surface table (this landing)

The iOS shell has no live teleport session yet (login + session bridge
only), so this is a pure-Swift epoch-guard model + store, wired into
the bridge only where a real seam exists. No teleport UI is invented.

| Piece | iOS | Line |
|---|---|---|
| `TeleportPhase` (raw values = wire names) | `Linkpoint/TeleportSession.swift` | 32 |
| `TeleportSessionState` (+ `attemptId: Int64 = 0`) | `Linkpoint/TeleportSession.swift` | 54–70 |
| `TeleportAttemptEpoch` (NSLock-guarded counter, first id 1) | `Linkpoint/TeleportSession.swift` | 79–90 |
| `TeleportSessionStore.session` (mirrors the core `_teleportSession` value) | `Linkpoint/TeleportSession.swift` | 96–101 |
| `startTeleportSession(destination:)` — INITIATING at 15%, fresh id | `Linkpoint/TeleportSession.swift` | 106–121 |
| `updateTeleportProgress(...)` — percent clamped 0...100, attempt kept | `Linkpoint/TeleportSession.swift` | 124–160 |
| `failTeleportSession(reason:attemptId:)` — guarded / legacy unguarded | `Linkpoint/TeleportSession.swift` | 167–198 |
| `completeTeleportSession(regionName:)` — COMPLETED at 100% (no fake 500 ms timer; see gaps) | `Linkpoint/TeleportSession.swift` | 201–218 |
| `cancelTeleportSession()` / `clearSession()` | `Linkpoint/TeleportSession.swift` | 220–229 |
| `retryTeleport(isConnected:launch:)` — synchronous disconnected fail; connected path starts a fresh session and hands `(destination, attempt)` to the caller's launcher | `Linkpoint/TeleportSession.swift` | 249–277 |
| Bridge: `@Published teleportSession` + store | `Linkpoint/SessionBridge.swift` | 440–445 |
| Bridge: `teleportToLandmark` stamps the mirror (destination = landmark name) before the core verb | `Linkpoint/SessionBridge.swift` | 1284–1287 |
| Bridge: `teleportHome` stamps the mirror (`"Home"`) before the core verb | `Linkpoint/SessionBridge.swift` | 1385 |
| Bridge: `retryTeleport()` — disconnected check from `state`, home re-invokes `teleportHome()`; named-region relaunch is the live-leg follow-up (see gaps) | `Linkpoint/SessionBridge.swift` | 1401–1412 |
| Bridge: `cancelTeleportSession()` clears the mirror | `Linkpoint/SessionBridge.swift` | 1416–1419 |
| Bridge: logout clears the mirror | `Linkpoint/SessionBridge.swift` | 725–726 |
| pbxproj: `TeleportSession.swift` file ref + build file + Sources entry | `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` | ids `...60080` / `...60081` (fresh, above all existing ids — no collision) |

## Test vectors

Verified numerically by a Python transliteration of the exact Swift
logic (`hidden_files/test-vectors/cycle15-ios-teleport-vectors.py`) —
**61/61 checks pass**. The Android tests they mirror are named in
parentheses; line numbers are the remote-37e6d3af test file.

- **T1** stale-attempt failure is a no-op once a newer attempt exists
  (`staleAttemptFailureDoesNotClobberNewerSession`, :129–158): start
  "First Target" (id 1), start "Second Target" (id 2), fail with id 1
  → still "Second Target" / INITIATING / error nil; fail with id 2 →
  FAILED with "current lookup failed".
- **T2** disconnected retry fails synchronously
  (`retryTeleportOnDisconnectedSessionFailsSynchronously`, :99–127):
  start "Retry Target", fail "Connection lost" → FAILED; retry
  disconnected → FAILED, error "Not connected to Second Life",
  destination kept; state unchanged after the call; no new attempt
  id consumed (epoch still 1 — no async work launched).
- **T3** guarded failure does not resurrect a cleared session
  (`guardedFailureDoesNotResurrectClearedSession`, :160–173): start,
  cancel → nil, guarded fail → still nil. Contrast: the unguarded
  legacy path still fabricates a FAILED state on nil (message
  handlers, timeouts).
- **T4** epoch monotonicity + progress keeps the attempt id: first id
  is 1; progress clamps 150 → 100 and −5 → 0, keeps the id, keeps the
  old status text on a blank update; progress on a nil session starts
  a fresh stamped state.
- **T5** lookup-failure threading (`teleport()`, ViewerSession.kt
  :1017–1032): attempt captured at start; a newer attempt starts
  while the lookup is in flight; the old attempt's failure is a
  no-op, the current attempt's failure lands.
- **T6** `completeTeleportSession`: COMPLETED, 100%, "Arrived at
  destination", attempt kept; complete on nil is a no-op.
- **T7** connected retry captures a new id and launches with it
  (destination + id handed to the launcher); retry with no session
  is a no-op and launches nothing.

## LOD rounding fold-in (cycle 14 → 15)

Cycle 14 found iOS's `.rounded()` in the LOD resolver is already
half-away-from-zero. **Confirmed (R1):** Swift `.rounded()` uses
`FloatingPointRoundingRule.toNearestOrAwayFromZero` by default —
2.5 → 3, 3.5 → 4, −2.5 → −3 — verified against the language rule
(`cycle15-ios-teleport-vectors.py` R1, 8 checks).

**CORRECTION to the cycle-14 record (R2):** the `MeshLod.swift`
comment claimed the Swift rule "agrees on every reachable value"
with Kotlin `round()`. That is false. Exact .5 ties ARE reachable:
dyadic quotients (and f32 rounding of the ×100 product) land on
k+0.5 — e.g. factor 0.5, radius 1.3, distance 10 gives pre-round
exactly 6.5. Over a 279,040-input grid (5 factors × 512 distances ×
109 radii, all in Float32 step-wise arithmetic mirroring the Swift
expression) there are **1,311 exact ties, 25 of which move the
detail by one step vs banker's rounding** — e.g. pre 6.5 → Swift 7
→ tan 0.07 → detail 2, banker's 6 → tan 0.06 → detail 1; pre 24.5
→ Swift 25 → tan 0.25 → detail 3, banker's 24 → tan 0.24 → detail
2. The counts are pinned as regression values in the vectors script
(R2b/R2c), with the two straddles as explicit checks (R2d/R2e).
Kotlin `round()` ties remain unpinned, so the Swift rule is the pin
and the divergence is accepted, not a bug. The `MeshLod.swift`
comment is corrected in this landing (`MeshLod.swift:102-111`).
The comment's own example still holds (R3): tan 0.0345 → 0.03,
detail 0.

## Honest gaps (recorded, not hidden)

- **No live teleport session observed.** The bridge does NOT read the
  core's `teleportSession` StateFlow yet. TODO(first-Xcode-build):
  `session.teleportSession.value` → a `teleportSessionValue(from:)`
  converter mirroring `refreshCameraState`, replacing the shell
  mirror read with the core value. Until then the mirror tracks the
  shell's own attempts only and never claims to know what the grid
  did; a core-side failure/completion does not move the mirror.
- **No named-region / landmark retry launch from Swift.** The
  bridge's `retryTeleport` re-invokes `teleportHome()` for "Home"
  only. A named-region retry needs a Swift-side call to the core's
  `teleport(regionName:)` — no such call is made until the KMP
  export is confirmed at first Xcode build. The freshly-started
  INITIATING session is left in place for the live leg to drive.
- **No lookup-failure call sites in the shell yet.** The store's
  guarded `failTeleportSession(reason:attemptId:)` and the T5
  threading exist and are vector-tested; the callers arrive with the
  region-lookup verb (live-leg follow-up).
- **No 500 ms auto-clear in the shell mirror.** The base clears the
  completed session after 500 ms from its own scope; the shell
  exposes `clearSession()` and clears at logout/cancel instead. No
  timer is faked.
- **No teleport UI.** No overlay, no progress display, no retry
  button — the view layer adds one when a live session exists.
- **`teleportToLandmark` has no Android counterpart to pin against.**
  It is a U-60 base verb the bridge already called; the shell stamp
  (destination = landmark name) mirrors the base's offer path
  (`ViewerSession.kt:992`, stamp with `fromName`). The base-side
  stamping behaviour of that verb is itself a first-Xcode-build
  observation pin.
- **Dates vs millis.** The shell mirror stores `startedAt` /
  `completedAt` as `Date`; the base stores epoch millis. The
  first-Xcode-build converter maps millis → `Date(timeIntervalSince
  1970: millis / 1000)`.

## Discrepancies found this cycle

1. **The capture note undercounts the new Android tests.** It says
   "5 tests (was 3): the two new tests pin the fix". The remote
   test file actually has 5 tests of which **three** are new, and one
   old test was **removed**: `retryTeleportRestartsTeleportSession`
   (which asserted the old behaviour — a disconnected retry restarts
   to INITIATING, i.e. the s203 flake shape) was replaced by
   `retryTeleportOnDisconnectedSessionFailsSynchronously`,
   `staleAttemptFailureDoesNotClobberNewerSession`, and
   `guardedFailureDoesNotResurrectClearedSession`. All three are
   mirrored here as T1–T3.
2. **The pbxproj reuses object ids across sections** (pre-existing,
   not introduced here): e.g. `A1B2C3D4E5F60011` is both the
   `LinkpointApp.swift` file reference and the `CameraView.swift
   in Sources` build file; `...60012` / `...60013` / `...60014` /
   `...60015` are similarly doubled. Real Xcode requires globally
   unique ids; the cycle checker only validates set membership
   (defined vs referenced), so it cannot see this. The new entries
   use fresh ids (`...60080` / `...60081`, above every existing id)
   and add no new collision. Rewriting the existing ids is out of
   scope for this cycle — flagged for a future pbxproj cleanup.
3. **LOD tie claim corrected** — see the fold-in section above.

## Verification (this cycle)

- All 22 Swift files brace/paren/bracket-balanced by the proper
  scanner (strings with interpolation + comments handled;
  `hidden_files/test-vectors/cycle15-ios-check.py`); pbxproj
  referentially validated — 54 ids, 0 dangling, all Swift files on
  disk have Sources entries (22 files, 44 Sources mentions — each
  file's build-file id appears in both its definition and the
  Sources phase).
- Vectors T1–T7 + R1–R3: 61/61 pass
  (`hidden_files/test-vectors/cycle15-ios-teleport-vectors.py`).
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 =
  grid listening); no live login leg — Joe-gated.
- Disk: 54 GB free at start and end (BELOW the 55 GB floor; no
  downloads by this cycle — source-only).

## NOT verified (needs real Apple tooling)

No Xcode compile here — `NSLock` + `Date` + `@Published` wiring,
`Uuid.parse` / `landmarks()` call shapes in the bridge edits, and
the `linkpoint_base` import are TODO(first-Xcode-build) pins;
XCFramework not built; no Simulator/device login run. Apple-side
status UNVERIFIED-ON-APPLE.

## Still open

First Xcode build (framework name + interop pins + XCFramework
link), Simulator/device login + live teleport leg, the core
`teleportSession` flow observation (`refreshTeleportSession`),
named-region retry launch from Swift, region-lookup verb + its
guarded failure call sites, teleport UI (overlay + retry button),
the 500 ms auto-clear observation, the pbxproj duplicate-id cleanup.
