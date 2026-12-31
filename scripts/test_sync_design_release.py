#!/usr/bin/env python3
"""Unit tests for scripts/sync_design_release.py."""

import hashlib
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import sync_design_release  # noqa: E402


class AppleSyncDesignReleaseTest(unittest.TestCase):
    def _write_mock_bundle(self, bundle_dir: Path, tag: str = "v1.0.0", commit: str = "a" * 40):
        bundles = {}
        for name in sync_design_release.REQUIRED_BUNDLES:
            payload = json.dumps({"schemaVersion": 1, "sourceCommit": commit, "name": name}) + "\n"
            path = bundle_dir / name
            path.write_text(payload, encoding="utf-8")
            bundles[name] = {
                "file": name,
                "schemaVersion": 1,
                "sha256": hashlib.sha256(payload.encode("utf-8")).hexdigest(),
                "bytes": len(payload.encode("utf-8")),
            }
        manifest = {
            "schemaVersion": 1,
            "releaseTag": tag,
            "sourceRepository": "Kaleaon/linkpoint-design",
            "sourceCommit": commit,
            "bundles": bundles,
        }
        (bundle_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
        return manifest

    def test_verify_and_apply_copies_all_bundles_into_design_tokens_dir(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bundle_dir = root / "bundle"
            repo_dir = root / "repo"
            bundle_dir.mkdir()
            repo_dir.mkdir()
            self._write_mock_bundle(bundle_dir, tag="v2.0.0", commit="c" * 40)

            manifest = sync_design_release.verify_and_apply(bundle_dir, repo_root=repo_dir)
            self.assertEqual(manifest["releaseTag"], "v2.0.0")
            for name in sync_design_release.REQUIRED_BUNDLES:
                self.assertTrue((repo_dir / "DesignTokens" / name).is_file())
            self.assertTrue((repo_dir / "DesignTokens" / "release-manifest.json").is_file())

    def test_verify_and_apply_rejects_tampered_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bundle_dir = root / "bundle"
            repo_dir = root / "repo"
            bundle_dir.mkdir()
            repo_dir.mkdir()
            self._write_mock_bundle(bundle_dir)
            (bundle_dir / "icon-registry.v1.json").write_text('{"tampered": true}\n', encoding="utf-8")

            with self.assertRaises(ValueError):
                sync_design_release.verify_and_apply(bundle_dir, repo_root=repo_dir)

    def test_evaluate_drift_states(self):
        with tempfile.TemporaryDirectory() as tmp:
            manifest_path = Path(tmp) / "release-manifest.json"
            unpinned = sync_design_release.evaluate_drift(manifest_path, "v1.0.0", "a" * 40)
            self.assertEqual(unpinned["status"], "unpinned")
            self.assertTrue(unpinned["release_drifted"])

            manifest_path.write_text(
                json.dumps({"releaseTag": "v1.0.0", "sourceCommit": "a" * 40}),
                encoding="utf-8",
            )
            in_sync = sync_design_release.evaluate_drift(manifest_path, "v1.0.0", "a" * 40)
            self.assertEqual(in_sync["status"], "in_sync")

            behind_head = sync_design_release.evaluate_drift(manifest_path, "v1.0.0", "b" * 40)
            self.assertEqual(behind_head["status"], "behind_main_head")

    def test_echo_loop_guard(self):
        self.assertTrue(sync_design_release.is_echo_loop_commit("github-actions[bot]", "sync")[0])
        self.assertTrue(
            sync_design_release.is_echo_loop_commit(
                "Human", "sync\n\nDesign-Sync-Direction: downstream\n"
            )[0]
        )
        self.assertFalse(
            sync_design_release.is_echo_loop_commit("iOS Engineer", "feat(theme): tune glass alpha")[0]
        )


if __name__ == "__main__":
    unittest.main()
