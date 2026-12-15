#!/usr/bin/env python3
"""CI ratchet preventing new Swift source-scraping checks (iOS).

Mirror cycle 603: translation of Android PR #776 (merge e8f0f2a6,
tools/ci/check_source_scraping_tests.py; macOS c602 0714be52,
Windows c601) to this repo's parameters. Android scans
app/src/test/kotlin for readText()/readLines() on .kt paths.
This repo has a separate LinkpointTests XCTest target beside
the Linkpoint app target, so the scan covers EVERY .swift
file in the repo (app, tests, any future target): a
test-dir-only scan would leave the app hole and an app-only
scan the test hole -- exactly the app-test hole in the
Android original. Baseline at cycle 603: 19 allowlisted
LinkpointTests scrapers, 421 scraping checks, zero app-target
scrapers (729 .swift files at parent 14d840cc; 62 disk-read
candidates fetched and analysed at that exact parent).

A file is a source scraper when it BOTH reads a file from disk
(String/Data/NSString contentsOf, FileHandle, FileManager
contents(atPath:)) AND references Swift source (a ".swift" path
or a pathExtension == "swift" check). In-memory seam policies
that take source strings as parameters are not scrapers: no disk
read, no ratchet entry.

Ceiling contract (defects in the Android original NOT copied):
  * No --write-allowlist / regenerate mode exists. Regenerating
    the allowlist from the current tree would turn any new
    scraper green by construction; entries are edited by hand,
    downward only.
  * No upward re-baseline: with --previous-allowlist <path>
    (e.g. the allowlist at the merge base), a new entry or a
    ceiling higher than the previous one is an error, even if
    the file's actual count matches the raised ceiling.
  * Ceilings never carry slack: actual < ceiling is an error
    demanding the ceiling be lowered to the actual count in the
    same change (auto-lower), and actual == 0 / file gone is a
    stale entry that must be removed. The ratchet only tightens.
  * Unlisted scrapers, duplicate, unsorted, or non-positive
    entries are errors (duplicate/drift honest, never merged).
  * Fail-closed: a missing allowlist, or a missing/unreadable
    --previous-allowlist, is an error, never a pass. CI must
    invoke this checker by its repo path so a missing checker
    also fails the step instead of silently skipping.

Usage: check_source_scraping_tests.py [--repo-root DIR]
       [--previous-allowlist FILE]
Exit 0 = within contract, 1 = violation, 2 = usage error.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ALLOWLIST_REL_PATH = Path("tools/ci/source_scraping_test_allowlist.txt")

READ_CALL_RE = re.compile(
    r"\b(?:String|Data|NSString)\s*\(\s*contentsOf(?:File)?\s*:"
    r"|\bFileHandle\s*\(\s*forReadingFrom\s*:"
    r"|\bcontents\s*\(\s*atPath\s*:"
    r"|\breadDataToEndOfFile\s*\("
)
SWIFT_SOURCE_REF_RE = re.compile(
    r'"[^"\n]*\.swift"'
    r'|pathExtension\s*==\s*"swift"'
    r'|hasSuffix\s*\(\s*"\.swift"\s*\)'
)
SCRAPING_CHECK_RE = re.compile(
    r"\b(?:String|Data|NSString)\s*\(\s*contentsOf(?:File)?\s*:"
    r"|\bFileHandle\s*\(\s*forReadingFrom\s*:"
    r"|\bcontents\s*\(\s*atPath\s*:"
    r"|\breadDataToEndOfFile\s*\("
    r"|\.(?:contains|hasPrefix|hasSuffix|range|components"
    r"|firstIndex|lastIndex)\s*\("
)

_SWIFT_TOKEN_RE = re.compile(
    r'"""[\s\S]*?"""'
    r'|"(?:\\.|[^"\\])*"'
    r"|//[^\n]*"
    r"|/\*[\s\S]*?\*/"
)


def strip_swift_comments(source: str) -> str:
    """Strip // and /* ... */ comments, preserving strings."""

    def _replace(match: re.Match[str]) -> str:
        token = match.group(0)
        if token.startswith('"'):
            return token
        return "\n" * token.count("\n")

    return _SWIFT_TOKEN_RE.sub(_replace, source)


def analyze_swift_file(path: Path) -> tuple[bool, int]:
    """Return (is_source_scraper, scraping_check_count)."""
    code = strip_swift_comments(
        path.read_text(encoding="utf-8", errors="replace"))
    if not READ_CALL_RE.search(code):
        return False, 0
    if not SWIFT_SOURCE_REF_RE.search(code):
        return False, 0
    return True, len(SCRAPING_CHECK_RE.findall(code))


def scan_repo(repo_root: Path) -> dict[str, int]:
    """Scan every .swift file in the repo (app + tests, no hole)."""
    scrapers: dict[str, int] = {}
    for swift_file in sorted(repo_root.rglob("*.swift")):
        if ".git" in swift_file.parts:
            continue
        is_scraper, count = analyze_swift_file(swift_file)
        if is_scraper:
            rel = swift_file.relative_to(repo_root).as_posix()
            scrapers[rel] = count
    return scrapers


def parse_allowlist(
        allowlist_path: Path) -> tuple[dict[str, int], list[str]]:
    errors: list[str] = []
    entries: dict[str, int] = {}
    ordered: list[str] = []
    if not allowlist_path.is_file():
        return entries, [
            f"allowlist '{ALLOWLIST_REL_PATH.as_posix()}' is missing."]
    for line_no, raw in enumerate(
            allowlist_path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) != 2:
            errors.append(
                f"{allowlist_path.name}:{line_no}: expected "
                f"'<path> <ceiling>', got {raw!r}")
            continue
        rel_path, raw_ceiling = parts
        if not raw_ceiling.isdigit() or int(raw_ceiling) <= 0:
            errors.append(
                f"{allowlist_path.name}:{line_no}: ceiling for "
                f"'{rel_path}' must be a positive integer, "
                f"got {raw_ceiling!r}")
            continue
        if rel_path in entries:
            errors.append(
                f"{allowlist_path.name}:{line_no}: duplicate "
                f"allowlist entry '{rel_path}'")
            continue
        entries[rel_path] = int(raw_ceiling)
        ordered.append(rel_path)
    if ordered != sorted(ordered):
        errors.append(
            f"{allowlist_path.name}: entries must be sorted.")
    return entries, errors


def verify_repo(repo_root: Path,
                previous: dict[str, int] | None) -> list[str]:
    errors: list[str] = []
    actual = scan_repo(repo_root)
    allowlist, format_errors = parse_allowlist(
        repo_root / ALLOWLIST_REL_PATH)
    errors.extend(format_errors)
    if format_errors and not allowlist:
        return errors

    # 1. Unlisted scrapers are new debt: reject.
    for rel_path in sorted(actual):
        if rel_path not in allowlist:
            errors.append(
                f"unlisted Swift source-scraping file "
                f"'{rel_path}' ({actual[rel_path]} scraping "
                f"checks). New checks must assert behaviour "
                f"(pure policy + XCTest), not read "
                f"production .swift source from disk.")

    # 2. Exact ceilings: over fails, slack must auto-lower,
    #    zero/gone is stale and must be removed.
    for rel_path, ceiling in sorted(allowlist.items()):
        count = actual.get(rel_path)
        if count is None:
            errors.append(
                f"stale allowlist entry '{rel_path}' (file no "
                f"longer scrapes .swift source or was removed). "
                f"Remove the entry; the ratchet only tightens.")
        elif count > ceiling:
            errors.append(
                f"allowlisted file '{rel_path}' increased "
                f"scraping checks from ceiling {ceiling} to "
                f"{count}. Do not add substring checks; write "
                f"behavioural assertions instead.")
        elif count < ceiling:
            errors.append(
                f"allowlisted file '{rel_path}' now has "
                f"{count} scraping checks, below ceiling "
                f"{ceiling}. Lower the ceiling to {count} in "
                f"this change (ceilings never carry slack).")

    # 3. No upward re-baseline against the previous allowlist.
    if previous is not None:
        for rel_path, ceiling in sorted(allowlist.items()):
            old = previous.get(rel_path)
            if old is None:
                errors.append(
                    f"new allowlist entry '{rel_path}' is an "
                    f"upward re-baseline. New scrapers are not "
                    f"allowlistable; remove the scraping.")
            elif ceiling > old:
                errors.append(
                    f"allowlist ceiling for '{rel_path}' rose "
                    f"from {old} to {ceiling} (upward "
                    f"re-baseline). Ceilings only move down.")
    return errors


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Enforce the Swift source-scraping ratchet. "
                    "There is deliberately no regenerate mode.")
    parser.add_argument("--repo-root", type=Path,
                        default=Path(__file__).resolve().parents[2])
    parser.add_argument("--previous-allowlist", type=Path,
                        default=None,
                        help="Allowlist at the merge base; new "
                             "entries or raised ceilings fail.")
    args = parser.parse_args(argv)
    repo_root = args.repo_root.resolve()
    previous = None
    if args.previous_allowlist is not None:
        previous, prev_errors = parse_allowlist(
            args.previous_allowlist)
        if prev_errors:
            for err in prev_errors:
                sys.stderr.write(
                    f"check_source_scraping_tests error: "
                    f"previous allowlist: {err}\n")
            return 1
    errors = verify_repo(repo_root, previous)
    if errors:
        for err in errors:
            sys.stderr.write(
                f"check_source_scraping_tests error: {err}\n")
        return 1
    allowlist, _ = parse_allowlist(repo_root / ALLOWLIST_REL_PATH)
    print(f"[check_source_scraping_tests] OK: "
          f"{len(allowlist)} allowlisted Swift source-scraping "
          f"files at exact ceilings (0 unlisted, 0 stale, "
          f"0 slack).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
