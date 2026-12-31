#!/usr/bin/env python3
"""Unit tests for scripts/generate-design-tokens.py (schema v7 / v2 contracts) and scripts/generate_design_tokens.py (canonical schema v6 palettes & layouts)."""

from __future__ import annotations

import copy
import importlib.util
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest

SCRIPTS_DIR = pathlib.Path(__file__).resolve().parent
REPO_ROOT = SCRIPTS_DIR.parent
SCRIPT_PATH = SCRIPTS_DIR / "generate-design-tokens.py"
TOKENS_PATH = REPO_ROOT / "LinkpointTests" / "Resources" / "canonical-tokens.json"
CONTRACTS_V2_PATH = REPO_ROOT / "LinkpointTests" / "Resources" / "skin-contracts.v2.json"
GENERATED_SWIFT_PATH = REPO_ROOT / "Linkpoint" / "GeneratedDesignTokens.swift"
SNAPSHOT_V6 = REPO_ROOT / "DesignTokens" / "canonical-tokens.json"

if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import generate_design_tokens as v6_gen  # noqa: E402


def _load_v7_generator():
    spec = importlib.util.spec_from_file_location("generate_design_tokens_v7", SCRIPT_PATH)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class GenerateDesignTokensTests(unittest.TestCase):
    def setUp(self) -> None:
        self.gen = _load_v7_generator()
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

    def test_snapshot_contains_all_64_palettes_and_21_layouts(self) -> None:
        snapshot = json.loads(SNAPSHOT_V6.read_text(encoding="utf-8"))
        self.assertEqual(snapshot["schemaVersion"], 6)
        self.assertEqual(len(snapshot["palettes"]), 64)
        self.assertEqual(len(snapshot["layouts"]), 21)

        pal_keys = {p["key"] for p in snapshot["palettes"]}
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

        layout_keys = {l["key"] for l in snapshot["layouts"]}
        for required in ["brutalist", "cyberpunk", "skeuomorph", "swiss"]:
            self.assertIn(required, layout_keys)


class CanonicalTokenBundleCodegenTests(unittest.TestCase):
    def test_vendored_snapshot_validates_and_matches_generated_swift(self) -> None:
        self.assertEqual(v6_gen.run_codegen(REPO_ROOT, check_only=True), 0)

    def test_content_hash_detects_tampering(self) -> None:
        snapshot = json.loads(
            (REPO_ROOT / "DesignTokens" / "canonical-tokens.json").read_text(
                encoding="utf-8"
            )
        )
        self.assertEqual(v6_gen.validate_bundle(snapshot), [])
        tampered = copy.deepcopy(snapshot)
        tampered["palettes"][0]["colors"]["pri"] = "#123456"
        errors = v6_gen.validate_bundle(tampered)
        self.assertTrue(any("contentHash mismatch" in err for err in errors))

    def test_check_fails_on_hand_edited_palettes_or_layout_packs(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_root = pathlib.Path(tmp)
            (tmp_root / "DesignTokens").mkdir()
            (tmp_root / "Linkpoint").mkdir()
            shutil.copy2(
                REPO_ROOT / "DesignTokens" / "canonical-tokens.json",
                tmp_root / "DesignTokens" / "canonical-tokens.json",
            )
            self.assertEqual(v6_gen.run_codegen(tmp_root, check_only=False), 0)
            self.assertEqual(v6_gen.run_codegen(tmp_root, check_only=True), 0)

            palettes_file = tmp_root / "Linkpoint" / "Palettes.swift"
            original_palettes = palettes_file.read_text(encoding="utf-8")
            palettes_file.write_text(
                original_palettes.replace("0xFF6CFF9A", "0xFF000001", 1),
                encoding="utf-8",
            )
            self.assertNotEqual(v6_gen.run_codegen(tmp_root, check_only=True), 0)
            palettes_file.write_text(original_palettes, encoding="utf-8")

            layouts_file = tmp_root / "Linkpoint" / "LayoutPacks.swift"
            original_layouts = layouts_file.read_text(encoding="utf-8")
            layouts_file.write_text(
                original_layouts.replace('key: "skeuomorph"', 'key: "drifted"', 1),
                encoding="utf-8",
            )
            self.assertNotEqual(v6_gen.run_codegen(tmp_root, check_only=True), 0)
            layouts_file.write_text(original_layouts, encoding="utf-8")
            self.assertEqual(v6_gen.run_codegen(tmp_root, check_only=True), 0)


if __name__ == "__main__":
    unittest.main()
