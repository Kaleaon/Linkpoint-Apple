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
import json
import os
import re
import sys

GUARDRAIL_CONTRACT_REL = os.path.join("tools", "ci", "contracts", "guardrail-contracts.v1.json")

_DEFAULT_OPT_OUT_MARKER = "linkpoint-theme-opt-out:"
_DEFAULT_BANNED_SEMANTIC_FONTS = (
    "largeTitle",
    "title2",
    "title3",
    "title",
    "headline",
    "body",
    "callout",
    "subheadline",
    "footnote",
    "caption2",
    "caption",
)
_DEFAULT_BANNED_SYSTEM_BGS = (
    "systemBackground",
    "secondarySystemBackground",
    "tertiarySystemBackground",
)
_DEFAULT_BANNED_COLOR_LITERALS = ("red", "green", "orange", "black", "white")
_DEFAULT_BANNED_SHORTHAND_STATUS_COLORS = ("red", "green", "orange")
_DEFAULT_RAW_COLOR_EXEMPT_FILES = frozenset(
    {
        "Theme.swift",
        "Palettes.swift",
        "AppearanceViews.swift",
        "CustomThemeStudioView.swift",
    }
)
_DEFAULT_FIXED_FONT_EXEMPT_FILES = frozenset({"UiFontScale.swift"})
_DEFAULT_THEME_ADOPTION_MARKERS = (
    "linkpointTheme",
    "linkpointScreenSurface",
    "linkpointFormSurface",
    "linkpointCardSurface",
    "ThemedToolPanel",
    "ThemedHudChip",
)
_DEFAULT_THEMED_FORM_LIST_MARKERS = (
    "linkpointFormSurface(",
    "scrollContentBackground(.hidden)",
)
_DEFAULT_SHEET_CHROME_FILE = "SheetChromeModifier.swift"
_DEFAULT_SHEET_CHROME_MARKERS = (
    "@Environment(\\.linkpointTheme)",
    "linkpointScreenSurface()",
    "presentationCornerRadius(",
    "presentationBackground(",
    "linkpointSheetPaneTitle(",
)


def _load_apple_guardrail_config(repo_root: str) -> dict:
    contract_path = os.path.join(repo_root, GUARDRAIL_CONTRACT_REL)
    if not os.path.isfile(contract_path):
        return {}
    with open(contract_path, encoding="utf-8") as fh:
        data = json.load(fh)
    return data if isinstance(data, dict) else {}


def _build_rules(repo_root: str) -> dict:
    contract = _load_apple_guardrail_config(repo_root)
    raw_apple = contract.get("rawColors", {}).get("apple", {}) if isinstance(contract, dict) else {}
    font_apple = contract.get("fixedFontSizes", {}).get("apple", {}) if isinstance(contract, dict) else {}
    ctrl_apple = contract.get("accessibleControlWrappers", {}).get("apple", {}) if isinstance(contract, dict) else {}
    ex_apple = contract.get("exemptionCommentPrefixes", {}).get("apple", {}) if isinstance(contract, dict) else {}

    opt_out = ex_apple.get("prefix") or _DEFAULT_OPT_OUT_MARKER
    semantic_fonts = tuple(font_apple.get("bannedSemanticFonts") or _DEFAULT_BANNED_SEMANTIC_FONTS)
    system_bgs = tuple(raw_apple.get("bannedSystemBackgrounds") or _DEFAULT_BANNED_SYSTEM_BGS)
    color_literals = tuple(raw_apple.get("bannedColorLiterals") or _DEFAULT_BANNED_COLOR_LITERALS)
    shorthand_colors = tuple(raw_apple.get("bannedShorthandStatusColors") or _DEFAULT_BANNED_SHORTHAND_STATUS_COLORS)

    return {
        "opt_out_marker": opt_out,
        "fixed_font_re": re.compile(r"\.font\(\s*\.system\s*\(\s*size:"),
        "raw_semantic_font_re": re.compile(
            r"\.font\(\s*(?:\.(?:"
            + "|".join(re.escape(f) for f in semantic_fonts)
            + r")\b|\.system\s*\(\s*\.)"
        ),
        "system_bg_re": re.compile(
            r"Color\s*\(\s*\.(?:"
            + "|".join(re.escape(b) for b in system_bgs)
            + r")\s*\)|UIColor\.(?:"
            + "|".join(re.escape(b) for b in system_bgs)
            + r")\b"
        ),
        "raw_color_re": re.compile(
            r"\bColor\.(?:" + "|".join(re.escape(c) for c in color_literals) + r")\b"
        ),
        "shorthand_status_color_re": re.compile(
            r"(?<![A-Za-z0-9_\)\]\?!\"'])\.(?:"
            + "|".join(re.escape(c) for c in shorthand_colors)
            + r")\b"
        ),
        "raw_color_exempt_files": frozenset(raw_apple.get("exemptFiles") or _DEFAULT_RAW_COLOR_EXEMPT_FILES),
        "fixed_font_exempt_files": frozenset(font_apple.get("exemptFiles") or _DEFAULT_FIXED_FONT_EXEMPT_FILES),
        "theme_adoption_markers": tuple(raw_apple.get("themeAdoptionMarkers") or _DEFAULT_THEME_ADOPTION_MARKERS),
        "themed_form_list_markers": tuple(
            ctrl_apple.get("themedFormListMarkers") or _DEFAULT_THEMED_FORM_LIST_MARKERS
        ),
        "sheet_chrome_file": ctrl_apple.get("sheetChromeDefinitionFile") or _DEFAULT_SHEET_CHROME_FILE,
        "sheet_chrome_markers": tuple(
            ctrl_apple.get("sheetChromeRequiredMarkers") or _DEFAULT_SHEET_CHROME_MARKERS
        ),
    }


STRING_LITERAL_RE = re.compile(r'"(?:\\.|[^"\\])*"')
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


def is_opted_out(lines: list[str], index: int, opt_out_marker: str = _DEFAULT_OPT_OUT_MARKER) -> bool:
    if opt_out_marker in lines[index]:
        return True
    if index > 0 and opt_out_marker in lines[index - 1]:
        return True
    return False


def main(argv: list[str] | None = None) -> int:
    cli_args = sys.argv[1:] if argv is None else argv
    if cli_args:
        repo_root = os.path.abspath(cli_args[0])
    else:
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    rules = _build_rules(repo_root)
    opt_out_marker = rules["opt_out_marker"]
    swift_files = sorted(glob.glob(os.path.join(repo_root, "Linkpoint", "*.swift")))

    violations: list[str] = []
    view_file_count = 0
    themed_view_count = 0

    for path in swift_files:
        base = os.path.basename(path)

        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        lines = text.splitlines()

        if base not in rules["fixed_font_exempt_files"]:
            if VIEW_CONFORMANCE_RE.search(text):
                view_file_count += 1
                if any(marker in text for marker in rules["theme_adoption_markers"]):
                    themed_view_count += 1

            for lineno, line in enumerate(lines, start=1):
                stripped = line.strip()
                if stripped.startswith("//") or opt_out_marker in line:
                    continue
                if rules["fixed_font_re"].search(line):
                    violations.append(
                        f"Linkpoint/{base}:{lineno}: fixed-point font `{stripped}` — use `.linkpointFont(_:)` or `.linkpointMonospacedFont(_:)`"
                    )
                elif rules["raw_semantic_font_re"].search(line):
                    violations.append(
                        f"Linkpoint/{base}:{lineno}: raw SwiftUI font `{stripped}` — use `.linkpointFont(_:)` or `.linkpointMonospacedFont(_:)`"
                    )
                if rules["system_bg_re"].search(line):
                    violations.append(
                        f"Linkpoint/{base}:{lineno}: un-themed system background `{stripped}` — use `linkpointScreenSurface()`, `linkpointFormSurface()`, `linkpointCardSurface()`, or `theme.scheme.*`"
                    )

        if base not in rules["raw_color_exempt_files"]:
            for idx, line in enumerate(lines):
                stripped = line.strip()
                if stripped.startswith("//") or stripped.startswith("*") or is_opted_out(lines, idx, opt_out_marker):
                    continue
                code = strip_strings_and_comments(line)
                if rules["raw_color_re"].search(code):
                    violations.append(
                        f"Linkpoint/{base}:{idx + 1}: raw UI Color literal `{stripped}` — use `theme.scheme.*` or `theme.statusColor(...)` semantic tokens"
                    )
                elif rules["shorthand_status_color_re"].search(strip_switch_case_pattern(code)):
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
                any(marker in text for marker in rules["themed_form_list_markers"])
                or opt_out_marker in text
            )
            if not is_themed:
                violations.append(
                    f"Linkpoint/{base}: Form/List missing `.linkpointFormSurface()`"
                )

        if base not in CORNER_RADIUS_EXEMPT_FILES:
            for idx, line in enumerate(lines):
                stripped = line.strip()
                if stripped.startswith("//") or stripped.startswith("*") or is_opted_out(lines, idx, opt_out_marker):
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
                        is_opted_out(lines, check_idx, opt_out_marker)
                        for check_idx in range(line_idx, min(end_idx + 1, len(lines)))
                    ):
                        continue
                    stripped = lines[line_idx].strip()
                    if stripped.startswith("//") or stripped.startswith("*"):
                        continue
                    violations.append(
                        f"Linkpoint/{base}:{line_idx + 1}: raw rounded card background `{stripped}` — use `.linkpointCardSurface(...)` or `ThemedToolPanel`"
                    )

        if base != rules["sheet_chrome_file"]:
            for idx, line in enumerate(lines):
                stripped = line.strip()
                if stripped.startswith("//") or stripped.startswith("*") or is_opted_out(lines, idx, opt_out_marker):
                    continue
                if NAV_STACK_RE.search(line):
                    violations.append(
                        f"Linkpoint/{base}:{idx + 1}: ad-hoc NavigationStack `{stripped}` — use `linkpointSheetChrome(...)`"
                    )
        else:
            required_sheet_markers = list(rules["sheet_chrome_markers"])
            for extra_marker in (
                "presentationCornerRadius(",
                "presentationBackground(",
                "linkpointSheetPaneTitle(",
            ):
                if extra_marker not in required_sheet_markers:
                    required_sheet_markers.append(extra_marker)
            for marker in required_sheet_markers:
                if marker not in text:
                    violations.append(
                        f"Linkpoint/{rules['sheet_chrome_file']}: must include `{marker}`"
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
