#!/usr/bin/env python3
"""Structural material bundle freshness guardrail.

Verifies that every canonical ``materials/*.mat`` source has a matching Metal
bundle in ``Linkpoint/Materials/*.filamat``, that there are no orphan bundles,
and that no duplicate ``.mat`` sources exist in ``Linkpoint/Materials/`` or
``Linkpoint/``.

Full recompile-and-diff verification runs via ``scripts/compile-materials.sh``
where ``matc`` 1.81.0 is available (see ``materials/README.md``).
"""

from __future__ import annotations

import pathlib
import sys

EXPECTED_MATERIAL_COUNT = 20


def main() -> int:
    repo_root = pathlib.Path(__file__).resolve().parent.parent
    src = sorted(p.stem for p in (repo_root / "materials").glob("*.mat"))
    bun = sorted(p.stem for p in (repo_root / "Linkpoint/Materials").glob("*.filamat"))
    dup = sorted(p.name for p in (repo_root / "Linkpoint/Materials").glob("*.mat"))
    dup += sorted(p.name for p in (repo_root / "Linkpoint").glob("*.mat"))
    ok = src == bun and len(src) == EXPECTED_MATERIAL_COUNT and not dup
    print(f"sources={len(src)} bundles={len(bun)} duplicates={dup}")
    if not ok:
        print(f"ERROR: stale material bundles src={src} bun={bun}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
