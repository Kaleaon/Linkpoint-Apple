#!/bin/sh
# Static accessibility audit: ensures every SwiftUI Toggle and Slider
# outside Linkpoint/AccessibleControls.swift uses the shared accessible
# wrappers (AccessibleSwitchRow, AccessibleInlineToggle, AccessibleLabeledSlider).
set -eu

REPO_ROOT="${1:-.}"

python3 - "$REPO_ROOT" <<'PY'
import json
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1]).resolve()
src_dir = root / "Linkpoint"
contract_path = root / "tools" / "ci" / "contracts" / "guardrail-contracts.v1.json"

raw_controls = ["Toggle", "Slider"]
required_wrappers = ["AccessibleSwitchRow", "AccessibleInlineToggle", "AccessibleLabeledSlider"]
allowed_rel = pathlib.Path("Linkpoint/AccessibleControls.swift")

if contract_path.is_file():
    contract = json.loads(contract_path.read_text(encoding="utf-8"))
    apple_ctrl = contract.get("accessibleControlWrappers", {}).get("apple", {})
    if apple_ctrl.get("bannedRawControls"):
        raw_controls = list(apple_ctrl["bannedRawControls"])
    if apple_ctrl.get("requiredWrappers"):
        required_wrappers = list(apple_ctrl["requiredWrappers"])
    if apple_ctrl.get("allowedWrapperDefinitionFile"):
        allowed_rel = pathlib.Path(apple_ctrl["allowedWrapperDefinitionFile"])

if not src_dir.is_dir():
    print(f"ERROR: Linkpoint directory not found at {src_dir}", file=sys.stderr)
    sys.exit(2)


def strip_comments_and_strings(source: str) -> str:
    """Replace Swift comments and string literals with spaces while preserving line numbers."""
    out = []
    i = 0
    n = len(source)
    block_depth = 0
    in_string = False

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

        if ch == '"':
            in_string = True
            out.append(" ")
            i += 1
            continue

        out.append(ch)
        i += 1

    return "".join(out)


raw_pattern = re.compile(r"\b(" + "|".join(re.escape(c) for c in raw_controls) + r")\s*\(")
wrapper_pattern = re.compile(r"\b(" + "|".join(re.escape(w) for w in required_wrappers) + r")\s*\(")

violations = []
wrapper_counts = {w: 0 for w in required_wrappers}
migrated_files = set()

for swift_file in sorted(src_dir.rglob("*.swift")):
    rel = swift_file.relative_to(root)
    if rel == allowed_rel:
        continue

    raw_text = swift_file.read_text(encoding="utf-8")
    cleaned = strip_comments_and_strings(raw_text)

    for line_no, (clean_line, orig_line) in enumerate(
        zip(cleaned.splitlines(), raw_text.splitlines()), start=1
    ):
        for match in wrapper_pattern.finditer(clean_line):
            wrapper_counts[match.group(1)] += 1
            migrated_files.add(rel.as_posix())
        for match in raw_pattern.finditer(clean_line):
            violations.append((rel.as_posix(), line_no, match.group(1), orig_line.strip()))

total_wrappers = sum(wrapper_counts.values())
total_controls = total_wrappers + len(violations)
adoption_pct = (total_wrappers / total_controls * 100.0) if total_controls else 100.0

print(
    f"Accessible form control audit: {total_wrappers}/{total_controls} "
    f"({adoption_pct:.1f}%) across {len(migrated_files)} view files "
    f"[AccessibleSwitchRow={wrapper_counts['AccessibleSwitchRow']}, "
    f"AccessibleInlineToggle={wrapper_counts['AccessibleInlineToggle']}, "
    f"AccessibleLabeledSlider={wrapper_counts['AccessibleLabeledSlider']}]"
)

if violations:
    print(
        f"FAIL: Found {len(violations)} unapproved raw Toggle/Slider call(s) "
        f"outside {allowed_rel.as_posix()}:",
        file=sys.stderr,
    )
    for rel_path, line_no, kind, snippet in violations:
        print(f"  {rel_path}:{line_no}: raw {kind}( — {snippet}", file=sys.stderr)
    sys.exit(1)

print("PASS: Zero unapproved raw Toggle/Slider calls outside Linkpoint/AccessibleControls.swift.")
PY
