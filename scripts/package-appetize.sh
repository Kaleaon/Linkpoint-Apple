#!/bin/sh
# Package Linkpoint (iOS) as an Appetize.io-loadable .zip.
#
# Appetize wants: a .zip containing ONE iOS Simulator .app bundle.
# Device / App Store .ipa builds are rejected.
#   https://docs.appetize.io/platform/app-management/uploading-apps/ios
#
# This script:
#   1. ensures Linkpoint/Frameworks/linkpoint_base.xcframework exists
#      (building it from linkpoint-base when missing — see
#       scripts/build-linkpoint-base-xcframework.sh)
#   2. builds Linkpoint for the iOS Simulator, unsigned, arm64 only
#      (CODE_SIGNING_ALLOWED=NO — Appetize runs simulator builds unsigned;
#       ARCHS=arm64 — the XCFramework carries only the arm64 simulator
#       slice, and an unpinned generic destination links x86_64)
#   3. zips the resulting Linkpoint.app at the TOP LEVEL of the zip
#      (no wrapping folder — Appetize looks for the .app in the archive)
#   4. writes build-appetize/Linkpoint.appetize.zip.sha256 with a relative
#      filename entry (<sha256>  Linkpoint.appetize.zip)
#   5. verifies the zip and checksum with scripts/verify-appetize-zip.sh
#
# Output: build-appetize/Linkpoint.appetize.zip
#         build-appetize/Linkpoint.appetize.zip.sha256
#
# Usage: scripts/package-appetize.sh [path-to-linkpoint-base]
# Optional environment variables:
#   DERIVED_DATA_PATH   Xcode DerivedData directory
#                       (default: build-appetize/DerivedData)
#   CLEAN_DERIVED_DATA  Set to 0 to reuse DERIVED_DATA_PATH for incremental
#                       builds (default: 1, clean build)
#   XCODE_DESTINATION   xcodebuild -destination value
#                       (default: generic/platform=iOS Simulator)
# Requires: macOS, Xcode. On any other OS it stops and says so — there is
# no way to produce a simulator .app without Xcode.
set -eu

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$REPO_ROOT/build-appetize"
DERIVED="${DERIVED_DATA_PATH:-$OUT_DIR/DerivedData}"
CLEAN_DERIVED="${CLEAN_DERIVED_DATA:-1}"
DESTINATION="${XCODE_DESTINATION:-generic/platform=iOS Simulator}"
ZIP_OUT="$OUT_DIR/Linkpoint.appetize.zip"
SHA_OUT="$ZIP_OUT.sha256"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "FAIL: Appetize packaging needs macOS + Xcode (xcodebuild) — this host is $(uname -s)." >&2
  echo "Run this on a Mac, or push and use the GitHub Actions workflow" >&2
  echo "(.github/workflows/appetize.yml), which runs on a macOS runner and" >&2
  echo "uploads Linkpoint.appetize.zip as a build artifact." >&2
  exit 1
fi
command -v xcodebuild >/dev/null 2>&1 || { echo "FAIL: xcodebuild not found. Install Xcode first." >&2; exit 1; }

if [ ! -d "$REPO_ROOT/Linkpoint/Frameworks/linkpoint_base.xcframework" ]; then
  echo "== linkpoint_base.xcframework missing — building it from linkpoint-base"
  sh "$REPO_ROOT/scripts/build-linkpoint-base-xcframework.sh" ${1:+"$1"}
fi

if [ ! -d "$REPO_ROOT/Linkpoint/Frameworks/Filament/lib/libfilament.xcframework" ]; then
  echo "== Filament 1.81.0 iOS XCFrameworks missing — fetching"
  sh "$REPO_ROOT/scripts/fetch-filament-ios-xcframeworks.sh"
fi

echo "== Building Linkpoint for iOS Simulator (Debug, unsigned)"
if [ "$CLEAN_DERIVED" != "0" ]; then
  rm -rf "$DERIVED"
fi
xcodebuild \
  -project "$REPO_ROOT/Linkpoint/Linkpoint.xcodeproj" \
  -scheme Linkpoint \
  -configuration Debug \
  -sdk iphonesimulator \
  -destination "$DESTINATION" \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=YES \
  BUG_REPORT_ENDPOINT="${BUG_REPORT_ENDPOINT:-}" \
  BUG_REPORT_KEY="${BUG_REPORT_KEY:-}" \
  build

APP="$DERIVED/Build/Products/Debug-iphonesimulator/Linkpoint.app"
[ -d "$APP" ] || { echo "FAIL: build finished but $APP does not exist" >&2; find "$DERIVED/Build/Products" -maxdepth 2 >&2 || true; exit 1; }

# Guard against stale test bundles when reusing DerivedData across runs.
rm -rf "$APP/PlugIns"/*.xctest
rmdir "$APP/PlugIns" 2>/dev/null || true

echo "== Zipping $APP"
rm -f "$ZIP_OUT" "$SHA_OUT"
mkdir -p "$OUT_DIR"
# Zip from inside the products dir so the .app sits at the zip's top level.
( cd "$(dirname "$APP")" && zip -r -y "$ZIP_OUT" "$(basename "$APP")" >/dev/null )
echo "Created: $ZIP_OUT ($(wc -c < "$ZIP_OUT" | tr -d ' ') bytes)"

echo "== Writing SHA-256 checksum"
if command -v shasum >/dev/null 2>&1; then
  ( cd "$OUT_DIR" && shasum -a 256 "$(basename "$ZIP_OUT")" > "$(basename "$SHA_OUT")" )
elif command -v sha256sum >/dev/null 2>&1; then
  ( cd "$OUT_DIR" && sha256sum "$(basename "$ZIP_OUT")" > "$(basename "$SHA_OUT")" )
else
  echo "FAIL: neither shasum nor sha256sum found to generate checksum" >&2
  exit 1
fi
echo "Created: $SHA_OUT ($(cat "$SHA_OUT"))"

echo "== Verifying"
sh "$REPO_ROOT/scripts/verify-appetize-zip.sh" "$ZIP_OUT"
echo "Done. Upload $ZIP_OUT at https://appetize.io/upload"
