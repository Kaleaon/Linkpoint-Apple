#!/usr/bin/env python3
"""Fail-closed, zero-slack, downward-only per-file ceiling ratchet for hardcoded
SwiftUI geometry literals (`cornerRadius:`, `spacing:`, `.padding(...)`) under
`Linkpoint/`.

Mirrors the exact patterns and exclusions enforced by
`LinkpointTests/ThemedSurfaceTypographyTests.swift` so Linux CI catches geometry
regressions and enforces downward-only wave burn-down without requiring Xcode.

Usage:
    python3 scripts/check-geometry-literals.py
    python3 scripts/check-geometry-literals.py --previous-ceilings <merge-base-file>
    python3 scripts/check-geometry-literals.py --write-baseline
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

CEILINGS_REL_PATH = Path("scripts/geometry-literal-ceilings.txt")
XCTEST_REL_PATH = Path("LinkpointTests/ThemedSurfaceTypographyTests.swift")
OPT_OUT_MARKER = "linkpoint-theme-opt-out:"

EXCLUDED_FILES = frozenset(
    {
        "Linkpoint/Theme.swift",
        "Linkpoint/Palettes.swift",
        "Linkpoint/UiFontScale.swift",
    }
)

CORNER_PATTERN = re.compile(r"\bcornerRadius\s*:\s*\d+(?:\.\d+)?\b")
SPACING_PATTERN = re.compile(r"\bspacing\s*:\s*\d+(?:\.\d+)?\b")
PADDING_PATTERN = re.compile(r"\.padding\s*\(\s*(?:[^()\n]*,\s*)?\d+(?:\.\d+)?\s*\)")
RAW_CARD_SURFACE_RADIUS_PATTERN = re.compile(
    r"\.linkpointCardSurface\s*\(\s*cornerRadius\s*:\s*\d+(?:\.\d+)?\s*\)"
)
SPACING_UNIT_CLAMP_PATTERN = re.compile(
    r"max\s*\(\s*(?:theme\.)?layout\.spacingUnit\s*,\s*\d+(?:\.\d+)?\s*\)"
)

XCTEST_TABLE_RE = re.compile(
    r"private\s+static\s+let\s+geometryLiteralCeilings\s*:\s*\[String\s*:\s*Int\]\s*=\s*\[(.*?)\n\s*\]",
    re.DOTALL,
)
XCTEST_ENTRY_RE = re.compile(r'"([^"]+)"\s*:\s*(\d+)')

HEADER_COMMENT = """# Fail-closed, zero-slack, downward-only per-file ceiling ratchet for hardcoded
# SwiftUI geometry literals (`cornerRadius:`, `spacing:`, `.padding(...)`) under
# Linkpoint/.
#
# Enforced by scripts/check-geometry-literals.py (pass --previous-ceilings
# <merge-base copy> in CI to reject new entries and raised ceilings as upward
# re-baselines; a missing ratchet file or unreadable --previous-ceilings file
# fails closed).
#
# Rules:
#   * Do NOT add new files or raise ceilings here. Use semantic geometry helpers
#     (`theme.spacing(...)`, `.linkpointPadding(...)`, `.linkpointCornerClip(...)`,
#     `.linkpointCardSurface(...)`) instead.
#   * Ceilings must equal the actual geometry literal count exactly: when a
#     file's count drops, lower its ceiling in the same change (and mirror the
#     update in LinkpointTests/ThemedSurfaceTypographyTests.swift); when it
#     reaches zero, remove the entry.
#   * Entries must be sorted lexicographically with no duplicates.
#
# Format: <repo-relative-path> <max_geometry_literals>
"""


def scan_swift_file(path: Path) -> tuple[int, list[str]]:
    """Return (geometry_literal_count, direct_violation_messages) for a Swift file."""
    count = 0
    direct_violations: list[str] = []
    file_name = path.name

    for line_no, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        trimmed = line.strip()
        if trimmed.startswith("//") or OPT_OUT_MARKER in line:
            continue
        if RAW_CARD_SURFACE_RADIUS_PATTERN.search(line):
            direct_violations.append(
                f"Linkpoint/{file_name}:{line_no}: raw numeric .linkpointCardSurface(cornerRadius:) override ({trimmed})"
            )
        if SPACING_UNIT_CLAMP_PATTERN.search(line):
            direct_violations.append(
                f"Linkpoint/{file_name}:{line_no}: clamped layout.spacingUnit ({trimmed})"
            )
        count += (
            len(CORNER_PATTERN.findall(line))
            + len(SPACING_PATTERN.findall(line))
            + len(PADDING_PATTERN.findall(line))
        )

    return count, direct_violations


def scan_repo(repo_root: Path) -> tuple[dict[str, int], list[str]]:
    """Scan Linkpoint/*.swift and return (counts_by_rel_path, direct_violations)."""
    source_dir = repo_root / "Linkpoint"
    if not source_dir.is_dir():
        return {}, []

    counts: dict[str, int] = {}
    direct_violations: list[str] = []

    for swift_file in sorted(source_dir.glob("*.swift")):
        rel = swift_file.relative_to(repo_root).as_posix()
        if rel in EXCLUDED_FILES:
            continue
        count, file_violations = scan_swift_file(swift_file)
        direct_violations.extend(file_violations)
        if count > 0:
            counts[rel] = count

    return counts, direct_violations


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


def parse_xctest_ceilings(xctest_path: Path) -> dict[str, int] | None:
    if not xctest_path.is_file():
        return None
    text = xctest_path.read_text(encoding="utf-8")
    match = XCTEST_TABLE_RE.search(text)
    if not match:
        return None
    entries: dict[str, int] = {}
    for entry_match in XCTEST_ENTRY_RE.finditer(match.group(1)):
        entries[f"Linkpoint/{entry_match.group(1)}"] = int(entry_match.group(2))
    return entries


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

    actual, direct_violations = scan_repo(repo_root)
    errors.extend(direct_violations)

    if not parse_errors:
        for rel_path, count in sorted(actual.items()):
            if rel_path not in ceilings:
                errors.append(
                    f"{rel_path}: found {count} hardcoded geometry literal(s) in unlisted file "
                    f"— use theme.spacing(...), .linkpointPadding(...), or .linkpointCornerClip(...) instead."
                )
            else:
                ceiling = ceilings[rel_path]
                if count > ceiling:
                    errors.append(
                        f"{rel_path}: geometry literal count {count} exceeds ceiling {ceiling} "
                        f"— migrate to LinkpointSpacingRole / LinkpointCornerRole helpers."
                    )
                elif count < ceiling:
                    errors.append(
                        f"{rel_path}: ceiling {ceiling} has slack (actual count is {count}) "
                        f"— tighten {CEILINGS_REL_PATH} to {count}."
                    )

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

        if previous is not None:
            for rel_path, ceiling in sorted(ceilings.items()):
                if rel_path not in previous:
                    errors.append(
                        f"{rel_path}: cannot add new ceiling entry ({ceiling}) relative to base ref "
                        f"— migrate to semantic geometry helpers instead."
                    )
                elif ceiling > previous[rel_path]:
                    errors.append(
                        f"{rel_path}: cannot raise ceiling from {previous[rel_path]} to {ceiling} "
                        f"relative to base ref — ceilings only move down."
                    )

        xctest_ceilings = parse_xctest_ceilings(repo_root / XCTEST_REL_PATH)
        if xctest_ceilings is not None and xctest_ceilings != ceilings:
            for rel_path in sorted(set(xctest_ceilings) | set(ceilings)):
                c_txt = ceilings.get(rel_path, 0)
                c_xc = xctest_ceilings.get(rel_path, 0)
                if c_txt != c_xc:
                    errors.append(
                        f"{rel_path}: ceiling mismatch between {CEILINGS_REL_PATH} ({c_txt}) "
                        f"and {XCTEST_REL_PATH} ({c_xc}) — keep both ratchet tables in lockstep."
                    )

    total_literals = sum(actual.values())
    return errors, len(actual), total_literals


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
        help="Write the current per-file geometry literal counts to the ceilings file.",
    )
    args = parser.parse_args(argv)

    repo_root = args.repo_root.resolve()
    ceilings_path = args.ceilings if args.ceilings is not None else repo_root / CEILINGS_REL_PATH

    if args.write_baseline:
        counts, _ = scan_repo(repo_root)
        ceilings_path.parent.mkdir(parents=True, exist_ok=True)
        ceilings_path.write_text(render_ceilings(counts), encoding="utf-8")
        print(
            f"Wrote {ceilings_path} ({len(counts)} files, {sum(counts.values())} geometry literals)."
        )
        return 0

    errors, file_count, total_literals = check_ratchet(
        repo_root=repo_root,
        ceilings_path=ceilings_path,
        previous_ceilings_path=args.previous_ceilings,
    )
    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(
        f"OK: geometry literal ratchet passed "
        f"({file_count} legacy files, {total_literals} geometry literals, 0 regressions)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
