# Mirror cycle 71 — U-33 XR seam: iOS leg

> LANDED by the cycle-71 iOS leg (2026-12-02 ~11:30 CST). The
> session-407 execution-risk flag is CLEARED (Joe's go-ahead Dec 2,
> 10:43 CST) — this leg LANDS, it does not stage. XR piece only:
> the remaining 17 staged pieces are unblocked but are the Apple
> loop's to land in order.

## Target

Phase 6 XR spike step 1 — the XR seam (design §9 + U-33).
Design §9 (session 274, Dec 2, 2026) is complete; the Android
trunk seam code is UNCOMMITTED at mirror time (local working tree
only) — this leg mirrors the DESIGN spec, not the uncommitted
trunk code; cycle 72 re-verifies against the landed trunk.

## What landed

- `Linkpoint/XrCameraRig.swift` — per-eye view/projection math
  mirroring design §9 (`eyeView`, IPD split, flat mode,
  `fovToProjection`, `symmetricProjection`, `project`).
- `Linkpoint/XrRuntimeProbe.swift` — `XrProbeResult`,
  `XrRuntimeProbe`, `NoRuntimeXrProbe` (honest Absent, nil
  xrResult — no native probe ran).
- `Linkpoint/XrSessionController.swift` — the session state
  machine (IDLE → PROBING → READY → SESSION_RUNNING →
  SESSION_STOPPED → IDLE; NO_RUNTIME terminal; ERROR latch).
- `docs/U33-XR-SEAM-IOS.md` — parity spec + landing notes.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — the three new
  files (ids `...6012F`–`...60134`; live max re-verified before
  claiming: `...6012E`).
- `docs/MIRROR-CYCLE-71.md` (this file).

## Verification

- `python3 hidden_files/cycle71-ios-xr-seam-vectors.py --landed` —
  see the script header for the counts.
- Remote tree verified FIRST (the flag-clearing guardrail):
  Apple remote head `feb1cb2f0c03b4333ed53f44c21afb8ac7a44f3b`
  (tree `792fbbfd965adb014c64c898a7ec079aa112c67d`), re-read fresh
  via the authenticated GitHub API route before writing anything;
  no U-33 surface existed on the remote (no `XrCameraRig`,
  no `XrRuntimeProbe`, no `XrSessionController`, no U-33 doc) —
  staged != unlanded, and this piece was genuinely unlanded.
- Trunk pins: design §9 is the authority; the uncommitted local
  trunk files (`XrCameraRig.kt`, `XrSession.kt` + both test files)
  cross-checked by blob SHA in the vectors (snapshot pins, NOT a
  landed remote — cycle 72 re-verifies against landed trunk).
- All three new Swift files brace/paren/bracket-balanced by the
  proper scanner (strings with interpolation + comments handled).
- OpenSim liveness probe: HTTP 404 on `http://127.0.0.1:9000/`
  (grid listening). No login attempted.
- Disk 48 GB — BELOW the 55 GB floor; no downloads, source-only.

## What landed (shas)

- Code commit: remote `d82426bbf6e8dcd9b29802861ef24151269285cb`
  (local `bb27b721dde4d2bfd325766acc6f38dc4601db03`;
  parent = remote head `feb1cb2f0c03b4333ed53f44c21afb8ac7a44f3b`,
  re-read fresh immediately before pushing; remote head tree
  `792fbbfd965adb014c64c898a7ec079aa112c67d` == local parent tree).
  Post-push independent `gh_commit.py` readback: parent
  `feb1cb2f`, tree `066bf5e13ce8feebbeb409f46a34f8ba78c778b8`
  == local tree, exactly the 5 files.
- Record commit: this file's own commit (cycle-71 iOS leg;
  Apple STATE.md entry + tracking entry on goal_a00b6e7ea298).

## iOS parameters honoured

Touch input (nothing rendered); single-window phone/tablet form
factor; safe areas/notch — nothing rendered; strict app lifecycle
— the controller owns no native handle and starts nothing; iOS
entitlements/sandbox — no new entitlement (no XR binary yet).
No ARKit/RealityKit — the iOS XR runtime question is NOT decided
and this leg does not decide it. No macOS code — iOS only.

## Pending — Apple proof

No Xcode compile here: the framework module name, the name
collision pin if the seam ever lands in base commonMain, the
native bridge (step 2, device-gated), the trunk re-verification
(cycle 72) once the trunk seam lands on Android remote main.
No Simulator/device run.
