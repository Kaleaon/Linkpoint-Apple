#!/usr/bin/env python3
"""Unit tests for scripts/generate_design_tokens.py."""

import copy
import json
import pathlib
import shutil
import sys
import tempfile
import unittest

SCRIPTS_DIR = pathlib.Path(__file__).resolve().parent
REPO_ROOT = SCRIPTS_DIR.parent
sys.path.insert(0, str(SCRIPTS_DIR))

import generate_design_tokens as gen  # noqa: E402


class GenerateDesignTokensTests(unittest.TestCase):
    def test_vendored_snapshot_validates_and_matches_generated_swift(self) -> None:
        self.assertEqual(gen.run_codegen(REPO_ROOT, check_only=True), 0)

    def test_content_hash_detects_tampering(self) -> None:
        snapshot = json.loads(
            (REPO_ROOT / "DesignTokens" / "canonical-tokens.json").read_text(
                encoding="utf-8"
            )
        )
        self.assertEqual(gen.validate_bundle(snapshot), [])
        tampered = copy.deepcopy(snapshot)
        tampered["palettes"][0]["colors"]["pri"] = "#123456"
        errors = gen.validate_bundle(tampered)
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
            self.assertEqual(gen.run_codegen(tmp_root, check_only=False), 0)
            self.assertEqual(gen.run_codegen(tmp_root, check_only=True), 0)

            palettes_file = tmp_root / "Linkpoint" / "Palettes.swift"
            original_palettes = palettes_file.read_text(encoding="utf-8")
            palettes_file.write_text(
                original_palettes.replace("0xFF6CFF9A", "0xFF000001", 1),
                encoding="utf-8",
            )
            self.assertNotEqual(gen.run_codegen(tmp_root, check_only=True), 0)
            palettes_file.write_text(original_palettes, encoding="utf-8")

            layouts_file = tmp_root / "Linkpoint" / "LayoutPacks.swift"
            original_layouts = layouts_file.read_text(encoding="utf-8")
            layouts_file.write_text(
                original_layouts.replace('key: "skeuomorph"', 'key: "drifted"', 1),
                encoding="utf-8",
            )
            self.assertNotEqual(gen.run_codegen(tmp_root, check_only=True), 0)
            layouts_file.write_text(original_layouts, encoding="utf-8")
            self.assertEqual(gen.run_codegen(tmp_root, check_only=True), 0)


if __name__ == "__main__":
    unittest.main()
