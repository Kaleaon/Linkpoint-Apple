# CameraRig coupling — iOS translation spec (mirror cycle 415, STAGED)

Source: Android `96331384cc0617617a6f7446fd00bb86f71b55bb` (parent
`fe51689d`), CameraRig chunk only: `core/.../scene/CameraRig.kt`
+313/−25 (blob `da8e7a237b66d9926728f17baab2adbe127241b5`), new
`core/src/test/.../CameraRigCouplingTest.kt` +233 (blob
`c0ed596d31b80edffe975249a2ea60a27cf6347f`). Patches pinned beside
this file. Cycle 414 staged the sky half of the same commit and
deferred this as G-414-1; 415 stages the coupling contract.

## Contract (verbatim pins)
- Modes renamed: ORBIT="Follow", MOUSELOOK="Mouselook",
  FOCUS="Free Orbit", FREE_PAN="Camera Pan".
  `couplesAvatarHeading` = Follow/Mouselook only.
- Defaults: distance 7.5 m (min 1.2, max 64), pitch 0.32;
  pitch clamp −0.45…1.42 (−1.42 floor in Mouselook, ±1.2 on toggle-in).
- `lockedYawOffset`: relative yaw kept in coupled follow (0 = behind
  head); avatar heading = wrap(cameraYaw − lockedYawOffset);
  camera-only modes leave avatar yaw untouched.
- Touch drag: Camera Pan pans only (scale clamp(dist·0.0022,
  0.006, 0.09), right basis (sin yaw, −cos yaw), yaw unchanged);
  other modes orbit at −0.006 rad/unit X, +0.004 rad/unit Y.
- Zoom: Mouselook +>0.2 m → Follow at 2.5 m; Follow zoom-in to
  ≤1.25 m → Mouselook (Follow only — Free Orbit no longer drops in).
- Cycle order: Follow → Free Orbit → Camera Pan → Mouselook → Follow;
  entering coupled modes re-seats yaw on avatarYaw when supplied.
- Snap presets (yawOff/pitch/dist/decouples): Behind 0/0.32/7.5/F,
  Shoulder 0.24/0.18/3.2/F, Front π/0.14/3.8/T, Left π/2/0.18/4.6/T,
  Right −π/2/0.18/4.6/T, Overhead 0/1.15/12.0/F. Decoupled presets
  land in Free Orbit; coupled in Follow with lockedYawOffset=yawOff.
  Repeat snap does not drift.
- Custom angle: serialize `yaw|pitch|dist|1-or-0`; parse rejects
  blank/wrong-arity/non-finite/bad-flag, wraps yaw, clamps pitch
  −0.45…1.42 and distance 1.2…64. Capture decouples iff current
  mode doesn't couple.
- `resolveMovementStep`: target = coupled ? wrap(camYaw−locked) :
  wrap(currentAvatarYaw); yawChanged = coupled && |Δ| > 0.02 (with
  movement input) else 0.03; explicitTurn wins, else ±1 pulse while
  changed && autoPilotIdle; dispatch on stateChanged, movement
  refresh/changed, coupled pulse, or one turn=0 settle tick after a
  pulse. Camera-only motion never dispatches/turns.
- `wrapAngle`: (−π, π], non-finite → 0. Bookmark apply now also
  clears focus/offset/lockedYawOffset (not staged — no iOS bookmark
  surface yet; note for landing).

## iOS translation
`CameraRigCouplingPolicy.swift`: pure value types, no SwiftUI/UIKit/
Metal. Drag deltas arrive in points from the single-window touch
shell (safe areas = shell's job); gains pinned verbatim, device-feel
check owed at first Xcode build — do not silently rescale pt vs px.
Dispatch decision only; sending stays on the existing movement path.
Live `CameraModeValue` (CameraPresets.swift) is a different mirror —
landing mapping follow↔thirdPerson, mouselook↔mouselook,
freeOrbit↔orbit, cameraPan↔flycam; enums not merged here.

## Gaps
- G-415-1: pose resolution (resolveMono eye-behind-head, stereo,
  cubemap) not in this chunk — renderer/base leg; the Android test's
  eye assertions are the one part not mirrored in XCTest.
- G-415-2: shell wiring (drag gesture, mode UI labels, snap UI,
  movement dispatch call site) = first-Xcode-build leg.
- G-414-1 now contract-staged; base still untouched (U-67 in flight).
