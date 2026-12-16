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
#   sh scripts/build-filament-xcframework.sh [path-to-extracted-ios-dir] [path-to-extracted-mac-dir]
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
  if [ -z "${FILAMENT_SHA256:-}" ]; then
    echo "FAIL: Custom FILAMENT_VERSION (${FILAMENT_VERSION}) requires an explicit FILAMENT_SHA256." >&2
    exit 1
  fi
  if [ -z "${FILAMENT_MAC_SHA256:-}" ]; then
    echo "FAIL: Custom FILAMENT_VERSION (${FILAMENT_VERSION}) requires an explicit FILAMENT_MAC_SHA256." >&2
    exit 1
  fi
fi
OUT="$REPO_ROOT/Linkpoint/Frameworks/Filament.xcframework"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/filament-xcfw.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

FILAMENT_DIR="${1:-}"
if [ -z "$FILAMENT_DIR" ]; then
  IOS_EXTRACT="$WORK_DIR/ios-sdk"
  mkdir -p "$IOS_EXTRACT"
  TARBALL="$WORK_DIR/filament-v${FILAMENT_VERSION}-ios.tgz"
  URL="https://github.com/google/filament/releases/download/v${FILAMENT_VERSION}/filament-v${FILAMENT_VERSION}-ios.tgz"
  echo "== Downloading Filament v${FILAMENT_VERSION} iOS release"
  curl -fSL "$URL" -o "$TARBALL"
  echo "== Verifying SHA-256 of Filament v${FILAMENT_VERSION} iOS archive"
  sh "$REPO_ROOT/scripts/verify-sha256.sh" "$TARBALL" "$FILAMENT_SHA256"
  tar -xzf "$TARBALL" -C "$IOS_EXTRACT"
  FILAMENT_DIR="$IOS_EXTRACT/filament"
fi

FILAMENT_MAC_DIR="${2:-}"
if [ -z "$FILAMENT_MAC_DIR" ]; then
  MAC_EXTRACT="$WORK_DIR/mac-sdk"
  mkdir -p "$MAC_EXTRACT"
  MAC_TARBALL="$WORK_DIR/filament-v${FILAMENT_VERSION}-mac.tgz"
  MAC_URL="https://github.com/google/filament/releases/download/v${FILAMENT_VERSION}/filament-v${FILAMENT_VERSION}-mac.tgz"
  echo "== Downloading Filament v${FILAMENT_VERSION} macOS release"
  curl -fSL "$MAC_URL" -o "$MAC_TARBALL"
  echo "== Verifying SHA-256 of Filament v${FILAMENT_VERSION} macOS archive"
  sh "$REPO_ROOT/scripts/verify-sha256.sh" "$MAC_TARBALL" "$FILAMENT_MAC_SHA256"
  tar -xzf "$MAC_TARBALL" -C "$MAC_EXTRACT"
  FILAMENT_MAC_DIR="$MAC_EXTRACT/filament"
fi

if [ ! -d "$FILAMENT_DIR/lib" ] || [ ! -d "$FILAMENT_DIR/include/filament" ]; then
  echo "FAIL: expected iOS Filament SDK directory with lib/ and include/filament/ at: $FILAMENT_DIR" >&2
  exit 1
fi

if [ ! -d "$FILAMENT_MAC_DIR/lib/arm64" ] || [ ! -d "$FILAMENT_MAC_DIR/include/filament" ]; then
  echo "FAIL: expected macOS Filament SDK directory with lib/arm64/ and include/filament/ at: $FILAMENT_MAC_DIR" >&2
  exit 1
fi

# Core Filament v1.81.0 runtime libraries for iOS Metal (no libfilamat compiler).
CORE_LIBS="libfilament libbackend libfilabridge libfilaflat libutils libgeometry libibl libshaders libsmol-v libzstd libabseil"
# macOS libbackend.a also links OpenGL/Vulkan backend symbols resolved by libbluegl and libbluevk.
MACOS_CORE_LIBS="$CORE_LIBS libbluegl libbluevk"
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

merge_slice_python_darwin_ar() {
  out_lib="$1"
  shift
  python3 - "$out_lib" "$@" <<'PYEOF'
import struct, sys

out_path = sys.argv[1]
in_paths = sys.argv[2:]

members = []  # list of (name_bytes, body_bytes, defined_ext_syms)

def extract_macho_ext_defs(body):
    if len(body) < 32:
        return []
    magic = struct.unpack_from("<I", body, 0)[0]
    if magic != 0xFEEDFACF:  # MH_MAGIC_64
        return []
    _, _, _, _, ncmds, _, _, _ = struct.unpack_from("<IIIIIIII", body, 0)
    off = 32
    syms = []
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", body, off)
        if cmd == 0x2:  # LC_SYMTAB
            symoff, nsyms, stroff, _ = struct.unpack_from("<IIII", body, off + 8)
            for i in range(nsyms):
                n_strx, n_type, _, _, _ = struct.unpack_from("<IBBHQ", body, symoff + i * 16)
                if n_type & 0xE0:  # N_STAB
                    continue
                if not (n_type & 0x01):  # N_EXT
                    continue
                if (n_type & 0x0E) == 0x0:  # N_UNDF
                    continue
                end = body.find(b"\x00", stroff + n_strx)
                syms.append(body[stroff + n_strx : end])
        off += cmdsize
    return syms

for path in in_paths:
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != b"!<arch>\n":
        raise SystemExit(f"FAIL: {path} is not a BSD ar archive")
    pos = 8
    while pos + 60 <= len(data):
        hdr = data[pos : pos + 60]
        raw_name = hdr[:16].decode("latin1").strip()
        size = int(hdr[48:58].decode("latin1").strip())
        pos += 60
        body = data[pos : pos + size]
        pos += size + (size & 1)
        if raw_name.startswith("#1/"):
            nlen = int(raw_name[3:])
            name_bytes = body[:nlen].rstrip(b"\x00")
            body = body[nlen:]
        else:
            name_bytes = raw_name.rstrip("/").encode("latin1")
        if name_bytes in (b"__.SYMDEF", b"__.SYMDEF SORTED", b"__.SYMDEF_64", b"__.SYMDEF_64 SORTED"):
            continue
        syms = extract_macho_ext_defs(body)
        members.append((name_bytes, body, syms))

def make_bsd_member(name_bytes, body_bytes, align8=True):
    # Pad extended filename length so payload starts on an 8-byte boundary (matching libtool/llvm-ar)
    nlen = len(name_bytes) + 1
    if align8:
        # header is 60 bytes; 60 % 8 == 4, so nlen % 8 == 4 aligns body to 8 bytes
        rem = (60 + nlen) % 8
        if rem != 0:
            nlen += (8 - rem)
    else:
        if nlen % 2 != 0:
            nlen += 1
    padded_name = name_bytes + b"\x00" * (nlen - len(name_bytes))
    total_size = nlen + len(body_bytes)
    field_name = f"#1/{nlen}".encode("ascii").ljust(16, b" ")
    hdr = (
        field_name
        + b"0           "
        + b"0     "
        + b"0     "
        + b"100644  "
        + f"{total_size:<10d}".encode("ascii")
        + b"`\n"
    )
    chunk = hdr + padded_name + body_bytes
    if len(chunk) & 1:
        chunk += b"\n"
    return chunk

# Build member blobs first so we know exact sizes, then compute __.SYMDEF
member_blobs = [make_bsd_member(n, b, align8=True) for (n, b, _) in members]

# Build string table for __.SYMDEF
sym_entries = []  # (sym_bytes, member_idx)
for idx, (_, _, syms) in enumerate(members):
    for s in syms:
        sym_entries.append((s, idx))

strtab = bytearray()
str_offsets = []
for s, _ in sym_entries:
    str_offsets.append(len(strtab))
    strtab.extend(s)
    strtab.append(0)
while len(strtab) % 4 != 0:
    strtab.append(0)

symdef_name = b"__.SYMDEF"
symdef_name_len = 12  # "#1/12" -> 60 + 12 = 72 (8-byte aligned)
ranlib_size = len(sym_entries) * 8
symdef_body_len = 4 + ranlib_size + 4 + len(strtab)
symdef_total_size = symdef_name_len + symdef_body_len
symdef_chunk_len = 60 + symdef_total_size + (symdef_total_size & 1)

# Compute exact file offsets for each member (starting after "!<arch>\n" + symdef chunk)
offset = 8 + symdef_chunk_len
member_offsets = []
for blob in member_blobs:
    member_offsets.append(offset)
    offset += len(blob)

symdef_body = bytearray()
symdef_body.extend(struct.pack("<I", ranlib_size))
for (s, m_idx), strx in zip(sym_entries, str_offsets):
    symdef_body.extend(struct.pack("<II", strx, member_offsets[m_idx]))
symdef_body.extend(struct.pack("<I", len(strtab)))
symdef_body.extend(strtab)

symdef_hdr = (
    f"#1/{symdef_name_len}".encode("ascii").ljust(16, b" ")
    + b"0           "
    + b"0     "
    + b"0     "
    + b"0       "
    + f"{symdef_total_size:<10d}".encode("ascii")
    + b"`\n"
)
symdef_padded_name = symdef_name + b"\x00" * (symdef_name_len - len(symdef_name))
symdef_chunk = symdef_hdr + symdef_padded_name + bytes(symdef_body)
if len(symdef_chunk) & 1:
    symdef_chunk += b"\n"

with open(out_path, "wb") as out:
    out.write(b"!<arch>\n")
    out.write(symdef_chunk)
    for blob in member_blobs:
        out.write(blob)
PYEOF
}

merge_slice() {
  out_lib="$1"
  shift
  if [ "$(uname -s)" = "Darwin" ] && command -v libtool >/dev/null 2>&1; then
    merge_slice_darwin "$out_lib" "$@"
  else
    AR_BIN="${LLVM_AR:-$(command -v llvm-ar 2>/dev/null || true)}"
    if [ -n "$AR_BIN" ]; then
      merge_slice_llvm_ar "$AR_BIN" "$out_lib" "$@"
    elif command -v python3 >/dev/null 2>&1; then
      merge_slice_python_darwin_ar "$out_lib" "$@"
    else
      echo "FAIL: need macOS libtool, llvm-ar (set LLVM_AR), or python3 to build Darwin BSD static archives." >&2
      exit 1
    fi
  fi
}

extract_arm64_slice() {
  src_lib="$1"
  dst_lib="$2"
  if command -v lipo >/dev/null 2>&1; then
    lipo -thin arm64 "$src_lib" -output "$dst_lib"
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

mkdir -p "$WORK_DIR/ios-arm64" "$WORK_DIR/ios-arm64-simulator" "$WORK_DIR/macos-arm64" "$WORK_DIR/Headers-ios" "$WORK_DIR/Headers-macos"

DEVICE_INPUTS=""
SIM_INPUTS=""
for lib in $CORE_LIBS; do
  dev_src="$FILAMENT_DIR/lib/${lib}.xcframework/ios-arm64/${lib}.a"
  sim_src="$FILAMENT_DIR/lib/${lib}.xcframework/ios-arm64_x86_64-simulator/${lib}.a"
  if [ ! -f "$dev_src" ] || [ ! -f "$sim_src" ]; then
    echo "FAIL: missing iOS static library $lib in $FILAMENT_DIR/lib" >&2
    exit 1
  fi
  sim_arm64="$WORK_DIR/ios-arm64-simulator/${lib}.a"
  extract_arm64_slice "$sim_src" "$sim_arm64"
  DEVICE_INPUTS="$DEVICE_INPUTS $dev_src"
  SIM_INPUTS="$SIM_INPUTS $sim_arm64"
done

MAC_INPUTS=""
for lib in $MACOS_CORE_LIBS; do
  mac_src="$FILAMENT_MAC_DIR/lib/arm64/${lib}.a"
  if [ ! -f "$mac_src" ]; then
    echo "FAIL: missing macOS arm64 static library $lib in $FILAMENT_MAC_DIR/lib/arm64" >&2
    exit 1
  fi
  MAC_INPUTS="$MAC_INPUTS $mac_src"
done

for hdr in $HEADER_DIRS; do
  if [ -d "$FILAMENT_DIR/include/$hdr" ]; then
    cp -R "$FILAMENT_DIR/include/$hdr" "$WORK_DIR/Headers-ios/$hdr"
  fi
  if [ -d "$FILAMENT_MAC_DIR/include/$hdr" ]; then
    cp -R "$FILAMENT_MAC_DIR/include/$hdr" "$WORK_DIR/Headers-macos/$hdr"
  fi
done

DEV_OUT="$WORK_DIR/libFilament-ios-arm64.a"
SIM_OUT="$WORK_DIR/libFilament-ios-arm64-simulator.a"
MAC_OUT="$WORK_DIR/libFilament-macos-arm64.a"

# shellcheck disable=SC2086
merge_slice "$DEV_OUT" $DEVICE_INPUTS
# shellcheck disable=SC2086
merge_slice "$SIM_OUT" $SIM_INPUTS
# shellcheck disable=SC2086
merge_slice "$MAC_OUT" $MAC_INPUTS

rm -rf "$OUT"
mkdir -p "$OUT/ios-arm64" "$OUT/ios-arm64-simulator" "$OUT/macos-arm64"
cp "$DEV_OUT" "$OUT/ios-arm64/libFilament.a"
cp "$SIM_OUT" "$OUT/ios-arm64-simulator/libFilament.a"
cp "$MAC_OUT" "$OUT/macos-arm64/libFilament.a"
cp -R "$WORK_DIR/Headers-ios" "$OUT/ios-arm64/Headers"
cp -R "$WORK_DIR/Headers-ios" "$OUT/ios-arm64-simulator/Headers"
cp -R "$WORK_DIR/Headers-macos" "$OUT/macos-arm64/Headers"
if [ -f "$FILAMENT_DIR/LICENSE" ]; then
  cp "$FILAMENT_DIR/LICENSE" "$OUT/LICENSE"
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
