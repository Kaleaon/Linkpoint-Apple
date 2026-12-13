#!/bin/sh
# Read and validate the pinned Kaleaon/linkpoint-base 40-character Git commit SHA.
#
# Usage: scripts/read-linkpoint-base-pin.sh [path-to-pin-file]
# Outputs the validated 40-character hex commit SHA to stdout.
# Exits non-zero if the pin file is missing, empty, multi-line, or not a 40-char hex SHA.
set -eu

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PIN_FILE="${1:-$REPO_ROOT/linkpoint-base.rev}"

if [ ! -f "$PIN_FILE" ]; then
  echo "FAIL: linkpoint-base pin file not found: $PIN_FILE" >&2
  exit 1
fi

PIN="$(tr -d '\r' < "$PIN_FILE" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//;/^$/d')"

if [ -z "$PIN" ]; then
  echo "FAIL: $PIN_FILE is empty — expected a 40-character lowercase hex Git commit SHA" >&2
  exit 1
fi

LINE_COUNT="$(printf '%s\n' "$PIN" | wc -l | tr -d ' ')"
if [ "$LINE_COUNT" != "1" ]; then
  echo "FAIL: $PIN_FILE must contain a single 40-character lowercase hex Git commit SHA (found $LINE_COUNT lines)" >&2
  exit 1
fi

if ! printf '%s\n' "$PIN" | grep -Eq '^[0-9a-f]{40}$'; then
  echo "FAIL: $PIN_FILE must contain a 40-character lowercase hex Git commit SHA (got: '$PIN')" >&2
  exit 1
fi

printf '%s\n' "$PIN"
