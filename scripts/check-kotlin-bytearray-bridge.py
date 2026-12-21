#!/usr/bin/env python3
"""Static guardrail preventing per-byte KotlinByteArray copy loops in SessionBridge.swift.

Ensures Linkpoint/SessionBridge.swift continues to marshal Data <-> KotlinByteArray
through the bulk appleMain NSData bridge (KotlinByteArrayBridge /
AppleByteArrayBridgeKt) rather than reintroducing O(N) per-byte
`get(index:)` or `set(index:value:)` loops.
"""

from __future__ import annotations

import pathlib
import re
import sys

_SWIFT_TOKEN_RE = re.compile(
    r'"""[\s\S]*?"""'
    r'|"(?:\\.|[^"\\])*"'
    r"|//[^\n]*"
    r"|/\*[\s\S]*?\*/"
)

# Forbidden per-byte KotlinByteArray loop patterns in SessionBridge.swift.
_FORBIDDEN_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    (
        "per-byte KotlinByteArray.get(index:) read",
        re.compile(
            r"\b(?:bytes|kotlinBytes|rawBytes)\s*\.\s*get\s*\(\s*index\s*:"
            r"|UInt8\s*\(\s*bitPattern\s*:\s*\w+\s*\.\s*get\s*\(\s*index\s*:"
        ),
    ),
    (
        "per-byte KotlinByteArray.set(index:value:) write",
        re.compile(
            r"\b(?:array|payload)\s*\.\s*set\s*\(\s*index\s*:[^\n]*Int8\s*\(\s*bitPattern\s*:"
            r"|\.\s*set\s*\(\s*index\s*:[^\n]*Int8\s*\(\s*bitPattern\s*:"
        ),
    ),
    (
        "non-empty KotlinByteArray(size:) allocation outside bulk bridge",
        re.compile(r"\bKotlinByteArray\s*\(\s*size\s*:(?!\s*0\s*\))"),
    ),
)


def strip_swift_comments_and_strings(source: str) -> str:
    """Strip Swift comments and string literals while preserving line numbers."""

    def _replace(match: re.Match[str]) -> str:
        return "\n" * match.group(0).count("\n")

    return _SWIFT_TOKEN_RE.sub(_replace, source)


def check_source(source: str, label: str = "Linkpoint/SessionBridge.swift") -> list[str]:
    """Return a list of violation messages for per-byte KotlinByteArray loops."""
    cleaned = strip_swift_comments_and_strings(source)
    violations: list[str] = []
    for line_no, line in enumerate(cleaned.splitlines(), start=1):
        for description, pattern in _FORBIDDEN_PATTERNS:
            if pattern.search(line):
                violations.append(f"{label}:{line_no}: forbidden {description}: {line.strip()}")
    return violations


def main(argv: list[str] | None = None) -> int:
    repo_root = pathlib.Path(__file__).resolve().parent.parent
    target = (
        pathlib.Path(argv[0])
        if argv
        else repo_root / "Linkpoint" / "SessionBridge.swift"
    )
    if not target.is_file():
        print(f"ERROR: target file not found: {target}", file=sys.stderr)
        return 1

    violations = check_source(target.read_text(encoding="utf-8"), label=str(target))
    if violations:
        print(
            "FAIL: per-byte KotlinByteArray copy loop detected. Use KotlinByteArrayBridge instead:",
            file=sys.stderr,
        )
        for violation in violations:
            print(f"  - {violation}", file=sys.stderr)
        return 1

    print(f"OK: zero per-byte KotlinByteArray copy loops in {target.name}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
