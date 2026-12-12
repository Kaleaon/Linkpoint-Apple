# AGENTS.md — Contributor & Coding Agent Guide

This repository uses versioned Git hooks, `.editorconfig`, and a strict local CI parity script so pure-Swift compile errors, unit-test failures, and shell syntax errors are caught locally before reaching `main` or breaking `.github/workflows/appetize.yml`.

## 1. One-Command Local Hook Setup

Run this once after cloning (on both Linux and macOS):

```sh
sh scripts/install-hooks.sh
```

This sets `git config core.hooksPath .githooks` and marks `.githooks/*` and `scripts/*.sh` executable. Because files landed via the GitHub API can lose their `+x` bit (see `.github/workflows/appetize.yml`), always invoke helper scripts with `sh scripts/...` or re-run `sh scripts/install-hooks.sh`.

- **`.githooks/pre-commit`**: validates staged whitespace and merge-conflict markers (`git diff --cached --check`), runs `sh -n` on staged `*.sh` and `.githooks/*` files, and runs `swift build` whenever `*.swift` or `Package.swift` files are staged.
- **`.githooks/pre-push`**: runs `sh scripts/local-ci-check.sh` in strict mode (`sh -n`, whitespace/conflict-marker checks, `swift build`, and `swift test`).

## 2. Exact Local CI Parity Commands

### Cross-platform SwiftPM checks (Linux & macOS)

Mirrors `.github/workflows/appetize.yml` (`Run SwiftPM unit tests (LinkpointCore)`):

```sh
sh scripts/local-ci-check.sh
```

Or run the underlying SwiftPM commands directly:

```sh
swift build
swift test
```

### Full macOS Xcode Simulator & Appetize checks (macOS + Xcode 16+ + JDK 17 + `../linkpoint-base`)

Mirrors `.github/workflows/appetize.yml` (`Build linkpoint_base XCFramework`, `Build and zip for Appetize`, `Verify the zip`, and `Run Xcode simulator unit tests (LinkpointTests)`):

```sh
# Run SwiftPM checks + XCFramework build (if needed) + Xcode simulator unit tests:
sh scripts/local-ci-check.sh --simulator ../linkpoint-base

# Or run each CI packaging / simulator step directly:
sh scripts/build-linkpoint-base-xcframework.sh ../linkpoint-base
sh scripts/package-appetize.sh ../linkpoint-base
sh scripts/verify-appetize-zip.sh build-appetize/Linkpoint.appetize.zip app.linkpoint.viewer
```

To share `DerivedData` between packaging and `xcodebuild test` (compiling `Linkpoint.app` once, matching CI):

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

`scripts/package-appetize.sh` accepts three optional environment variables (preserving clean local defaults when unset):

- `DERIVED_DATA_PATH` — Xcode `DerivedData` directory (default: `build-appetize/DerivedData`).
- `CLEAN_DERIVED_DATA` — set to `0` to preserve `DERIVED_DATA_PATH` for incremental builds (default: `1`, clean build).
- `XCODE_DESTINATION` — `xcodebuild -destination` value (default: `generic/platform=iOS Simulator`).

## 3. Pure-Swift (`Package.swift`) Scope vs. Full Xcode Simulator Tests

- **SwiftPM (`Package.swift`)**: defines the `LinkpointCore` library (compiling pure-Swift sources from `Linkpoint/`, automatically excluding bundle metadata and app-only SwiftUI/UIKit/`linkpoint_base` views and bridges listed in `Package.swift`) and the `LinkpointTests` test target. This runs fast on both Linux and macOS without booting a simulator.
  - When adding a new app-only SwiftUI/UIKit/`linkpoint_base` file under `Linkpoint/`, either guard UIKit-only code with `#if canImport(UIKit)` (if referenced by `LinkpointCore` or `LinkpointTests`) or add it to the `exclude` list in `Package.swift` — then verify with `sh scripts/local-ci-check.sh`.
- **Xcode Project (`Linkpoint/Linkpoint.xcodeproj`)**: builds the full `Linkpoint.app` (SwiftUI + `Linkpoint/Frameworks/linkpoint_base.xcframework`) and runs app-hosted simulator tests in `LinkpointTests`. This requires macOS, Xcode 16+, JDK 17, and a sibling checkout of `Kaleaon/linkpoint-base` at `../linkpoint-base`.

## 4. Formatting & Shell Conventions

- Follow `.editorconfig` at the repository root: UTF-8 encoding, LF line endings, final newline, no trailing whitespace, 4-space indentation for `.swift` files, and 2-space indentation for `.yml`, `.yaml`, `.sh`, and `.githooks/*` files.
- All repository scripts and hooks must use POSIX `#!/bin/sh` with strict mode (`set -eu`, plus `set -o pipefail` when supported) so they run cleanly on both Linux VMs and macOS runners without Python, Homebrew, or third-party hook managers.

## 5. Non-Negotiable Guardrails

- **Never bypass Git hooks** or unset `core.hooksPath` to force a commit or push through.
- **Never suppress errors or disable/skip tests** to make a check pass. Fix the underlying compile error, failing test, or shell syntax issue.
- **Never allow missing toolchains to pass silently**: if `swift` is missing on a host, local hooks and `scripts/local-ci-check.sh` must fail non-zero with installation instructions.
- **Shared `DerivedData` & packaging order**: always package and zip `Linkpoint.app` **before** running `xcodebuild test` against a shared `DerivedData` directory, keep `Linkpoint.app` inside `Linkpoint.appetize.zip` free of `LinkpointTests.xctest` plugins, and keep `xcodebuild` flags identical between `scripts/package-appetize.sh` and `xcodebuild test` so `Linkpoint.app` is not recompiled.
- **Keep build outputs ignored**: `build-appetize/` and `build-test/` must remain ignored in `.gitignore` so cached or generated outputs never appear in `git status`.
- **GitHub Actions secrets guard**: in `.github/workflows/appetize.yml`, never reference `${{ secrets.* }}` inside an `if:` condition; guard secret-dependent steps in shell instead.
