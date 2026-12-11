# AGENTS.md — Linkpoint-Apple

## `linkpoint-base` Commit Pinning

`Linkpoint-Apple` pins its shared Kotlin Multiplatform core (`Kaleaon/linkpoint-base`) to a single 40-character lowercase hexadecimal commit SHA in `linkpoint-base.rev` at the repository root.

- **Never** put a branch name, tag, short SHA, or blank content in `linkpoint-base.rev`. Both CI (`.github/workflows/appetize.yml`) and `scripts/build-linkpoint-base-xcframework.sh` reject anything other than a 40-character lowercase hex SHA.
- When bumping `linkpoint-base.rev`, update any affected Swift callers in the same pull request. `.github/workflows/appetize.yml` triggers automatically on `linkpoint-base.rev` changes and uploads `linkpoint_base.h` as the `linkpoint-base-header` artifact for interop verification.
- Never commit generated XCFramework binaries or Appetize build outputs (`Linkpoint/Frameworks/*.xcframework/`, `build-appetize/`, `build-test/`, `*.appetize.zip`).

## Build & Verification Commands

### Pure-Swift Unit Tests (macOS & Linux)

```sh
swift test
```

### Pinned iOS XCFramework & Appetize Build (macOS with Xcode 16+ & JDK 17)

```sh
# Fetch the pinned linkpoint-base.rev commit into build-appetize/linkpoint-base and build the XCFramework:
sh scripts/build-linkpoint-base-xcframework.sh

# Or build from a sibling checkout (HEAD must match linkpoint-base.rev):
sh scripts/build-linkpoint-base-xcframework.sh ../linkpoint-base

# Package the iOS Simulator .app for Appetize and verify the resulting zip:
sh scripts/package-appetize.sh
sh scripts/verify-appetize-zip.sh build-appetize/Linkpoint.appetize.zip app.linkpoint.viewer
```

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

## Script Compatibility

Keep `scripts/build-linkpoint-base-xcframework.sh`, `scripts/package-appetize.sh`, and `scripts/verify-appetize-zip.sh` POSIX `sh` compatible (`.github/workflows/appetize.yml` invokes them via `sh`).
