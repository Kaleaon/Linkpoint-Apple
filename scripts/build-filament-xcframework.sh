#!/bin/sh
# Package Filament v1.81.0 iOS and macOS Metal static libraries and C++ headers
# into Linkpoint/Frameworks/Filament.xcframework for ios-arm64,
# ios-arm64-simulator, and macos-arm64.
#
# Excludes libfilamat (on-device shader compiler — Apple targets load only
# pre-compiled v81 Metal .filamat bundles from Linkpoint/Materials/) and
# libibl-lite (duplicate object files with libibl).
#
# Usage:
#   sh scripts/build-filament-xcframework.sh [ios-filament-dir] [macos-filament-dir]
#
# Environment overrides:
#   FILAMENT_VERSION     (default: 1.81.0)
#   FILAMENT_SHA256      (required when overriding FILAMENT_VERSION)
#   FILAMENT_MAC_SHA256  (required when overriding FILAMENT_VERSION)
#   LLVM_AR              (optional path to llvm-ar on Linux)
set -eu
# shellcheck disable=SC3040
if (set -o pipefail) 2>/dev/null; then
  set -o pipefail
fi

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEFAULT_FILAMENT_VERSION="1.81.0"
DEFAULT_FILAMENT_SHA256="faf99a72eb07b68f095d166f39722f7ebcd3ec5d1748e072f4ea5da9900a8f11"
DEFAULT_FILAMENT_MAC_SHA256="dd4dd2db2a27b188e22aac7feb39e1dd06091c5131a42cc581cf8e6d8755cc1c"
FILAMENT_VERSION="${FILAMENT_VERSION:-$DEFAULT_FILAMENT_VERSION}"
if [ "$FILAMENT_VERSION" = "$DEFAULT_FILAMENT_VERSION" ]; then
  FILAMENT_SHA256="${FILAMENT_SHA256:-$DEFAULT_FILAMENT_SHA256}"
  FILAMENT_MAC_SHA256="${FILAMENT_MAC_SHA256:-$DEFAULT_FILAMENT_MAC_SHA256}"
else
  if [ -z "${FILAMENT_SHA256:-}" ] || [ -z "${FILAMENT_MAC_SHA256:-}" ]; then
    echo "FAIL: Custom FILAMENT_VERSION (${FILAMENT_VERSION}) requires explicit FILAMENT_SHA256 and FILAMENT_MAC_SHA256." >&2
    exit 1
  fi
fi
OUT="$REPO_ROOT/Linkpoint/Frameworks/Filament.xcframework"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/filament-xcfw.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

FILAMENT_IOS_DIR="${1:-}"
FILAMENT_MAC_DIR="${2:-}"

if [ -z "$FILAMENT_IOS_DIR" ]; then
  IOS_TARBALL="$WORK_DIR/filament-v${FILAMENT_VERSION}-ios.tgz"
  IOS_URL="https://github.com/google/filament/releases/download/v${FILAMENT_VERSION}/filament-v${FILAMENT_VERSION}-ios.tgz"
  echo "== Downloading Filament v${FILAMENT_VERSION} iOS release"
  curl -fSL "$IOS_URL" -o "$IOS_TARBALL"
  echo "== Verifying SHA-256 of Filament v${FILAMENT_VERSION} iOS archive"
  sh "$REPO_ROOT/scripts/verify-sha256.sh" "$IOS_TARBALL" "$FILAMENT_SHA256"
  mkdir -p "$WORK_DIR/ios-sdk"
  tar -xzf "$IOS_TARBALL" -C "$WORK_DIR/ios-sdk"
  FILAMENT_IOS_DIR="$WORK_DIR/ios-sdk/filament"
fi

if [ -z "$FILAMENT_MAC_DIR" ]; then
  MAC_TARBALL="$WORK_DIR/filament-v${FILAMENT_VERSION}-mac.tgz"
  MAC_URL="https://github.com/google/filament/releases/download/v${FILAMENT_VERSION}/filament-v${FILAMENT_VERSION}-mac.tgz"
  echo "== Downloading Filament v${FILAMENT_VERSION} macOS release"
  curl -fSL "$MAC_URL" -o "$MAC_TARBALL"
  echo "== Verifying SHA-256 of Filament v${FILAMENT_VERSION} macOS archive"
  sh "$REPO_ROOT/scripts/verify-sha256.sh" "$MAC_TARBALL" "$FILAMENT_MAC_SHA256"
  mkdir -p "$WORK_DIR/mac-sdk"
  tar -xzf "$MAC_TARBALL" -C "$WORK_DIR/mac-sdk"
  FILAMENT_MAC_DIR="$WORK_DIR/mac-sdk/filament"
fi

if [ ! -d "$FILAMENT_IOS_DIR/lib" ] || [ ! -d "$FILAMENT_IOS_DIR/include/filament" ]; then
  echo "FAIL: expected iOS Filament SDK directory with lib/ and include/filament/ at: $FILAMENT_IOS_DIR" >&2
  exit 1
fi

if [ ! -d "$FILAMENT_MAC_DIR/lib/arm64" ] || [ ! -d "$FILAMENT_MAC_DIR/include/filament" ]; then
  echo "FAIL: expected macOS Filament SDK directory with lib/arm64/ and include/filament/ at: $FILAMENT_MAC_DIR" >&2
  exit 1
fi

# Core Filament v1.81.0 runtime libraries for Metal (no libfilamat compiler).
CORE_LIBS="libfilament libbackend libfilabridge libfilaflat libutils libgeometry libibl libshaders libsmol-v libzstd libabseil"
# macOS prebuilt libbackend.a also compiles OpenGL/Vulkan backends alongside
# Metal and references bluegl/bluevk symbols at link time.
MAC_EXTRA_LIBS="libbluegl libbluevk"
HEADER_DIRS="filament backend math utils tsl geometry ibl"

merge_slice_darwin() {
  out_lib="$1"
  shift
  libtool -static -o "$out_lib" "$@"
}

merge_slice_llvm_ar() {
  ar_bin="$1"
  out_lib="$2"
  shift 2
  mri="$WORK_DIR/merge.mri"
  printf 'CREATE %s\n' "$out_lib" > "$mri"
  for lib in "$@"; do
    printf 'ADDLIB %s\n' "$lib" >> "$mri"
  done
  printf 'SAVE\nEND\n' >> "$mri"
  "$ar_bin" --format=darwin -M < "$mri"
}

extract_arm64_slice() {
  src_lib="$1"
  dst_lib="$2"
  if command -v lipo >/dev/null 2>&1; then
    lipo -thin arm64 "$src_lib" -output "$dst_lib" 2>/dev/null || cp "$src_lib" "$dst_lib"
  else
    python3 - "$src_lib" "$dst_lib" <<'PYEOF'
import struct, sys
src, dst = sys.argv[1], sys.argv[2]
with open(src, "rb") as f:
    data = f.read()
magic = struct.unpack(">I", data[:4])[0]
if magic == 0xCAFEBABE:
    nfat = struct.unpack(">I", data[4:8])[0]
    for i in range(nfat):
        cputype, _sub, offset, size, _align = struct.unpack(">IIIII", data[8 + i * 20 : 28 + i * 20])
        if cputype == 0x0100000C:  # CPU_TYPE_ARM64
            with open(dst, "wb") as out:
                out.write(data[offset : offset + size])
            sys.exit(0)
    sys.exit(f"FAIL: no arm64 slice found in {src}")
else:
    with open(dst, "wb") as out:
        out.write(data)
PYEOF
  fi
}

mkdir -p "$WORK_DIR/ios-arm64" "$WORK_DIR/ios-arm64-simulator" "$WORK_DIR/macos-arm64" "$WORK_DIR/Headers-ios" "$WORK_DIR/Headers-mac"

DEVICE_INPUTS=""
SIM_INPUTS=""
for lib in $CORE_LIBS; do
  dev_src="$FILAMENT_IOS_DIR/lib/${lib}.xcframework/ios-arm64/${lib}.a"
  sim_src="$FILAMENT_IOS_DIR/lib/${lib}.xcframework/ios-arm64_x86_64-simulator/${lib}.a"
  if [ ! -f "$dev_src" ] || [ ! -f "$sim_src" ]; then
    echo "FAIL: missing iOS static library $lib in $FILAMENT_IOS_DIR/lib" >&2
    exit 1
  fi
  sim_arm64="$WORK_DIR/ios-arm64-simulator/${lib}.a"
  extract_arm64_slice "$sim_src" "$sim_arm64"
  DEVICE_INPUTS="$DEVICE_INPUTS $dev_src"
  SIM_INPUTS="$SIM_INPUTS $sim_arm64"
done

MAC_INPUTS=""
for lib in $CORE_LIBS $MAC_EXTRA_LIBS; do
  mac_src="$FILAMENT_MAC_DIR/lib/arm64/${lib}.a"
  if [ ! -f "$mac_src" ]; then
    echo "FAIL: missing macOS static library $lib in $FILAMENT_MAC_DIR/lib/arm64" >&2
    exit 1
  fi
  mac_arm64="$WORK_DIR/macos-arm64/${lib}.a"
  extract_arm64_slice "$mac_src" "$mac_arm64"
  MAC_INPUTS="$MAC_INPUTS $mac_arm64"
done

for hdr in $HEADER_DIRS; do
  if [ -d "$FILAMENT_IOS_DIR/include/$hdr" ]; then
    cp -R "$FILAMENT_IOS_DIR/include/$hdr" "$WORK_DIR/Headers-ios/$hdr"
  fi
  if [ -d "$FILAMENT_MAC_DIR/include/$hdr" ]; then
    cp -R "$FILAMENT_MAC_DIR/include/$hdr" "$WORK_DIR/Headers-mac/$hdr"
  fi
done

DEV_OUT="$WORK_DIR/libFilament-ios-arm64.a"
SIM_OUT="$WORK_DIR/libFilament-ios-arm64-simulator.a"
MAC_OUT="$WORK_DIR/libFilament-macos-arm64.a"

if [ "$(uname -s)" = "Darwin" ] && command -v libtool >/dev/null 2>&1; then
  # shellcheck disable=SC2086
  merge_slice_darwin "$DEV_OUT" $DEVICE_INPUTS
  # shellcheck disable=SC2086
  merge_slice_darwin "$SIM_OUT" $SIM_INPUTS
  # shellcheck disable=SC2086
  merge_slice_darwin "$MAC_OUT" $MAC_INPUTS
else
  AR_BIN="${LLVM_AR:-$(command -v llvm-ar 2>/dev/null || command -v llvm-ar-18 2>/dev/null || true)}"
  if [ -z "$AR_BIN" ]; then
    echo "FAIL: need macOS libtool or llvm-ar (set LLVM_AR) to build Darwin BSD static archives." >&2
    exit 1
  fi
  # shellcheck disable=SC2086
  merge_slice_llvm_ar "$AR_BIN" "$DEV_OUT" $DEVICE_INPUTS
  # shellcheck disable=SC2086
  merge_slice_llvm_ar "$AR_BIN" "$SIM_OUT" $SIM_INPUTS
  # shellcheck disable=SC2086
  merge_slice_llvm_ar "$AR_BIN" "$MAC_OUT" $MAC_INPUTS
fi

rm -rf "$OUT"
mkdir -p "$OUT/ios-arm64" "$OUT/ios-arm64-simulator" "$OUT/macos-arm64"
cp "$DEV_OUT" "$OUT/ios-arm64/libFilament.a"
cp "$SIM_OUT" "$OUT/ios-arm64-simulator/libFilament.a"
cp "$MAC_OUT" "$OUT/macos-arm64/libFilament.a"
cp -R "$WORK_DIR/Headers-ios" "$OUT/ios-arm64/Headers"
cp -R "$WORK_DIR/Headers-ios" "$OUT/ios-arm64-simulator/Headers"
cp -R "$WORK_DIR/Headers-mac" "$OUT/macos-arm64/Headers"
if [ -f "$FILAMENT_IOS_DIR/LICENSE" ]; then
  cp "$FILAMENT_IOS_DIR/LICENSE" "$OUT/LICENSE"
fi

cat > "$OUT/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>AvailableLibraries</key>
	<array>
		<dict>
			<key>BinaryPath</key>
			<string>libFilament.a</string>
			<key>HeadersPath</key>
			<string>Headers</string>
			<key>LibraryIdentifier</key>
			<string>ios-arm64</string>
			<key>LibraryPath</key>
			<string>libFilament.a</string>
			<key>SupportedArchitectures</key>
			<array>
				<string>arm64</string>
			</array>
			<key>SupportedPlatform</key>
			<string>ios</string>
		</dict>
		<dict>
			<key>BinaryPath</key>
			<string>libFilament.a</string>
			<key>HeadersPath</key>
			<string>Headers</string>
			<key>LibraryIdentifier</key>
			<string>ios-arm64-simulator</string>
			<key>LibraryPath</key>
			<string>libFilament.a</string>
			<key>SupportedArchitectures</key>
			<array>
				<string>arm64</string>
			</array>
			<key>SupportedPlatform</key>
			<string>ios</string>
			<key>SupportedPlatformVariant</key>
			<string>simulator</string>
		</dict>
		<dict>
			<key>BinaryPath</key>
			<string>libFilament.a</string>
			<key>HeadersPath</key>
			<string>Headers</string>
			<key>LibraryIdentifier</key>
			<string>macos-arm64</string>
			<key>LibraryPath</key>
			<string>libFilament.a</string>
			<key>SupportedArchitectures</key>
			<array>
				<string>arm64</string>
			</array>
			<key>SupportedPlatform</key>
			<string>macos</string>
		</dict>
	</array>
	<key>CFBundlePackageType</key>
	<string>XFWK</string>
	<key>XCFrameworkFormatVersion</key>
	<string>1.0</string>
</dict>
</plist>
EOF

echo "Installed Filament v${FILAMENT_VERSION} XCFramework: $OUT"
ls -lh "$OUT/ios-arm64/libFilament.a" "$OUT/ios-arm64-simulator/libFilament.a" "$OUT/macos-arm64/libFilament.a"
