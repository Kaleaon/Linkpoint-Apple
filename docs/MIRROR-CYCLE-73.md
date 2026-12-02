# Mirror cycle 73 — iOS leg (2026-12-02 ~12:20 CST, complete ~12:45 CST)

Target: the Studio landing on Kaleaon/Linkpoint-Android remote main
`cb2c91d2` (committed 2026-12-02T18:14:01Z = 12:14:01 CST; parent
`bc6b3526`, tree `89e769aaad237fadac117f197960764df5a87b5d`):
"feat: add media support and diagnostic telemetry — Media3 and
WebRTC dependencies for A/V handling; Manifest mic + media
playback service permissions; AutoBugReporter for crash/ANR
monitoring; compileSdk downgraded to 36 with an AAR metadata
waiver; Filament material compiler and input device tracking."
53 files added + 45 changed. All other remotes unchanged since
cycle 72 closed (base `f251ca87`, pc `b3d5f60a`, Apple `2dd4cf27`,
mac `2c2d19c7`, linux `ce455376`). U-67 NOT landed in base — not
claimed. The compileSdk 36 downgrade + AAR waiver is
Android-toolchain-only — NOT copied.

## What landed (code commit, remote `1b56f72e`, local `dba25bb`, tree `489d3892`, parent `2dd4cf27`)

Three seams, in iOS parameters; the avatar/animation/UI pile is
inventory only this cycle, not landed. No macOS code. The 17-piece
staged backlog untouched (the Apple loop lands those in order).

1. **U-32 ADAPTER** — `Linkpoint/WebRtcVoiceAdapter.swift` (new):
   the adapter-implementation contract mirror of
   `AndroidWebRtcVoiceEngine.kt` (blob `55dd9ece…`, verified by
   recomputation + raw.githubusercontent re-read). Pins:
   RTCConfiguration (Unified Plan, MAXBUNDLE, REQUIRE, GATHER_ONCE),
   ordered `"SLData"` channel (`negotiated = false`, before offer),
   offer constraints (audio yes / video no), mic track
   (`"ARDAMSa0"` / `"ARDAMS"`, APM keys, listen-only gate),
   `AVAudioSession` `.playAndRecord` / `.voiceChat` translation of
   `MODE_IN_COMMUNICATION`, creation order, observer mapping,
   idempotent-close ordering. No WebRTC type, no engine binary —
   the adapter classes are the next chunk once the SDK lands.
   Android SDK cross-check: `io.getstream:stream-webrtc-android`
   **1.3.10**. Cycle-70 default pins (BALANCED / REQUIRE /
   UNIFIED_PLAN) STAND, re-pin at the first engine build.
   DRIFT F73.1: the Studio landing REMOVED the 6-line Java-SDK
   bundle-policy KDoc note from `VoiceEngine.kt` (blob `93b54db8…`,
   verified by diff against `aee881cb` — only those 6 lines
   differ); the contract is unchanged and the note's substance
   lives in `docs/U32-VOICE-ENGINE-IOS.md` §3.
2. **DIAGNOSTICS** — `Linkpoint/AutoBugReporter.swift` (new): the
   surface mirror of `AutoBugReporter.kt` (blob `b25450bf…`) +
   `BugReportModels.kt` (blob `5223db02…`), built ON the existing
   schema-v1 `DiagnosticsReporter` — breadcrumbs (60-ring, mirrored
   into `logTail`), SHA-256 fingerprint dedup (in-memory only),
   pending-crash prompt, toggles + endpoint validation, markdown
   (sheet presents it). Divergences D73.1–D73.5 recorded in the
   file + `docs/BUG-REPORTING-IOS.md`: Android's report schema
   (severity/fingerprint/occurrenceCount/status/reviewed) differs
   from the staged base schema v1; its sanitizer is broader
   (mfa_hash, bearer, cookie, circuit_code, email, URL creds,
   IPv4) — the iOS redactor is NOT widened here; iOS has no
   previous-run exit-reason API (queue scan at launch instead);
   Swift Error has no stack trace; the 50-report store cap is
   recorded, not enforced. No second implementation invented.
3. **XR STEP-2 CONTRACT** — `docs/U33-XR-STEP2-CONTRACT-IOS.md`
   (new): `OpenXrSessionManager.kt` (blob `c3db268a…`) mirrored as
   a contract/spec doc — probe (no iOS equivalent of the package
   query), tracking lifecycle, head pose, yaw/pitch formulas,
   normalize 1e-6 vs iOS 1e-9 (D73.6, same rule). Session creation,
   swapchain, frame loop are TODO(bridge-step-2) contract points.
   No native code, no ARKit/RealityKit decision (UNDECIDED —
   Joe's call).

Secondary (queued cycle-72 verification): **T12/T12b —
NO FIX NEEDED.** iOS `XrCameraRig.rotateVector` already
normalises first (`n < 1e-9` → identity), so the scaled yaw
quaternion `(0, 0, 2s, 2s)` rotates +X to (0, 1, 0) exactly —
not the macOS/Windows `(-3, 4, 0)` bug. Pinned in the vectors
(T12 scaled-yaw rotation, T12b scaled-yaw `eyeView` goldens =
T2 goldens). `XrCameraRig.swift` untouched.

- `docs/U32-VOICE-ENGINE-IOS.md` — Cycle 73 section (adapter
  mirror, SDK 1.3.10, F73.1).
- `docs/BUG-REPORTING-IOS.md` — Cycle 73 section (AutoBugReporter
  surface, D73.1–D73.5).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — ids
  `...60135`–`...60138` (live max `...60138`, re-verified before
  claiming; cycle-69 `...6011F`/`...6012A` still reserved).

## Shas

- Code remote `1b56f72ee3534045083cb88fad31a1cf4286fb81` (local
  `dba25bbea86cb841330eaf25ca606b92be16fee6`, tree
  `489d3892e7df603bc2bd0f00127808892a28910e`, parent = remote head
  `2dd4cf277078fa8b38ca376c14f0b7a09440aceb` re-read fresh
  immediately before pushing; remote head tree
  `738b9ff96dd8e1eb2865263289ddb9758bed7717` == local parent tree;
  ref PATCHed after the expected 422).
- Record commit (this file): local parent is the code commit
  `1b56f72e…`; the pusher recreates the commit with a fresh
  timestamp, so its remote sha is only known after the push —
  it is recorded in the Apple STATE.md, not in this file.
- Remote Apple head after the code push: `1b56f72e…` (the record
  commit moves it again; see STATE.md).

## Verification

Vectors `hidden_files/cycle73-ios-mirror-vectors.py`: tree run
**303/0/0** before the code push; the `--landed` run follows the
record push and its count is recorded in the Apple STATE.md —
R1 (T12/T12b normalisation,
T13 fingerprint, T14 endpoint validation, T15 breadcrumb ring,
T16 dedup, T17 contract table), R2 (all five trunk blobs
re-fetched from committed remote `cb2c91d2` and SHA-verified,
fragments, F73.1 KDoc-note removal confirmed,
no-session-creation/no-swapchain in the Android XR file), R3
(both new Swift files balanced by the proper scanner,
imports Foundation / Foundation+CryptoKit, doc pins,
`Diagnostics.swift` redactor untouched, rig still normalises
first), R4 (pbxproj max `...60138`, 81 Swift files, bridge
5,669 lines untouched, git status exact), R5 OpenSim HTTP 404.
No Xcode compile — Apple proof pending.

## Lock

Session 459 COMPLETE ~11:40 CST; cycle-72 iOS leg COMPLETE
~12:20 CST — the lock did not apply; landed normally. The
working tree at cycle start was clean except the 6 pre-existing
untracked cycle-53 files.

## Disk

38 GB free (BELOW the 55 GB floor; source-only, no downloads;
already reported once — do not re-report). The `/tmp/c73`
scratch dir vanished mid-cycle (tmpfs cleanup) — all
verification data was already recorded; nothing was lost.

## Still open

- No Xcode compile, no live voice leg, no engine binary (the
  adapter classes are the next chunk once the iOS WebRTC SDK
  lands), ARKit/RealityKit question undecided (Joe's call).
- No Vercel deploy yet — reports stay queued on-device (the
  transport-honesty line stands).
- The 17 staged pieces land in order via the Apple loop
  (untouched here); cycle-59 iOS vectors re-pin owed (F432.7)
  + macOS T7 re-pin owed (F432.8) + cycle-54 V1 re-pin owed;
  F383.2 base half; U-67 IN PROGRESS; U-68 claim once U-67 lands.
- First Xcode build, Simulator/device login, renderer remainder
  (Filament world view replacing ConnectedView); O-SD-1/O-SD-2;
  O-MS-1/O-MS-2; Vercel ingest function deploy.

## Gate note for the 20-min loop

Remote Apple head is now `1b56f72e` (cycle-73 code commit; the
record commit follows and its remote sha is in STATE.md).
Remote base head `f251ca87` (U-67 still IN PROGRESS, NOT
landed); remote Android head `cb2c91d2` (the Studio landing
this cycle mirrors). Re-read remote heads before any push, per
the push-race rule. The working iOS tree is
`~/workspace/linkpoint-apple` (81 Swift files, pbxproj live max
`...60138`, next claim block from `...60139`).
