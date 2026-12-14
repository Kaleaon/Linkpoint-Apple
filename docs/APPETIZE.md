# Appetize.io packaging — Linkpoint for iOS

Appetize runs iOS apps in a browser, but only from an **iOS Simulator
build**: a `.zip` (or `.tar.gz`) containing one compressed `.app` bundle.
Device / App Store `.ipa` builds are **not** supported.
Source: https://docs.appetize.io/platform/app-management/uploading-apps/ios
(checked 2026-12-01). ARM simulator builds are recommended.

## What was wrong before 2026-12-01

The repo could not produce that zip at all:

1. **No shared Xcode scheme** — `xcodebuild -scheme Linkpoint` (the
   Appetize / CI route) had nothing to build against. A user-local
   autocreated scheme only exists on a Mac that has opened the project.
2. **`linkpoint_base` was imported but never linked** — 8 Swift files
   `import linkpoint_base` (the Kotlin Multiplatform core), yet the
   project's Frameworks phase was empty and nothing produced the module.
3. **`UIRequiredDeviceCapabilities` said `armv7`** — a 32-bit capability
   from the pre-iOS 11 era. With an iOS 17 deployment target (arm64-only)
   that blocks install on modern devices and simulators.
4. **Empty storyboard keys** — `UILaunchStoryboardName` /
   `UIMainStoryboardFile` were present with empty-string values in a
   SwiftUI `@main` app that has no storyboard.

All four are fixed in the repo now (see the commit that added this file).

## Build the zip

### Option A — GitHub Actions (no Mac needed)

Run the **Appetize package** workflow (`.github/workflows/appetize.yml`),
which triggers on manual `workflow_dispatch`, on pushes to `main` touching
`Linkpoint/**`, `LinkpointTests/**`, `Package.swift`, `linkpoint-base.rev`,
`scripts/**`, `materials/**`, or `.github/workflows/appetize.yml`, and on every
pull request. On pull requests, a lightweight Linux `detect-changes` job inspects
changed files and skips the macOS `package` job for documentation-only or
other non-build edits, while the `ci-gate` (**CI gate**) job always runs to
report a completed status check so branch protection does not stall. When the
macOS `package` job runs, it runs under read-only `contents: read` permissions,
caches SwiftPM (`.build`), Gradle/Kotlin-Native, and Xcode `DerivedData`,
builds the `linkpoint_base` XCFramework from `Kaleaon/linkpoint-base`, builds
the simulator app unsigned into a shared `DerivedData` directory, zips it,
generates `Linkpoint.appetize.zip.sha256`, verifies both the bundle and
checksum, runs `LinkpointTests` against that same build without recompiling
`Linkpoint.app`, and uploads **`Linkpoint.appetize.zip`** and
**`Linkpoint.appetize.zip.sha256`** together as the `linkpoint-appetize`
artifact.

On `main` and `workflow_dispatch` runs, a separate `attest-and-publish`
job runs on `ubuntu-latest` to download `linkpoint-appetize`, re-verify
the SHA-256 checksum, publish a GitHub build provenance attestation via
`actions/attest-build-provenance`, record the SHA-256 digest in the
workflow run summary, and — if the repository secret
`APPETIZE_API_TOKEN` is set — upload the zip to Appetize directly
(creating a new app, or updating `APPETIZE_PUBLIC_KEY` when that secret
is also set).

After downloading and extracting the `linkpoint-appetize` artifact,
verify its integrity and provenance before uploading to
https://appetize.io/upload:

```sh
# 1. Verify the SHA-256 checksum (macOS):
shasum -a 256 -c Linkpoint.appetize.zip.sha256
# Or on Linux:
sha256sum -c Linkpoint.appetize.zip.sha256

# 2. Verify the GitHub build provenance attestation (for main / workflow_dispatch builds):
gh attestation verify Linkpoint.appetize.zip --repo Kaleaon/Linkpoint-Apple
```

### Option B — On a Mac

```sh
# linkpoint-base must be a sibling checkout, or pass its path:
scripts/package-appetize.sh            # or: scripts/package-appetize.sh /path/to/linkpoint-base
```

That performs a clean build into `build-appetize/DerivedData`, produces
`build-appetize/Linkpoint.appetize.zip` and
`build-appetize/Linkpoint.appetize.zip.sha256`, then verifies both.

Optional environment variables for `scripts/package-appetize.sh`:

- `DERIVED_DATA_PATH` — override the Xcode `DerivedData` directory
  (default: `build-appetize/DerivedData`).
- `CLEAN_DERIVED_DATA` — set to `0` to skip `rm -rf "$DERIVED_DATA_PATH"`
  for incremental/cached builds (default: `1`, clean build).
- `XCODE_DESTINATION` — override `xcodebuild -destination` (default:
  `generic/platform=iOS Simulator`). Pass a specific simulator destination
  (e.g. `platform=iOS Simulator,name=iPhone 16` or
  `platform=iOS Simulator,id=<UDID>`) together with a shared
  `DERIVED_DATA_PATH` to reuse `Linkpoint.app` in a subsequent
  `xcodebuild test` run without recompiling it.
The pieces, if you want them separately:

- `scripts/build-linkpoint-base-xcframework.sh` — runs
  `./gradlew :linkReleaseFrameworkIosSimulatorArm64` in linkpoint-base
  and wraps the result with `xcodebuild -create-xcframework` into
  `Linkpoint/Frameworks/linkpoint_base.xcframework` (git-ignored,
  generated). Only the simulator arm64 slice is wrapped — that is all
  Appetize needs.
- The build itself: `xcodebuild -project Linkpoint/Linkpoint.xcodeproj
  -scheme Linkpoint -sdk iphonesimulator -configuration Debug
  CODE_SIGNING_ALLOWED=NO …`, then `zip -r Linkpoint.appetize.zip
  Linkpoint.app` from inside `Debug-iphonesimulator/` so the `.app`
  sits at the **top level** of the zip (no wrapping folder), followed by
  `shasum -a 256 Linkpoint.appetize.zip > Linkpoint.appetize.zip.sha256`.

### Verify any zip

```sh
scripts/verify-appetize-zip.sh build-appetize/Linkpoint.appetize.zip
```

Checks: computes and prints the SHA-256 digest (and verifies the
companion `Linkpoint.appetize.zip.sha256` file when present beside the
zip, exiting non-zero on mismatch), confirms exactly one top-level
`.app`, `CFBundleIdentifier` is `app.linkpoint.viewer`, version keys
present (Appetize keys builds by `CFBundleShortVersionString` +
`CFBundleVersion`), no `armv7` capability, executable present, and — on
a Mac, via `otool` — that the binary's `LC_BUILD_VERSION` names a
**simulator** platform. That last check matters: a device build and a
simulator build are both arm64 Mach-O, so `file` output alone does not
prove which one you have.

## Upload

1. Verify `Linkpoint.appetize.zip` with `shasum -a 256 -c Linkpoint.appetize.zip.sha256`
   (or `sha256sum -c Linkpoint.appetize.zip.sha256` on Linux) and, for CI
   builds from `main` or `workflow_dispatch`,
   `gh attestation verify Linkpoint.appetize.zip --repo Kaleaon/Linkpoint-Apple`.
2. Go to https://appetize.io/upload and drop in
   `Linkpoint.appetize.zip`.
3. Appetize reads the bundle id / version from the `.app` and creates
   (or, on re-upload, updates) the app.
4. Pick a device / iOS version in Appetize that is ≥ the app's iOS 17
   deployment target.

## Honest limits

- This app has **never been compiled under Xcode before this
  packaging work** — every shell file was written on a Linux VM with
  no Apple SDK (the file headers say so). The first macOS build (local
  or the workflow above) is the first real compile proof, and Swift /
  Kotlin-Native interop mismatches against the real `linkpoint_base`
  API may surface there. A green workflow run + the verifier's
  simulator-platform check is the evidence that a zip is loadable —
  not this document.
- No Filament renderer is linked in this shell yet; the Appetize build
  is the login / SwiftUI shell over the core, same as the Xcode build.

## Status — 2026-12-01: GREEN

CI run 50 (head a20d55b3) is the first fully green run: the workflow
compiles the whole shell, links the core, zips and verifies
`Linkpoint.appetize.zip` (6,898,223 bytes), and uploads it as the
`linkpoint-appetize` artifact. Verified again after download: one
`Linkpoint.app` at the zip top level, bundle id `app.linkpoint.viewer`,
version 2.0.0, arm64 Mach-O executable, and the macOS-side verifier
confirms LC_BUILD_VERSION platform 7 (iOS Simulator). The base is
statically linked into `Linkpoint.debug.dylib` (Debug configuration).

Getting there took ~30 fix commits across this repo and
`linkpoint-base`. The durable lessons:

- **The shell had never been compiled.** Five rounds of first-compile
  fixes were needed. Kotlin/Native's generated header
  (`linkpoint_base.h`, uploaded by CI as the `linkpoint-base-header`
  artifact) is the ground truth for every spelling — guess nothing.
- **Nested Kotlin types export dotted**: `PendingOffer.ScriptDialog`,
  `OmnifilterImportResult.Imported`, `CmdLine.Command`,
  `Messages.GrabSurfaceInfo`. Companion members need the companion:
  `Uuid.companion.parse(...)`, `Circuit.companion.to(...)`.
- **Single-word enum entries export all-lowercase**
  (`CameraMode.thirdperson`); multi-word entries go lowerCamelCase
  (`CmdLine.Command.teleportPosition`).
- **Kotlin default arguments do not exist in Swift.** Every
  constructor/function parameter must be passed, mirroring the
  Kotlin defaults (ViewerSession: timeouts 30s/60s/5s;
  Circuit.to: 1000ms/5/200ms).
- **kotlinx factories are not re-exported.** `MainScope()` is absent
  from the header, so the core provides `linkpointMainScope()`
  (linkpoint-base `ShellScope.kt`); Swift calls
  `ShellScopeKt.linkpointMainScope()`.
- **StateFlow reads**: the exported protocol's property is named
  `value_` and typed `Any?` — cast at every read site to the flow's
  element type.
- **Kotlin 2.4.21's `platform.Foundation` binding is drastically
  reduced** (no usable NSURLSession/NSLocale surface). The Apple
  HTTP actual is CFNetwork C API (`HttpCFNetwork.kt` in
  linkpoint-base); the locale actual is CFLocale.
- **Pin the simulator arch**: an unpinned generic destination links
  x86_64 while the XCFramework carries only the arm64 simulator
  slice — `package-appetize.sh` sets `ARCHS=arm64 ONLY_ACTIVE_ARCH=YES`.
- **`otool` prints platforms as numbers**: 7 = iOS Simulator,
  2 = iOS device. The verifier checks the number.

## Still honest gaps

- The app has never been *run* — Appetize (or a simulator) is the
  first runtime test. Compile+link+package is proven; behaviour is not.
- No Filament renderer is linked into this shell yet; the 3D view is
  the shell's own placeholder surface.
