# Mirror cycle 561 — iOS leg: handheld gyro camera

Origin: Android PR #487, merge `4d6b86a5ef6d717b5b34014e34e2fb1596a3f75e`
— `GyroCameraController.kt` + `CameraRig.applyGyroDelta` + WorldScreen
HUD recenter chip + `GyroCameraControllerTest.kt`.

Landed in Kaleaon/Linkpoint-Apple only:

- `Linkpoint/GyroCameraController.swift` — pure `GyroCameraState`
  (baseline, 0.0015 rad deadzone, 0.35 smoothing, 1e-4 settle,
  0.35 rad max step, zenith yaw freeze, recenter and
  orientation-change re-baseline, all pinned from Android),
  interface-orientation axis remap, `GyroCameraRigState`
  (finite-guarded delta, mouselook pitch -1.42..1.42, orbit
  -0.45..1.42, sit-camera clear signal), `GyroCameraPreferences`
  (default off; sensitivity validated finite and clamped
  0.25..2.0 — never trusted raw), an iOS-only CoreMotion
  `GyroCameraController` (`xArbitraryZVertical`, 60 Hz, main queue,
  scene-lifecycle `syncTracking`, graceful unavailable state when
  device motion is missing), and `GyroRecenterChipView`
  (`world_gyro_recenter_chip`, 44 pt target, VoiceOver label).
- `LinkpointTests/GyroCameraControllerTests.swift` — 9 XCTest
  mirroring the Android suite plus sensitivity/malformed-input,
  rig-contract, preference, and gate coverage.
- pbxproj C561 registration and a reachability-allowlist entry.

iOS parameters: touch single-window shell, CoreMotion instead of
the Android rotation-vector sensor, interface orientation instead
of Surface rotation, scene-active lifecycle instead of
ON_RESUME/ON_PAUSE. Tracking gate mirrors Android:
active && enabled && !stereo (plus scene active); the recenter
chip additionally requires a sensor and no phototools gyro.

Verification: swift_balance ([], 0) on both Swift files and a
Python replica of the remap/yaw-pitch math across all four
orientations. No Xcode on the build VM — UNVERIFIED-ON-APPLE;
Appetize owed.

Catch-ups: G-561-1 live wiring (QuickPrefs toggle + sensitivity
slider, HUD chip placement in safe area, delta dispatch into the
live camera rig, scenePhase hookup); G-561-2 Xcode/Appetize and
on-device gyro feel (sensitivity default, orientation signs).
