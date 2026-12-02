# U-33 XR step 2 — session-manager contract (iOS leg, mirror cycle 73)

> CONTRACT / SPEC ONLY — no native code, no ARKit/RealityKit
> decision, no design treatment. The iOS leg of the Studio
> landing on Linkpoint-Android remote main `cb2c91d2`
> (Dec 2, 2026, 12:14:01 CST): `OpenXrSessionManager.kt`
> (blob `c3db268a2940c357e95c363a01d16479dcdec1a5`).
> The Android file is a runtime probe + IMU head-tracking
> manager, NOT a session/swapchain implementation — this doc
> mirrors what it actually does, then states the step-2
> contract (session creation, swapchain, frame loop) the native
> bridge must supply. The ARKit/RealityKit question is
> UNDECIDED — Joe's call; this leg does not decide it.

## 1. What the Android file does

`OpenXrSessionManager` (Android, `app/.../xr/`) probes for an
installed OpenXR runtime and binds the hardware rotation-vector
sensor to feed head-pose quaternions into the rig:

- `XrRuntimeStatus` — `openXrDetected: Bool`,
  `runtimeName: String` (default `"Cardboard / Stereo IMU"`),
  `hasRotationSensor: Bool`, `trackingActive: Bool`,
  `headYawDeg: Float`, `headPitchDeg: Float`.
- `probeRuntime()` — queries the
  `org.khronos.openxr.OpenXRRuntimeService` intent and, failing
  that, a known-package list (`com.google.android.xr.runtime`,
  `com.oculus.vrruntimeservice`, `com.meta.xr.runtime`,
  `com.pvr.openxr`, `org.freedesktop.monado.openxr_runtime`).
  The label is derived from the detected package
  (Meta / Android XR / PICO / Monado / `OpenXR (<pkg>)`); with
  no runtime and a sensor present it is `"Stereo + Hardware
  IMU"`, with neither `"Stereo Side-by-Side"`.
- `startTracking()` / `stopTracking()` — registers /
  unregisters the rotation-vector sensor
  (`TYPE_GAME_ROTATION_VECTOR`, falling back to
  `TYPE_ROTATION_VECTOR`) at `SENSOR_DELAY_GAME`. Starting is
  idempotent; stopping resets the delta to identity and fires
  `onHeadPose(IDENTITY)`.
- `recenter()` — the current raw pose becomes forward
  (`baseOrientationInv = conjugate(lastRawQuat)`); the delta
  resets to identity.
- `onSensorChanged` — the sensor's `[w, x, y, z]` (ENU, Z-up —
  matching SL's Z-up world frame) becomes a `Quat`, normalised,
  then `delta = normalize(conjugate(base) * raw)`; `onHeadPose`
  fires with the delta, and yaw/pitch are derived:
  `yaw = atan2(2(wz + xy), 1 − 2(y² + z²))`,
  `pitch = asin(clamp(2(wy − zx), −1, 1))`.
- `normalize` — length `> 1e-6` divides through, else IDENTITY.
  (`Quat` conjugate negates xyz, keeps w.)

## 2. The iOS translation — what maps, what does not

| Android surface | iOS form |
|---|---|
| `XrRuntimeStatus` | The cycle-71 `XrProbeResult` + `XrSessionController` state machine own the probe half; a tracking-status struct is a bridge-step-2 item, not this chunk. `trackingActive` / yaw / pitch live in the bridge, not in a shell struct yet. |
| `probeRuntime()` — intent query + known packages | NO iOS EQUIVALENT. iOS has no intent/package query for XR runtimes — an app cannot enumerate installed runtimes. The iOS probe is the cycle-71 `XrRuntimeProbe` protocol (`NoRuntimeXrProbe` returns Absent on this device). No package list is invented. |
| Runtime label (Meta / Android XR / PICO / Monado) | Not applicable — there is no detected package to label. The probe's `present(runtimeName:)` carries whatever name the bridge's runtime reports, when a runtime exists. |
| `startTracking` / `stopTracking` / `recenter` | Contract points for the bridge (see §3). The lifecycle shape is pinned: start is idempotent, stop resets the delta to identity and fires the pose callback with IDENTITY, recenter makes the current pose forward. |
| `onSensorChanged` — rotation-vector sensor | The iOS IMU route is CoreMotion device motion (`CMMotionManager`, rotation-rate / attitude quaternion) — NAMED here as the route to verify at the bridge build, NOT implemented: no CoreMotion import exists in the shell yet, no sensor is read, no pose flows. The Android ENU Z-up note transfers: the sensor quaternion must arrive in SL's Z-up frame before it reaches `XrCameraRig.rotateVector`. |
| `onHeadPose` callback | Contract point: the bridge calls the rig with the delta quaternion; the rig's `eyeView` consumes it verbatim (the flat fallback already does). |
| `normalize` (1e-6) | The iOS `XrCameraRig.rotateVector` normalises with a 1e-9 threshold and returns the vector unchanged (identity rotation) below it — D73.6: the thresholds differ (1e-6 vs 1e-9) but the rule is the same (normalise first, zero-norm → identity), and any real sensor quaternion is unit-length to within either threshold. Recorded, not "fixed". |
| Yaw/pitch derivation | Pinned as the formulas above (§1) for the bridge's status reporting; the shell has no status struct to put them in yet. |

## 3. The step-2 contract (what the native bridge must supply)

These are CONTRACT POINTS, not code. Each is a
TODO(bridge-step-2) until a device-gated bridge build lands it:

1. **Session creation** — the bridge creates the native XR
   session behind `XrSessionController.beginSession()` (the
   cycle-71 state machine: `ready → sessionRunning`). The
   controller owns no native handle today ("the native session
   (bridge step 2) attaches behind it on a device"). The
   session-creation call, its failure modes, and its teardown
   order are pinned from the chosen runtime at the bridge
   build — no runtime is named here.
2. **Swapchain** — the bridge owns the per-eye swapchain
   (colour/depth images, acquire/release) and hands the rig's
   `fovToProjection` matrices + `flatEyeViews`/`eyeView`
   triples to the Filament stereo cameras. The rig's
   projection is OpenGL clip convention (near → NDC z −1);
   the swapchain's image layout must agree with it — that
   agreement is a bridge-build check, not a doc claim.
3. **Frame loop** — the bridge polls the session, locates the
   per-eye views (`xrLocateViews` equivalent), feeds the
   poses into `XrCameraRig.eyeView` (the live path uses the
   runtime poses verbatim — the rig never re-derives IPD when
   the runtime supplies poses), and presents. The frame loop
   runs on the runtime's thread; the rig is pure math and
   holds no thread state.
4. **Head tracking** — the IMU feed (§2: CoreMotion route to
   verify) drives `onHeadPose` with the delta quaternion;
   `recenter` semantics (§2) apply. When no tracker exists,
   the flat fallback (`flatEyeViews`) is the presentation —
   the seam degrades honestly, it never fakes a pose.

## 4. Normalisation check — cycle 72's queued verification (CLOSED)

The cycle-72 close queued one check: test `XrCameraRig.rotate`
with a SCALED yaw quaternion `(0, 0, 2s, 2s)` (s = sin 45°) —
the trunk's non-unit test uses `(0, 0, 0, 2)`, which does NOT
expose a missing normalisation on a quaternion with non-zero
xyz. macOS + Windows both found and fixed this in cycle 72
(scaled yaw rotated +X to (−3, 4, 0) instead of (0, 1, 0)).

**VERDICT (iOS): NO FIX NEEDED — already correct.** iOS
`rotateVector` normalises FIRST (`XrCameraRig.swift:96-102`:
`n = sqrt(Σq²)`, `n < 1e-9` → identity, else divide through),
so `(0, 0, 2s, 2s)` normalises to `(0, 0, s, s)` and rotates
+X to (0, 1, 0) exactly. Pinned as vectors T12 (scaled-yaw
rotation) + T12b (scaled-yaw `eyeView` goldens = the T2
goldens) in `hidden_files/cycle73-ios-mirror-vectors.py`.
The trunk rule (normalise first, zero-norm → identity) is the
iOS rule already; the only difference is the threshold
(D73.6 above).

## 5. iOS parameters honoured

Translation, never a macOS copy: touch input (no XR UI in this
chunk — no control surface added); single-window phone/tablet
form factor; safe areas/notch — nothing rendered here; strict
app lifecycle and background limits — tracking stops when the
app suspends (the bridge must unregister on backgrounding;
a suspended app's session dies with it); iOS
entitlements/sandbox — no new entitlement in this chunk (no
engine binary exists yet to entitle). No macOS code — iOS only.
No ARKit, no RealityKit, no CoreMotion import anywhere in the
shell — the runtime question is NOT decided here.

## 6. Pending

- The native bridge (step 2): session creation, swapchain,
  frame loop, head-tracking feed — all TODO(bridge-step-2),
  device-gated.
- The ARKit/RealityKit question — UNDECIDED (Joe's call).
- First Xcode build — the rig/controller/probe compile,
  the seam renders, the bridge attaches.
- The 17-piece staged backlog lands in order via the Apple
  loop — untouched by this cycle.
