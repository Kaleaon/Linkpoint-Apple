# AGENTS.md — Contributor & Coding Agent Guide

Guidance for contributors and coding agents working in `Kaleaon/Linkpoint-Apple`.

This repository uses versioned Git hooks, `.editorconfig`, `.swiftlint.yml`, `.swiftformat`, `.pre-commit-config.yaml`, CI lint workflows, and a strict local CI parity script so pure-Swift compile errors, unit-test failures, shell/workflow defects, and Swift lint/format regressions are caught locally before reaching `main` or breaking CI (`.github/workflows/appetize.yml`, `.github/workflows/lint.yml`, and `.github/workflows/swift-lint.yml`).

## 1. One-Command Local Hook Setup

Run this once after cloning (on both Linux and macOS):

```sh
sh scripts/install-hooks.sh
```

This sets `git config core.hooksPath .githooks` and marks `.githooks/*` and `scripts/*.sh` executable. Because files landed via the GitHub API can lose their `+x` bit (see `.github/workflows/appetize.yml`), always invoke helper scripts with `sh scripts/...` or re-run `sh scripts/install-hooks.sh`.

- **`.githooks/pre-commit`**: validates staged whitespace and merge-conflict markers (`git diff --cached --check`), runs shebang-aware shell syntax checks (`bash -n` for bash scripts, `sh -n` for POSIX scripts) on staged `*.sh` and `.githooks/*` files, runs `python3 scripts/check-theme-typography.py` whenever `Linkpoint/*.swift` or `scripts/check-theme-typography.py` is staged, runs `python3 scripts/lint_localization.py` whenever localization files or `Linkpoint/*.swift` are staged, runs `python3 scripts/check-policy-reachability.py` whenever `Linkpoint/*.swift` or policy reachability files are staged, runs `python3 tools/ci/check_source_scraping_tests.py` whenever `*.swift` or `tools/ci/*` files are staged, runs `swiftformat --lint` and `swiftlint lint --strict --` on staged Swift files (excluding generated/vendored directories), and runs `swift build` whenever `*.swift` or `Package.swift` files are staged.
- **`.githooks/pre-push`**: runs `sh scripts/local-ci-check.sh` in strict mode (shebang-aware `bash -n` / `sh -n` syntax checks, whitespace/conflict-marker checks, all 26 static guardrails via `sh scripts/run-static-guardrails.sh`, `swiftformat --lint .`, `swiftlint lint --strict`, `swift build`, and `swift test`).

### Optional Manual `pre-commit` Runs (SwiftFormat & SwiftLint)

`.githooks/pre-commit` enforces `swiftformat --lint` and `swiftlint lint --strict` automatically once `sh scripts/install-hooks.sh` has been run — do **not** run `pre-commit install` (it conflicts with `core.hooksPath=.githooks`). `.pre-commit-config.yaml` remains synchronized with `.github/workflows/swift-lint.yml` for optional manual runs:

```sh
# Optional: run all pre-commit hooks manually across the entire repository
pre-commit run --all-files
```

## 2. Pinned Swift Code-Quality Tool Versions & Local Commands

CI (`.github/workflows/swift-lint.yml`) enforces strict Swift formatting and linting on `ubuntu-latest` using pinned releases:

- **SwiftFormat:** `0.64.8` (`.swiftformat`, `--swiftversion 5.9`)
- **SwiftLint:** `0.65.1` (`.swiftlint.yml`)

Run these commands from the repository root to reproduce the exact Swift lint/format CI checks locally:

```sh
# Check formatting without modifying files (must exit 0)
swiftformat --lint .

# Auto-format all Swift files in place
swiftformat .

# Run strict SwiftLint checks (must exit 0; warnings fail the build)
swiftlint lint --strict
```

## 3. Exact Local CI Parity Commands

### Shell & Workflow Lint Checks (Linux & macOS)

Mirrors `.github/workflows/lint.yml` (`ShellCheck and actionlint`). Run these before committing changes to `scripts/*.sh`, `tools/ci/*.sh`, `.githooks/*`, or `.github/workflows/*.yml`:

```sh
# 1. Shell syntax check (respecting each script's shebang)
for script in scripts/*.sh tools/ci/*.sh .githooks/*; do
  [ -f "$script" ] || continue
  case "$(head -n 1 "$script")" in
    *bash*) bash -n "$script" ;;
    *) sh -n "$script" ;;
  esac
done

# 2. ShellCheck (strict warning threshold, respecting each script's shebang)
shellcheck -S warning scripts/*.sh tools/ci/*.sh .githooks/*

# 3. GitHub Actions workflow linter (runs ShellCheck on inline run: blocks too)
actionlint -color -shellcheck shellcheck

# 4. All 26 static guardrails (also runs with merge-base ratchet diffing on PRs in CI)
sh scripts/run-static-guardrails.sh
```

### Main Branch Ruleset Validation & Drift Verification

`refs/heads/main` branch protection is managed declaratively in `.github/rulesets/main-protection.json` (requiring `CI gate`, `Swift Lint gate`, `ShellCheck and actionlint`, and the GitHub merge queue). All changes to `main` — including automated mirror and session commits — must land through pull requests rather than direct pushes (unless an explicit `bypass_actors` entry is approved by repository administrators prior to Phase 1 activation).

Run these commands locally to validate the declarative ruleset or verify live GitHub enforcement:

```sh
# Offline dry-run validation (no GitHub credentials or live changes required)
bash tools/ci/apply_main_ruleset.sh --dry-run --phase phase1
bash tools/ci/apply_main_ruleset.sh --dry-run --phase phase2

# Read-only effective branch rule check (mirrors .github/workflows/ruleset-drift-check.yml)
bash tools/ci/apply_main_ruleset.sh --repo Kaleaon/Linkpoint-Apple --phase phase2 --verify-effective

# Full admin verification (requires repository Administration: Read-only or admin gh auth)
bash tools/ci/apply_main_ruleset.sh --repo Kaleaon/Linkpoint-Apple --phase phase2 --verify
```

Live Phase 1 (`deletion`, `non_fast_forward`, `pull_request`) and Phase 2 (full required status checks and `merge_queue`) activation is administrator-gated via `.github/workflows/ruleset-sync.yml` (`workflow_dispatch`, default `dry_run: true`, `ruleset-admin` environment with `RULESET_ADMIN_TOKEN`).

### Cross-platform SwiftPM & guardrail checks (Linux & macOS)

Mirrors `.github/workflows/lint.yml` (`Run static guardrails`), `.github/workflows/appetize.yml` (`Run static guardrails (Ubuntu)` and `Run SwiftPM unit tests (LinkpointCore)`), `.github/workflows/release.yml` (`Run static guardrails`), and `.github/workflows/swift-lint.yml` (`swiftformat --lint .` and `swiftlint lint --strict`):

```sh
sh scripts/local-ci-check.sh
```

To run all 26 static guardrails quickly without compiling Swift:

```sh
sh scripts/run-static-guardrails.sh
```

Or run the underlying guardrail, lint/format, and SwiftPM commands directly:

```sh
python3 scripts/lint_localization.py
python3 -m unittest scripts/test_lint_localization.py
sh scripts/check-accessible-controls.sh .
python3 scripts/check-material-freshness.py
python3 scripts/check-reachability.py
python3 scripts/check-policy-reachability.py
python3 -m unittest scripts/test_reachability_ratchet.py
python3 tools/ci/check_source_scraping_tests.py
python3 scripts/check-pbxproj-manifest.py
python3 scripts/check-theme-typography.py
sh scripts/check-focus-rings.sh .
python3 -m unittest scripts/test_focus_ring_ratchet.py
python3 tools/ci/check_l10n_and_rtl_guardrails.py
python3 -m unittest tools/ci/test_l10n_and_rtl_guardrails.py
python3 scripts/check-vtool-platforms.py
python3 scripts/check-kotlin-bytearray-bridge.py
python3 -m unittest scripts/test_check_kotlin_bytearray_bridge.py
python3 scripts/generate-linkpoint-icons.py --check
python3 scripts/check-raw-system-images.py
python3 -m unittest scripts/test_check_raw_system_images.py
python3 scripts/check-sf-symbol-ratchet.py
python3 -m unittest scripts/test_sf_symbol_ratchet.py
python3 tools/ci/check_form_factor_tokens_parity.py
python3 -m unittest tools/ci/test_form_factor_and_guardrail_contracts.py
python3 scripts/generate_design_tokens.py --check
python3 -m unittest scripts/test_generate_design_tokens.py
swiftformat --lint .
swiftlint lint --strict
swift build
swift test
```

### Full macOS Xcode Simulator & Appetize checks (macOS + Xcode 16+ + JDK 17)

Mirrors `.github/workflows/appetize.yml` (`Build linkpoint_base XCFramework`, `Build and zip for Appetize`, `Verify the zip`, and `Run Xcode simulator unit tests (LinkpointTests)`). The XCFramework build uses the commit pinned in `linkpoint-base.rev` and applies the staged Kotlin patches in `docs/linkpoint-base-*.patch` before compiling `linkpoint_base.xcframework` (see Section 7). Verify any changes to `docs/linkpoint-base-*.patch` locally with `sh scripts/build-linkpoint-base-xcframework.sh`:

```sh
# Run SwiftPM checks + XCFramework build (if needed) + Xcode simulator unit tests:
sh scripts/local-ci-check.sh --simulator ../linkpoint-base

# Or run each CI packaging / simulator step directly:
# Fetch the pinned linkpoint-base.rev commit into build-appetize/linkpoint-base, apply docs/linkpoint-base-*.patch, and build the XCFramework:
sh scripts/build-linkpoint-base-xcframework.sh
# Or build from a sibling checkout (HEAD must match linkpoint-base.rev):
sh scripts/build-linkpoint-base-xcframework.sh ../linkpoint-base

sh scripts/package-appetize.sh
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

`scripts/package-appetize.sh` builds `Linkpoint.app` for the arm64 iOS Simulator (unsigned), writes both `build-appetize/Linkpoint.appetize.zip` and `build-appetize/Linkpoint.appetize.zip.sha256` (in relative filename format `<sha256>  Linkpoint.appetize.zip`), and automatically runs `scripts/verify-appetize-zip.sh`. It accepts three optional environment variables (preserving clean local defaults when unset):

- `DERIVED_DATA_PATH` — Xcode `DerivedData` directory (default: `build-appetize/DerivedData`).
- `CLEAN_DERIVED_DATA` — set to `0` to preserve `DERIVED_DATA_PATH` for incremental builds (default: `1`, clean build).
- `XCODE_DESTINATION` — `xcodebuild -destination` value (default: `generic/platform=iOS Simulator`).

`scripts/verify-appetize-zip.sh` (works on both macOS and Linux):
- Computes and prints the SHA-256 digest (`shasum -a 256` on macOS, `sha256sum` on Linux).
- Verifies the companion `<zip>.sha256` file when present beside the zip and exits with status `1` on mismatch or corruption.
- Validates archive path containment (rejecting escaping symlinks and traversal in `CFBundleExecutable`), the single top-level `.app` bundle, `Info.plist` keys, executable presence, and (on macOS via `otool`) Mach-O `LC_BUILD_VERSION` platform `7` (iOS Simulator).

### Release Artifact Verification (`scripts/verify-device-app.sh`)

`scripts/verify-device-app.sh` validates iOS (`.app`, `.xcarchive`, `.ipa`), macOS (`.app`, `.xcarchive`, `.pkg`), and visionOS (`.app`, `.xcarchive`, `.ipa`) build artifacts. By default it performs unsigned metadata, symlink containment, and Mach-O platform/architecture checks so local unsigned device builds continue to work out of the box; pass strict flags to mirror `.github/workflows/release.yml` locally:

```sh
# Unsigned local iOS device check (default behavior)
sh scripts/verify-device-app.sh build-device/DerivedData/Build/Products/Release-iphoneos/Linkpoint.app app.linkpoint.viewer

# Strict signed iOS IPA check (signature + non-expired embedded.mobileprovision)
sh scripts/verify-device-app.sh \
  --platform ios \
  --require-signature \
  --require-profile \
  --expected-profile-uuid "<PROFILE_UUID>" \
  --expected-team-id "<APPLE_TEAM_ID>" \
  build-release/export/Linkpoint.ipa app.linkpoint.viewer

# Strict signed macOS .pkg (or .app) check (pkgutil --check-signature + inner .app codesign + Contents/embedded.provisionprofile)
sh scripts/verify-device-app.sh \
  --platform macos \
  --require-signature \
  --require-profile \
  --expected-profile-uuid "<MACOS_PROFILE_UUID>" \
  --expected-team-id "<APPLE_TEAM_ID>" \
  build-release-macos/Linkpoint-macOS.pkg app.linkpoint.viewer

# Strict signed visionOS IPA check (codesign + vtool platform XROS/11 + embedded.mobileprovision)
sh scripts/verify-device-app.sh \
  --platform visionos \
  --require-signature \
  --require-profile \
  --expected-profile-uuid "<VISIONOS_PROFILE_UUID>" \
  --expected-team-id "<APPLE_TEAM_ID>" \
  build-release-visionos/Linkpoint-visionOS.ipa app.linkpoint.viewer
```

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

## 4. Pure-Swift (`Package.swift`) Scope vs. Full Xcode Simulator Tests

- **SwiftPM (`Package.swift`)**: defines the `LinkpointCore` library (compiling pure-Swift sources from `Linkpoint/`, automatically excluding bundle metadata and app-only SwiftUI/UIKit/`linkpoint_base` views and bridges listed in `Package.swift`) and the `LinkpointTests` test target. This runs fast on both Linux and macOS without booting a simulator.
  - When adding a new app-only SwiftUI/UIKit/`linkpoint_base` file under `Linkpoint/`, either guard UIKit-only code with `#if canImport(UIKit)` (if referenced by `LinkpointCore` or `LinkpointTests`) or add it to the `exclude` list in `Package.swift` — then verify with `sh scripts/local-ci-check.sh`.
- **Xcode Project (`Linkpoint/Linkpoint.xcodeproj`)**: builds the full `Linkpoint.app` (SwiftUI + `Linkpoint/Frameworks/linkpoint_base.xcframework`) and runs app-hosted simulator tests in `LinkpointTests`. This requires macOS, Xcode 16+, JDK 17, and `Kaleaon/linkpoint-base` at the commit pinned in `linkpoint-base.rev` (either fetched automatically or as a sibling checkout at `../linkpoint-base`).

## 5. Formatting & Shell Conventions

- Follow `.editorconfig` at the repository root: UTF-8 encoding, LF line endings, final newline, no trailing whitespace, 4-space indentation for `.swift` files, and 2-space indentation for `.yml`, `.yaml`, `.sh`, and `.githooks/*` files.
- Git hooks and core CI scripts must use POSIX `#!/bin/sh` with strict mode (`set -eu`, plus `set -o pipefail` when supported) so they run cleanly on both Linux VMs and macOS runners without Homebrew or third-party hook managers; local checks validate `#!/usr/bin/env bash` helper scripts with `bash -n` and all other scripts with `sh -n`. Repository Python guardrails (such as `scripts/check-theme-typography.py`) must use standard-library `python3` only and be invoked via `python3 scripts/...` (never `./scripts/...`).
- Quote variable expansions and use POSIX flags (for example, `head -n 40` instead of `head -40`).
- Avoid fragile `find | head -1` pipelines without verifying match counts and file existence.

## 6. Non-Negotiable Guardrails

- **Never bypass Git hooks** or unset `core.hooksPath` to force a commit or push through.
- **Never suppress errors or disable/skip tests** to make a check pass. Do **not** mask lint or format failures with `|| true`, `continue-on-error: true`, or ad-hoc `swiftlint:disable` suppressions. Fix the underlying compile error, failing test, lint violation, or shell syntax issue.
- **Never allow missing toolchains to pass silently**: if `swift`, `swiftformat`, `swiftlint`, or `python3` is missing on a host, local hooks and `scripts/local-ci-check.sh` must fail non-zero with installation instructions.
- **Shared `DerivedData` & packaging order**: always package and zip `Linkpoint.app` **before** running `xcodebuild test` against a shared `DerivedData` directory, keep `Linkpoint.app` inside `Linkpoint.appetize.zip` free of `LinkpointTests.xctest` plugins, and keep `xcodebuild` flags identical between `scripts/package-appetize.sh` and `xcodebuild test` so `Linkpoint.app` is not recompiled.
- **Keep build outputs ignored**: `build-appetize/` and `build-test/` must remain ignored in `.gitignore` so cached or generated outputs never appear in `git status`.
- **GitHub Actions secrets guard**: in `.github/workflows/appetize.yml`, never reference `${{ secrets.* }}` inside an `if:` condition; guard secret-dependent steps in shell instead.
- **Do not add Xcode shell build-phase scripts** to `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`.
- **Keep `.swiftlint.yml`, `.swiftformat`, and `.pre-commit-config.yaml` in sync** with `.github/workflows/swift-lint.yml`.

### Workflow Guardrails (`.github/workflows/appetize.yml`)

- Keep top-level workflow `permissions` at `contents: read` so the `package` job holds no write tokens on any trigger (including pull requests).
- Keep write/attestation permissions (`contents: read`, `id-token: write`, `attestations: write`) scoped exclusively to the `attest-and-publish` job.
- Preserve the `linkpoint-appetize` artifact name containing both `Linkpoint.appetize.zip` and `Linkpoint.appetize.zip.sha256`.
- Never reference `secrets.*` inside any job-level or step-level `if:` expression — GitHub Actions rejects the workflow at startup. Guard optional secrets inside the shell step instead.
- Do not commit generated artifacts (`build-appetize/`, `build-test/`, `*.appetize.zip`, `*.appetize.zip.sha256`, `Linkpoint/Frameworks/linkpoint_base.xcframework/`).

## 7. `linkpoint-base` Commit Pinning

`Linkpoint-Apple` pins its shared Kotlin Multiplatform core (`Kaleaon/linkpoint-base`) to a single 40-character lowercase hexadecimal commit SHA in `linkpoint-base.rev` at the repository root.

- **Never** put a branch name, tag, short SHA, or blank content in `linkpoint-base.rev`. Both CI (`.github/workflows/appetize.yml`) and `scripts/build-linkpoint-base-xcframework.sh` reject anything other than a 40-character lowercase hex SHA.
- When bumping `linkpoint-base.rev`, update any affected Swift callers in the same pull request. `.github/workflows/appetize.yml` triggers automatically on `linkpoint-base.rev` changes and uploads `linkpoint_base.h` as the `linkpoint-base-header` artifact for interop verification.
- Staged Kotlin patches in `docs/linkpoint-base-*.patch` are build inputs applied by `scripts/build-linkpoint-base-xcframework.sh` before compiling `linkpoint_base.xcframework`. `.github/workflows/appetize.yml` tracks `docs/linkpoint-base-*.patch` in `on.push.paths`, `detect-changes`, and the `Cache Xcode DerivedData` key/restore-keys so additions, edits, and deletions are validated by CI with a fresh cache (while non-patch `docs/*.md` edits still skip macOS builds). Verify patch changes locally with `sh scripts/build-linkpoint-base-xcframework.sh` (or `sh scripts/build-linkpoint-base-xcframework.sh ../linkpoint-base`).
- Never commit generated XCFramework binaries or Appetize build outputs (`Linkpoint/Frameworks/*.xcframework/`, `build-appetize/`, `build-test/`, `*.appetize.zip`, `*.appetize.zip.sha256`).

### Overriding the Pin for Local Cross-Repo Development

If you are testing unreleased edits in a sibling checkout whose `HEAD` differs from `linkpoint-base.rev`:

```sh
LINKPOINT_BASE_ALLOW_UNPINNED=1 sh scripts/build-linkpoint-base-xcframework.sh ../linkpoint-base
LINKPOINT_BASE_ALLOW_UNPINNED=1 sh scripts/package-appetize.sh ../linkpoint-base
```

To test a specific upstream commit or ref without editing `linkpoint-base.rev`:

```sh
LINKPOINT_BASE_REF=<40-char-sha-or-ref> sh scripts/build-linkpoint-base-xcframework.sh
```

In GitHub Actions, run `.github/workflows/appetize.yml` manually (`workflow_dispatch`) with the optional `linkpoint_base_ref` input to test a candidate upstream commit before updating `linkpoint-base.rev`.
