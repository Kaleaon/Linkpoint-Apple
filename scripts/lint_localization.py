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
   `Linkpoint/Localizable.xcstrings` has non-empty, translated entries for every
   graduated locale declared in `Linkpoint/LocalePackCatalogPolicy.swift`
   (`bundledLocalizations`), with matching `{placeholder}` variables,
   matching positional format specifiers (`%1$@`, `%1$lld`, etc.),
   full CLDR plural quantity sets, and no unallowlisted English passthroughs
   outside `scripts/localization-passthrough-allowlist.json`.
5. `Linkpoint/Info.plist` declares `CFBundleLocalizations` matching all
   graduated bundle localizations.
6. No catalog translation contains disallowed non-Apple platform terminology
   (`Android`, `Android Keystore`, `OpenGL ES`, `GLES`) outside the explicit
   3-key explanatory allowlist.
7. No SwiftUI view file outside `scripts/localization-view-allowlist.json`
   contains hardcoded English UI literals beyond its exact per-file ceiling in
   `scripts/localization-literal-ceilings.txt`. Ceilings are fail-closed,
   zero-slack, and downward-only (pass `--previous-ceilings` with the
   merge-base copy to reject new entries or raised ceilings).
"""

from __future__ import annotations

import argparse
import json
import plistlib
import re
import sys
from dataclasses import dataclass
from pathlib import Path

PLACEHOLDER_RE = re.compile(r"\{([a-zA-Z_][a-zA-Z0-9_]*)\}")
POSITIONAL_SPEC_RE = re.compile(r"%(\d+\$)?(?:lld|ld|d|u|f|@)")
POLICY_ENTRY_RE = re.compile(
    r'entry\(\s*"([^"]+)"\s*,\s*"[^"]+"\s*,\s*"[^"]+"\s*,\s*"[^"]+"\s*,\s*"([^"]+)"\s*,\s*(?:true|false)\s*,\s*\[([^\]]+)\]',
    re.MULTILINE | re.DOTALL,
)
POLICY_BUNDLED_ARRAY_RE = re.compile(
    r"static\s+let\s+bundledLocalizations\s*:\s*Set<String>\s*=\s*\[([^\]]+)\]",
    re.MULTILINE | re.DOTALL,
)
POLICY_BUNDLED_ALL_RE = re.compile(
    r"static\s+let\s+bundledLocalizations\s*:\s*Set<String>\s*=\s*Set\(\s*all\.map\(\s*\\\.bundleLocalization\s*\)\s*\)",
    re.MULTILINE | re.DOTALL,
)
QUOTED_STR_RE = re.compile(r'"([^"]+)"')


@dataclass(frozen=True)
class LocalePackSpec:
    canonical_tag: str
    bundle_localization: str
    plural_quantities: tuple[str, ...]


def load_locale_pack_policy(policy_path: Path) -> tuple[list[LocalePackSpec], set[str]]:
    """Parse LocalePackCatalogPolicy.swift for catalog entries and bundledLocalizations."""
    source = strip_comments_preserving_lines(policy_path.read_text(encoding="utf-8"))
    entries: list[LocalePackSpec] = []
    for match in POLICY_ENTRY_RE.finditer(source):
        canonical_tag = match.group(1)
        bundle_loc = match.group(2)
        plurals = tuple(QUOTED_STR_RE.findall(match.group(3)))
        entries.append(
            LocalePackSpec(
                canonical_tag=canonical_tag,
                bundle_localization=bundle_loc,
                plural_quantities=plurals,
            )
        )
    bundled: set[str] = set()
    bundled_match = POLICY_BUNDLED_ARRAY_RE.search(source)
    if bundled_match:
        bundled = set(QUOTED_STR_RE.findall(bundled_match.group(1)))
    elif POLICY_BUNDLED_ALL_RE.search(source):
        bundled = {spec.bundle_localization for spec in entries}
    return entries, bundled


def load_passthrough_allowlist(
    allowlist_path: Path,
    repo_root: Path,
    errors: list[str],
) -> tuple[set[str], dict[str, set[str]]]:
    """Load scripts/localization-passthrough-allowlist.json (global + perLocale)."""
    if not allowlist_path.is_file():
        errors.append(f"Missing English-passthrough allowlist: {allowlist_path.relative_to(repo_root)}")
        return set(), {}
    try:
        doc = json.loads(allowlist_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        errors.append(f"Invalid JSON in {allowlist_path.relative_to(repo_root)}: {exc}")
        return set(), {}

    raw_global = doc.get("global", [])
    if not isinstance(raw_global, list) or not all(isinstance(k, str) for k in raw_global):
        errors.append(f"Invalid 'global' array in {allowlist_path.relative_to(repo_root)}")
        global_keys: set[str] = set()
    else:
        global_keys = set(raw_global)

    raw_per_locale = doc.get("perLocale", {})
    per_locale: dict[str, set[str]] = {}
    if not isinstance(raw_per_locale, dict):
        errors.append(f"Invalid 'perLocale' object in {allowlist_path.relative_to(repo_root)}")
    else:
        for tag, keys in raw_per_locale.items():
            if not isinstance(tag, str) or not isinstance(keys, list) or not all(isinstance(k, str) for k in keys):
                errors.append(
                    f"Invalid 'perLocale.{tag}' array in {allowlist_path.relative_to(repo_root)}"
                )
                continue
            per_locale[tag] = set(keys)
    return global_keys, per_locale
BARE_STRING_LOCALIZED_RE = re.compile(r"\bString\s*\(\s*localized\s*:")
STRING_LITERAL_LOCALIZED_RE = re.compile(r'\bString\s*\(\s*localized\s*:\s*"')
L10N_KEY_DEF_RE = re.compile(r'L10nKey\s*\(\s*rawValue\s*:\s*"([^"]+)"\s*\)')
RAW_LSK_RE = re.compile(r'\bLocalizedStringKey\s*\(\s*"([^"]+)"\s*\)')
L10N_REF_RE = re.compile(
    r"\b(?:L10n|LocalizedStrings)\s*\.\s*([A-Z][A-Za-z0-9_]*(?:\s*\.\s*(?:`[A-Za-z_][A-Za-z0-9_]*`|[A-Za-z_][A-Za-z0-9_]*))+)"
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

LITERAL_CEILINGS_REL_PATH = Path("scripts/localization-literal-ceilings.txt")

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


def parse_literal_ceilings(ceilings_path: Path) -> tuple[dict[str, int], list[str]]:
    """Parse scripts/localization-literal-ceilings.txt in fail-closed strict mode."""
    errors: list[str] = []
    entries: dict[str, int] = {}
    ordered: list[str] = []
    if not ceilings_path.is_file():
        return entries, [f"literal ceilings file '{LITERAL_CEILINGS_REL_PATH.as_posix()}' is missing."]
    for line_no, raw in enumerate(ceilings_path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) != 2:
            errors.append(
                f"{ceilings_path.name}:{line_no}: expected '<path> <ceiling>', got {raw!r}"
            )
            continue
        rel_path, raw_ceiling = parts
        if not raw_ceiling.isdigit() or int(raw_ceiling) <= 0:
            errors.append(
                f"{ceilings_path.name}:{line_no}: ceiling for '{rel_path}' must be a positive integer, "
                f"got {raw_ceiling!r}"
            )
            continue
        if rel_path in entries:
            errors.append(f"{ceilings_path.name}:{line_no}: duplicate ceiling entry '{rel_path}'")
            continue
        entries[rel_path] = int(raw_ceiling)
        ordered.append(rel_path)
    if ordered != sorted(ordered):
        errors.append(f"{ceilings_path.name}: entries must be sorted.")
    return entries, errors


def lint(repo_root: Path, previous_ceilings: dict[str, int] | None = None) -> list[str]:
    errors: list[str] = []
    linkpoint_dir = repo_root / "Linkpoint"
    xcstrings_path = linkpoint_dir / "Localizable.xcstrings"
    localized_strings_path = linkpoint_dir / "LocalizedStrings.swift"
    policy_path = linkpoint_dir / "LocalePackCatalogPolicy.swift"

    if not xcstrings_path.is_file():
        return [f"Missing string catalogue: {xcstrings_path}"]
    if not localized_strings_path.is_file():
        return [f"Missing typed localization table: {localized_strings_path}"]
    if not policy_path.is_file():
        return [f"Missing locale pack policy: {policy_path}"]

    catalog_entries, bundled_localizations = load_locale_pack_policy(policy_path)
    if not catalog_entries:
        return [f"No locale pack entries parsed from {policy_path}"]
    if not bundled_localizations:
        return [f"No bundledLocalizations parsed from {policy_path}"]

    graduated_specs = [
        spec
        for spec in catalog_entries
        if spec.bundle_localization in bundled_localizations or spec.canonical_tag in bundled_localizations
    ]
    if not any(spec.bundle_localization == "en" for spec in graduated_specs):
        return [f"'en' must be included in bundledLocalizations in {policy_path}"]

    passthrough_allowlist_path = repo_root / "scripts" / "localization-passthrough-allowlist.json"
    global_passthrough_allowlist, per_locale_passthrough_allowlist = load_passthrough_allowlist(
        passthrough_allowlist_path, repo_root, errors
    )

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

    # 2. Check translation parity across all graduated locales from
    #    LocalePackCatalogPolicy.swift for 100% of catalog keys:
    #    - full key parity, state == "translated", & non-empty values
    #    - full CLDR plural quantity parity
    #    - {placeholder} & positional format-specifier parity & no %@
    #    - audited English-passthrough check
    #    - platform terminology hygiene
    used_global_passthroughs: set[str] = set()
    used_per_locale_passthroughs: dict[str, set[str]] = {
        spec.canonical_tag: set() for spec in graduated_specs if spec.canonical_tag != "en"
    }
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

        en_entry = localizations.get("en")
        en_is_plural = (
            isinstance(en_entry, dict)
            and isinstance(en_entry.get("variations", {}).get("plural"), dict)
        )
        en_unit_value = (
            en_entry.get("stringUnit", {}).get("value")
            if isinstance(en_entry, dict)
            else None
        )
        en_plural_values: set[str] = set()
        if en_is_plural:
            for variant_obj in en_entry["variations"]["plural"].values():
                if isinstance(variant_obj, dict):
                    v = variant_obj.get("stringUnit", {}).get("value")
                    if isinstance(v, str):
                        en_plural_values.add(v)
        en_has_lld = any("%lld" in v for v in en_plural_values)

        placeholders_by_locale: dict[str, set[str]] = {}
        specifiers_by_locale: dict[str, list[str]] = {}
        simple_value_by_locale: dict[str, str] = {}
        for spec in graduated_specs:
            loc = spec.bundle_localization
            loc_entry = localizations.get(loc)
            values: list[str] = []
            if isinstance(loc_entry, dict):
                unit = loc_entry.get("stringUnit")
                if isinstance(unit, dict) and isinstance(unit.get("value"), str):
                    if en_is_plural:
                        errors.append(
                            f"Localizable.xcstrings: plural key '{key}' ({loc}) must use variations.plural, not stringUnit"
                        )
                    if unit.get("state") != "translated":
                        errors.append(
                            f"Localizable.xcstrings: key '{key}' ({loc}) must have state 'translated', "
                            f"got {unit.get('state')!r}"
                        )
                    unit_val = unit["value"]
                    values.append(unit_val)
                    simple_value_by_locale[loc] = unit_val
                else:
                    plural_map = loc_entry.get("variations", {}).get("plural")
                    if isinstance(plural_map, dict):
                        required_quantities = set(spec.plural_quantities)
                        present_quantities = set(plural_map.keys())
                        for missing_q in sorted(required_quantities - present_quantities):
                            errors.append(
                                f"Localizable.xcstrings: plural key '{key}' ({loc}) is missing CLDR '{missing_q}' variant"
                            )
                        for extra_q in sorted(present_quantities - required_quantities):
                            errors.append(
                                f"Localizable.xcstrings: plural key '{key}' ({loc}) has unexpected CLDR '{extra_q}' variant"
                            )
                        for q_name, variant_obj in sorted(plural_map.items()):
                            if isinstance(variant_obj, dict):
                                v_unit = variant_obj.get("stringUnit", {})
                                if v_unit.get("state") != "translated":
                                    errors.append(
                                        f"Localizable.xcstrings: plural key '{key}' ({loc}.{q_name}) "
                                        f"must have state 'translated', got {v_unit.get('state')!r}"
                                    )
                                v = v_unit.get("value")
                                if isinstance(v, str):
                                    values.append(v)
                                    if en_has_lld and "%lld" not in v:
                                        errors.append(
                                            f"Localizable.xcstrings: plural key '{key}' ({loc}.{q_name}) must contain '%lld'"
                                        )
            if not values or any(not v.strip() for v in values):
                errors.append(
                    f"Localizable.xcstrings: key '{key}' is missing non-empty '{loc}' translation"
                )
                continue

            loc_placeholders: set[str] = set()
            loc_specifiers: list[str] = []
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
            if loc in simple_value_by_locale:
                loc_specifiers = sorted(
                    m.group(0) for m in POSITIONAL_SPEC_RE.finditer(simple_value_by_locale[loc])
                )
                specifiers_by_locale[loc] = loc_specifiers
            placeholders_by_locale[loc] = loc_placeholders

            # Anti-English-passthrough check for non-English graduated locales.
            if spec.canonical_tag != "en":
                is_passthrough = False
                if not en_is_plural and isinstance(en_unit_value, str) and len(values) == 1:
                    is_passthrough = values[0] == en_unit_value
                elif en_is_plural and en_plural_values and all(v in en_plural_values for v in values):
                    is_passthrough = True

                if is_passthrough:
                    in_global = key in global_passthrough_allowlist
                    in_locale = key in per_locale_passthrough_allowlist.get(spec.canonical_tag, set())
                    if in_global:
                        used_global_passthroughs.add(key)
                    if in_locale:
                        used_per_locale_passthroughs[spec.canonical_tag].add(key)
                    if not in_global and not in_locale:
                        errors.append(
                            f"Localizable.xcstrings: key '{key}' ({spec.canonical_tag}) is an unallowlisted "
                            "English passthrough — translate it or add to scripts/localization-passthrough-allowlist.json"
                        )

        if "en" in placeholders_by_locale:
            en_ph = placeholders_by_locale["en"]
            for spec in graduated_specs:
                loc = spec.bundle_localization
                if loc == "en" or loc not in placeholders_by_locale:
                    continue
                if placeholders_by_locale[loc] != en_ph:
                    errors.append(
                        f"Localizable.xcstrings: key '{key}' placeholder mismatch for '{loc}': "
                        f"expected {sorted(en_ph)}, got {sorted(placeholders_by_locale[loc])}"
                    )

        if "en" in specifiers_by_locale:
            en_specs = specifiers_by_locale["en"]
            for spec in graduated_specs:
                loc = spec.bundle_localization
                if loc == "en" or loc not in specifiers_by_locale:
                    continue
                if specifiers_by_locale[loc] != en_specs:
                    errors.append(
                        f"Localizable.xcstrings: key '{key}' format specifier mismatch for '{loc}': "
                        f"expected {en_specs}, got {specifiers_by_locale[loc]}"
                    )

    # Check for stale English-passthrough allowlist entries on graduated locales.
    for key in sorted(global_passthrough_allowlist):
        if key not in strings_table:
            errors.append(
                f"{passthrough_allowlist_path.relative_to(repo_root)}: stale global entry '{key}' "
                "(key does not exist in Localizable.xcstrings)"
            )
    for spec in graduated_specs:
        if spec.canonical_tag == "en":
            continue
        declared = per_locale_passthrough_allowlist.get(spec.canonical_tag, set())
        used = used_per_locale_passthroughs.get(spec.canonical_tag, set())
        for key in sorted(declared - used):
            errors.append(
                f"{passthrough_allowlist_path.relative_to(repo_root)}: stale perLocale.{spec.canonical_tag} "
                f"entry '{key}' (not an English passthrough in '{spec.bundle_localization}')"
            )

    # 2b. Verify Linkpoint/Info.plist declares CFBundleLocalizations matching graduated locales.
    expected_bundle_locs = [spec.bundle_localization for spec in graduated_specs]
    info_plist_path = linkpoint_dir / "Info.plist"
    if not info_plist_path.is_file():
        errors.append(f"Missing Info.plist: {info_plist_path}")
    else:
        try:
            with info_plist_path.open("rb") as fh:
                plist_doc = plistlib.load(fh)
            bundle_locs = plist_doc.get("CFBundleLocalizations")
            if not isinstance(bundle_locs, list) or set(bundle_locs) != set(expected_bundle_locs):
                errors.append(
                    f"Linkpoint/Info.plist: CFBundleLocalizations must contain all graduated locales "
                    f"{expected_bundle_locs}, got {bundle_locs!r}"
                )
        except Exception as exc:  # noqa: BLE001
            errors.append(f"Failed to parse {info_plist_path}: {exc}")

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
            prefix = code_only[max(0, match.start() - 40) : match.start()]
            if re.search(r"\bextension\s+$", prefix) or re.search(
                r"\btypealias\s+[A-Za-z_][A-Za-z0-9_]*\s*=\s*$", prefix
            ):
                continue
            parts = [p.strip().strip("`") for p in match.group(1).split(".")]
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

    # 4. Ratchet check: reject hardcoded English UI literals in SwiftUI views
    #    using the fail-closed, zero-slack, downward-only per-file ceiling file
    #    (`scripts/localization-literal-ceilings.txt`) while keeping the legacy
    #    `scripts/localization-view-allowlist.json` fail-closed and free of stale entries.
    allowlist_path = repo_root / "scripts" / "localization-view-allowlist.json"
    allowlisted_views: set[str] = set()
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
            else:
                allowlisted_views = set(allowlisted_list)
        except json.JSONDecodeError as exc:
            errors.append(f"Invalid JSON in {allowlist_path.relative_to(repo_root)}: {exc}")

    ceilings_path = repo_root / LITERAL_CEILINGS_REL_PATH
    literal_ceilings, ceiling_format_errors = parse_literal_ceilings(ceilings_path)
    errors.extend(ceiling_format_errors)

    swift_files_by_name = {p.name: p for p in swift_files}
    for fname in sorted(allowlisted_views):
        if fname not in swift_files_by_name:
            errors.append(
                f"{allowlist_path.relative_to(repo_root)}: stale entry '{fname}' "
                "(file does not exist in Linkpoint/)"
            )

    view_hits_by_rel_path: dict[str, list[tuple[int, str]]] = {}
    for swift_path in swift_files:
        source = swift_path.read_text(encoding="utf-8")
        if ": View" not in source and "import SwiftUI" not in source:
            continue
        rel_path = swift_path.relative_to(repo_root).as_posix()
        hits = find_hardcoded_ui_literals(source)
        view_hits_by_rel_path[rel_path] = hits

        if swift_path.name in allowlisted_views and rel_path in literal_ceilings:
            errors.append(
                f"{LITERAL_CEILINGS_REL_PATH.as_posix()}: '{rel_path}' is also listed in "
                f"{allowlist_path.relative_to(repo_root)}; remove it from localization-view-allowlist.json"
            )
            continue

        if swift_path.name in allowlisted_views:
            if not hits:
                errors.append(
                    f"{allowlist_path.relative_to(repo_root)}: stale entry '{swift_path.name}' "
                    "(view has 0 hardcoded English UI literals — remove it from the allowlist)"
                )
        elif rel_path in literal_ceilings:
            ceiling = literal_ceilings[rel_path]
            count = len(hits)
            if count == 0:
                errors.append(
                    f"{LITERAL_CEILINGS_REL_PATH.as_posix()}: stale ceiling entry '{rel_path}' "
                    "(view has 0 hardcoded English UI literals — remove the entry; the ratchet only tightens)"
                )
            elif count > ceiling:
                errors.append(
                    f"{rel_path}: hardcoded English UI literal count increased from ceiling {ceiling} to {count}. "
                    "Migrate new literals to L10n.<Key> instead of raising the ceiling."
                )
                for line_no, literal in hits:
                    errors.append(
                        f"{rel_path}:{line_no}: "
                        f"hardcoded English UI literal \"{literal}\" — migrate to L10n.<Key>"
                    )
            elif count < ceiling:
                errors.append(
                    f"{rel_path}: hardcoded English UI literal count is now {count}, below ceiling {ceiling}. "
                    f"Lower the ceiling to {count} in {LITERAL_CEILINGS_REL_PATH.as_posix()} (ceilings never carry slack)."
                )
        else:
            for line_no, literal in hits:
                errors.append(
                    f"{rel_path}:{line_no}: "
                    f"hardcoded English UI literal \"{literal}\" — migrate to L10n.<Key>"
                )

    for rel_path in sorted(literal_ceilings):
        if rel_path not in view_hits_by_rel_path:
            errors.append(
                f"{LITERAL_CEILINGS_REL_PATH.as_posix()}: stale ceiling entry '{rel_path}' "
                "(file does not exist or is not a SwiftUI view in Linkpoint/ — remove the entry)"
            )

    if previous_ceilings is not None:
        for rel_path, ceiling in sorted(literal_ceilings.items()):
            old = previous_ceilings.get(rel_path)
            if old is None:
                errors.append(
                    f"{LITERAL_CEILINGS_REL_PATH.as_posix()}: new ceiling entry '{rel_path}' is an "
                    "upward re-baseline. New hardcoded English UI literals are not allowlistable."
                )
            elif ceiling > old:
                errors.append(
                    f"{LITERAL_CEILINGS_REL_PATH.as_posix()}: ceiling for '{rel_path}' rose from "
                    f"{old} to {ceiling} (upward re-baseline). Ceilings only move down."
                )

    return errors


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Lint Linkpoint localization catalogue and SwiftUI views.")
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path(__file__).resolve().parent.parent,
        help="Path to the Linkpoint-Apple repository root.",
    )
    parser.add_argument(
        "--previous-ceilings",
        type=Path,
        default=None,
        help="Per-file literal ceilings file at the merge base; new entries or raised ceilings fail.",
    )
    args = parser.parse_args(argv)

    previous_ceilings: dict[str, int] | None = None
    if args.previous_ceilings is not None:
        previous_ceilings, prev_errors = parse_literal_ceilings(args.previous_ceilings)
        if prev_errors:
            print(
                f"Localization lint FAILED with {len(prev_errors)} error(s) in --previous-ceilings:",
                file=sys.stderr,
            )
            for err in prev_errors:
                print(f"  - {err}", file=sys.stderr)
            return 1

    errors = lint(args.repo_root, previous_ceilings=previous_ceilings)
    if errors:
        print(f"Localization lint FAILED with {len(errors)} error(s):", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    print("Localization lint PASSED (0 errors).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
