#!/usr/bin/env python3
"""Unit tests for scripts/generate-design-tokens.py (schema v7 & v4 codegen + contract parity)."""

from __future__ import annotations

import importlib.util
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
SCRIPT_PATH = REPO_ROOT / "scripts" / "generate-design-tokens.py"
TOKENS_PATH = REPO_ROOT / "LinkpointTests" / "Resources" / "canonical-tokens.json"
CONTRACTS_V2_PATH = REPO_ROOT / "LinkpointTests" / "Resources" / "skin-contracts.v2.json"
GENERATED_SWIFT_PATH = REPO_ROOT / "Linkpoint" / "GeneratedDesignTokens.swift"
SNAPSHOT = REPO_ROOT / "design-tokens" / "canonical-tokens.json"
PALETTES_SWIFT = REPO_ROOT / "Linkpoint" / "Palettes.swift"
THEME_SWIFT = REPO_ROOT / "Linkpoint" / "Theme.swift"


def _load_generator():
    spec = importlib.util.spec_from_file_location("generate_design_tokens", SCRIPT_PATH)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class GenerateDesignTokensTests(unittest.TestCase):
    def setUp(self) -> None:
        self.gen = _load_generator()
        self.bundle = json.loads(TOKENS_PATH.read_text(encoding="utf-8"))
        self.v2 = json.loads(CONTRACTS_V2_PATH.read_text(encoding="utf-8"))

    def test_deterministic_output_matches_checked_in_swift(self) -> None:
        first = self.gen.render_swift(self.bundle)
        second = self.gen.render_swift(self.bundle)
        self.assertEqual(first, second)
        self.assertTrue(GENERATED_SWIFT_PATH.is_file())
        self.assertEqual(GENERATED_SWIFT_PATH.read_text(encoding="utf-8"), first)

    def test_check_mode_passes_and_detects_drift(self) -> None:
        self.assertEqual(
            self.gen.main(
                ["--input", str(TOKENS_PATH), "--output", str(GENERATED_SWIFT_PATH), "--check"]
            ),
            0,
        )
        with tempfile.TemporaryDirectory() as tmp:
            drifted = pathlib.Path(tmp) / "GeneratedDesignTokens.swift"
            drifted.write_text("// stale\n", encoding="utf-8")
            self.assertEqual(
                self.gen.main(["--input", str(TOKENS_PATH), "--output", str(drifted), "--check"]),
                1,
            )

    def test_rejects_non_v7_schema(self) -> None:
        bad = dict(self.bundle)
        bad["schemaVersion"] = 6
        with self.assertRaises(ValueError):
            self.gen.render_swift(bad)

    def test_generated_swift_contains_all_density_and_bevel_tokens(self) -> None:
        swift = GENERATED_SWIFT_PATH.read_text(encoding="utf-8")
        self.assertIn("static let minTouchTargetPt: Double = 48.0", swift)
        self.assertIn("static let disabledAlphaScale: Double = 0.38", swift)
        self.assertIn("static let highContrastAlphaScale: Double = 0.0", swift)
        self.assertIn("static let normalRimWidthPt: Double = 1.0", swift)
        self.assertIn("static let highContrastRimWidthFloorPt: Double = 2.0", swift)
        self.assertIn("static let raisedLightTopArc: Double = 0.42", swift)
        self.assertIn("static let sunkenDarkTopArc: Double = 0.4", swift)

    def test_skin_contracts_v2_provenance_and_core_invariants(self) -> None:
        self.assertEqual(self.v2["schemaVersion"], 2)
        self.assertEqual(self.v2["sourceCommit"], self.bundle["sourceCommit"])
        self.assertEqual(
            set(self.v2["inlineStatusBanner"]["tones"].keys()),
            {"ERROR", "WARNING", "POSITIVE", "PRIMARY", "NEUTRAL"},
        )
        self.assertEqual(len(self.v2["tactileBevelSurfaces"]["forwardingSurfaces"]), 5)
        self.assertEqual(self.v2["themeContrastPolicies"]["macAqua"]["highContrastTextFloor"], 7)
        self.assertEqual(
            self.v2["adaptiveLayouts"]["adaptiveSplitCockpit"]["wideLayoutMinWidth"], 840
        )

    def test_check_passes_on_clean_tree(self) -> None:
        result = subprocess.run(
            [sys.executable, str(SCRIPT_PATH), "--check"],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, msg=result.stderr + result.stdout)
        self.assertIn("schema v7", result.stdout)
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
                    str(SCRIPT_PATH),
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
            drifted = text.replace(
                "cornerSmall: 4, cornerMedium: 4, cornerLarge: 8",
                "cornerSmall: 5, cornerMedium: 4, cornerLarge: 8",
                1,
            )
            self.assertNotEqual(text, drifted)
            theme_copy.write_text(drifted, encoding="utf-8")

            result = subprocess.run(
                [
                    sys.executable,
                    str(SCRIPT_PATH),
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
