#!/bin/sh
# Build linkpoint_base.xcframework (iOS Simulator, arm64) from linkpoint-base
# and install it where the Linkpoint Xcode project links it:
#   Linkpoint/Frameworks/linkpoint_base.xcframework
#
# Why this exists: 8 Swift files in this repo `import linkpoint_base`, but
# nothing produced or linked that module before 2026-12-01, so the app could
# not compile at all. linkpoint-base is a Kotlin Multiplatform project whose
# iOS targets (iosArm64, iosSimulatorArm64) emit plain .framework bundles —
# there is no XCFramework Gradle task in base — so this script builds the
# simulator framework with Gradle and wraps it with xcodebuild.
#
# Appetize only needs the simulator slice, and Appetize recommends ARM
# simulator builds, so this wraps ONLY the iosSimulatorArm64 slice.
# Add the device slice later for real-device / TestFlight builds.
#
# Usage:
#   scripts/build-linkpoint-base-xcframework.sh [path-to-linkpoint-base]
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

# Kotlin/Native framework tasks for the iosSimulatorArm64 target.
# Release is used so the Appetize build is not a -Onone debug core.
cd "$BASE"
./gradlew --no-daemon :linkReleaseFrameworkIosSimulatorArm64

FW_MATCHES="$(find "$BASE/build/bin/iosSimulatorArm64" -name '*.framework' -type d)"
FW=""
FW_COUNT=0
while IFS= read -r cand; do
  [ -n "$cand" ] || continue
  FW_COUNT=$((FW_COUNT + 1))
  FW="$cand"
done <<EOF
$FW_MATCHES
EOF
if [ "$FW_COUNT" -eq 0 ]; then
  echo "FAIL: Gradle produced no .framework under $BASE/build/bin/iosSimulatorArm64" >&2
  exit 1
elif [ "$FW_COUNT" -gt 1 ]; then
  echo "FAIL: expected exactly 1 .framework under $BASE/build/bin/iosSimulatorArm64, found $FW_COUNT:" >&2
  printf '%s\n' "$FW_MATCHES" >&2
  exit 1
fi
echo "Built framework: $FW"

rm -rf "$OUT"
mkdir -p "$(dirname "$OUT")"
xcodebuild -create-xcframework -framework "$FW" -output "$OUT"
echo "Installed XCFramework: $OUT"
ls "$OUT"
