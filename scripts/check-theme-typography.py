#!/usr/bin/env python3
"""Static guardrail checking Linkpoint/*.swift SwiftUI views for theme and typography regressions.

Fails if any SwiftUI view file under Linkpoint/ contains an un-exempted:
  1. Fixed-point system font: `.font(.system(size: ...))`
  2. Raw semantic SwiftUI font: `.font(.footnote)`, `.font(.caption)`, `.font(.body)`, etc.
  3. Hardcoded system background color: `Color(.systemBackground)`,
     `Color(.secondarySystemBackground)`, `Color(.tertiarySystemBackground)`,
     or `UIColor.*Background`.
  4. Raw UI `Color.*` literals (`Color.red`, `Color.green`, `Color.orange`,
     `Color.black`, `Color.white`) and shorthand status colors (`.red`, `.green`,
     `.orange`) outside exempt theme definition files.
  5. Unthemed `Form`/`List` views missing `.linkpointFormSurface()` or
     `.scrollContentBackground(.hidden)`.
  6. Ad-hoc `NavigationStack` sheets outside `SheetChromeModifier.swift`.
  7. `SheetChromeModifier.swift` missing `@Environment(\\.linkpointTheme)`,
     `linkpointScreenSurface()`, `presentationCornerRadius`,
     `presentationBackground`, or `linkpointSheetPaneTitle`.
  8. Hardcoded numeric `RoundedRectangle(cornerRadius: <number>)` literals
     outside exempt theme definition files.
  9. Raw rounded card backgrounds (`.background(theme.scheme.surface*, in: RoundedRectangle(...))`
     or `.background(RoundedRectangle(...).fill(theme.scheme.surface*))`)
     outside exempt theme definition files.

Add `// linkpoint-theme-opt-out: <reason>` on the same line (or immediately
preceding line for raw color / NavigationStack / corner radius checks) to
explicitly exempt a deliberate exception.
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
RAW_COLOR_RE = re.compile(r"\bColor\.(?:red|green|orange|black|white)\b")
SHORTHAND_STATUS_COLOR_RE = re.compile(
    r"(?<![A-Za-z0-9_\)\]\?!\"'])\.(?:red|green|orange)\b"
)
STRING_LITERAL_RE = re.compile(r'"(?:\\.|[^"\\])*"')
RAW_COLOR_EXEMPT_FILES = frozenset(
    {
        "Theme.swift",
        "Palettes.swift",
        "AppearanceViews.swift",
        "CustomThemeStudioView.swift",
    }
)
FORM_OR_LIST_RE = re.compile(r"\b(?:Form|List)\s*[\(\{]")
NAV_STACK_RE = re.compile(r"\bNavigationStack\s*[\(\{]")
HARDCODED_CORNER_RADIUS_RE = re.compile(
    r"\bRoundedRectangle\s*\(\s*cornerRadius\s*:\s*[0-9]+(?:\.[0-9]+)?\b"
)
RAW_SURFACE_CARD_IN_RE = re.compile(
    r"\.background\s*\(\s*theme\.scheme\.surface(?:Container\w*)?\.color\s*,\s*in:\s*RoundedRectangle\s*\(",
    re.DOTALL,
)
RAW_SURFACE_CARD_FILL_RE = re.compile(
    r"\.background\s*\(\s*RoundedRectangle\s*\([^)]*\)\s*\.fill\s*\(\s*theme\.scheme\.surface(?:Container\w*)?\.color",
    re.DOTALL,
)
CORNER_RADIUS_EXEMPT_FILES = frozenset(
    {
        "Theme.swift",
        "Palettes.swift",
        "ThemedToolChrome.swift",
    }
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


def strip_switch_case_pattern(code: str) -> str:
    """Strip a leading Swift `case <pattern>:` prefix so enum cases like `case .green:` are not flagged."""
    stripped = code.lstrip()
    if stripped.startswith("case ") or stripped.startswith("case\t"):
        colon_idx = stripped.find(":")
        if colon_idx != -1:
            return stripped[colon_idx + 1 :]
        return ""
    return code


def strip_strings_and_comments(line: str) -> str:
    """Remove double-quoted string literals and trailing // comments from a Swift line."""
    without_strings = STRING_LITERAL_RE.sub('""', line)
    return without_strings.split("//", 1)[0]


def is_opted_out(lines: list[str], index: int) -> bool:
    if OPT_OUT_MARKER in lines[index]:
        return True
    if index > 0 and OPT_OUT_MARKER in lines[index - 1]:
        return True
    return False


def main() -> int:
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    swift_files = sorted(glob.glob(os.path.join(repo_root, "Linkpoint", "*.swift")))

    violations: list[str] = []
    view_file_count = 0
    themed_view_count = 0

    for path in swift_files:
        base = os.path.basename(path)

        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        lines = text.splitlines()

        if base != "UiFontScale.swift":
            if VIEW_CONFORMANCE_RE.search(text):
                view_file_count += 1
                if any(marker in text for marker in THEME_ADOPTION_MARKERS):
                    themed_view_count += 1

            for lineno, line in enumerate(lines, start=1):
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

        if base not in RAW_COLOR_EXEMPT_FILES:
            for idx, line in enumerate(lines):
                stripped = line.strip()
                if stripped.startswith("//") or stripped.startswith("*") or is_opted_out(lines, idx):
                    continue
                code = strip_strings_and_comments(line)
                if RAW_COLOR_RE.search(code):
                    violations.append(
                        f"Linkpoint/{base}:{idx + 1}: raw UI Color literal `{stripped}` — use `theme.scheme.*` or `theme.statusColor(...)` semantic tokens"
                    )
                elif SHORTHAND_STATUS_COLOR_RE.search(strip_switch_case_pattern(code)):
                    violations.append(
                        f"Linkpoint/{base}:{idx + 1}: raw shorthand status color `{stripped}` — use `theme.statusColor(...)` or `theme.statusChromeColor(...)` semantic tokens"
                    )

        contains_form_or_list = any(
            not (line.strip().startswith("//") or line.strip().startswith("*"))
            and FORM_OR_LIST_RE.search(line)
            for line in lines
        )
        if contains_form_or_list:
            is_themed = (
                "linkpointFormSurface(" in text
                or "scrollContentBackground(.hidden)" in text
                or OPT_OUT_MARKER in text
            )
            if not is_themed:
                violations.append(
                    f"Linkpoint/{base}: Form/List missing `.linkpointFormSurface()`"
                )

        if base not in CORNER_RADIUS_EXEMPT_FILES:
            for idx, line in enumerate(lines):
                stripped = line.strip()
                if stripped.startswith("//") or stripped.startswith("*") or is_opted_out(lines, idx):
                    continue
                code = strip_strings_and_comments(line)
                if HARDCODED_CORNER_RADIUS_RE.search(code):
                    violations.append(
                        f"Linkpoint/{base}:{idx + 1}: hardcoded corner radius `{stripped}` — use `theme.layout.cornerSmall`, `theme.layout.cornerMedium`, `theme.layout.cornerLarge`, or `.linkpointCardSurface(...)`"
                    )

            for pattern in (RAW_SURFACE_CARD_IN_RE, RAW_SURFACE_CARD_FILL_RE):
                for match in pattern.finditer(text):
                    line_idx = text[: match.start()].count("\n")
                    end_idx = text[: match.end()].count("\n")
                    if any(
                        is_opted_out(lines, check_idx)
                        for check_idx in range(line_idx, min(end_idx + 1, len(lines)))
                    ):
                        continue
                    stripped = lines[line_idx].strip()
                    if stripped.startswith("//") or stripped.startswith("*"):
                        continue
                    violations.append(
                        f"Linkpoint/{base}:{line_idx + 1}: raw rounded card background `{stripped}` — use `.linkpointCardSurface(...)` or `ThemedToolPanel`"
                    )

        if base != "SheetChromeModifier.swift":
            for idx, line in enumerate(lines):
                stripped = line.strip()
                if stripped.startswith("//") or stripped.startswith("*") or is_opted_out(lines, idx):
                    continue
                if NAV_STACK_RE.search(line):
                    violations.append(
                        f"Linkpoint/{base}:{idx + 1}: ad-hoc NavigationStack `{stripped}` — use `linkpointSheetChrome(...)`"
                    )
        else:
            if "@Environment(\\.linkpointTheme)" not in text:
                violations.append(
                    "Linkpoint/SheetChromeModifier.swift: must read `@Environment(\\.linkpointTheme)`"
                )
            if "linkpointScreenSurface()" not in text:
                violations.append(
                    "Linkpoint/SheetChromeModifier.swift: must apply `linkpointScreenSurface()`"
                )
            if "presentationCornerRadius(" not in text:
                violations.append(
                    "Linkpoint/SheetChromeModifier.swift: must apply `.presentationCornerRadius(theme.layout.cornerLarge)` for modal sheets"
                )
            if "presentationBackground(" not in text:
                violations.append(
                    "Linkpoint/SheetChromeModifier.swift: must apply `.presentationBackground(...)` for modal sheets"
                )
            if "linkpointSheetPaneTitle(" not in text:
                violations.append(
                    "Linkpoint/SheetChromeModifier.swift: must apply `.linkpointSheetPaneTitle(...)` for modal sheets"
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

    print(
        "PASS: zero un-exempted fixed-point fonts, raw SwiftUI fonts, system backgrounds, "
        "raw UI colors, unthemed Form/List views, or ad-hoc NavigationStack sheets."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
