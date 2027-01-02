#!/bin/sh
# Run all static guardrails shared between CI (.github/workflows/lint.yml,
# .github/workflows/appetize.yml, .github/workflows/release.yml) and local
# parity checks (scripts/local-ci-check.sh, .githooks/pre-push).
#
# Guardrails executed (in strict mode):
#   1. Localization catalogue & SwiftUI view lint (python3 scripts/lint_localization.py)
#   2. Localization lint unit tests (python3 -m unittest scripts/test_lint_localization.py)
#   3. Accessible form control wrappers audit (sh scripts/check-accessible-controls.sh)
#   4. Material bundle freshness (python3 scripts/check-material-freshness.py)
#   5. Swift file reachability from LinkpointApp (python3 scripts/check-reachability.py)
#   6. Policy file reachability (python3 scripts/check-policy-reachability.py)
#   7. Reachability ratchet unit tests (python3 -m unittest scripts/test_reachability_ratchet.py)
#   8. Swift source-scraping test ratchet (python3 tools/ci/check_source_scraping_tests.py)
#   9. Xcode project manifest parity (python3 scripts/check-pbxproj-manifest.py)
#  10. SwiftUI theme & typography guardrail (python3 scripts/check-theme-typography.py)
#  11. Focus ring usage audit & plain-button ratchet (sh scripts/check-focus-rings.sh)
#  12. Focus ring ratchet unit tests (python3 -m unittest scripts/test_focus_ring_ratchet.py)
#  13. Typed localization, RTL icons, and xcstrings parity (python3 tools/ci/check_l10n_and_rtl_guardrails.py)
#  14. Localization and RTL guardrail unit tests (python3 -m unittest tools/ci/test_l10n_and_rtl_guardrails.py)
#  15. visionOS vtool platform identifiers (python3 scripts/check-vtool-platforms.py)
#  16. SessionBridge bulk KotlinByteArray bridge guardrail (python3 scripts/check-kotlin-bytearray-bridge.py)
#  17. KotlinByteArray bridge guardrail unit tests (python3 -m unittest scripts/test_check_kotlin_bytearray_bridge.py)
#  18. LinkpointIcons Swift codegen freshness (python3 scripts/generate-linkpoint-icons.py --check)
#  19. Raw SF Symbol literal ratchet (python3 scripts/check-raw-system-images.py)
#  20. Raw SF Symbol ratchet unit tests (python3 -m unittest scripts/test_check_raw_system_images.py)
#  21. SF Symbol ad-hoc literal baseline ratchet (python3 scripts/check-sf-symbol-ratchet.py)
#  22. SF Symbol ratchet unit tests (python3 -m unittest scripts/test_sf_symbol_ratchet.py)
#  23. macOS/visionOS form-factor token parity (python3 tools/ci/check_form_factor_tokens_parity.py)
#  24. Form-factor & guardrail contract adapter unit tests (python3 -m unittest tools/ci/test_form_factor_and_guardrail_contracts.py)
#  25. Canonical schema v6 design-token codegen parity (python3 scripts/generate_design_tokens.py --check)
#  26. Design-token codegen unit tests (python3 -m unittest scripts/test_generate_design_tokens.py)
#  27. Geometry literal ratchet (python3 scripts/check-geometry-literals.py)
#  28. Geometry literal ratchet unit tests (python3 -m unittest scripts/test_check_geometry_literals.py)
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

TMP_DIR=""
cleanup() {
  if [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ]; then
    rm -rf "$TMP_DIR"
  fi
}
trap cleanup EXIT INT TERM

MERGE_BASE=""
if [ "${EVENT_NAME:-${GITHUB_EVENT_NAME:-}}" = "pull_request" ]; then
  if [ -n "${BASE_SHA:-}" ] && [ -n "${HEAD_SHA:-}" ]; then
    if git rev-parse --verify --quiet "${BASE_SHA}^{commit}" >/dev/null 2>&1 \
      && git rev-parse --verify --quiet "${HEAD_SHA}^{commit}" >/dev/null 2>&1; then
      MERGE_BASE="$(git merge-base "$BASE_SHA" "$HEAD_SHA")"
    fi
  elif [ -n "${GITHUB_BASE_REF:-}" ] \
    && git rev-parse --verify --quiet "origin/${GITHUB_BASE_REF}^{commit}" >/dev/null 2>&1; then
    MERGE_BASE="$(git merge-base "origin/${GITHUB_BASE_REF}" HEAD)"
  fi
fi

if [ -n "$MERGE_BASE" ]; then
  TMP_DIR="$(mktemp -d "${RUNNER_TEMP:-/tmp}/static-guardrails.XXXXXX")"
fi

FAILED_COUNT=0
FAILED_LABELS=""

run_guardrail() {
  label="$1"
  shift
  status=0
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    printf '::group::%s\n' "$label"
    if "$@"; then
      printf '::endgroup::\n'
    else
      status=$?
      printf '::endgroup::\n'
    fi
  else
    echo "  - $label"
    if "$@"; then
      status=0
    else
      status=$?
    fi
  fi
  if [ "$status" -ne 0 ]; then
    echo "FAIL: $label (exit $status)" >&2
    FAILED_COUNT=$((FAILED_COUNT + 1))
    if [ -z "$FAILED_LABELS" ]; then
      FAILED_LABELS="$label"
    else
      FAILED_LABELS="${FAILED_LABELS}
${label}"
    fi
  fi
}

if [ -n "$MERGE_BASE" ] && git cat-file -e "${MERGE_BASE}:scripts/localization-literal-ceilings.txt" 2>/dev/null; then
  PREV_L10N_CEILINGS="${TMP_DIR}/previous_localization_literal_ceilings.txt"
  git show "${MERGE_BASE}:scripts/localization-literal-ceilings.txt" > "$PREV_L10N_CEILINGS"
  run_guardrail "Lint localization catalogue and SwiftUI views (base-ref diff)" \
    python3 scripts/lint_localization.py --previous-ceilings "$PREV_L10N_CEILINGS"
else
  run_guardrail "Lint localization catalogue and SwiftUI views" \
    python3 scripts/lint_localization.py
fi

run_guardrail "Run localization lint unit tests" \
  python3 -m unittest scripts/test_lint_localization.py

run_guardrail "Audit accessible form control wrappers" \
  sh scripts/check-accessible-controls.sh "$REPO_ROOT"

run_guardrail "Verify material bundle freshness (structural)" \
  python3 scripts/check-material-freshness.py

run_guardrail "Verify Swift file reachability from LinkpointApp" \
  python3 scripts/check-reachability.py

run_guardrail "Verify policy file reachability" \
  python3 scripts/check-policy-reachability.py

run_guardrail "Run reachability ratchet unit tests" \
  python3 -m unittest scripts/test_reachability_ratchet.py

if [ -n "$MERGE_BASE" ] && git cat-file -e "${MERGE_BASE}:tools/ci/source_scraping_test_allowlist.txt" 2>/dev/null; then
  PREV_SCRAPING_ALLOWLIST="${TMP_DIR}/previous_source_scraping_test_allowlist.txt"
  git show "${MERGE_BASE}:tools/ci/source_scraping_test_allowlist.txt" > "$PREV_SCRAPING_ALLOWLIST"
  run_guardrail "Enforce Swift source-scraping test ratchet (base-ref diff)" \
    python3 tools/ci/check_source_scraping_tests.py --previous-allowlist "$PREV_SCRAPING_ALLOWLIST"
else
  run_guardrail "Enforce Swift source-scraping test ratchet" \
    python3 tools/ci/check_source_scraping_tests.py
fi

run_guardrail "Verify Xcode project manifest parity" \
  python3 scripts/check-pbxproj-manifest.py

run_guardrail "Verify SwiftUI theme and typography guardrail" \
  python3 scripts/check-theme-typography.py

if [ -n "$MERGE_BASE" ] && git cat-file -e "${MERGE_BASE}:scripts/plain-button-ceilings.txt" 2>/dev/null; then
  PREV_PLAIN_BUTTON_CEILINGS="${TMP_DIR}/previous_plain_button_ceilings.txt"
  git show "${MERGE_BASE}:scripts/plain-button-ceilings.txt" > "$PREV_PLAIN_BUTTON_CEILINGS"
  run_guardrail "Audit focus ring usage and plain-button ratchet (base-ref diff)" \
    sh scripts/check-focus-rings.sh "$REPO_ROOT" --previous-ceilings "$PREV_PLAIN_BUTTON_CEILINGS"
else
  run_guardrail "Audit focus ring usage and plain-button ratchet" \
    sh scripts/check-focus-rings.sh "$REPO_ROOT"
fi

run_guardrail "Run focus ring ratchet unit tests" \
  python3 -m unittest scripts/test_focus_ring_ratchet.py

run_guardrail "Verify typed localization, RTL icons, and xcstrings parity" \
  python3 tools/ci/check_l10n_and_rtl_guardrails.py

run_guardrail "Run localization and RTL guardrail unit tests" \
  python3 -m unittest tools/ci/test_l10n_and_rtl_guardrails.py

run_guardrail "Verify visionOS vtool platform identifiers" \
  python3 scripts/check-vtool-platforms.py

run_guardrail "Verify SessionBridge uses bulk KotlinByteArray bridge" \
  python3 scripts/check-kotlin-bytearray-bridge.py

run_guardrail "Run KotlinByteArray bridge guardrail unit tests" \
  python3 -m unittest scripts/test_check_kotlin_bytearray_bridge.py

run_guardrail "Verify LinkpointIcons Swift codegen freshness" \
  python3 scripts/generate-linkpoint-icons.py --check

if [ -n "$MERGE_BASE" ] && git cat-file -e "${MERGE_BASE}:scripts/raw-system-image-ceilings.txt" 2>/dev/null; then
  PREV_RAW_ICON_CEILINGS="${TMP_DIR}/previous_raw_system_image_ceilings.txt"
  git show "${MERGE_BASE}:scripts/raw-system-image-ceilings.txt" > "$PREV_RAW_ICON_CEILINGS"
  run_guardrail "Enforce raw SF Symbol literal ratchet (base-ref diff)" \
    python3 scripts/check-raw-system-images.py --previous-ceilings "$PREV_RAW_ICON_CEILINGS"
else
  run_guardrail "Enforce raw SF Symbol literal ratchet" \
    python3 scripts/check-raw-system-images.py
fi

run_guardrail "Run raw SF Symbol ratchet unit tests" \
  python3 -m unittest scripts/test_check_raw_system_images.py

run_guardrail "Enforce SF Symbol ad-hoc literal baseline ratchet" \
  python3 scripts/check-sf-symbol-ratchet.py

run_guardrail "Run SF Symbol ratchet unit tests" \
  python3 -m unittest scripts/test_sf_symbol_ratchet.py

run_guardrail "Verify macOS/visionOS form-factor token parity" \
  python3 tools/ci/check_form_factor_tokens_parity.py

run_guardrail "Run form-factor and guardrail contract adapter unit tests" \
  python3 -m unittest tools/ci/test_form_factor_and_guardrail_contracts.py

run_guardrail "Verify canonical schema v6 design-token codegen parity" \
  python3 scripts/generate_design_tokens.py --check

run_guardrail "Run design-token codegen unit tests" \
  python3 -m unittest scripts/test_generate_design_tokens.py

if [ -n "$MERGE_BASE" ] && git cat-file -e "${MERGE_BASE}:scripts/geometry-literal-ceilings.txt" 2>/dev/null; then
  PREV_GEOMETRY_CEILINGS="${TMP_DIR}/previous_geometry_literal_ceilings.txt"
  git show "${MERGE_BASE}:scripts/geometry-literal-ceilings.txt" > "$PREV_GEOMETRY_CEILINGS"
  run_guardrail "Enforce geometry literal ratchet (base-ref diff)" \
    python3 scripts/check-geometry-literals.py --previous-ceilings "$PREV_GEOMETRY_CEILINGS"
else
  run_guardrail "Enforce geometry literal ratchet" \
    python3 scripts/check-geometry-literals.py
fi

run_guardrail "Run geometry literal ratchet unit tests" \
  python3 -m unittest scripts/test_check_geometry_literals.py

if [ "$FAILED_COUNT" -gt 0 ]; then
  echo "FAIL: $FAILED_COUNT of 28 static guardrail(s) failed:" >&2
  printf '%s\n' "$FAILED_LABELS" | while IFS= read -r failed_label; do
    [ -n "$failed_label" ] || continue
    echo "  - $failed_label" >&2
  done
  exit 1
fi

echo "OK: all 28 static guardrails passed."
