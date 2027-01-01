#!/usr/bin/env python3
"""Unit tests for Linkpoint-Apple tools/ci/sync_design_release.py and design sync workflows."""

from __future__ import annotations

import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.ci import sync_design_release as sdr


def _write_bundle(bundle_dir: Path, filename: str, payload: dict) -> dict:
    raw = (json.dumps(payload, indent=2) + "\n").encode("utf-8")
    target = bundle_dir / filename
    target.write_bytes(raw)
    return {
        "file": filename,
        "schemaVersion": 1,
        "sha256": hashlib.sha256(raw).hexdigest(),
        "bytes": len(raw),
    }


class AppleSyncDesignReleaseTest(unittest.TestCase):
    def test_verify_and_apply_copies_all_bundles_and_manifest(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            bundle_dir = tmp_path / "bundle"
            bundle_dir.mkdir()
            repo_root = tmp_path / "repo"
            repo_root.mkdir()

            bundles = {
                name: _write_bundle(bundle_dir, name, {"schemaVersion": 1, "bundle": name})
                for name in (*sdr.REQUIRED_BUNDLE_FILES, *sdr.OPTIONAL_BUNDLE_FILES)
            }
            manifest = {
                "schemaVersion": 1,
                "sourceRepository": "Kaleaon/linkpoint-design",
                "releaseTag": "v2027.01.01",
                "sourceCommit": "a" * 40,
                "bundles": bundles,
            }
            (bundle_dir / "manifest.json").write_text(
                json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
            )

            applied = sdr.verify_and_apply(bundle_dir, repo_root=repo_root)
            self.assertEqual(applied["releaseTag"], "v2027.01.01")
            self.assertEqual(applied["sourceCommit"], "a" * 40)

            manifest_path = repo_root / "LinkpointTests" / "Resources" / "release-manifest.json"
            self.assertTrue(manifest_path.is_file())
            verified = sdr.verify_manifest(manifest_path=manifest_path, repo_root=repo_root)
            self.assertEqual(set(verified["bundles"].keys()), set(bundles.keys()))

    def test_verify_and_apply_rejects_checksum_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            bundle_dir = tmp_path / "bundle"
            bundle_dir.mkdir()
            repo_root = tmp_path / "repo"
            repo_root.mkdir()

            bundles = {
                name: _write_bundle(bundle_dir, name, {"schemaVersion": 1, "bundle": name})
                for name in sdr.REQUIRED_BUNDLE_FILES
            }
            bundles["screen-catalog.json"]["sha256"] = "0" * 64
            manifest = {
                "schemaVersion": 1,
                "sourceRepository": "Kaleaon/linkpoint-design",
                "releaseTag": "v2027.01.01",
                "sourceCommit": "b" * 40,
                "bundles": bundles,
            }
            (bundle_dir / "manifest.json").write_text(
                json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
            )

            with self.assertRaises(ValueError) as ctx:
                sdr.verify_and_apply(bundle_dir, repo_root=repo_root)
            self.assertIn("SHA-256 mismatch", str(ctx.exception))

    def test_verify_manifest_passes_on_live_repo_and_rejects_tampered_catalog(self) -> None:
        live_manifest = sdr.verify_manifest()
        self.assertIn("screen-catalog.json", live_manifest["bundles"])

        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            res_dir = tmp_path / "LinkpointTests" / "Resources"
            res_dir.mkdir(parents=True)
            catalog_path = res_dir / "screen-catalog.json"
            catalog_path.write_text('{"schemaVersion": 1}\n', encoding="utf-8")
            manifest_path = res_dir / "release-manifest.json"
            manifest_path.write_text(
                json.dumps(
                    {
                        "schemaVersion": 1,
                        "sourceRepository": "Kaleaon/linkpoint-design",
                        "sourceCommit": "c" * 40,
                        "releaseTag": None,
                        "bundles": {
                            "screen-catalog.json": {
                                "file": "screen-catalog.json",
                                "schemaVersion": 1,
                                "sha256": "f" * 64,
                                "bytes": catalog_path.stat().st_size,
                            }
                        },
                    }
                ),
                encoding="utf-8",
            )
            with self.assertRaises(ValueError) as ctx:
                sdr.verify_manifest(manifest_path=manifest_path, repo_root=tmp_path)
            self.assertIn("SHA-256 mismatch", str(ctx.exception))

    def test_evaluate_drift_detects_in_sync_stale_release_behind_head_and_unpinned(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            manifest = tmp_path / "release-manifest.json"
            tokens = tmp_path / "canonical-tokens.json"
            head = "1" * 40
            other_head = "2" * 40

            manifest.write_text(
                json.dumps({"releaseTag": "v1.0.0", "sourceCommit": head}), encoding="utf-8"
            )
            in_sync = sdr.evaluate_drift(manifest, tokens, "v1.0.0", head)
            self.assertEqual(in_sync["status"], "in_sync")

            stale = sdr.evaluate_drift(manifest, tokens, "v1.1.0", head)
            self.assertEqual(stale["status"], "stale_release")
            self.assertTrue(stale["release_drifted"])

            behind = sdr.evaluate_drift(manifest, tokens, "v1.0.0", other_head)
            self.assertEqual(behind["status"], "behind_main_head")
            self.assertTrue(behind["head_drifted"])

            manifest.write_text(
                json.dumps({"releaseTag": None, "sourceCommit": head}), encoding="utf-8"
            )
            unpinned = sdr.evaluate_drift(manifest, tokens, "v1.0.0", head)
            self.assertEqual(unpinned["status"], "unpinned")

    def test_check_drift_fail_on_drift_and_input_validation(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            manifest = tmp_path / "release-manifest.json"
            tokens = tmp_path / "canonical-tokens.json"
            manifest.write_text(
                json.dumps({"releaseTag": "v1.0.0", "sourceCommit": "a" * 40}), encoding="utf-8"
            )

            rc_drift = sdr.main(
                [
                    "check-drift",
                    "--manifest",
                    str(manifest),
                    "--canonical-tokens",
                    str(tokens),
                    "--latest-tag",
                    "v2.0.0",
                    "--latest-head",
                    "b" * 40,
                    "--fail-on-drift",
                ]
            )
            self.assertEqual(rc_drift, 1)

            rc_report_only = sdr.main(
                [
                    "check-drift",
                    "--manifest",
                    str(manifest),
                    "--canonical-tokens",
                    str(tokens),
                    "--latest-tag",
                    "v2.0.0",
                    "--latest-head",
                    "b" * 40,
                ]
            )
            self.assertEqual(rc_report_only, 0)

            rc_invalid = sdr.main(
                [
                    "check-drift",
                    "--manifest",
                    str(manifest),
                    "--canonical-tokens",
                    str(tokens),
                    "--latest-tag",
                    "v1.0.0",
                    "--latest-head",
                    "not-a-sha",
                ]
            )
            self.assertEqual(rc_invalid, 2)

    def test_echo_loop_guard_blocks_bots_and_trailers(self) -> None:
        skip_bot, reason_bot = sdr.is_echo_loop_commit("github-actions[bot]", "chore: update")
        self.assertTrue(skip_bot)
        self.assertIn("bot author", reason_bot)

        skip_trailer, reason_trailer = sdr.is_echo_loop_commit(
            "Jane Dev",
            "chore(design): sync\n\nDesign-Sync-Origin: linkpoint-design\n",
        )
        self.assertTrue(skip_trailer)
        self.assertIn("sync trailer", reason_trailer)

        skip_human, _ = sdr.is_echo_loop_commit("Jane Dev", "feat: add SwiftUI sheet")
        self.assertFalse(skip_human)

    def test_design_workflows_obey_security_and_echo_loop_guardrails(self) -> None:
        drift_wf = (sdr.REPO_ROOT / ".github" / "workflows" / "design-drift-check.yml").read_text(
            encoding="utf-8"
        )
        sync_wf = (sdr.REPO_ROOT / ".github" / "workflows" / "sync-design-tokens.yml").read_text(
            encoding="utf-8"
        )
        for wf in (drift_wf, sync_wf):
            self.assertIn("actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1", wf)
            self.assertIn("persist-credentials: false", wf)

        self.assertIn("verify-manifest", drift_wf)
        self.assertIn("--fail-on-drift", drift_wf)
        self.assertIn("EVENT_NAME: ${{ github.event_name }}", drift_wf)
        self.assertIn('if [ "${EVENT_NAME}" != "pull_request" ]; then', drift_wf)
        self.assertIn("Design-Sync-Origin: linkpoint-design", sync_wf)
        self.assertIn("Design-Sync-Direction: downstream", sync_wf)
        self.assertIn("Skip-Design-Upstream-Sync: true", sync_wf)


if __name__ == "__main__":
    unittest.main()
