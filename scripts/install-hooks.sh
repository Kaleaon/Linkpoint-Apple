#!/bin/sh
# Configure Git to use the versioned hooks in .githooks/ and restore executable
# permissions on hooks and scripts (files landed via the GitHub API can lose
# their +x bit).
#
# Usage:
#   sh scripts/install-hooks.sh
set -eu
# shellcheck disable=SC3040
if (set -o pipefail) 2>/dev/null; then
  set -o pipefail
fi

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOOKS_DIR="$REPO_ROOT/.githooks"

if [ ! -d "$HOOKS_DIR" ]; then
  echo "FAIL: hooks directory not found at $HOOKS_DIR" >&2
  exit 1
fi

git -C "$REPO_ROOT" config core.hooksPath .githooks

for hook in "$HOOKS_DIR"/*; do
  if [ -f "$hook" ]; then
    chmod +x "$hook"
  fi
done

for script in "$REPO_ROOT"/scripts/*.sh; do
  if [ -f "$script" ]; then
    chmod +x "$script"
  fi
done

CONFIGURED_PATH="$(git -C "$REPO_ROOT" config --get core.hooksPath)"
if [ "$CONFIGURED_PATH" != ".githooks" ]; then
  echo "FAIL: expected core.hooksPath=.githooks, got '$CONFIGURED_PATH'" >&2
  exit 1
fi

for required_hook in pre-commit pre-push; do
  if [ ! -x "$HOOKS_DIR/$required_hook" ]; then
    echo "FAIL: $HOOKS_DIR/$required_hook is missing or not executable" >&2
    exit 1
  fi
done

echo "OK: configured core.hooksPath=.githooks and marked hooks/scripts executable."
echo "Active hooks: .githooks/pre-commit, .githooks/pre-push"
