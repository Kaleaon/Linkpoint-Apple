#!/usr/bin/env python3
"""Unit tests for scripts/check-sf-symbol-ratchet.py."""

from __future__ import annotations

import importlib.util
import json
import pathlib
import tempfile
import unittest

SCRIPT_PATH = pathlib.Path(__file__).resolve().parent / "check-sf-symbol-ratchet.py"
SPEC = importlib.util.spec_from_file_location("check_sf_symbol_ratchet", SCRIPT_PATH)
assert SPEC and SPEC.loader
MOD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MOD)


class SfSymbolRatchetTests(unittest.TestCase):
    def test_passes_when_within_ceiling_and_excludes_canonical_icon(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            (root / "Linkpoint").mkdir()
            (root / "scripts").mkdir()
            (root / "Linkpoint" / "CanonicalIcon.swift").write_text(
                'let a = Image(systemName: "star.fill")\n'
                'let b = Image(systemName: "heart.fill")\n',
                encoding="utf-8",
            )
            (root / "Linkpoint" / "SampleView.swift").write_text(
                'let x = Image(systemName: "gear")\n'
                'let y = Label("Go", systemImage: "map.fill")\n',
                encoding="utf-8",
            )
            baseline = root / "scripts" / "sf-symbol-baseline.json"
            baseline.write_text(
                json.dumps(
                    {
                        "max_unique_adhoc_sf_symbols": 2,
                        "excluded_files": ["Linkpoint/CanonicalIcon.swift"],
                    }
                ),
                encoding="utf-8",
            )
            ok, msg = MOD.check_ratchet(root, baseline)
            self.assertTrue(ok, msg)
            self.assertIn("2 unique ad-hoc SF Symbols", msg)

    def test_fails_when_adhoc_symbols_exceed_ceiling(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            (root / "Linkpoint").mkdir()
            (root / "scripts").mkdir()
            (root / "Linkpoint" / "SampleView.swift").write_text(
                'let x = Image(systemName: "gear")\n'
                'let y = Label("Go", systemImage: "map.fill")\n'
                'let z = Image(systemName: "bell.fill")\n',
                encoding="utf-8",
            )
            baseline = root / "scripts" / "sf-symbol-baseline.json"
            baseline.write_text(
                json.dumps(
                    {
                        "max_unique_adhoc_sf_symbols": 2,
                        "excluded_files": ["Linkpoint/CanonicalIcon.swift"],
                    }
                ),
                encoding="utf-8",
            )
            ok, msg = MOD.check_ratchet(root, baseline)
            self.assertFalse(ok)
            self.assertIn("regressed to 3", msg)


if __name__ == "__main__":
    unittest.main()
