#!/bin/sh
# Add verified visionOS (xros-arm64 and xros-arm64-simulator) slices to
# Linkpoint/Frameworks/WebRTC.xcframework while preserving the existing iOS
# and macOS slices intact.
#
# Usage:
#   sh scripts/add-webrtc-visionos-slices.sh [path-to-webrtc-xcframework-zip]
#
# Environment overrides:
#   WEBRTC_VISIONOS_VERSION  (default: 150.7871.10)
#   WEBRTC_VISIONOS_SHA256   (required when overriding WEBRTC_VISIONOS_VERSION)
set -eu
# shellcheck disable=SC3040
if (set -o pipefail) 2>/dev/null; then
  set -o pipefail
fi

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEFAULT_VERSION="150.7871.10"
DEFAULT_SHA256="932388d130d5ff97adcee4a03f217a66f5ed24826d498e41bf4f45875e3bd572"
WEBRTC_VERSION="${WEBRTC_VISIONOS_VERSION:-$DEFAULT_VERSION}"
if [ "$WEBRTC_VERSION" = "$DEFAULT_VERSION" ]; then
  WEBRTC_SHA256="${WEBRTC_VISIONOS_SHA256:-$DEFAULT_SHA256}"
elif [ -z "${WEBRTC_VISIONOS_SHA256:-}" ]; then
  echo "FAIL: Custom WEBRTC_VISIONOS_VERSION (${WEBRTC_VERSION}) requires explicit WEBRTC_VISIONOS_SHA256." >&2
  exit 1
fi

OUT="$REPO_ROOT/Linkpoint/Frameworks/WebRTC.xcframework"
if [ ! -f "$OUT/Info.plist" ]; then
  echo "FAIL: existing WebRTC.xcframework not found at $OUT" >&2
  exit 1
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/webrtc-xros.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

ZIP_PATH="${1:-}"
if [ -z "$ZIP_PATH" ]; then
  ZIP_PATH="$WORK_DIR/WebRTC.xcframework.zip"
  URL="https://github.com/webrtc-sdk/Specs/releases/download/${WEBRTC_VERSION}/WebRTC.xcframework.zip"
  echo "== Downloading WebRTC ${WEBRTC_VERSION} XCFramework (for visionOS slices)"
  curl -fSL "$URL" -o "$ZIP_PATH"
fi

echo "== Verifying SHA-256 of WebRTC ${WEBRTC_VERSION} archive"
sh "$REPO_ROOT/scripts/verify-sha256.sh" "$ZIP_PATH" "$WEBRTC_SHA256"

echo "== Extracting xros-arm64 and xros-arm64-simulator slices"
unzip -q "$ZIP_PATH" \
  "WebRTC.xcframework/xros-arm64/WebRTC.framework/*" \
  "WebRTC.xcframework/xros-arm64-simulator/WebRTC.framework/*" \
  -d "$WORK_DIR"

for slice in xros-arm64 xros-arm64-simulator; do
  if [ ! -f "$WORK_DIR/WebRTC.xcframework/$slice/WebRTC.framework/WebRTC" ]; then
    echo "FAIL: missing $slice/WebRTC.framework/WebRTC in archive" >&2
    exit 1
  fi
  rm -rf "${OUT:?}/${slice:?}"
  mkdir -p "$OUT/$slice"
  cp -R "$WORK_DIR/WebRTC.xcframework/$slice/WebRTC.framework" "$OUT/$slice/WebRTC.framework"
done

python3 - "$OUT/Info.plist" <<'PYEOF'
import plistlib
import sys

plist_path = sys.argv[1]
with open(plist_path, "rb") as f:
    data = plistlib.load(f)

libraries = [
    entry
    for entry in data.get("AvailableLibraries", [])
    if entry.get("LibraryIdentifier") not in {"xros-arm64", "xros-arm64-simulator"}
]

libraries.append(
    {
        "LibraryIdentifier": "xros-arm64",
        "LibraryPath": "WebRTC.framework",
        "SupportedArchitectures": ["arm64"],
        "SupportedPlatform": "xros",
    }
)
libraries.append(
    {
        "LibraryIdentifier": "xros-arm64-simulator",
        "LibraryPath": "WebRTC.framework",
        "SupportedArchitectures": ["arm64"],
        "SupportedPlatform": "xros",
        "SupportedPlatformVariant": "simulator",
    }
)

data["AvailableLibraries"] = libraries
with open(plist_path, "wb") as f:
    plistlib.dump(data, f, sort_keys=True)
PYEOF

echo "Updated WebRTC.xcframework with xros-arm64 and xros-arm64-simulator slices:"
ls -lh "$OUT/xros-arm64/WebRTC.framework/WebRTC" "$OUT/xros-arm64-simulator/WebRTC.framework/WebRTC"
