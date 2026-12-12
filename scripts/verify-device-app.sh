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

APP=""
case "$ARTIFACT" in
  *.app|*.app/)
    [ -d "$ARTIFACT" ] || { echo "FAIL: $ARTIFACT is not a directory" >&2; exit 1; }
    APP="$ARTIFACT"
    ;;
  *.xcarchive|*.xcarchive/)
    [ -d "$ARTIFACT/Products/Applications" ] || { echo "FAIL: $ARTIFACT has no Products/Applications directory" >&2; exit 1; }
    APP_COUNT="$(find "$ARTIFACT/Products/Applications" -maxdepth 1 -name '*.app' -type d | wc -l | tr -d ' ')"
    [ "$APP_COUNT" = "1" ] || { echo "FAIL: expected exactly 1 .app in $ARTIFACT/Products/Applications, found $APP_COUNT" >&2; exit 1; }
    APP="$(find "$ARTIFACT/Products/Applications" -maxdepth 1 -name '*.app' -type d | head -1)"
    ;;
  *.ipa)
    [ -f "$ARTIFACT" ] || { echo "FAIL: $ARTIFACT is not a file" >&2; exit 1; }
    WORK="$(mktemp -d)"
    unzip -q "$ARTIFACT" -d "$WORK/unzipped"
    [ -d "$WORK/unzipped/Payload" ] || { echo "FAIL: $ARTIFACT has no Payload/ directory" >&2; exit 1; }
    APP_COUNT="$(find "$WORK/unzipped/Payload" -maxdepth 1 -name '*.app' -type d | wc -l | tr -d ' ')"
    [ "$APP_COUNT" = "1" ] || { echo "FAIL: expected exactly 1 .app in Payload/, found $APP_COUNT" >&2; exit 1; }
    APP="$(find "$WORK/unzipped/Payload" -maxdepth 1 -name '*.app' -type d | head -1)"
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

PLIST="$APP/Info.plist"
[ -f "$PLIST" ] || { echo "FAIL: $APP has no Info.plist" >&2; exit 1; }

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
EXEC="$APP/$EXEC_NAME"
[ -f "$EXEC" ] || { echo "FAIL: executable '$EXEC_NAME' not found in the .app bundle" >&2; ls "$APP" >&2; exit 1; }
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
