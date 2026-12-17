#!/bin/sh
# Run strict local CI parity checks mirroring .github/workflows/appetize.yml
# and .github/workflows/swift-lint.yml.
#
# Default checks (Linux and macOS):
#   1. Shebang-aware shell syntax validation (`bash -n` / `sh -n`) for scripts/*.sh and .githooks/*
#   2. Whitespace and merge-conflict marker verification
#   3. SwiftUI theme and typography guardrail (`python3 scripts/check-theme-typography.py`)
#   4. Xcode project manifest parity, reachability, and source-scraping ratchet (`python3 scripts/check-pbxproj-manifest.py`, `python3 scripts/check-reachability.py`, `python3 scripts/check-policy-reachability.py`, `python3 tools/ci/check_source_scraping_tests.py`)
#   5. Focus ring static guardrail (`sh scripts/check-focus-rings.sh`)
#   6. Swift formatting check (`swiftformat --lint .` — mirrors .github/workflows/swift-lint.yml)
#   7. Strict SwiftLint check (`swiftlint lint --strict` — mirrors .github/workflows/swift-lint.yml)
#   8. `swift build` (LinkpointCore)
#   9. `swift test` (LinkpointTests — mirrors .github/workflows/appetize.yml)
#
# Optional macOS simulator mode (--simulator [path-to-linkpoint-base]):
#  10. Builds linkpoint_base.xcframework (when missing) and runs `xcodebuild test`
#      on an available iOS Simulator (mirrors .github/workflows/appetize.yml).
#
# Usage:
#   sh scripts/local-ci-check.sh
#   sh scripts/local-ci-check.sh --simulator [../linkpoint-base]
set -eu
# shellcheck disable=SC3040
if (set -o pipefail) 2>/dev/null; then
  set -o pipefail
fi

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RUN_SIMULATOR=0
BASE_PATH=""

usage() {
  cat <<'EOF'
Usage: sh scripts/local-ci-check.sh [--simulator [path-to-linkpoint-base]]

Options:
  --simulator [path]  Also run the macOS Xcode iOS Simulator test suite
                      (requires macOS, Xcode 16+, JDK 17, and ../linkpoint-base).
  -h, --help          Show this help message.
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --simulator)
      RUN_SIMULATOR=1
      if [ "$#" -gt 1 ]; then
        case "$2" in
          -*) ;;
          *)
            BASE_PATH="$2"
            shift
            ;;
        esac
      fi
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "FAIL: unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
  shift
done

cd "$REPO_ROOT"

echo "== [1/9] Validating shell syntax (shebang-aware: bash -n / sh -n)"
SCRIPT_COUNT=0
BASH_COUNT=0
SH_COUNT=0
for script in scripts/*.sh .githooks/*; do
  if [ -f "$script" ]; then
    shebang=""
    IFS= read -r shebang < "$script" || true
    case "$shebang" in
      '#!'*bash*)
        if ! command -v bash >/dev/null 2>&1; then
          echo "FAIL: 'bash' command not found in PATH (required to validate $script)." >&2
          exit 1
        fi
        bash -n "$script"
        BASH_COUNT=$((BASH_COUNT + 1))
        ;;
      *)
        sh -n "$script"
        SH_COUNT=$((SH_COUNT + 1))
        ;;
    esac
    SCRIPT_COUNT=$((SCRIPT_COUNT + 1))
  fi
done
if [ "$SCRIPT_COUNT" -eq 0 ]; then
  echo "FAIL: no shell scripts or hooks found to validate." >&2
  exit 1
fi
echo "OK: $SCRIPT_COUNT shell script(s) and hook(s) passed syntax checks ($SH_COUNT sh -n, $BASH_COUNT bash -n)."

echo "== [2/9] Checking whitespace and merge-conflict markers"
git diff --check
git diff --cached --check
if git grep -nI -E '^(<<<<<<< |=======$|>>>>>>> )' >/dev/null 2>&1; then
  echo "FAIL: merge-conflict markers detected:" >&2
  git grep -nI -E '^(<<<<<<< |=======$|>>>>>>> )' >&2
  exit 1
fi
echo "OK: no whitespace errors or merge-conflict markers found."

echo "== [3/9] Checking SwiftUI theme and typography guardrail"
if ! command -v python3 >/dev/null 2>&1; then
  echo "FAIL: 'python3' command not found in PATH." >&2
  echo "Install Python 3 before running local CI checks:" >&2
  echo "  - macOS: install Xcode Command Line Tools ('xcode-select --install') or Python 3 from https://www.python.org/downloads/" >&2
  echo "  - Linux: install python3 via your package manager (e.g., 'sudo apt-get install python3')" >&2
  exit 1
fi
python3 scripts/check-theme-typography.py

echo "== [4/9] Verifying Xcode project manifest parity, reachability, and source-scraping ratchet"
python3 scripts/check-pbxproj-manifest.py
python3 scripts/check-reachability.py
python3 scripts/check-policy-reachability.py
python3 tools/ci/check_source_scraping_tests.py
echo "OK: Xcode project manifest, reachability, and source-scraping ratchet checks passed."

echo "== [5/9] Auditing focus ring usage (scripts/check-focus-rings.sh)"
sh scripts/check-focus-rings.sh "$REPO_ROOT"

echo "== [6/9] Checking Swift formatting (swiftformat --lint .)"
if ! command -v swiftformat >/dev/null 2>&1; then
  echo "FAIL: 'swiftformat' command not found in PATH (CI pins SwiftFormat 0.64.8)." >&2
  echo "Install SwiftFormat 0.64.8 before running local CI checks:" >&2
  echo "  - macOS: download https://github.com/nicklockwood/SwiftFormat/releases/download/0.64.8/swiftformat.zip (or 'brew install swiftformat')" >&2
  echo "  - Linux: download https://github.com/nicklockwood/SwiftFormat/releases/download/0.64.8/swiftformat_linux.zip" >&2
  if ! command -v swiftlint >/dev/null 2>&1; then
    echo "FAIL: 'swiftlint' command not found in PATH (CI pins SwiftLint 0.65.1)." >&2
    echo "Install SwiftLint 0.65.1 before running local CI checks:" >&2
    echo "  - macOS: download https://github.com/realm/SwiftLint/releases/download/0.65.1/portable_swiftlint.zip (or 'brew install swiftlint')" >&2
    echo "  - Linux: download https://github.com/realm/SwiftLint/releases/download/0.65.1/swiftlint_linux_amd64.zip" >&2
  fi
  exit 1
fi
swiftformat --version
swiftformat --lint .

echo "== [7/9] Linting Swift sources (swiftlint lint --strict)"
if ! command -v swiftlint >/dev/null 2>&1; then
  echo "FAIL: 'swiftlint' command not found in PATH (CI pins SwiftLint 0.65.1)." >&2
  echo "Install SwiftLint 0.65.1 before running local CI checks:" >&2
  echo "  - macOS: download https://github.com/realm/SwiftLint/releases/download/0.65.1/portable_swiftlint.zip (or 'brew install swiftlint')" >&2
  echo "  - Linux: download https://github.com/realm/SwiftLint/releases/download/0.65.1/swiftlint_linux_amd64.zip" >&2
  exit 1
fi
swiftlint version
swiftlint lint --strict

echo "== [8/9] Checking Swift toolchain and running swift build"
if ! command -v swift >/dev/null 2>&1; then
  echo "FAIL: 'swift' command not found in PATH." >&2
  echo "Install Swift before committing or pushing:" >&2
  echo "  - macOS: install Xcode or run 'xcode-select --install'" >&2
  echo "  - Linux: install the Swift 5.9+ toolchain from https://www.swift.org/install/linux/" >&2
  exit 1
fi
swift --version
swift build

echo "== [9/9] Running SwiftPM unit tests (swift test)"
swift test

if [ "$RUN_SIMULATOR" -eq 1 ]; then
  echo "== [10/10] Running Xcode iOS Simulator tests (LinkpointTests)"
  if [ "$(uname -s)" != "Darwin" ]; then
    echo "FAIL: --simulator requires macOS with Xcode; this host is $(uname -s)." >&2
    exit 1
  fi
  if ! command -v xcodebuild >/dev/null 2>&1 || ! command -v xcrun >/dev/null 2>&1; then
    echo "FAIL: xcodebuild and xcrun are required for --simulator. Install Xcode first." >&2
    exit 1
  fi

  if [ -z "$BASE_PATH" ]; then
    BASE_PATH="$REPO_ROOT/../linkpoint-base"
  fi
  if [ ! -d "$REPO_ROOT/Linkpoint/Frameworks/linkpoint_base.xcframework" ]; then
    if [ ! -f "$BASE_PATH/build.gradle.kts" ]; then
      echo "FAIL: linkpoint_base.xcframework is missing and linkpoint-base was not found at $BASE_PATH." >&2
      echo "Clone Kaleaon/linkpoint-base next to this repo or pass its path to --simulator." >&2
      exit 1
    fi
    sh "$REPO_ROOT/scripts/build-linkpoint-base-xcframework.sh" "$BASE_PATH"
  fi

  SIM_UDID="$(xcrun simctl list devices available | awk '
    /^-- iOS / { in_ios = 1; next }
    /^-- / { in_ios = 0; next }
    in_ios && /iPhone/ { line = $0 }
    END { if (line != "") print line }
  ' | sed -n 's/.*(\([0-9A-Fa-f-][0-9A-Fa-f-]*\)) ([^)]*)[[:space:]]*$/\1/p')"

  if [ -z "$SIM_UDID" ]; then
    echo "FAIL: no available iPhone simulator found via 'xcrun simctl list devices available'." >&2
    exit 1
  fi

  echo "Using iOS Simulator UDID: $SIM_UDID"
  xcrun simctl boot "$SIM_UDID" 2>/dev/null || true
  xcodebuild test \
    -project Linkpoint/Linkpoint.xcodeproj \
    -scheme Linkpoint \
    -configuration Debug \
    -sdk iphonesimulator \
    -destination "platform=iOS Simulator,id=$SIM_UDID" \
    -derivedDataPath build-test/DerivedData \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    ARCHS=arm64 \
    ONLY_ACTIVE_ARCH=YES
fi

echo "PASS: all local CI checks succeeded."
