# Linkpoint Viewer for Apple platforms

[![Latest release](https://img.shields.io/github/v/release/Kaleaon/Linkpoint-Apple?label=latest%20release)](https://github.com/Kaleaon/Linkpoint-Apple/releases/latest)

Linkpoint — a viewer for Second Life and OpenSimulator — built as a
unified native Apple codebase targeting **iOS 17+**, **macOS 14+**, and
**visionOS 2.0+** over the shared `Kaleaon/linkpoint-base` protocol core.
All three platforms share the SwiftUI shell, Metal renderer, voice/audio
coordinators, and XR camera seam (`ImmersiveSpace` + ARKit/RealityKit
head tracking on visionOS, desktop keyboard/mouse input and window chrome
on macOS, and touch/gamepad/Appetize simulator packaging on iOS).

<!-- LATEST-RELEASE:START -->
**Current release:** Automated TestFlight & GitHub Release pipeline ready (`.github/workflows/release.yml`, triggered on `v*` tags); awaiting first tagged release · [Releases](https://github.com/Kaleaon/Linkpoint-Apple/releases)
<!-- LATEST-RELEASE:END -->

This is a **founding repo** (created 2026-11-25). The first app code
landed Nov 30, 2026 (mirror cycle 1): the SwiftUI login screen
over linkpoint-base — see `docs/LOGIN-IOS.md`. Since then: the U-58
animesh shell-side piece (mirror cycle 2, `docs/ANIMESH-IOS.md`),
the E-1 sun/moon light piece (mirror cycle 3, `docs/E1-SUN-MOON-LIGHT-IOS.md`),
and the U-59 macro automation piece (mirror cycle 4,
`docs/MACRO-IOS.md` — automation-script file store + `/lua` console
UI over the base macro DSL), the E-3 punctual-lights piece
(mirror cycle 5, `docs/E3-PUNCTUAL-LIGHTS-IOS.md` — light-params
model + nearby-light resolver + session-bridge registry over the
Android E-3 decode), and the E-3 fade-hysteresis piece (mirror
cycle 6 — `NearbyLightFader`, the viewer's `LIGHT_FADE_TIME` 0.2 s
fade model, the first fade implementation in any Linkpoint shell;
no Filament light entity yet), and the voice-gate piece (mirror
cycle 6 — `VoiceAvailability.fromFeatures` mirror + session-bridge
voice-availability state surfaced in the connected view, over base
`5569886f`; a gate status, not a call — no voice engine installed
yet; see `docs/VOICE-GATE-IOS.md`), and the GPU texture memory
eviction piece (mirror cycle 8 — `TextureEviction` policy mirror +
`GpuTextureStore` accounting + `didReceiveMemoryWarning` trigger,
over the Android trunk `158606e0`; no Filament texture exists yet;
see `docs/GPU-TEXTURE-EVICTION-IOS.md`), and the U-61 camera presets
piece (mirror cycle 9 — `CameraPresetValue` mirror + resolve math +
preset picker + per-account `# linkpoint-camera-presets v1` file +
live-camera drive + LEAP `getCamera` read-out, over base `fe95aaba`;
mirror cycle 11 added the camera floater — zoom + FoV sliders as
preset editors, current-pose readout, mode row — in
`CameraView.swift`; see `docs/CAMERA-PRESETS-IOS.md`), and the mesh
LOD policy piece (mirror cycle 13 — `MeshLod` resolver + `MeshLodStore`
fetcher/selection shape + session-bridge wiring, over the Android
trunk `122e8a05`; the Filament mesh-LOD switch is the renderer
remainder; see `docs/MESH-LOD-IOS.md`), and the LOD UI piece
(mirror cycle 14 — Settings LOD section + debug overlay component
over the cycle-13 piece, from `lod-ui-spec.md`; the overlay is not
attached to a live 3D view yet and selection does not exist, so it
shows "No selection" and "—" until the renderer feeds a snapshot;
see `docs/LOD-UI-IOS.md`), and the retry-teleport race-hardening
piece (mirror cycle 15 — pure-Swift epoch-guard model +
`TeleportSessionStore` with guarded fail and synchronous
disconnected retry, bridge stamps on `teleportHome` /
`teleportToLandmark`, over base/Android `37e6d3af`; no live teleport
session observed yet — the core `teleportSession` StateFlow is a
first-Xcode-build pin; see `docs/TELEPORT-SESSION-IOS.md`), and the
teleport progress UI piece (mirror cycle 17 — `TeleportProgressView`
sheet: trunk phase display + destination + elapsed + retry gated to
FAILED + cancel / dismiss, `refreshTeleportSession` converter over
remote linkpoint-base main `b23b359b` — the core flow exists there,
the s236 epoch guard does not; COMPLETED 500 ms auto-clear is the
trunk's decided literal, FAILED / CANCELLED auto-clear stays OPEN;
landmark retry pending, no orbit controls; see
`docs/TELEPORT-UI-IOS.md`), and the U-62 voice-moderation piece
(mirror cycle 18 — moderation menu UI over
`VoiceModeration.isNearbyChatModerator` + the four cap verbs,
self-mute banner + PTT cut, trust-rank badge in the menu header,
voice-processing settings UI (echo / AGC / noise 0..4, defaults
1/1/4, per-account v1 file) over base `17c9be78`; the engine APM
is U-32's half, no live moderation leg — OpenSim has no
moderation cap; see `docs/VOICE-MODERATION-IOS.md`), and the E-3
Filament light-entity piece (mirror cycle 19 —
`FilamentLightSpec` + calibrated candela + spot cone + 256-cap
resolver + `FilamentLightSync` applied-spec reconcile with
point↔spot destroy+recreate and fade-visibility intensity-only
updates, over the Android trunk `022cacfc`; the spec + sync
decision exist, the Filament view's real `LightManager` calls
are the remaining renderer piece; the shell registry stays empty
until the base E-3 port lands; see
`docs/E3-FILAMENT-LIGHTS-IOS.md`), and the U-64 in-viewer account
creation piece (mirror cycles 20 + 26 — `AccountCreationBridge` now
a thin shell over the landed core `JoinFlow` (remote main
`0f915818`): core URL constants incl. the now-pinned forgot-password
URL, core system-grid gate, core bridge parse with D64.3 blank/empty
refusal, extras ignored, query/fragment stripped, case-insensitive
scheme; `WKWebView` join sheet with ToS / T&C / Privacy sheets +
LINKS row on the login screen gated to Linden system grids +
FORGOT PASSWORD? opening externally via openURL + credential
prefill into the login form; no-log password discipline, no
Registration API client; no live join leg — Joe-gated; see
`docs/ACCOUNT-CREATION-IOS.md`), and the U-67 recording-consent
privacy-flag piece (mirror cycle 22 — `RecordingConsent` polarity
mapping + per-account `# linkpoint-recording-consent v1` file +
Privacy sheet with the "Don't include me in other people's
recordings" toggle (default OFF, stored consent defaults TRUE) +
once-per-login push seam + nearby ride-home row + opted-out count
+ capture-mode grey-shape rule (mute-list HIDDEN first, never
self, name tag suppressed in capture only, bubbles stay), over the
Windows session-178 spec; the push + nearby seams are labelled
`.pendingBase` / empty until B8.17 lands the core half — no live
push faked, no live recording leg, U-73 capture does not exist
yet; see `docs/RECORDING-CONSENT-IOS.md`), and the U-68 movement
prediction + remote interpolation piece (mirror cycle 23 —
`MotionInterpolation` pure-Swift model: the five viewer-named
settings with shipped defaults (VelocityInterpolate 1,
PingInterpolate 0, InterpolationTime 3, InterpolationPhaseOut 1,
RegionCrossingInterpolationTime 1), the intended mapping (taper
from 1 s, stop at 3 s — never the shipped viewers' crossed
assignment), the predict / ping-advance / phase-boundary /
scope-guard formulas verified against the spec's §10 goldens,
the M3 per-account file shape with no file written in M2, and the
visible-but-disabled MOTION SMOOTHING sub-section in Settings ·
4030 GRAPHICS with the honest line "Motion smoothing arrives with
the 3D view (M3)." + the one-tick-per-frame seam reporting
`.pendingBase` until the U-68 base claim lands; no engine-side
prediction, no sim-side toggle send (gated on packet-capture
verification), no snapshot buffer, no own-movement prediction —
own avatar stays server-echo-only, ever; see
`docs/MOTION-INTERPOLATION-IOS.md`), and the U-63 i18n piece
(mirror cycle 24 — the 346-key inventory as
`Localizable.xcstrings`, generated from the pinned core commit
never hand-transcribed, en/fr/ja complete with variable parity,
plus 4 shell-owned picker keys; the Language sheet with the
System-default / English / Français / 日本語 picker + the
share-with-scripts toggle over the core `LanguagePreference`
(`# linkpoint-language-preference v1`, per-account file) +
`LanguageResolver` (Aurora ladder) + the `UpdateAgentLanguage`
POST on login / preference change + the EXT-8308 purge flag,
over base `b72d1104`; the 41 core-routed emission sites (33
distinct keys) mapped to their iOS surfaces — the 13 teleport
keys surface in `TeleportProgressView`, the other 20 keys await
a notice banner + error displays; fr/ja are the core's
hand-written first-pass, consumed verbatim; no live POST leg —
the Agni/Aditi leg is Joe-gated (OpenSim 0.9.3.0 DOES offer
the cap once requested — K-LANG-3; the old "does not" line was
a request gap); see `docs/I18N-IOS.md`), and
the LANGUAGE section spec piece (mirror cycle 27 — the
cycle-24 sheet becomes a staged-Apply section: its own Apply
button, write-then-update, live switch with no restart via
`.environment(\.locale)` at the root, the pre-login rule with
a Language entry on the login screen and a pending value when
nothing is remembered, the purge flag surviving until the
next login, the `language` capabilities key, `{name}`
substitution shell-side; the public-only flip re-POST was
already covered in cycle 24 and is verified, not duplicated;
see `docs/LANGUAGE-SECTION-IOS.md`), and the
E-3 spot-shadows piece (mirror cycle 25 — `SpotShadow` pure-Swift
resolver: the viewer's 2 spot shadow maps gated by
`RenderShadowDetail` ≥ 2, winners by projected pixel area at the
doubly-offset point, ties keep input order; the
`FilamentLightSpec.radius` field + the sync's rebuild-on-flip with
applied-shadow state; the global shadow-detail setting (default 2,
`UserDefaults`) with the live Shadow Detail sheet (0 None / 1
Sun/Moon / 2 Sun/Moon + Projectors, level 1 enables the sun's
4-split shadow map — mirror cycle 40, E-7, see
`docs/E7-SUN-SHADOWS-IOS.md`); the ≤ 2 winners ride the create action as
`castsShadow`, the prim/terrain cast flips wait for the Filament
world view, and slot changes snap — the viewer's
`PROJECTOR_SHADOW_FADE` cross-fade has no Filament analogue; see
`docs/SPOT-SHADOWS-IOS.md`), and the
U-69 asset-streaming STREAMING-half piece (mirror cycle 28 — the
pure-Swift priority model: virtual size as the ordering key, boost
classes ON_DEMAND > AVATAR > UI > WORLD, discard levels, frame-budget
pump arithmetic, on-demand cap 1 of the texture gate's 2, M3 pill
count, 10 s staleness, the `StreamingSnapshot` shape mirroring the
proposed `lp_streaming_json`; the Diagnostics STREAMING card
([NET-03-STRM]) + Settings NETWORK and Cache pointer rows in one
Asset Streaming sheet, read-only in M2 with the budget + on-demand
rows NOT CONNECTED and no rate / ETA / percentage anywhere; the
bridge's `requestStreamingTick()` / `fetchTextureNow(_:)` seams
return `.pendingBase` / `.unsupported` because the core has no
priority surface yet; the header draft now carries the U-69
streaming section as proposed-only, landed by a sibling cycle-28
agent mid-cycle — the spec's "0 stream hits" pin is stale; the LOD
half is NOT this piece, it landed in cycles 13/14; see
`docs/ASSET-STREAMING-IOS.md`), and the E-3 spot-projector
piece (mirror cycle 29 — `SpotProjector` pure-Swift resolver:
the viewer's `setupSpotLight` frustum as origin + orthonormal
basis + tan(fov/2) + aspect with `projectToTc`, the focus ramp,
diffuse edge fade and ambient radial falloff, the Filament
cone-range / scale / range guards verbatim, over the Android
trunk `5831c426`; `FilamentLightSpec` gains `colorA` and
`lightFalloff`; the prefetch seam in `syncFilamentLights` calls
a provider closure per textured spot (residency only, nil
retries next sync) and remembers resident widths for the
material pass; the material-side `postLighting` term + bound-
projector selection + spot-entity suppression LANDED in mirror
cycle 31 (`ProjectorMaterialBinding` bind +
`selectBoundProjector` + `FilamentLightSync.sync(suppressedLocalId:)`,
over the trunk's session 246, Android `1840ac32` — the term itself
is the shared compiled `.filamat` set, so there is no iOS copy of
the `.mat` source; see `docs/SPOT-PROJECTOR-MATERIAL-IOS.md`); the
s238/s241 pipeline / llvovolume pins are struck, no line numbers cited;
see `docs/SPOT-PROJECTOR-IOS.md`), and the E-4 water-fog piece
(mirror cycle 32 — `WaterFog` pure-Swift resolver:
camera-under-water detection, the modified density
(fogMod, BUG-233797/233798), waterFogKS, and
`getWaterFogViewNoClip` in world space, over the Android
trunk `06997212`; the per-frame refog bind
(`WaterFogBinding`, the `Materials.refog` analogue — the
five fog uniforms pushed into blend + masked-lit instances
only, opaque lit/terrain/prim get none, viewer-faithfully)
refreshed in `syncFilamentLights` with the live eye, plus
the `updateWaterSettings` feed point for the base EEP
water-settings port; the fog term itself is the shared
compiled `.filamat` set, so there is no iOS copy of the
`.mat` source; the gUnderWaterProgram surface variant +
PBR glint LANDED in mirror cycle 37 (`WaterGlint` pure-Swift
resolver: the ×2 blurMultiplier bind, the probe-mip level,
WATER_SPECULAR, the distance-flattened punctual normal, the GGX
`pbrPunctual` reference, over the Android trunk `95f6a0fc`;
`WaterGlintBinding` — the three glint uniforms in bind order —
plus `WaterUnderwaterBinding` — the 7 underwater uniforms in
declaration order — plus the eye-crossing swap flag
`waterUnderwater`, refreshed in `syncFilamentLights` with the live
eye and the scene light when wired, cleared with the lights; the
binds stay unbound (nil) until the scene light is wired, and the
view must push them only once the rebuilt shared `.filamat` set
declares them — see `docs/WATER-GLINT-IOS.md`), and the U-65 Omnifilter +
CmdLine shell-side piece (mirror cycle 30 —
`OmnifilterPreferences` + `CmdLinePreferences` model mirrors
with per-account UserDefaults stores and `toBase()` /
`init(base:)` mappings, the `OmnifilterSettingsView` editor
sheet (rule list + one-rule editor + rule-set manager +
filter log + notecard import/export) with the Chat Commands
tab (CmdLine master toggle + the 20 shipped words), the
`ChatComposer` pipeline (trim → `/lua` macro first → the core's
`sendChatLine`, channel 0; UI in `ChatScreenView` / `WorldChatBar`) wired through the bridge, over
linkpoint-base `679aebeb`; the core runs all matching and all
dispatch — the shell never re-implements either; see
`docs/OMNIFILTER-IOS.md`), and the U-66 Director shell-side piece
(mirror cycle 33 — `DirectorTrackValue` / `DirectorKeyframeValue`
model mirror + Catmull-Rom sampler + playback machine + the
`linkpoint-director` v1 per-account file store + the timeline sheet
(keyframe chips + playhead, playback controls, capture from the live
camera, track settings, recorder seam) + session-bridge wiring, over
linkpoint-base `63b2ca34`; the Swift player drives the live camera
through `updateCameraState` until the `lp_director_*` C-ABI verbs
land — no encoder in this build, the lock resolver has no scene yet
so locked segments play free, and path drawing / format bars /
rule-of-thirds overlay need the 3D view; see
`docs/DIRECTOR-IOS.md`), and the automated bug/log reporting
shell-side piece (mirror cycle 35 — Swift mirror of the core
diagnostics package over linkpoint-base `1acf07fd9`: `BugReport`
schema v1 + `ReportRedactor` + 300-line log buffer +
`DiagnosticsReporter` with the on-device `bug-reports/` queue,
uncaught-exception + signal handlers installed first in
`SessionBridge.init()`, flush after launch/login, the "Bug reports"
sheet with the auto-send toggle default ON + endpoint override; the
Vercel endpoint is NOT deployed yet, so reports queue on-device and
no live leg can complete until it lands; see
`docs/BUG-REPORTING-IOS.md`), plus the post-crash "Send bug report"
popup on the login screen (mirror cycle 84 — Android PR #20
`474f28cf`: `GitHubBugReportBuilder` + `LoginCrashPromptLogic` +
`CrashDetectedDialog` sheet with the pre-filled GitHub issue flow
against `Kaleaon/Linkpoint-Apple`, persisted reviewed/sent lists,
fsynced crash capture + synchronous unacknowledged-crash id; see
`docs/DIAGNOSTICS-POPUP-IOS.md`), and the layout packs + theme support
shell-side piece (mirror cycle 35 — Swift mirror of the Android
`4c7ea6f7` theme piece, catalogue grown to 8 layout packs × 30 colour
packs = 240 combinations by mirror cycle 80 from Android `9caf359c`,
`ColorContrast` WCAG enforcement + `LinkpointScheme` /
`LinkpointExtraColors` builders transliterated exactly, the "Theme &
Layout" picker sheet (layout tiles with wireframe previews + colour
rows with token swatches, family filter) on the login and connected
screens, per-account `appearance.txt` persistence, the theme applied
live through the SwiftUI environment; the full navigation shells
(dock / rail / pivot in the world view) arrive with the renderer, and
the status-bar polarity wiring is still open; see
`docs/LAYOUT-PACKS-IOS.md`), and the script-dialog shell-side piece
(mirror cycle 37 — `ScriptDialog` model + `ScriptDialogReply`
payload + cap-25 `ScriptDialogQueue` + `ScriptDialogView` sheet
(oldest first, wire-order button grid, text field + Submit for text
boxes, Ignore dismisses silently), over the Android trunk
`da6e1b062` and the base's already-landed decode + offers routing;
the wire numbers pinned here are the template's Low 190 / Low 191 —
the trunk's 430/431 is wrong, see F393.1 in
`docs/MIRROR-CYCLE-37.md` — and text-box replies wait on the base
verb that does not exist yet, so they stay queued as
`.pendingCoreVerb`, never claimed sent; see
`docs/SCRIPT-DIALOGS-IOS.md`), and the U-79 live minimap +
waypoints shell-side piece (mirror cycle 44 — `Minimap` pure-Swift
model + geometry (zoom spans 64/128/256, north-up projection, edge
clamping, bearings, direction words, the one waypoint slot) +
`WaypointStore` per-account `waypoint.txt` file + `MinimapView`
strip (touch-first, 1 s poll while visible, ROTATE and TELEPORT TO
WAYPOINT shown disabled) + the bridge's `refreshMinimap()` snapshot
over the core's region + nearby + friends flows with arrival < 4 m
clearing the waypoint + the text-mode MARKERS section; the 3D-view
corner overlay, tile images, party markers and ping pins are
specified-not-built; see `docs/MINIMAP-IOS.md`), and the E-5
glow/bloom shell-side piece (mirror cycle 45 — `Glow` pure-Swift
model + `resolveGlowBloom` (RenderGlow defaults, 512-clamped
buffer, 4 blur passes, threshold 1.0, ADD) + `GlowPreferences`
global `linkpoint.glowOn` key (interim, scope UNDECIDED per
O-LOD-UI-4) + `GlowSettingsView` sheet + the bridge's `syncGlow()`
(ToneMapping.LINEAR + bloom options + post-processing gate on the
~1/s environment cadence); no Filament world view exists yet, so
the published state is the sync's decision, not a rendered bloom;
see `docs/GLOW-BLOOM-IOS.md`). It is a scaffold: it has never been
compiled (no Xcode exists on the Linux VM), and the world view is
still to come.

## Building & Testing

> **Contributor & agent setup:** See [`AGENTS.md`](AGENTS.md) for full local CI parity rules, and enable the versioned Git hooks once after cloning:
>
> ```sh
> sh scripts/install-hooks.sh
> sh scripts/local-ci-check.sh
> ```

### 1. Pure-Swift Core & Unit Tests (SwiftPM)

All pure-Swift shell, geometry, rendering-policy, camera, XR, voice, SLurl, streaming-cache, App Store update, L$ payment validation, and diagnostics modules compile and run unit tests via Swift Package Manager on both macOS and Linux:

```bash
swift build
swift test
```

### 2. Full iOS Simulator & Device App Builds (Xcode 16+)

Building the full `Linkpoint.app` requires Xcode 16+, JDK 17 (for Gradle / Kotlin/Native), and `Kaleaon/linkpoint-base` at the exact 40-character commit SHA pinned in [`linkpoint-base.rev`](linkpoint-base.rev):

```bash
# 1. Build linkpoint_base.xcframework at the pinned linkpoint-base.rev commit.
#    Default: simulator-only (ios-arm64-simulator) for fast local Appetize builds.
#    With no sibling checkout, this shallow-fetches the pinned commit into build-appetize/linkpoint-base.
sh scripts/build-linkpoint-base-xcframework.sh

#    Dual-slice (ios-arm64 + ios-arm64-simulator) for physical iOS devices & Release builds:
sh scripts/build-linkpoint-base-xcframework.sh --with-device

# Or point at an existing sibling checkout (verified against linkpoint-base.rev):
sh scripts/build-linkpoint-base-xcframework.sh ../linkpoint-base
sh scripts/build-linkpoint-base-xcframework.sh --with-device ../linkpoint-base

# For local cross-repo development against an unpinned ../linkpoint-base commit:
LINKPOINT_BASE_ALLOW_UNPINNED=1 sh scripts/build-linkpoint-base-xcframework.sh ../linkpoint-base
# (You can also test a specific upstream commit or ref with LINKPOINT_BASE_REF=<sha-or-ref>.)

# 2. Build and package simulator Linkpoint.app into build-appetize/Linkpoint.appetize.zip and verify it
#    (clean build into build-appetize/DerivedData by default)
sh scripts/package-appetize.sh
sh scripts/verify-appetize-zip.sh build-appetize/Linkpoint.appetize.zip app.linkpoint.viewer

# 3. Run app-hosted iOS Simulator unit & integration tests (LinkpointTests)
#    To reuse Linkpoint.app without recompiling it, pass the same simulator
#    destination and DerivedData path to both package-appetize.sh and xcodebuild test:
DERIVED_DATA_PATH=build-appetize/DerivedData \
CLEAN_DERIVED_DATA=0 \
XCODE_DESTINATION="platform=iOS Simulator,name=iPhone 16" \
  sh scripts/package-appetize.sh ../linkpoint-base

xcodebuild test \
  -project Linkpoint/Linkpoint.xcodeproj \
  -scheme Linkpoint \
  -configuration Debug \
  -sdk iphonesimulator \
  -destination "platform=iOS Simulator,name=iPhone 16" \
  -derivedDataPath build-appetize/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES

# 4. Build unsigned iphoneos Release binary and verify Mach-O platform 2 (iOS device) + arm64
xcodebuild build \
  -project Linkpoint/Linkpoint.xcodeproj \
  -scheme Linkpoint \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build-device/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
sh scripts/verify-device-app.sh build-device/DerivedData/Build/Products/Release-iphoneos/Linkpoint.app app.linkpoint.viewer
```

`scripts/package-appetize.sh` accepts three optional environment variables (keeping clean local defaults when unset):

- `DERIVED_DATA_PATH`: Xcode DerivedData path (default: `build-appetize/DerivedData`).
- `CLEAN_DERIVED_DATA`: set to `0` to keep an existing `DerivedData` directory for incremental builds (default: `1`, clean build).
- `XCODE_DESTINATION`: `xcodebuild -destination` value (default: `generic/platform=iOS Simulator`).

### 3. Tagged Releases (TestFlight & GitHub Releases)

Pushing a version tag matching `v*` (or running `.github/workflows/release.yml` via `workflow_dispatch`) builds the dual-slice `linkpoint_base.xcframework` from `linkpoint-base.rev`, imports signing credentials into a temporary keychain (removed in an `always()` cleanup step), runs `xcodebuild archive` and `xcodebuild -exportArchive`, verifies the `.ipa` with `scripts/verify-device-app.sh`, uploads to TestFlight via App Store Connect API keys, and publishes a GitHub Release. Configure the following GitHub Actions secrets before tagging a release: `APPLE_CERT_P12_BASE64`, `APPLE_CERT_PASSWORD`, `APPLE_PROVISIONING_PROFILE_BASE64`, `APPLE_TEAM_ID`, `APP_STORE_CONNECT_API_KEY_ID`, `APP_STORE_CONNECT_API_ISSUER_ID`, and `APP_STORE_CONNECT_API_PRIVATE_KEY_BASE64`.

## Stack — settled Nov 28, 2026

At Joe's direction the shared-core question is settled family-wide by
`Kaleaon/linkpoint-base`:

- **Core:** linkpoint-base (Kotlin Multiplatform), consumed as native
  iOS frameworks (`iosArm64`, `iosSimulatorArm64`). The protocol core
  is shared with every other platform instead of re-implemented in
  Swift — it is the only Linkpoint code verified against a real grid,
  and sharing it is what keeps behaviour identical across platforms.
- **Shell:** native **Swift + SwiftUI** — Apple's own fastest stack,
  compiled to native machine code. The shell is where platform
  fidelity and feel live, and it stays fully native.
- **Renderer:** Filament on Metal — the same renderer as Android,
  pinned at 1.81.0 (material version 81); see
  docs/FILAMENT-1.81-IOS.md.
- **Performance:** the base is called at network rate, never per
  frame; see linkpoint-base `docs/PERFORMANCE.md`. Voice is WebRTC
  (caps signalling). visionOS remains in view, where Apple's own
  frameworks (ARKit, RealityKit) are the XR path and favour this
  native shell.
- Linden Lab's Third-Party Viewer policy applies: honest viewer
  identity/channel strings, encrypted credential storage.

## Mirror status

Cross-platform mirror legs land here per cycle; the record lives in
`docs/MIRROR-CYCLE-*.md` and the Apple goal's `STATE.md`.

- **Cycle 140 (Dec 4, 2026):** Inventory favourites + filter tabs
  landed — `InventoryFilterTab` (All / ★ Favourites / Textures /
  Objects / Wearables / Sound & Anim / Scripts / Other, pc asset
  numbers verbatim), `filterVisibleEntries` (the pc tree
  transform for the flat snapshot — folders survive only on a
  kept item's path), and `InventoryFavourites` (per-account
  UserDefaults store, pc v1 serialised format, fail-open load),
  with a scrolling pill tab row, a "★ " prefix on starred rows,
  and a Favourite row in the item action sheet — mirroring
  linkpoint-pc `be19cf5b` slice 3 (`Inventory.kt`). No Xcode
  compile on this VM — Apple proof pending. See
  `docs/INVENTORY-FAVOURITES-IOS.md`.
- **Cycle 141 (Dec 4, 2026):** Minimap range rings + camera wedge
  landed — `MinimapRangeRing` + `minimapRangeRings` (Whisper 10 /
  Chat 20 / Shout 96 m as-shipped, pc values verbatim — corrected
  to 100 m by cycle 146, see below), `rangeRingRadiusPx`,
  `visibleRangeRings` (a ring larger than the span is not drawn),
  `cameraBearingDegrees` (bearing is −yaw), `bearingPoint` and
  `cameraWedgePoints` (±30°), with a RINGS toggle (default on)
  and white ring circles + a yellow camera wedge on the strip —
  mirroring linkpoint-pc `be19cf5b` slice 4 (`Minimap.kt`). The
  wedge draws only when a camera yaw exists; no verified heading
  source yet, so `cameraYawRadians` stays nil and no wedge
  draws (same gap as ROTATE). The 96-vs-100 question is
  resolved by cycle 146: Firestorm's source pins the shout
  range at 100 m (`lfsimfeaturehandler.cpp`, ref 847bfc54),
  so the Shout ring is now 100 m — see cycle 146 below. No
  Xcode compile on this VM — Apple proof pending. See
  `docs/MINIMAP-RANGE-RINGS-IOS.md`.

- **Cycle 142 (Dec 4, 2026):** Adaptive quality (DeltaFPS)
  landed — `AdaptiveQualityController` in
  `AdaptiveQuality.swift` (LOW_FPS 24, HIGH_FPS 55, 6 low samples
  to drop, 20 high to restore, 10-sample cooldown, MIN_LEVEL 0 —
  pc values verbatim), an opt-in `adaptiveQualityEnabled`
  preference (default off, same trunk key), an "Adaptive quality"
  Toggle in Graphics & Quality with a status line, and the
  FPS-feed seam (`SessionBridge.feedAdaptiveFpsSample`) — mirroring
  linkpoint-pc `be19cf5b` slice 5 (`PcRenderOptimization.kt`).
  The sampler stays unwired: the Metal world view does not exist
  yet, so no frame-rate samples arrive and the level stays at the
  user's preset — no rate is guessed. The ceiling is stored
  separately from the applied preset, so an adaptive step can
  never ratchet it down across sessions (the Windows leg's
  ceiling-erosion flag — fixed here, not copied). No Xcode
  compile on this VM — Apple proof pending. See
  `docs/ADAPTIVE-QUALITY-IOS.md`.

- **Cycle 143 (Dec 4, 2026):** WinUI 3 shell bootstrap — VERIFY-ONLY,
  no Swift changes. The pc target `9c58556e` (WinUI 3 hello-world,
  +550/−0, 16 files) was verified from the remote: its commit
  message claims a Strings/en catalogue via PRI, and the catalogue
  files do pre-exist in the tree — but they were NOT added by this
  commit (same blob shas in the parent tree), and the PRI lookup in
  `MainWindow.xaml.cpp` is untested code that guesses between two
  resource ids with a hardcoded "Login" fallback. Its CI is RED
  (winui-ci run `47439887394`, step 5 build failure — Windows leg
  owns the diagnosis), so no WinUI pattern is copied. On iOS all
  three bootstrap pieces already exist and are pinned: the app
  entry (`LinkpointApp.swift`, one `WindowGroup`, `scenePhase`
  observed), the strings catalogue (`Localizable.xcstrings`, 350
  keys including all 16 `login.*` keys, in the pbxproj) — but the
  login screen does NOT read it (`LoginView.swift` uses zero
  `String(localized:)`, and the catalogue values differ in case
  from the literals, so wiring it is a real chunk with a
  value-alignment decision, owed not landed) — and the CI route
  (Appetize workflow; last green run 50 on `a20d55b3`, Dec 1, but
  the last five runs have all failed, the latest two at the
  SwiftPM unit-test step, so the shell has not been re-proven
  green at the current head). No Xcode compile on this VM —
  Apple proof pending. See `docs/WINUI-BOOTSTRAP-IOS.md`.

- **Cycle 144 (Dec 4, 2026):** Whole-UI font scaling
  landed — `UiFontScale` in `UiFontScale.swift` (pure
  `scaledSize`, the `.linkpointFont(_:)` SwiftUI token, and
  the UIKit tree walk with original-size capture), with the
  login screen (all 18 font sites) and the connected
  session header now reading the shell text scale —
  mirroring linkpoint-pc `be19cf5b` slice 6
  (`PcUiFontScale`). Goldens match the pc: 12 pt Large →
  15, Extra Large → 18, System → 12; repeated switches
  never compound and System restores exactly. This is an
  explicit user scale, not Dynamic Type as the mechanism —
  Dynamic Type still applies on top of it through
  `UIFontMetrics`. The scale already persisted per account
  (cycle 43 file store), so no second store was created;
  no visible string changed. The UIKit walk has no live
  font host yet (only a web view and the world surface),
  so it is vectors-only until one lands. No Xcode
  compile on this VM — Apple proof pending. See
  `docs/FONT-SCALING-IOS.md`.

- **Cycle 145 (Dec 4, 2026):** O4 panel migrations + PANELS
  launcher landed — the LAST slice of the linkpoint-pc
  `be19cf5b` bundle. `migratedIds` grows by the 14 O4 pass-2
  ids (profile, groups, transactions, search, inventory,
  mute_list, area_search, blacklist, animation_override, poser,
  photo_tools, material_editor, automation, text_mode); the
  docked header row gains a SwiftUI `Menu("PANELS")` — the iOS
  form of the pc's top-left "PANELS ▾" button — listing every
  migrated panel with a builder, "Close \<title\>" while open,
  toggling on tap; a closed migrated panel's home is now the
  launcher (`.launcher` in `DockedPanelHome`); and `mute_list`
  defaults to FLOATING so `openPanel` can raise it instead of
  no-op'ing. Inventory is a launcher panel, not a strip slot;
  `asset_upload` stays in the MORE · LEGACY strip. No Xcode
  compile on this VM — Apple proof pending. See
  `docs/PANELS-LAUNCHER-IOS.md`.

- **Cycle 146 (Dec 4, 2026):** Minimap Shout ring 96 → 100 m
  — the 96-vs-100 question from cycle 141, resolved from the
  Firestorm source: `LFSimFeatureHandler` defaults the shout
  range to 100 m (`lfsimfeaturehandler.cpp:39-41, :105-107,
  :263-265`, ref 847bfc54) and the Firestorm minimap draws its
  Shout ring from `shoutRange()` (`llnetmap.cpp:892-894`), so
  the pc's as-shipped 96 was wrong and the ring is 100 m in
  this shell now. One constant changed
  (`minimapRangeRings`, `Minimap.swift`); no geometry, toggle,
  wedge, or paint change. The value is sim-advertised — a
  region may advertise a different `shout-range` via
  SimFeatures — and wiring a live feed is a later chunk. No
  Xcode compile on this VM — Apple proof pending. See
  `docs/MINIMAP-RANGE-RINGS-IOS.md` (D141.1) and
  `docs/MIRROR-CYCLE-146.md`.

- **Cycle 157 (Dec 5, 2026):** Android design D206 port (W1)
  mirrored — warn/sec2/info lifted together on 7 palettes so
  warn-on-surf2 reaches >= 4.55:1, plus the D127 aero/solarpunk
  pri escapes (pri darkened, onpri white; pri-vs-bg 4.89 / 5.01).
  25 token values in `Palettes.swift`, regenerated
  programmatically from Android `d8dc1da7` and verified
  token-for-token; keys and palette ids unchanged. `onwarn` is
  not expressible on iOS either (no palette carries it — same
  gap as Android). No Xcode compile on this VM — Apple proof
  pending. See `docs/D206-PALETTES-IOS.md` and
  `docs/MIRROR-CYCLE-157.md`.

- **Cycle 152 (Dec 4, 2026):** Android D219 canonical layout
  display names mirrored — the LCARS pack is now shown as "LCARS"
  (was "Sweep Console") and the Rule & Rail pack as "Art Deco"
  (was "Rule & Rail"); keys (`lcars`, `rule_rail`) are unchanged,
  as are Terminal / Metro / the other four pack names. "Pip-Boy"
  is the design repo's 10th layout pack (key `pipboy`, D159) and
  is in neither the Android nor the iOS 8-pack table, so there is
  no iOS Pip-Boy rename — a recorded parity gap. The diagnostics
  markdown surface was checked against Android's shipped
  `toMarkdown` (d2b69dcf): iOS `markdown(for:)` is a different,
  smaller SCHEMA-V1 export with no 3D scene section and pins no
  never-emitted heading, so nothing changed there. No Xcode
  compile on this VM — Apple proof pending. See
  `docs/MIRROR-CYCLE-152.md`.

- **Cycle 151 (Dec 4, 2026):** Android CI #65 fix mirrored —
  a "Gestures" button on the connected view opens a Gestures
  sheet (inventory gestures with Play through the core's v2
  player; the iOS translation of Android's GESTURES HUD chip,
  since this shell has no world view or chip strip yet), and
  the bug-report file sanitizer now collapses runs of `_` to
  one, matching Android's `sanitizeFileToken`. The
  procedural-pose factoring rule and the "All Objects: N" /
  "Face N:" diagnostics headings land as spec only — no
  avatar rig or scene-diagnostics surface exists yet. No
  Xcode compile on this VM — Apple proof pending. See
  `docs/GESTURES-IOS.md` and `docs/MIRROR-CYCLE-151.md`.

- **Cycle 139 (Dec 4, 2026):** Chat modernisation landed —
  @mentions (`MentionDetector` in `ChatModernisation.swift`: whole-
  token, case-insensitive, `@`-prefixed or bare, longest-form
  first), per-group snooze (Catznip 1h / 8h / indefinite,
  persisted per account in the `group-snooze` file, `[snoozed]`
  tag on the Groups list row + Snooze menu in the session
  header), and torn-off IM as a detached sheet
  (`DetachedConversationSheet` + `TornOffConversations`
  registry, sending through the base's `sendInstantMessage`) —
  mirroring linkpoint-pc `be19cf5b` slice 2 (`ChatModern.kt`).
  The sheet's host is the Messages view, which does not exist
  on iOS yet; tap-to-open-profile waits on the resident-profile
  view for the same reason. No Xcode compile on this VM — Apple
  proof pending. See `docs/CHAT-MODERNISATION-IOS.md`.

- **Cycle 137 (Dec 4, 2026):** O3 login + G-D1 diagnostics
  landed — saved login profiles (`LoginProfile.swift`: name +
  grid + start, never a password; picker + Save/Remove above
  the avatar-name row in `LoginView.swift`) with the LOGIN ·
  4010 screen code and the 480pt centred-column cap (the login
  IS fullscreen on iOS by form factor), Aditi/Kitely grid chips
  verified-already (`SessionBridge.grids` has carried all four
  since an earlier cycle), and the Diagnostics header surface
  (`DiagnosticsSummary.swift` + the Diagnostics button/sheet in
  `ConnectedView`), mirroring linkpoint-pc `e044a841`. The O2
  docked window is N/A on iOS single-window (recorded in the
  doc). No Xcode compile on this VM — Apple proof pending. See
  `docs/O3-LOGIN-DIAGNOSTICS-IOS.md`.

- **Cycle 133 (Dec 4, 2026):** Slerp .anim rotation
  interpolation landed — `AnimSlerp.slerp` (shortest arc,
  nlerp fallback at dot > 1 − 1e-6) mirrors Android `8b9d7f38`'s
  `KeyframeAnim.slerpQuat`, so .anim rotation keys interpolate
  at constant angular velocity like the official viewer's
  `LLKeyframeMotion`; `sampleRotation` + `blendRotations` are
  the seam the .anim player lands on. The Director keeps its
  own nlerp (camera-path default). No Xcode compile on this VM
  — Apple proof pending. See `docs/ANIM-SLERP-IOS.md`.

- **Cycle 132 (Dec 4, 2026):** Tone-mapping / refraction-pass
  post-processing fix landed — the refraction View runs
  post-processing OFF (`RefractionPassEngine.setPostProcessingEnabled`
  called with `false` in `RefractionPass.init`, mirroring Android
  `6d1e7a7f`'s `view.isPostProcessingEnabled = false`), so the
  half-res refraction sample carries no ACES_LEGACY grade or FXAA
  and matches the main view's linear pipeline; the mono pass and
  both stereo eye passes inherit it. No Xcode compile on this VM —
  Apple proof pending. See `docs/TONE-MAPPING-REFRACTION-IOS.md`.

- **Cycle 131 (Dec 4, 2026):** O5 layout-pack switcher landed —
  `switchPack` + per-pack persistence (`fromPropertiesForPack` +
  merge-save) + the header quick-switcher (Zen toggle + layout-pack
  menu Picker) in `Linkpoint/DockedSessionWindow.swift`, the
  `fromPropertiesForPack` model delta in
  `Linkpoint/LayoutModel.swift`, and the one-handler wiring in
  `Linkpoint/LinkpointApp.swift` (`DockedSessionHost` observes
  `appearanceLayoutKey`; the tabbed window stays theme-only). No
  Xcode compile on this VM — Apple proof pending. See
  `docs/O5-LAYOUT-PACK-SWITCHER-IOS.md`.

- **Cycle 126 (Dec 4, 2026):** O2 follow-up — the docked-layout
  Settings checkbox (T125.1) and the shell wiring (T125.4,
  O122.2 carried) landed: `Linkpoint/DockedLayoutSettingsView.swift`
  (SwiftUI Toggle over `layout.docked.enabled`, trunk label +
  next-login effect) and `Linkpoint/LinkpointApp.swift`
  (`DockedSessionHost` shows `DockedSessionView` when the flag
  is on, the tabbed `ConnectedView` when it is off; 12 panel
  builders wired, chat.im deliberately unwired). No Xcode
  compile on this VM — Apple proof pending. See
  `docs/O2-DOCKED-SESSION-WINDOW-IOS.md`.

- **Cycle 125 (Dec 4, 2026):** O2 docked session window landed —
  `Linkpoint/DockedSessionWindow.swift` (SwiftUI adapter over the
  O1 model: docked root, floating panels as sheets, MORE · LEGACY
  list, Chat LOCAL/IM/GROUP modes, Zen, persistence under the
  same O1 §7 keys) + the O2 model delta in
  `Linkpoint/LayoutModel.swift` (`fromProperties` gates the loaded
  float rect on open, V-O2-9), mirroring linkpoint-pc `ee11e998`.
  Floating panels are sheets (one at a time — iOS presents one
  sheet; the bridge shows all dialogs at once). No Xcode compile
  on this VM — Apple proof pending. See
  `docs/O2-DOCKED-SESSION-WINDOW-IOS.md`.

- **Cycle 123 (Dec 4, 2026):** Gamepad controller mapping visualizer
  landed — `Linkpoint/GamepadMappingView.swift` (SwiftUI diagram:
  tap a button to rebind, preset picker, restore) + the gamepad
  model in `Linkpoint/WorldInput.swift` (SL_STANDARD /
  SL_CAMERA_ORBIT presets, 16-button catalog, rebind/unbind,
  `leftStickMode` serialize round-trip), mirroring Linkpoint-Android
  `738b1860`. Defaults corrected to SL_STANDARD (D-pad movement +
  LT/RT zoom). Live GCController binding is the follow-up; no Xcode
  compile on this VM — Apple proof pending. See
  `docs/GAMEPAD-VISUALIZER-IOS.md`.

- **Cycle 122 (Dec 3, 2026):** O1 layout-model core landed —
  `Linkpoint/LayoutModel.swift` (dock/panel/pack-geometry model,
  Zen, persistence, unobstructed-fraction math), mirroring
  linkpoint-pc `6347fa00`. Measured default fraction 0.558 (the
  0.85 budget shortfall is Joe/design's call, G-O1-2). No Xcode
  compile on this VM — Apple proof pending. See
  `docs/O1-LAYOUT-MODEL-IOS.md`.

## Shared assets this repo builds on

- **Design authority:** `Kaleaon/linkpoint-design` — the layout packs and
  the Ktheme palette set (app-neutral JSON schema), the logo and its
  geometry/colour-role spec. Apple screens consume the same tokens; no
  per-platform design fork.
- **Reference implementation:** `Kaleaon/Linkpoint-Android` — the new
  version's trunk (Kotlin/Compose/Filament), proven against OpenSim; its
  behaviour specs and test vectors are this repo's starting reference.
- **Protocol truth:** the `secondlife_*` skills library
  (`Kaleaon/secondlife-skills`) and, behind it, the official viewer's
  `message_template.msg` and capability behaviour — features are taken
  from the official viewer / Firestorm / Alchemy / Kokua as specs and
  implemented fresh, never ported from C++.

## Sibling projects

- `Kaleaon/linkpoint-base` — the shared core every platform builds on
- `Kaleaon/Linkpoint-Android` — Linkpoint Viewer for Android (the trunk)
- `Kaleaon/linkpoint-mac` — Linkpoint Viewer for macOS
- `Kaleaon/linkpoint-pc` — Linkpoint Viewer for Windows
- `Kaleaon/linkpoint-linux` — Linkpoint Viewer for Linux
- `Kaleaon/linkpoint-design` — design authority
- `Kaleaon/React-Linkpoint` — React/TypeScript web companion
- `Kaleaon/Linkpoint` — the earlier umbrella repo

## Licence

MIT — see `LICENSE`. Second Life is a trademark of Linden Lab; this
project is not affiliated with or endorsed by Linden Lab.
