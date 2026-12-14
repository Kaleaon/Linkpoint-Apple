#!/bin/sh
# Verify an iOS device build artifact (.app bundle, .xcarchive, or .ipa).
#
# Complements scripts/verify-appetize-zip.sh (which checks LC_BUILD_VERSION
# platform 7 = iOS Simulator) by confirming the device executable has:
#   1. valid .app bundle structure and Info.plist metadata
#   2. expected CFBundleIdentifier and required version/executable keys
#   3. no 32-bit armv7 in UIRequiredDeviceCapabilities
#   4. LC_BUILD_VERSION platform 2 (iOS device) via otool
#   5. arm64 architecture via lipo
#
# Usage: scripts/verify-device-app.sh <path-to-.app|.xcarchive|.ipa> [expected-bundle-id]
# Exit:  0 = all checks passed, 1 = a check failed.
set -eu

ARTIFACT="${1:?usage: verify-device-app.sh <path-to-.app|.xcarchive|.ipa> [expected-bundle-id]}"
EXPECTED_ID="${2:-app.linkpoint.viewer}"

[ -e "$ARTIFACT" ] || { echo "FAIL: no such file or directory: $ARTIFACT" >&2; exit 1; }

WORK=""
cleanup() {
  if [ -n "$WORK" ] && [ -d "$WORK" ]; then
    rm -rf "$WORK"
  fi
}
trap cleanup EXIT INT TERM

echo "== iOS device artifact check: $ARTIFACT"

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
    WORK="$(mktemp -d)"
    unzip -q "$ARTIFACT" -d "$WORK/unzipped"
    command -v python3 >/dev/null 2>&1 || { echo "FAIL: python3 is required to validate archive paths" >&2; exit 1; }
    # Reject any symlink in the extracted archive whose resolved target escapes $WORK/unzipped.
    python3 - "$WORK/unzipped" <<'PY'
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
    [ -d "$WORK/unzipped/Payload" ] || { echo "FAIL: $ARTIFACT has no Payload/ directory" >&2; exit 1; }
    APP="$(find_single_app "$WORK/unzipped/Payload")"
    ;;
  *)
    if [ -d "$ARTIFACT" ] && [ -f "$ARTIFACT/Info.plist" ]; then
      APP="$ARTIFACT"
    else
      echo "FAIL: unsupported artifact '$ARTIFACT' (expected .app, .xcarchive, or .ipa)" >&2
      exit 1
    fi
    ;;
esac

echo "OK: found .app bundle: $(basename "$APP")"

command -v python3 >/dev/null 2>&1 || { echo "FAIL: python3 is required to validate bundle paths" >&2; exit 1; }

PLIST="$APP/Info.plist"
[ ! -L "$PLIST" ] || { echo "FAIL: $PLIST must not be a symlink" >&2; exit 1; }
[ -f "$PLIST" ] || { echo "FAIL: $APP has no Info.plist" >&2; exit 1; }
python3 - "$APP" "$PLIST" <<'PY'
import os, stat, sys

app_real = os.path.realpath(sys.argv[1])
plist_path = sys.argv[2]
try:
    st = os.lstat(plist_path)
except OSError as exc:
    print(f"FAIL: cannot stat Info.plist '{plist_path}': {exc}", file=sys.stderr)
    sys.exit(1)

if stat.S_ISLNK(st.st_mode) or not stat.S_ISREG(st.st_mode):
    print(f"FAIL: Info.plist '{plist_path}' must be a regular non-symlink file", file=sys.stderr)
    sys.exit(1)

plist_real = os.path.realpath(plist_path)
try:
    contained = plist_real != app_real and os.path.commonpath([app_real, plist_real]) == app_real
except ValueError:
    contained = False

if not contained:
    print(f"FAIL: Info.plist '{plist_path}' resolves outside the .app bundle", file=sys.stderr)
    sys.exit(1)
PY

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

CAPS="$(plist_get UIRequiredDeviceCapabilities)"
case "$CAPS" in
  *armv7*) echo "FAIL: UIRequiredDeviceCapabilities still lists armv7 (32-bit; blocks iOS 17+ install)" >&2; exit 1 ;;
esac

EXEC_NAME="$(plist_get CFBundleExecutable)"
case "$EXEC_NAME" in
  ""|"."|*/*|*..*)
    echo "FAIL: invalid CFBundleExecutable '$EXEC_NAME' (must be a plain filename inside the .app bundle)" >&2
    exit 1
    ;;
esac
EXEC="$APP/$EXEC_NAME"
[ ! -L "$EXEC" ] || { echo "FAIL: executable '$EXEC_NAME' must not be a symlink" >&2; exit 1; }
[ -f "$EXEC" ] || { echo "FAIL: executable '$EXEC_NAME' not found in the .app bundle" >&2; ls "$APP" >&2; exit 1; }
python3 - "$APP" "$EXEC" <<'PY'
import os, stat, sys

app_real = os.path.realpath(sys.argv[1])
exec_path = sys.argv[2]
try:
    st = os.lstat(exec_path)
except OSError as exc:
    print(f"FAIL: cannot stat executable '{exec_path}': {exc}", file=sys.stderr)
    sys.exit(1)

if stat.S_ISLNK(st.st_mode) or not stat.S_ISREG(st.st_mode):
    print(f"FAIL: executable '{exec_path}' must be a regular non-symlink file", file=sys.stderr)
    sys.exit(1)

exec_real = os.path.realpath(exec_path)
try:
    contained = exec_real != app_real and os.path.commonpath([app_real, exec_real]) == app_real
except ValueError:
    contained = False

if not contained:
    print(f"FAIL: executable '{exec_path}' resolves outside the .app bundle", file=sys.stderr)
    sys.exit(1)
PY
echo "OK: executable present: $EXEC_NAME ($(wc -c < "$EXEC" | tr -d ' ') bytes)"

# Device-platform and architecture check.
# Mach-O LC_BUILD_VERSION platform constants: 2 = iOS (device), 7 = iOS Simulator.
if command -v otool >/dev/null 2>&1; then
  PLATFORM="$(otool -l "$EXEC" | awk '/LC_BUILD_VERSION/{found=1} found && $1=="platform"{print $2; exit}')"
  if [ "$PLATFORM" = "2" ]; then
    echo "OK: LC_BUILD_VERSION platform 2 = iOS (device)"
  elif [ -n "$PLATFORM" ]; then
    echo "FAIL: LC_BUILD_VERSION platform is $PLATFORM, expected 2 (iOS device)" >&2
    otool -l "$EXEC" | grep -A3 LC_BUILD_VERSION >&2 || true
    exit 1
  else
    echo "FAIL: no LC_BUILD_VERSION load command found in $EXEC; cannot confirm iOS device platform" >&2
    exit 1
  fi
else
  echo "WARN: otool not available on this host (not a Mac) — Mach-O platform check SKIPPED."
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

echo "PASS: $ARTIFACT is a valid iOS device arm64 build ($BUNDLE_ID)."
