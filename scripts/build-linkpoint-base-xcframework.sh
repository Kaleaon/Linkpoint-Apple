#!/bin/sh
# Build multi-slice linkpoint_base.xcframework (iOS Simulator, iOS device,
# macOS arm64, and visionOS slices when exposed by linkpoint-base) and
# install it where the Linkpoint Xcode project links it:
#   Linkpoint/Frameworks/linkpoint_base.xcframework
#
# linkpoint-base is a Kotlin Multiplatform project whose Apple targets
# (iosSimulatorArm64, iosArm64, macosArm64, and visionOS targets when
# configured) emit plain .framework bundles. This script queries the
# available Gradle `:linkReleaseFramework*` tasks (or honors an explicit
# `LINKPOINT_BASE_SLICES` space-separated list of target names), builds each
# available slice, and packages them into a single XCFramework with
# `xcodebuild -create-xcframework`.
#
# Usage:
#   scripts/build-linkpoint-base-xcframework.sh [path-to-linkpoint-base]
# Optional environment variables:
#   LINKPOINT_BASE_SLICES — space-separated Kotlin/Native target names to
#     build (default: auto-detect from iosSimulatorArm64 iosArm64 macosArm64
#     visionosSimulatorArm64 visionosArm64 xrosSimulatorArm64 xrosArm64).
#   LINKPOINT_BASE_REQUIRE_ALL_SLICES — set to 1 to fail if any requested
#     slice does not have a corresponding Gradle task.
# Default base location: ../linkpoint-base, then ./linkpoint-base, then a
# fresh clone of https://github.com/Kaleaon/linkpoint-base into ./build-appetize/.
# Requires: macOS, Xcode command-line tools, JDK 17+.
set -eu

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO_ROOT/Linkpoint/Frameworks/linkpoint_base.xcframework"
WORK="$REPO_ROOT/build-appetize"

BASE="${1:-}"
if [ -z "$BASE" ]; then
  for cand in "$REPO_ROOT/../linkpoint-base" "$REPO_ROOT/linkpoint-base"; do
    if [ -f "$cand/build.gradle.kts" ]; then BASE="$cand"; break; fi
  done
fi
if [ -z "$BASE" ]; then
  mkdir -p "$WORK"
  BASE="$WORK/linkpoint-base"
  if [ ! -f "$BASE/build.gradle.kts" ]; then
    echo "Cloning linkpoint-base into $BASE"
    git clone --depth 1 https://github.com/Kaleaon/linkpoint-base "$BASE"
  fi
fi
echo "Using linkpoint-base at: $BASE"

command -v xcodebuild >/dev/null 2>&1 || { echo "FAIL: xcodebuild not found — this step needs macOS + Xcode." >&2; exit 1; }

# Apply staged wearable verbs & inventory mutations patch if upstream
# linkpoint-base has not landed it yet (idempotent).
WEARABLES_PATCH="$REPO_ROOT/docs/linkpoint-base-wearables-and-verbs.patch"
VIEWER_SESSION_KT="$BASE/src/commonMain/kotlin/app/linkpoint/core/ViewerSession.kt"
if [ -f "$WEARABLES_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "interface OutfitRlvaGate" "$VIEWER_SESSION_KT"; then
    echo "Applying staged wearable verbs patch to $BASE"
    git -C "$BASE" apply --check "$WEARABLES_PATCH"
    git -C "$BASE" apply "$WEARABLES_PATCH"
  fi
fi

REQUESTED_SLICES="${LINKPOINT_BASE_SLICES:-iosSimulatorArm64 iosArm64 macosArm64 visionosSimulatorArm64 visionosArm64 xrosSimulatorArm64 xrosArm64}"
REQUIRE_ALL="${LINKPOINT_BASE_REQUIRE_ALL_SLICES:-0}"

cd "$BASE"
AVAILABLE_TASKS="$(./gradlew --no-daemon tasks --all 2>/dev/null || true)"

# Build each requested slice whose Gradle link task exists.
# Release is used so packaged builds do not ship an -Onone debug core.
GRADLE_TASKS=""
BUILT_TARGETS=""
for target in $REQUESTED_SLICES; do
  # Uppercase first character in POSIX sh: iosSimulatorArm64 -> IosSimulatorArm64
  first_char="$(printf '%s' "$target" | cut -c1 | tr '[:lower:]' '[:upper:]')"
  rest_chars="$(printf '%s' "$target" | cut -c2-)"
  task_name="linkReleaseFramework${first_char}${rest_chars}"

  if printf '%s\n' "$AVAILABLE_TASKS" | grep -Eq "(^|[[:space:]]):?${task_name}([[:space:]]|$)"; then
    GRADLE_TASKS="$GRADLE_TASKS :$task_name"
    BUILT_TARGETS="$BUILT_TARGETS $target"
  elif [ "$target" = "iosSimulatorArm64" ]; then
    # Always attempt iosSimulatorArm64 (required for Appetize & iOS simulator CI)
    # even if `tasks --all` output was unavailable.
    GRADLE_TASKS="$GRADLE_TASKS :$task_name"
    BUILT_TARGETS="$BUILT_TARGETS $target"
  elif [ "$REQUIRE_ALL" = "1" ]; then
    echo "FAIL: Gradle task :$task_name not found in $BASE" >&2
    exit 1
  else
    echo "Skipping unavailable linkpoint-base target: $target (:$task_name not defined)"
  fi
done

if [ -z "$GRADLE_TASKS" ]; then
  echo "FAIL: No Kotlin/Native linkReleaseFramework tasks resolved for slices: $REQUESTED_SLICES" >&2
  exit 1
fi

echo "Building linkpoint-base Gradle tasks:$GRADLE_TASKS"
# shellcheck disable=SC2086
./gradlew --no-daemon $GRADLE_TASKS

# Collect produced .framework bundles into positional arguments for xcodebuild.
set --
for target in $BUILT_TARGETS; do
  FW="$(find "$BASE/build/bin/$target" -name '*.framework' -type d 2>/dev/null | head -1 || true)"
  if [ -n "$FW" ]; then
    echo "Built framework ($target): $FW"
    set -- "$@" -framework "$FW"
  else
    echo "FAIL: Gradle produced no .framework under $BASE/build/bin/$target" >&2
    exit 1
  fi
done

if [ "$#" -eq 0 ]; then
  echo "FAIL: No .framework slices were collected." >&2
  exit 1
fi

rm -rf "$OUT"
mkdir -p "$(dirname "$OUT")"
xcodebuild -create-xcframework "$@" -output "$OUT"
echo "Installed XCFramework: $OUT"
ls "$OUT"
