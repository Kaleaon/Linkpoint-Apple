#!/usr/bin/env python3
"""Unit tests for scripts/generate-design-tokens.py."""

from __future__ import annotations

import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
GENERATOR = REPO_ROOT / "scripts" / "generate-design-tokens.py"
SNAPSHOT = REPO_ROOT / "design-tokens" / "canonical-tokens.json"
PALETTES_SWIFT = REPO_ROOT / "Linkpoint" / "Palettes.swift"
THEME_SWIFT = REPO_ROOT / "Linkpoint" / "Theme.swift"


class GenerateDesignTokensTests(unittest.TestCase):
    def test_check_passes_on_clean_tree(self) -> None:
        result = subprocess.run(
            [sys.executable, str(GENERATOR), "--check"],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, msg=result.stderr + result.stdout)
        self.assertIn("64 palettes, 21 layouts", result.stdout)

    def test_check_fails_when_palettes_file_drifts(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = pathlib.Path(tmp)
            pal_copy = tmp_dir / "Palettes.swift"
            theme_copy = tmp_dir / "Theme.swift"
            shutil.copy2(PALETTES_SWIFT, pal_copy)
            shutil.copy2(THEME_SWIFT, theme_copy)

            # Simulate a hand edit to a palette hex value.
            text = pal_copy.read_text(encoding="utf-8")
            drifted = text.replace("0xFF0A1112", "0xFF0A1113", 1)
            self.assertNotEqual(text, drifted)
            pal_copy.write_text(drifted, encoding="utf-8")

            result = subprocess.run(
                [
                    sys.executable,
                    str(GENERATOR),
                    "--check",
                    "--snapshot",
                    str(SNAPSHOT),
                    "--palettes-out",
                    str(pal_copy),
                    "--theme-out",
                    str(theme_copy),
                ],
                cwd=REPO_ROOT,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Palettes.swift", result.stderr)

    def test_check_fails_when_theme_layout_block_drifts(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = pathlib.Path(tmp)
            pal_copy = tmp_dir / "Palettes.swift"
            theme_copy = tmp_dir / "Theme.swift"
            shutil.copy2(PALETTES_SWIFT, pal_copy)
            shutil.copy2(THEME_SWIFT, theme_copy)

            # Simulate a hand edit to a layout corner value.
            text = theme_copy.read_text(encoding="utf-8")
            drifted = text.replace("cornerSmall: 4, cornerMedium: 4, cornerLarge: 8", "cornerSmall: 5, cornerMedium: 4, cornerLarge: 8", 1)
            self.assertNotEqual(text, drifted)
            theme_copy.write_text(drifted, encoding="utf-8")

            result = subprocess.run(
                [
                    sys.executable,
                    str(GENERATOR),
                    "--check",
                    "--snapshot",
                    str(SNAPSHOT),
                    "--palettes-out",
                    str(pal_copy),
                    "--theme-out",
                    str(theme_copy),
                ],
                cwd=REPO_ROOT,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Theme.swift", result.stderr)

    def test_snapshot_contains_all_64_palettes_and_21_layouts(self) -> None:
        snapshot = json.loads(SNAPSHOT.read_text(encoding="utf-8"))
        self.assertEqual(snapshot["schemaVersion"], 4)
        self.assertEqual(len(snapshot["palettes"]), 64)
        self.assertEqual(len(snapshot["layouts"]), 21)

        pal_keys = {p["androidKey"] for p in snapshot["palettes"]}
        for required in [
            "bauhaus",
            "cassette",
            "lcars_blue",
            "metro_magenta",
            "midcentury",
            "retro_os",
            "vaporwave",
            "vaulttec",
        ]:
            self.assertIn(required, pal_keys)

        layout_keys = {l["androidKey"] for l in snapshot["layouts"]}
        for required in ["brutalist", "cyberpunk", "skeuomorph", "swiss"]:
            self.assertIn(required, layout_keys)


if __name__ == "__main__":
    unittest.main()
