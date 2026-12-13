# AGENTS.md — Contributor & Coding Agent Guide

This repository uses versioned Git hooks, `.editorconfig`, CI lint workflows, and a strict local CI parity script so pure-Swift compile errors, unit-test failures, and shell/workflow defects are caught locally before reaching `main` or breaking `.github/workflows/appetize.yml`.

## 1. One-Command Local Hook Setup

Run this once after cloning (on both Linux and macOS):

```sh
sh scripts/install-hooks.sh
```

This sets `git config core.hooksPath .githooks` and marks `.githooks/*` and `scripts/*.sh` executable. Because files landed via the GitHub API can lose their `+x` bit (see `.github/workflows/appetize.yml`), always invoke helper scripts with `sh scripts/...` or re-run `sh scripts/install-hooks.sh`.

- **`.githooks/pre-commit`**: validates staged whitespace and merge-conflict markers (`git diff --cached --check`), runs `sh -n` on staged `*.sh` and `.githooks/*` files, and runs `swift build` whenever `*.swift` or `Package.swift` files are staged.
- **`.githooks/pre-push`**: runs `sh scripts/local-ci-check.sh` in strict mode (`sh -n`, whitespace/conflict-marker checks, `swift build`, and `swift test`).

## 2. Exact Local CI Parity Commands

### Shell & Workflow Lint Checks (Linux & macOS)

Mirrors `.github/workflows/lint.yml` (`ShellCheck and actionlint`). Run these before committing changes to `scripts/*.sh` or `.github/workflows/*.yml`:

```sh
# 1. Shell syntax check (respecting each script's shebang)
for script in scripts/*.sh; do
  case "$(head -n 1 "$script")" in
    *bash*) bash -n "$script" ;;
    *) sh -n "$script" ;;
  esac
done

# 2. ShellCheck (strict warning threshold, respecting each script's shebang)
shellcheck -S warning scripts/*.sh

# 3. GitHub Actions workflow linter (runs ShellCheck on inline run: blocks too)
actionlint -shellcheck shellcheck
```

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

xcodebuild test \
  -project Linkpoint/Linkpoint.xcodeproj \
  -scheme Linkpoint \
  -configuration Debug \
  -sdk iphonesimulator \
  -destination "platform=iOS Simulator,name=iPhone 16" \
  -derivedDataPath build-test/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=YES
```

`scripts/package-appetize.sh` builds `Linkpoint.app` for the arm64 iOS Simulator (unsigned), writes both `build-appetize/Linkpoint.appetize.zip` and `build-appetize/Linkpoint.appetize.zip.sha256` (in relative filename format `<sha256>  Linkpoint.appetize.zip`), and automatically runs `scripts/verify-appetize-zip.sh`.

`scripts/verify-appetize-zip.sh` (works on both macOS and Linux):
- Computes and prints the SHA-256 digest (`shasum -a 256` on macOS, `sha256sum` on Linux).
- Verifies the companion `<zip>.sha256` file when present beside the zip and exits with status `1` on mismatch or corruption.
- Validates archive path containment (rejecting escaping symlinks and traversal in `CFBundleExecutable`), the single top-level `.app` bundle, `Info.plist` keys, executable presence, and (on macOS via `otool`) Mach-O `LC_BUILD_VERSION` platform `7` (iOS Simulator).

### Standalone Checksum & Provenance Verification

Verify a downloaded `linkpoint-appetize` artifact from the directory containing both `Linkpoint.appetize.zip` and `Linkpoint.appetize.zip.sha256`:

```sh
# macOS
shasum -a 256 -c Linkpoint.appetize.zip.sha256

# Linux
sha256sum -c Linkpoint.appetize.zip.sha256

# GitHub build provenance attestation (for main / workflow_dispatch artifacts)
gh attestation verify Linkpoint.appetize.zip --repo Kaleaon/Linkpoint-Apple
```

## 3. Pure-Swift (`Package.swift`) Scope vs. Full Xcode Simulator Tests

- **SwiftPM (`Package.swift`)**: defines the `LinkpointCore` library (compiling pure-Swift sources from `Linkpoint/`, automatically excluding bundle metadata and app-only SwiftUI/UIKit/`linkpoint_base` views and bridges listed in `Package.swift`) and the `LinkpointTests` test target. This runs fast on both Linux and macOS without booting a simulator.
  - When adding a new app-only SwiftUI/UIKit/`linkpoint_base` file under `Linkpoint/`, either guard UIKit-only code with `#if canImport(UIKit)` (if referenced by `LinkpointCore` or `LinkpointTests`) or add it to the `exclude` list in `Package.swift` — then verify with `sh scripts/local-ci-check.sh`.
- **Xcode Project (`Linkpoint/Linkpoint.xcodeproj`)**: builds the full `Linkpoint.app` (SwiftUI + `Linkpoint/Frameworks/linkpoint_base.xcframework`) and runs app-hosted simulator tests in `LinkpointTests`. This requires macOS, Xcode 16+, JDK 17, and a sibling checkout of `Kaleaon/linkpoint-base` at `../linkpoint-base`.

## 4. Formatting & Shell Conventions

- Follow `.editorconfig` at the repository root: UTF-8 encoding, LF line endings, final newline, no trailing whitespace, 4-space indentation for `.swift` files, and 2-space indentation for `.yml`, `.yaml`, `.sh`, and `.githooks/*` files.
- All repository scripts and hooks must use POSIX `#!/bin/sh` with strict mode (`set -eu`, plus `set -o pipefail` when supported) so they run cleanly on both Linux VMs and macOS runners without Python, Homebrew, or third-party hook managers.
- Quote variable expansions and use POSIX flags (for example, `head -n 40` instead of `head -40`).
- Avoid fragile `find | head -1` pipelines without verifying match counts and file existence.

## 5. Non-Negotiable Guardrails

- **Never bypass Git hooks** or unset `core.hooksPath` to force a commit or push through.
- **Never suppress errors or disable/skip tests** to make a check pass. Fix the underlying compile error, failing test, or shell syntax issue.
- **Never allow missing toolchains to pass silently**: if `swift` is missing on a host, local hooks and `scripts/local-ci-check.sh` must fail non-zero with installation instructions.

### Workflow Guardrails (`.github/workflows/appetize.yml`)

- Keep top-level workflow `permissions` at `contents: read` so the `package` job holds no write tokens on any trigger (including pull requests).
- Keep write/attestation permissions (`contents: read`, `id-token: write`, `attestations: write`) scoped exclusively to the `attest-and-publish` job.
- Preserve the `linkpoint-appetize` artifact name containing both `Linkpoint.appetize.zip` and `Linkpoint.appetize.zip.sha256`.
- Never reference `secrets.*` inside any job-level or step-level `if:` expression — GitHub Actions rejects the workflow at startup. Guard optional secrets inside the shell step instead.
- Do not commit generated artifacts (`build-appetize/`, `build-test/`, `*.appetize.zip`, `*.appetize.zip.sha256`, `Linkpoint/Frameworks/linkpoint_base.xcframework/`).
