#!/usr/bin/env python3
"""Fail-closed, zero-slack, downward-only per-file ceiling ratchet for hardcoded
SF Symbol literals (`systemImage: "..."` / `Image(systemName: "...")`) under
`Linkpoint/`.

New SwiftUI views and migrated Wave-1 views (`Linkpoint/WorldToolsMenu.swift`,
`Linkpoint/WorldCockpit.swift`) must use canonical `LinkpointIcons.<Category>.<icon>`
entries generated from `docs/design-tokens/icon-registry.v1.json`.

Usage:
    python3 scripts/check-raw-system-images.py
    python3 scripts/check-raw-system-images.py --previous-ceilings <merge-base-file>
    python3 scripts/check-raw-system-images.py --write-baseline
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

CEILINGS_REL_PATH = Path("scripts/raw-system-image-ceilings.txt")
EXCLUDED_FILES = frozenset(
    {
        "Linkpoint/LinkpointIcons.swift",
        "Linkpoint/DirectionalIcon.swift",
    }
)

RAW_SYSTEM_IMAGE_RE = re.compile(
    r"""(?:\bsystemImage\s*:\s*"[^"]+"|\bImage\s*\(\s*systemName\s*:\s*"[^"]+")"""
)

HEADER_COMMENT = """# Fail-closed, zero-slack, downward-only per-file ceiling ratchet for hardcoded
# SF Symbol literals (`systemImage: "..."` / `Image(systemName: "...")`) under
# Linkpoint/.
#
# Enforced by scripts/check-raw-system-images.py (pass --previous-ceilings
# <merge-base copy> in CI to reject new entries and raised ceilings as upward
# re-baselines; a missing ratchet file or unreadable --previous-ceilings file
# fails closed).
#
# Rules:
#   * Do NOT add new files or raise ceilings here. Use generated
#     LinkpointIcons.<Category>.<icon> entries from Linkpoint/LinkpointIcons.swift
#     (generated via scripts/generate-linkpoint-icons.py) instead.
#   * Ceilings must equal the actual raw SF Symbol literal count exactly: when a
#     file's count drops, lower its ceiling in the same change; when it reaches
#     zero, remove the entry.
#   * Entries must be sorted lexicographically with no duplicates.
#
# Format: <repo-relative-path> <max_raw_system_images>
"""


def strip_swift_comments(source: str) -> str:
    """Replace Swift // and nested /* ... */ comments with spaces while preserving
    string literals and line breaks."""
    out: list[str] = []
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
        elif in_string:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(source[i + 1])
                i += 2
                continue
            if ch == '"':
                in_string = False
            i += 1
        else:
            if ch == "/" and nxt == "/":
                out.append("  ")
                i += 2
                while i < n and source[i] != "\n":
                    out.append(" ")
                    i += 1
            elif ch == "/" and nxt == "*":
                block_depth = 1
                out.append("  ")
                i += 2
            elif ch == '"':
                in_string = True
                out.append(ch)
                i += 1
            else:
                out.append(ch)
                i += 1
    return "".join(out)


def count_raw_system_images(source: str) -> int:
    cleaned = strip_swift_comments(source)
    return len(RAW_SYSTEM_IMAGE_RE.findall(cleaned))


def scan_repo(repo_root: Path) -> dict[str, int]:
    """Return mapping of repo-relative Swift paths to raw systemImage literal counts (> 0)."""
    source_dir = repo_root / "Linkpoint"
    if not source_dir.is_dir():
        return {}
    counts: dict[str, int] = {}
    for swift_file in sorted(source_dir.rglob("*.swift")):
        rel = swift_file.relative_to(repo_root).as_posix()
        if rel in EXCLUDED_FILES:
            continue
        count = count_raw_system_images(swift_file.read_text(encoding="utf-8"))
        if count > 0:
            counts[rel] = count
    return counts


def parse_ceilings_file(path: Path, label: str) -> tuple[dict[str, int], list[str]]:
    errors: list[str] = []
    if not path.is_file():
        return {}, [f"Missing {label}: {path}"]
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError as exc:
        return {}, [f"Unable to read {label} ({path}): {exc}"]

    entries: dict[str, int] = {}
    ordered_keys: list[str] = []
    for line_no, raw_line in enumerate(lines, start=1):
        stripped = raw_line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        parts = stripped.split()
        if len(parts) != 2:
            errors.append(
                f"{label}:{line_no}: expected '<repo-relative-path> <positive-int>', got {raw_line!r}"
            )
            continue
        rel_path, count_str = parts
        try:
            count = int(count_str)
        except ValueError:
            errors.append(f"{label}:{line_no}: invalid integer ceiling {count_str!r} for {rel_path}")
            continue
        if count <= 0:
            errors.append(
                f"{label}:{line_no}: ceiling for {rel_path} must be > 0 (remove zero-count entries)"
            )
            continue
        if rel_path in entries:
            errors.append(f"{label}:{line_no}: duplicate entry for {rel_path}")
            continue
        entries[rel_path] = count
        ordered_keys.append(rel_path)

    if ordered_keys != sorted(ordered_keys):
        errors.append(f"{label}: entries must be sorted lexicographically")

    return entries, errors


def render_ceilings(counts: dict[str, int]) -> str:
    lines = [HEADER_COMMENT.rstrip("\n")]
    for rel_path in sorted(counts):
        lines.append(f"{rel_path} {counts[rel_path]}")
    return "\n".join(lines) + "\n"


def check_ratchet(
    repo_root: Path,
    ceilings_path: Path,
    previous_ceilings_path: Path | None = None,
) -> tuple[list[str], int, int]:
    errors: list[str] = []
    ceilings, parse_errors = parse_ceilings_file(ceilings_path, str(ceilings_path))
    errors.extend(parse_errors)

    previous: dict[str, int] | None = None
    if previous_ceilings_path is not None:
        previous, prev_errors = parse_ceilings_file(
            previous_ceilings_path, f"previous ceilings ({previous_ceilings_path})"
        )
        errors.extend(prev_errors)

    actual = scan_repo(repo_root)

    if not parse_errors:
        # Check every file with raw systemImage literals.
        for rel_path, count in sorted(actual.items()):
            if rel_path not in ceilings:
                errors.append(
                    f"{rel_path}: found {count} raw SF Symbol literal(s) (`systemImage:` / `Image(systemName:)`) "
                    f"in unlisted file — use LinkpointIcons.<Category>.<icon> instead."
                )
            else:
                ceiling = ceilings[rel_path]
                if count > ceiling:
                    errors.append(
                        f"{rel_path}: raw SF Symbol literal count {count} exceeds ceiling {ceiling} "
                        f"— migrate new icons to LinkpointIcons.<Category>.<icon>."
                    )
                elif count < ceiling:
                    errors.append(
                        f"{rel_path}: ceiling {ceiling} has slack (actual count is {count}) "
                        f"— tighten {CEILINGS_REL_PATH} to {count}."
                    )

        # Check stale entries (files that no longer exist or dropped to 0).
        for rel_path, ceiling in sorted(ceilings.items()):
            if rel_path in EXCLUDED_FILES:
                errors.append(f"{rel_path}: excluded file must not appear in {CEILINGS_REL_PATH}")
                continue
            if rel_path not in actual:
                if not (repo_root / rel_path).is_file():
                    errors.append(
                        f"{rel_path}: stale ceiling entry (file no longer exists) — remove from {CEILINGS_REL_PATH}."
                    )
                else:
                    errors.append(
                        f"{rel_path}: ceiling {ceiling} has slack (actual count is 0) "
                        f"— remove from {CEILINGS_REL_PATH}."
                    )

        # Downward-only base-ref ratchet.
        if previous is not None:
            for rel_path, ceiling in sorted(ceilings.items()):
                if rel_path not in previous:
                    errors.append(
                        f"{rel_path}: cannot add new ceiling entry ({ceiling}) relative to base ref "
                        f"— migrate to LinkpointIcons instead."
                    )
                elif ceiling > previous[rel_path]:
                    errors.append(
                        f"{rel_path}: cannot raise ceiling from {previous[rel_path]} to {ceiling} "
                        f"relative to base ref — migrate to LinkpointIcons instead."
                    )

    total_raw = sum(actual.values())
    return errors, len(actual), total_raw


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path(__file__).resolve().parent.parent,
        help="Repository root directory.",
    )
    parser.add_argument(
        "--ceilings",
        type=Path,
        default=None,
        help=f"Path to ceilings file (default: <repo-root>/{CEILINGS_REL_PATH}).",
    )
    parser.add_argument(
        "--previous-ceilings",
        type=Path,
        default=None,
        help="Optional merge-base ceilings file for downward-only PR ratchet enforcement.",
    )
    parser.add_argument(
        "--write-baseline",
        action="store_true",
        help="Write the current per-file raw SF Symbol counts to the ceilings file.",
    )
    args = parser.parse_args(argv)

    repo_root = args.repo_root.resolve()
    ceilings_path = args.ceilings if args.ceilings is not None else repo_root / CEILINGS_REL_PATH

    if args.write_baseline:
        counts = scan_repo(repo_root)
        ceilings_path.parent.mkdir(parents=True, exist_ok=True)
        ceilings_path.write_text(render_ceilings(counts), encoding="utf-8")
        print(
            f"Wrote {ceilings_path} ({len(counts)} files, {sum(counts.values())} raw SF Symbol literals)."
        )
        return 0

    errors, file_count, total_raw = check_ratchet(
        repo_root=repo_root,
        ceilings_path=ceilings_path,
        previous_ceilings_path=args.previous_ceilings,
    )
    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(
        f"OK: raw SF Symbol literal ratchet passed "
        f"({file_count} legacy files, {total_raw} raw literals, 0 regressions)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
