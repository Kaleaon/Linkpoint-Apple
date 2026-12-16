#!/bin/sh
# Build linkpoint_base.xcframework from linkpoint-base and install it where
# the Linkpoint Xcode project links it:
#   Linkpoint/Frameworks/linkpoint_base.xcframework
#
# linkpoint-base is a Kotlin Multiplatform project whose Apple targets
# (iosSimulatorArm64, iosArm64, macosArm64, and visionOS targets when
# configured) emit plain .framework bundles — there is no XCFramework Gradle
# task in base — so this script builds the required framework(s) with Gradle
# and wraps them with xcodebuild.
#
# By default this script builds ONLY the iosSimulatorArm64 slice so local
# Appetize builds stay fast. Pass --with-device to build both iosSimulatorArm64
# and iosArm64 slices for physical iOS devices, unsigned iphoneos CI, and
# TestFlight / Release archives. Set LINKPOINT_BASE_SLICES to build an explicit
# multiplatform slice set (auto-detecting available Gradle link tasks).
#
# Usage:
#   scripts/build-linkpoint-base-xcframework.sh [--with-device] [path-to-linkpoint-base]
# Optional environment variables:
#   LINKPOINT_BASE_SLICES — space-separated Kotlin/Native target names to
#     build (for example: "iosSimulatorArm64 macosArm64" or
#     "iosSimulatorArm64 visionosSimulatorArm64 xrosSimulatorArm64").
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

WITH_DEVICE=0
BASE=""
MANAGED_CLONE=0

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
  MANAGED_CLONE=1
  mkdir -p "$WORK"
  BASE="$WORK/linkpoint-base"
  if [ ! -d "$BASE/.git" ] || [ ! -f "$BASE/build.gradle.kts" ]; then
    echo "Fetching pinned linkpoint-base ($PINNED_REF) into $BASE"
    rm -rf "$BASE"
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

find_framework() {
  _target_dir="$1"
  if [ -d "$_target_dir/releaseFramework/linkpoint_base.framework" ]; then
    printf '%s\n' "$_target_dir/releaseFramework/linkpoint_base.framework"
    return 0
  fi
  _matches="$(find "$_target_dir" -name '*.framework' -type d)"
  _fw=""
  _count=0
  while IFS= read -r _cand; do
    [ -n "$_cand" ] || continue
    _count=$((_count + 1))
    _fw="$_cand"
  done <<EOF
$_matches
EOF
  if [ "$_count" -eq 0 ]; then
    echo "FAIL: Gradle produced no .framework under $_target_dir" >&2
    return 1
  elif [ "$_count" -gt 1 ]; then
    echo "FAIL: expected exactly 1 .framework under $_target_dir, found $_count:" >&2
    printf '%s\n' "$_matches" >&2
    return 1
  fi
  printf '%s\n' "$_fw"
}

VIEWER_SESSION_KT="$BASE/src/commonMain/kotlin/app/linkpoint/core/ViewerSession.kt"

# Mirror cycle 657: ViewerSession's complexity/network/recovery init
# params have Kotlin defaults that do not cross into Swift, and
# Dispatchers/BasicNetworkMonitor are not re-exported through the
# generated header (same reason ShellScope.linkpointMainScope exists).
# Apply the staged ShellScope helper patch when its marker is absent;
# if upstream lands the helpers itself the guard skips the patch.
SHELLSCOPE_KT="$BASE/src/commonMain/kotlin/app/linkpoint/core/ShellScope.kt"
SHELLSCOPE_PATCH="$REPO_ROOT/docs/linkpoint-base-shellscope-session-params.patch"
if [ -f "$SHELLSCOPE_PATCH" ] && [ -f "$SHELLSCOPE_KT" ]; then
  if ! grep -q "fun linkpointDefaultDispatcher" "$SHELLSCOPE_KT"; then
    echo "Applying staged ShellScope session-params patch to $BASE"
    git -C "$BASE" apply --check "$SHELLSCOPE_PATCH"
    git -C "$BASE" apply "$SHELLSCOPE_PATCH"
  fi
fi

# Mirror cycle 652: pinned base 4fa5741c nests the ReplyTaskInventory /
# UpdateCreateInventoryItem / BulkUpdateInventory handlers inside the
# ObjectPropertiesFamily branch (missing close brace, stray close after
# BulkUpdateInventory) — Kotlin syntax error in every XCFramework slice
# (Appetize 49730240285). Apply the staged brace-placement patch when
# its marker is absent and it still applies cleanly; if upstream fixes
# the brace itself the check fails and the build proceeds unpatched.
BRACE_PATCH="$REPO_ROOT/docs/linkpoint-base-inventory-handler-brace.patch"
if [ -f "$BRACE_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "brace placement fixed by staged patch" "$VIEWER_SESSION_KT"; then
    if git -C "$BASE" apply --check "$BRACE_PATCH" 2>/dev/null; then
      echo "Applying staged inventory-handler brace patch to $BASE"
      git -C "$BASE" apply "$BRACE_PATCH"
    else
      echo "Inventory-handler brace patch does not apply (upstream changed); continuing"
    fi
  fi
fi

# Session 1370: ViewerSession.copyTaskInventoryToFolder starts with the
# Objective-C "copy" method family, so the Kotlin/Native exporter does
# not surface it to Swift under that name (Appetize 49754113901 iphoneos:
# "value of type 'ViewerSession' has no member
# 'copyTaskInventoryToFolder'", while sibling verbs compile). Apply the
# staged wrapper patch (moveTaskInventoryToFolder, the MoveTaskInventory
# protocol name) when its marker is absent; if upstream lands the
# wrapper itself the guard skips the patch.
COPYTASK_PATCH="$REPO_ROOT/docs/linkpoint-base-copytask-wrapper.patch"
if [ -f "$COPYTASK_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun moveTaskInventoryToFolder" "$VIEWER_SESSION_KT"; then
    echo "Applying staged copyTask wrapper patch to $BASE"
    git -C "$BASE" apply --check "$COPYTASK_PATCH"
    git -C "$BASE" apply "$COPYTASK_PATCH"
  fi
fi

# Apply staged wearable verbs & inventory mutations patch if upstream
# linkpoint-base has not landed it yet (idempotent).
WEARABLES_PATCH="$REPO_ROOT/docs/linkpoint-base-wearables-and-verbs.patch"
if [ -f "$WEARABLES_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "interface OutfitRlvaGate" "$VIEWER_SESSION_KT"; then
    echo "Applying staged wearable verbs patch to $BASE"
    git -C "$BASE" apply --check "$WEARABLES_PATCH"
    git -C "$BASE" apply "$WEARABLES_PATCH"
  fi
fi

# Apply staged inventory verbs patch (task inventory, deleteObject, notecard
# create/save, giveInventoryItem) if upstream linkpoint-base has not landed it
# yet (idempotent).
INVENTORY_VERBS_PATCH="$REPO_ROOT/docs/linkpoint-base-inventory-verbs.patch"
if [ -f "$INVENTORY_VERBS_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun giveInventoryItem(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged inventory verbs patch to $BASE"
    git -C "$BASE" apply --check "$INVENTORY_VERBS_PATCH"
    git -C "$BASE" apply "$INVENTORY_VERBS_PATCH"
  fi
fi

# Apply staged voice parity patch (ChatSessionRequest group voice, incoming
# ChatterBoxInvitation voice invites + MuteFlags.VOICE_CHAT filter, ICE restart
# reoffer) if upstream linkpoint-base has not landed it yet (idempotent).
VOICE_PARITY_PATCH="$REPO_ROOT/docs/linkpoint-base-voice-parity.patch"
VOICE_TYPES_KT="$BASE/src/commonMain/kotlin/app/linkpoint/core/voice/VoiceTypes.kt"
if [ -f "$VOICE_PARITY_PATCH" ] && [ -f "$VOICE_TYPES_KT" ]; then
  if ! grep -q "data class GroupVoiceCredentials" "$VOICE_TYPES_KT"; then
    echo "Applying staged voice parity patch to $BASE"
    git -C "$BASE" apply --check "$VOICE_PARITY_PATCH"
    git -C "$BASE" apply "$VOICE_PARITY_PATCH"
  fi
fi

# Apply staged Tier 1-3 live verbs patch (O-PAY-1, O-SD-1, B346-1, F120-B1,
# B8.17, U-68, U-69) if upstream linkpoint-base has not landed it yet (idempotent).
LIVE_VERBS_PATCH="$REPO_ROOT/docs/linkpoint-base-live-verbs.patch"
if [ -f "$LIVE_VERBS_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun respondToScriptDialogText" "$VIEWER_SESSION_KT"; then
    echo "Applying staged live verbs patch to $BASE"
    git -C "$BASE" apply --check "$LIVE_VERBS_PATCH"
    git -C "$BASE" apply "$LIVE_VERBS_PATCH"
  fi
fi

# Apply staged 1-on-1 resident voice signaling patch (p2pVoiceSessionId,
# startResidentVoiceCall, P2P dialog invite detection, and spatial ticker guard)
# on top of voice parity patch if upstream linkpoint-base has not landed it yet
# (idempotent).
VOICE_SIGNALING_PATCH="$REPO_ROOT/docs/linkpoint-base-voice-signaling.patch"
if [ -f "$VOICE_SIGNALING_PATCH" ] && [ -f "$VOICE_TYPES_KT" ]; then
  if ! grep -q "fun p2pVoiceSessionId(" "$VOICE_TYPES_KT"; then
    echo "Applying staged voice signaling patch to $BASE"
    git -C "$BASE" apply --check "$VOICE_SIGNALING_PATCH"
    git -C "$BASE" apply "$VOICE_SIGNALING_PATCH"
  fi
fi

# Apply staged movement, AgentPause/Resume, rebindTransport, and
# ownAvatarSitStatus exports patch if upstream linkpoint-base has not
# landed it yet (idempotent).
MOVEMENT_SIT_PATCH="$REPO_ROOT/docs/linkpoint-base-movement-and-sit-pause-handover.patch"
if [ -f "$MOVEMENT_SIT_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun sendAgentPause" "$VIEWER_SESSION_KT"; then
    echo "Applying staged movement and sit-pause-handover patch to $BASE"
    git -C "$BASE" apply --check "$MOVEMENT_SIT_PATCH"
    git -C "$BASE" apply "$MOVEMENT_SIT_PATCH"
  fi
fi

# Note on visionOS (xrosArm64 / xrosSimulatorArm64):
# Stock Kotlin/Native (including the pinned 2.4.21 toolchain in linkpoint-base)
# does not ship native xrosArm64 / xrosSimulatorArm64 targets, so applying
# docs/linkpoint-base-visionos-targets.patch breaks Gradle script compilation.
# When a caller requests xrosSimulatorArm64 or xrosArm64 in LINKPOINT_BASE_SLICES
# and linkpoint-base does not yet expose a native Gradle linkReleaseFrameworkXros*
# task, we build the ABI-identical arm64 iOS framework (iosSimulatorArm64 or
# iosArm64) and retag its Mach-O LC_BUILD_VERSION and Info.plist for visionOS
# (PLATFORM_XROSSIMULATOR = 12, PLATFORM_XROS = 11) using Apple's vtool.
synthesize_visionos_framework() {
  _src_fw="$1"
  _dst_fw="$2"
  _vtool_platform="$3"
  _sdk_name="$4"
  _plist_platform="$5"
  _min_os="2.0"

  _sdk_ver="$(xcrun --sdk "$_sdk_name" --show-sdk-version 2>/dev/null || printf '%s' "$_min_os")"
  rm -rf "$_dst_fw"
  mkdir -p "$(dirname "$_dst_fw")"
  cp -R "$_src_fw" "$_dst_fw"

  _bin="$_dst_fw/linkpoint_base"
  if [ ! -f "$_bin" ]; then
    echo "FAIL: Expected framework binary at $_bin" >&2
    return 1
  fi

  if file -b "$_bin" | grep -qi "ar archive"; then
    _obj_dir="$(dirname "$_dst_fw")/objs"
    rm -rf "$_obj_dir"
    mkdir -p "$_obj_dir"
    ( cd "$_obj_dir" && ar x "$_bin" )
    _obj_count=0
    for _obj in "$_obj_dir"/*; do
      [ -f "$_obj" ] || continue
      case "$(basename "$_obj")" in
        __.SYMDEF*) rm -f "$_obj"; continue ;;
      esac
      vtool -set-build-version "$_vtool_platform" "$_min_os" "$_sdk_ver" -replace -output "${_obj}.retagged" "$_obj"
      mv "${_obj}.retagged" "$_obj"
      _obj_count=$((_obj_count + 1))
    done
    if [ "$_obj_count" -eq 0 ]; then
      echo "FAIL: No object files extracted from static archive $_bin" >&2
      return 1
    fi
    rm -f "$_bin"
    libtool -static -o "$_bin" "$_obj_dir"/*
    rm -rf "$_obj_dir"
  else
    vtool -set-build-version "$_vtool_platform" "$_min_os" "$_sdk_ver" -replace -output "${_bin}.retagged" "$_bin"
    mv "${_bin}.retagged" "$_bin"
    codesign --force --sign - "$_bin" >/dev/null 2>&1 || true
  fi

  _plist="$_dst_fw/Info.plist"
  if [ -f "$_plist" ]; then
    python3 - "$_plist" "$_plist_platform" "$_sdk_name" "$_sdk_ver" "$_min_os" <<'PYEOF'
import plistlib, sys

plist_path, platform_name, sdk_name, sdk_ver, min_os = sys.argv[1:6]
with open(plist_path, "rb") as f:
    data = plistlib.load(f)
data["CFBundleSupportedPlatforms"] = [platform_name]
data["MinimumOSVersion"] = min_os
if "DTPlatformName" in data:
    data["DTPlatformName"] = sdk_name
if "DTSDKName" in data:
    data["DTSDKName"] = f"{sdk_name}{sdk_ver}"
with open(plist_path, "wb") as f:
    plistlib.dump(data, f)
PYEOF
  fi

  echo "Synthesized visionOS framework (${_sdk_name}, platform=${_vtool_platform}, sdk=${_sdk_ver}): $_dst_fw"
}

add_gradle_task_once() {
  _task="$1"
  case " $GRADLE_TASKS " in
    *" $_task "*) ;;
    *) GRADLE_TASKS="$GRADLE_TASKS $_task" ;;
  esac
}

# Kotlin/Native framework tasks. Release is used so neither Appetize nor device
# builds link a -Onone debug core.
cd "$BASE"
if [ -n "${LINKPOINT_BASE_SLICES:-}" ]; then
  REQUESTED_SLICES="$LINKPOINT_BASE_SLICES"
  REQUIRE_ALL="${LINKPOINT_BASE_REQUIRE_ALL_SLICES:-0}"
  AVAILABLE_TASKS="$(./gradlew --no-daemon tasks --all 2>/dev/null || true)"

  GRADLE_TASKS=""
  BUILT_TARGETS=""
  SYNTH_VISIONOS_TARGETS=""
  for target in $REQUESTED_SLICES; do
    # Uppercase first character in POSIX sh: iosSimulatorArm64 -> IosSimulatorArm64
    first_char="$(printf '%s' "$target" | cut -c1 | tr '[:lower:]' '[:upper:]')"
    rest_chars="$(printf '%s' "$target" | cut -c2-)"
    task_name="linkReleaseFramework${first_char}${rest_chars}"

    if printf '%s\n' "$AVAILABLE_TASKS" | grep -Eq "(^|[[:space:]]):?${task_name}([[:space:]]|$)"; then
      add_gradle_task_once ":$task_name"
      BUILT_TARGETS="$BUILT_TARGETS $target"
    elif [ "$target" = "iosSimulatorArm64" ]; then
      # Always attempt iosSimulatorArm64 (required for Appetize & iOS simulator CI)
      # even if `tasks --all` output was unavailable.
      add_gradle_task_once ":$task_name"
      BUILT_TARGETS="$BUILT_TARGETS $target"
    elif [ "$target" = "xrosSimulatorArm64" ] || [ "$target" = "visionosSimulatorArm64" ]; then
      echo "Kotlin/Native :$task_name not available in $BASE; will synthesize xros-arm64-simulator from iosSimulatorArm64 via vtool."
      add_gradle_task_once ":linkReleaseFrameworkIosSimulatorArm64"
      SYNTH_VISIONOS_TARGETS="$SYNTH_VISIONOS_TARGETS xrosSimulatorArm64"
    elif [ "$target" = "xrosArm64" ] || [ "$target" = "visionosArm64" ]; then
      echo "Kotlin/Native :$task_name not available in $BASE; will synthesize xros-arm64 from iosArm64 via vtool."
      add_gradle_task_once ":linkReleaseFrameworkIosArm64"
      SYNTH_VISIONOS_TARGETS="$SYNTH_VISIONOS_TARGETS xrosArm64"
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
    FW="$(find_framework "$BASE/build/bin/$target")"
    echo "Built framework ($target): $FW"
    set -- "$@" -framework "$FW"
  done

  SYNTH_ROOT="$WORK/visionos-synthesized"
  for vtarget in $SYNTH_VISIONOS_TARGETS; do
    if [ "$vtarget" = "xrosSimulatorArm64" ]; then
      SRC_FW="$(find_framework "$BASE/build/bin/iosSimulatorArm64")"
      DST_FW="$SYNTH_ROOT/xrosSimulatorArm64/linkpoint_base.framework"
      synthesize_visionos_framework "$SRC_FW" "$DST_FW" 12 xrsimulator XRSimulator
      set -- "$@" -framework "$DST_FW"
    elif [ "$vtarget" = "xrosArm64" ]; then
      SRC_FW="$(find_framework "$BASE/build/bin/iosArm64")"
      DST_FW="$SYNTH_ROOT/xrosArm64/linkpoint_base.framework"
      synthesize_visionos_framework "$SRC_FW" "$DST_FW" 11 xros XROS
      set -- "$@" -framework "$DST_FW"
    fi
  done

  if [ "$#" -eq 0 ]; then
    echo "FAIL: No .framework slices were collected." >&2
    exit 1
  fi

  rm -rf "$OUT"
  mkdir -p "$(dirname "$OUT")"
  xcodebuild -create-xcframework "$@" -output "$OUT"
  rm -rf "$SYNTH_ROOT"

  for vtarget in $SYNTH_VISIONOS_TARGETS; do
    if [ "$vtarget" = "xrosSimulatorArm64" ] && [ ! -d "$OUT/xros-arm64-simulator" ]; then
      echo "FAIL: XCFramework is missing xros-arm64-simulator slice" >&2
      ls -la "$OUT" >&2
      exit 1
    fi
    if [ "$vtarget" = "xrosArm64" ] && [ ! -d "$OUT/xros-arm64" ]; then
      echo "FAIL: XCFramework is missing xros-arm64 slice" >&2
      ls -la "$OUT" >&2
      exit 1
    fi
  done
elif [ "$WITH_DEVICE" = "1" ]; then
  echo "Building dual-slice linkpoint_base (iosSimulatorArm64 + iosArm64)"
  ./gradlew --no-daemon :linkReleaseFrameworkIosSimulatorArm64 :linkReleaseFrameworkIosArm64

  SIM_FW="$(find_framework "$BASE/build/bin/iosSimulatorArm64")"
  echo "Built simulator framework: $SIM_FW"

  DEV_FW="$(find_framework "$BASE/build/bin/iosArm64")"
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
  echo "Built simulator framework: $SIM_FW"

  rm -rf "$OUT"
  mkdir -p "$(dirname "$OUT")"
  xcodebuild -create-xcframework -framework "$SIM_FW" -output "$OUT"
fi
echo "Installed XCFramework: $OUT"
ls "$OUT"
