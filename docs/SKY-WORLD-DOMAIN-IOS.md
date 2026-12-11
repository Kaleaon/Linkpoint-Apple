# SKY-WORLD-DOMAIN-IOS — mirror cycle 414 (iOS, STAGED)

Android source: `96331384cc0617617a6f7446fd00bb86f71b55bb`
"refactor(materials): switch sky elements to world vertex domain",
parent `fe51689d`, 34 files, +2464/−300 (commit read STATUS 200 this
cycle). Pinned sources in this dir: `FilamentRenderPolicy-96331384.kt`
(blob `13b2ddd3…`), `CameraRig-96331384.kt` (`da8e7a23…`),
`FilamentAtmosphereMaterialsTest-96331384.kt` (`98087758…`),
`EnvironmentRenderer-96331384.kt` (`9eee538e…`).

## Contract mirrored (iOS translation, Filament/Metal)

1. **World vertex domain.** sky / clouds / stars / aurora_sky /
   god_rays materials: `vertexDomain : world`, `depthCulling : true`,
   `depthWrite : false`; vertex block centres the dome on
   `getWorldCameraPosition()`; never `device`, never `clip.xyww`,
   never manual `getClipFromWorldMatrix` in the vertex stage.
   (Android materials test lines 18–19, 53–65.)
2. **Nested camera-centred domes** (metres): sky 1060
   (unlit/opaque, inlined atmosphere scattering, no `//!include`),
   stars+aurora 1050 (`getWorldCameraPosition() + p * 1050.0`,
   discard near-zero alpha, premultiplied baseColor), clouds 1040
   (Z-up overhead projection, below-horizon discard, premultiplied
   alpha), god rays 1030 (viewport-coord rays, strength ≤0.005
   discard, clamp 0.0–0.45). All inside camera far 1100, beyond max
   draw 512. Supersedes cycle 369's single 1050 sky radius.
3. **New materials** sky.mat (167) / underwater.mat (67) /
   water.mat (278): unlit; water+underwater transparent,
   depthCulling true, depthWrite false, premultiplied alpha,
   refraction UVs clamped `vec2(0.002)`–`vec2(0.998)`, atmosphere
   inlined (no `//!include`). iOS has no .mat/filamat step yet
   (BF-181-2): these strings/numbers are pinned here for the Metal
   material set, TODO(first-Xcode-build) — no pipeline invented.
4. **Priorities** 0 sky / 1 stars+aurora / 2 clouds / 4 opaque
   world / 5 water / 6 transparent+particles / 7 god rays
   (EnvironmentRenderer applies them per renderable, culling off,
   cast/receive shadows off).
5. **Policy additions** (+198): refraction-pass gating
   (64 m look-up / 180 m max altitude, battery/overload/low-detail
   skips), CSM cascade count + shadow-map size + 3-float split
   positions, scene-sync throttle (80/180/250 ms), particle
   texture-readiness / scale clamp [0.01, 4.0] m / near-camera
   smoothstep fade 0.35–1.15 m. All in `SkyWorldDomainPolicy.swift`.

## Not mirrored here (recorded, never faked)

- **G-414-1 CameraRig coupling** (`CameraRig.kt` +313/−25, new
  `CameraRigCouplingTest`): Follow/Mouselook couple avatar heading
  (`couplesAvatarHeading`), Free Orbit/Camera Pan decouple,
  snap presets, `lockedYawOffset`. This is shared-core surface:
  iOS already consumes `linkpoint_base.CameraMode` via
  SessionBridge (`cameraModeToBase`, SessionBridge.swift:4985) and
  mirrors modes in `CameraModeValue` (thirdPerson/mouselook/
  flycam/orbit — note Android's FOCUS/FREE_PAN have no exact iOS
  case yet). Base-seed is untouched this cycle (U-67 in flight);
  when the coupling lands in base, iOS adds the FOCUS/FREE_PAN
  cases + touch-drag translation (single-window, safe areas) in
  the same landing. No movement dispatch touched by this leg.
- **G-414-2 Android shell/UI deltas** (WorldScreen +248,
  LoginScreen, QuickPrefsDrawer, Prefs, strings, ViewerHost,
  Terrain/Particles/WaterPrimRenderer wiring, GLES 1-line):
  Android-shell expressions; iOS equivalents are renderer-leg
  wiring at first Xcode build, driven by the policy above.
  Login/Wire/ViewerSession/LocalGridServer core deltas are
  base/Android-core, not iOS shell.
- **G-369-1 still open** (no SessionBridge layer-visibility
  surface); unchanged by this cycle.

## Landing order

After s896 flag clears, queue order …358 → 369 → 370 → 414.
Land `SkyWorldDomainPolicy.swift` → `Linkpoint/`, tests →
`LinkpointTests/`, this doc → `docs/`, then apply
`FilamentRenderPolicySkyRadius.patch` (needs 369's
FilamentRenderPolicy.swift in tree). Apple proof pending (no Xcode).
