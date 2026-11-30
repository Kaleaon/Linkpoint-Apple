# Sun/moon light at night (E-1) — iOS shell (mirror cycle 3, Nov 30, 2026)

E-1 sun/moon light at night, shell-side piece for iOS: a Swift light
model mirroring the Android E-1 rule plus the parity spec and test
vectors the Filament-on-Metal renderer chunk checks against. The core
half is LANDED on Android (Kaleaon/Linkpoint-Android remote main
`5ae59cff`, local `3ccfff7`, tree `0e8fa6d6`, SceneLightTest 5/5);
this chunk wires the iOS shell to it. No macOS code lives here
(`Kaleaon/linkpoint-mac` is a separate repo with its own shell) and
nothing in this chunk draws — the renderer-side remainder is the
next chunk, recorded below, never faked.

## What landed

- `Linkpoint/EnvironmentLight.swift` — the one scene light as a
  pure Swift value: `lightDiffuse` (sun diffuse / moon diffuse /
  black), `lightDirection` (sun / moon / (0, 0, -1)), `upBody`
  (sun / moon / neither), `ambient` (sun ambient when the sun is up,
  moon ambient otherwise), and the fixed `sunIntensity` 3.0. The
  branch is derived here from the core's sun/moon direction +
  diffuse/ambient — because linkpoint-base does NOT have E-1 yet
  (see "Base API surface" below), so there is no `lightDiffuse` to
  read from the core today. No framework import: the file is pure
  Swift over plain `[Double]` triples and compiles standalone.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — the new source
  file added to the target (Sources phase).
- `LoginView.swift` was NOT touched: the start-at picker keeps Last
  location / Home (the cycle-1 parity spec requires it; the PC
  omission — no start-location control — is not copied).
- The animesh files (`AnimeshPreferences.swift`,
  `SessionBridge.swift` animesh section, `docs/ANIMESH-IOS.md`)
  were NOT touched: E-1 does not intersect them.

## The E-1 rule (one scene light)

There is NO second directional light. The viewer picks one body
(`llsettingssky.cpp:1352-1384` `getLightDirection` /
`getLightDiffuse`; design §6):

| Case | `lightDirection` | `lightDiffuse` | `ambient` |
|---|---|---|---|
| Sun up (both up: sun wins) | sun direction | sun diffuse | sun ambient |
| Moon only up | moon direction | moon diffuse | moon ambient |
| Neither up | (0, 0, -1) — straight down | black (0, 0, 0) | moon ambient |

Up-ness is the core's rule: the body's direction z >= 0
(`Env.skyState`). The neither-up direction is the SHADER-level
rule (`getLightDirection` else-branch, `z_axis_neg`); the
fixed-function path instead uses (0, 1, 0, 0)
(`setupHWLights :5812-5819`) — the trunk follows the shader-level
rule, which is what its `lightDirection` feeds, and the colour is
black in both paths so the direction difference is visually moot.
The pre-E-1 trunk fed the below-horizon moon direction and a
0.001× moon diffuse in the neither-up case — both wrong, neither
survives.

Intensity: the directional light runs at a FIXED 3.0
(`WorldRenderer.SUN_INTENSITY`) — NOT a gap, it matches the
viewer's non-classic ×3.0 (`deferredUtil:615`); do not "fix" it.
`sceneLightStrength` divides ONLY the forward backlight
(`sumLightsSpecularV:47`; `RenderSunDynamicRange` 3.5 with the sun
overhead / 1.5 at night; member default 3.0f) — it does not scale
the sun, and does not scale deferred punctual lights. E-2 is
CLOSED (the deferred viewer applies NO haze to objects at all —
`pbrBaseLight` never touches `additive`/`atten` — so no haze term
belongs on objects). E-6 is half-wired (design decision pending —
do NOT decide it): `sunAmbient` carries the cloudShadow raise
into water ambient + IBL intensity, but NOT into the SH irradiance
colours.

## Base API surface wired against (read-only)

Base tree read at `~/workspace/linkpoint-repos-work/base-seed`,
local HEAD `e7c58b0` (remote `e7ab320b`, tree dirty — U-59 in flight
there, owned by the main session). **Base-seed was not modified.**

| Base symbol | Where | What the shell uses / status |
|---|---|---|
| `Env.skyState(sky, sun, moon)` | `core/env/Environment.kt:215-237` | PRE-E-1: no `lightDiffuse` field is computed; `light = if (sunUp) sunDir else moonDir` (no neither-up branch); `moonBrightness = if (moonUp) … else 0.001`. The E-1 port (the Android `lightDiffuse` + neither-up direction) is NOT landed in base. |
| `SkyState(sunDirection, moonDirection, sunUp, moonUp, lightDirection, sunMoonGlowFactor, sunDiffuse, sunAmbient, moonDiffuse, moonAmbient)` | `core/env/Environment.kt:29-34` | The fields the Swift model derives the branch from. No `lightDiffuse` — when the base port lands, the shell reads `base.lightDiffuse` / `base.lightDirection` directly and the Swift branch becomes a thin mapping. |
| `EnvSample.lightColor` | `core/env/RegionEnvironment.kt:7` | PRE-E-1: `if (state.sunUp) state.sunDiffuse else state.moonDiffuse` — returns the 0.001× moon diffuse when neither body is up. Do NOT use it for the scene light. |
| `EnvSample.lightDirection` / `ambientColor` | `core/env/RegionEnvironment.kt:6-8` | `lightDirection` delegates to `state.lightDirection` (pre-E-1 neither-up value); `ambientColor` already follows the sunUp/moonAmbient rule the Swift `ambient` mirrors. |
| `ViewerSession.environment: StateFlow<RegionEnvironment>` | `core/ViewerSession.kt:198-200` | The feed the renderer chunk reads. `RegionEnvironment.sample(nowSeconds)` (`RegionEnvironment.kt:19-29`) returns the `EnvSample` for the EEP day cycle, or the estimated Windlight fallback while the grid has sent none. EEP arrives via `ViewerSession.kt:995`. |
| `Env.DEFAULT_SKY` | `core/env/Environment.kt:87-110` | The default sky the test vectors are computed against (sunlight (0.7342, 0.7815, 0.8999), `MOON_BRIGHTNESS` 0.5, `cloudShadow` 0.2699). Same literals as the Android trunk. |

Android reference (LANDED — the behaviour this spec mirrors):

| Android symbol | Where | What it pins for iOS |
|---|---|---|
| `SkyState.lightDiffuse` + neither-up `(0, 0, -1)` | `core/env/Environment.kt:61-69, 495-496` | The branch itself, verbatim. |
| Water `uLightDir` / `uLightColor`, `lighting.lightDir` / `lighting.lightColor` / `lighting.ambient` | `app/.../world/EnvironmentRenderer.kt:315-318, 333-335` | The two feeds: water material + scene lighting, both from `st.lightDiffuse` / `st.lightDirection`. |
| Filament directional light `.color(...)` `.intensity(SUN_INTENSITY)` `.direction(-lightDir)`; per-frame `setDirection` / `setColor` | `app/.../world/WorldRenderer.kt:147-149, 544-545, 651` | The iOS Metal expression (see below). `SUN_INTENSITY = 3.0f`. |
| Materials / Terrain `uLightColor` | `app/.../world/Materials.kt:298`, `Terrain.kt:46` | Every lit material reads the same `lightColor`. |
| `SceneLightTest` (5 tests) | `core/src/test/.../SceneLightTest.kt` | The vectors ported below. |

Design truth: `~/workspace/linkpoint-design-work/NEW-VERSION-DESIGN.md`
§6, lines 461-470 (all-effects audit; E-1 / E-2 CLOSED / E-6
half-wired / `sceneLightStrength` correction / `setupHWLights`
pin). Session record:
`~/workspace/goals/linkpoint-viewer-new-version-continual-development/hidden_files/sun-moon-light-e1-s225.md`.

## iOS-specific expression (Filament on Metal)

When the Filament world view lands, it expresses E-1 in iOS
parameters — a translation of the Android feeds, never a copy of
Android code:

- **Directional light** (one `LightManager` directional entity,
  the world view's sun): colour = `light.lightDiffuse`, intensity
  = `EnvironmentLight.sunIntensity` (3.0), direction =
  `-light.lightDirection` (the light shines FROM the body TOWARDS
  the scene — the Android `.direction(-lightDir)` sign, mirrored).
  Per frame, `setDirection` / `setColor` from the current
  `EnvironmentLight`, exactly as `WorldRenderer.kt:544-545` does.
  There is no second directional light entity, ever.
- **Water material:** `uLightDir` = `lightDirection`,
  `uLightColor` = `lightDiffuse` (the Android
  `EnvironmentRenderer.kt:315-318` feeds); `uSurfaceAmbient` =
  `light.ambient`.
- **Lit materials / terrain:** `uLightColor` = `lightDiffuse`
  (the `Materials.kt:298` / `Terrain.kt:46` feeds).
- **Ambient / IBL:** `lighting.ambient` = `light.ambient`; the
  IBL intensity follows its luminance (the E-6 half-wired half —
  the SH irradiance colours do NOT take the ambient term; that
  needs the pending design decision, not a renderer-chunk guess).
- **Backlight (Light 1) is a separate, later piece:** it is NOT
  set by `setupHWLights` but by `setupAvatarLights` (:5449) —
  magnitudes 0.1 day / 0.08 night, colour = complement of the
  sun/moon diffuse, and only when `gAvatarBacklight` is on
  (default false). The renderer chunk wires it only behind the
  user setting, never as part of E-1.
- **What must NOT be copied:** no haze term on objects (E-2
  CLOSED); no fixed-function (0, 1, 0, 0) direction; no "fix" of
  the 3.0 intensity; no `sceneLightStrength` division on the
  directional light or on punctual lights (it divides only the
  forward backlight); no SH ambient term (E-6 pending).

## Test vectors (ported from SceneLightTest — DEFAULT_SKY goldens)

Inputs are the raw body directions the Android test passes
(`up = (0.3, 0.2, 0.9)`, `down = (0.3, 0.2, -0.9)`); expected
`lightDirection` is the normalised input. Goldens are the
`DEFAULT_SKY` values, recomputed for this doc by an independent
Python replication of `Env.skyState` (formulas + literals copied
from the Android source) — all five SceneLightTest relations hold
on them. Six decimals; check with eps 1e-9 on relations, 1e-6 on
the printed goldens.

| # | Inputs (sun, moon) | `upBody` | `lightDirection` | `lightDiffuse` | `ambient` |
|---|---|---|---|---|---|
| 1 Sun up | up, down | sun | (0.309426, 0.206284, 0.928279) | (0.586745, 0.583480, 0.605664) = `sunDiffuse`, sum 1.775889 (> 1.0, daylight is bright) | (0.351212, 0.351212, 0.351212) |
| 2 Moon only | down, up | moon | (0.309426, 0.206284, 0.928279) | (0.293373, 0.291740, 0.302832) = `moonDiffuse` = `sunDiffuse` × 0.5, sum 0.887945 (< sun sum) | (0.008250, 0.008250, 0.015000) |
| 3 Neither up | down, down | neither | (0.000000, 0.000000, -1.000000) | (0.000000, 0.000000, 0.000000) — black, glow 0.0 | (0.008250, 0.008250, 0.015000) |
| 4 Both up | up, up | sun | (0.309426, 0.206284, 0.928279) | (0.586745, 0.583480, 0.605664) = `sunDiffuse` — sun wins | (0.351212, 0.351212, 0.351212) |
| 5 Default sky | (no args — rotation-derived) | sun | (0.173648, 0.000000, 0.984808) | (0.589194, 0.587103, 0.611310) = `sunDiffuse`, sum 1.787607 | (0.351212, 0.351212, 0.351212) |

Notes: `sunDiffuse` itself is NOT a constant across cases — the
attenuation's `lighty` term follows the light direction
(`lighty = 1/|light.z|` clamped), so case 3's `sunDiffuse` is
(0.589807, 0.588011, 0.612726) while case 1's is (0.586745,
0.583480, 0.605664); the vectors above assert the BRANCH
(`lightDiffuse` equals the right diffuse, or black), not a fixed
diffuse. The pre-E-1 wrong answer for case 3 was the
below-horizon moon direction + a 0.001× moon diffuse
(0.000590, 0.000588, 0.000613) — nearly black but not black; the
renderer chunk's regression check is exactly that case 3 comes
out (0, 0, -1) + (0, 0, 0). `moonDiffuse` in the neither-up case
keeps the 0.001 fallback (that value is fine — it is just never
selected as `lightDiffuse`). Glow: 1.0 / 0.125 (moonBrightness ×
0.25) / 0.0 — a sky-shader input, not part of this model.

## iOS parameters honoured

- **Touch input:** no new touch surface in this chunk (the light
  state has no gesture).
- **Single-window phone/tablet:** the light state is per-session,
  not per-window; no multi-window behaviour is assumed (contrast
  macOS, which re-expresses this in its own shell).
- **Safe areas / notch:** no UI in this chunk.
- **Lifecycle:** the environment is re-sampled on foregrounding
  from `ViewerSession.environment`; no background fetch of EEP is
  attempted — iOS may suspend the app, and the light resumes on
  return. Background keepalive stays an open follow-up, not
  assumed.
- **Entitlements:** none custom.

## Renderer-side remainder (next chunk — NOT in this one)

Recorded here so the mirror is honest about what is still open;
none of it is claimed as done:

1. **Filament world view + directional light** — the one
   `LightManager` directional entity per the iOS expression
   above, updated per frame from the current `EnvironmentLight`.
2. **Water / materials / terrain feeds** — `uLightDir` /
   `uLightColor` / `uSurfaceAmbient` and the `uLightColor`
   uniforms, from the same model.
3. **Ambient → IBL** — `light.ambient` into the IBL intensity
   (luminance), water surface ambient.
4. **Backlight Light 1** — per `setupAvatarLights`, behind the
   user setting (default off).
5. **Base E-1 port follow-up** — `SkyState.lightDiffuse` +
   neither-up direction + `EnvSample.lightColor` fix in
   linkpoint-base, so all shells read the branch from the core;
   the Swift initialiser then becomes a thin mapping (see the
   file header).
6. **E-6 SH ambient design decision** — Joe's call, not a
   renderer-chunk guess.
7. **Bridge hook** — a `SessionBridge` environment accessor
   (`ViewerSession.environment` sample → `EnvironmentLight`)
   belongs to the renderer chunk, once there is a world view to
   feed; adding one now with no consumer would be a fake
   surface.

## Verification performed (this sandbox)

- **Read-only base review:** every base symbol above was read in
  the base-seed tree at local HEAD `e7c58b0` (file + line pinned
  in the table); the E-1 gap in base (no `lightDiffuse`, pre-E-1
  `EnvSample.lightColor`) was verified by direct grep, not
  assumed; no protocol behaviour was invented.
- **Android E-1 source read:** `Environment.kt` (SkyState +
  `skyState`), `EnvironmentRenderer.kt` feeds,
  `WorldRenderer.kt` directional-light construction +
  `SUN_INTENSITY`, `SceneLightTest.kt` (all 5 tests), the
  s225 session record, and design §6 lines 461-470.
- **Goldens recomputed independently:** a Python replication of
  `skyState` (formulas + `DEFAULT_SKY` literals copied from the
  Android source) produced the vectors above; all five
  SceneLightTest relations hold on the computed values
  (daylight sum 1.776 > 1.0; `moonDiffuse == sunDiffuse × 0.5`;
  neither-up black + (0, 0, -1) + glow 0.0; sun wins both-up;
  default sky sunUp with `lightDiffuse == sunDiffuse`).
- **Swift review:** no Swift toolchain exists on this VM
  (`swift`/`swiftc`/`xcodebuild` all absent), so no compile was
  possible. The source was checked by careful review: brace /
  paren / bracket balance by script, `Equatable` synthesis for
  the struct + enum, the branch against the Android source
  line-for-line, the `precondition` guards, and the normaliser's
  zero-vector guard. The file imports no framework, so there is
  nothing to bridge yet; the future `init(base:)` `DoubleArray`
  pin is TODO(first-Xcode-build) in the file header and the doc.
  The pbxproj was checked structurally (all ids resolve, the new
  source is in the Sources phase).
- **Local OpenSim:** the grid was up (HTTP 404 on the root, as
  expected). No live leg (no renderer, no session from Swift
  here); no live-socket / MockGrid test was run (excluded by the
  brief); whether the local OpenSim serves an EEP day cycle (vs
  the estimated Windlight fallback) is unpinned — the Simulator
  login must record which path populated the feed.
- **Login screen untouched:** `LoginView.swift` was not
  modified — the start-at picker (Last location / Home) is
  intact. Animesh files untouched.
- **Disk:** 55 GB free at start and end — at the floor; no
  downloads, no clones, no toolchain installs.

## Pending (needs real Apple tooling — Joe's call where)

1. Build the base XCFramework (`iosArm64` /
   `iosSimulatorArm64`) and confirm the framework module name
   and the exported `SkyState` / `EnvSample` /
   `RegionEnvironment` / `ViewerSession.environment` signatures —
   including the `DoubleArray` bridging pin flagged
   `TODO(first-Xcode-build)` in the code.
2. Land the base E-1 port, then simplify the Swift model to read
   `base.lightDiffuse` / `base.lightDirection` directly.
3. Run on the iOS Simulator against the local OpenSim (DEBUG
   grid): log in, confirm the environment feed populates (or the
   estimated fallback stands in), and exercise the sun / moon /
   neither-up branches at chosen hours; then the renderer
   chunk's live night-light draw against a real night region.
4. E-6 SH ambient design decision (Joe's call) before any SH
   change.
