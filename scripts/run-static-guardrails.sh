#!/bin/sh
# Run all static guardrails shared between CI (.github/workflows/appetize.yml)
# and local parity checks (scripts/local-ci-check.sh).
#
# Guardrails executed (in strict mode):
#   1. Localization catalogue & SwiftUI view lint (python3 scripts/lint_localization.py)
#   2. Accessible form control wrappers audit (sh scripts/check-accessible-controls.sh)
#   3. Material bundle freshness (python3 scripts/check-material-freshness.py)
#   4. Swift file reachability from LinkpointApp (python3 scripts/check-reachability.py)
#   5. Policy file reachability (python3 scripts/check-policy-reachability.py)
#   6. Swift source-scraping test ratchet (python3 tools/ci/check_source_scraping_tests.py)
#   7. Xcode project manifest parity (python3 scripts/check-pbxproj-manifest.py)
#   8. SwiftUI theme & typography guardrail (python3 scripts/check-theme-typography.py)
#   9. Focus ring usage audit (sh scripts/check-focus-rings.sh)
#
# Usage:
#   sh scripts/run-static-guardrails.sh
set -eu
# shellcheck disable=SC3040
if (set -o pipefail) 2>/dev/null; then
  set -o pipefail
fi

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

if ! command -v python3 >/dev/null 2>&1; then
  echo "FAIL: 'python3' command not found in PATH." >&2
  echo "Install Python 3 before running static guardrails:" >&2
  echo "  - macOS: install Xcode Command Line Tools ('xcode-select --install') or Python 3 from https://www.python.org/downloads/" >&2
  echo "  - Linux: install python3 via your package manager (e.g., 'sudo apt-get install python3')" >&2
  exit 1
fi

run_guardrail() {
  label="$1"
  shift
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    printf '::group::%s\n' "$label"
    if "$@"; then
      printf '::endgroup::\n'
    else
      status=$?
      printf '::endgroup::\n'
      return "$status"
    fi
  else
    echo "  - $label"
    "$@"
  fi
}

run_guardrail "Lint localization catalogue and SwiftUI views" \
  python3 scripts/lint_localization.py

run_guardrail "Audit accessible form control wrappers" \
  sh scripts/check-accessible-controls.sh "$REPO_ROOT"

run_guardrail "Verify material bundle freshness (structural)" \
  python3 scripts/check-material-freshness.py

run_guardrail "Verify Swift file reachability from LinkpointApp" \
  python3 scripts/check-reachability.py

run_guardrail "Verify policy file reachability" \
  python3 scripts/check-policy-reachability.py

run_guardrail "Enforce Swift source-scraping test ratchet" \
  python3 tools/ci/check_source_scraping_tests.py

run_guardrail "Verify Xcode project manifest parity" \
  python3 scripts/check-pbxproj-manifest.py

run_guardrail "Verify SwiftUI theme and typography guardrail" \
  python3 scripts/check-theme-typography.py

run_guardrail "Audit focus ring usage" \
  sh scripts/check-focus-rings.sh "$REPO_ROOT"

echo "OK: all 9 static guardrails passed."
