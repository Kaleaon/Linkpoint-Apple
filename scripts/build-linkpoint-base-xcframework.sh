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

# Apply staged directory, inspector, and profile group verbs patch
# (requestParcelInfo, requestEventInfo, searchGroups, and UDP AvatarGroupsReply
# population on AvatarProfile.groups) if upstream linkpoint-base has not
# landed it yet (idempotent).
DIRECTORY_INSPECTOR_PATCH="$REPO_ROOT/docs/linkpoint-base-directory-inspector-verbs.patch"
if [ -f "$DIRECTORY_INSPECTOR_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "suspend fun requestParcelInfo(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged directory/inspector/profile-groups patch to $BASE"
    git -C "$BASE" apply --check "$DIRECTORY_INSPECTOR_PATCH"
    git -C "$BASE" apply "$DIRECTORY_INSPECTOR_PATCH"
  fi
fi

# Apply staged directory discovery & inspector hydration patch
# (searchGroups, requestParcelInfo, requestEventInfo, requestGroupProfile)
# if neither upstream linkpoint-base nor the directory-inspector patch has
# already provided searchGroups (idempotent).
DIRECTORY_DISCOVERY_PATCH="$REPO_ROOT/docs/linkpoint-base-directory-discovery.patch"
if [ -f "$DIRECTORY_DISCOVERY_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "suspend fun searchGroups(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged directory discovery patch to $BASE"
    git -C "$BASE" apply --check "$DIRECTORY_DISCOVERY_PATCH"
    git -C "$BASE" apply "$DIRECTORY_DISCOVERY_PATCH"
  fi
fi

# Apply staged parcel administration patch (updateParcelProperties,
# updateParcelAccessList, requestParcelAccessList, returnParcelObjects)
# if upstream linkpoint-base has not landed it yet (idempotent).
PARCEL_ADMIN_PATCH="$REPO_ROOT/docs/linkpoint-base-parcel-admin.patch"
if [ -f "$PARCEL_ADMIN_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun updateParcelProperties(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged parcel admin patch to $BASE"
    git -C "$BASE" apply --check "$PARCEL_ADMIN_PATCH"
    git -C "$BASE" apply "$PARCEL_ADMIN_PATCH"
  fi
fi

# Fallback: apply staged parcel verbs patch if updateParcelProperties is still absent (idempotent).
PARCEL_VERBS_PATCH="$REPO_ROOT/docs/linkpoint-base-parcel-verbs.patch"
if [ -f "$PARCEL_VERBS_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun updateParcelProperties(" "$VIEWER_SESSION_KT"; then
    if git -C "$BASE" apply --check "$PARCEL_VERBS_PATCH" 2>/dev/null; then
      echo "Applying staged parcel verbs patch to $BASE"
      git -C "$BASE" apply "$PARCEL_VERBS_PATCH"
    else
      echo "Parcel verbs patch does not apply (upstream changed); continuing"
    fi
  fi
fi

# Apply staged IM dialog-26 teleport request patch (requestTeleport +
# PendingOffer.TeleportRequest) if upstream linkpoint-base has not
# landed it yet (idempotent).
TELEPORT_REQUEST_PATCH="$REPO_ROOT/docs/linkpoint-base-teleport-request.patch"
if [ -f "$TELEPORT_REQUEST_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun requestTeleport(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged teleport-request patch to $BASE"
    git -C "$BASE" apply --check "$TELEPORT_REQUEST_PATCH"
    git -C "$BASE" apply "$TELEPORT_REQUEST_PATCH"
  fi
fi

# Apply staged creator write verbs patch (estateOwnerId, isGodlike,
# ExtEnvironment write, settings asset upload, and transactional PBR material
# batch commits) if upstream linkpoint-base has not landed them yet (idempotent).
CREATOR_WRITE_PATCH="$REPO_ROOT/docs/linkpoint-base-creator-write-verbs.patch"
if [ -f "$CREATOR_WRITE_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun applyEnvironmentToGrid(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged creator write verbs patch to $BASE"
    git -C "$BASE" apply --check "$CREATOR_WRITE_PATCH"
    git -C "$BASE" apply "$CREATOR_WRITE_PATCH"
  fi
fi

# Apply staged conference IM patch (startConferenceIm) if upstream
# linkpoint-base has not landed it yet (idempotent). Gesture activation,
# activeGestureIds, activeGestureTriggers, and refreshActiveGestureTriggers
# now live upstream in linkpoint-base.
CONFERENCE_GESTURE_PATCH="$REPO_ROOT/docs/linkpoint-base-conference-and-gesture-triggers.patch"
if [ -f "$CONFERENCE_GESTURE_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun startConferenceIm(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged conference IM patch to $BASE"
    git -C "$BASE" apply --check "$CONFERENCE_GESTURE_PATCH"
    git -C "$BASE" apply "$CONFERENCE_GESTURE_PATCH"
  fi
fi

# Apply staged Build Studio prim creation & mutation verbs patch (createPrim,
# updateObjectTransform, updateObjectShape, updateObjectFlags, linkObjects,
# delinkObjects, duplicateObjects, deRezObjects, resetObjectScript) if upstream
# linkpoint-base has not landed them yet (idempotent).
BUILD_PRIM_VERBS_PATCH="$REPO_ROOT/docs/linkpoint-base-build-prim-verbs.patch"
if [ -f "$BUILD_PRIM_VERBS_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun createPrim(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged build prim verbs patch to $BASE"
    git -C "$BASE" apply --check "$BUILD_PRIM_VERBS_PATCH"
    git -C "$BASE" apply "$BUILD_PRIM_VERBS_PATCH"
  fi
fi

# Apply staged DeRezObject patch (takeObject, takeObjectCopy via DeRezObject
# Low 291) if upstream linkpoint-base has not landed it yet (idempotent).
DEREZ_OBJECT_PATCH="$REPO_ROOT/docs/linkpoint-base-derez-object.patch"
if [ -f "$DEREZ_OBJECT_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun takeObject(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged DeRezObject patch to $BASE"
    git -C "$BASE" apply --check "$DEREZ_OBJECT_PATCH"
    git -C "$BASE" apply "$DEREZ_OBJECT_PATCH"
  fi
fi

# Apply staged folder-level inventory sharing patch (giveInventoryFolder via
# ImprovedInstantMessage dialog 4 IM_INVENTORY_OFFERED + inventoryFolderOfferBucket)
# if upstream linkpoint-base has not landed it yet (idempotent).
GIVE_INVENTORY_FOLDER_PATCH="$REPO_ROOT/docs/linkpoint-base-give-inventory-folder.patch"
if [ -f "$GIVE_INVENTORY_FOLDER_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun giveInventoryFolder(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged give-inventory-folder patch to $BASE"
    git -C "$BASE" apply --check "$GIVE_INVENTORY_FOLDER_PATCH"
    git -C "$BASE" apply "$GIVE_INVENTORY_FOLDER_PATCH"
  fi
fi

# Apply staged World Map MapItemRequest/MapItemReply overlay patch
# (requestMapItems, mapItems SharedFlow, accountMaturityAccess) if upstream
# linkpoint-base has not landed it yet (idempotent).
MAP_ITEM_OVERLAYS_PATCH="$REPO_ROOT/docs/linkpoint-base-map-item-overlays.patch"
if [ -f "$MAP_ITEM_OVERLAYS_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun requestMapItems(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged MapItemRequest/MapItemReply overlays patch to $BASE"
    git -C "$BASE" apply --check "$MAP_ITEM_OVERLAYS_PATCH"
    git -C "$BASE" apply "$MAP_ITEM_OVERLAYS_PATCH"
  fi
fi

# Apply staged Build Studio General tab write verbs patch (setObjectName,
# setObjectDescription, setObjectPermissions, setObjectSaleInfo,
# setObjectClickAction, plus SimObject.clickAction) if upstream linkpoint-base
# has not landed them yet (idempotent).
BUILD_GENERAL_VERBS_PATCH="$REPO_ROOT/docs/linkpoint-base-build-general-verbs.patch"
if [ -f "$BUILD_GENERAL_VERBS_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun setObjectName(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged build general verbs patch to $BASE"
    git -C "$BASE" apply --check "$BUILD_GENERAL_VERBS_PATCH"
    git -C "$BASE" apply "$BUILD_GENERAL_VERBS_PATCH"
  fi
fi

# Apply staged Trust & Safety UserReport patch (Messages.userReport Low 133 +
# ViewerSession.sendUserReport) if upstream linkpoint-base has not landed it
# yet (idempotent).
USER_REPORT_PATCH="$REPO_ROOT/docs/linkpoint-base-user-report.patch"
if [ -f "$USER_REPORT_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "suspend fun sendUserReport(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged UserReport patch to $BASE"
    git -C "$BASE" apply --check "$USER_REPORT_PATCH"
    git -C "$BASE" apply "$USER_REPORT_PATCH"
  fi
fi

# Apply staged parcel land-transactions patch (buyParcel, deedParcelToGroup,
# abandonParcel, requestEstateCovenant, EstateCovenantInfo, plus ParcelBuy /
# ParcelDeedToGroup / ParcelRelease / EstateCovenantRequest / EstateCovenantReply
# wire codecs) if upstream linkpoint-base has not landed them yet (idempotent).
PARCEL_LAND_TRANSACTIONS_PATCH="$REPO_ROOT/docs/linkpoint-base-parcel-land-transactions.patch"
if [ -f "$PARCEL_LAND_TRANSACTIONS_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun buyParcel(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged parcel land-transactions patch to $BASE"
    git -C "$BASE" apply --check "$PARCEL_LAND_TRANSACTIONS_PATCH"
    git -C "$BASE" apply "$PARCEL_LAND_TRANSACTIONS_PATCH"
  fi
fi

# Apply staged directory classifieds & land sales patch (searchClassifieds,
# searchLand, DirClassifiedQuery/Reply, DirLandQuery/Reply) if upstream
# linkpoint-base has not landed them yet (idempotent).
DIRECTORY_CLASSIFIEDS_LAND_PATCH="$REPO_ROOT/docs/linkpoint-base-directory-classifieds-land.patch"
if [ -f "$DIRECTORY_CLASSIFIEDS_LAND_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "suspend fun searchClassifieds(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged directory classifieds and land sales patch to $BASE"
    git -C "$BASE" apply --check "$DIRECTORY_CLASSIFIEDS_LAND_PATCH"
    git -C "$BASE" apply "$DIRECTORY_CLASSIFIEDS_LAND_PATCH"
  fi
fi

# Apply staged script revocation & control-release patch
# (Msg.RevokePermissions Low 193, Msg.ForceScriptControlRelease Low 192,
# ViewerSession.revokePermissions, ViewerSession.forceScriptControlRelease)
# if upstream linkpoint-base has not landed them yet (idempotent).
SCRIPT_REVOCATION_PATCH="$REPO_ROOT/docs/linkpoint-base-script-revocation.patch"
if [ -f "$SCRIPT_REVOCATION_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun revokePermissions(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged script revocation patch to $BASE"
    git -C "$BASE" apply --check "$SCRIPT_REVOCATION_PATCH"
    git -C "$BASE" apply "$SCRIPT_REVOCATION_PATCH"
  fi
fi

# Apply staged profile pick/classified write verbs patch (PickInfoUpdate Low 185,
# PickDelete Low 186, ClassifiedInfoUpdate Low 45, ClassifiedDelete Low 46, and
# ViewerSession.updatePick/deletePick/updateClassified/deleteClassified alongside
# existing AvatarNotesRequest/AvatarNotesUpdate) if upstream linkpoint-base has
# not landed them yet (idempotent).
PROFILE_WRITE_VERBS_PATCH="$REPO_ROOT/docs/linkpoint-base-profile-write-verbs.patch"
if [ -f "$PROFILE_WRITE_VERBS_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun updatePick(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged profile write verbs patch to $BASE"
    git -C "$BASE" apply --check "$PROFILE_WRITE_VERBS_PATCH"
    git -C "$BASE" apply "$PROFILE_WRITE_VERBS_PATCH"
  fi
fi

# Apply staged group Land & L$ patch (PlacesQuery DFQ_GROUP_OWNED / PlacesReply,
# SetGroupContribution, GroupAccountSummary / Details / Transactions requests
# and replies, plus GroupStore StateFlows) if upstream linkpoint-base has not
# landed it yet (idempotent).
GROUP_LAND_MONEY_PATCH="$REPO_ROOT/docs/linkpoint-base-group-land-money.patch"
if [ -f "$GROUP_LAND_MONEY_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun setGroupContribution(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged group Land & L\$ patch to $BASE"
    git -C "$BASE" apply --check "$GROUP_LAND_MONEY_PATCH"
    git -C "$BASE" apply "$GROUP_LAND_MONEY_PATCH"
  fi
fi

# Apply staged Build Studio Features tab write verbs & SimObject extra-param
# hydration patch (updateObjectExtraParams, setObjectMaterial,
# updateObjectPhysics, ObjectMaterial Low 97, ObjectFlagUpdate ExtraPhysics,
# plus SimObject.material/flexibleData/lightData/lightImageData/reflectionProbeData)
# if upstream linkpoint-base has not landed them yet (idempotent).
BUILD_FEATURES_VERBS_PATCH="$REPO_ROOT/docs/linkpoint-base-build-features-verbs.patch"
if [ -f "$BUILD_FEATURES_VERBS_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun updateObjectExtraParams(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged build features verbs patch to $BASE"
    git -C "$BASE" apply --check "$BUILD_FEATURES_VERBS_PATCH"
    git -C "$BASE" apply "$BUILD_FEATURES_VERBS_PATCH"
  fi
fi

# Apply staged Region & Estate tools patch (Msg.RequestRegionInfo Low 141,
# Msg.RegionInfo Low 142, Msg.EstateOwnerMessage Low 260, Msg.LandStatRequest
# Low 421, Msg.LandStatReply Low 422, ViewerSession.requestRegionInfo,
# ViewerSession.sendEstateOwnerMessage, ViewerSession.requestLandStat)
# if upstream linkpoint-base has not landed them yet (idempotent).
REGION_ESTATE_TOOLS_PATCH="$REPO_ROOT/docs/linkpoint-base-region-estate-tools.patch"
if [ -f "$REGION_ESTATE_TOOLS_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "suspend fun requestRegionInfo(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged Region & Estate tools patch to $BASE"
    git -C "$BASE" apply --check "$REGION_ESTATE_TOOLS_PATCH"
    git -C "$BASE" apply "$REGION_ESTATE_TOOLS_PATCH"
  fi
fi

# Apply staged appleMain bulk ByteArray <-> NSData bridge helper patch
# (byteArrayToNSData, nsDataToByteArray) if upstream linkpoint-base has
# not landed it yet (idempotent).
BYTEARRAY_BRIDGE_KT="$BASE/src/appleMain/kotlin/app/linkpoint/core/AppleByteArrayBridge.kt"
BYTEARRAY_BRIDGE_PATCH="$REPO_ROOT/docs/linkpoint-base-bytearray-bridge.patch"
if [ -f "$BYTEARRAY_BRIDGE_PATCH" ]; then
  if [ ! -f "$BYTEARRAY_BRIDGE_KT" ] || ! grep -q "fun byteArrayToNSData(" "$BYTEARRAY_BRIDGE_KT"; then
    echo "Applying staged appleMain ByteArray/NSData bridge patch to $BASE"
    git -C "$BASE" apply --check "$BYTEARRAY_BRIDGE_PATCH"
    git -C "$BASE" apply "$BYTEARRAY_BRIDGE_PATCH"
  fi
fi

# Apply staged ParcelOverlay patch (Msg.ParcelOverlay Low 196,
# ParcelOverlayGrid, ViewerSession.parcelOverlay chunk reassembly)
# if upstream linkpoint-base has not landed it yet (idempotent).
PARCEL_OVERLAY_PATCH="$REPO_ROOT/docs/linkpoint-base-parcel-overlay.patch"
if [ -f "$PARCEL_OVERLAY_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "val parcelOverlay:" "$VIEWER_SESSION_KT"; then
    echo "Applying staged ParcelOverlay patch to $BASE"
    git -C "$BASE" apply --check "$PARCEL_OVERLAY_PATCH"
    git -C "$BASE" apply "$PARCEL_OVERLAY_PATCH"
  fi
fi

# Apply staged Animation Explorer patch (per-object revokePermissions,
# bounded self-avatar animation history, requestAnimationSourceMetadata,
# and decoded .anim basePriority lookup) if upstream has not landed it yet.
ANIMATION_EXPLORER_PATCH="$REPO_ROOT/docs/linkpoint-base-animation-explorer.patch"
if [ -f "$ANIMATION_EXPLORER_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun requestAnimationSourceMetadata(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged Animation Explorer patch to $BASE"
    git -C "$BASE" apply --check "$ANIMATION_EXPLORER_PATCH"
    git -C "$BASE" apply "$ANIMATION_EXPLORER_PATCH"
  fi
fi

# Apply staged script debug console & script info patch
# (CHAT_TYPE_DEBUG_MSG / llOwnerSay capture into scriptDebugMessages StateFlow,
# LandResources and AttachmentResources capability queries) if upstream
# linkpoint-base has not landed them yet (idempotent).
SCRIPT_DEBUG_INFO_PATCH="$REPO_ROOT/docs/linkpoint-base-script-debug-and-info.patch"
if [ -f "$SCRIPT_DEBUG_INFO_PATCH" ] && [ -f "$VIEWER_SESSION_KT" ]; then
  if ! grep -q "fun requestScriptResourceSummary(" "$VIEWER_SESSION_KT"; then
    echo "Applying staged script debug and info patch to $BASE"
    git -C "$BASE" apply --check "$SCRIPT_DEBUG_INFO_PATCH"
    git -C "$BASE" apply "$SCRIPT_DEBUG_INFO_PATCH"
  fi
fi

# Stock Kotlin/Native 2.4.21 does not ship xrosArm64()/xrosSimulatorArm64()
# Gradle DSL targets (see docs/MIRROR-CYCLE-634.md). Because linkpoint-base's
# appleMain uses only Foundation/CoreFoundation/CFNetwork/POSIX, we can
# synthesize valid xros-arm64 and xros-arm64-simulator static frameworks from
# the corresponding iosArm64 / iosSimulatorArm64 static frameworks by re-tagging
# every arm64 object file's LC_BUILD_VERSION via `xcrun vtool` and updating
# Info.plist (`CFBundleSupportedPlatforms` + `MinimumOSVersion`). If a future
# Kotlin/Native release provides native :linkReleaseFrameworkXros* tasks, those
# are used directly instead.
synthesize_xros_framework() {
  src_fw="$1"
  dst_fw="$2"
  vtool_platform="$3"
  plist_platform="$4"

  case "$vtool_platform" in
    visionos|visionossim|11|12) ;;
    *)
      echo "FAIL: invalid vtool platform '$vtool_platform' (expected visionos, visionossim, 11, or 12)" >&2
      exit 1
      ;;
  esac

  rm -rf "$dst_fw"
  mkdir -p "$(dirname "$dst_fw")"
  cp -R "$src_fw" "$dst_fw"

  obj_dir="$(mktemp -d "${TMPDIR:-/tmp}/linkpoint-xros-objs.XXXXXX")"
  src_bin="$dst_fw/linkpoint_base"

  python3 - "$src_bin" "$obj_dir" <<'PYEOF'
import os, sys

src_archive, out_dir = sys.argv[1], sys.argv[2]
with open(src_archive, "rb") as f:
    data = f.read()
if data[:8] != b"!<arch>\n":
    raise SystemExit(f"FAIL: {src_archive} is not a static BSD archive")

pos = 8
index = 0
while pos + 60 <= len(data):
    hdr = data[pos : pos + 60]
    raw_name = hdr[:16].decode("latin1").strip()
    size = int(hdr[48:58].decode("latin1").strip())
    pos += 60
    body = data[pos : pos + size]
    pos += size + (size & 1)
    if raw_name.startswith("#1/"):
        nlen = int(raw_name[3:])
        name = body[:nlen].rstrip(b"\x00").decode("latin1", "replace")
        body = body[nlen:]
    else:
        name = raw_name.rstrip("/")
    if name in ("__.SYMDEF", "__.SYMDEF SORTED", "__.SYMDEF_64", "__.SYMDEF_64 SORTED"):
        continue
    index += 1
    safe_name = os.path.basename(name).replace("/", "_")
    if not safe_name.endswith(".o"):
        safe_name += ".o"
    out_path = os.path.join(out_dir, f"{index:05d}_{safe_name}")
    with open(out_path, "wb") as out:
        out.write(body)

if index == 0:
    raise SystemExit(f"FAIL: no object members extracted from {src_archive}")
PYEOF

  if [ "$vtool_platform" = "12" ]; then
    expected_vtool_pattern='platform (XROSSIMULATOR|VISIONOSSIMULATOR|12)([[:space:]]|$)'
  elif [ "$vtool_platform" = "11" ]; then
    expected_vtool_pattern='platform (XROS|VISIONOS|11)([[:space:]]|$)'
  else
    expected_vtool_pattern="platform ${vtool_platform}([[:space:]]|$)"
  fi

  for obj in "$obj_dir"/*.o; do
    # vtool platform is the numeric LC_BUILD_VERSION platform ID
    # (11 = PLATFORM_VISIONOS, 12 = PLATFORM_VISIONOSSIMULATOR):
    # every name spelling is rejected by some Xcode ("unknown
    # platform: visionossimulator" on 3cbaabb1 and "unknown
    # platform: xrsimulator" on 8bc0c57e, Xcode 16.4), while
    # vtool parses the numeric ID generically.
    xcrun vtool -set-build-version "$vtool_platform" 2.0 2.0 -replace -output "$obj.xros" "$obj"
    mv "$obj.xros" "$obj"
    vtool_show="$(xcrun vtool -show-build "$obj" 2>&1)"
    if ! printf '%s\n' "$vtool_show" | grep -Eq "$expected_vtool_pattern"; then
      echo "FAIL: unexpected vtool build platform for $obj (expected $vtool_platform):" >&2
      printf '%s\n' "$vtool_show" >&2
      rm -rf "$obj_dir"
      exit 1
    fi
  done

  libtool -static -o "$src_bin" "$obj_dir"/*.o
  rm -rf "$obj_dir"

  if [ -f "$dst_fw/Info.plist" ] && [ -x /usr/libexec/PlistBuddy ]; then
    if ! /usr/libexec/PlistBuddy -c "Set :CFBundleSupportedPlatforms:0 $plist_platform" "$dst_fw/Info.plist" 2>/dev/null; then
      /usr/libexec/PlistBuddy -c "Add :CFBundleSupportedPlatforms array" "$dst_fw/Info.plist" 2>/dev/null || true
      /usr/libexec/PlistBuddy -c "Add :CFBundleSupportedPlatforms:0 string $plist_platform" "$dst_fw/Info.plist"
    fi
    /usr/libexec/PlistBuddy -c "Set :MinimumOSVersion 2.0" "$dst_fw/Info.plist" 2>/dev/null \
      || /usr/libexec/PlistBuddy -c "Add :MinimumOSVersion string 2.0" "$dst_fw/Info.plist"
  fi
}

# Kotlin/Native framework tasks. Release is used so neither Appetize nor device
# builds link a -Onone debug core.
cd "$BASE"
if [ -n "${LINKPOINT_BASE_SLICES:-}" ]; then
  REQUESTED_SLICES="$LINKPOINT_BASE_SLICES"
  REQUIRE_ALL="${LINKPOINT_BASE_REQUIRE_ALL_SLICES:-0}"
  REQUIRE_NATIVE_XROS="${LINKPOINT_BASE_REQUIRE_NATIVE_XROS:-0}"

  REQUESTS_XROS="0"
  for target in $REQUESTED_SLICES; do
    case "$target" in
      xrosArm64|xrosSimulatorArm64|visionosArm64|visionosSimulatorArm64)
        REQUESTS_XROS="1"
        ;;
    esac
  done

  # List registered Gradle task names without invoking `:tasks --all`, which
  # eagerly realizes every task in the project (including `:spotlessKotlin`,
  # whose JGit `ratchetFrom(...)` fails with MissingObjectException on shallow
  # clones). Reading `project.tasks.names` inspects registered task names lazily
  # without realizing unrelated task providers.
  GRADLE_PROBE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/linkpoint-gradle-probe.XXXXXX")"
  GRADLE_LIST_TASKS_INIT="$GRADLE_PROBE_DIR/list-tasks.gradle"
  cat > "$GRADLE_LIST_TASKS_INIT" <<'GRADLE_EOF'
gradle.projectsEvaluated {
    allprojects { p ->
        p.tasks.register("linkpointListTaskNames") {
            def prefix = p.path == ":" ? "" : p.path
            def names = p.tasks.names.collect { "${prefix}:${it}" }.sort()
            doLast {
                names.each { println it }
            }
        }
    }
}
GRADLE_EOF

  GRADLE_TASKS_ERR="$GRADLE_PROBE_DIR/tasks-stderr.log"
  GRADLE_TASKS_STATUS=0
  AVAILABLE_TASKS="$(./gradlew --no-daemon -I "$GRADLE_LIST_TASKS_INIT" -q :linkpointListTaskNames 2>"$GRADLE_TASKS_ERR")" || GRADLE_TASKS_STATUS=$?
  if [ "$GRADLE_TASKS_STATUS" -ne 0 ]; then
    echo "FAIL: Gradle task discovery (./gradlew --no-daemon -I ... :linkpointListTaskNames) failed in $BASE (exit $GRADLE_TASKS_STATUS)." >&2
    if [ -s "$GRADLE_TASKS_ERR" ]; then
      echo "--- Gradle stderr ---" >&2
      cat "$GRADLE_TASKS_ERR" >&2
    fi
    if [ -n "$AVAILABLE_TASKS" ]; then
      echo "--- Gradle stdout (last 40 lines) ---" >&2
      printf '%s\n' "$AVAILABLE_TASKS" | tail -n 40 >&2
    fi
    rm -rf "$GRADLE_PROBE_DIR"
    exit "$GRADLE_TASKS_STATUS"
  fi

  # Only probe docs/linkpoint-base-visionos-targets.patch when an xros slice is
  # explicitly requested and native :linkReleaseFrameworkXros* tasks are not yet
  # exposed (keeping iOS/macOS builds completely untouched under Kotlin 2.4.21).
  # If the pinned Kotlin/Native compiler supports xrosArm64()/xrosSimulatorArm64(),
  # the patch stays active and native tasks are used; otherwise it is reverted
  # immediately and we fall back to xcrun vtool synthesis.
  VISIONOS_TARGETS_PATCH="$REPO_ROOT/docs/linkpoint-base-visionos-targets.patch"
  if [ "$REQUESTS_XROS" = "1" ] \
    && ! printf '%s\n' "$AVAILABLE_TASKS" | grep -Eq "(^|[[:space:]]):?linkReleaseFrameworkXros(Simulator)?Arm64([[:space:]]|$)" \
    && [ -f "$VISIONOS_TARGETS_PATCH" ] \
    && [ -f "$BASE/build.gradle.kts" ] \
    && ! grep -q "xrosArm64()" "$BASE/build.gradle.kts"; then
    if git -C "$BASE" apply --check "$VISIONOS_TARGETS_PATCH" 2>/dev/null; then
      echo "Probing native Kotlin/Native visionOS targets via docs/linkpoint-base-visionos-targets.patch..."
      git -C "$BASE" apply "$VISIONOS_TARGETS_PATCH"
      PROBE_ERR="$GRADLE_PROBE_DIR/probe-stderr.log"
      PROBE_STATUS=0
      PROBED_TASKS="$(./gradlew --no-daemon -I "$GRADLE_LIST_TASKS_INIT" -q :linkpointListTaskNames 2>"$PROBE_ERR")" || PROBE_STATUS=$?
      if [ "$PROBE_STATUS" -eq 0 ] \
        && printf '%s\n' "$PROBED_TASKS" | grep -Eq "(^|[[:space:]]):?linkReleaseFrameworkXros(Simulator)?Arm64([[:space:]]|$)"; then
        echo "Native Kotlin/Native visionOS targets resolved! Keeping docs/linkpoint-base-visionos-targets.patch applied."
        AVAILABLE_TASKS="$PROBED_TASKS"
      else
        if [ "$PROBE_STATUS" -ne 0 ]; then
          echo "visionOS targets probe exited $PROBE_STATUS:" >&2
          if [ -s "$PROBE_ERR" ]; then
            tail -n 20 "$PROBE_ERR" >&2
          fi
        fi
        echo "Kotlin/Native toolchain does not yet support xrosArm64()/xrosSimulatorArm64(); reverting visionOS targets patch and using vtool fallback."
        git -C "$BASE" apply -R "$VISIONOS_TARGETS_PATCH"
      fi
    fi
  fi
  rm -rf "$GRADLE_PROBE_DIR"

  GRADLE_TASKS=""
  BUILT_TARGETS=""
  NATIVE_XROS_TARGETS=""
  SYNTH_XROS_TARGETS=""
  XROS_PROVENANCE_LINES=""
  add_gradle_task_once() {
    t="$1"
    case " $GRADLE_TASKS " in
      *" :$t "*) ;;
      *) GRADLE_TASKS="$GRADLE_TASKS :$t" ;;
    esac
  }
  append_xros_provenance() {
    line="$1"
    if [ -z "$XROS_PROVENANCE_LINES" ]; then
      XROS_PROVENANCE_LINES="$line"
    else
      XROS_PROVENANCE_LINES="$(printf '%s\n%s' "$XROS_PROVENANCE_LINES" "$line")"
    fi
  }
  for target in $REQUESTED_SLICES; do
    # Uppercase first character in POSIX sh: iosSimulatorArm64 -> IosSimulatorArm64
    first_char="$(printf '%s' "$target" | cut -c1 | tr '[:lower:]' '[:upper:]')"
    rest_chars="$(printf '%s' "$target" | cut -c2-)"
    task_name="linkReleaseFramework${first_char}${rest_chars}"

    if printf '%s\n' "$AVAILABLE_TASKS" | grep -Eq "(^|[[:space:]]):?${task_name}([[:space:]]|$)"; then
      add_gradle_task_once "$task_name"
      BUILT_TARGETS="$BUILT_TARGETS $target"
      case "$target" in
        xrosArm64|xrosSimulatorArm64|visionosArm64|visionosSimulatorArm64)
          NATIVE_XROS_TARGETS="$NATIVE_XROS_TARGETS $target"
          append_xros_provenance "$target=native (:$task_name)"
          ;;
      esac
    elif [ "$target" = "iosSimulatorArm64" ]; then
      # Always attempt iosSimulatorArm64 (required for Appetize & iOS simulator CI)
      # even if `tasks --all` output was unavailable.
      add_gradle_task_once "$task_name"
      BUILT_TARGETS="$BUILT_TARGETS $target"
    elif [ "$target" = "xrosSimulatorArm64" ] || [ "$target" = "visionosSimulatorArm64" ]; then
      if [ "$REQUIRE_NATIVE_XROS" = "1" ]; then
        echo "FAIL: LINKPOINT_BASE_REQUIRE_NATIVE_XROS=1 but native :$task_name is unavailable." >&2
        exit 1
      fi
      echo "visionOS slice provenance: xrosSimulatorArm64=vtool-synthesized (:$task_name unavailable; retagging iosSimulatorArm64 via xcrun vtool)."
      add_gradle_task_once "linkReleaseFrameworkIosSimulatorArm64"
      SYNTH_XROS_TARGETS="$SYNTH_XROS_TARGETS xrosSimulatorArm64"
      append_xros_provenance "xrosSimulatorArm64=vtool-synthesized (from iosSimulatorArm64)"
    elif [ "$target" = "xrosArm64" ] || [ "$target" = "visionosArm64" ]; then
      if [ "$REQUIRE_NATIVE_XROS" = "1" ]; then
        echo "FAIL: LINKPOINT_BASE_REQUIRE_NATIVE_XROS=1 but native :$task_name is unavailable." >&2
        exit 1
      fi
      echo "visionOS slice provenance: xrosArm64=vtool-synthesized (:$task_name unavailable; retagging iosArm64 via xcrun vtool)."
      add_gradle_task_once "linkReleaseFrameworkIosArm64"
      SYNTH_XROS_TARGETS="$SYNTH_XROS_TARGETS xrosArm64"
      append_xros_provenance "xrosArm64=vtool-synthesized (from iosArm64)"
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
  XROS_STAGE_DIR=""
  set --
  for target in $BUILT_TARGETS; do
    FW="$(find_framework "$BASE/build/bin/$target")"
    echo "Built framework ($target): $FW"
    set -- "$@" -framework "$FW"
  done

  if [ -n "$SYNTH_XROS_TARGETS" ]; then
    XROS_STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/linkpoint-xros-stage.XXXXXX")"
    for xtarget in $SYNTH_XROS_TARGETS; do
      if [ "$xtarget" = "xrosSimulatorArm64" ]; then
        SRC_FW="$(find_framework "$BASE/build/bin/iosSimulatorArm64")"
        DST_FW="$XROS_STAGE_DIR/xrosSimulatorArm64/linkpoint_base.framework"
        synthesize_xros_framework "$SRC_FW" "$DST_FW" 12 "XRSimulator"
      else
        SRC_FW="$(find_framework "$BASE/build/bin/iosArm64")"
        DST_FW="$XROS_STAGE_DIR/xrosArm64/linkpoint_base.framework"
        synthesize_xros_framework "$SRC_FW" "$DST_FW" 11 "XROS"
      fi
      echo "Synthesized visionOS framework ($xtarget): $DST_FW"
      set -- "$@" -framework "$DST_FW"
    done
  fi

  if [ "$#" -eq 0 ]; then
    echo "FAIL: No .framework slices were collected." >&2
    exit 1
  fi

  rm -rf "$OUT"
  mkdir -p "$(dirname "$OUT")"
  xcodebuild -create-xcframework "$@" -output "$OUT"
  if [ -n "$XROS_STAGE_DIR" ]; then
    rm -rf "$XROS_STAGE_DIR"
  fi
  for xtarget in $NATIVE_XROS_TARGETS $SYNTH_XROS_TARGETS; do
    if [ "$xtarget" = "xrosSimulatorArm64" ] || [ "$xtarget" = "visionosSimulatorArm64" ]; then
      if [ ! -d "$OUT/xros-arm64-simulator" ]; then
        echo "FAIL: XCFramework is missing xros-arm64-simulator slice" >&2
        ls -la "$OUT" >&2
        exit 1
      fi
    fi
    if [ "$xtarget" = "xrosArm64" ] || [ "$xtarget" = "visionosArm64" ]; then
      if [ ! -d "$OUT/xros-arm64" ]; then
        echo "FAIL: XCFramework is missing xros-arm64 slice" >&2
        ls -la "$OUT" >&2
        exit 1
      fi
    fi
  done
  if [ -n "$XROS_PROVENANCE_LINES" ]; then
    printf '%s\n' "$XROS_PROVENANCE_LINES" > "$OUT/xros-slice-provenance.txt"
    echo "=== visionOS XCFramework Slice Provenance ==="
    cat "$OUT/xros-slice-provenance.txt"
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
      {
        echo "### visionOS \`linkpoint_base.xcframework\` Slice Provenance"
        echo '```'
        cat "$OUT/xros-slice-provenance.txt"
        echo '```'
      } >> "$GITHUB_STEP_SUMMARY"
    fi
  fi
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
