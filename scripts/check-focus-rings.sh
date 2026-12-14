#!/bin/sh
# Static accessibility audit: ensures every SwiftUI `.focusable(` and
# `.focusEffectDisabled(` call outside Linkpoint/FocusRingPolicy.swift
# is paired with `linkpointFocusRing` or `linkpointFocusableHeader`
# (WCAG 2.2 SC 2.4.7, SC 1.4.11, SC 2.4.13; Failure F78).
set -eu

REPO_ROOT="${1:-.}"

python3 - "$REPO_ROOT" <<'PY'
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1]).resolve()
src_dir = root / "Linkpoint"
allowed_rel = pathlib.Path("Linkpoint/FocusRingPolicy.swift")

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


focusable_pattern = re.compile(r"\.\s*focusable\s*\(")
disabled_effect_pattern = re.compile(r"\.\s*focusEffectDisabled\s*\(")
ring_companion_pattern = re.compile(r"\b(linkpointFocusRing|linkpointFocusableHeader)\s*\(")
adoption_pattern = re.compile(
    r"\b(linkpointFocusRing|linkpointFocusableHeader|linkpointFocusableSurface|LinkpointFocusableButtonStyle)\s*\("
)

WINDOW_RADIUS = 12

violations = []
adoption_counts = {
    "linkpointFocusRing": 0,
    "linkpointFocusableHeader": 0,
    "linkpointFocusableSurface": 0,
    "LinkpointFocusableButtonStyle": 0,
}
adopted_files = set()

for swift_file in sorted(src_dir.rglob("*.swift")):
    rel = swift_file.relative_to(root)
    if rel == allowed_rel:
        continue

    raw_text = swift_file.read_text(encoding="utf-8")
    cleaned = strip_comments_and_strings(raw_text)
    clean_lines = cleaned.splitlines()
    orig_lines = raw_text.splitlines()

    for idx, (clean_line, orig_line) in enumerate(zip(clean_lines, orig_lines)):
        line_no = idx + 1
        for match in adoption_pattern.finditer(clean_line):
            adoption_counts[match.group(1)] += 1
            adopted_files.add(rel.as_posix())

        window_start = max(0, idx - WINDOW_RADIUS)
        window_end = min(len(clean_lines), idx + WINDOW_RADIUS + 1)
        window_text = "\n".join(clean_lines[window_start:window_end])

        if focusable_pattern.search(clean_line):
            if not ring_companion_pattern.search(window_text):
                violations.append((
                    rel.as_posix(),
                    line_no,
                    "bare .focusable() without linkpointFocusRing/linkpointFocusableHeader",
                    orig_line.strip(),
                ))

        if disabled_effect_pattern.search(clean_line):
            if not ring_companion_pattern.search(window_text):
                violations.append((
                    rel.as_posix(),
                    line_no,
                    ".focusEffectDisabled() without linkpointFocusRing/linkpointFocusableHeader (WCAG F78)",
                    orig_line.strip(),
                ))

total_adopted = sum(adoption_counts.values())
print(
    f"Focus ring audit: {total_adopted} call site(s) across {len(adopted_files)} view file(s) "
    f"[linkpointFocusRing={adoption_counts['linkpointFocusRing']}, "
    f"linkpointFocusableHeader={adoption_counts['linkpointFocusableHeader']}, "
    f"linkpointFocusableSurface={adoption_counts['linkpointFocusableSurface']}, "
    f"LinkpointFocusableButtonStyle={adoption_counts['LinkpointFocusableButtonStyle']}]"
)

if violations:
    print(
        f"FAIL: Found {len(violations)} focus-ring guardrail violation(s) "
        f"outside {allowed_rel.as_posix()}:",
        file=sys.stderr,
    )
    for rel_path, line_no, reason, snippet in violations:
        print(f"  {rel_path}:{line_no}: {reason} — {snippet}", file=sys.stderr)
    sys.exit(1)

print("PASS: Zero bare .focusable() or .focusEffectDisabled() calls without linkpointFocusRing.")
PY
