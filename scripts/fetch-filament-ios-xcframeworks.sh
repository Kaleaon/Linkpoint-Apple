#!/bin/sh
# Fetch Filament 1.81.0 iOS XCFrameworks and C++ headers into:
#   Linkpoint/Frameworks/Filament/include
#   Linkpoint/Frameworks/Filament/lib/*.xcframework
#
# Filament 1.81.0 publishes prebuilt iOS XCFrameworks (ios-arm64 +
# ios-arm64_x86_64-simulator) at:
#   https://github.com/google/filament/releases/download/v1.81.0/filament-v1.81.0-ios.tgz
#
# Usage:
#   sh scripts/fetch-filament-ios-xcframeworks.sh
set -eu

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEFAULT_FILAMENT_VERSION="1.81.0"
DEFAULT_FILAMENT_SHA256="faf99a72eb07b68f095d166f39722f7ebcd3ec5d1748e072f4ea5da9900a8f11"
FILAMENT_VERSION="${FILAMENT_VERSION:-$DEFAULT_FILAMENT_VERSION}"
if [ "$FILAMENT_VERSION" = "$DEFAULT_FILAMENT_VERSION" ]; then
  FILAMENT_SHA256="${FILAMENT_SHA256:-$DEFAULT_FILAMENT_SHA256}"
elif [ -z "${FILAMENT_SHA256:-}" ]; then
  echo "FAIL: Custom FILAMENT_VERSION (${FILAMENT_VERSION}) requires an explicit FILAMENT_SHA256." >&2
  exit 1
fi
ARCHIVE_URL="https://github.com/google/filament/releases/download/v${FILAMENT_VERSION}/filament-v${FILAMENT_VERSION}-ios.tgz"
DEST_DIR="$REPO_ROOT/Linkpoint/Frameworks/Filament"
SENTINEL="$DEST_DIR/.version-${FILAMENT_VERSION}-${FILAMENT_SHA256}"

if [ -f "$SENTINEL" ] && [ -d "$DEST_DIR/lib/libfilament.xcframework" ] && [ -d "$DEST_DIR/include/filament" ]; then
  echo "Filament v${FILAMENT_VERSION} iOS XCFrameworks already installed at $DEST_DIR"
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "== Downloading Filament v${FILAMENT_VERSION} iOS XCFrameworks..."
curl -fL --retry 3 --retry-delay 2 "$ARCHIVE_URL" -o "$TMP_DIR/filament-ios.tgz"

echo "== Verifying SHA-256 of Filament v${FILAMENT_VERSION} archive..."
sh "$REPO_ROOT/scripts/verify-sha256.sh" "$TMP_DIR/filament-ios.tgz" "$FILAMENT_SHA256"

echo "== Extracting Filament v${FILAMENT_VERSION}..."
tar -xzf "$TMP_DIR/filament-ios.tgz" -C "$TMP_DIR"

rm -rf "$DEST_DIR"
mkdir -p "$DEST_DIR/include" "$DEST_DIR/lib"

cp -R "$TMP_DIR/filament/include/"* "$DEST_DIR/include/"

REQUIRED_LIBS="
libfilament.xcframework
libbackend.xcframework
libfilabridge.xcframework
libfilaflat.xcframework
libutils.xcframework
libgeometry.xcframework
libsmol-v.xcframework
libzstd.xcframework
libabseil.xcframework
libibl-lite.xcframework
libshaders.xcframework
libuberarchive.xcframework
libuberzlib.xcframework
"

for lib in $REQUIRED_LIBS; do
  if [ -d "$TMP_DIR/filament/lib/$lib" ]; then
    cp -R "$TMP_DIR/filament/lib/$lib" "$DEST_DIR/lib/"
  else
    echo "FAIL: Expected $lib in Filament v${FILAMENT_VERSION} iOS archive" >&2
    exit 1
  fi
done

touch "$SENTINEL"
echo "Installed Filament v${FILAMENT_VERSION} iOS XCFrameworks in $DEST_DIR"
ls "$DEST_DIR/lib"
