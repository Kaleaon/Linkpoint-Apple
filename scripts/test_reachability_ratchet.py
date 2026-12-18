#!/usr/bin/env python3
"""Unit tests for the hardened reachability CI ratchet scripts."""

from __future__ import annotations

import importlib.util
import json
import pathlib
import tempfile
import unittest
from unittest import mock

SCRIPTS_DIR = pathlib.Path(__file__).resolve().parent


def _load_module(name: str, filename: str):
    spec = importlib.util.spec_from_file_location(name, SCRIPTS_DIR / filename)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


check_reachability = _load_module("check_reachability", "check-reachability.py")
check_policy = _load_module("check_policy_reachability", "check-policy-reachability.py")


class ReachabilityRatchetTests(unittest.TestCase):
    def test_duplicate_json_keys_rejected_in_allowlist_and_baseline(self) -> None:
        raw = '{"unwired_policies": {"Linkpoint/A.swift": {}, "Linkpoint/A.swift": {}}}'
        with self.assertRaises(check_reachability.DuplicateJsonKeyError):
            check_reachability.load_json_strict(raw, "allowlist.json")
        with self.assertRaises(check_policy.DuplicateJsonKeyError):
            check_policy.load_json_strict(raw, "baseline.json")

    def test_valid_json_loads_cleanly(self) -> None:
        raw = '{"max_deferred_files": 1, "deferred_files": {"Linkpoint/FooPolicy.swift": {}}}'
        parsed = check_reachability.load_json_strict(raw, "allowlist.json")
        self.assertEqual(parsed["max_deferred_files"], 1)

    def test_cross_file_parity_detects_drift_in_both_directions(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            tmp = pathlib.Path(tmpdir)
            baseline_file = tmp / "policy-reachability-baseline.json"
            allowlist_file = tmp / "reachability-allowlist.json"

            baseline_file.write_text(
                json.dumps(
                    {
                        "max_unwired_policies": 2,
                        "unwired_policies": {
                            "Linkpoint/APolicy.swift": {},
                            "Linkpoint/OnlyBaselinePolicy.swift": {},
                        },
                    }
                ),
                encoding="utf-8",
            )
            allowlist_file.write_text(
                json.dumps(
                    {
                        "max_deferred_files": 3,
                        "deferred_files": {
                            "Linkpoint/APolicy.swift": {},
                            "Linkpoint/OnlyAllowlistPolicy.swift": {},
                            "Linkpoint/NonPolicyHelper.swift": {},
                        },
                    }
                ),
                encoding="utf-8",
            )

            with mock.patch.object(check_reachability, "REPO_ROOT", tmp):
                errs = check_reachability.check_cross_file_parity(
                    {
                        "Linkpoint/APolicy.swift": {},
                        "Linkpoint/OnlyAllowlistPolicy.swift": {},
                        "Linkpoint/NonPolicyHelper.swift": {},
                    },
                    baseline_file,
                )
            self.assertEqual(len(errs), 2)
            self.assertIn("OnlyAllowlistPolicy.swift", errs[0])
            self.assertIn("OnlyBaselinePolicy.swift", errs[1])

            with mock.patch.object(check_policy, "REPO_ROOT", tmp):
                errs_policy = check_policy.check_cross_file_parity(
                    {
                        "Linkpoint/APolicy.swift": {},
                        "Linkpoint/OnlyBaselinePolicy.swift": {},
                    },
                    allowlist_file,
                )
            self.assertEqual(len(errs_policy), 2)
            self.assertIn("OnlyAllowlistPolicy.swift", errs_policy[0])
            self.assertIn("OnlyBaselinePolicy.swift", errs_policy[1])

    def test_cross_file_parity_passes_when_policy_sets_match(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            tmp = pathlib.Path(tmpdir)
            baseline_file = tmp / "policy-reachability-baseline.json"
            allowlist_file = tmp / "reachability-allowlist.json"

            baseline_file.write_text(
                json.dumps(
                    {
                        "max_unwired_policies": 1,
                        "unwired_policies": {"Linkpoint/APolicy.swift": {}},
                    }
                ),
                encoding="utf-8",
            )
            allowlist_file.write_text(
                json.dumps(
                    {
                        "max_deferred_files": 2,
                        "deferred_files": {
                            "Linkpoint/APolicy.swift": {},
                            "Linkpoint/NonPolicyHelper.swift": {},
                        },
                    }
                ),
                encoding="utf-8",
            )

            with mock.patch.object(check_reachability, "REPO_ROOT", tmp):
                self.assertEqual(
                    check_reachability.check_cross_file_parity(
                        {
                            "Linkpoint/APolicy.swift": {},
                            "Linkpoint/NonPolicyHelper.swift": {},
                        },
                        baseline_file,
                    ),
                    [],
                )
            with mock.patch.object(check_policy, "REPO_ROOT", tmp):
                self.assertEqual(
                    check_policy.check_cross_file_parity(
                        {"Linkpoint/APolicy.swift": {}},
                        allowlist_file,
                    ),
                    [],
                )

    def test_no_new_allowlist_entries_forbids_additions_and_ceiling_increases(self) -> None:
        base_json = json.dumps(
            {
                "max_deferred_files": 1,
                "deferred_files": {"Linkpoint/OldPolicy.swift": {}},
            }
        )
        fake_proc = mock.Mock(returncode=0, stdout=base_json, stderr="")
        with mock.patch.object(check_reachability.subprocess, "run", return_value=fake_proc):
            errs = check_reachability.check_no_new_allowlist_entries(
                {
                    "Linkpoint/OldPolicy.swift": {},
                    "Linkpoint/NewPolicy.swift": {},
                },
                2,
                "origin/main",
                "scripts/reachability-allowlist.json",
            )
        self.assertEqual(len(errs), 2)
        self.assertIn("NewPolicy.swift", errs[0])
        self.assertIn("increased from 1", errs[1])

    def test_no_new_baseline_entries_forbids_additions_and_allows_removals(self) -> None:
        base_json = json.dumps(
            {
                "max_unwired_policies": 2,
                "unwired_policies": {
                    "Linkpoint/APolicy.swift": {},
                    "Linkpoint/BPolicy.swift": {},
                },
            }
        )
        fake_proc = mock.Mock(returncode=0, stdout=base_json, stderr="")
        with mock.patch.object(check_policy.subprocess, "run", return_value=fake_proc):
            errs_ok = check_policy.check_no_new_baseline_entries(
                {"Linkpoint/APolicy.swift": {}},
                1,
                "origin/main",
                "scripts/policy-reachability-baseline.json",
            )
            self.assertEqual(errs_ok, [])

            errs_bad = check_policy.check_no_new_baseline_entries(
                {
                    "Linkpoint/APolicy.swift": {},
                    "Linkpoint/NewPolicy.swift": {},
                },
                2,
                "origin/main",
                "scripts/policy-reachability-baseline.json",
            )
            self.assertEqual(len(errs_bad), 1)
            self.assertIn("NewPolicy.swift", errs_bad[0])

    def test_required_policy_symbols_catches_disconnected_helpers(self) -> None:
        stripped = {
            "Linkpoint/RlvaSharedFolderPolicy.swift": (
                "enum RlvaCameraClampPolicy {}\n"
                "func visionSphereState() {}\n"
            ),
            "Linkpoint/WorldPickActionPolicy.swift": "let _ = visionSphereState()\n",
            "Linkpoint/CameraRigCouplingPolicy.swift": "let _ = RlvaCameraClampPolicy.self\n",
        }
        required = {
            "Linkpoint/RlvaSharedFolderPolicy.swift": [
                {
                    "symbol": "RlvaCameraClampPolicy",
                    "reason": "must be called by camera rig",
                },
                {
                    "symbol": "visionSphereState",
                    "exclude_callers": ["Linkpoint/WorldPickActionPolicy.swift"],
                    "reason": "must be called outside audit badge",
                },
            ]
        }
        checked, errs = check_policy.check_required_policy_symbols(required, stripped)
        self.assertEqual(checked, 2)
        self.assertEqual(len(errs), 1)
        self.assertIn("visionSphereState", errs[0])

        stripped["Linkpoint/WorldViewportHostView.swift"] = "let _ = visionSphereState()\n"
        checked_ok, errs_ok = check_policy.check_required_policy_symbols(required, stripped)
        self.assertEqual(checked_ok, 2)
        self.assertEqual(errs_ok, [])


if __name__ == "__main__":
    unittest.main()
