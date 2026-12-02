# U-33 XR seam — iOS leg

> LANDED by mirror cycle 71 (2026-12-02 ~11:30 CST). The iOS
> shell-side U-33 piece: the pure-Swift XR seam — per-eye camera
> math, the session state machine, and the runtime probe. The
> session-407 execution-risk flag is CLEARED (Joe's go-ahead Dec 2,
> 10:43 CST) — this leg LANDS, it does not stage. XR piece only:
> the 17-piece staged backlog is the Apple loop's to land in order.

## Target

U-33 Phase 6 XR spike step 1 — the XR seam (design §9,
session 274, Dec 2, 2026). Design §9 is the authority. The
Android trunk seam code is UNCOMMITTED at mirror time (local
working tree only: `core/.../xr/XrCameraRig.kt`,
`core/.../xr/XrSession.kt` + the two test files; blob SHAs
pinned in the cycle-71 vectors) — this leg mirrors the DESIGN
spec, not the uncommitted trunk code; cycle 72 re-verifies
against the landed trunk.

## What landed

- `Linkpoint/XrCameraRig.swift` — the pure-Swift mirror of
  `XrCameraRig.kt`: head pose → per-eye `lookAt` triples
  (`eyeView`, IPD split, flat mode), runtime FOV → asymmetric
  projection (`fovToProjection`), symmetric fallback
  (`symmetricProjection`, the flat world's 60° shape), and the
  `project` NDC helper. No ARKit, no RealityKit, no native code.
- `Linkpoint/XrRuntimeProbe.swift` — the probe surface:
  `XrProbeResult` (`present` / `absent` / `loaderMissing`),
  the `XrRuntimeProbe` protocol, and `NoRuntimeXrProbe`, the
  honest degrade (`Absent("No XR runtime found on this device",
  null)` — no native probe ran here, so no `XrResult` code is
  invented).
- `Linkpoint/XrSessionController.swift` — the session state
  machine: `IDLE → PROBING → READY → SESSION_RUNNING →
  SESSION_STOPPED → IDLE`, `NO_RUNTIME` as the probe-failure
  terminal from `PROBING`, `ERROR` reachable from any state on a
  failed transition (a throwing probe latches `ERROR` with
  `lastError`, never propagates). Only the legal edges exist.
- `docs/U33-XR-SEAM-IOS.md` — this file.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — the three new
  files (ids `...6012F`–`...60134`; live max re-verified before
  claiming: `...6012E`).
- `docs/MIRROR-CYCLE-71.md` — the cycle record.

## Cycle 72 — trunk re-verification (2026-12-02 ~12:00 CST)

The trunk seam is now COMMITTED: Linkpoint-Android local commit
`94a86e529dc31749abb5180f3c4c5f50e578bb1e` (session 274, "Phase 6
XR: spike step 1", 4 files — the two sources + the two test
files; NOT yet on Android remote main, whose head is still
`aee881cb` — the push is Android session 274's, not this leg's).
Re-verified against that commit, read-only in
`~/workspace/linkpoint-android`:

- **No drift in the trunk files.** All four blob SHAs at
  `94a86e5` are byte-identical to the cycle-71 snapshot pins
  (`XrCameraRig.kt 26a37a0a…`, `XrSession.kt b8010b1c…`,
  `XrCameraRigTest.kt 14adbdad…`, `XrSessionTest.kt 68b590a4…`) —
  session 274 committed exactly what cycle 71 verified. Rig math,
  projection, state machine, and probe shapes in the three Swift
  files still match the trunk line for line (the cycle-71 vectors
  re-run, plus the new R1 pitch/roll checks below).
- **Drift item 1 — flatEyeViews (NOT fixed in trunk, no change
  needed here).** The trunk STILL returns `view to view`
  (`XrCameraRig.kt:139-140`): one shared `EyeView` instance, and
  its `DoubleArray` fields are public and mutable, so a caller
  mutating `left.eye` would mutate `right.eye` too. CONFIRMED
  NO ALIASING on iOS: `EyeView` is a Swift `struct` (a value
  type) and its `[Double]` arrays are value types with
  copy-on-write, so `flatEyeViews` returning `(view, view)`
  hands back two independent values — mutating one eye's arrays
  cannot touch the other's. The behaviour is deliberately NOT
  changed to match a Kotlin aliasing hazard.
- **Drift item 2 — ERROR-latch reading PINNED.** Trunk KDoc
  (`XrSession.kt:59-60`) now pins it: a throwing probe latches
  `ERROR` with `lastError`; anything else throws
  `IllegalStateException`. The iOS controller matches exactly:
  the probe protocol is `throws`, so a throwing native probe
  latches `ERROR` with `lastError` and never propagates, while an
  illegal transition traps on a failed precondition (the Swift
  house form of Kotlin's `check`). No behaviour change.
- **Drift item 3 — NO 90° pitch test in the trunk suite.**
  Confirmed: `XrCameraRigTest.kt` at `94a86e5` has 9 tests
  (identity, 90° yaw, zero IPD, non-unit/zero quaternion,
  rotateVector, flat, symmetric, asymmetric, invalid inputs) —
  no pitch, no roll. The 90° pitch + 90° roll vectors from the
  cycle-71 parity spec are now R1 checks T10/T11 in
  `hidden_files/cycle71-ios-xr-seam-vectors.py` (pitch: left eye
  (10, 19.968, 1.7), target (10, 19.968, 0.7), up (1, 0, 0);
  roll: left eye (10, 20, 1.668), target (11, 20, 1.668),
  up (0, −1, 0); head (10, 20, 1.7), IPD 0.064). No new Swift
  files, so no pbxproj change; live max stays `...60134`.

## Pinned semantics (design §9)

- Head pose = position (`[Double]` 3, SL world metres, z-up) +
  orientation quaternion (`[Double]` `[x, y, z, w]`, same
  convention as `Environment.directionFrom`, rotates +X).
  Identity looks along +X, up +Z (trunk orbit camera: yaw 0 = +X,
  `lookAt` up `(0, 0, 1)`).
- Per eye: forward = q·(1,0,0), up = q·(0,0,1), right = q·(0,1,0);
  eye position = head ± (IPD/2)·right (left −, right +); eye
  target = eye + forward — the exact triple Filament's
  `Camera.lookAt(eye, target, up)` takes.
- Default IPD 0.064 m is the trunk fallback ONLY — the live path
  uses per-eye poses from `xrLocateViews` verbatim (the runtime
  already applies the wearer's IPD); the IPD split exists for the
  flat fallback and for procedural poses.
- Flat mode (no session): both eyes take the orbit camera's
  eye/target/up, so XR is a second presentation of the one world,
  never a second world pipeline.
- `fovToProjection`: from the runtime's per-eye `XrFovf`
  (angleLeft/Right/Up/Down, radians) + near/far → asymmetric-frustum
  4×4 (row-major `[Double]` 16, OpenGL clip: near → NDC z −1,
  far → +1). The symmetric helper from vertical FOV + aspect
  matches the flat world's 60° vertical; the rig never re-derives
  the flat projection.
- Loader Khronos 1.1.65, graphics binding Vulkan
  (`XrGraphicsBindingVulkanKHR`), reference space `LOCAL` — trunk
  facts pinned in §9, not re-decided here. The native bridge
  (session + swapchain creation, swapchain images as Filament
  external render targets, controller profiles, in-headset UI) is
  still to build and still device-gated — this step claims none
  of it. U-33 advances by the seam only.

## Translation notes (Kotlin → Swift, deliberate)

- `DoubleArray` → `[Double]`; Kotlin `object` → a caseless enum
  namespace; `data class` → `Equatable` struct.
- Kotlin `require` / `check` → Swift `precondition`: the house
  form for a programmer-error contract in this repo
  (EnvironmentLight, PunctualLight, WaterGlint). A violated
  precondition traps where Kotlin's `require`/`check` throws —
  the contract is identical, the failure mode is the Swift one.
- Kotlin `fun interface XrRuntimeProbe` → a Swift protocol with a
  `throws` probe method, so a throwing native probe can conform
  and the controller can latch it as `ERROR`; the non-throwing
  `NoRuntimeXrProbe` satisfies it as written.
- Kotlin `sealed interface XrProbeResult` with data classes →
  a Swift enum with associated values; `xrResult: Int?` stays
  nullable, nil means no native probe ran.
- NAME COLLISION PIN (all three files carry it): if the seam ever
  lands in linkpoint-base commonMain, the core's Kotlin names
  WILL be exported into Swift under exactly these names when the
  base XCFramework is linked, and these shell types must be
  renamed or prefixed first. The seam is trunk-only today, so the
  trunk names stand — the same pin the cycle-70 VoiceEngine file
  carries.

## What this leg does NOT do (traps not copied)

- No native bridge / session / swapchain / device leg.
- No re-derivation of the flat projection.
- No invented runtime behaviour (no device here): the probe
  returns Absent honestly on this machine.
- IPD split is fallback-only.
- No Cardboard/GVR anywhere.
- No ARKit/RealityKit: the iOS XR runtime question is NOT
  decided — this leg does not pick an iOS XR runtime and writes
  no ARKit code. A future native probe plugs in behind
  `XrRuntimeProbe`; nothing else changes.
- No macOS code — iOS only. (macOS mirrors the same seam in its
  own repo, translated to its own parameters.)
- No `SessionBridge` splice: the seam has no caller yet — the
  controller is constructed by the first bridge step, not by this
  leg. `SessionBridge.swift` is untouched (5,669 lines).

## iOS parameters honoured

Touch input (nothing rendered in this chunk); single-window
phone/tablet form factor; safe areas/notch — nothing rendered;
strict app lifecycle and background limits — the controller owns
no native handle and starts nothing; iOS entitlements/sandbox —
no new entitlement (no XR binary yet). No macOS code.

## Pending — Apple proof

No Xcode compile here: the three files are brace/paren/bracket
balanced by the proper scanner and their vectors pass, but no
Swift compiler ran on this VM — the first Xcode build is the
proof still owed. The native bridge (step 2) is device-gated.
The trunk re-verification (cycle 72) LANDED with this edit —
see the Cycle 72 section above; the trunk seam itself is still
not on Android remote main (push is Android session 274's).
