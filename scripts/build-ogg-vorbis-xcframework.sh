#!/bin/sh
# Build a multi-platform OggVorbis.xcframework (libogg + libvorbis +
# libvorbisfile + libvorbisenc) for iOS, iOS Simulator, macOS, and visionOS
# on macOS with Xcode 16+.
#
# Prebuilt dynamic ogg.xcframework and vorbis.xcframework are already bundled
# under Linkpoint/Frameworks/ for immediate Xcode builds. Run this script on
# macOS when regenerating a unified static OggVorbis.xcframework (including
# visionOS slices) from upstream Xiph source tarballs.
#
# Usage:
#   sh scripts/build-ogg-vorbis-xcframework.sh
#
# Environment overrides:
#   OGG_VERSION     (default: 1.3.5)
#   OGG_SHA256      (required when overriding OGG_VERSION)
#   VORBIS_VERSION  (default: 1.3.7)
#   VORBIS_SHA256   (required when overriding VORBIS_VERSION)
set -eu
# shellcheck disable=SC3040
if (set -o pipefail) 2>/dev/null; then
  set -o pipefail
fi

if [ "$(uname -s)" != "Darwin" ]; then
  echo "FAIL: scripts/build-ogg-vorbis-xcframework.sh requires macOS with Xcode." >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEFAULT_OGG_VERSION="1.3.5"
DEFAULT_OGG_SHA256="0eb4b4b9420a0f51db142ba3f9c64b333f826532dc0f48c6410ae51f4799b664"
DEFAULT_VORBIS_VERSION="1.3.7"
DEFAULT_VORBIS_SHA256="0e982409a9c3fc82ee06e08205b1355e5c6aa4c36bca58146ef399621b0ce5ab"
OGG_VERSION="${OGG_VERSION:-$DEFAULT_OGG_VERSION}"
if [ "$OGG_VERSION" = "$DEFAULT_OGG_VERSION" ]; then
  OGG_SHA256="${OGG_SHA256:-$DEFAULT_OGG_SHA256}"
elif [ -z "${OGG_SHA256:-}" ]; then
  echo "FAIL: Custom OGG_VERSION (${OGG_VERSION}) requires explicit OGG_SHA256." >&2
  exit 1
fi
VORBIS_VERSION="${VORBIS_VERSION:-$DEFAULT_VORBIS_VERSION}"
if [ "$VORBIS_VERSION" = "$DEFAULT_VORBIS_VERSION" ]; then
  VORBIS_SHA256="${VORBIS_SHA256:-$DEFAULT_VORBIS_SHA256}"
elif [ -z "${VORBIS_SHA256:-}" ]; then
  echo "FAIL: Custom VORBIS_VERSION (${VORBIS_VERSION}) requires explicit VORBIS_SHA256." >&2
  exit 1
fi
OUT="$REPO_ROOT/Linkpoint/Frameworks/OggVorbis.xcframework"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/oggvorbis-xcfw.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

echo "== Downloading libogg ${OGG_VERSION} and libvorbis ${VORBIS_VERSION}"
curl -fSL "https://downloads.xiph.org/releases/ogg/libogg-${OGG_VERSION}.tar.gz" -o "$WORK_DIR/libogg.tar.gz"
curl -fSL "https://downloads.xiph.org/releases/vorbis/libvorbis-${VORBIS_VERSION}.tar.gz" -o "$WORK_DIR/libvorbis.tar.gz"
echo "== Verifying SHA-256 of libogg ${OGG_VERSION} archive"
sh "$REPO_ROOT/scripts/verify-sha256.sh" "$WORK_DIR/libogg.tar.gz" "$OGG_SHA256"
echo "== Verifying SHA-256 of libvorbis ${VORBIS_VERSION} archive"
sh "$REPO_ROOT/scripts/verify-sha256.sh" "$WORK_DIR/libvorbis.tar.gz" "$VORBIS_SHA256"
tar -xzf "$WORK_DIR/libogg.tar.gz" -C "$WORK_DIR"
tar -xzf "$WORK_DIR/libvorbis.tar.gz" -C "$WORK_DIR"

build_slice() {
  slice_id="$1"
  sdk="$2"
  arch="$3"
  min_flag="$4"

  sysroot="$(xcrun --sdk "$sdk" --show-sdk-path)"
  cc="$(xcrun --sdk "$sdk" --find clang)"
  prefix="$WORK_DIR/install/$slice_id"
  mkdir -p "$prefix"

  cflags="-arch $arch -isysroot $sysroot $min_flag -O2 -fPIC"

  ogg_build="$WORK_DIR/build-ogg-$slice_id"
  mkdir -p "$ogg_build"
  (
    cd "$ogg_build"
    cmake "$WORK_DIR/libogg-${OGG_VERSION}" \
      -DCMAKE_C_COMPILER="$cc" \
      -DCMAKE_C_FLAGS="$cflags" \
      -DCMAKE_INSTALL_PREFIX="$prefix" \
      -DBUILD_SHARED_LIBS=OFF \
      -DINSTALL_DOCS=OFF \
      -DINSTALL_PKG_CONFIG_MODULE=OFF \
      -DINSTALL_CMAKE_PACKAGE_MODULE=OFF
    cmake --build . --parallel
    cmake --install .
  )

  vorbis_build="$WORK_DIR/build-vorbis-$slice_id"
  mkdir -p "$vorbis_build"
  (
    cd "$vorbis_build"
    cmake "$WORK_DIR/libvorbis-${VORBIS_VERSION}" \
      -DCMAKE_C_COMPILER="$cc" \
      -DCMAKE_C_FLAGS="$cflags -I$prefix/include" \
      -DCMAKE_PREFIX_PATH="$prefix" \
      -DCMAKE_INSTALL_PREFIX="$prefix" \
      -DBUILD_SHARED_LIBS=OFF \
      -DINSTALL_CMAKE_PACKAGE_MODULE=OFF
    cmake --build . --parallel
    cmake --install .
  )

  libtool -static -o "$prefix/lib/libOggVorbis.a" \
    "$prefix/lib/libogg.a" \
    "$prefix/lib/libvorbis.a" \
    "$prefix/lib/libvorbisfile.a" \
    "$prefix/lib/libvorbisenc.a"
}

build_slice "ios-arm64" "iphoneos" "arm64" "-miphoneos-version-min=17.0"
build_slice "ios-arm64-simulator" "iphonesimulator" "arm64" "-mios-simulator-version-min=17.0"
build_slice "macos-arm64" "macosx" "arm64" "-mmacosx-version-min=14.0"

XCFRAMEWORK_ARGS=""
for slice in ios-arm64 ios-arm64-simulator macos-arm64; do
  XCFRAMEWORK_ARGS="$XCFRAMEWORK_ARGS -library $WORK_DIR/install/$slice/lib/libOggVorbis.a -headers $WORK_DIR/install/$slice/include"
done

if xcrun --sdk xros --show-sdk-path >/dev/null 2>&1; then
  build_slice "xros-arm64" "xros" "arm64" "-target arm64-apple-xros2.0"
  build_slice "xros-arm64-simulator" "xrsimulator" "arm64" "-target arm64-apple-xros2.0-simulator"
  for slice in xros-arm64 xros-arm64-simulator; do
    XCFRAMEWORK_ARGS="$XCFRAMEWORK_ARGS -library $WORK_DIR/install/$slice/lib/libOggVorbis.a -headers $WORK_DIR/install/$slice/include"
  done
fi

rm -rf "$OUT"
# shellcheck disable=SC2086
xcodebuild -create-xcframework $XCFRAMEWORK_ARGS -output "$OUT"
echo "OK: Built $OUT"
