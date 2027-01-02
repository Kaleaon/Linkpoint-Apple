#!/bin/sh
# Static accessibility audit:
#   1. Ensures every SwiftUI `.focusable(` and `.focusEffectDisabled(` call
#      outside Linkpoint/FocusRingPolicy.swift is paired with
#      `linkpointFocusRing` or `linkpointFocusableHeader`
#      (WCAG 2.2 SC 2.4.7, SC 1.4.11, SC 2.4.13; Failure F78).
#   2. Enforces a fail-closed, zero-slack, downward-only per-file ceiling
#      ratchet (`scripts/plain-button-ceilings.txt`) against
#      `.buttonStyle(.plain)` and `PlainButtonStyle()` outside
#      Linkpoint/FocusRingPolicy.swift so custom buttons use
#      `LinkpointFocusableButtonStyle` (or its `.linkpointFocusable*`
#      shorthands) instead of stripping focus rings.
#
# Usage:
#   sh scripts/check-focus-rings.sh [repo_root] [--previous-ceilings <file>]
set -eu

python3 - "$@" <<'PY'
import argparse
import json
import pathlib
import re
import sys

CEILINGS_REL_PATH = pathlib.Path("scripts/plain-button-ceilings.txt")
ALLOWED_REL_PATH = pathlib.Path("Linkpoint/FocusRingPolicy.swift")
CONTRACT_REL_PATH = pathlib.Path("tools/ci/contracts/guardrail-contracts.v1.json")


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Audit SwiftUI focus rings and enforce plain-button ceilings."
    )
    parser.add_argument(
        "repo_root",
        nargs="?",
        default=".",
        help="Path to the repository root (default: current directory).",
    )
    parser.add_argument(
        "--previous-ceilings",
        type=pathlib.Path,
        default=None,
        help="Merge-base copy of scripts/plain-button-ceilings.txt; rejects new entries or raised ceilings.",
    )
    return parser.parse_args(argv)


def strip_comments_and_strings(source: str) -> str:
    """Replace Swift comments and string literals with spaces while preserving line numbers."""
    out = []
    i = 0
    n = len(source)
    block_depth = 0
    in_string = False
    in_multiline_string = False

    while i < n:
        ch = source[i]
        nxt = source[i + 1] if i + 1 < n else ""

        if block_depth > 0:
            if ch == "/" and nxt == "*":
                block_depth += 1
                out.append("  ")
                i += 2
            elif ch == "*" and nxt == "/":
                block_depth -= 1
                out.append("  ")
                i += 2
            elif ch == "\n":
                out.append("\n")
                i += 1
            else:
                out.append(" ")
                i += 1
            continue

        if in_multiline_string:
            if source[i : i + 3] == '"""':
                in_multiline_string = False
                out.append("   ")
                i += 3
            elif ch == "\n":
                out.append("\n")
                i += 1
            else:
                out.append(" ")
                i += 1
            continue

        if in_string:
            if ch == "\\" and i + 1 < n:
                out.append("  ")
                i += 2
            elif ch == '"':
                in_string = False
                out.append(" ")
                i += 1
            elif ch == "\n":
                out.append("\n")
                i += 1
            else:
                out.append(" ")
                i += 1
            continue

        if ch == "/" and nxt == "/":
            while i < n and source[i] != "\n":
                out.append(" ")
                i += 1
            continue

        if ch == "/" and nxt == "*":
            block_depth = 1
            out.append("  ")
            i += 2
            continue

        if source[i : i + 3] == '"""':
            in_multiline_string = True
            out.append("   ")
            i += 3
            continue

        if ch == '"':
            in_string = True
            out.append(" ")
            i += 1
            continue

        out.append(ch)
        i += 1

    return "".join(out)


def parse_ceilings_file(path: pathlib.Path, display_name: str) -> tuple[dict[str, int], list[str]]:
    """Parse a per-file plain-button ceilings file; fail closed on missing/malformed data."""
    ceilings: dict[str, int] = {}
    errors: list[str] = []

    if not path.is_file():
        errors.append(f"Missing plain-button ceilings file: {display_name}")
        return ceilings, errors

    try:
        raw_lines = path.read_text(encoding="utf-8").splitlines()
    except OSError as exc:
        errors.append(f"Unreadable plain-button ceilings file {display_name}: {exc}")
        return ceilings, errors

    seen_order: list[str] = []
    for line_no, raw_line in enumerate(raw_lines, 1):
        stripped = raw_line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        parts = stripped.split()
        if len(parts) != 2:
            errors.append(
                f"{display_name}:{line_no}: expected '<repo-relative-path> <positive-int>', got {raw_line!r}"
            )
            continue
        rel_path, count_str = parts
        try:
            ceiling = int(count_str)
        except ValueError:
            errors.append(
                f"{display_name}:{line_no}: ceiling must be a positive integer, got {count_str!r}"
            )
            continue
        if ceiling <= 0:
            errors.append(
                f"{display_name}:{line_no}: ceiling for '{rel_path}' must be > 0 (remove zero-count entries)"
            )
            continue
        if rel_path in ceilings:
            errors.append(
                f"{display_name}:{line_no}: duplicate ceiling entry for '{rel_path}'"
            )
            continue
        ceilings[rel_path] = ceiling
        seen_order.append(rel_path)

    if seen_order != sorted(seen_order):
        errors.append(
            f"{display_name}: entries must be sorted lexicographically by repo-relative path"
        )

    return ceilings, errors


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    root = pathlib.Path(args.repo_root).resolve()
    src_dir = root / "Linkpoint"

    if not src_dir.is_dir():
        print(f"ERROR: Linkpoint directory not found at {src_dir}", file=sys.stderr)
        return 2

    previous_ceilings: dict[str, int] | None = None
    if args.previous_ceilings is not None:
        previous_ceilings, prev_errors = parse_ceilings_file(
            args.previous_ceilings, str(args.previous_ceilings)
        )
        if prev_errors:
            print(
                f"FAIL: Invalid --previous-ceilings file ({len(prev_errors)} error(s)):",
                file=sys.stderr,
            )
            for err in prev_errors:
                print(f"  {err}", file=sys.stderr)
            return 1

    ceilings_rel_path = CEILINGS_REL_PATH
    allowed_rel_path = ALLOWED_REL_PATH
    window_radius = 12
    paired_helpers = ["linkpointFocusRing", "linkpointFocusableHeader"]
    adoption_helpers = [
        "linkpointFocusRing",
        "linkpointFocusableHeader",
        "linkpointFocusableSurface",
        "LinkpointFocusableButtonStyle",
    ]
    contract_path = root / CONTRACT_REL_PATH
    if contract_path.is_file():
        contract = json.loads(contract_path.read_text(encoding="utf-8"))
        focus_apple = contract.get("focusRingPairing", {}).get("apple", {})
        ratchet_apple = contract.get("plainButtonRatchet", {}).get("apple", {})
        if ratchet_apple.get("ceilingsFile"):
            ceilings_rel_path = pathlib.Path(ratchet_apple["ceilingsFile"])
        if focus_apple.get("allowedPolicyFile"):
            allowed_rel_path = pathlib.Path(focus_apple["allowedPolicyFile"])
        if isinstance(focus_apple.get("windowRadiusLines"), int):
            window_radius = int(focus_apple["windowRadiusLines"])
        if focus_apple.get("pairedCompanionHelpers"):
            paired_helpers = list(focus_apple["pairedCompanionHelpers"])
        if focus_apple.get("adoptionHelpers"):
            adoption_helpers = list(focus_apple["adoptionHelpers"])

    ceilings_path = root / ceilings_rel_path
    ceilings, ceiling_errors = parse_ceilings_file(ceilings_path, ceilings_rel_path.as_posix())

    focusable_pattern = re.compile(r"\.\s*focusable\s*\(")
    disabled_effect_pattern = re.compile(r"\.\s*focusEffectDisabled\s*\(")
    ring_companion_pattern = re.compile(
        r"\b(" + "|".join(re.escape(h) for h in paired_helpers) + r")\s*\("
    )
    adoption_pattern = re.compile(
        r"\b("
        + "|".join(re.escape(h) for h in adoption_helpers)
        + r")\s*\("
        r"|\.\s*buttonStyle\s*\(\s*\.\s*(linkpointFocusable(?:Capsule|Circle|Rectangle)?)\b"
    )
    plain_button_pattern = re.compile(
        r"\.\s*buttonStyle\s*\(\s*\.\s*plain\s*\)|\bPlainButtonStyle\s*\(\s*\)"
    )

    WINDOW_RADIUS = window_radius

    violations: list[tuple[str, int, str, str]] = []
    ratchet_errors: list[str] = list(ceiling_errors)
    adoption_counts = {helper: 0 for helper in adoption_helpers}
    adopted_files: set[str] = set()
    scanned_files: set[str] = set()
    plain_button_hits_by_file: dict[str, list[tuple[int, str]]] = {}

    for swift_file in sorted(src_dir.rglob("*.swift")):
        rel = swift_file.relative_to(root)
        if rel == allowed_rel_path:
            continue

        rel_posix = rel.as_posix()
        scanned_files.add(rel_posix)

        raw_text = swift_file.read_text(encoding="utf-8")
        cleaned = strip_comments_and_strings(raw_text)
        clean_lines = cleaned.splitlines()
        orig_lines = raw_text.splitlines()
        code_line_indices = [
            i for i, line in enumerate(clean_lines) if line.strip()
        ]
        code_pos_by_line = {
            line_idx: pos for pos, line_idx in enumerate(code_line_indices)
        }

        for idx, (clean_line, orig_line) in enumerate(zip(clean_lines, orig_lines)):
            line_no = idx + 1
            for match in adoption_pattern.finditer(clean_line):
                key = match.group(1)
                if key is None:
                    key = "LinkpointFocusableButtonStyle"
                adoption_counts[key] += 1
                adopted_files.add(rel_posix)

            code_pos = code_pos_by_line.get(idx)
            if code_pos is not None:
                code_start = max(0, code_pos - WINDOW_RADIUS)
                code_end = min(len(code_line_indices), code_pos + WINDOW_RADIUS + 1)
                window_text = "\n".join(
                    clean_lines[code_line_indices[p]]
                    for p in range(code_start, code_end)
                )
            else:
                window_text = ""

            if focusable_pattern.search(clean_line):
                if not ring_companion_pattern.search(window_text):
                    violations.append((
                        rel_posix,
                        line_no,
                        "bare .focusable() without linkpointFocusRing/linkpointFocusableHeader",
                        orig_line.strip(),
                    ))

            if disabled_effect_pattern.search(clean_line):
                if not ring_companion_pattern.search(window_text):
                    violations.append((
                        rel_posix,
                        line_no,
                        ".focusEffectDisabled() without linkpointFocusRing/linkpointFocusableHeader (WCAG F78)",
                        orig_line.strip(),
                    ))

        file_plain_hits: list[tuple[int, str]] = []
        for match in plain_button_pattern.finditer(cleaned):
            line_no = cleaned.count("\n", 0, match.start()) + 1
            snippet = orig_lines[line_no - 1].strip() if line_no - 1 < len(orig_lines) else ""
            file_plain_hits.append((line_no, snippet))
        if file_plain_hits:
            plain_button_hits_by_file[rel_posix] = file_plain_hits

    remediation = (
        "Use .buttonStyle(.linkpointFocusable), .buttonStyle(.linkpointFocusableCapsule), "
        ".buttonStyle(.linkpointFocusableCircle), .buttonStyle(.linkpointFocusableRectangle), "
        "or LinkpointFocusableButtonStyle(...) instead of .buttonStyle(.plain) / PlainButtonStyle()."
    )

    if not ceiling_errors:
        for rel_posix in sorted(scanned_files):
            hits = plain_button_hits_by_file.get(rel_posix, [])
            count = len(hits)
            if rel_posix in ceilings:
                ceiling = ceilings[rel_posix]
                if count == 0:
                    ratchet_errors.append(
                        f"{CEILINGS_REL_PATH.as_posix()}: stale ceiling entry '{rel_posix}' "
                        "(file has 0 plain buttons — remove the entry; the ratchet only tightens)."
                    )
                elif count > ceiling:
                    ratchet_errors.append(
                        f"{rel_posix}: plain-button count increased from ceiling {ceiling} to {count}. "
                        f"{remediation}"
                    )
                    for line_no, snippet in hits:
                        ratchet_errors.append(f"  {rel_posix}:{line_no}: {snippet}")
                elif count < ceiling:
                    ratchet_errors.append(
                        f"{rel_posix}: plain-button count is now {count}, below ceiling {ceiling}. "
                        f"Lower the ceiling to {count} in {CEILINGS_REL_PATH.as_posix()} (ceilings never carry slack)."
                    )
            elif count > 0:
                ratchet_errors.append(
                    f"{rel_posix}: found {count} plain-button call site(s) in an unlisted file. "
                    f"{remediation}"
                )
                for line_no, snippet in hits:
                    ratchet_errors.append(f"  {rel_posix}:{line_no}: {snippet}")

        for rel_posix in sorted(ceilings):
            if rel_posix not in scanned_files:
                ratchet_errors.append(
                    f"{CEILINGS_REL_PATH.as_posix()}: stale ceiling entry '{rel_posix}' "
                    "(file does not exist under Linkpoint/ — remove the entry)."
                )

        if previous_ceilings is not None:
            for rel_posix, ceiling in sorted(ceilings.items()):
                old = previous_ceilings.get(rel_posix)
                if old is None:
                    ratchet_errors.append(
                        f"{CEILINGS_REL_PATH.as_posix()}: new ceiling entry '{rel_posix}' is an "
                        "upward re-baseline. New .buttonStyle(.plain) / PlainButtonStyle() sites are not allowlistable."
                    )
                elif ceiling > old:
                    ratchet_errors.append(
                        f"{CEILINGS_REL_PATH.as_posix()}: ceiling for '{rel_posix}' rose from "
                        f"{old} to {ceiling} (upward re-baseline). Ceilings only move down."
                    )

    total_adopted = sum(adoption_counts.values())
    total_plain = sum(len(hits) for hits in plain_button_hits_by_file.values())
    print(
        f"Focus ring audit: {total_adopted} call site(s) across {len(adopted_files)} view file(s) "
        f"[linkpointFocusRing={adoption_counts['linkpointFocusRing']}, "
        f"linkpointFocusableHeader={adoption_counts['linkpointFocusableHeader']}, "
        f"linkpointFocusableSurface={adoption_counts['linkpointFocusableSurface']}, "
        f"LinkpointFocusableButtonStyle={adoption_counts['LinkpointFocusableButtonStyle']}]; "
        f"plain-button ratchet: {total_plain} legacy site(s) across {len(plain_button_hits_by_file)} file(s)"
    )

    if violations:
        print(
            f"FAIL: Found {len(violations)} focus-ring guardrail violation(s) "
            f"outside {ALLOWED_REL_PATH.as_posix()}:",
            file=sys.stderr,
        )
        for rel_path, line_no, reason, snippet in violations:
            print(f"  {rel_path}:{line_no}: {reason} — {snippet}", file=sys.stderr)

    if ratchet_errors:
        print(
            f"FAIL: Plain-button ratchet failed with {len(ratchet_errors)} error(s):",
            file=sys.stderr,
        )
        for err in ratchet_errors:
            print(f"  {err}", file=sys.stderr)

    if violations or ratchet_errors:
        return 1

    print(
        "PASS: Zero bare .focusable() or .focusEffectDisabled() calls without linkpointFocusRing, "
        "and plain-button ratchet satisfied."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
PY
