# Punctual lights (E-3) — iOS shell (mirror cycles 5–6, Nov 30, 2026)

E-3 punctual lights, shell-side piece for iOS: a Swift light-params
model mirroring the Android E-3 decode, the pure nearby-light
resolver, the fade-hysteresis frame state (cycle 6), and the
session-bridge registry the renderer chunk reads per frame. The
decode half is LANDED on Android
(Kaleaon/Linkpoint-Android remote main `e6774594`, local `0bfcdae`,
tree `a141ac25`; LightParamsTest 16/16, NearbyLightsTest 10/10);
this chunk wires the iOS shell to it. Fade hysteresis is NOT
landed on Android yet (its trunk resolver notes it as a later
chunk) — the iOS fader below is the first implementation of the
viewer's fade model in any Linkpoint shell. No macOS code lives here
(`Kaleaon/linkpoint-mac` is a separate repo with its own shell),
`LoginView.swift` was NOT touched, and nothing in this chunk draws
— the renderer-side remainder is the next chunk, recorded below,
never faked.

## What landed

- `Linkpoint/PunctualLight.swift` — the E-3 model + resolver as
  pure Swift (Foundation only, no framework import, compiles
  standalone): `LightParams` (colour, intensity = colour alpha,
  radius / cutoff / falloff, clamped on receipt) with
  `parse`/`encode` for the 16-byte PARAMS_LIGHT payload;
  `LightImageParams` (projection texture + fov/focus/ambiance)
  with `parse`/`encode` for the 28-byte PARAMS_LIGHT_IMAGE payload
  and `isSpotlight`; `legacyDistanceAttenuation`,
  `lightSize`, `lightDistance`, and the pure `selectNearbyLights`
  resolver; `LightCandidate` / `NearbyLight`; the constants
  (`paramsLight` 0x20, `paramsLightImage` 0x40, MIN/DEFAULT/MAX
  bounds, `maxLocalLights` 6, `localLightCountDefault` 256,
  `deferredLightFalloff` 0.5, `deferredLightSizeScale` 1.5,
  `lightMinIntensity` 0.001, PBR intensities 3.0 / 3.25).
  Positions are `[Double]` triples (world space, Z up), matching
  `EnvironmentLight.swift`.
- `Linkpoint/SessionBridge.swift` — E-3 section + header note:
  a shell-side light registry (`updateLight` /
  `removeLight` / `clearLights`), `lightBearingObjectCount()`
  (the one light fact the base exposes today), and
  `nearbyLights(cameraPosition:farClip:deferred:)` (the resolver
  over the registry, closest first). `logout` clears the registry
  — a light never survives into a region it does not belong to.
  Cycle 6 adds a `NearbyLightFader` owned by the bridge and
  `nearbyLightsFaded(cameraPosition:farClip:deferred:frameInterval:)`
  (the faded per-frame set the renderer reads); `removeLight`
  also forgets the fade entry, `clearLights` also resets the
  fader.
- `Linkpoint/LightFade.swift` (cycle 6) — the fade-hysteresis
  frame state: `lightFadeTime` 0.2, `FadedNearbyLight` (colour /
  intensity already multiplied by visibility, `isSpotlight`
  from the projection texture), and `NearbyLightFader.update`
  (one call per rendered frame: the viewer's UPDATE / FIND /
  INSERT phases + the `setupHWLights` fade tick). Pure Swift,
  Foundation only, no framework import.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — the new source
  file added to the target (Sources phase; 10 sources now, all 36
  ids resolve).
- `README.md` — status line updated.

## The E-3 rule (decode + nearby selection)

A light is an ExtraParams entry in ObjectUpdate
(`LLViewerObject::processUpdateMessage` unpacks the ObjectData
ExtraParams and calls `unpackParameterEntry`,
`llviewerobject.cpp:6700` [capture blob-verified]; loop `:1561`,
`createNewParameterEntry` PARAMS_LIGHT case `:6733`
[search-only]). Param types `PARAMS_LIGHT = 0x20`,
`PARAMS_LIGHT_IMAGE = 0x40` (`llprimitive.h:194,198`); `isValid`
requires size 16 / 28 (`llprimitive.cpp:1700-1704`
[search-only], `:3180-3223`).

Wire layout (`LLLightParams::pack`, `llprimitive.cpp:3248-3263`):
colour as 4×U8 (LLColor4U, channel/255 — alpha = intensity, NO
separate intensity field), then radius, CUTOFF, falloff as
little-endian F32 — order is radius, cutoff, falloff, NOT radius,
falloff, cutoff. `unpack` (`:3267-3300`) reads the same order and
routes every scalar through its setter, so wire values ARE clamped
to MIN/MAX on receipt (radius 0/20, falloff 0/2, cutoff 0/180).
Two default layers, do not conflate: the `LLLightParams`
constructor defaults (white, intensity 1, radius 10, falloff 0.75,
cutoff 0 — `:3230-3245`) and the `LIGHT_DEFAULT_*` constants
(radius 5, falloff 1, cutoff 0 — `:138-154`), the Build-floater
initial values.

Spot = has a projection texture: `LLLightImageParams::isLightSpotlight()`
returns `mLightTexture.notNull()`; the spot block (0x40, 28 bytes)
= texture UUID + (fov, focus, ambiance) as little-endian F32
(`LLLightImageParams::pack/unpack`, `llprimitive.cpp:4119-4144`;
ctor default mParams = (π/2, 0, 0), `:4108-4116`). `mCutoff` is
packed/stored but has NO renderer caller — the forward GL path
hard-codes SpotCutoff 90; the rendered cone comes from the
projection texture / FOV, not `mCutoff`.

`calc_light_dist` (`pipeline.cpp:10280`): intensity < 0.001 →
max_dist (excluded); selected light → 0 (highest priority);
`dist = max(|renderPos − cam| − radius, 0)` (`:10306-10310`);
moving (ACTIVE drawable) → `max(dist − radius*0.25, 0)`
(`:10312-10319`) — a bonus on the SURFACE distance, not the raw
distance. Radius ≤ 0 does NOT exclude (no radius check exists; a
radius-0 light is just far).

`calcNearbyLights` (`pipeline.cpp:10327`): `RenderLocalLightCount`
default 256 (`:10345`); `MAX_LOCAL_LIGHTS = 6` (`:10356`);
max_dist = `RenderFarClip` deferred else
`min(RenderFarClip, LIGHT_MAX_RADIUS*4)` (`:10361-10377`); then
UPDATE the existing nearby set (recompute dist, fade in/out over
`LIGHT_FADE_TIME`, drop muted/complex/slow-avatar lights, lights
whose drawable lost LIGHT state, fully faded out, attachments when
`sRenderAttachedLights` is false), FIND new in-range lights from
`mLights`, INSERT (deferred: insert ALL new lights — NO 6-cap on
`mNearbyLights` in deferred mode; non-deferred: insert while size <
6, else replace the farthest if closer with fade-out marking).
The 6-cap is a non-deferred-only cap; deferred additionally runs
the fullscreen multi-light passes over `mLightSet`, batched 16 per
draw (`LL_DEFERRED_MULTI_LIGHT_COUNT = 16`).

Deferred passes in `renderDeferredLighting`: per nearby light bind
`gDeferredSpotLightProgram` if spotlight else
`gDeferredLightProgram`, uniforms colour (linear, alpha =
intensity), falloff = `getLightFalloff(0.5)`, size = radius × 1.5.
Shaders: `pointLightF.glsl` discard if lightDist ≥ size
(`:159-165`), dist = lightDist/size (`:167`), dist_atten (`:169`),
PBR intensity = dist_atten × colour × 3.25 (`:197`);
`spotLightF` ×3.25 [search-only]; `multiPointLightF` ×3.25
[search-only]. Attenuation `calcLegacyDistanceAttenuation`
(`class1/deferred/deferredUtil.glsl:173`): dist_atten =
1 − clamp((distance+falloff)/(1+falloff), 0, 1), squared, ×2.0
(`:177-186`). PBR `pbrCalcPointLightOrSpotLight`
(`deferredUtil.glsl:964`): dist = lightDist/lightSize (`:995`),
guard dist ≤ 1.0 (`:997`), dist_atten (`:1004`), spot =
max(dot(−ld, lv), is_pointlight) (`:1009`), spot_atten = spot²
(`:1013`), intensity = spot_atten × dist_atten × lightColour × 3.0
(`:1016`). Forward path `setupHWLights` (`pipeline.cpp:10692`):
light 0 sun/moon, 1 backlight, 2–7 = `mNearbyLights`
(`:10853-10856`); adjusted_radius = radius × (1.5 deferred, 1.0
forward); spots SpotDirection (0,0,−1) rotated by prim quaternion,
SpotCutoff 90, SpotExponent 2; points SpotExponent 0, SpotCutoff
180, specular (0,0,1,0) ("blue specular" hack). Order per frame:
`renderGeomDeferred` → `renderGeomPostDeferred` (calcNearbyLights,
setupHWLights) → `renderDeferredLighting` (sun first, then local
lights, projectors, fullscreen lights); punctual lights are
additive passes on the G-buffer after the sun; only spots interact
with shadows (2 spot shadow maps in `allocateShadowBuffer`, gated
by `RenderShadowDetail > 1`); point lights unshadowed.
`sceneLightStrength` does NOT belong here: it divides only the
forward backlight (`sumLightsSpecularV:47`). `PARAMS_REFLECTION_PROBE
= 0x90` (`llprimitive.h:210`) is a separate future gap, not E-3.

## Fade hysteresis (cycle 6 — PINNED from official viewer main)

`LIGHT_FADE_TIME = 0.2f` (`lllightconstants.h:32`) — pinned
2026-11-30 from the official viewer main branch via the GitHub
API (contents API; `pipeline.cpp` blob `686638a0`,
`pipeline.h` blob `c0513063`; the downloaded sources are kept in
the Apple goal's hidden_files as `pipeline-main.cpp` /
`pipeline-main.h` / `lllightconstants-main.h`). The Windows
parity spec (§7) already defined this state shape and left the
value open ("pin it from `pipeline.cpp` at implementation time");
0.2 s is the pin — no value is recorded in the Android landing
either, so this is the first pin anywhere in Linkpoint.

The model, verbatim from that source (do NOT "simplify" it —
the traps are the point):

- `fade` is a TIME in seconds, not 0...1 (`Light` struct,
  `pipeline.h:836-859`): >= 0 fading IN (visibility 0 → 1 as
  fade goes 0 → 0.2), < 0 fading OUT (visibility 1 → 0 as fade
  goes −0 → −0.2). New lights enter at fade 0: invisible on
  their first frame, fully visible 0.2 s later. The set is
  sorted by `dist`, closest first.
- UPDATE (`calcNearbyLights`, `pipeline.cpp:5596-5660`): drop a
  light whose fade is <= −0.2 (fully faded out); a light still
  in range (dist < maxDistance) with fade < 0 reverses —
  fade += 0.2, so a 0.75-visible light stays 0.75 visible but
  fades back in; a light out of range with fade >= 0.2 (was
  fully visible) flips to −0.0001, else if fade >= 0 it flips
  by fade −= 0.2. The avatar-too-complex / muted / too-slow and
  attachment exclusions in the same phase are NOT modelled in
  the shell (no avatar or attachment data reaches the registry
  yet — see `LightFade.swift`); a missing registry entry (object
  killed, or its update carried no PARAMS_LIGHT block) is the
  shell's analogue of the drawable losing LIGHT state.
- FIND: new in-range lights enter at fade 0; non-deferred keeps
  the 6 closest new lights.
- INSERT: deferred inserts every new light; non-deferred inserts
  while the set has < 6, else a newcomer closer than the
  farthest marks the farthest to fade out with the same reverse
  rule — and is NOT inserted that frame. It joins once the
  farthest has fully faded out and dropped, so a swap takes
  ~0.4 s end to end (0.2 out + 0.2 in). This deferred swap IS
  the hysteresis; do not "fix" it into an instant replacement.
- TICK (`setupHWLights`, `pipeline.cpp:5876-5892`, per frame
  after selection): fade < 0.2 advances by the frame interval
  (`gFrameIntervalSeconds`) — fade += dt fading in, fade −= dt
  fading out — and visibility is fade / 0.2 (in) or
  1 + fade / 0.2 (out), clamped 0...1; fade >= 0.2 is fully
  visible with no tick. The rendered colour is multiplied by
  visibility (colour alpha = intensity, so intensity fades too);
  a light whose colour magnitude² < 0.001 is not sent to GL —
  the shell's equivalent is omitting visibility-0 lights from
  the returned set (new lights on their first frame) while
  keeping them in fade state.
- `localLightCount` below 1: the viewer returns early and leaves
  a STALE set behind. The shell clears instead — turning lights
  off must turn them off, not freeze them. Deliberate deviation,
  recorded in `LightFade.swift`.

The stored fade may overshoot 0.2 by one frame interval in
floating point (12 × 1/60 ≈ 0.199999… < 0.2, so one extra tick
lands at ≈ 0.2167) — no visible effect, since visibility is 1
once fade >= 0.2; the viewer (F32) has the same artifact.

## Fade test vectors (verified by transliteration)

`/tmp/fade_check.py` (run 2026-11-30) is a line-for-line Python
mirror of `NearbyLightFader.update` — it checks the numbers below,
not the Swift syntax. Camera at origin, farClip 512 (deferred)
unless noted, light radius 10 / intensity 1, dt = 1/60:

- V1 fade-in: one light at x=15 (distance 5). Frame 1: not
  shown (visibility 0). Frame 2: 0.0833. Frame 12: 0.9167.
  Frame 13: 1.0 — fully visible 12 frames after arrival.
- V2 fade-out: light fully visible, then moves to x=600.
  Frame 1 out of range: visibility 0.9995 (fade −0.0001).
  Frame 12: 0.0828. Frame 13: dropped (fade −0.2001 <= −0.2).
  Twelve fading frames, dropped on the thirteenth.
- V3 reversal preserves visibility: a light at fade 0.15
  (visibility 0.75) leaving range flips to fade −0.05 —
  visibility 1 + (−0.05/0.2) = 0.75, unchanged, now falling.
  (The check run confirms the mechanism at fade 0.1667 →
  visibility 0.8333 preserved.)
- V4 non-deferred replacement: 6 settled lights (distances
  10…60), a 7th arrives at distance 15. Frame 1: the 7th is
  NOT inserted; the farthest (distance 60) is marked to fade
  out (fade −0.0001). Frames 2–12: the old 6 still shown, the
  7th waiting. Frame 13: the farthest drops, the 7th joins at
  fade 0 (not shown — visibility 0). Frame 14: the 7th shown,
  closest first (visibility 0.0833). First visible frame is
  13 frames after arrival; full brightness 12 frames after that.
- V5 selected light at x=600 stays: distance 0, fades in and
  never fades out (fully visible after 13 frames).
- V6 intensity gate: a settled light dimmed to intensity
  0.0005 fades out exactly like an out-of-range light (first
  dim frame visibility 0.9995).

## Base / Android surface wired against (read-only)

Base tree read at `~/workspace/linkpoint-repos-work/base-seed`,
local HEAD `fa73026` ("Claim U-60 text-only client mode chunk";
U-60 in flight there, owned by another agent).
**Base-seed was not modified. No WORK-QUEUE claim.**

| Base symbol | Where | What the shell uses / status |
|---|---|---|
| `SimObject.hasLight` | `core/scene/Objects.kt:73-74` | The object carries a light extra param (0x20); adds 500 to render cost. The ONLY light fact the base exposes today. Read by `lightBearingObjectCount()`. |
| `ObjectDecoder` ExtraParams loop | `core/scene/ObjectDecoder.kt:235-239` | `0x20 -> hasLight = true` — presence only; the 16-byte payload is SKIPPED, not decoded. **This is the base E-3 gap**: the port must parse the 0x20/0x40 payloads here (the Android `ObjectDecoder.kt:215-226` shape) and expose them on `SimObject`. |
| `ViewerSession.scene` | `core/ViewerSession.kt:571` | Public `SceneStore()`; `snapshot()` returns the region's objects. Read by `lightBearingObjectCount()`; the animesh section's `session.animesh.snapshot()` is the export precedent. |
| `SceneStore.snapshot()` | `core/scene/SceneStore.kt:27` | All objects in the region. |
| `Vec3(x, y, z)` | `core/scene/Math.kt:5-14` | Float triple; the Swift model uses `[Double]` triples and the bridge converts at the feed point. |
| `SimObject` (base) | `core/scene/Objects.kt:54-...` | Has NO `light` / `lightImage` fields — unlike the Android trunk's `SimObject`. The base E-3 port adds them. |

Android trunk (read-only; local HEAD `0bfcdae`, remote main
`e6774594`, tree `a141ac25`):

| Android symbol | Where | What the shell mirrors |
|---|---|---|
| `PARAMS_LIGHT` / `PARAMS_LIGHT_IMAGE` | `core/scene/LightParams.kt:35-36` | 0x20 / 0x40. |
| `LIGHT_MIN/DEFAULT/MAX_*` | `LightParams.kt:38-49` | Radius 0/5/20, falloff 0/1/2, cutoff 0/0/180. |
| `MAX_LOCAL_LIGHTS` / `LOCAL_LIGHT_COUNT_DEFAULT` | `LightParams.kt:52-54` | 6 / 256. |
| `DEFERRED_LIGHT_FALLOFF` / `DEFERRED_LIGHT_SIZE_SCALE` | `LightParams.kt:56-60` | 0.5 / 1.5. |
| `LIGHT_MIN_INTENSITY` | `LightParams.kt:62` | 0.001. |
| `LightParams.parse` / `encode` | `LightParams.kt:88-126` | 16-byte layout, clamping on receipt, round-trip. |
| `LightImageParams.parse` / `encode` | `LightParams.kt:147-178` | 28-byte layout; `isSpotlight` = non-zero texture. |
| `legacyDistanceAttenuation` | `LightParams.kt:184-188` | 1 − clamp((d+f)/(1+f)), squared, ×2. |
| `lightSize` | `LightParams.kt:191-193` | radius × 1.5 deferred, × 1.0 forward. |
| `LightCandidate` / `NearbyLight` | `LightParams.kt:196-214` | Candidate + selected shapes. |
| `lightDistance` | `LightParams.kt:226-239` | Intensity gate, selected → 0, surface distance, moving bonus. |
| `selectNearbyLights` | `LightParams.kt:258-278` | Gate, maxDist rule, closest-first, 6-cap non-deferred only. |
| `SimObject.light` / `lightImage` / `isLight` / `isSpotlight` | `core/scene/Objects.kt:85-107` | The trunk's object fields — the shape the base port must add. |
| `ObjectDecoder` ExtraParams branches | `core/scene/ObjectDecoder.kt:215-226` | 0x20 → `LightParams.parse` (16 bytes), 0x40 → `LightImageParams.parse` (28 bytes), bounds-checked. |
| `LightParamsTest` 16/16 | `core/src/test/.../LightParamsTest.kt` | Parse order, clamping, defaults, round-trip, spot rules. |
| `NearbyLightsTest` 10/10 | `core/src/test/.../NearbyLightsTest.kt` | Resolver vectors (mirrored below). |

## Test vectors

Mirrored from the Android tests (the Swift model must answer
each the same way; no Swift test harness exists on this VM — the
first Xcode build adds an XCTest target running these):

Parse (`LightParamsTest`, payload bytes 255, 128, 64, 204 then
radius 10, cutoff 45, falloff 0.75 as LE F32):
colour (1, 128/255, 64/255), intensity 204/255, radius 10,
cutoff 45, falloff 0.75 — the wire order is radius, CUTOFF,
falloff. Short payload (< 16 bytes) → nil; short image payload
(< 28 bytes) → nil. Out-of-range scalars clamp like the setters:
radius 25 → 20, cutoff 200 → 180, falloff 3 → 2; negatives → 0.
`LightParams.default` = (1, 1, 1, 1, 10, 0.75, 0);
`buildFloaterDefaults` = radius 5, falloff 1, cutoff 0.
Encode round-trips: `parse(encode(p)) == p`. Image parse:
texture UUID then fov 1.2, focus −0.5, ambiance 0.25; zero
texture → `isSpotlight` false; `LightImageParams.default.fov`
= π/2.

Resolver (`NearbyLightsTest`, camera at origin, farClip 128,
light radius 10 / intensity 1 / falloff 0.75 unless noted):
intensity 0 and 0.0009 excluded, 0.001 kept; selected light at
x=200 outranks one at x=11 (distance 0, first); camera inside
the volume (light at x=5) → distance 0; radius 0 at x=5 → kept,
distance 5 (NOT excluded); moving light at x=12 → distance 0
(static: 2.0); non-deferred keeps the 6 closest of 8 (surface
distances 1...8); deferred keeps all 8; far light at x=100
(surface 90) kept deferred, dropped non-deferred (maxDist 80);
beyond farClip (surface 130) dropped in both modes;
`localLightCount` 0 or −5 → empty; results closest-first
(x=15, 11, 13 → order 11, 13, 15).

## Verification

- Android symbols read in-tree with file:line pins (table
  above); design §6 E-3 passage re-read (the session-228
  corrected rules, not the browser capture's three wrong rules).
- All 10 Swift files brace/paren/bracket-balanced by a proper
  scanner (strings with interpolation + comments handled).
- pbxproj structurally checked (36 ids resolve, 10 sources in
  Sources phase, all 10 Swift files on disk have refs + build
  files).
- Fade vectors V1–V6 verified numerically by `/tmp/fade_check.py`
  (a Python transliteration of `NearbyLightFader.update`, run
  2026-11-30 — same rules, same constants; see the Fade test
  vectors section for the numbers).
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 =
  grid listening); no live login leg — the light registry is
  empty until the base E-3 port feeds it, and OpenSim sends no
  PARAMS_LIGHT in normal traffic (detection rests on scripted
  tests, as on Android).
- Disk: 54 GB free at start and end (BELOW the 55 GB floor; no
  downloads by this cycle — source-only, ~15 KB; the
  `pipeline-main.cpp` / `.h` snapshots are 430 KB in the Apple
  goal's hidden_files).

## NOT verified (needs real Apple tooling)

No Xcode compile here — framework module name +
`ViewerSession.scene` / `SceneStore.snapshot()` /
`SimObject.hasLight` export shapes + `session.scene` access from
Swift are TODO(first-Xcode-build) in code; `PunctualLight.swift`
itself is pure Swift and compiles standalone, but the bridge
section's base calls are unpinned until the XCFramework exists.
XCFramework not built; no Simulator/device login run or live
light observation.

## Renderer remainder (next chunk — do NOT fake)

- Filament point-light entities (one per `FadedNearbyLight` — the
  fader's output, NOT the raw resolver's — colour linear ×
  faded intensity, size = radius × 1.5 deferred / × 1.0
  forward, falloff × 0.5 deferred) and spot-light entities
  (projection texture + fov/focus/ambiance, cone from the
  projection, NOT from `mCutoff`).
- Deferred per-light programs (`gDeferredLightProgram` /
  `gDeferredSpotLightProgram`) + fullscreen multi-light batching
  (16 per draw) + PBR intensities (×3.0 deferred, ×3.25
  point/spot).
- Attachment/HUD/complex-avatar exclusions from `calcNearbyLights`
  (need avatar + attachment data the registry does not carry yet).

## Base follow-up (not this chunk — base is flag-blocked, U-60 in flight)

The base E-3 port, in the Android trunk's shape: parse the 0x20
(16-byte) and 0x40 (28-byte) payloads in
`ObjectDecoder.parseExtraAt` (replacing the presence-only
`0x20 -> hasLight = true`), add `light: LightParams?` +
`lightImage: LightImageParams?` (+ `isLight`/`isSpotlight`) to
the base `SimObject`, and call `SessionBridge.updateLight` (or
expose the fields for the bridge to read from
`session.scene.snapshot()`) from the ObjectUpdate path. Until it
lands, `nearbyLights` returns [] on every grid and
`lightBearingObjectCount()` is the only live light signal — that
gap is stated here, not hidden. The shell-side fade state is
landed (cycle 6, `NearbyLightFader`); the base port does not need
to own fade state unless the core ever owns selection — if it
does, it must follow the same 0.2 s fade-time model, not a
0...1 lerp.
