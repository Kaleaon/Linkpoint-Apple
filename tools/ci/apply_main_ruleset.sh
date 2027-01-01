#!/usr/bin/env bash
# Applies or verifies the declarative GitHub Repository Ruleset defined in
# .github/rulesets/main-protection.json for refs/heads/main.
#
# Usage:
#   ./tools/ci/apply_main_ruleset.sh [--repo owner/repo] [--phase phase1|phase2] [--dry-run | --verify | --verify-effective]
#
# Rollout phases:
#   --phase phase1       Enforce deletion, non_fast_forward, and pull_request on main
#                        (omitting required_status_checks and merge_queue while CI
#                        on main stabilizes).
#   --phase phase2       Full declarative ruleset from .github/rulesets/main-protection.json
#                        including required_status_checks (CI gate, Swift Lint gate,
#                        ShellCheck and actionlint) and merge_queue (default).
#
# Modes:
#   (default)            Create or update the live ruleset and run post-apply --verify.
#   --dry-run            Validate .github/rulesets/main-protection.json offline and print
#                        the effective payload for the selected phase without calling GitHub.
#   --verify             Verify the live ruleset via GET /repos/<owner>/<repo>/rulesets
#                        (requires repository Administration: Read-only or admin access).
#   --verify-effective   Read-only verification via GET /repos/<owner>/<repo>/rules/branches/main
#                        using standard GITHUB_TOKEN (contents: read).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
MAIN_RULESET_FILE="$REPO_ROOT/.github/rulesets/main-protection.json"

REPO="Kaleaon/Linkpoint-Apple"
MODE="apply"
PHASE="phase2"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --repo)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        echo "apply_main_ruleset error: --repo requires an owner/repo argument." >&2
        exit 2
      fi
      REPO="$2"
      shift 2
      ;;
    --phase)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        echo "apply_main_ruleset error: --phase requires an argument ('phase1' or 'phase2')." >&2
        exit 2
      fi
      PHASE="$2"
      shift 2
      ;;
    --dry-run)
      MODE="dry-run"
      shift
      ;;
    --verify)
      MODE="verify"
      shift
      ;;
    --verify-effective)
      MODE="verify-effective"
      shift
      ;;
    -h|--help)
      sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "apply_main_ruleset error: unknown option '$1'." >&2
      exit 2
      ;;
  esac
done

case "$PHASE" in
  phase1|phase2)
    ;;
  *)
    echo "apply_main_ruleset error: invalid --phase '${PHASE}' (expected 'phase1' or 'phase2')." >&2
    exit 2
    ;;
esac

if [ ! -f "$MAIN_RULESET_FILE" ]; then
  echo "apply_main_ruleset error: ruleset file not found: $MAIN_RULESET_FILE" >&2
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "apply_main_ruleset error: 'python3' is required." >&2
  exit 1
fi

EFFECTIVE_MAIN_RULESET_FILE="$MAIN_RULESET_FILE"
PHASE1_TEMP_FILE=""
cleanup_temp_files() {
  if [ -n "$PHASE1_TEMP_FILE" ] && [ -f "$PHASE1_TEMP_FILE" ]; then
    rm -f "$PHASE1_TEMP_FILE"
  fi
}
trap cleanup_temp_files EXIT

read -r -d '' JSON_HELPER_PY <<'PYEOF' || true
import json
import sys
from pathlib import Path


def ruby_inspect(value):
    if value is None:
        return "nil"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return str(value)
    if isinstance(value, str):
        return json.dumps(value)
    if isinstance(value, list):
        return "[" + ", ".join(ruby_inspect(v) for v in value) + "]"
    if isinstance(value, dict):
        return "{" + ", ".join(f"{ruby_inspect(k)}=>{ruby_inspect(v)}" for k, v in value.items()) + "}"
    return repr(value)


def ruby_class(value):
    if value is None:
        return "NilClass"
    if isinstance(value, bool):
        return "TrueClass" if value else "FalseClass"
    if isinstance(value, int):
        return "Integer"
    if isinstance(value, float):
        return "Float"
    if isinstance(value, str):
        return "String"
    if isinstance(value, list):
        return "Array"
    if isinstance(value, dict):
        return "Hash"
    return type(value).__name__


def strict_eq(a, b):
    if isinstance(a, bool) != isinstance(b, bool):
        return False
    return a == b


def is_int(value):
    return isinstance(value, int) and not isinstance(value, bool)


def dig(obj, *keys):
    cur = obj
    for k in keys:
        if not isinstance(cur, dict):
            return None
        cur = cur.get(k)
    return cur


cmd = sys.argv[1]
args = sys.argv[2:]

if cmd == "phase1":
    data = json.loads(Path(args[0]).read_text(encoding="utf-8"))
    phase2_only = {"required_status_checks", "merge_queue"}
    data["rules"] = [
        r for r in (data.get("rules") or [])
        if not (isinstance(r, dict) and r.get("type") in phase2_only)
    ]
    Path(args[1]).write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")

elif cmd == "ruleset_name":
    data = json.loads(Path(args[0]).read_text(encoding="utf-8"))
    print(data["name"])

elif cmd == "validate_declarative":
    ruleset_path = Path(args[0])
    phase = args[1]
    errors = []
    try:
        data = json.loads(ruleset_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as e:
        sys.stderr.write(f"apply_main_ruleset error: invalid JSON in {ruleset_path}: {e}\n")
        sys.exit(1)

    if not isinstance(data, dict):
        sys.stderr.write(f"apply_main_ruleset error: {ruleset_path} must be a JSON object\n")
        sys.exit(1)

    if not isinstance(data.get("name"), str) or not data["name"].strip():
        errors.append("name must be a non-empty string")
    if data.get("target") != "branch":
        errors.append(f"target={ruby_inspect(data.get('target'))} (expected \"branch\")")
    if data.get("enforcement") != "active":
        errors.append(f"enforcement={ruby_inspect(data.get('enforcement'))} (expected \"active\")")
    if data.get("bypass_actors") != []:
        errors.append(f"bypass_actors must be empty, got {ruby_inspect(data.get('bypass_actors'))}")

    includes = dig(data, "conditions", "ref_name", "include")
    if not isinstance(includes, list) or "refs/heads/main" not in includes:
        errors.append(f"conditions.ref_name.include must contain \"refs/heads/main\", got {ruby_inspect(includes)}")

    rules = data.get("rules")
    if not isinstance(rules, list):
        errors.append("rules must be a list")
        rules = []

    rule_types = [r.get("type") for r in rules if isinstance(r, dict)]
    expected_types = ["deletion", "non_fast_forward", "pull_request"]
    if phase == "phase2":
        expected_types.extend(["required_status_checks", "merge_queue"])

    for req_type in expected_types:
        if req_type not in rule_types:
            errors.append(f"missing required rule type {req_type}")

    if phase == "phase1":
        for forbidden_type in ("required_status_checks", "merge_queue"):
            if forbidden_type in rule_types:
                errors.append(f"unexpected rule type {forbidden_type} in phase1 payload")

    pr_rule = next((r for r in rules if isinstance(r, dict) and r.get("type") == "pull_request"), None)
    if pr_rule is not None:
        pr_params = pr_rule.get("parameters") if isinstance(pr_rule.get("parameters"), dict) else {}
        if pr_params.get("dismiss_stale_reviews_on_push") is not True:
            errors.append(
                f"pull_request.dismiss_stale_reviews_on_push must be true, got {ruby_inspect(pr_params.get('dismiss_stale_reviews_on_push'))}"
            )
        if pr_params.get("required_review_thread_resolution") is not True:
            errors.append(
                f"pull_request.required_review_thread_resolution must be true, got {ruby_inspect(pr_params.get('required_review_thread_resolution'))}"
            )
        if pr_params.get("require_code_owner_review") is not False:
            errors.append(
                f"pull_request.require_code_owner_review must be false (no CODEOWNERS file), got {ruby_inspect(pr_params.get('require_code_owner_review'))}"
            )
        if not is_int(pr_params.get("required_approving_review_count")) or pr_params["required_approving_review_count"] < 0:
            errors.append(
                f"pull_request.required_approving_review_count must be a non-negative integer, got {ruby_inspect(pr_params.get('required_approving_review_count'))}"
            )

    if phase == "phase2":
        rsc_rule = next((r for r in rules if isinstance(r, dict) and r.get("type") == "required_status_checks"), None)
        if rsc_rule is not None:
            rsc_params = rsc_rule.get("parameters") if isinstance(rsc_rule.get("parameters"), dict) else {}
            if rsc_params.get("strict_required_status_checks_policy") is not True:
                errors.append("required_status_checks.strict_required_status_checks_policy must be true")
            checks = rsc_params.get("required_status_checks")
            if not isinstance(checks, list) or not checks:
                errors.append("required_status_checks.required_status_checks must be a non-empty list")
            else:
                expected_checks = [
                    ("CI gate", 15368),
                    ("ShellCheck and actionlint", 15368),
                    ("Swift Lint gate", 15368),
                ]
                actual_checks = sorted(
                    (c.get("context"), c.get("integration_id"))
                    for c in checks
                    if isinstance(c, dict)
                )
                if actual_checks != expected_checks:
                    errors.append(
                        f"required_status_checks mismatch: got {ruby_inspect(actual_checks)}, expected {ruby_inspect(expected_checks)}"
                    )

        mq_rule = next((r for r in rules if isinstance(r, dict) and r.get("type") == "merge_queue"), None)
        if mq_rule is not None:
            mq_params = mq_rule.get("parameters") if isinstance(mq_rule.get("parameters"), dict) else {}
            timeout = mq_params.get("check_response_timeout_minutes")
            if not is_int(timeout) or timeout < 1 or timeout > 360:
                errors.append(
                    f"merge_queue.check_response_timeout_minutes must be an integer between 1 and 360, got {ruby_inspect(timeout)}"
                )
            if mq_params.get("grouping_strategy") not in ("ALLGREEN", "HEADGREEN"):
                errors.append(
                    f"merge_queue.grouping_strategy invalid: {ruby_inspect(mq_params.get('grouping_strategy'))}"
                )
            if mq_params.get("merge_method") not in ("MERGE", "SQUASH", "REBASE"):
                errors.append(
                    f"merge_queue.merge_method invalid: {ruby_inspect(mq_params.get('merge_method'))}"
                )

    if errors:
        for e in errors:
            sys.stderr.write(f"apply_main_ruleset validation error ({phase}): {e}\n")
        sys.exit(1)

elif cmd == "find_ruleset_id":
    target = args[0]
    items = json.loads(sys.stdin.read())
    for r in items:
        if isinstance(r, dict) and r.get("name") == target and r.get("target") == "branch":
            print(r["id"])
            break

elif cmd == "count_active_branch_rulesets":
    items = json.loads(sys.stdin.read())
    active = [
        r for r in items
        if isinstance(r, dict) and r.get("target") == "branch" and r.get("enforcement") == "active"
    ]
    print(len(active))

elif cmd == "verify_live_ruleset":
    expected = json.loads(Path(args[0]).read_text(encoding="utf-8"))
    repo = args[1]
    live = json.loads(sys.stdin.read())
    errors = []
    if live.get("enforcement") != "active":
        errors.append(f"enforcement={ruby_inspect(live.get('enforcement'))} (expected active)")
    if live.get("target") != "branch":
        errors.append(f"target={ruby_inspect(live.get('target'))} (expected branch)")
    bypass = live.get("bypass_actors") or []
    if len(bypass) > 0:
        errors.append(f"bypass_actors must be empty, got {ruby_inspect(bypass)}")

    exp_includes = sorted(dig(expected, "conditions", "ref_name", "include") or [])
    live_includes = sorted(dig(live, "conditions", "ref_name", "include") or [])
    if live_includes != exp_includes:
        errors.append(
            f"ref_name.include mismatch: live={ruby_inspect(live_includes)}, expected={ruby_inspect(exp_includes)}"
        )

    exp_rules = expected.get("rules") or []
    exp_types = [r.get("type") for r in exp_rules]
    live_rules = live.get("rules") or []
    live_types = [r.get("type") for r in live_rules]
    for req_type in exp_types:
        if req_type not in live_types:
            errors.append(f"missing rule type {req_type}")

    for forbidden_type in ("deletion", "pull_request", "non_fast_forward", "required_status_checks", "merge_queue"):
        if forbidden_type not in exp_types and forbidden_type in live_types:
            errors.append(f"unexpected rule type {forbidden_type} (must be excluded)")

    exp_pr = next((r for r in exp_rules if r.get("type") == "pull_request"), None)
    if exp_pr is not None:
        pr = next((r for r in live_rules if r.get("type") == "pull_request"), None)
        if pr is not None:
            params = pr.get("parameters") or {}
            exp_params = exp_pr.get("parameters") or {}
            for key in (
                "required_review_thread_resolution",
                "dismiss_stale_reviews_on_push",
                "required_approving_review_count",
                "require_code_owner_review",
                "require_last_push_approval",
            ):
                if key not in exp_params:
                    continue
                if not strict_eq(params.get(key), exp_params[key]):
                    errors.append(
                        f"pull_request.{key}={ruby_inspect(params.get(key))} (expected {ruby_inspect(exp_params[key])})"
                    )
            for req_true in (
                "dismiss_stale_reviews_on_push",
                "required_review_thread_resolution",
            ):
                if params.get(req_true) is not True:
                    errors.append(
                        f"pull_request.{req_true} must be true, got {ruby_inspect(params.get(req_true))}"
                    )

    exp_rsc = next((r for r in exp_rules if r.get("type") == "required_status_checks"), None)
    if exp_rsc is not None:
        rsc = next((r for r in live_rules if r.get("type") == "required_status_checks"), None)
        if rsc is not None:
            params = rsc.get("parameters") or {}
            if params.get("strict_required_status_checks_policy") is not True:
                errors.append("strict_required_status_checks_policy must be true")
            live_checks = [
                c for c in (params.get("required_status_checks") or [])
                if isinstance(c, dict)
            ]
            exp_checks = [
                c for c in (dig(exp_rsc, "parameters", "required_status_checks") or [])
                if isinstance(c, dict)
            ]
            live_contexts = sorted(c.get("context") for c in live_checks)
            exp_contexts = sorted(c.get("context") for c in exp_checks)
            if live_contexts != exp_contexts:
                errors.append(
                    f"required_status_checks mismatch: live={ruby_inspect(live_contexts)}, expected={ruby_inspect(exp_contexts)}"
                )
            for exp in exp_checks:
                exp_ctx = exp.get("context")
                exp_id = exp.get("integration_id")
                matching_ctx = [c for c in live_checks if c.get("context") == exp_ctx]
                if matching_ctx and exp_id is not None and not any(
                    strict_eq(c.get("integration_id"), exp_id) for c in matching_ctx
                ):
                    actual_ids = [c.get("integration_id") for c in matching_ctx]
                    errors.append(
                        f"required status check {ruby_inspect(exp_ctx)} has integration_id={ruby_inspect(actual_ids)} (expected {ruby_inspect(exp_id)})"
                    )

    exp_mq = next((r for r in exp_rules if r.get("type") == "merge_queue"), None)
    if exp_mq is not None:
        mq = next((r for r in live_rules if r.get("type") == "merge_queue"), None)
        if mq is not None:
            mq_params = mq.get("parameters") or {}
            exp_mq_params = exp_mq.get("parameters") or {}
            for key in (
                "grouping_strategy",
                "merge_method",
                "check_response_timeout_minutes",
                "max_entries_to_build",
                "max_entries_to_merge",
                "min_entries_to_merge",
                "min_entries_to_merge_wait_minutes",
            ):
                if key not in exp_mq_params:
                    continue
                if not strict_eq(mq_params.get(key), exp_mq_params[key]):
                    errors.append(
                        f"merge_queue.{key} mismatch: live={ruby_inspect(mq_params.get(key))}, expected={ruby_inspect(exp_mq_params[key])}"
                    )

    if errors:
        for e in errors:
            sys.stderr.write(f"apply_main_ruleset verify error ({expected.get('name')}): {e}\n")
        sys.exit(1)
    print(f"[apply_main_ruleset] Verified active ruleset #{live.get('id')} ({live.get('name')}) on {repo}.")

elif cmd == "verify_effective_branch_rules":
    expected = json.loads(Path(args[0]).read_text(encoding="utf-8"))
    repo = args[1]
    branch = args[2]
    ruleset_rel = args[3]
    errors = []
    try:
        live_rules = json.loads(sys.stdin.read())
    except json.JSONDecodeError as e:
        errors.append(f"invalid JSON API response: {e}")
        live_rules = []

    if not isinstance(live_rules, list):
        errors.append(f"unexpected API response type {ruby_class(live_rules)} (expected JSON array of active rules)")
        live_rules = []

    exp_rules = expected.get("rules") if isinstance(expected.get("rules"), list) else []
    exp_types = []
    for r in exp_rules:
        if isinstance(r, dict) and r.get("type") is not None and r.get("type") not in exp_types:
            exp_types.append(r.get("type"))
    live_types = [r.get("type") for r in live_rules if isinstance(r, dict)]
    for req_type in exp_types:
        if req_type not in live_types:
            errors.append(f"missing effective rule type {req_type}")

    for forbidden_type in ("deletion", "pull_request", "non_fast_forward"):
        if forbidden_type not in exp_types and forbidden_type in live_types:
            errors.append(f"unexpected effective rule type {forbidden_type} (must be excluded)")

    exp_pr = next((r for r in exp_rules if isinstance(r, dict) and r.get("type") == "pull_request"), None)
    pr_rules = [r for r in live_rules if isinstance(r, dict) and r.get("type") == "pull_request"]
    if exp_pr is not None and pr_rules:
        exp_pr_params = exp_pr.get("parameters") if isinstance(exp_pr.get("parameters"), dict) else {}
        pr_keys = [
            key for key in (
                "required_approving_review_count",
                "dismiss_stale_reviews_on_push",
                "require_code_owner_review",
                "require_last_push_approval",
                "required_review_thread_resolution",
            )
            if key in exp_pr_params
        ]
        pr_match = any(
            isinstance(r.get("parameters"), dict)
            and all(strict_eq(r["parameters"].get(key), exp_pr_params[key]) for key in pr_keys)
            for r in pr_rules
        )
        if not pr_match:
            key_errors = []
            for key in pr_keys:
                key_ok = any(
                    isinstance(r.get("parameters"), dict)
                    and strict_eq(r["parameters"].get(key), exp_pr_params[key])
                    for r in pr_rules
                )
                if key_ok:
                    continue
                actual_vals = []
                for r in pr_rules:
                    val = r["parameters"].get(key) if isinstance(r.get("parameters"), dict) else None
                    if not any(strict_eq(val, existing) for existing in actual_vals):
                        actual_vals.append(val)
                live_repr = ruby_inspect(actual_vals[0]) if len(actual_vals) == 1 else ruby_inspect(actual_vals)
                if exp_pr_params[key] is True:
                    key_errors.append(f"pull_request.{key} must be true (live={live_repr})")
                else:
                    key_errors.append(
                        f"pull_request.{key} mismatch: live={live_repr}, expected={ruby_inspect(exp_pr_params[key])}"
                    )
            if not key_errors:
                errors.append("no effective pull_request rule matches all expected parameters")
            else:
                errors.extend(key_errors)

    exp_rsc = next((r for r in exp_rules if isinstance(r, dict) and r.get("type") == "required_status_checks"), None)
    rsc_rules = [r for r in live_rules if isinstance(r, dict) and r.get("type") == "required_status_checks"]
    if exp_rsc is not None and rsc_rules:
        strict_ok = any(
            isinstance(r.get("parameters"), dict)
            and r["parameters"].get("strict_required_status_checks_policy") is True
            for r in rsc_rules
        )
        if not strict_ok:
            errors.append("strict_required_status_checks_policy must be true")

        live_checks = []
        for r in rsc_rules:
            params = r.get("parameters") if isinstance(r.get("parameters"), dict) else {}
            checks = params.get("required_status_checks")
            if isinstance(checks, list):
                for c in checks:
                    if isinstance(c, dict):
                        live_checks.append(c)

        exp_checks = dig(exp_rsc, "parameters", "required_status_checks") or []
        for exp in exp_checks:
            exp_ctx = exp.get("context")
            exp_id = exp.get("integration_id")
            matching_ctx = [c for c in live_checks if c.get("context") == exp_ctx]
            if not matching_ctx:
                errors.append(f"missing required status check {ruby_inspect(exp_ctx)}")
            elif exp_id is not None and not any(strict_eq(c.get("integration_id"), exp_id) for c in matching_ctx):
                actual_ids = []
                for c in matching_ctx:
                    cid = c.get("integration_id")
                    if not any(strict_eq(cid, existing) for existing in actual_ids):
                        actual_ids.append(cid)
                errors.append(
                    f"required status check {ruby_inspect(exp_ctx)} has integration_id={ruby_inspect(actual_ids)} (expected {ruby_inspect(exp_id)})"
                )

    exp_mq = next((r for r in exp_rules if isinstance(r, dict) and r.get("type") == "merge_queue"), None)
    mq_rules = [r for r in live_rules if isinstance(r, dict) and r.get("type") == "merge_queue"]
    if exp_mq is not None and mq_rules:
        exp_mq_params = exp_mq.get("parameters") if isinstance(exp_mq.get("parameters"), dict) else {}
        mq_keys = [
            key for key in (
                "grouping_strategy",
                "merge_method",
                "check_response_timeout_minutes",
                "max_entries_to_build",
                "max_entries_to_merge",
                "min_entries_to_merge",
                "min_entries_to_merge_wait_minutes",
            )
            if key in exp_mq_params
        ]
        mq_match = any(
            isinstance(r.get("parameters"), dict)
            and all(strict_eq(r["parameters"].get(key), exp_mq_params[key]) for key in mq_keys)
            for r in mq_rules
        )
        if not mq_match:
            key_errors = []
            for key in mq_keys:
                key_ok = any(
                    isinstance(r.get("parameters"), dict)
                    and strict_eq(r["parameters"].get(key), exp_mq_params[key])
                    for r in mq_rules
                )
                if key_ok:
                    continue
                actual_vals = []
                for r in mq_rules:
                    val = r["parameters"].get(key) if isinstance(r.get("parameters"), dict) else None
                    if not any(strict_eq(val, existing) for existing in actual_vals):
                        actual_vals.append(val)
                live_repr = ruby_inspect(actual_vals[0]) if len(actual_vals) == 1 else ruby_inspect(actual_vals)
                key_errors.append(
                    f"merge_queue.{key} mismatch: live={live_repr}, expected={ruby_inspect(exp_mq_params[key])}"
                )
            if not key_errors:
                errors.append("no effective merge_queue rule matches all expected parameters")
            else:
                errors.extend(key_errors)

    if errors:
        for e in errors:
            sys.stderr.write(f"apply_main_ruleset verify-effective error ({branch}): {e}\n")
        sys.stderr.write("\n")
        sys.stderr.write(
            f"Remediation: Effective branch rules on {repo} ({branch}) have drifted from {ruleset_rel}.\n"
        )
        sys.stderr.write(
            "A repository administrator should dispatch .github/workflows/ruleset-sync.yml (dry_run=false) or re-apply and verify locally with:\n"
        )
        sys.stderr.write(f"  ./tools/ci/apply_main_ruleset.sh --repo {repo}\n")
        sys.stderr.write(f"  ./tools/ci/apply_main_ruleset.sh --repo {repo} --verify\n")
        sys.exit(1)

    print(f"[apply_main_ruleset] Verified effective branch rules on {repo} ({branch}).")

else:
    sys.stderr.write(f"apply_main_ruleset internal error: unknown helper command {cmd!r}\n")
    sys.exit(2)
PYEOF

run_json_helper() {
  python3 -c "$JSON_HELPER_PY" "$@"
}

if [ "$PHASE" = "phase1" ]; then
  PHASE1_TEMP_FILE="$(mktemp)"
  run_json_helper phase1 "$MAIN_RULESET_FILE" "$PHASE1_TEMP_FILE"
  EFFECTIVE_MAIN_RULESET_FILE="$PHASE1_TEMP_FILE"
fi

ruleset_name_for_file() {
  run_json_helper ruleset_name "$1"
}

if [ "$MODE" = "dry-run" ]; then
  run_json_helper validate_declarative "$MAIN_RULESET_FILE" "phase2"
  run_json_helper validate_declarative "$EFFECTIVE_MAIN_RULESET_FILE" "$PHASE"
  ruleset_name="$(ruleset_name_for_file "$EFFECTIVE_MAIN_RULESET_FILE")"
  echo "[apply_main_ruleset] Dry-run OK (phase=${PHASE}) for ${REPO} (ruleset '${ruleset_name}'):"
  cat "$EFFECTIVE_MAIN_RULESET_FILE"
  exit 0
fi

if ! command -v gh >/dev/null 2>&1; then
  echo "apply_main_ruleset error: GitHub CLI 'gh' is required." >&2
  exit 1
fi

API_HEADERS=(
  -H "Accept: application/vnd.github+json"
  -H "X-GitHub-Api-Version: 2022-11-28"
)

RULESETS_LIST_CACHE=""
RULESETS_LIST_CACHED=false

fetch_repo_rulesets_json() {
  if [ "$RULESETS_LIST_CACHED" = true ]; then
    printf '%s' "$RULESETS_LIST_CACHE"
    return 0
  fi
  gh api "${API_HEADERS[@]}" "/repos/${REPO}/rulesets"
}

populate_rulesets_list_cache() {
  local fetched
  if fetched="$(gh api "${API_HEADERS[@]}" "/repos/${REPO}/rulesets")"; then
    RULESETS_LIST_CACHE="$fetched"
    RULESETS_LIST_CACHED=true
  fi
}

find_existing_ruleset_id() {
  local target_name="$1"
  fetch_repo_rulesets_json | run_json_helper find_ruleset_id "$target_name"
}

check_active_branch_rulesets_present() {
  local active_count
  active_count="$(fetch_repo_rulesets_json | run_json_helper count_active_branch_rulesets)"
  if [ "${active_count}" -eq 0 ]; then
    echo "apply_main_ruleset error: refs/heads/main has zero active branch rulesets on ${REPO}. Run ./tools/ci/apply_main_ruleset.sh --repo ${REPO} with repository admin credentials." >&2
    return 1
  fi
}

verify_live_ruleset() {
  local ruleset_file="$1"
  local ruleset_name
  ruleset_name="$(ruleset_name_for_file "$ruleset_file")"

  local ruleset_id
  ruleset_id="$(find_existing_ruleset_id "$ruleset_name")"
  if [ -z "$ruleset_id" ]; then
    echo "apply_main_ruleset error: ruleset '${ruleset_name}' not found on ${REPO}." >&2
    return 1
  fi

  local live_json
  live_json="$(gh api "${API_HEADERS[@]}" "/repos/${REPO}/rulesets/${ruleset_id}")"
  printf '%s' "$live_json" | run_json_helper verify_live_ruleset "$ruleset_file" "$REPO"
}

verify_effective_branch_rules() {
  local ruleset_file="$1"
  local branch="$2"
  local ruleset_rel="${3:-${ruleset_file#"$REPO_ROOT"/}}"
  local live_json
  if ! live_json="$(gh api "${API_HEADERS[@]}" "/repos/${REPO}/rules/branches/${branch}")"; then
    echo "apply_main_ruleset verify-effective error (${branch}): failed to query GET /repos/${REPO}/rules/branches/${branch}." >&2
    return 1
  fi
  printf '%s' "$live_json" | run_json_helper verify_effective_branch_rules "$ruleset_file" "$REPO" "$branch" "$ruleset_rel"
}

apply_ruleset() {
  local ruleset_file="$1"
  local ruleset_name
  ruleset_name="$(ruleset_name_for_file "$ruleset_file")"

  local existing_id
  existing_id="$(find_existing_ruleset_id "$ruleset_name")"
  if [ -n "$existing_id" ]; then
    echo "[apply_main_ruleset] Updating existing ruleset #${existing_id} ('${ruleset_name}') on ${REPO}..."
    gh api --method PUT "${API_HEADERS[@]}" "/repos/${REPO}/rulesets/${existing_id}" --input "$ruleset_file" > /dev/null
  else
    echo "[apply_main_ruleset] Creating ruleset '${ruleset_name}' on ${REPO}..."
    gh api --method POST "${API_HEADERS[@]}" "/repos/${REPO}/rulesets" --input "$ruleset_file" > /dev/null
  fi
}

if [ "$MODE" = "verify" ]; then
  verify_failed=0
  populate_rulesets_list_cache
  if ! check_active_branch_rulesets_present; then
    verify_failed=1
  fi
  if ! verify_live_ruleset "$EFFECTIVE_MAIN_RULESET_FILE"; then
    verify_failed=1
  fi
  exit "$verify_failed"
fi

if [ "$MODE" = "verify-effective" ]; then
  if ! verify_effective_branch_rules "$EFFECTIVE_MAIN_RULESET_FILE" "main" ".github/rulesets/main-protection.json"; then
    exit 1
  fi
  exit 0
fi

run_json_helper validate_declarative "$MAIN_RULESET_FILE" "phase2"
run_json_helper validate_declarative "$EFFECTIVE_MAIN_RULESET_FILE" "$PHASE"

apply_ruleset "$EFFECTIVE_MAIN_RULESET_FILE"

RULESETS_LIST_CACHED=false
populate_rulesets_list_cache
if ! verify_live_ruleset "$EFFECTIVE_MAIN_RULESET_FILE"; then
  exit 1
fi
