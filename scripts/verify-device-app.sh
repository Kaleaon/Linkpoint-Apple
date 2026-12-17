#!/bin/sh
# Verify an Apple build artifact (.app bundle, .xcarchive, .ipa, or macOS .pkg).
#
# Complements scripts/verify-appetize-zip.sh (which checks LC_BUILD_VERSION
# platform 7 = iOS Simulator) by confirming the build artifact has:
#   1. valid .app bundle structure, symlink containment, and Info.plist metadata
#   2. expected CFBundleIdentifier and required version/executable keys
#   3. platform-appropriate Mach-O build platform and arm64 architecture:
#      - ios:      LC_BUILD_VERSION platform 2 (iOS device), no armv7 capability
#      - macos:    LC_BUILD_VERSION platform 1 (macOS)
#      - visionos: vtool platform XROS or 11 (visionOS device)
#   4. optional strict code signature verification (--require-signature):
#      - pkgutil --check-signature on macOS .pkg exports
#      - codesign --verify --deep --strict --verbose=2 on .app bundles
#   5. optional strict provisioning profile verification (--require-profile,
#      --expected-profile-uuid, --expected-team-id):
#      - decodes embedded.mobileprovision (iOS/visionOS) or
#        Contents/embedded.provisionprofile (macOS) via security cms -D
#      - verifies non-expiration, UUID, TeamIdentifier, and
#        application-identifier for the expected bundle ID
#
# Usage:
#   scripts/verify-device-app.sh [options] <path-to-.app|.xcarchive|.ipa|.pkg> [expected-bundle-id]
#
# Options:
#   --platform <ios|macos|visionos>  Target Apple platform (default: ios)
#   --bundle-id <bundle-id>          Expected CFBundleIdentifier (default: app.linkpoint.viewer)
#   --require-signature              Enforce codesign (and pkgutil for .pkg) signature checks
#   --require-profile                Enforce embedded provisioning profile validation
#   --expected-profile-uuid <uuid>   Require embedded profile UUID match (implies --require-profile)
#   --expected-team-id <team-id>     Require TeamIdentifier & application-identifier team match
#                                    (implies --require-profile)
#   -h, --help                       Show this help message
#
# Exit:  0 = all checks passed, 1 = a check failed.
set -eu

usage() {
  cat <<'EOF'
Usage: scripts/verify-device-app.sh [options] <path-to-.app|.xcarchive|.ipa|.pkg> [expected-bundle-id]

Options:
  --platform <ios|macos|visionos>  Target Apple platform (default: ios)
  --bundle-id <bundle-id>          Expected CFBundleIdentifier (default: app.linkpoint.viewer)
  --require-signature              Enforce codesign (and pkgutil for .pkg) signature checks
  --require-profile                Enforce embedded provisioning profile validation
  --expected-profile-uuid <uuid>   Require embedded profile UUID match (implies --require-profile)
  --expected-team-id <team-id>     Require TeamIdentifier and application-identifier match
                                   (implies --require-profile)
  -h, --help                       Show this help message
EOF
}

PLATFORM="ios"
EXPECTED_ID="app.linkpoint.viewer"
BUNDLE_ID_SET=0
REQUIRE_SIGNATURE=0
REQUIRE_PROFILE=0
EXPECTED_PROFILE_UUID=""
EXPECTED_TEAM_ID=""
ARTIFACT=""
POS_COUNT=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --platform)
      [ "$#" -ge 2 ] || { echo "FAIL: --platform requires an argument" >&2; exit 1; }
      PLATFORM="$2"
      shift 2
      ;;
    --bundle-id)
      [ "$#" -ge 2 ] || { echo "FAIL: --bundle-id requires an argument" >&2; exit 1; }
      EXPECTED_ID="$2"
      BUNDLE_ID_SET=1
      shift 2
      ;;
    --require-signature)
      REQUIRE_SIGNATURE=1
      shift
      ;;
    --require-profile)
      REQUIRE_PROFILE=1
      shift
      ;;
    --expected-profile-uuid)
      [ "$#" -ge 2 ] || { echo "FAIL: --expected-profile-uuid requires an argument" >&2; exit 1; }
      EXPECTED_PROFILE_UUID="$2"
      REQUIRE_PROFILE=1
      shift 2
      ;;
    --expected-team-id)
      [ "$#" -ge 2 ] || { echo "FAIL: --expected-team-id requires an argument" >&2; exit 1; }
      EXPECTED_TEAM_ID="$2"
      REQUIRE_PROFILE=1
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      while [ "$#" -gt 0 ]; do
        POS_COUNT=$((POS_COUNT + 1))
        if [ "$POS_COUNT" -eq 1 ]; then
          ARTIFACT="$1"
        elif [ "$POS_COUNT" -eq 2 ] && [ "$BUNDLE_ID_SET" -eq 0 ]; then
          EXPECTED_ID="$1"
          BUNDLE_ID_SET=1
        else
          echo "FAIL: unexpected argument '$1'" >&2
          usage >&2
          exit 1
        fi
        shift
      done
      ;;
    -*)
      echo "FAIL: unknown option '$1'" >&2
      usage >&2
      exit 1
      ;;
    *)
      POS_COUNT=$((POS_COUNT + 1))
      if [ "$POS_COUNT" -eq 1 ]; then
        ARTIFACT="$1"
      elif [ "$POS_COUNT" -eq 2 ] && [ "$BUNDLE_ID_SET" -eq 0 ]; then
        EXPECTED_ID="$1"
        BUNDLE_ID_SET=1
      else
        echo "FAIL: unexpected positional argument '$1'" >&2
        usage >&2
        exit 1
      fi
      shift
      ;;
  esac
done

case "$PLATFORM" in
  ios|macos|visionos) ;;
  *)
    echo "FAIL: unsupported --platform '$PLATFORM' (expected ios, macos, or visionos)" >&2
    exit 1
    ;;
esac

if [ -z "$ARTIFACT" ]; then
  usage >&2
  exit 1
fi

[ -e "$ARTIFACT" ] || { echo "FAIL: no such file or directory: $ARTIFACT" >&2; exit 1; }

WORK=""
ensure_work_dir() {
  if [ -z "$WORK" ]; then
    WORK="$(mktemp -d)"
  fi
}

cleanup() {
  if [ -n "$WORK" ] && [ -d "$WORK" ]; then
    rm -rf "$WORK"
  fi
}
trap cleanup EXIT INT TERM

echo "== Apple artifact check ($PLATFORM): $ARTIFACT"

check_symlink_containment() {
  _root="$1"
  command -v python3 >/dev/null 2>&1 || { echo "FAIL: python3 is required to validate archive paths" >&2; exit 1; }
  python3 - "$_root" <<'PY'
import os, sys

root_real = os.path.realpath(sys.argv[1])
for dirpath, dirnames, filenames in os.walk(root_real, followlinks=False):
    for name in dirnames + filenames:
        entry = os.path.join(dirpath, name)
        if os.path.islink(entry):
            target = os.path.realpath(entry)
            try:
                contained = os.path.commonpath([root_real, target]) == root_real
            except ValueError:
                contained = False
            if not contained:
                rel = os.path.relpath(entry, root_real)
                print(
                    f"FAIL: symlink '{rel}' resolves outside archive root ({os.readlink(entry)})",
                    file=sys.stderr,
                )
                sys.exit(1)
PY
}

check_regular_contained_file() {
  _bundle="$1"
  _file="$2"
  _label="$3"
  [ ! -L "$_file" ] || { echo "FAIL: $_label '$_file' must not be a symlink" >&2; exit 1; }
  [ -f "$_file" ] || { echo "FAIL: $_label not found at '$_file'" >&2; exit 1; }
  python3 - "$_bundle" "$_file" "$_label" <<'PY'
import os, stat, sys

app_real = os.path.realpath(sys.argv[1])
file_path = sys.argv[2]
label = sys.argv[3]
try:
    st = os.lstat(file_path)
except OSError as exc:
    print(f"FAIL: cannot stat {label} '{file_path}': {exc}", file=sys.stderr)
    sys.exit(1)

if stat.S_ISLNK(st.st_mode) or not stat.S_ISREG(st.st_mode):
    print(f"FAIL: {label} '{file_path}' must be a regular non-symlink file", file=sys.stderr)
    sys.exit(1)

file_real = os.path.realpath(file_path)
try:
    contained = file_real != app_real and os.path.commonpath([app_real, file_real]) == app_real
except ValueError:
    contained = False

if not contained:
    print(f"FAIL: {label} '{file_path}' resolves outside the .app bundle", file=sys.stderr)
    sys.exit(1)
PY
}

find_single_app() {
  _dir="$1"
  _matches="$(find "$_dir" -maxdepth 1 -name '*.app' -type d)"
  _app=""
  _count=0
  while IFS= read -r _cand; do
    [ -n "$_cand" ] || continue
    _count=$((_count + 1))
    _app="$_cand"
  done <<EOF
$_matches
EOF
  if [ "$_count" -ne 1 ]; then
    echo "FAIL: expected exactly 1 .app in $_dir, found $_count" >&2
    return 1
  fi
  printf '%s\n' "$_app"
}

find_single_app_recursive() {
  _dir="$1"
  _matches="$(find "$_dir" -name '*.app' -type d -prune)"
  _app=""
  _count=0
  while IFS= read -r _cand; do
    [ -n "$_cand" ] || continue
    _count=$((_count + 1))
    _app="$_cand"
  done <<EOF
$_matches
EOF
  if [ "$_count" -ne 1 ]; then
    echo "FAIL: expected exactly 1 .app in $_dir, found $_count" >&2
    return 1
  fi
  printf '%s\n' "$_app"
}

APP=""
case "$ARTIFACT" in
  *.app|*.app/)
    [ -d "$ARTIFACT" ] || { echo "FAIL: $ARTIFACT is not a directory" >&2; exit 1; }
    APP="$ARTIFACT"
    ;;
  *.xcarchive|*.xcarchive/)
    [ -d "$ARTIFACT/Products/Applications" ] || { echo "FAIL: $ARTIFACT has no Products/Applications directory" >&2; exit 1; }
    APP="$(find_single_app "$ARTIFACT/Products/Applications")"
    ;;
  *.ipa)
    [ -f "$ARTIFACT" ] || { echo "FAIL: $ARTIFACT is not a file" >&2; exit 1; }
    if [ "$PLATFORM" = "macos" ]; then
      echo "FAIL: .ipa artifacts are not valid for --platform macos (expected .pkg, .app, or .xcarchive)" >&2
      exit 1
    fi
    ensure_work_dir
    unzip -q "$ARTIFACT" -d "$WORK/unzipped"
    check_symlink_containment "$WORK/unzipped"
    [ -d "$WORK/unzipped/Payload" ] || { echo "FAIL: $ARTIFACT has no Payload/ directory" >&2; exit 1; }
    APP="$(find_single_app "$WORK/unzipped/Payload")"
    ;;
  *.pkg)
    [ -f "$ARTIFACT" ] || { echo "FAIL: $ARTIFACT is not a file" >&2; exit 1; }
    if [ "$PLATFORM" != "macos" ]; then
      echo "FAIL: .pkg artifacts are only supported with --platform macos" >&2
      exit 1
    fi
    command -v pkgutil >/dev/null 2>&1 || { echo "FAIL: pkgutil is required to verify macOS .pkg artifacts" >&2; exit 1; }
    if [ "$REQUIRE_SIGNATURE" -eq 1 ]; then
      pkgutil --check-signature "$ARTIFACT"
      echo "OK: pkgutil --check-signature passed"
    fi
    ensure_work_dir
    pkgutil --expand-full "$ARTIFACT" "$WORK/pkg-expanded"
    check_symlink_containment "$WORK/pkg-expanded"
    APP="$(find_single_app_recursive "$WORK/pkg-expanded")"
    ;;
  *)
    if [ -d "$ARTIFACT" ] && { [ -f "$ARTIFACT/Info.plist" ] || [ -f "$ARTIFACT/Contents/Info.plist" ]; }; then
      APP="$ARTIFACT"
    else
      echo "FAIL: unsupported artifact '$ARTIFACT' (expected .app, .xcarchive, .ipa, or .pkg)" >&2
      exit 1
    fi
    ;;
esac

echo "OK: found .app bundle: $(basename "$APP")"

command -v python3 >/dev/null 2>&1 || { echo "FAIL: python3 is required to validate bundle paths" >&2; exit 1; }

if [ "$PLATFORM" = "macos" ]; then
  PLIST="$APP/Contents/Info.plist"
  EXEC_DIR="$APP/Contents/MacOS"
  PROFILE_PATH="$APP/Contents/embedded.provisionprofile"
else
  PLIST="$APP/Info.plist"
  EXEC_DIR="$APP"
  PROFILE_PATH="$APP/embedded.mobileprovision"
fi

check_regular_contained_file "$APP" "$PLIST" "Info.plist"

# Read a plist key with PlistBuddy (macOS) or python3 (anywhere).
plist_get() {
  if [ -x /usr/libexec/PlistBuddy ]; then
    /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST" 2>/dev/null || true
  else
    python3 - "$PLIST" "$1" <<'PY' 2>/dev/null || true
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    d = plistlib.load(f)
v = d.get(sys.argv[2], "")
print(v if not isinstance(v, list) else ",".join(str(x) for x in v))
PY
  fi
}

BUNDLE_ID="$(plist_get CFBundleIdentifier)"
[ "$BUNDLE_ID" = "$EXPECTED_ID" ] || { echo "FAIL: CFBundleIdentifier is '$BUNDLE_ID', expected '$EXPECTED_ID'" >&2; exit 1; }
echo "OK: CFBundleIdentifier = $BUNDLE_ID"

for key in CFBundleShortVersionString CFBundleVersion CFBundleExecutable CFBundlePackageType; do
  v="$(plist_get "$key")"
  [ -n "$v" ] || { echo "FAIL: Info.plist is missing $key" >&2; exit 1; }
  echo "OK: $key = $v"
done

if [ "$PLATFORM" = "ios" ]; then
  CAPS="$(plist_get UIRequiredDeviceCapabilities)"
  case "$CAPS" in
    *armv7*) echo "FAIL: UIRequiredDeviceCapabilities still lists armv7 (32-bit; blocks iOS 17+ install)" >&2; exit 1 ;;
  esac
fi

EXEC_NAME="$(plist_get CFBundleExecutable)"
case "$EXEC_NAME" in
  ""|"."|*/*|*..*)
    echo "FAIL: invalid CFBundleExecutable '$EXEC_NAME' (must be a plain filename inside the .app bundle)" >&2
    exit 1
    ;;
esac
EXEC="$EXEC_DIR/$EXEC_NAME"
if [ ! -f "$EXEC" ] || [ -L "$EXEC" ]; then
  echo "FAIL: executable '$EXEC_NAME' not found as regular file at '$EXEC'" >&2
  ls "$EXEC_DIR" >&2 || true
  exit 1
fi
check_regular_contained_file "$APP" "$EXEC" "executable"
echo "OK: executable present: $EXEC_NAME ($(wc -c < "$EXEC" | tr -d ' ') bytes)"

# Platform and architecture checks.
# Mach-O LC_BUILD_VERSION platform constants:
#   1 = macOS, 2 = iOS (device), 7 = iOS Simulator, 11 = visionOS (XROS).
if [ "$PLATFORM" = "visionos" ]; then
  if command -v xcrun >/dev/null 2>&1 || command -v vtool >/dev/null 2>&1; then
    if command -v xcrun >/dev/null 2>&1; then
      VTOOL_OUT="$(xcrun vtool -show-build "$EXEC" 2>&1 || true)"
    else
      VTOOL_OUT="$(vtool -show-build "$EXEC" 2>&1 || true)"
    fi
    if printf '%s\n' "$VTOOL_OUT" | grep -Eq 'platform (XROS|11)([[:space:]]|$)'; then
      echo "OK: vtool build platform is visionOS (XROS / 11)"
    else
      echo "FAIL: expected visionOS platform (XROS or 11) from vtool for $EXEC" >&2
      printf '%s\n' "$VTOOL_OUT" >&2
      exit 1
    fi
  elif command -v otool >/dev/null 2>&1; then
    BIN_PLATFORM="$(otool -l "$EXEC" | awk '/LC_BUILD_VERSION/{found=1} found && $1=="platform"{print $2; exit}')"
    if [ "$BIN_PLATFORM" = "11" ]; then
      echo "OK: LC_BUILD_VERSION platform 11 = visionOS (device)"
    else
      echo "FAIL: LC_BUILD_VERSION platform is '$BIN_PLATFORM', expected 11 (visionOS)" >&2
      exit 1
    fi
  else
    echo "WARN: vtool/otool not available on this host (not a Mac) — Mach-O platform check SKIPPED."
  fi
else
  EXPECTED_LC_PLATFORM="2"
  EXPECTED_LC_LABEL="iOS (device)"
  if [ "$PLATFORM" = "macos" ]; then
    EXPECTED_LC_PLATFORM="1"
    EXPECTED_LC_LABEL="macOS"
  fi
  if command -v otool >/dev/null 2>&1; then
    BIN_PLATFORM="$(otool -l "$EXEC" | awk '/LC_BUILD_VERSION/{found=1} found && $1=="platform"{print $2; exit}')"
    if [ "$BIN_PLATFORM" = "$EXPECTED_LC_PLATFORM" ]; then
      echo "OK: LC_BUILD_VERSION platform $EXPECTED_LC_PLATFORM = $EXPECTED_LC_LABEL"
    elif [ -n "$BIN_PLATFORM" ]; then
      echo "FAIL: LC_BUILD_VERSION platform is $BIN_PLATFORM, expected $EXPECTED_LC_PLATFORM ($EXPECTED_LC_LABEL)" >&2
      otool -l "$EXEC" | grep -A3 LC_BUILD_VERSION >&2 || true
      exit 1
    else
      echo "FAIL: no LC_BUILD_VERSION load command found in $EXEC; cannot confirm $EXPECTED_LC_LABEL platform" >&2
      exit 1
    fi
  else
    echo "WARN: otool not available on this host (not a Mac) — Mach-O platform check SKIPPED."
  fi
fi

if command -v lipo >/dev/null 2>&1; then
  ARCHS="$(lipo -archs "$EXEC" 2>/dev/null || true)"
  case " $ARCHS " in
    *" arm64 "*)
      echo "OK: architectures include arm64 ($ARCHS)"
      ;;
    *)
      echo "FAIL: expected arm64 architecture in $EXEC, got '$ARCHS'" >&2
      exit 1
      ;;
  esac
else
  echo "WARN: lipo not available on this host (not a Mac) — architecture check SKIPPED."
fi

# Strict code signature verification (opt-in via --require-signature).
if [ "$REQUIRE_SIGNATURE" -eq 1 ]; then
  command -v codesign >/dev/null 2>&1 || { echo "FAIL: codesign is required when --require-signature is set" >&2; exit 1; }
  codesign --verify --deep --strict --verbose=2 "$APP"
  echo "OK: codesign --verify --deep --strict passed"
fi

# Strict embedded provisioning profile verification (opt-in via --require-profile or expected profile flags).
if [ "$REQUIRE_PROFILE" -eq 1 ]; then
  check_regular_contained_file "$APP" "$PROFILE_PATH" "embedded provisioning profile"
  command -v security >/dev/null 2>&1 || { echo "FAIL: security is required to decode embedded provisioning profiles" >&2; exit 1; }
  ensure_work_dir
  DECODED_PROFILE="$WORK/decoded-profile.plist"
  security cms -D -i "$PROFILE_PATH" > "$DECODED_PROFILE"
  python3 - "$DECODED_PROFILE" "$PLATFORM" "$EXPECTED_ID" "$EXPECTED_PROFILE_UUID" "$EXPECTED_TEAM_ID" <<'PY'
import datetime
import plistlib
import sys

plist_path, platform, expected_bundle_id, expected_uuid, expected_team_id = sys.argv[1:6]

with open(plist_path, "rb") as f:
    profile = plistlib.load(f)

if not isinstance(profile, dict):
    print("FAIL: decoded provisioning profile is not a plist dictionary", file=sys.stderr)
    sys.exit(1)

expiration = profile.get("ExpirationDate")
if not isinstance(expiration, datetime.datetime):
    print("FAIL: provisioning profile is missing a valid ExpirationDate", file=sys.stderr)
    sys.exit(1)

if expiration.tzinfo is None:
    expiration_utc = expiration.replace(tzinfo=datetime.timezone.utc)
else:
    expiration_utc = expiration.astimezone(datetime.timezone.utc)

now_utc = datetime.datetime.now(datetime.timezone.utc)
if expiration_utc <= now_utc:
    print(
        f"FAIL: provisioning profile expired at {expiration_utc.isoformat()} (now {now_utc.isoformat()})",
        file=sys.stderr,
    )
    sys.exit(1)
print(f"OK: provisioning profile ExpirationDate = {expiration_utc.isoformat()}")

uuid_val = profile.get("UUID")
if not isinstance(uuid_val, str) or not uuid_val:
    print("FAIL: provisioning profile is missing UUID", file=sys.stderr)
    sys.exit(1)
if expected_uuid and uuid_val != expected_uuid:
    print(
        f"FAIL: provisioning profile UUID is '{uuid_val}', expected '{expected_uuid}'",
        file=sys.stderr,
    )
    sys.exit(1)
print(f"OK: provisioning profile UUID = {uuid_val}")

team_ids_raw = profile.get("TeamIdentifier")
if isinstance(team_ids_raw, str):
    team_ids = [team_ids_raw]
elif isinstance(team_ids_raw, list):
    team_ids = [str(t) for t in team_ids_raw if isinstance(t, str) and t]
else:
    team_ids = []

if not team_ids:
    print("FAIL: provisioning profile is missing TeamIdentifier", file=sys.stderr)
    sys.exit(1)
if expected_team_id and expected_team_id not in team_ids:
    print(
        f"FAIL: provisioning profile TeamIdentifier {team_ids} does not contain expected '{expected_team_id}'",
        file=sys.stderr,
    )
    sys.exit(1)
print(f"OK: provisioning profile TeamIdentifier = {','.join(team_ids)}")

entitlements = profile.get("Entitlements")
if not isinstance(entitlements, dict):
    print("FAIL: provisioning profile is missing Entitlements dictionary", file=sys.stderr)
    sys.exit(1)

if platform == "macos":
    app_id = entitlements.get("com.apple.application-identifier") or entitlements.get("application-identifier")
else:
    app_id = entitlements.get("application-identifier") or entitlements.get("com.apple.application-identifier")

if not isinstance(app_id, str) or not app_id:
    print("FAIL: provisioning profile Entitlements is missing application-identifier", file=sys.stderr)
    sys.exit(1)

if expected_team_id:
    expected_app_ids = [f"{expected_team_id}.{expected_bundle_id}"]
else:
    expected_app_ids = [f"{tid}.{expected_bundle_id}" for tid in team_ids]

if app_id not in expected_app_ids:
    print(
        f"FAIL: provisioning profile application-identifier is '{app_id}', expected one of {expected_app_ids}",
        file=sys.stderr,
    )
    sys.exit(1)
print(f"OK: provisioning profile application-identifier = {app_id}")
PY
fi

echo "PASS: $ARTIFACT is a valid $PLATFORM arm64 build ($BUNDLE_ID)."
