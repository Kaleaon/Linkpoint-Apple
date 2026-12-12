#!/usr/bin/env python3
"""Static guardrail checking Linkpoint/*.swift SwiftUI views for theme and typography regressions.

Fails if any SwiftUI view file under Linkpoint/ contains an un-exempted:
  1. Fixed-point system font: `.font(.system(size: ...))`
  2. Raw semantic SwiftUI font: `.font(.footnote)`, `.font(.caption)`, `.font(.body)`, etc.
  3. Hardcoded system background color: `Color(.systemBackground)`,
     `Color(.secondarySystemBackground)`, `Color(.tertiarySystemBackground)`,
     or `UIColor.*Background`.

Add `// linkpoint-theme-opt-out: <reason>` on the same line to explicitly exempt
a deliberate exception.
"""

from __future__ import annotations

import glob
import os
import re
import sys

OPT_OUT_MARKER = "linkpoint-theme-opt-out:"

FIXED_FONT_RE = re.compile(r"\.font\(\s*\.system\s*\(\s*size:")
RAW_SEMANTIC_FONT_RE = re.compile(
    r"\.font\(\s*(?:\.(?:largeTitle|title2|title3|title|headline|body|callout|subheadline|footnote|caption2|caption)\b|\.system\s*\(\s*\.)"
)
SYSTEM_BG_RE = re.compile(
    r"Color\s*\(\s*\.(?:systemBackground|secondarySystemBackground|tertiarySystemBackground)\s*\)"
    r"|UIColor\.(?:systemBackground|secondarySystemBackground|tertiarySystemBackground)\b"
)
VIEW_CONFORMANCE_RE = re.compile(r":\s*(?:any\s+)?View\b")
THEME_ADOPTION_MARKERS = (
    "linkpointTheme",
    "linkpointScreenSurface",
    "linkpointFormSurface",
    "linkpointCardSurface",
    "ThemedToolPanel",
    "ThemedHudChip",
)


def main() -> int:
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    swift_files = sorted(glob.glob(os.path.join(repo_root, "Linkpoint", "*.swift")))

    violations: list[str] = []
    view_file_count = 0
    themed_view_count = 0

    for path in swift_files:
        base = os.path.basename(path)
        if base == "UiFontScale.swift":
            continue

        with open(path, encoding="utf-8") as fh:
            text = fh.read()

        if VIEW_CONFORMANCE_RE.search(text):
            view_file_count += 1
            if any(marker in text for marker in THEME_ADOPTION_MARKERS):
                themed_view_count += 1

        for lineno, line in enumerate(text.splitlines(), start=1):
            stripped = line.strip()
            if stripped.startswith("//") or OPT_OUT_MARKER in line:
                continue
            if FIXED_FONT_RE.search(line):
                violations.append(
                    f"Linkpoint/{base}:{lineno}: fixed-point font `{stripped}` — use `.linkpointFont(_:)` or `.linkpointMonospacedFont(_:)`"
                )
            elif RAW_SEMANTIC_FONT_RE.search(line):
                violations.append(
                    f"Linkpoint/{base}:{lineno}: raw SwiftUI font `{stripped}` — use `.linkpointFont(_:)` or `.linkpointMonospacedFont(_:)`"
                )
            if SYSTEM_BG_RE.search(line):
                violations.append(
                    f"Linkpoint/{base}:{lineno}: un-themed system background `{stripped}` — use `linkpointScreenSurface()`, `linkpointFormSurface()`, `linkpointCardSurface()`, or `theme.scheme.*`"
                )

    print(
        f"Scanned {len(swift_files)} Swift files ({view_file_count} SwiftUI view files; "
        f"{themed_view_count}/{view_file_count} adopt theme tokens/surfaces)."
    )
    if violations:
        print(f"FAIL: {len(violations)} theme/typography regression(s) found:", file=sys.stderr)
        for v in violations:
            print(f"  {v}", file=sys.stderr)
        return 1

    print("PASS: zero un-exempted fixed-point fonts, raw SwiftUI fonts, or system backgrounds.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
