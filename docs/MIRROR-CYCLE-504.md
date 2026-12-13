# Mirror cycle 504 — iOS leg

Android delta 8707335d..30a0456e verified via GitHub API (10 commits):
PR #324 mouselook pitch (fad2e07f / b81f166e), #362 Phototools dismiss
(8f538779 / f1ee1cde), #375 shell CSUB registry (d3057b11 / 669e4ca0,
15 files, not one bounded slice), #358 overlay semantics (b3e4fddb /
f48c0f82), #384 voice-call accept / FGS demotion (30a0456e / a5143e9b,
Android foreground-service specific; iOS CallKit/background translation
is its own slice). Highest-value bounded slice mirrored: #324.

## Semantics (CameraRigCouplingPolicy.swift, credit cycle 415)

- `orbit(deltaPitch:)` positive = tilt look up in every mode; stored
  pitch moves opposite outside mouselook (clamps: mouselook
  [-1.42, 1.42], others [-0.45, 1.42]).
- Touch drag feeds one gain: `orbit(-deltaX*0.006, -deltaY*0.004)`;
  drag up looks up in follow/freeOrbit/mouselook alike.
- Crossing the mouselook boundary negates+clamps pitch exactly once,
  centrally in the `mode` setter (into mouselook [-1.2, 1.2], out
  [-0.45, 1.42]); same-mode assignment is a no-op. Helpers
  (zoom/toggle/cycle/enter*/pan) no longer hand-convert.
- Raw restore (`copyPose`, `restoreRawPose`, raw init) bypasses the
  setter so persisted mode+pitch round-trip unflipped (Android
  copyFrom/applyBookmark analogue; CameraBookmarkPolicy wiring is
  catch-up).
- `captureCustomAngle` negates mouselook pitch into orbit space.
- Added `pan(deltaRight:deltaUp:)` entering cameraPan via the setter.

Defects not copied: non-finite pitch/deltas guarded (Android NaN
coerceIn unspecified). Android zoom-out accumulator, sit-camera
force-mouselook, and bookmark apply wiring were already absent on iOS
and remain catch-up, not silently claimed. Base untouched (U-67);
CameraRig is a base-consolidation candidate.

UNVERIFIED-ON-APPLE: no Xcode on this VM; swift_balance + python
mirror checks only. Appetize/Xcode run owed.
