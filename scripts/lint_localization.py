#!/usr/bin/env python3
"""Lint Linkpoint iOS localization catalogue and SwiftUI view usage.

Enforces:
1. No bare `String(localized:)` calls in SwiftUI views (`Linkpoint/*.swift`).
   Locale-aware resolution must go through `LocalizedStrings.resolve(_:locale:)`
   / `L10nKey.localized(in:)` (which passes an explicit `Locale` via
   `LocalizedStringResource`).
2. Every typed `L10nKey(rawValue:)` in `Linkpoint/LocalizedStrings.swift`
   exists in `Linkpoint/Localizable.xcstrings` without duplicates.
3. Every `L10n.<Path>` / `LocalizedStrings.<Path>` key reference in
   `Linkpoint/*.swift` resolves to a defined constant in `LocalizedStrings.swift`.
4. Every key (100% of entries, dotted and non-dotted) in
   `Linkpoint/Localizable.xcstrings` has non-empty `en`, `fr`, and `ja`
   translations with matching `{placeholder}` variables.
5. No catalog translation contains disallowed non-Apple platform terminology
   (`Android`, `Android Keystore`, `OpenGL ES`, `GLES`) outside the explicit
   3-key explanatory allowlist.
6. No SwiftUI view file outside `scripts/localization-view-allowlist.json`
   contains hardcoded English UI literals, and the allowlist contains no
   stale entries.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

REQUIRED_LOCALES = ("en", "fr", "ja")
PLACEHOLDER_RE = re.compile(r"\{([a-zA-Z_][a-zA-Z0-9_]*)\}")
BARE_STRING_LOCALIZED_RE = re.compile(r"\bString\s*\(\s*localized\s*:")
STRING_LITERAL_LOCALIZED_RE = re.compile(r'\bString\s*\(\s*localized\s*:\s*"')
L10N_KEY_DEF_RE = re.compile(r'L10nKey\s*\(\s*rawValue\s*:\s*"([^"]+)"\s*\)')
RAW_LSK_RE = re.compile(r'\bLocalizedStringKey\s*\(\s*"([^"]+)"\s*\)')
L10N_REF_RE = re.compile(
    r"\b(?:L10n|LocalizedStrings)\.([A-Z][A-Za-z0-9_]*(?:\.(?:`[A-Za-z_][A-Za-z0-9_]*`|[A-Za-z_][A-Za-z0-9_]*))+)"
)
HELPER_MEMBERS = {"key", "rawValue", "localized", "formatted"}

DISALLOWED_PLATFORM_TERM_RE = re.compile(
    r"\b(?:Android\s+Keystore|Android|OpenGL\s+ES|GLES)\b",
    re.IGNORECASE,
)
PLATFORM_TERMINOLOGY_ALLOWLIST = frozenset(
    {
        "shell.ao.this_is_the_d261_client",
        "shell.graphics.switch_between_full_metal_filament",
        "shell.local_region.hosting_runs_only_while_the",
    }
)

UI_LITERAL_RE = re.compile(
    r"""(?:\b(?:Text|Button|Label|Section|TextField|SecureField|Picker|Toggle|LabeledContent|GroupBox|NavigationLink|Stepper|Menu|DisclosureGroup|CommandMenu|AccessibleSwitchRow|AccessibleInlineToggle|AccessibleLabeledSlider|UnavailableCapabilityRow)\s*\(\s*|\.(?:navigationTitle|accessibilityLabel|accessibilityHint|alert|confirmationDialog|help)\s*\(\s*)(?:(?:title|label|prompt)\s*:\s*)?"((?:[^"\\]|\\.)+)" """.strip(),
    re.MULTILINE | re.DOTALL,
)
SWIFT_INTERP_RE = re.compile(r"\\\([^)]*\)")
ENGLISH_WORD_RE = re.compile(r"[A-Za-z]{2,}")


def strip_comments_preserving_lines(source: str) -> str:
    """Replace Swift line and block comments with spaces while keeping newlines."""
    out: list[str] = []
    i = 0
    n = len(source)
    while i < n:
        if source[i : i + 2] == "//":
            while i < n and source[i] != "\n":
                out.append(" ")
                i += 1
        elif source[i : i + 2] == "/*":
            depth = 1
            out.append("  ")
            i += 2
            while i < n and depth > 0:
                if source[i : i + 2] == "/*":
                    depth += 1
                    out.append("  ")
                    i += 2
                elif source[i : i + 2] == "*/":
                    depth -= 1
                    out.append("  ")
                    i += 2
                else:
                    out.append("\n" if source[i] == "\n" else " ")
                    i += 1
        elif source[i] == '"':
            if source[i : i + 3] == '"""':
                out.append('"""')
                i += 3
                while i < n and source[i : i + 3] != '"""':
                    out.append(source[i])
                    i += 1
                if i < n:
                    out.append('"""')
                    i += 3
            else:
                out.append('"')
                i += 1
                while i < n and source[i] != '"':
                    if source[i] == "\\" and i + 1 < n:
                        out.append(source[i : i + 2])
                        i += 2
                    else:
                        out.append(source[i])
                        i += 1
                if i < n:
                    out.append('"')
                    i += 1
        else:
            out.append(source[i])
            i += 1
    return "".join(out)


def strip_string_literals_preserving_lines(source: str) -> str:
    """Replace string literal contents with spaces so refs inside strings are ignored."""
    out: list[str] = []
    i = 0
    n = len(source)
    while i < n:
        if source[i] == '"':
            if source[i : i + 3] == '"""':
                out.append("   ")
                i += 3
                while i < n and source[i : i + 3] != '"""':
                    out.append("\n" if source[i] == "\n" else " ")
                    i += 1
                if i < n:
                    out.append("   ")
                    i += 3
            else:
                out.append(" ")
                i += 1
                while i < n and source[i] != '"':
                    if source[i] == "\\" and i + 1 < n:
                        out.append("  ")
                        i += 2
                    else:
                        out.append("\n" if source[i] == "\n" else " ")
                        i += 1
                if i < n:
                    out.append(" ")
                    i += 1
        else:
            out.append(source[i])
            i += 1
    return "".join(out)


def parse_defined_l10n_paths(localized_strings_source: str) -> tuple[set[str], list[str]]:
    """Return (defined_paths, raw_keys) parsed from LocalizedStrings.swift."""
    defined_paths: set[str] = set()
    raw_keys: list[str] = []
    enum_stack: list[tuple[str, int]] = []
    brace_depth = 0

    cleaned = strip_comments_preserving_lines(localized_strings_source)
    enum_decl_re = re.compile(r"\b(?:public\s+)?enum\s+([A-Za-z_][A-Za-z0-9_]*)\b")
    ext_decl_re = re.compile(r"\b(?:public\s+)?extension\s+(?:LocalizedStrings|L10n)\.([A-Za-z_][A-Za-z0-9_.]*)\b")
    let_decl_re = re.compile(
        r'\b(?:public\s+)?static\s+let\s+(`?[A-Za-z_][A-Za-z0-9_]*`?)\s*=\s*L10nKey\s*\(\s*rawValue\s*:\s*"([^"]+)"\s*\)'
    )

    for line in cleaned.splitlines():
        enum_match = enum_decl_re.search(line)
        ext_match = ext_decl_re.search(line)
        let_match = let_decl_re.search(line)

        if let_match:
            prop_name, raw_key = let_match.group(1).strip("`"), let_match.group(2)
            raw_keys.append(raw_key)
            # Drop the outer `LocalizedStrings` enum from the path prefix.
            ns_parts = [name for name, _ in enum_stack if name != "LocalizedStrings"]
            if ns_parts:
                defined_paths.add(".".join(ns_parts + [prop_name]))

        opens = line.count("{")
        closes = line.count("}")
        if enum_match and opens > 0:
            enum_stack.append((enum_match.group(1), brace_depth + 1))
        elif ext_match and opens > 0:
            for part in ext_match.group(1).split("."):
                enum_stack.append((part, brace_depth + 1))
        brace_depth += opens - closes
        while enum_stack and brace_depth < enum_stack[-1][1]:
            enum_stack.pop()

    return defined_paths, raw_keys


def line_number_at(text: str, offset: int) -> int:
    return text.count("\n", 0, offset) + 1


def find_hardcoded_ui_literals(source: str) -> list[tuple[int, str]]:
    """Return (line_no, literal) pairs for hardcoded English SwiftUI UI strings."""
    no_comments = strip_comments_preserving_lines(source)
    hits: list[tuple[int, str]] = []
    for match in UI_LITERAL_RE.finditer(no_comments):
        val = match.group(1)
        static_part = SWIFT_INTERP_RE.sub(" ", val)
        if not ENGLISH_WORD_RE.search(static_part):
            continue
        if " " not in val and ("." in val or "_" in val) and val == val.lower():
            continue
        line_no = line_number_at(source, match.start())
        hits.append((line_no, val))
    return hits


def lint(repo_root: Path) -> list[str]:
    errors: list[str] = []
    linkpoint_dir = repo_root / "Linkpoint"
    xcstrings_path = linkpoint_dir / "Localizable.xcstrings"
    localized_strings_path = linkpoint_dir / "LocalizedStrings.swift"

    if not xcstrings_path.is_file():
        return [f"Missing string catalogue: {xcstrings_path}"]
    if not localized_strings_path.is_file():
        return [f"Missing typed localization table: {localized_strings_path}"]

    try:
        catalog = json.loads(xcstrings_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        return [f"Invalid JSON in {xcstrings_path}: {exc}"]

    strings_table = catalog.get("strings")
    if not isinstance(strings_table, dict):
        return [f"Missing 'strings' object in {xcstrings_path}"]

    # 1. Parse LocalizedStrings.swift definitions and validate against catalogue.
    localized_source = localized_strings_path.read_text(encoding="utf-8")
    defined_paths, raw_keys = parse_defined_l10n_paths(localized_source)

    if not defined_paths:
        errors.append(f"No L10nKey constants found in {localized_strings_path}")

    seen_keys: set[str] = set()
    for raw_key in raw_keys:
        if raw_key in seen_keys:
            errors.append(f"Duplicate L10nKey rawValue '{raw_key}' in LocalizedStrings.swift")
        seen_keys.add(raw_key)
        if raw_key not in strings_table:
            errors.append(
                f"Typed key '{raw_key}' in LocalizedStrings.swift is missing from Localizable.xcstrings"
            )

    # Ensure every L10nKey(rawValue:) occurrence was accounted for.
    for match in L10N_KEY_DEF_RE.finditer(strip_comments_preserving_lines(localized_source)):
        raw_key = match.group(1)
        if raw_key not in strings_table:
            line_no = line_number_at(localized_source, match.start())
            errors.append(
                f"LocalizedStrings.swift:{line_no}: key '{raw_key}' not found in Localizable.xcstrings"
            )

    # 2. Check translation parity across en, fr, ja for 100% of catalog keys
    #    and enforce platform terminology hygiene.
    keys_to_check = sorted(strings_table.keys())
    for key in keys_to_check:
        entry = strings_table.get(key)
        if not isinstance(entry, dict):
            errors.append(f"Localizable.xcstrings: key '{key}' is missing or malformed")
            continue
        localizations = entry.get("localizations", {})
        if not isinstance(localizations, dict):
            errors.append(f"Localizable.xcstrings: key '{key}' has no localizations")
            continue
        placeholders_by_locale: dict[str, set[str]] = {}
        for loc in REQUIRED_LOCALES:
            loc_entry = localizations.get(loc)
            values: list[str] = []
            if isinstance(loc_entry, dict):
                unit_val = loc_entry.get("stringUnit", {}).get("value")
                if isinstance(unit_val, str):
                    values.append(unit_val)
                else:
                    plural_map = loc_entry.get("variations", {}).get("plural")
                    if isinstance(plural_map, dict):
                        if "other" not in plural_map:
                            errors.append(
                                f"Localizable.xcstrings: plural key '{key}' ({loc}) is missing 'other' variant"
                            )
                        if loc in ("en", "fr") and "one" not in plural_map:
                            errors.append(
                                f"Localizable.xcstrings: plural key '{key}' ({loc}) is missing 'one' variant"
                            )
                        for variant_obj in plural_map.values():
                            if isinstance(variant_obj, dict):
                                v = variant_obj.get("stringUnit", {}).get("value")
                                if isinstance(v, str):
                                    values.append(v)
            if not values or any(not v.strip() for v in values):
                errors.append(
                    f"Localizable.xcstrings: key '{key}' is missing non-empty '{loc}' translation"
                )
                continue
            loc_placeholders: set[str] = set()
            for value in values:
                loc_placeholders.update(PLACEHOLDER_RE.findall(value))
                if "%@" in value:
                    errors.append(
                        f"Localizable.xcstrings: key '{key}' ({loc}) uses '%@' instead of '{{var}}' placeholder"
                    )
                if key not in PLATFORM_TERMINOLOGY_ALLOWLIST:
                    term_match = DISALLOWED_PLATFORM_TERM_RE.search(value)
                    if term_match:
                        errors.append(
                            f"Localizable.xcstrings: key '{key}' ({loc}) contains disallowed "
                            f"platform terminology '{term_match.group(0)}'"
                        )
            placeholders_by_locale[loc] = loc_placeholders
        if len(placeholders_by_locale) == len(REQUIRED_LOCALES):
            en_ph = placeholders_by_locale["en"]
            for loc in ("fr", "ja"):
                if placeholders_by_locale[loc] != en_ph:
                    errors.append(
                        f"Localizable.xcstrings: key '{key}' placeholder mismatch for '{loc}': "
                        f"expected {sorted(en_ph)}, got {sorted(placeholders_by_locale[loc])}"
                    )

    # 3. Scan all Swift files in Linkpoint/ for bare String(localized:) and unknown L10n references.
    swift_files = sorted(linkpoint_dir.glob("*.swift"))
    for swift_path in swift_files:
        source = swift_path.read_text(encoding="utf-8")
        no_comments = strip_comments_preserving_lines(source)
        code_only = strip_string_literals_preserving_lines(no_comments)

        if swift_path.name in ("LocalizedStrings.swift", "AppLocalization.swift"):
            for match in STRING_LITERAL_LOCALIZED_RE.finditer(no_comments):
                line_no = line_number_at(source, match.start())
                errors.append(
                    f"{swift_path.relative_to(repo_root)}:{line_no}: "
                    "bare String(localized: \"...\") is forbidden; use LocalizedStringResource(locale:)"
                )
        else:
            for match in BARE_STRING_LOCALIZED_RE.finditer(code_only):
                line_no = line_number_at(source, match.start())
                errors.append(
                    f"{swift_path.relative_to(repo_root)}:{line_no}: "
                    "bare String(localized:) ignores .environment(\\.locale); "
                    "use L10n.<Key>.key or L10n.<Key>.localized(in: locale)"
                )

        # Check explicit LocalizedStringKey("...") literals exist in the catalogue.
        for match in RAW_LSK_RE.finditer(no_comments):
            raw_key = match.group(1)
            if raw_key not in strings_table:
                line_no = line_number_at(source, match.start())
                errors.append(
                    f"{swift_path.relative_to(repo_root)}:{line_no}: "
                    f"LocalizedStringKey(\"{raw_key}\") is missing from Localizable.xcstrings"
                )

        # Check every L10n.<Path> / LocalizedStrings.<Path> reference is defined.
        for match in L10N_REF_RE.finditer(code_only):
            parts = [p.strip("`") for p in match.group(1).split(".")]
            if len(parts) > 2 and parts[-1] in HELPER_MEMBERS:
                parts.pop()
            if len(parts) < 2:
                continue
            ref_path = ".".join(parts)
            if ref_path not in defined_paths:
                line_no = line_number_at(source, match.start())
                errors.append(
                    f"{swift_path.relative_to(repo_root)}:{line_no}: "
                    f"unknown localization constant 'L10n.{ref_path}'"
                )

    # 4. Ratchet check: reject hardcoded English UI literals in migrated or new SwiftUI views.
    allowlist_path = repo_root / "scripts" / "localization-view-allowlist.json"
    if not allowlist_path.is_file():
        errors.append(f"Missing SwiftUI view allowlist: {allowlist_path}")
    else:
        try:
            allowlist_doc = json.loads(allowlist_path.read_text(encoding="utf-8"))
            allowlisted_list = allowlist_doc.get("allowlistedViews")
            if not isinstance(allowlisted_list, list) or not all(
                isinstance(item, str) for item in allowlisted_list
            ):
                errors.append(
                    f"Invalid 'allowlistedViews' array in {allowlist_path.relative_to(repo_root)}"
                )
                allowlisted_views: set[str] = set()
            else:
                allowlisted_views = set(allowlisted_list)
        except json.JSONDecodeError as exc:
            errors.append(f"Invalid JSON in {allowlist_path.relative_to(repo_root)}: {exc}")
            allowlisted_views = set()

        swift_files_by_name = {p.name: p for p in swift_files}
        for fname in sorted(allowlisted_views):
            if fname not in swift_files_by_name:
                errors.append(
                    f"{allowlist_path.relative_to(repo_root)}: stale entry '{fname}' "
                    "(file does not exist in Linkpoint/)"
                )

        for swift_path in swift_files:
            source = swift_path.read_text(encoding="utf-8")
            if ": View" not in source and "import SwiftUI" not in source:
                continue
            hits = find_hardcoded_ui_literals(source)
            if swift_path.name in allowlisted_views:
                if not hits:
                    errors.append(
                        f"{allowlist_path.relative_to(repo_root)}: stale entry '{swift_path.name}' "
                        "(view has 0 hardcoded English UI literals — remove it from the allowlist)"
                    )
            else:
                for line_no, literal in hits:
                    errors.append(
                        f"{swift_path.relative_to(repo_root)}:{line_no}: "
                        f"hardcoded English UI literal \"{literal}\" — migrate to L10n.<Key>"
                    )

    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description="Lint Linkpoint localization catalogue and SwiftUI views.")
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path(__file__).resolve().parent.parent,
        help="Path to the Linkpoint-Apple repository root.",
    )
    args = parser.parse_args()

    errors = lint(args.repo_root)
    if errors:
        print(f"Localization lint FAILED with {len(errors)} error(s):", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    print("Localization lint PASSED (0 errors).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
