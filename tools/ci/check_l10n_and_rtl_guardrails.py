#!/usr/bin/env python3
"""CI guardrails for typed localization, sheet chrome, RTL icons, and xcstrings parity.

Checks enforced across Linkpoint/:
1. No `Text(...rawValue...)` renders in Swift source files.
2. No verbatim `linkpointSheetChrome(title: "...")` or `SheetChromeModifier(title: "...")` calls.
3. No unmirrored directional SF Symbols outside `DirectionalIcon.swift` and the
   explicit physical-movement allowlist (`WorldMovementPad.swift`), and no literal
   `Text(">")` terminal prefixes.
4. Every `L10nKey(rawValue: "...")` in `Linkpoint/LocalizedStrings.swift` exists in
   `Linkpoint/Localizable.xcstrings` with non-empty translations across all 11
   supported locales and matching `{placeholder}` token sets.
"""

from __future__ import annotations

import argparse
import dataclasses
import json
import re
import sys
from pathlib import Path

REQUIRED_LOCALES: tuple[str, ...] = (
    "ar",
    "de",
    "en",
    "es",
    "fr",
    "it",
    "ja",
    "ko",
    "pt-BR",
    "ru",
    "zh-Hans",
)

FORBIDDEN_DIRECTIONAL_SYMBOLS: tuple[str, ...] = (
    "chevron.left",
    "chevron.right",
    "rectangle.portrait.and.arrow.right",
    "arrow.up.right.square",
    "phone.arrow.down.left.fill",
)

# Files allowed to reference raw directional SF symbols:
# - DirectionalIcon.swift defines the shared RTL-aware helper itself.
# - WorldMovementPad.swift maps physical 3D left/right turn and strafe controls
#   that must not mirror in RTL layouts.
DIRECTIONAL_SYMBOL_ALLOWLIST: frozenset[str] = frozenset(
    {
        "DirectionalIcon.swift",
        "WorldMovementPad.swift",
    }
)

RAW_VALUE_TEXT_RE = re.compile(r"\bText\s*\([^)\n]*\.rawValue\b")
SHEET_CHROME_VERBATIM_RE = re.compile(
    r'\b(?:linkpointSheetChrome|SheetChromeModifier)\s*\(\s*title\s*:\s*"'
)
LITERAL_PROMPT_RE = re.compile(r'\bText\s*\(\s*">"\s*\)')
DIRECTIONAL_SYMBOL_RE = re.compile(
    r'"(' + "|".join(re.escape(sym) for sym in FORBIDDEN_DIRECTIONAL_SYMBOLS) + r')"'
)
L10N_KEY_RE = re.compile(r'L10nKey\s*\(\s*rawValue\s*:\s*"([^"]+)"\s*\)')
PLACEHOLDER_RE = re.compile(r"\{([A-Za-z0-9_]+)\}")


@dataclasses.dataclass(frozen=True)
class Violation:
    rule: str
    path: str
    line: int
    message: str

    def format(self) -> str:
        loc = f"{self.path}:{self.line}" if self.line > 0 else self.path
        return f"[{self.rule}] {loc}: {self.message}"


def strip_swift_comments(source: str) -> str:
    """Remove // and /* ... */ comments while preserving string literals and newlines."""
    out: list[str] = []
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
                out.append('"""')
                in_multiline_string = False
                i += 3
            elif ch == "\\" and i + 1 < n:
                out.append(source[i : i + 2])
                i += 2
            else:
                out.append(ch)
                i += 1
            continue

        if in_string:
            if ch == "\\" and i + 1 < n:
                out.append(source[i : i + 2])
                i += 2
            elif ch == '"':
                out.append(ch)
                in_string = False
                i += 1
            else:
                out.append(ch)
                i += 1
            continue

        if source[i : i + 3] == '"""':
            out.append('"""')
            in_multiline_string = True
            i += 3
        elif ch == '"':
            out.append(ch)
            in_string = True
            i += 1
        elif ch == "/" and nxt == "/":
            out.append("  ")
            i += 2
            while i < n and source[i] != "\n":
                out.append(" ")
                i += 1
        elif ch == "/" and nxt == "*":
            block_depth = 1
            out.append("  ")
            i += 2
        else:
            out.append(ch)
            i += 1

    return "".join(out)


def check_swift_file(path: Path, rel_path: str) -> list[Violation]:
    violations: list[Violation] = []
    text = path.read_text(encoding="utf-8")
    cleaned = strip_swift_comments(text)
    filename = path.name

    for lineno, line in enumerate(cleaned.splitlines(), start=1):
        if RAW_VALUE_TEXT_RE.search(line):
            violations.append(
                Violation(
                    rule="raw-value-text",
                    path=rel_path,
                    line=lineno,
                    message="Found `Text(...rawValue...)`; bind a typed `L10nKey` property instead.",
                )
            )

        if SHEET_CHROME_VERBATIM_RE.search(line):
            violations.append(
                Violation(
                    rule="sheet-chrome-verbatim",
                    path=rel_path,
                    line=lineno,
                    message="Found verbatim string passed to `title:`; pass an `L10nKey` or explicit `verbatimTitle:`.",
                )
            )

        if LITERAL_PROMPT_RE.search(line):
            violations.append(
                Violation(
                    rule="rtl-literal-prompt",
                    path=rel_path,
                    line=lineno,
                    message='Found literal `Text(">")`; use `DirectionalIcon(.disclosure)` so RTL layouts mirror.',
                )
            )

        if filename not in DIRECTIONAL_SYMBOL_ALLOWLIST:
            for match in DIRECTIONAL_SYMBOL_RE.finditer(line):
                symbol = match.group(1)
                violations.append(
                    Violation(
                        rule="rtl-directional-symbol",
                        path=rel_path,
                        line=lineno,
                        message=(
                            f'Found unmirrored directional SF Symbol "{symbol}"; '
                            "use `DirectionalIcon` or a semantic `chevron.forward`/`chevron.backward` symbol."
                        ),
                    )
                )

    return violations


def check_xcstrings_parity(
    localized_strings_path: Path,
    xcstrings_path: Path,
    repo_root: Path,
) -> list[Violation]:
    violations: list[Violation] = []

    if not localized_strings_path.is_file():
        return [
            Violation(
                rule="xcstrings-parity",
                path=str(localized_strings_path.relative_to(repo_root)),
                line=0,
                message="LocalizedStrings.swift not found.",
            )
        ]

    if not xcstrings_path.is_file():
        return [
            Violation(
                rule="xcstrings-parity",
                path=str(xcstrings_path.relative_to(repo_root)),
                line=0,
                message="Localizable.xcstrings not found.",
            )
        ]

    swift_cleaned = strip_swift_comments(localized_strings_path.read_text(encoding="utf-8"))
    keys_with_lines: list[tuple[str, int]] = []
    for lineno, line in enumerate(swift_cleaned.splitlines(), start=1):
        for match in L10N_KEY_RE.finditer(line):
            keys_with_lines.append((match.group(1), lineno))

    catalog = json.loads(xcstrings_path.read_text(encoding="utf-8"))
    strings_table = catalog.get("strings", {})
    rel_swift = str(localized_strings_path.relative_to(repo_root))
    rel_xcstrings = str(xcstrings_path.relative_to(repo_root))

    checked: set[str] = set()
    for key, lineno in keys_with_lines:
        if key in checked:
            continue
        checked.add(key)

        entry = strings_table.get(key)
        if not isinstance(entry, dict):
            violations.append(
                Violation(
                    rule="xcstrings-parity",
                    path=rel_swift,
                    line=lineno,
                    message=f'L10nKey "{key}" is missing from {rel_xcstrings}.',
                )
            )
            continue

        localizations = entry.get("localizations")
        if not isinstance(localizations, dict):
            violations.append(
                Violation(
                    rule="xcstrings-parity",
                    path=rel_xcstrings,
                    line=0,
                    message=f'Key "{key}" has no `localizations` map.',
                )
            )
            continue

        en_placeholders: set[str] | None = None
        locale_values: dict[str, list[str]] = {}
        for locale in REQUIRED_LOCALES:
            loc_entry = localizations.get(locale)
            if not isinstance(loc_entry, dict):
                violations.append(
                    Violation(
                        rule="xcstrings-parity",
                        path=rel_xcstrings,
                        line=0,
                        message=f'Key "{key}" is missing or empty for locale "{locale}".',
                    )
                )
                continue

            unit = loc_entry.get("stringUnit")
            if isinstance(unit, dict):
                value = unit.get("value")
                if not isinstance(value, str) or not value.strip():
                    violations.append(
                        Violation(
                            rule="xcstrings-parity",
                            path=rel_xcstrings,
                            line=0,
                            message=f'Key "{key}" is missing or empty for locale "{locale}".',
                        )
                    )
                    continue
                values = [value]
            else:
                variations = loc_entry.get("variations")
                plural = variations.get("plural") if isinstance(variations, dict) else None
                if not isinstance(plural, dict) or not plural:
                    violations.append(
                        Violation(
                            rule="xcstrings-parity",
                            path=rel_xcstrings,
                            line=0,
                            message=f'Key "{key}" is missing or empty for locale "{locale}".',
                        )
                    )
                    continue
                values = []
                plural_valid = True
                for category, variant in sorted(plural.items()):
                    v_unit = variant.get("stringUnit") if isinstance(variant, dict) else None
                    v_val = v_unit.get("value") if isinstance(v_unit, dict) else None
                    if not isinstance(v_val, str) or not v_val.strip():
                        violations.append(
                            Violation(
                                rule="xcstrings-parity",
                                path=rel_xcstrings,
                                line=0,
                                message=(
                                    f'Key "{key}" plural variant "{category}" '
                                    f'is missing or empty for locale "{locale}".'
                                ),
                            )
                        )
                        plural_valid = False
                    else:
                        values.append(v_val)
                if not plural_valid or not values:
                    continue

            locale_values[locale] = values
            if locale == "en":
                en_placeholders = set()
                for val in values:
                    en_placeholders.update(PLACEHOLDER_RE.findall(val))

        if en_placeholders is not None:
            for locale, values in locale_values.items():
                if locale == "en":
                    continue
                for val in values:
                    loc_placeholders = set(PLACEHOLDER_RE.findall(val))
                    if loc_placeholders != en_placeholders:
                        violations.append(
                            Violation(
                                rule="xcstrings-parity",
                                path=rel_xcstrings,
                                line=0,
                                message=(
                                    f'Key "{key}" placeholder mismatch in locale "{locale}": '
                                    f"expected {sorted(en_placeholders)}, found {sorted(loc_placeholders)}."
                                ),
                            )
                        )
                        break

    return violations


def check_repo(repo_root: Path) -> list[Violation]:
    linkpoint_dir = repo_root / "Linkpoint"
    violations: list[Violation] = []

    if not linkpoint_dir.is_dir():
        return [
            Violation(
                rule="repo-layout",
                path="Linkpoint",
                line=0,
                message="Linkpoint directory not found.",
            )
        ]

    for swift_path in sorted(linkpoint_dir.glob("*.swift")):
        rel_path = str(swift_path.relative_to(repo_root))
        violations.extend(check_swift_file(swift_path, rel_path))

    violations.extend(
        check_xcstrings_parity(
            linkpoint_dir / "LocalizedStrings.swift",
            linkpoint_dir / "Localizable.xcstrings",
            repo_root,
        )
    )
    return violations


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Verify typed L10n, RTL directional icons, SheetChrome, and xcstrings parity."
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path(__file__).resolve().parents[2],
        help="Path to the repository root (defaults to the repo containing this script).",
    )
    args = parser.parse_args(argv)

    violations = check_repo(args.repo_root.resolve())
    if violations:
        for violation in violations:
            print(violation.format(), file=sys.stderr)
        print(
            f"FAILED: {len(violations)} localization/RTL guardrail violation(s) found.",
            file=sys.stderr,
        )
        return 1

    print("OK: All localization, SheetChrome, RTL icon, and 11-locale xcstrings guardrails passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
