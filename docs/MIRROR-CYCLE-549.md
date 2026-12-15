# Mirror cycle 549 — iOS leg (Android PR #403 sit-camera clearing)

Origin: Linkpoint-Android PR #403 "Clear sit camera on mode,
preset, custom angle, and bookmark transitions" (merge
dfc728a056, head 5b657651155cdb7504b6589c9b59d7c0c5cc7109,
2 files +160/-0), read exactly via gh.py compare
aaf71c41...518cac30 (12 commits: PR #403 is the only
substantive user-facing landing; #396/#397/#400/#401/#402
are CI/tooling). linkpoint-base ecf69357...be4b4163 is a
65-commit shared-core burst (security/perf/refactor merges)
the shells consume via the base pin — not re-mirrored as
shell code. Apple head before this leg: ef693ae92fc1fb2842
d962cde58e8d840cb36a19 (Stitch merges #9/#29/#56/#96:
Appetize attestation, base pin + dual-slice XCFramework +
TestFlight, typed localization, Filament 1.81 Metal
viewport). Identified, not reverted; it does not carry
PR #403 — CameraRigCouplingPolicy has no sit fields and
records sit-camera wiring as catch-up. This leg lands on top.

Landed: `SitCameraTransitionPolicy` + 10 XCTest + pbxproj
C549 + this doc. Semantics: (1) sit override value (eye/at
offsets + live seat frame origin/rotation, all four clear
together); (2) install rules — forceMouselook clears and
enters mouselook, non-zero offset pair installs in follow,
both-zero clears, non-finite wire values rejected; (3) every
deliberate transition clears first — focusOn,
enterMovementFollow, enterCameraOnlyOrbit/Pan,
toggleMouselook enter and exit, cycleMode, snapToPreset,
snapToCustomAngle, applyBookmark (all four wire modes),
plus the pre-#403 orbit/pinch/pan gestures in the same
table so touch and buttons share one decision; (4) sit
pose math — frame origin fallback to avatar position,
unrotated offsets without frame rotation, zero at-offset
looks at head, override owns only follow mode; (5) atomic
frame updates, late frames never resurrect a cleared seat;
(6) iOS lifecycle translation — session-only, never
persisted, scene reconnect restores nothing, VoiceOver
announcement when a clear happens.

Credited: CameraRigCouplingPolicy/State (modes, presets,
custom angles), CameraBookmarkPolicy (wire modes),
CameraPresets (CameraVec3/CameraQuat).

Defects not copied: silent clear on a no-op toggle (clear
is explicit in the outcome + announcement); non-finite
offsets poisoning the pose; partial frame updates mixing
seat generations; source-string contract tests.

Catch-up:
- G-549-1 (pure-Swift sit camera transition & pose wiring): **CLOSED** — `SitCameraTransitionPolicy` is wired into `CameraRigCouplingPolicy.swift` (`sitOverride`, `applySitCamera`, `updateSitCameraFrame`, `clearSitCameraForSceneReconnect`, and transition clearing on every mode/orbit/pan/zoom/preset/reset transition), `WorldRenderEngine.swift` (`WorldCameraMath.resolveCameraPose` sit-pose lookup, background/teardown clear, `onCameraAnnouncement` callback), and `WorldViewportHostView.swift` (VoiceOver `UIAccessibility.post(.announcement)` and stand-up sit-camera clear).
- Remaining `linkpoint-base` FFI follow-up: feeding `AvatarSitResponse` wire offsets and live seat frame transforms from `linkpoint-base` into `BaseWorldRenderEngine.applySitCamera` / `updateSitCameraFrame` once `linkpoint-base` exposes those signals; G-549-2 Xcode/Appetize run.
