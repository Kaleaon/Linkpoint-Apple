#!/bin/sh
# Verify a file's SHA-256 digest against an expected 64-character hex string.
# Supports both sha256sum (Linux) and shasum -a 256 (macOS).
#
# Usage:
#   sh scripts/verify-sha256.sh <file-path> <expected-sha256>
set -eu

if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <file-path> <expected-sha256>" >&2
  exit 1
fi

FILE_PATH="$1"
EXPECTED="$(printf '%s' "$2" | tr 'A-F' 'a-f')"

if [ ! -f "$FILE_PATH" ]; then
  echo "FAIL: File not found for SHA-256 verification: $FILE_PATH" >&2
  exit 1
fi

case "$EXPECTED" in
  *[!0-9a-f]*|"")
    echo "FAIL: Invalid expected SHA-256 digest '$2' (expected 64 hex characters)" >&2
    exit 1
    ;;
esac

if [ "${#EXPECTED}" -ne 64 ]; then
  echo "FAIL: Invalid expected SHA-256 digest length (${#EXPECTED}, expected 64 hex characters)" >&2
  exit 1
fi

if command -v sha256sum >/dev/null 2>&1; then
  ACTUAL="$(sha256sum "$FILE_PATH" | awk '{print $1}' | tr 'A-F' 'a-f')"
elif command -v shasum >/dev/null 2>&1; then
  ACTUAL="$(shasum -a 256 "$FILE_PATH" | awk '{print $1}' | tr 'A-F' 'a-f')"
else
  echo "FAIL: Neither sha256sum nor shasum is available to verify SHA-256 digests" >&2
  exit 1
fi

if [ "$ACTUAL" != "$EXPECTED" ]; then
  echo "FAIL: SHA-256 mismatch for $FILE_PATH" >&2
  echo "  expected: $EXPECTED" >&2
  echo "  actual:   $ACTUAL" >&2
  exit 1
fi
