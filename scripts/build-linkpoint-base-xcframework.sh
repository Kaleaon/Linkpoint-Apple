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
# managed shallow checkout of https://github.com/Kaleaon/linkpoint-base at the
# commit SHA pinned in linkpoint-base.rev into ./build-appetize/linkpoint-base.
#
# Environment overrides:
#   LINKPOINT_BASE_REF=<sha-or-ref>   Override the commit SHA read from linkpoint-base.rev.
#   LINKPOINT_BASE_ALLOW_UNPINNED=1   Allow building against a sibling/explicit checkout
#                                     whose HEAD differs from the pinned SHA.
# Requires: macOS, Xcode command-line tools, JDK 17+.
set -eu

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO_ROOT/Linkpoint/Frameworks/linkpoint_base.xcframework"
WORK="$REPO_ROOT/build-appetize"
PIN_FILE="$REPO_ROOT/linkpoint-base.rev"
BASE_REPO_URL="https://github.com/Kaleaon/linkpoint-base"

validate_sha40() {
  _sha="$1"
  case "$_sha" in
    *[!0123456789abcdef]*|"") return 1 ;;
  esac
  [ "${#_sha}" -eq 40 ]
}

if [ -n "${LINKPOINT_BASE_REF:-}" ]; then
  PINNED_REF="$LINKPOINT_BASE_REF"
  REF_IS_OVERRIDE=1
  PIN_SOURCE="LINKPOINT_BASE_REF"
else
  if [ ! -f "$PIN_FILE" ]; then
    echo "FAIL: Missing $PIN_FILE. Expected a 40-character lowercase hex commit SHA for Kaleaon/linkpoint-base." >&2
    exit 1
  fi
  PINNED_REF="$(tr -d '\r' < "$PIN_FILE")"
  if ! validate_sha40 "$PINNED_REF"; then
    echo "FAIL: Invalid commit SHA in $PIN_FILE: '$PINNED_REF' (expected a 40-character lowercase hexadecimal commit SHA)." >&2
    exit 1
  fi
  REF_IS_OVERRIDE=0
  PIN_SOURCE="$PIN_FILE"
fi

BASE="${1:-}"
MANAGED_CLONE=0
if [ -z "$BASE" ]; then
  for cand in "$REPO_ROOT/../linkpoint-base" "$REPO_ROOT/linkpoint-base"; do
    if [ -f "$cand/build.gradle.kts" ]; then BASE="$cand"; break; fi
  done
fi
if [ -z "$BASE" ]; then
  MANAGED_CLONE=1
  mkdir -p "$WORK"
  BASE="$WORK/linkpoint-base"
  if [ ! -d "$BASE/.git" ]; then
    echo "Fetching pinned linkpoint-base ($PINNED_REF) into $BASE"
    mkdir -p "$BASE"
    git -C "$BASE" init -q
    if git -C "$BASE" remote get-url origin >/dev/null 2>&1; then
      git -C "$BASE" remote set-url origin "$BASE_REPO_URL"
    else
      git -C "$BASE" remote add origin "$BASE_REPO_URL"
    fi
    git -C "$BASE" fetch --depth 1 origin "$PINNED_REF"
    git -C "$BASE" checkout --detach FETCH_HEAD
  else
    CURRENT_SHA="$(git -C "$BASE" rev-parse HEAD 2>/dev/null || true)"
    if [ "$REF_IS_OVERRIDE" -eq 1 ] && ! validate_sha40 "$PINNED_REF"; then
      echo "Updating $BASE to ref $PINNED_REF"
      git -C "$BASE" fetch --depth 1 origin "$PINNED_REF"
      git -C "$BASE" checkout --detach FETCH_HEAD
    elif [ "$CURRENT_SHA" != "$PINNED_REF" ]; then
      echo "Updating $BASE from ${CURRENT_SHA:-<none>} to $PINNED_REF"
      git -C "$BASE" fetch --depth 1 origin "$PINNED_REF"
      git -C "$BASE" checkout --detach FETCH_HEAD
    fi
  fi
fi

if [ "$MANAGED_CLONE" -eq 0 ]; then
  if [ ! -d "$BASE" ]; then
    echo "FAIL: linkpoint-base directory not found: $BASE" >&2
    exit 1
  fi
  ACTUAL_SHA="$(git -C "$BASE" rev-parse HEAD 2>/dev/null || true)"
  if [ "$REF_IS_OVERRIDE" -eq 1 ] && ! validate_sha40 "$PINNED_REF"; then
    EXPECTED_SHA="$(git -C "$BASE" rev-parse --verify "${PINNED_REF}^{commit}" 2>/dev/null || git -C "$BASE" rev-parse --verify "origin/${PINNED_REF}^{commit}" 2>/dev/null || printf '%s' "$PINNED_REF")"
  else
    EXPECTED_SHA="$PINNED_REF"
  fi
  if [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
    if [ "${LINKPOINT_BASE_ALLOW_UNPINNED:-0}" = "1" ]; then
      echo "WARNING: linkpoint-base at $BASE is at ${ACTUAL_SHA:-<not a git repo>}, expected $EXPECTED_SHA (continuing because LINKPOINT_BASE_ALLOW_UNPINNED=1)." >&2
    else
      echo "FAIL: linkpoint-base at $BASE is at commit ${ACTUAL_SHA:-<not a git repo>}, but expected $EXPECTED_SHA (from $PIN_SOURCE)." >&2
      echo "Fix by checking out the pinned commit:" >&2
      echo "  git -C \"$BASE\" fetch origin $EXPECTED_SHA && git -C \"$BASE\" checkout --detach $EXPECTED_SHA" >&2
      echo "Or override for local development:" >&2
      echo "  LINKPOINT_BASE_ALLOW_UNPINNED=1 sh scripts/build-linkpoint-base-xcframework.sh \"$BASE\"" >&2
      exit 1
    fi
  fi
fi
echo "Using linkpoint-base at: $BASE (commit $(git -C "$BASE" rev-parse HEAD 2>/dev/null || echo unknown))"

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
