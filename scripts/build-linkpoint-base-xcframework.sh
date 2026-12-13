#!/bin/sh
# Build linkpoint_base.xcframework from linkpoint-base and install it where
# the Linkpoint Xcode project links it:
#   Linkpoint/Frameworks/linkpoint_base.xcframework
#
# Why this exists: 8 Swift files in this repo `import linkpoint_base`, but
# nothing produced or linked that module before 2026-12-01, so the app could
# not compile at all. linkpoint-base is a Kotlin Multiplatform project whose
# iOS targets (iosArm64, iosSimulatorArm64) emit plain .framework bundles —
# there is no XCFramework Gradle task in base — so this script builds the
# required framework(s) with Gradle and wraps them with xcodebuild.
#
# By default this script builds ONLY the iosSimulatorArm64 slice so local
# Appetize builds stay fast. Pass --with-device to build both iosSimulatorArm64
# and iosArm64 slices for physical iOS devices, unsigned iphoneos CI, and
# TestFlight / Release archives.
#
# Usage:
#   scripts/build-linkpoint-base-xcframework.sh [--with-device] [path-to-linkpoint-base]
# Default base location: ../linkpoint-base, then ./linkpoint-base, then a
# fresh checkout of https://github.com/Kaleaon/linkpoint-base at the commit SHA
# recorded in linkpoint-base.pin into ./build-appetize/linkpoint-base.
# Requires: macOS, Xcode command-line tools, JDK 17+.
set -eu

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO_ROOT/Linkpoint/Frameworks/linkpoint_base.xcframework"
WORK="$REPO_ROOT/build-appetize"

WITH_DEVICE=0
BASE=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --with-device)
      WITH_DEVICE=1
      ;;
    -h|--help)
      echo "Usage: $0 [--with-device] [path-to-linkpoint-base]"
      exit 0
      ;;
    --*)
      echo "FAIL: unknown option: $1" >&2
      echo "Usage: $0 [--with-device] [path-to-linkpoint-base]" >&2
      exit 1
      ;;
    *)
      if [ -n "$BASE" ]; then
        echo "FAIL: unexpected extra argument: $1" >&2
        echo "Usage: $0 [--with-device] [path-to-linkpoint-base]" >&2
        exit 1
      fi
      BASE="$1"
      ;;
  esac
  shift
done

if [ -z "$BASE" ]; then
  for cand in "$REPO_ROOT/../linkpoint-base" "$REPO_ROOT/linkpoint-base"; do
    if [ -f "$cand/build.gradle.kts" ]; then BASE="$cand"; break; fi
  done
fi

if [ -z "$BASE" ]; then
  PIN_SHA="$(sh "$REPO_ROOT/scripts/read-linkpoint-base-pin.sh")"
  mkdir -p "$WORK"
  BASE="$WORK/linkpoint-base"
  if [ ! -d "$BASE/.git" ] || [ ! -f "$BASE/build.gradle.kts" ]; then
    echo "Cloning linkpoint-base at pinned SHA $PIN_SHA into $BASE"
    rm -rf "$BASE"
    mkdir -p "$BASE"
    git init "$BASE" >/dev/null
    git -C "$BASE" remote add origin https://github.com/Kaleaon/linkpoint-base.git
    git -C "$BASE" fetch --depth 1 origin "$PIN_SHA"
    git -C "$BASE" checkout --detach FETCH_HEAD
  else
    CURRENT_SHA="$(git -C "$BASE" rev-parse HEAD 2>/dev/null || true)"
    if [ "$CURRENT_SHA" != "$PIN_SHA" ]; then
      echo "Updating managed linkpoint-base clone to pinned SHA $PIN_SHA"
      git -C "$BASE" fetch --depth 1 origin "$PIN_SHA"
      git -C "$BASE" checkout --detach FETCH_HEAD
    fi
  fi
fi

echo "Using linkpoint-base at: $BASE"
command -v xcodebuild >/dev/null 2>&1 || { echo "FAIL: xcodebuild not found — this step needs macOS + Xcode." >&2; exit 1; }

find_framework() {
  target_dir="$1"
  if [ -d "$target_dir/releaseFramework/linkpoint_base.framework" ]; then
    printf '%s\n' "$target_dir/releaseFramework/linkpoint_base.framework"
  else
    find "$target_dir" -name '*.framework' -type d | head -1
  fi
}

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

# Kotlin/Native framework tasks. Release is used so neither Appetize nor device
# builds link a -Onone debug core.
cd "$BASE"
if [ "$WITH_DEVICE" = "1" ]; then
  echo "Building dual-slice linkpoint_base (iosSimulatorArm64 + iosArm64)"
  ./gradlew --no-daemon :linkReleaseFrameworkIosSimulatorArm64 :linkReleaseFrameworkIosArm64

  SIM_FW="$(find_framework "$BASE/build/bin/iosSimulatorArm64")"
  [ -n "$SIM_FW" ] || { echo "FAIL: Gradle produced no .framework under $BASE/build/bin/iosSimulatorArm64" >&2; exit 1; }
  echo "Built simulator framework: $SIM_FW"

  DEV_FW="$(find_framework "$BASE/build/bin/iosArm64")"
  [ -n "$DEV_FW" ] || { echo "FAIL: Gradle produced no .framework under $BASE/build/bin/iosArm64" >&2; exit 1; }
  echo "Built device framework: $DEV_FW"

  rm -rf "$OUT"
  mkdir -p "$(dirname "$OUT")"
  xcodebuild -create-xcframework -framework "$SIM_FW" -framework "$DEV_FW" -output "$OUT"

  [ -d "$OUT/ios-arm64" ] || { echo "FAIL: XCFramework is missing ios-arm64 slice" >&2; ls -la "$OUT" >&2; exit 1; }
  [ -d "$OUT/ios-arm64-simulator" ] || { echo "FAIL: XCFramework is missing ios-arm64-simulator slice" >&2; ls -la "$OUT" >&2; exit 1; }
else
  echo "Building simulator-only linkpoint_base (iosSimulatorArm64)"
  ./gradlew --no-daemon :linkReleaseFrameworkIosSimulatorArm64

  SIM_FW="$(find_framework "$BASE/build/bin/iosSimulatorArm64")"
  [ -n "$SIM_FW" ] || { echo "FAIL: Gradle produced no .framework under $BASE/build/bin/iosSimulatorArm64" >&2; exit 1; }
  echo "Built simulator framework: $SIM_FW"

  rm -rf "$OUT"
  mkdir -p "$(dirname "$OUT")"
  xcodebuild -create-xcframework -framework "$SIM_FW" -output "$OUT"
fi

echo "Installed XCFramework: $OUT"
ls "$OUT"
