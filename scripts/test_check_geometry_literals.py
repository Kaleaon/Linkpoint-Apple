#!/usr/bin/env python3
"""Unit tests for scripts/check-geometry-literals.py."""

from __future__ import annotations

import importlib.util
import pathlib
import tempfile
import unittest

SCRIPT_PATH = pathlib.Path(__file__).resolve().parent / "check-geometry-literals.py"
SPEC = importlib.util.spec_from_file_location("check_geometry_literals", SCRIPT_PATH)
assert SPEC is not None and SPEC.loader is not None
MOD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MOD)


def _seed_repo(
    root: pathlib.Path,
    *,
    files: dict[str, str],
    ceilings_content: str | None = "# Geometry ceilings\n",
) -> pathlib.Path:
    (root / "Linkpoint").mkdir(parents=True, exist_ok=True)
    (root / "scripts").mkdir(parents=True, exist_ok=True)
    for rel, content in files.items():
        path = root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
    ceilings_path = root / "scripts" / "geometry-literal-ceilings.txt"
    if ceilings_content is not None:
        ceilings_path.write_text(ceilings_content, encoding="utf-8")
    return ceilings_path


class GeometryLiteralRatchetTests(unittest.TestCase):
    def test_passes_when_exact_ceilings_match(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            ceilings_path = _seed_repo(
                root,
                files={
                    "Linkpoint/SampleView.swift": (
                        "VStack(spacing: 8) {\n"
                        "    Text(\"Hi\").padding(.horizontal, 12)\n"
                        "}\n"
                    ),
                    "Linkpoint/CleanView.swift": (
                        "VStack(spacing: theme.spacing(.cozy)) {\n"
                        "    Text(\"Hi\").linkpointPadding(.horizontal, .regular)\n"
                        "}\n"
                    ),
                },
                ceilings_content="Linkpoint/SampleView.swift 2\n",
            )
            errors, file_count, total = MOD.check_ratchet(root, ceilings_path)
            self.assertEqual(errors, [])
            self.assertEqual(file_count, 1)
            self.assertEqual(total, 2)

    def test_fails_when_file_exceeds_ceiling(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            ceilings_path = _seed_repo(
                root,
                files={
                    "Linkpoint/SampleView.swift": (
                        "VStack(spacing: 8) {\n"
                        "    Text(\"Hi\").padding(12)\n"
                        "}\n"
                    ),
                },
                ceilings_content="Linkpoint/SampleView.swift 1\n",
            )
            errors, _, _ = MOD.check_ratchet(root, ceilings_path)
            self.assertTrue(any("exceeds ceiling 1" in e for e in errors), errors)

    def test_fails_when_ceiling_has_slack(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            ceilings_path = _seed_repo(
                root,
                files={
                    "Linkpoint/SampleView.swift": "VStack(spacing: 8) {}\n",
                },
                ceilings_content="Linkpoint/SampleView.swift 2\n",
            )
            errors, _, _ = MOD.check_ratchet(root, ceilings_path)
            self.assertTrue(any("has slack" in e for e in errors), errors)

    def test_rejects_unlisted_file_and_upward_rebaseline(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            ceilings_path = _seed_repo(
                root,
                files={
                    "Linkpoint/LegacyView.swift": "VStack(spacing: 8) { Text(\"A\").padding(4) }\n",
                    "Linkpoint/NewView.swift": "VStack(spacing: 6) {}\n",
                },
                ceilings_content="Linkpoint/LegacyView.swift 2\nLinkpoint/NewView.swift 1\n",
            )
            prev = root / "prev.txt"
            prev.write_text("Linkpoint/LegacyView.swift 1\n", encoding="utf-8")
            errors, _, _ = MOD.check_ratchet(root, ceilings_path, previous_ceilings_path=prev)
            self.assertTrue(any("cannot raise ceiling from 1 to 2" in e for e in errors), errors)
            self.assertTrue(any("cannot add new ceiling entry" in e for e in errors), errors)

    def test_direct_violations_fail_even_with_ceiling(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            ceilings_path = _seed_repo(
                root,
                files={
                    "Linkpoint/CardView.swift": (
                        "Text(\"Card\").linkpointCardSurface(cornerRadius: 12)\n"
                        "let s = max(theme.layout.spacingUnit, 8)\n"
                    ),
                },
                ceilings_content="Linkpoint/CardView.swift 1\n",
            )
            errors, _, _ = MOD.check_ratchet(root, ceilings_path)
            self.assertTrue(any("raw numeric .linkpointCardSurface" in e for e in errors), errors)
            self.assertTrue(any("clamped layout.spacingUnit" in e for e in errors), errors)

    def test_ignores_comments_opt_outs_and_excluded_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            ceilings_path = _seed_repo(
                root,
                files={
                    "Linkpoint/Theme.swift": "VStack(spacing: 8) { Text(\"A\").padding(12) }\n",
                    "Linkpoint/CleanView.swift": (
                        "// VStack(spacing: 8)\n"
                        "Text(\"A\").padding(4) // linkpoint-theme-opt-out: hairline alignment\n"
                    ),
                },
                ceilings_content="# Empty\n",
            )
            errors, file_count, total = MOD.check_ratchet(root, ceilings_path)
            self.assertEqual(errors, [])
            self.assertEqual(file_count, 0)
            self.assertEqual(total, 0)

    def test_detects_xctest_table_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            ceilings_path = _seed_repo(
                root,
                files={
                    "Linkpoint/LegacyView.swift": "VStack(spacing: 8) {}\n",
                    "LinkpointTests/ThemedSurfaceTypographyTests.swift": (
                        "private static let geometryLiteralCeilings: [String: Int] = [\n"
                        "    \"LegacyView.swift\": 3,\n"
                        "]\n"
                    ),
                },
                ceilings_content="Linkpoint/LegacyView.swift 1\n",
            )
            errors, _, _ = MOD.check_ratchet(root, ceilings_path)
            self.assertTrue(any("ceiling mismatch" in e for e in errors), errors)


if __name__ == "__main__":
    unittest.main()
