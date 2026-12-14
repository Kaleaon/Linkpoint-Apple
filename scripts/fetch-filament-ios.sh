#!/bin/sh
# Download and install the pinned Filament 1.81.0 iOS XCFrameworks and C++20
# headers into Linkpoint/Frameworks/ (gitignored, matching linkpoint_base).
#
# Usage:
#   sh scripts/fetch-filament-ios.sh
set -eu

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FW_DIR="$REPO_ROOT/Linkpoint/Frameworks"
DEFAULT_FILAMENT_VERSION="1.81.0"
DEFAULT_FILAMENT_SHA256="faf99a72eb07b68f095d166f39722f7ebcd3ec5d1748e072f4ea5da9900a8f11"
FILAMENT_VERSION="${FILAMENT_VERSION:-$DEFAULT_FILAMENT_VERSION}"
if [ "$FILAMENT_VERSION" = "$DEFAULT_FILAMENT_VERSION" ]; then
  FILAMENT_SHA256="${FILAMENT_SHA256:-$DEFAULT_FILAMENT_SHA256}"
elif [ -z "${FILAMENT_SHA256:-}" ]; then
  echo "FAIL: Custom FILAMENT_VERSION (${FILAMENT_VERSION}) requires an explicit FILAMENT_SHA256." >&2
  exit 1
fi
VERSION="$FILAMENT_VERSION"
URL="https://github.com/google/filament/releases/download/v${VERSION}/filament-v${VERSION}-ios.tgz"

REQUIRED_XCFRAMEWORKS="
libfilament.xcframework
libbackend.xcframework
libfilabridge.xcframework
libfilaflat.xcframework
libutils.xcframework
libgeometry.xcframework
libibl-lite.xcframework
libshaders.xcframework
libsmol-v.xcframework
libzstd.xcframework
libabseil.xcframework
"

ALL_PRESENT=1
for fw in $REQUIRED_XCFRAMEWORKS; do
  if [ ! -d "$FW_DIR/$fw" ]; then
    ALL_PRESENT=0
    break
  fi
done
if [ "$ALL_PRESENT" -eq 1 ] && [ -d "$FW_DIR/filament/include/filament" ]; then
  echo "Filament ${VERSION} iOS XCFrameworks and headers already installed in $FW_DIR"
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR:?}"' EXIT

echo "Downloading Filament v${VERSION} iOS SDK from $URL"
curl -fSL "$URL" -o "$TMP_DIR/filament-ios.tgz"
sh "$REPO_ROOT/scripts/verify-sha256.sh" "$TMP_DIR/filament-ios.tgz" "$FILAMENT_SHA256"
tar -xzf "$TMP_DIR/filament-ios.tgz" -C "$TMP_DIR"

mkdir -p "$FW_DIR/filament"
rm -rf "${FW_DIR:?}/filament/include"
cp -R "$TMP_DIR/filament/include" "$FW_DIR/filament/include"

for fw in $REQUIRED_XCFRAMEWORKS; do
  rm -rf "${FW_DIR:?}/${fw:?}"
  cp -R "$TMP_DIR/filament/lib/$fw" "$FW_DIR/$fw"
done

echo "Installed Filament v${VERSION} iOS XCFrameworks and headers into $FW_DIR"
