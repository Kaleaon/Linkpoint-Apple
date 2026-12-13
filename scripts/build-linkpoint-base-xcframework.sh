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
  FW_MATCHES="$(find "$BASE/build/bin/$target" -name '*.framework' -type d 2>/dev/null || true)"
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
    echo "FAIL: Gradle produced no .framework under $BASE/build/bin/$target" >&2
    exit 1
  elif [ "$FW_COUNT" -gt 1 ]; then
    echo "FAIL: expected exactly 1 .framework under $BASE/build/bin/$target, found $FW_COUNT:" >&2
    printf '%s\n' "$FW_MATCHES" >&2
    exit 1
  fi
  echo "Built framework ($target): $FW"
  set -- "$@" -framework "$FW"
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
