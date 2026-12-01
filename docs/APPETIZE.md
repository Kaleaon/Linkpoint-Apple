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

Run the **Appetize package** workflow (`.github/workflows/appetize.yml`,
also runs on pushes to `main` that touch `Linkpoint/` or `scripts/`).
It runs on a macOS runner, builds the `linkpoint_base` XCFramework from
`Kaleaon/linkpoint-base`, builds the simulator app unsigned, zips it,
verifies it, and uploads **`Linkpoint.appetize.zip`** as the
`linkpoint-appetize` artifact. Download the artifact, then upload it at
https://appetize.io/upload

If the repository secret `APPETIZE_API_TOKEN` is set, the workflow also
uploads the zip to Appetize directly (creating a new app, or updating
`APPETIZE_PUBLIC_KEY` when that secret is also set).

### Option B — On a Mac

```sh
# linkpoint-base must be a sibling checkout, or pass its path:
scripts/package-appetize.sh            # or: scripts/package-appetize.sh /path/to/linkpoint-base
```

That produces `build-appetize/Linkpoint.appetize.zip` and verifies it.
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
  sits at the **top level** of the zip (no wrapping folder).

### Verify any zip

```sh
scripts/verify-appetize-zip.sh build-appetize/Linkpoint.appetize.zip
```

Checks: exactly one top-level `.app`, `CFBundleIdentifier` is
`app.linkpoint.viewer`, version keys present (Appetize keys builds by
`CFBundleShortVersionString` + `CFBundleVersion`), no `armv7`
capability, executable present, and — on a Mac, via `otool` — that the
binary's `LC_BUILD_VERSION` names a **simulator** platform. That last
check matters: a device build and a simulator build are both arm64
Mach-O, so `file` output alone does not prove which one you have.

## Upload

1. Go to https://appetize.io/upload and drop in
   `Linkpoint.appetize.zip`.
2. Appetize reads the bundle id / version from the `.app` and creates
   (or, on re-upload, updates) the app.
3. Pick a device / iOS version in Appetize that is ≥ the app's iOS 17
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
