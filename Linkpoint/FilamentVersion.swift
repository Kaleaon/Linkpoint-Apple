// Linkpoint for iOS — Filament renderer target version (mirror cycle 36).
//
// Swift-side pin of the Filament version the iOS renderer targets,
// mirroring the Android trunk's Filament 1.81.0 upgrade
// (Kaleaon/Linkpoint-Android remote main ae773152: 2199047a1 pin
// 1.53.4 -> 1.81.0 in gradle/libs.versions.toml + all 13 .filamat
// recompiled with matc 1.81.0, zero source changes; 3a8a7df74
// Scene.removeEntity -> Scene.remove, 9 call sites; 75933f79c
// reflection cubemap back to per-face uploads; toolchain follow-ons
// 9e62f13c -> ae773152: Kotlin 2.4.0, AGP 9.5.3, Gradle 9.9.3,
// compileSdk 37. Run report:
// ~/workspace/linkpoint-android-review/filament-upgrade-run.md.)
//
// This file is the pin only — no Filament world view exists yet
// (renderer-pending; see docs/E3-FILAMENT-LIGHTS-IOS.md and the
// FilamentLights.swift header). The Filament-on-Metal world view
// consumes these constants when it lands and owns the real
// Engine / Scene / Texture calls. There is NO live Filament
// integration on iOS yet, so there is no pin to "bump" here —
// this file CREATES the pin the future Metal backend builds
// against. Do not present it as an upgrade of an existing
// integration.
//
// MATERIAL-VERSION RULE (verified on Android, run report
// §Materials): matc and runtime versions must match. A 1.53.4
// runtime rejects version-81 packages at load; a 1.81 runtime
// rejects version-53 packages. `canLoad(materialVersion:)`
// encodes exactly that: only material version 81 loads under
// the pinned target.
//
// CORRECTED API-BREAK LIST (Android-verified facts; iOS
// applicability is per item — the Java/APIGEN facts do NOT by
// themselves prove anything about the native C++ API):
// - Scene.removeEntity(int) -> Scene.remove(int) in the 1.81 Java
//   APIGEN bindings (9 Android call sites: EnvironmentRenderer x3,
//   WorldRenderer x3, Terrain x2, Particles x1; addEntity
//   unchanged; removeEntities(int[]) also exists). Whether the
//   native C++ Scene API renamed the same way is UNVERIFIED —
//   check against the 1.81 C++ headers at first Xcode build
//   (O-FIL-2).
// - The cubemap FaceOffsets setImage overload does NOT exist in
//   1.81's Java API (the scope report's assumption was wrong).
//   Android went back to per-face uploads (zoffset = face,
//   depth 1). The 1.81 Java Texture exposes exactly three
//   setImage overloads: (Engine, int, PixelBufferDescriptor),
//   (Engine, int, int, int, int, PixelBufferDescriptor), and the
//   9-arg (Engine, int, int, int, int, int, int, int,
//   PixelBufferDescriptor). The C++ Texture::setImage overload
//   set is a separate surface — verify against the 1.81 C++
//   headers at first Xcode build (O-FIL-1).
// - Engine.create: create() / create(Backend) / create(Object)
//   all present, unchanged in 1.81 (Java). C++ equivalent is a
//   first-build check (O-FIL-1).
// - destroySwapChain: signature unchanged; the 1.81 behaviour
//   change (releases the ANativeWindow, waits for the driver
//   thread) is Android-specific. The iOS/Metal equivalent —
//   CAMetalLayer / swapchain teardown ordering — is a
//   first-Filament-view pin (O-FIL-3).
// - The 3-arg Texture.PixelBufferDescriptor(Buffer, Format, Type)
//   constructor is DEPRECATED in 1.81 (5 Android call sites).
//   Still compiles; migrating is optional follow-up hygiene.
//   No iOS call sites exist yet.
// - The JNI double-shift bug (nSetImage3D right-shifting the
//   already mip-scaled height, 1.53.4-1.77.0) is GONE at
//   1.79/1.81: APIGEN takes the buffer size from the NIO buffer
//   and does no JNI-side size math. It never applied to iOS —
//   there is no JNI on iOS and no iOS texture-upload code at all
//   (grep-verified this cycle: zero such hits in iOS Swift code —
//   the only mentions are in this header's comments). The future
//   Metal-view upload path must still be written per-face /
//   level-0 + generateMipmaps per the Android-proven pattern,
//   never per-level JNI-style uploads (there is no JNI to call).
//
// TOOLCHAIN FALLOUT (Android-only, no iOS action): Kotlin
// 2.1.21 -> 2.4.0 (Filament 1.81's POM drags stdlib 2.4.0; the
// scope report's "low risk" call was wrong — its metadata
// crashed the 2.1 compiler in a full build), AGP 8.6.0 -> 9.5.3,
// Gradle 8.14.3 -> 9.9.3, compileSdk 35 -> 37 (platform package
// platforms;android-37.0; the AAR-metadata waiver is deleted and
// :app:checkReleaseAarMetadata passes again). The iOS toolchain
// (Xcode/Swift) is untouched by this upgrade.
//
// PROVENANCE — do NOT "fix" these: the descriptive "1.53.4"
// references in FilamentLights.swift (:21, :93, :298),
// SessionBridge.swift (:4183), SpotShadow.swift (:52),
// WaterFog.swift (:86), docs/SPOT-SHADOWS-IOS.md (:25) and
// docs/WATER-FOG-IOS.md (:215) record what those surveys were
// captured against. They are not pins and not stale.
//
// OPEN ITEMS — verified against Filament 1.81.0 C++ headers:
// - O-FIL-1 (VERIFIED): Engine::create(Backend::METAL) (Engine.h:668);
//   Texture::setImage exposes 3 non-const overloads (Texture.h:433, 443,
//   453) with no FaceOffsets overload — FilamentMetalBridge.mm uses
//   level-0 + generateMipmaps for 2D textures and 9-arg per-face
//   setImage(zoffset=face, depth=1) for cubemaps.
// - O-FIL-2 (VERIFIED): C++ Scene::remove(utils::Entity) (Scene.h:137).
// - O-FIL-3 (VERIFIED): SwapChainLifecyclePolicy + FilamentMetalBridge.mm
//   flushAndWait -> Engine::destroy(swapChain) -> release CAMetalLayer ->
//   destroy resources -> Engine::destroy(&engine) in strict reverse order.
// - O-FIL-4: First Xcode build on Apple hardware (CI macos-15 runner).
// - O-FIL-5 (VERIFIED): All 13 shared .mat sources compiled with matc
//   1.81.0 (--platform mobile --api metal --feature-level 1) into v81
//   .filamat bundles in Linkpoint/Materials/.
// See docs/FILAMENT-1.81-IOS.md.

/// Pinned Filament target for the iOS renderer (future Metal backend).
enum FilamentVersion {
    /// Pinned Filament release. Android: `filament = "1.81.0"` in
    /// `gradle/libs.versions.toml` (remote ae773152).
    static let target = "1.81.0"

    /// Material package version matc 1.81.0 emits (matinfo: Version 81,
    /// feature level 1). All 13 Android .filamat assets are v81.
    static let targetMaterialVersion = 81

    /// Previous pinned release (superseded by this upgrade).
    static let previousTarget = "1.53.4"

    /// Material package version matc 1.53.4 emitted.
    static let previousMaterialVersion = 53

    /// Whether a compiled material package with this version loads
    /// under the pinned target: matc and runtime versions must
    /// match, so only version 81 loads.
    static func canLoad(materialVersion: Int) -> Bool {
        materialVersion == targetMaterialVersion
    }
}
