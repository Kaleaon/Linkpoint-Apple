#!/usr/bin/env python3
"""Verify transitive reachability of every Linkpoint/**/*Policy.swift file.

Computes comment- and string-stripped breadth-first search (BFS) reachability
starting from all non-policy Swift files in Linkpoint/ to every *Policy.swift
file in Linkpoint/. Symbol extraction is restricted to top-level non-private
declarations, external extension members, and top-level functions/values so
nested names such as `Mode` or `State` do not produce false positives.

Validates unreachable *Policy.swift files against the strict ratchet allowlist
in scripts/policy-reachability-baseline.json:
  - Fails if any unlisted *Policy.swift file is unreachable from non-policy code.
  - Fails if any listed *Policy.swift file has become reachable (must be removed
    from the baseline to ratify the ratchet).
  - Fails if any listed *Policy.swift file no longer exists on disk.
  - Fails if the baseline contains non-policy entries or malformed metadata.
"""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import subprocess
import sys
from collections import deque

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
LINKPOINT_DIR = REPO_ROOT / "Linkpoint"
BASELINE_PATH = REPO_ROOT / "scripts" / "policy-reachability-baseline.json"
ALLOWLIST_PATH = REPO_ROOT / "scripts" / "reachability-allowlist.json"

EXCLUDED_DIRS = {"Linkpoint.xcodeproj", "Frameworks", "Materials"}

TYPE_DECL_RE = re.compile(
    r"(?m)^[ \t]*(?:(?:public|internal|open|final|indirect|nonisolated|@MainActor|@Observable)\s+)*"
    r"(?:struct|class|enum|protocol|actor|typealias)\s+([A-Za-z_][A-Za-z0-9_]*)\b"
)

TOP_LEVEL_VALUE_OR_FUNC_RE = re.compile(
    r"(?m)^[ \t]*(?:(?:public|internal|open|nonisolated|@MainActor)\s+)*"
    r"(?:func|let|var)\s+([A-Za-z_][A-Za-z0-9_]*)\b"
)

POLICY_MEMBER_DECL_RE = re.compile(
    r"^[ \t]*(?:(?:public|internal|open|final|nonisolated|override|mutating|nonmutating|"
    r"@MainActor|@discardableResult|@inlinable|@usableFromInline|@objc)\s+)*"
    r"(?:(static|class)\s+)?"
    r"(?:(?:nonisolated|mutating|nonmutating|final|override)\s+)*"
    r"(func|let|var)\s+([A-Za-z_][A-Za-z0-9_]*)\b"
)

EXTENSION_DECL_RE = re.compile(
    r"^[ \t]*(?:(?:public|internal|open|nonisolated|@MainActor)\s+)*"
    r"extension\s+([A-Za-z_][A-Za-z0-9_]*)\b"
)

# Swift standard protocol conformance helpers excluded from symbol-level reachability
# scanning to avoid false positives (e.g. Equatable, Hashable, Codable, LocalizedError).
PROTOCOL_CONFORMANCE_HELPERS = frozenset(
    {
        "hash",
        "encode",
        "init",
        "deinit",
        "body",
        "description",
        "debugDescription",
        "id",
        "allCases",
        "rawValue",
        "errorDescription",
        "failureReason",
        "recoverySuggestion",
        "helpAnchor",
        "localizedDescription",
    }
)

IDENT_RE = re.compile(r"\b[A-Za-z_][A-Za-z0-9_]*\b")


TOKEN_RE = re.compile(
    r'//[^\n]*|/\*|\*/|"""(?:\\.|(?!""").)*?"""|"(?:\\.|[^"\\\n])*"',
    re.S,
)


def strip_comments_and_strings(source: str) -> str:
    """Strip Swift // and nested /* ... */ comments while respecting strings."""
    out: list[str] = []
    pos = 0
    block_depth = 0

    for match in TOKEN_RE.finditer(source):
        start, end = match.span()
        tok = match.group(0)

        if block_depth > 0:
            if tok == "/*":
                block_depth += 1
            elif tok == "*/":
                block_depth -= 1
                if block_depth == 0:
                    newlines = source.count("\n", pos, end)
                    out.append("\n" * newlines if newlines else " ")
                    pos = end
            continue

        out.append(source[pos:start])
        if tok == "/*":
            block_depth = 1
            pos = start
        elif tok == "*/":
            out.append(tok)
            pos = end
        elif tok.startswith("//"):
            pos = end
        else:
            newlines = tok.count("\n")
            out.append("\n" * newlines if newlines else " ")
            pos = end

    if block_depth == 0:
        out.append(source[pos:])
    else:
        newlines = source.count("\n", pos)
        out.append("\n" * newlines)

    return "".join(out)


def extract_top_level_symbols(stripped: str) -> set[str]:
    """Extract top-level non-private type/func/let/var declarations and
    non-private external extension members (depth == 1 inside extension)."""
    symbols: set[str] = set()
    depth = 0
    in_extension = False

    for line in stripped.splitlines():
        trimmed = line.lstrip()
        is_private = (
            trimmed.startswith("private ")
            or trimmed.startswith("fileprivate ")
            or " private " in trimmed
            or " fileprivate " in trimmed
        )
        if depth == 0:
            in_extension = trimmed.startswith("extension ") or " extension " in trimmed
            if not is_private:
                m_type = TYPE_DECL_RE.match(line)
                if m_type:
                    symbols.add(m_type.group(1))
                else:
                    m_val = TOP_LEVEL_VALUE_OR_FUNC_RE.match(line)
                    if m_val:
                        symbols.add(m_val.group(1))
        elif depth == 1 and in_extension and not is_private:
            m_ext = TOP_LEVEL_VALUE_OR_FUNC_RE.match(line)
            if m_ext:
                symbols.add(m_ext.group(1))

        depth += line.count("{") - line.count("}")
        if depth <= 0:
            depth = 0
            in_extension = False

    return symbols


def extract_policy_member_symbols(stripped: str) -> list[tuple[str, str]]:
    """Extract non-private static func, func, static let, and static var declarations
    inside top-level policy types (depth == 1).

    Returns sorted unique (qualified_name, member_name) pairs such as
    ('OutfitActionPolicy.resolveSavedOutfitItemActions', 'resolveSavedOutfitItemActions').
    Excludes private/fileprivate declarations, protocol requirements, operators,
    and standard Swift protocol conformance helpers.
    """
    seen: set[tuple[str, str]] = set()
    depth = 0
    current_type: str | None = None
    in_protocol = False

    for line in stripped.splitlines():
        trimmed = line.lstrip()
        is_private = (
            trimmed.startswith("private ")
            or trimmed.startswith("fileprivate ")
            or " private " in trimmed
            or " fileprivate " in trimmed
        )
        if depth == 0:
            if not is_private:
                m_type = TYPE_DECL_RE.match(line)
                if m_type:
                    current_type = m_type.group(1)
                    in_protocol = bool(re.search(r"\bprotocol\s+", trimmed))
                else:
                    m_ext = EXTENSION_DECL_RE.match(line)
                    if m_ext:
                        current_type = m_ext.group(1)
                        in_protocol = False
                    else:
                        current_type = None
                        in_protocol = False
            else:
                current_type = None
                in_protocol = False
        elif depth == 1 and current_type and not in_protocol and not is_private:
            m_mem = POLICY_MEMBER_DECL_RE.match(line)
            if m_mem:
                static_kw, kind, name = m_mem.group(1), m_mem.group(2), m_mem.group(3)
                if (static_kw is not None or kind == "func") and name not in PROTOCOL_CONFORMANCE_HELPERS:
                    seen.add((f"{current_type}.{name}", name))

        depth += line.count("{") - line.count("}")
        if depth <= 0:
            depth = 0
            current_type = None
            in_protocol = False

    return sorted(seen)


def compute_policy_symbol_reachability(
    wired_policies: set[str],
    stripped_by_file: dict[str, str],
    non_policy_files: set[str],
) -> tuple[dict[str, list[str]], dict[str, list[str]]]:
    """Return (all_symbols_by_file, unwired_symbols_by_file) for wired *Policy.swift files.

    A symbol is considered wired if its identifier appears in at least one
    comment- and string-stripped non-policy Swift file under Linkpoint/.
    """
    non_policy_identifiers: set[str] = set()
    for rel in non_policy_files:
        non_policy_identifiers.update(IDENT_RE.findall(stripped_by_file[rel]))

    all_symbols_by_file: dict[str, list[str]] = {}
    unwired_symbols_by_file: dict[str, list[str]] = {}

    for rel in sorted(wired_policies):
        extracted = extract_policy_member_symbols(stripped_by_file[rel])
        if not extracted:
            continue
        all_symbols_by_file[rel] = [qualified for qualified, _ in extracted]
        unwired = [
            qualified
            for qualified, member_name in extracted
            if member_name not in non_policy_identifiers
        ]
        if unwired:
            unwired_symbols_by_file[rel] = unwired

    return all_symbols_by_file, unwired_symbols_by_file


def discover_swift_files() -> list[pathlib.Path]:
    files: list[pathlib.Path] = []
    for path in sorted(LINKPOINT_DIR.rglob("*.swift")):
        rel_parts = path.relative_to(LINKPOINT_DIR).parts
        if any(part in EXCLUDED_DIRS for part in rel_parts):
            continue
        files.append(path)
    return files


def compute_policy_reachability_details() -> tuple[
    set[str],
    set[str],
    set[str],
    dict[str, list[str]],
    dict[str, list[str]],
    dict[str, list[str]],
    dict[str, str],
]:
    """Return (all_policies, wired_policies, unwired_policies, dead_island_callers,
    all_symbols_by_file, unwired_symbols_by_file, stripped_by_file)."""
    swift_files = discover_swift_files()
    rel_paths = [p.relative_to(REPO_ROOT).as_posix() for p in swift_files]

    stripped_by_file: dict[str, str] = {}
    symbol_to_files: dict[str, set[str]] = {}

    for path, rel in zip(swift_files, rel_paths):
        source = path.read_text(encoding="utf-8")
        stripped = strip_comments_and_strings(source)
        stripped_by_file[rel] = stripped
        for sym in extract_top_level_symbols(stripped):
            symbol_to_files.setdefault(sym, set()).add(rel)

    policy_files = {rel for rel in rel_paths if rel.endswith("Policy.swift")}
    non_policy_files = set(rel_paths) - policy_files

    reached: set[str] = set(non_policy_files)
    queue: deque[str] = deque(sorted(non_policy_files))

    while queue:
        current = queue.popleft()
        identifiers = set(IDENT_RE.findall(stripped_by_file[current]))
        for ident in identifiers:
            targets = symbol_to_files.get(ident)
            if not targets:
                continue
            for target in targets:
                if target not in reached:
                    reached.add(target)
                    queue.append(target)

    wired_policies = policy_files & reached
    unwired_policies = policy_files - reached

    # Identify policy-only dead islands (unwired policies called by another unwired policy).
    dead_island_callers: dict[str, set[str]] = {p: set() for p in unwired_policies}
    for src in sorted(unwired_policies):
        identifiers = set(IDENT_RE.findall(stripped_by_file[src]))
        for ident in identifiers:
            for tgt in symbol_to_files.get(ident, ()):
                if tgt in dead_island_callers and tgt != src:
                    dead_island_callers[tgt].add(src)

    dead_islands = {
        p: sorted(callers)
        for p, callers in sorted(dead_island_callers.items())
        if callers
    }
    all_symbols_by_file, unwired_symbols_by_file = compute_policy_symbol_reachability(
        wired_policies,
        stripped_by_file,
        non_policy_files,
    )
    return (
        policy_files,
        wired_policies,
        unwired_policies,
        dead_islands,
        all_symbols_by_file,
        unwired_symbols_by_file,
        stripped_by_file,
    )


def compute_policy_reachability() -> tuple[set[str], set[str], set[str], dict[str, list[str]]]:
    """Return (all_policies, wired_policies, unwired_policies, dead_island_callers)."""
    policy_files, wired_policies, unwired_policies, dead_islands, _, _, _ = (
        compute_policy_reachability_details()
    )
    return policy_files, wired_policies, unwired_policies, dead_islands


def check_required_policy_symbols(
    required_symbols: object,
    stripped_by_file: dict[str, str],
) -> tuple[int, list[str]]:
    """Verify every required policy helper symbol has a live caller outside its defining file."""
    if required_symbols is None:
        return 0, []
    if not isinstance(required_symbols, dict):
        return 0, ["baseline JSON 'required_policy_symbols' must be an object mapping file paths to symbol lists."]

    errors: list[str] = []
    checked = 0
    identifiers_by_file: dict[str, set[str]] = {
        rel: set(IDENT_RE.findall(source))
        for rel, source in stripped_by_file.items()
    }

    for owner_file, entries in sorted(required_symbols.items()):
        if owner_file not in stripped_by_file:
            errors.append(f"required_policy_symbols references missing Swift file: {owner_file}")
            continue
        if not isinstance(entries, list) or not entries:
            errors.append(f"required_policy_symbols['{owner_file}'] must be a non-empty list.")
            continue
        for entry in entries:
            if not isinstance(entry, dict):
                errors.append(f"Invalid required_policy_symbols entry under {owner_file}: {entry!r}")
                continue
            symbol = entry.get("symbol")
            reason = entry.get("reason")
            defining_file = entry.get("defining_file", owner_file)
            exclude_callers = entry.get("exclude_callers", [])
            if not isinstance(symbol, str) or not symbol.strip():
                errors.append(f"Missing/empty 'symbol' in required_policy_symbols['{owner_file}']")
                continue
            if not isinstance(reason, str) or not reason.strip():
                errors.append(f"Missing/empty 'reason' for required symbol '{symbol}' in {owner_file}")
                continue
            if not isinstance(defining_file, str) or defining_file not in stripped_by_file:
                errors.append(
                    f"Invalid/missing 'defining_file' ({defining_file!r}) for required symbol '{symbol}'"
                )
                continue
            if not isinstance(exclude_callers, list) or not all(isinstance(x, str) for x in exclude_callers):
                errors.append(f"Invalid 'exclude_callers' for required symbol '{symbol}' in {owner_file}")
                continue

            checked += 1
            if symbol not in identifiers_by_file[defining_file]:
                errors.append(
                    f"Required policy symbol '{symbol}' not found in defining file {defining_file}"
                )
                continue

            ignored = {owner_file, defining_file, *exclude_callers}
            callers = sorted(
                rel
                for rel, idents in identifiers_by_file.items()
                if rel not in ignored and symbol in idents
            )
            if not callers:
                errors.append(
                    f"Disconnected required policy helper '{symbol}' ({owner_file}): "
                    f"zero live production callers in Linkpoint/ (reason: {reason})"
                )

    return checked, errors


class DuplicateJsonKeyError(ValueError):
    """Raised when a JSON object contains duplicate keys."""


def load_json_strict(text: str, source_label: str) -> dict:
    """Parse JSON while rejecting duplicate keys at any nesting level."""
    duplicates: list[str] = []

    def _reject_duplicates(pairs: list[tuple[str, object]]) -> dict[str, object]:
        obj: dict[str, object] = {}
        for key, value in pairs:
            if key in obj:
                duplicates.append(key)
            obj[key] = value
        return obj

    data = json.loads(text, object_pairs_hook=_reject_duplicates)
    if duplicates:
        unique_dups = sorted(set(duplicates))
        raise DuplicateJsonKeyError(
            f"Duplicate JSON key(s) in {source_label}: {', '.join(unique_dups)}"
        )
    if not isinstance(data, dict):
        raise ValueError(f"Expected top-level JSON object in {source_label}")
    return data


def resolve_base_ref(cli_base_ref: str | None, no_base_diff: bool) -> tuple[str | None, bool]:
    """Return (git_ref, is_explicit) for no-new-entries diff checks."""
    if no_base_diff:
        return None, False
    if cli_base_ref:
        return cli_base_ref, True
    gh_base = os.environ.get("GITHUB_BASE_REF", "").strip()
    if gh_base:
        candidate = f"origin/{gh_base}"
        res = subprocess.run(
            ["git", "rev-parse", "--verify", "--quiet", candidate],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        if res.returncode == 0:
            return candidate, False
    return None, False


def _flatten_symbol_map(symbol_map: dict) -> set[str]:
    flat: set[str] = set()
    for rel, syms in symbol_map.items():
        if isinstance(rel, str) and isinstance(syms, list):
            for sym in syms:
                if isinstance(sym, str) and sym.strip():
                    flat.add(f"{rel}::{sym}")
    return flat


def validate_unwired_policy_symbols(
    baseline_data: dict,
    wired_policies: set[str],
    unwired_symbols_by_file: dict[str, list[str]],
) -> list[str]:
    """Validate unwired_policy_symbols allowlist and max_unwired_policy_symbols ceiling."""
    errors: list[str] = []

    allowlisted_symbols = baseline_data.get("unwired_policy_symbols")
    if not isinstance(allowlisted_symbols, dict):
        errors.append("baseline JSON must contain an 'unwired_policy_symbols' object.")
        return errors

    allowlisted_set: set[str] = set()
    for rel, syms in sorted(allowlisted_symbols.items()):
        if not rel.endswith("Policy.swift"):
            errors.append(f"unwired_policy_symbols entry is not a *Policy.swift file: {rel}")
        elif rel not in wired_policies:
            errors.append(
                f"unwired_policy_symbols entry references an unwired or missing policy file: {rel}"
            )
        if not isinstance(syms, list) or not syms:
            errors.append(
                f"unwired_policy_symbols entry for {rel} must be a non-empty list of symbol names."
            )
            continue
        seen_in_file: set[str] = set()
        for sym in syms:
            if not isinstance(sym, str) or not sym.strip():
                errors.append(f"Invalid symbol name in unwired_policy_symbols for {rel}: {sym!r}")
                continue
            if sym in seen_in_file:
                errors.append(f"Duplicate symbol in unwired_policy_symbols for {rel}: {sym}")
                continue
            seen_in_file.add(sym)
            allowlisted_set.add(f"{rel}::{sym}")

    actual_set = _flatten_symbol_map(unwired_symbols_by_file)

    max_symbols = baseline_data.get("max_unwired_policy_symbols")
    if (
        not isinstance(max_symbols, int)
        or isinstance(max_symbols, bool)
        or max_symbols < 0
    ):
        errors.append(
            "baseline JSON must contain a non-negative integer 'max_unwired_policy_symbols' ceiling."
        )
    else:
        if len(allowlisted_set) > max_symbols:
            errors.append(
                f"Allowlisted unwired_policy_symbols count ({len(allowlisted_set)}) exceeds "
                f"max_unwired_policy_symbols ceiling ({max_symbols}). Wire symbols instead of growing the baseline."
            )
        elif len(allowlisted_set) < max_symbols:
            errors.append(
                f"max_unwired_policy_symbols ceiling ({max_symbols}) has slack above active "
                f"unwired_policy_symbols count ({len(allowlisted_set)}). Lower max_unwired_policy_symbols "
                f"to {len(allowlisted_set)} to lock the ratchet."
            )
        if len(actual_set) > max_symbols:
            errors.append(
                f"Unwired policy symbol count ({len(actual_set)}) exceeds "
                f"max_unwired_policy_symbols ceiling ({max_symbols})."
            )
        elif len(actual_set) < max_symbols:
            errors.append(
                f"max_unwired_policy_symbols ceiling ({max_symbols}) exceeds actual unwired "
                f"policy symbol count ({len(actual_set)}). Remove stale entries and lower "
                f"max_unwired_policy_symbols to {len(actual_set)}."
            )

    new_unwired = sorted(actual_set - allowlisted_set)
    stale_wired = sorted(allowlisted_set - actual_set)
    if new_unwired:
        errors.append(
            "Unwired policy symbols not in scripts/policy-reachability-baseline.json "
            "(wire them into a live non-policy caller in Linkpoint/):\n"
            + "\n".join(f"  - {entry}" for entry in new_unwired)
        )
    if stale_wired:
        errors.append(
            "Stale unwired_policy_symbols entries (symbols are now wired or removed; remove them from "
            "scripts/policy-reachability-baseline.json to advance the ratchet):\n"
            + "\n".join(f"  - {entry}" for entry in stale_wired)
        )

    return errors


def _is_preexisting_unwired_symbol_in_base(base_ref: str, entry: str) -> bool:
    """Return True iff `rel::qualified` was already declared and had zero non-policy callers at `base_ref`."""
    if "::" not in entry:
        return False
    rel, qualified = entry.split("::", 1)
    show_res = subprocess.run(
        ["git", "show", f"{base_ref}:{rel}"],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if show_res.returncode != 0:
        return False
    decls = dict(extract_policy_member_symbols(strip_comments_and_strings(show_res.stdout)))
    member_name = decls.get(qualified)
    if not member_name:
        return False
    grep_res = subprocess.run(
        ["git", "grep", "-l", "-w", "--", member_name, base_ref, "--", "Linkpoint/"],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if grep_res.returncode not in (0, 1):
        return False
    for line in grep_res.stdout.splitlines():
        if ":" not in line:
            continue
        matched_rel = line.split(":", 1)[1]
        if not matched_rel.endswith(".swift") or matched_rel.endswith("Policy.swift"):
            continue
        rel_parts = pathlib.Path(matched_rel).parts
        if any(part in EXCLUDED_DIRS for part in rel_parts):
            continue
        caller_res = subprocess.run(
            ["git", "show", f"{base_ref}:{matched_rel}"],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        if caller_res.returncode != 0:
            return False
        if member_name in set(IDENT_RE.findall(strip_comments_and_strings(caller_res.stdout))):
            return False
    return True


def check_no_new_baseline_entries(
    current_allowlisted: dict,
    current_max: int | None,
    base_ref: str,
    rel_manifest_path: str,
    current_unwired_symbols: dict | None = None,
    current_max_symbols: int | None = None,
) -> list[str]:
    """Forbid adding new unwired policy/symbol entries or raising ceilings relative to base_ref."""
    errors: list[str] = []
    res = subprocess.run(
        ["git", "show", f"{base_ref}:{rel_manifest_path}"],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode != 0:
        errors.append(
            f"Could not read {rel_manifest_path} at base ref '{base_ref}': "
            f"{res.stderr.strip() or 'git show failed'}"
        )
        return errors
    try:
        base_data = json.loads(res.stdout)
    except json.JSONDecodeError as exc:
        errors.append(f"Invalid base JSON in {base_ref}:{rel_manifest_path}: {exc}")
        return errors

    base_policies = base_data.get("unwired_policies")
    graduated_policies: set[str] = set()
    if isinstance(base_policies, dict):
        added = sorted(set(current_allowlisted.keys()) - set(base_policies.keys()))
        if added:
            errors.append(
                f"New allowlisted *Policy.swift entries forbidden relative to {base_ref} "
                f"(wire these policies into a live caller instead of expanding {rel_manifest_path}):\n"
                + "\n".join(f"  - {rel}" for rel in added)
            )
        graduated_policies = set(base_policies.keys()) - set(current_allowlisted.keys())
    base_max = base_data.get("max_unwired_policies")
    if (
        isinstance(base_max, int)
        and not isinstance(base_max, bool)
        and isinstance(current_max, int)
        and not isinstance(current_max, bool)
        and current_max > base_max
    ):
        errors.append(
            f"max_unwired_policies increased from {base_max} ({base_ref}) to {current_max}; "
            "ratchet may only stay equal or decrease."
        )

    base_symbols = base_data.get("unwired_policy_symbols")
    graduated_symbol_count = 0
    preexisting_base_symbol_count = 0
    if isinstance(base_symbols, dict) and isinstance(current_unwired_symbols, dict):
        added_symbols_all = _flatten_symbol_map(current_unwired_symbols) - _flatten_symbol_map(
            base_symbols
        )
        graduated_symbol_count = sum(
            1 for entry in added_symbols_all if entry.split("::", 1)[0] in graduated_policies
        )
        non_graduated_added = sorted(
            entry for entry in added_symbols_all if entry.split("::", 1)[0] not in graduated_policies
        )
        added_symbols: list[str] = []
        for entry in non_graduated_added:
            if _is_preexisting_unwired_symbol_in_base(base_ref, entry):
                preexisting_base_symbol_count += 1
            else:
                added_symbols.append(entry)
        if added_symbols:
            errors.append(
                f"New allowlisted unwired_policy_symbols entries forbidden relative to {base_ref} "
                f"(wire these policy symbols into a live caller instead of expanding {rel_manifest_path}):\n"
                + "\n".join(f"  - {entry}" for entry in added_symbols)
            )
    base_max_symbols = base_data.get("max_unwired_policy_symbols")
    allowed_symbol_offset = graduated_symbol_count + preexisting_base_symbol_count
    if (
        isinstance(base_max_symbols, int)
        and not isinstance(base_max_symbols, bool)
        and isinstance(current_max_symbols, int)
        and not isinstance(current_max_symbols, bool)
        and current_max_symbols > base_max_symbols + allowed_symbol_offset
    ):
        if allowed_symbol_offset > 0:
            errors.append(
                f"max_unwired_policy_symbols increased from {base_max_symbols} ({base_ref}) "
                f"+ {allowed_symbol_offset} graduated/pre-existing base policy symbol(s) "
                f"to {current_max_symbols}; ratchet may only stay equal or decrease."
            )
        else:
            errors.append(
                f"max_unwired_policy_symbols increased from {base_max_symbols} ({base_ref}) "
                f"to {current_max_symbols}; ratchet may only stay equal or decrease."
            )
    return errors


def check_cross_file_parity(
    allowlisted: dict,
    allowlist_path: pathlib.Path,
) -> list[str]:
    """Validate that unwired_policies matches *Policy.swift entries in reachability-allowlist.json."""
    errors: list[str] = []
    if not allowlist_path.is_file():
        errors.append(
            f"Missing companion allowlist manifest: {allowlist_path.relative_to(REPO_ROOT)}"
        )
        return errors
    try:
        allowlist_data = load_json_strict(
            allowlist_path.read_text(encoding="utf-8"),
            str(allowlist_path.relative_to(REPO_ROOT)),
        )
    except (json.JSONDecodeError, DuplicateJsonKeyError, ValueError) as exc:
        errors.append(str(exc))
        return errors

    deferred = allowlist_data.get("deferred_files")
    if not isinstance(deferred, dict):
        errors.append(
            f"{allowlist_path.relative_to(REPO_ROOT)} must contain a 'deferred_files' object."
        )
        return errors

    allowlist_policies = {k for k in deferred.keys() if k.endswith("Policy.swift")}
    baseline_policies = set(allowlisted.keys())

    only_in_allowlist = sorted(allowlist_policies - baseline_policies)
    only_in_baseline = sorted(baseline_policies - allowlist_policies)
    if only_in_allowlist:
        errors.append(
            "Cross-file parity mismatch: *Policy.swift files in reachability-allowlist.json "
            "missing from policy-reachability-baseline.json:\n"
            + "\n".join(f"  - {rel}" for rel in only_in_allowlist)
        )
    if only_in_baseline:
        errors.append(
            "Cross-file parity mismatch: *Policy.swift files in policy-reachability-baseline.json "
            "missing from reachability-allowlist.json:\n"
            + "\n".join(f"  - {rel}" for rel in only_in_baseline)
        )
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--print-unwired",
        action="store_true",
        help="Print all unwired *Policy.swift files and exit 0.",
    )
    parser.add_argument(
        "--print-unwired-symbols",
        action="store_true",
        help="Print all unwired policy member symbols in wired *Policy.swift files and exit 0.",
    )
    parser.add_argument(
        "--base-ref",
        default=None,
        help="Git ref to diff against to forbid adding new allowlisted policies.",
    )
    parser.add_argument(
        "--no-base-diff",
        action="store_true",
        help="Disable automatic GITHUB_BASE_REF diffing.",
    )
    args = parser.parse_args()

    (
        all_policies,
        wired,
        unwired,
        dead_islands,
        all_symbols_by_file,
        unwired_symbols_by_file,
        stripped_by_file,
    ) = compute_policy_reachability_details()

    if args.print_unwired:
        print(
            f"Policies: {len(wired)}/{len(all_policies)} wired "
            f"({len(unwired)} unwired, {len(dead_islands)} dead islands)"
        )
        for rel in sorted(unwired):
            tag = "dead-island" if rel in dead_islands else "zero-caller"
            print(f"  [{tag}] {rel}")
        return 0

    if args.print_unwired_symbols:
        total_symbols = sum(len(syms) for syms in all_symbols_by_file.values())
        total_unwired = sum(len(syms) for syms in unwired_symbols_by_file.values())
        print(
            f"Policy symbols: {total_symbols - total_unwired}/{total_symbols} wired "
            f"({total_unwired} unwired across {len(unwired_symbols_by_file)} wired policy files)"
        )
        for rel, syms in sorted(unwired_symbols_by_file.items()):
            for sym in syms:
                print(f"  {rel}::{sym}")
        return 0

    if not BASELINE_PATH.is_file():
        print(
            f"ERROR: Missing baseline file: {BASELINE_PATH.relative_to(REPO_ROOT)}",
            file=sys.stderr,
        )
        return 1

    try:
        baseline_data = load_json_strict(
            BASELINE_PATH.read_text(encoding="utf-8"),
            str(BASELINE_PATH.relative_to(REPO_ROOT)),
        )
    except (json.JSONDecodeError, DuplicateJsonKeyError, ValueError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    allowlisted = baseline_data.get("unwired_policies")
    if not isinstance(allowlisted, dict):
        print(
            "ERROR: baseline JSON must contain an 'unwired_policies' object.",
            file=sys.stderr,
        )
        return 1

    errors: list[str] = []

    max_unwired = baseline_data.get("max_unwired_policies")
    if (
        not isinstance(max_unwired, int)
        or isinstance(max_unwired, bool)
        or max_unwired < 0
    ):
        errors.append(
            "baseline JSON must contain a non-negative integer 'max_unwired_policies' ceiling."
        )
    else:
        if len(allowlisted) > max_unwired:
            errors.append(
                f"Allowlisted unwired_policies count ({len(allowlisted)}) exceeds "
                f"max_unwired_policies ceiling ({max_unwired}). Wire policies instead of growing the baseline."
            )
        elif len(allowlisted) < max_unwired:
            errors.append(
                f"max_unwired_policies ceiling ({max_unwired}) has slack above active "
                f"unwired_policies count ({len(allowlisted)}). Lower max_unwired_policies to {len(allowlisted)} "
                "to lock the ratchet."
            )
        if len(unwired) > max_unwired:
            errors.append(
                f"Unwired *Policy.swift count ({len(unwired)}) exceeds "
                f"max_unwired_policies ceiling ({max_unwired})."
            )
        elif len(unwired) < max_unwired:
            errors.append(
                f"max_unwired_policies ceiling ({max_unwired}) exceeds actual unwired "
                f"policy count ({len(unwired)}). Remove stale entries and lower max_unwired_policies "
                f"to {len(unwired)}."
            )

    for rel, meta in sorted(allowlisted.items()):
        if not rel.endswith("Policy.swift"):
            errors.append(f"Baseline entry is not a *Policy.swift file: {rel}")
        if not isinstance(meta, dict):
            errors.append(f"Invalid metadata object for baseline policy: {rel}")
            continue
        for field in ("disposition", "kind", "reason"):
            val = meta.get(field)
            if not isinstance(val, str) or not val.strip():
                errors.append(f"Missing/empty '{field}' for baseline policy: {rel}")

    allowlisted_set = set(allowlisted.keys())

    new_unwired = sorted(unwired - allowlisted_set)
    stale_wired = sorted(allowlisted_set & wired)
    stale_missing = sorted(allowlisted_set - all_policies)

    if new_unwired:
        errors.append(
            "Unwired *Policy.swift files not in scripts/policy-reachability-baseline.json "
            "(wire them into a live caller in Linkpoint/):\n"
            + "\n".join(f"  - {rel}" for rel in new_unwired)
        )
    if stale_wired:
        errors.append(
            "Stale baseline entries (policies are now wired; remove them from "
            "scripts/policy-reachability-baseline.json to advance the ratchet):\n"
            + "\n".join(f"  - {rel}" for rel in stale_wired)
        )
    if stale_missing:
        errors.append(
            "Stale baseline entries (policy files no longer exist; remove them from "
            "scripts/policy-reachability-baseline.json):\n"
            + "\n".join(f"  - {rel}" for rel in stale_missing)
        )

    checked_required_symbols, symbol_errors = check_required_policy_symbols(
        baseline_data.get("required_policy_symbols"),
        stripped_by_file,
    )
    errors.extend(symbol_errors)

    errors.extend(
        validate_unwired_policy_symbols(
            baseline_data,
            wired,
            unwired_symbols_by_file,
        )
    )

    errors.extend(check_cross_file_parity(allowlisted, ALLOWLIST_PATH))

    max_unwired_symbols = baseline_data.get("max_unwired_policy_symbols")
    allowlisted_symbols = baseline_data.get("unwired_policy_symbols")
    base_ref, _ = resolve_base_ref(args.base_ref, args.no_base_diff)
    if base_ref:
        errors.extend(
            check_no_new_baseline_entries(
                allowlisted,
                max_unwired if isinstance(max_unwired, int) and not isinstance(max_unwired, bool) else None,
                base_ref,
                BASELINE_PATH.relative_to(REPO_ROOT).as_posix(),
                current_unwired_symbols=allowlisted_symbols if isinstance(allowlisted_symbols, dict) else None,
                current_max_symbols=(
                    max_unwired_symbols
                    if isinstance(max_unwired_symbols, int) and not isinstance(max_unwired_symbols, bool)
                    else None
                ),
            )
        )

    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1

    total_symbols = sum(len(syms) for syms in all_symbols_by_file.values())
    total_unwired_symbols = sum(len(syms) for syms in unwired_symbols_by_file.values())
    print(
        f"OK: policy reachability {len(wired)}/{len(all_policies)} *Policy.swift files wired "
        f"({len(unwired)}/{max_unwired} allowlisted in baseline, {len(dead_islands)} dead islands, "
        f"{checked_required_symbols} required helpers verified); "
        f"symbols {total_symbols - total_unwired_symbols}/{total_symbols} wired "
        f"({total_unwired_symbols}/{max_unwired_symbols} allowlisted)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
