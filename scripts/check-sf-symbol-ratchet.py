#!/usr/bin/env python3
"""SF Symbol baseline ratchet guardrail for Linkpoint-Apple.

Scans Linkpoint/**/*.swift (excluding Linkpoint/CanonicalIcon.swift and any
configured excluded_files) for ad-hoc SF Symbol literals in SwiftUI calls
matching `(?:systemName|systemImage)\\s*:\\s*"([^"]+)"`.

Enforces that the unique ad-hoc SF Symbol count never exceeds the ceiling
recorded in `scripts/sf-symbol-baseline.json` (initial baseline: 279).

Runnable on Linux and macOS with Python 3 only (no Xcode required).
"""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys

SF_SYMBOL_RE = re.compile(r'(?:systemName|systemImage)\s*:\s*"([^"]+)"')


def scan_adhoc_sf_symbols(
    repo_root: pathlib.Path, excluded_files: set[str] | None = None
) -> tuple[set[str], set[str]]:
    """Return (unique_symbols, matching_relative_paths)."""
    excluded = excluded_files or set()
    linkpoint_dir = repo_root / "Linkpoint"
    symbols: set[str] = set()
    files: set[str] = set()

    if not linkpoint_dir.is_dir():
        return symbols, files

    for swift_file in sorted(linkpoint_dir.rglob("*.swift")):
        rel = swift_file.relative_to(repo_root).as_posix()
        if rel in excluded or "Frameworks" in swift_file.parts:
            continue
        text = swift_file.read_text(encoding="utf-8", errors="replace")
        matches = SF_SYMBOL_RE.findall(text)
        if matches:
            files.add(rel)
            symbols.update(matches)

    return symbols, files


def check_ratchet(
    repo_root: pathlib.Path, baseline_path: pathlib.Path
) -> tuple[bool, str]:
    if not baseline_path.is_file():
        return False, f"FAIL: SF Symbol baseline file not found: {baseline_path}"

    baseline = json.loads(baseline_path.read_text(encoding="utf-8"))
    ceiling = baseline.get("max_unique_adhoc_sf_symbols")
    if not isinstance(ceiling, int) or ceiling < 0:
        return (
            False,
            f"FAIL: invalid max_unique_adhoc_sf_symbols in {baseline_path}: {ceiling!r}",
        )

    excluded = set(baseline.get("excluded_files", []))
    symbols, files = scan_adhoc_sf_symbols(repo_root, excluded)
    count = len(symbols)

    if count > ceiling:
        return (
            False,
            f"FAIL: ad-hoc SF Symbol count regressed to {count} across {len(files)} files "
            f"(ceiling: {ceiling}). Route new icons through Linkpoint/CanonicalIcon.swift "
            f"and linkpoint-design/docs/icon-registry.v1.json.",
        )

    return (
        True,
        f"OK: {count} unique ad-hoc SF Symbols across {len(files)} files (ceiling: {ceiling}).",
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Enforce SF Symbol baseline ratchet.")
    parser.add_argument(
        "--repo-root",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parent.parent,
    )
    parser.add_argument(
        "--baseline",
        type=pathlib.Path,
        default=None,
    )
    args = parser.parse_args(argv)
    repo_root = args.repo_root.resolve()
    baseline_path = (
        args.baseline.resolve()
        if args.baseline
        else repo_root / "scripts" / "sf-symbol-baseline.json"
    )

    ok, message = check_ratchet(repo_root, baseline_path)
    stream = sys.stdout if ok else sys.stderr
    print(message, file=stream)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
