#!/usr/bin/env python3
"""Unit tests for scripts/check-raw-system-images.py."""

from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path

SCRIPT_PATH = Path(__file__).resolve().parent / "check-raw-system-images.py"
SPEC = importlib.util.spec_from_file_location("check_raw_system_images", SCRIPT_PATH)
assert SPEC is not None and SPEC.loader is not None
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class RawSystemImageRatchetTests(unittest.TestCase):
    def _make_repo(self, tmp: str, files: dict[str, str]) -> Path:
        root = Path(tmp)
        for rel, content in files.items():
            path = root / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding="utf-8")
        return root

    def test_counts_system_image_and_ignores_comments(self) -> None:
        swift = """
        // Label("Ignored", systemImage: "gear")
        /* Image(systemName: "star")
           /* nested systemImage: "heart" */
        */
        struct DemoView: View {
            var body: some View {
                Label("Settings", systemImage: "gearshape.fill")
                Image(systemName: "magnifyingglass")
                LinkpointIconImage(LinkpointIcons.Action.search)
            }
        }
        """
        self.assertEqual(MODULE.count_raw_system_images(swift), 2)

    def test_passes_when_ceilings_match_exactly(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = self._make_repo(
                tmp,
                {
                    "Linkpoint/LegacyView.swift": 'Label("Go", systemImage: "arrow.right")\n',
                    "Linkpoint/CleanView.swift": "LinkpointIconImage(LinkpointIcons.Action.search)\n",
                    "Linkpoint/LinkpointIcons.swift": 'let x = Image(systemName: "magnifyingglass")\n',
                },
            )
            ceilings = root / "scripts/raw-system-image-ceilings.txt"
            ceilings.parent.mkdir(parents=True, exist_ok=True)
            ceilings.write_text("Linkpoint/LegacyView.swift 1\n", encoding="utf-8")

            errors, file_count, total_raw = MODULE.check_ratchet(root, ceilings)
            self.assertEqual(errors, [])
            self.assertEqual(file_count, 1)
            self.assertEqual(total_raw, 1)

    def test_rejects_unlisted_file_with_raw_literal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = self._make_repo(
                tmp,
                {
                    "Linkpoint/NewView.swift": 'Image(systemName: "star.fill")\n',
                },
            )
            ceilings = root / "scripts/raw-system-image-ceilings.txt"
            ceilings.parent.mkdir(parents=True, exist_ok=True)
            ceilings.write_text("# empty\n", encoding="utf-8")

            errors, _, _ = MODULE.check_ratchet(root, ceilings)
            self.assertTrue(any("unlisted file" in e for e in errors), errors)

    def test_rejects_slack_and_exceeded_ceiling(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = self._make_repo(
                tmp,
                {
                    "Linkpoint/A.swift": 'Image(systemName: "star.fill")\n',
                    "Linkpoint/B.swift": 'Image(systemName: "a")\nImage(systemName: "b")\n',
                },
            )
            ceilings = root / "scripts/raw-system-image-ceilings.txt"
            ceilings.parent.mkdir(parents=True, exist_ok=True)
            ceilings.write_text(
                "Linkpoint/A.swift 2\nLinkpoint/B.swift 1\n",
                encoding="utf-8",
            )

            errors, _, _ = MODULE.check_ratchet(root, ceilings)
            self.assertTrue(any("Linkpoint/A.swift" in e and "slack" in e for e in errors), errors)
            self.assertTrue(any("Linkpoint/B.swift" in e and "exceeds" in e for e in errors), errors)

    def test_previous_ceilings_rejects_new_entries_and_increases(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = self._make_repo(
                tmp,
                {
                    "Linkpoint/A.swift": 'Image(systemName: "a")\nImage(systemName: "b")\n',
                    "Linkpoint/B.swift": 'Image(systemName: "c")\n',
                },
            )
            prev = root / "prev.txt"
            prev.write_text("Linkpoint/A.swift 1\n", encoding="utf-8")
            curr = root / "curr.txt"
            curr.write_text("Linkpoint/A.swift 2\nLinkpoint/B.swift 1\n", encoding="utf-8")

            errors, _, _ = MODULE.check_ratchet(root, curr, previous_ceilings_path=prev)
            self.assertTrue(any("cannot raise ceiling" in e for e in errors), errors)
            self.assertTrue(any("cannot add new ceiling entry" in e for e in errors), errors)

    def test_fails_closed_when_ceilings_file_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = self._make_repo(tmp, {"Linkpoint/Clean.swift": "struct Clean {}\n"})
            errors, _, _ = MODULE.check_ratchet(root, root / "missing.txt")
            self.assertTrue(any("Missing" in e for e in errors), errors)


if __name__ == "__main__":
    unittest.main()
