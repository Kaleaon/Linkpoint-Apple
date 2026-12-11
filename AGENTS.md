# AGENTS.md — Linkpoint-Apple

Guidance for coding agents and contributors working in `Kaleaon/Linkpoint-Apple`.

## Repository Layout

- `Package.swift`: SwiftPM manifest building pure-Swift modules (`LinkpointCore`) and unit tests (`LinkpointTests`) on macOS and Linux without Xcode.
- `Linkpoint/`: iOS Swift/SwiftUI app sources and `Linkpoint/Linkpoint.xcodeproj` (shared scheme: `Linkpoint`, bundle ID: `app.linkpoint.viewer`).
- `LinkpointTests/`: Unit tests compiled by both SwiftPM (`swift test`) and Xcode (`xcodebuild test` hosted inside `Linkpoint.app`).
- `scripts/`: POSIX `sh` build, packaging, and verification scripts:
  - `scripts/build-linkpoint-base-xcframework.sh`
  - `scripts/package-appetize.sh`
  - `scripts/verify-appetize-zip.sh`
- `.github/workflows/appetize.yml`: macOS CI workflow that runs SwiftPM tests, builds `linkpoint_base.xcframework`, packages and verifies `Linkpoint.appetize.zip`, and runs Xcode simulator tests.

## Local Build & Verification Commands

### Pure-Swift Core (macOS or Linux)

```sh
swift build
swift test
```

### Full iOS Simulator App & Tests (macOS + Xcode 16+ + JDK 17 + sibling `../linkpoint-base`)

```sh
# 1. Build linkpoint_base.xcframework (arm64 simulator slice)
sh scripts/build-linkpoint-base-xcframework.sh ../linkpoint-base

# 2. Clean build and package Linkpoint.app for Appetize
sh scripts/package-appetize.sh ../linkpoint-base

# 3. Verify the Appetize zip structure and simulator Mach-O platform
sh scripts/verify-appetize-zip.sh build-appetize/Linkpoint.appetize.zip app.linkpoint.viewer
```

To share `DerivedData` between packaging and `xcodebuild test` (compiling `Linkpoint.app` once):

```sh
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
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=YES
```

## `scripts/package-appetize.sh` Environment Variables

- `DERIVED_DATA_PATH` — Xcode `DerivedData` directory (default: `build-appetize/DerivedData`).
- `CLEAN_DERIVED_DATA` — set to `0` to preserve `DERIVED_DATA_PATH` for incremental builds (default: `1`, clean build).
- `XCODE_DESTINATION` — `xcodebuild -destination` value (default: `generic/platform=iOS Simulator`).

## Guardrails & Conventions

- Keep all scripts in `scripts/` POSIX `sh` compatible (`#!/bin/sh`, `set -eu`); CI invokes them via `sh scripts/...`.
- Always package and zip `Linkpoint.app` **before** running `xcodebuild test` against a shared `DerivedData` directory, and keep `Linkpoint.app` inside `Linkpoint.appetize.zip` free of `LinkpointTests.xctest` plugins.
- Keep `xcodebuild` flags identical between `scripts/package-appetize.sh` and `xcodebuild test` (`-scheme Linkpoint`, `-configuration Debug`, `-sdk iphonesimulator`, same `-destination` and `-derivedDataPath`, `ARCHS=arm64`, `ONLY_ACTIVE_ARCH=YES`, unsigned settings) so `Linkpoint.app` is not recompiled.
- Keep `build-appetize/` and `build-test/` ignored in `.gitignore` so cached or generated outputs never appear in `git status`.
- In `.github/workflows/appetize.yml`, never reference `${{ secrets.* }}` inside an `if:` condition; guard secret-dependent steps in shell instead.
