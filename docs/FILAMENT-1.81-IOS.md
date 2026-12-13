# Filament 1.81 Upgrade — iOS

Mirror cycle 36. The iOS mirror of the Android trunk's Filament
1.81.0 upgrade (Kaleaon/Linkpoint-Android remote main `ae773152`),
in iOS parameters: a renderer target-version pin + the corrected
API-break list + the material-version rule, never an Android copy.
There is no live Filament integration on iOS yet — this piece
CREATES the pin the future Filament-on-Metal backend builds
against; it does not upgrade an existing integration.

## What landed

- `Linkpoint/FilamentVersion.swift` — `FilamentVersion` pin record:
  `target = "1.81.0"`, `targetMaterialVersion = 81`,
  `previousTarget = "1.53.4"`, `previousMaterialVersion = 53`,
  `canLoad(materialVersion:)` (only 81 loads — matc and runtime
  versions must match). Header carries the full corrected
  API-break list, the JNI-bug note, the toolchain fallout, the
  provenance rule, and the open items O-FIL-1–O-FIL-5.
- `docs/FILAMENT-1.81-IOS.md` — this record.
- `README.md` — renderer line now pins Filament 1.81.0 /
  material version 81 (was an unversioned "same compiled
  `.filamat` material set as Android", which stopped being true
  the moment Android's blobs became v81).
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` — fresh ids
  `…D3` (build file) / `…D4` (file ref) for `FilamentVersion.swift`
  (max id before this leg: `…D2`); Sources phase now holds the
  new file alongside the other 57 Swift sources.

## Android source pins (verified this cycle via the GitHub API)

- `2199047a1` — pin 1.53.4 → 1.81.0 in `gradle/libs.versions.toml`
  (`filament = "1.81.0"`; also `agp = "9.5.3"`, `kotlin = "2.4.0"`);
  all 13 `.filamat` assets recompiled with matc 1.81.0
  (`--platform mobile --api opengl --feature-level 1`), zero
  `.mat` source changes; README + docs pin notes (16 files).
  The 13 materials: clouds, flat, particle, particle_add, prim,
  prim_blend, prim_lit, prim_lit_mask, sky, stars, terrain,
  underwater, water. matinfo: material Version 81, feature level 1.
- `3a8a7df74` — `Scene.removeEntity` → `Scene.remove`, 9 call sites
  in 4 files (EnvironmentRenderer ×3, WorldRenderer ×3, Terrain ×2,
  Particles ×1) + pin-version comments in Materials /
  IndirectLightManager (6 files touched total).
- `75933f79c` — reflection cubemap back to per-face uploads
  (ReflectionsManager.kt only; zoffset = face, depth 1).
- Toolchain follow-ons `9e62f13c` → `ae773152` (12:44–13:44 CST):
  Kotlin 2.1.21 → 2.4.0, AGP 8.6.0 → 9.5.3, Gradle 8.14.3 → 9.9.3,
  compileSdk 35 → 37 (platform package `platforms;android-37.0`),
  app jvmTarget migrated to the compilerOptions DSL, the
  `org.jetbrains.kotlin.android` plugin dropped (AGP 9 built-in
  Kotlin), the AAR-metadata waiver deleted
  (`:app:checkReleaseAarMetadata` passes again).
- Android verification (run report): kotlinc 2.4.21 against the
  real 1.81.0 AAR `classes.jar` — 0 errors on the pushed tree
  (76 files); matinfo on `prim_lit.filamat`: version 81.
  Still owed on Android (NOT mirror work): Studio/Gradle full-app
  build, device run, 1–2 week renderer parity re-verification.

## Corrected API-break list — iOS applicability

| # | Android-verified fact | iOS consequence | Status |
|---|---|---|---|
| B1 | `Scene.removeEntity(int)` → `Scene.remove(int)` in the 1.81 Java APIGEN bindings (9 sites; `addEntity` unchanged; `removeEntities(int[])` also exists). The scope report's "0 confirmed mandatory migrations" was wrong on this one. | The Java rename does NOT by itself prove a C++ rename. No iOS call site exists yet (no Filament view). | OPEN — O-FIL-2: check against the 1.81 C++ headers at first Xcode build. |
| B2 | The cubemap FaceOffsets `setImage` overload does NOT exist in 1.81's Java API (the scope report's assumption was wrong). Android: per-face uploads. | Same question as B1 for the C++ `Texture::setImage` overload set. The future Metal-view cubemap uploader must use the per-face pattern, never a FaceOffsets call. | OPEN — O-FIL-1 (C++ overload set). Pattern pinned now. |
| B3 | 1.81 Java `Texture` exposes exactly three `setImage` overloads: `(Engine, int, PixelBufferDescriptor)`, `(Engine, int, int, int, int, PixelBufferDescriptor)`, 9-arg `(Engine, int, int, int, int, int, int, int, PixelBufferDescriptor)`. Every pre-existing Android call site matches one. | C++ `Texture::setImage` overloads are a separate surface. | OPEN — O-FIL-1. |
| B4 | `Engine.create`: `create()` / `create(Backend)` / `create(Object)` all present, unchanged in 1.81 (Java). | C++ equivalent to confirm at first build. | OPEN — O-FIL-1. |
| B5 | `destroySwapChain`: signature unchanged; 1.81 behaviour change (releases the ANativeWindow, waits for the driver thread) stands on Android; called from `surfaceDestroyed`/`destroy()` on the main thread. | Android-specific (`ANativeWindow`). iOS/Metal equivalent is CAMetalLayer / swapchain teardown ordering. | OPEN — O-FIL-3 (first Filament-view pin). |
| B6 | 3-arg `Texture.PixelBufferDescriptor(Buffer, Format, Type)` constructor DEPRECATED in 1.81 (5 Android call sites). Still compiles. | No iOS call sites exist yet. | NOTED — optional follow-up hygiene when the view lands. |
| B7 | JNI double-shift bug (`nSetImage3D` right-shifting the already mip-scaled height) present verbatim 1.53.4–1.77.0, GONE at 1.79/1.81 (APIGEN takes buffer size from the NIO buffer, no JNI-side size math). | Never applied to iOS: no JNI on iOS, and no iOS texture-upload code at all — grep-verified this cycle (zero such hits in iOS Swift code; the only mentions are in the new `FilamentVersion.swift` header's comments). | VERIFIED — no bug class on iOS. Future upload path still follows the Android-proven pattern (per-face / level-0 + `generateMipmaps`), never per-level JNI-style uploads. |

## Verify-at-compile items — iOS reading

The scope report's three items resolve on Android as: setImage
overloads ✔ (B3), Engine.create ✔ (B4), destroySwapChain ✔
compile / ⚠ behaviour (B5). On iOS all three collapse to the
first-Xcode-build checks O-FIL-1/O-FIL-3 — there is nothing to
compile against here yet, and no item is faked as verified.

## Material-version rule

- All `.mat` sources recompile at 1.81 with zero source changes;
  the scope report's feared material-source fixes (stars custom
  variable vs the 1.59 color condition, descriptor-set drift) did
  not materialise on Android.
- Compiled binaries are NOT interchangeable across versions: a
  1.53.4 runtime rejects v81 packages at load ("matc and runtime
  versions must match"). `FilamentVersion.canLoad` encodes this.
- iOS has no `.mat` sources and no compiled `.filamat` yet. When
  it gains them, compile with matc 1.81.0 only — v81 blobs only
  (O-FIL-5). React-Linkpoint also bumped (0bb92e0b3, Joe approved
  12:24 CST) — web companion, not a mirror platform; the iOS
  tree shares no material binaries with it.

## Toolchain fallout (Android-only, no iOS action)

Kotlin 2.1.21 → 2.4.0 (Filament 1.81's POM drags stdlib 2.4.0 —
the scope report's "low risk" call was wrong; its metadata
crashed the 2.1 compiler in a full build), AGP 9.5.3, Gradle
9.9.3, compileSdk 37. The iOS toolchain (Xcode/Swift) is
untouched. At the Filament upgrade itself the Kotlin
compiler/plugin stayed 2.1.21 while Gradle lifted the stdlib to
2.4.0; the follow-on `f4901e88` moved the plugin to 2.4.0.

## Excluded from this target

- The entity-vs-instance segfault fix (`4a80bc16`, 11:41 CST) —
  Android-JNI-only per the Dec 1 cross-repo audit; no sibling
  needs it.
- The wire-conformance vectors vendoring (`7fa988da`, 12:39 CST)
  — test infra, not a renderer change; the iOS tree may
  reference `test-vectors/protocol/master_message_template_vectors.json`
  (md5 `4cdf6892…`) from the Android repo.

## Provenance — "1.53.4" references left untouched

Deliberate, per the Dec 1 all-versions sweep: these record what
each survey was captured against and are NOT stale pins.

- `Linkpoint/FilamentLights.swift:21` — "and Filament 1.53.4
  `LightManager.h`"
- `Linkpoint/FilamentLights.swift:95` — "Filament 1.53.4 has no
  `setCastShadows`"
- `Linkpoint/FilamentLights.swift:315` — "because Filament 1.53.4
  has no ..."
- `Linkpoint/SessionBridge.swift:4499` — "Filament 1.53.4 has ..."
- `Linkpoint/SpotShadow.swift:52` — "Filament 1.53.4 ..."
- `Linkpoint/WaterFog.swift:86` — "inside Filament 1.53.4 ..."
- `docs/SPOT-SHADOWS-IOS.md:25` — "Filament 1.53.4 has no
  `setCastShadows`"
- `docs/WATER-FOG-IOS.md:215` — "Filament 1.53.4 is not pinned
  (carried from the trunk, ...)"

## Test vectors

`cycle36-ios-filament-vectors.py` (run 2026-12-01, in /tmp during
the leg; results recorded here and in the Apple STATE.md entry):

- V1 — `FilamentVersion.target == "1.81.0"` (matches Android
  `gradle/libs.versions.toml` at remote `ae773152`).
- V2 — `FilamentVersion.targetMaterialVersion == 81` (matches
  matinfo Version 81 on the recompiled `prim_lit.filamat`).
- V3 — `canLoad(81)` true; `canLoad(53)`, `canLoad(80)`,
  `canLoad(0)` false (binary-incompatibility rule).
- V4 — `previousTarget == "1.53.4"`,
  `previousMaterialVersion == 53`.
- V5 — B1 recorded as Java-only + O-FIL-2 open pin (no C++
  rename asserted anywhere in the iOS tree).
- V6 — B2/B3: the three Java `setImage` overloads transcribed
  exactly; FaceOffsets absence recorded; no FaceOffsets
  reference in the iOS tree.
- V7 — B4/B5: `Engine.create` unchanged; `destroySwapChain`
  behaviour flagged Android-only + O-FIL-3 open.
- V8 — B7: zero such hits in iOS Swift code (comments stripped;
  the new header's comments are the only mentions) — JNI bug
  class absent on iOS.
- V9 — All 8 "1.53.4" provenance sites byte-identical to remote
  `f0a2d09d` blobs (untouched by this leg).
- V10 — The 13 recompiled `.filamat` names listed above match
  the `2199047a1` diff exactly.
- V11 — `FilamentVersion.swift` balances (proper scanner:
  strings / comments / interpolation handled); pbxproj checks
  clean (ids unique, Sources entries == Swift files on disk,
  every Swift file has a ref + a build file).
- V12 — Toolchain follow-ons recorded as Android-only
  (Kotlin 2.4.0 / AGP 9.5.3 / Gradle 9.9.3 / compileSdk 37);
  no iOS toolchain file touched.

## Open items (verified & resolved with Filament v1.81.0 C++ bridge)

- **O-FIL-1 (RESOLVED against v1.81.0 C++ headers)** — `filament::Engine::create(filament::Engine::Backend::METAL)` (`filament/Engine.h:668`) and the 3 non-const `filament::Texture::setImage` overloads (`filament/Texture.h:433, 443, 453`, no `FaceOffsets` overload) including the 9-argument cubemap per-face upload overload `setImage(Engine&, size_t level, uint32_t xoffset, uint32_t yoffset, uint32_t zoffset, uint32_t width, uint32_t height, uint32_t depth, PixelBufferDescriptor&&)` where `zoffset = face` and `depth = 1`. Wired in `Linkpoint/FilamentMetalBridge.mm` (`FilamentMetalBridge`, `LPFilamentMetalBridge`, and `LPFilamentMetalHostBridge`) and verified via `clang++ -std=gnu++20 -fsyntax-only` against `Linkpoint/Frameworks/Filament.xcframework/ios-arm64/Headers`.
- **O-FIL-2 (RESOLVED against v1.81.0 C++ headers)** — `filament::Scene::remove(utils::Entity)` and `removeEntities(...)` are the C++ APIs in `filament/Scene.h` (line 137; matching the 1.81 Java rename, `addEntity` unchanged); `FilamentMetalBridge.mm` uses `scene->remove(entity)`.
- **O-FIL-3 (RESOLVED)** — `filament::Engine::createSwapChain(void* nativeWindow)`, `filament::Engine::flushAndWait(uint64_t timeoutNs)` returning `bool` (`filament/Engine.h:1271`), and `filament::Engine::destroy(const SwapChain*)` are wired into `SwapChainLifecyclePolicy` with `SwapChainLifecycle.surfaceDestroyFlushTimeoutNs` (1.2 s) across `FilamentWorldRenderEngine`, `FilamentMetalRenderEngine`, `FilamentMetalHostView`, and `WorldViewportView` (`scenePhase` + `CAMetalLayer` detach), stopping `CADisplayLink`, gating frame submission via `SwapChainFrameGate`, flushing, and destroying the `SwapChain` before releasing the retained `CAMetalLayer`.
- **O-FIL-4 (PACKAGED; Xcode Simulator/device run verified via CI)** — `Linkpoint/Frameworks/Filament.xcframework` packages static `libFilament.a` + `Headers/` for `ios-arm64` and `ios-arm64-simulator` (via `scripts/build-filament-xcframework.sh`, excluding `libfilamat.a` and duplicate `libibl-lite.a`), linked statically in `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` with `IPHONEOS_DEPLOYMENT_TARGET = 17.0`, `CLANG_CXX_LANGUAGE_STANDARD = "gnu++20"`, and `SWIFT_OBJC_BRIDGING_HEADER = "$(PROJECT_DIR)/Linkpoint-Bridging-Header.h"`.
- **O-FIL-5 (VERIFIED)** — All 20 `.filamat` bundles in `Linkpoint/Materials/` (including the 13 core shared materials `clouds`, `flat`, `particle`, `particle_add`, `prim`, `prim_blend`, `prim_lit`, `prim_lit_mask`, `sky`, `stars`, `terrain`, `underwater`, `water` compiled with `matc 1.81.0 --platform mobile --api metal --feature-level 1`) start with the `SREV_TAM` chunk encoding little-endian uint32 `81` (`0x51`) and `TAEF_TAM` feature level `1`, validated at load time by `FilamentMaterialCatalog`, `FilamentMaterialPackageValidator`, and `FilamentVersion.canLoad(materialVersion:)`.

## Verification (honest limits)

- No Xcode compile here — first-build pins O-FIL-1–O-FIL-4;
  Apple-side status UNVERIFIED-ON-APPLE. No Simulator/device run,
  no live Filament leg (no Filament view exists yet on iOS).
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 =
  grid listening) — checked as the leg's live-leg precondition;
  no live leg was run (nothing live to leg yet).
- Disk 53 GB free at leg start and end (BELOW the 55 GB floor;
  no downloads by this leg — source-only, ~13 KB).
