#!/usr/bin/env python3
"""Verify Swift file reachability from Linkpoint/LinkpointApp.swift.

Performs comment-stripped breadth-first search (BFS) over non-private Swift
declarations in Linkpoint/ starting from Linkpoint/LinkpointApp.swift, and
validates every unreachable file against scripts/reachability-allowlist.json.

Exit status:
  0 — all unreachable files are allowlisted with owner_wave + dependency tags,
      and the allowlist has no stale or missing entries.
  1 — one or more unallowlisted unreachable files, invalid allowlist entries,
      or stale allowlist entries were found.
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
ENTRY_FILE = "Linkpoint/LinkpointApp.swift"
ALLOWLIST_PATH = REPO_ROOT / "scripts" / "reachability-allowlist.json"
POLICY_BASELINE_PATH = REPO_ROOT / "scripts" / "policy-reachability-baseline.json"

EXCLUDED_DIRS = {"Linkpoint.xcodeproj", "Frameworks", "Materials"}

ALLOWED_REASON_CATEGORIES = {
    "ffi_blocked",
    "ui_wiring_pending",
    "test_contract",
}

TYPE_DECL_RE = re.compile(
    r"(?m)^[ \t]*(?:(?:public|internal|open|final|indirect|nonisolated|@MainActor|@Observable)\s+)*"
    r"(?:struct|class|enum|protocol|actor|typealias)\s+([A-Za-z_][A-Za-z0-9_]*)\b"
)

TOP_LEVEL_VALUE_OR_FUNC_RE = re.compile(
    r"(?m)^[ \t]*(?:(?:public|internal|open|nonisolated|@MainActor)\s+)*"
    r"(?:func|let|var)\s+([A-Za-z_][A-Za-z0-9_]*)\b"
)

IDENT_RE = re.compile(r"\b[A-Za-z_][A-Za-z0-9_]*\b")


def strip_comments_and_strings(source: str) -> str:
    """Strip Swift // and nested /* ... */ comments while respecting strings."""
    out: list[str] = []
    i = 0
    n = len(source)
    block_depth = 0

    while i < n:
        ch = source[i]
        nxt = source[i + 1] if i + 1 < n else ""

        if block_depth > 0:
            if ch == "/" and nxt == "*":
                block_depth += 1
                i += 2
            elif ch == "*" and nxt == "/":
                block_depth -= 1
                out.append(" ")
                i += 2
            elif ch == "\n":
                out.append("\n")
                i += 1
            else:
                i += 1
            continue

        # Line comment
        if ch == "/" and nxt == "/":
            i += 2
            while i < n and source[i] != "\n":
                i += 1
            continue

        # Block comment start
        if ch == "/" and nxt == "*":
            block_depth = 1
            i += 2
            continue

        # Multi-line string literal """..."""
        if source.startswith('"""', i):
            out.append(" ")
            i += 3
            while i < n and not source.startswith('"""', i):
                if source[i] == "\\" and i + 1 < n:
                    i += 2
                else:
                    if source[i] == "\n":
                        out.append("\n")
                    i += 1
            if i < n:
                i += 3
            continue

        # Single-line string literal "..."
        if ch == '"':
            out.append(" ")
            i += 1
            while i < n and source[i] != '"' and source[i] != "\n":
                if source[i] == "\\" and i + 1 < n:
                    i += 2
                else:
                    i += 1
            if i < n and source[i] == '"':
                i += 1
            continue

        out.append(ch)
        i += 1

    return "".join(out)


def extract_top_level_symbols(stripped: str) -> set[str]:
    """Extract non-private type names, top-level funcs/vars/lets, and
    non-private extension members (e.g. SwiftUI View / EnvironmentValues helpers)."""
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


def discover_swift_files() -> list[pathlib.Path]:
    files: list[pathlib.Path] = []
    for path in sorted(LINKPOINT_DIR.rglob("*.swift")):
        rel_parts = path.relative_to(LINKPOINT_DIR).parts
        if any(part in EXCLUDED_DIRS for part in rel_parts):
            continue
        files.append(path)
    return files


def compute_reachability() -> tuple[set[str], set[str], list[str]]:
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

    if ENTRY_FILE not in stripped_by_file:
        raise RuntimeError(f"Entry file not found: {ENTRY_FILE}")

    reached: set[str] = {ENTRY_FILE}
    queue: deque[str] = deque([ENTRY_FILE])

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

    all_set = set(rel_paths)
    unreachable = all_set - reached
    return reached, unreachable, rel_paths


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


def check_no_new_allowlist_entries(
    current_deferred: dict,
    current_max: int | None,
    base_ref: str,
    rel_manifest_path: str,
) -> list[str]:
    """Forbid adding new entries or raising max_deferred_files relative to base_ref."""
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

    base_deferred = base_data.get("deferred_files")
    if isinstance(base_deferred, dict):
        added = sorted(set(current_deferred.keys()) - set(base_deferred.keys()))
        if added:
            errors.append(
                f"New allowlist entries forbidden relative to {base_ref} "
                f"(wire these files instead of adding to {rel_manifest_path}):\n"
                + "\n".join(f"  - {rel}" for rel in added)
            )
    base_max = base_data.get("max_deferred_files")
    if (
        isinstance(base_max, int)
        and not isinstance(base_max, bool)
        and isinstance(current_max, int)
        and not isinstance(current_max, bool)
        and current_max > base_max
    ):
        errors.append(
            f"max_deferred_files increased from {base_max} ({base_ref}) to {current_max}; "
            "ratchet may only stay equal or decrease."
        )
    return errors


def check_cross_file_parity(
    deferred: dict,
    baseline_path: pathlib.Path,
) -> list[str]:
    """Validate that *Policy.swift entries match scripts/policy-reachability-baseline.json."""
    errors: list[str] = []
    if not baseline_path.is_file():
        errors.append(
            f"Missing companion baseline manifest: {baseline_path.relative_to(REPO_ROOT)}"
        )
        return errors
    try:
        baseline_data = load_json_strict(
            baseline_path.read_text(encoding="utf-8"),
            str(baseline_path.relative_to(REPO_ROOT)),
        )
    except (json.JSONDecodeError, DuplicateJsonKeyError, ValueError) as exc:
        errors.append(str(exc))
        return errors

    unwired_policies = baseline_data.get("unwired_policies")
    if not isinstance(unwired_policies, dict):
        errors.append(
            f"{baseline_path.relative_to(REPO_ROOT)} must contain an 'unwired_policies' object."
        )
        return errors

    allowlist_policies = {k for k in deferred.keys() if k.endswith("Policy.swift")}
    baseline_policies = set(unwired_policies.keys())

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
        "--print-unreachable",
        action="store_true",
        help="Print all unreachable Swift files and exit 0.",
    )
    parser.add_argument(
        "--base-ref",
        default=None,
        help="Git ref to diff against to forbid adding new allowlist entries.",
    )
    parser.add_argument(
        "--no-base-diff",
        action="store_true",
        help="Disable automatic GITHUB_BASE_REF diffing.",
    )
    args = parser.parse_args()

    reached, unreachable, all_files = compute_reachability()

    if args.print_unreachable:
        print(
            f"Reached: {len(reached)}/{len(all_files)} "
            f"(Unreachable: {len(unreachable)})"
        )
        for rel in sorted(unreachable):
            print(rel)
        return 0

    if not ALLOWLIST_PATH.is_file():
        print(
            f"ERROR: Missing allowlist file: {ALLOWLIST_PATH.relative_to(REPO_ROOT)}",
            file=sys.stderr,
        )
        return 1

    try:
        allowlist_data = load_json_strict(
            ALLOWLIST_PATH.read_text(encoding="utf-8"),
            str(ALLOWLIST_PATH.relative_to(REPO_ROOT)),
        )
    except (json.JSONDecodeError, DuplicateJsonKeyError, ValueError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    deferred = allowlist_data.get("deferred_files")
    if not isinstance(deferred, dict):
        print(
            "ERROR: allowlist JSON must contain a 'deferred_files' object.",
            file=sys.stderr,
        )
        return 1

    errors: list[str] = []

    max_deferred = allowlist_data.get("max_deferred_files")
    if (
        not isinstance(max_deferred, int)
        or isinstance(max_deferred, bool)
        or max_deferred < 0
    ):
        errors.append(
            "allowlist JSON must contain a non-negative integer 'max_deferred_files' ceiling."
        )
    else:
        if len(deferred) > max_deferred:
            errors.append(
                f"Allowlisted deferred_files count ({len(deferred)}) exceeds "
                f"max_deferred_files ceiling ({max_deferred}). Wire files instead of growing the allowlist."
            )
        elif len(deferred) < max_deferred:
            errors.append(
                f"max_deferred_files ceiling ({max_deferred}) has slack above active "
                f"deferred_files count ({len(deferred)}). Lower max_deferred_files to {len(deferred)} "
                "to lock the ratchet."
            )
        if len(unreachable) > max_deferred:
            errors.append(
                f"Unreachable Swift file count ({len(unreachable)}) exceeds "
                f"max_deferred_files ceiling ({max_deferred})."
            )
        elif len(unreachable) < max_deferred:
            errors.append(
                f"max_deferred_files ceiling ({max_deferred}) exceeds actual unreachable "
                f"file count ({len(unreachable)}). Remove stale entries and lower max_deferred_files "
                f"to {len(unreachable)}."
            )

    for rel, meta in sorted(deferred.items()):
        if not isinstance(meta, dict):
            errors.append(f"Invalid metadata object for allowlisted file: {rel}")
            continue
        owner_wave = meta.get("owner_wave")
        dependency = meta.get("dependency")
        reason_category = meta.get("reason_category")
        if not isinstance(owner_wave, str) or not owner_wave.strip():
            errors.append(f"Missing/empty 'owner_wave' for allowlisted file: {rel}")
        if not isinstance(dependency, str) or not dependency.strip():
            errors.append(f"Missing/empty 'dependency' for allowlisted file: {rel}")
        if (
            not isinstance(reason_category, str)
            or reason_category not in ALLOWED_REASON_CATEGORIES
        ):
            allowed_list = ", ".join(sorted(ALLOWED_REASON_CATEGORIES))
            errors.append(
                f"Missing/invalid 'reason_category' for allowlisted file {rel} "
                f"(expected one of: {allowed_list})"
            )

    allowlisted_set = set(deferred.keys())
    all_set = set(all_files)

    unallowlisted = sorted(unreachable - allowlisted_set)
    stale_reached = sorted(allowlisted_set & reached)
    stale_missing = sorted(allowlisted_set - all_set)

    if unallowlisted:
        errors.append(
            "Unreachable Swift files not in scripts/reachability-allowlist.json:\n"
            + "\n".join(f"  - {rel}" for rel in unallowlisted)
        )
    if stale_reached:
        errors.append(
            "Stale allowlist entries (files are now reachable from LinkpointApp.swift; remove them):\n"
            + "\n".join(f"  - {rel}" for rel in stale_reached)
        )
    if stale_missing:
        errors.append(
            "Stale allowlist entries (files no longer exist; remove them):\n"
            + "\n".join(f"  - {rel}" for rel in stale_missing)
        )

    errors.extend(check_cross_file_parity(deferred, POLICY_BASELINE_PATH))

    base_ref, _ = resolve_base_ref(args.base_ref, args.no_base_diff)
    if base_ref:
        errors.extend(
            check_no_new_allowlist_entries(
                deferred,
                max_deferred if isinstance(max_deferred, int) and not isinstance(max_deferred, bool) else None,
                base_ref,
                ALLOWLIST_PATH.relative_to(REPO_ROOT).as_posix(),
            )
        )

    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1

    print(
        f"OK: reachability {len(reached)}/{len(all_files)} Swift files reached "
        f"from {ENTRY_FILE} ({len(unreachable)}/{max_deferred} allowlisted deferred)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
