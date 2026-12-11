# AGENTS.md — Linkpoint-Apple

Guidance for contributors and coding agents working in `Kaleaon/Linkpoint-Apple`.

## Pinned Code-Quality Tool Versions

CI (`.github/workflows/swift-lint.yml`) enforces strict Swift formatting and linting on `macos-15` using pinned releases:

- **SwiftFormat:** `0.64.8` (`.swiftformat`, `--swiftversion 5.9`)
- **SwiftLint:** `0.65.1` (`.swiftlint.yml`)

## Local Formatting and Linting Commands

Run these commands from the repository root to reproduce the exact CI checks locally:

```bash
# Check formatting without modifying files (must exit 0)
swiftformat --lint .

# Auto-format all Swift files in place
swiftformat .

# Run strict SwiftLint checks (must exit 0; warnings fail the build)
swiftlint lint --strict
```

## Pre-commit Hooks

This repository configures `.pre-commit-config.yaml` to run `swiftformat --lint` and `swiftlint lint --strict` on staged Swift files before each commit.

```bash
# Install the git pre-commit hook (one-time setup)
pre-commit install

# Run all pre-commit hooks across the entire repository
pre-commit run --all-files
```

## Pure-Swift Build and Unit Tests (SwiftPM)

On macOS (with SwiftUI available):

```bash
swift build
swift test
```

## Guardrails

- Do **not** mask lint or format failures with `|| true`, `continue-on-error: true`, or ad-hoc `swiftlint:disable` suppressions.
- Do **not** add Xcode shell build-phase scripts to `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`.
- Keep `.swiftlint.yml`, `.swiftformat`, and `.pre-commit-config.yaml` in sync with `.github/workflows/swift-lint.yml`.
