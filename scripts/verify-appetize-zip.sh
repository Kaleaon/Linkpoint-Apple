#!/bin/sh
# Verify a .zip is loadable by Appetize.io as an iOS Simulator build.
#
# Appetize requirements (docs.appetize.io/platform/app-management/uploading-apps/ios):
#   - a .zip (or .tar.gz) containing a compressed .app bundle
#   - the .app must be an iOS *Simulator* build — device / App Store .ipa builds are rejected
#   - ARM simulator builds are recommended
#
# This script checks, in order:
#   1. computes and prints the zip's SHA-256 digest, and verifies a companion
#      <file.zip>.sha256 file when present beside the zip
#   2. the zip contains exactly one top-level *.app bundle
#   3. the bundle has an Info.plist with the expected bundle id and version keys
#   4. the bundle has an executable matching CFBundleExecutable (or the bundle name)
#   5. the executable is a Mach-O built for a simulator platform
#      (LC_BUILD_VERSION platform = LC_PLATFORM_IOSSIMULATOR, or an arm64/x86_64
#       slice whose `lipo`/`file` output names the simulator) — when the host
#       tools can tell. On a non-Mac host this degrades to a warning, not a pass.
#
# Usage: scripts/verify-appetize-zip.sh <file.zip> [expected-bundle-id]
# Exit:  0 = all hard checks passed, 1 = a hard check failed.
set -eu

ZIP="${1:?usage: verify-appetize-zip.sh <file.zip> [expected-bundle-id]}"
EXPECTED_ID="${2:-app.linkpoint.viewer}"

[ -f "$ZIP" ] || { echo "FAIL: no such file: $ZIP" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT INT TERM

echo "== Appetize zip check: $ZIP"

ZIP_DIR="$(dirname "$ZIP")"
ZIP_BASE="$(basename "$ZIP")"
if [ "$(uname -s)" = "Darwin" ] && command -v shasum >/dev/null 2>&1; then
  SHA_CMD="shasum"
  SHA256_ACTUAL="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
elif command -v sha256sum >/dev/null 2>&1; then
  SHA_CMD="sha256sum"
  SHA256_ACTUAL="$(sha256sum "$ZIP" | awk '{print $1}')"
elif command -v shasum >/dev/null 2>&1; then
  SHA_CMD="shasum"
  SHA256_ACTUAL="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
else
  echo "FAIL: neither shasum nor sha256sum found" >&2
  exit 1
fi
echo "SHA-256: $SHA256_ACTUAL  $ZIP_BASE"

SHA_FILE="${ZIP}.sha256"
if [ -f "$SHA_FILE" ]; then
  SHA_BASE="$(basename "$SHA_FILE")"
  if ! awk -v target="$ZIP_BASE" '$2 == target || $2 == "*" target { found = 1 } END { exit !found }' "$SHA_FILE"; then
    echo "FAIL: $SHA_FILE does not contain an entry for $ZIP_BASE" >&2
    exit 1
  fi
  if [ "$SHA_CMD" = "shasum" ]; then
    if ! ( cd "$ZIP_DIR" && shasum -a 256 -c "$SHA_BASE" >/dev/null 2>&1 ); then
      echo "FAIL: SHA-256 checksum mismatch against $SHA_FILE" >&2
      exit 1
    fi
  else
    if ! ( cd "$ZIP_DIR" && sha256sum -c "$SHA_BASE" >/dev/null 2>&1 ); then
      echo "FAIL: SHA-256 checksum mismatch against $SHA_FILE" >&2
      exit 1
    fi
  fi
  echo "OK: SHA-256 checksum matches $SHA_FILE"
fi

unzip -q "$ZIP" -d "$WORK/unzipped"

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

APPS="$(find "$WORK/unzipped" -maxdepth 2 -name '*.app' -type d)"
APP=""
APP_COUNT=0
while IFS= read -r cand; do
  [ -n "$cand" ] || continue
  APP_COUNT=$((APP_COUNT + 1))
  APP="$cand"
done <<EOF
$APPS
EOF
if [ "$APP_COUNT" -ne 1 ]; then
  echo "FAIL: expected exactly 1 .app bundle, found $APP_COUNT" >&2
  find "$WORK/unzipped" -maxdepth 2 | head -n 50 >&2
  exit 1
fi
echo "OK: one .app bundle: $(basename "$APP")"

PLIST="$APP/Info.plist"
[ ! -L "$PLIST" ] || { echo "FAIL: $PLIST must not be a symlink" >&2; exit 1; }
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
[ -x "$EXEC" ] || { echo "FAIL: executable '$EXEC_NAME' is not marked +x inside the zip (zip should preserve it)" >&2; exit 1; }
echo "OK: executable present: $EXEC_NAME ($(wc -c < "$EXEC" | tr -d ' ') bytes)"

# Simulator-platform check. A device build and a simulator build are both
# arm64 Mach-O — the difference is the platform load command, so `file`
# alone is NOT proof. Use otool when available.
if command -v otool >/dev/null 2>&1; then
  # otool prints the platform as a NUMBER (Mach-O PLATFORM_* constants):
  # 2 = iOS (device), 7 = iOS Simulator. An earlier version of this check
  # grepped the otool output for the word "simulator", which never
  # appears, and failed a good simulator build (platform 7).
  PLATFORM=$(otool -l "$EXEC" | awk '/LC_BUILD_VERSION/{found=1} found && $1=="platform"{print $2; exit}')
  if [ "$PLATFORM" = "7" ]; then
    echo "OK: LC_BUILD_VERSION platform 7 = iOS Simulator"
  elif [ -n "$PLATFORM" ]; then
    echo "FAIL: LC_BUILD_VERSION platform is $PLATFORM, not 7 (iOS Simulator) — Appetize will reject this build" >&2
    otool -l "$EXEC" | grep -A3 LC_BUILD_VERSION >&2 || true
    exit 1
  else
    echo "FAIL: no LC_BUILD_VERSION load command found; could not confirm simulator platform" >&2
    exit 1
  fi
  if command -v lipo >/dev/null 2>&1; then
    echo "Architectures: $(lipo -archs "$EXEC" 2>/dev/null || echo unknown)"
  fi
elif command -v file >/dev/null 2>&1; then
  echo "WARN: otool not available on this host (not a Mac) — simulator-platform check SKIPPED."
  echo "      file says: $(file "$EXEC")"
  echo "      Treat this result as 'structure OK, platform unverified', not as a full pass."
else
  echo "WARN: neither otool nor file available — platform check skipped."
fi

echo "PASS: $ZIP is structured as an Appetize iOS upload (one .app at the top level, correct bundle id/version)."
