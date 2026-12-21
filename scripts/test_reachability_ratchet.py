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

    def test_extract_policy_member_symbols_filters_private_and_protocol_helpers(self) -> None:
        source = """
        protocol SomeProtocol {
            func protocolRequirement()
        }

        private enum HiddenPolicy {
            static func invisibleHelper() {}
        }

        enum SamplePolicy {
            static let threshold = 10
            static var mutableFlag = false
            let instanceStoredProp = 1
            var instanceComputedProp: Int { 2 }
            static func resolveAction() -> Int { 0 }
            public func instanceEntry() {}
            mutating func updateState() {}
            private static func internalHelper() {}
            fileprivate func fileHelper() {}
            static func == (lhs: SamplePolicy, rhs: SamplePolicy) -> Bool { true }
            func hash(into hasher: inout Hasher) {}
            func encode(to encoder: Encoder) throws {}
        }

        extension SamplePolicy {
            static func extendedHelper() {}
        }
        """
        stripped = check_policy.strip_comments_and_strings(source)
        extracted = check_policy.extract_policy_member_symbols(stripped)
        qualified = [q for q, _ in extracted]
        self.assertEqual(
            qualified,
            [
                "SamplePolicy.extendedHelper",
                "SamplePolicy.instanceEntry",
                "SamplePolicy.mutableFlag",
                "SamplePolicy.resolveAction",
                "SamplePolicy.threshold",
                "SamplePolicy.updateState",
            ],
        )

    def test_compute_policy_symbol_reachability_detects_and_clears_uncalled_symbol(self) -> None:
        policy_src = """
        enum OutfitActionPolicy {
            static func existingCaller() {}
            static func uncalledHelper() {}
        }
        """
        view_without_caller = """
        struct OutfitsView {
            func run() { OutfitActionPolicy.existingCaller() }
        }
        """
        view_with_caller = """
        struct OutfitsView {
            func run() {
                OutfitActionPolicy.existingCaller()
                OutfitActionPolicy.uncalledHelper()
            }
        }
        """
        wired = {"Linkpoint/OutfitActionPolicy.swift"}
        non_policy = {"Linkpoint/OutfitsView.swift"}

        _, unwired_before = check_policy.compute_policy_symbol_reachability(
            wired,
            {
                "Linkpoint/OutfitActionPolicy.swift": check_policy.strip_comments_and_strings(policy_src),
                "Linkpoint/OutfitsView.swift": check_policy.strip_comments_and_strings(view_without_caller),
            },
            non_policy,
        )
        self.assertEqual(
            unwired_before,
            {"Linkpoint/OutfitActionPolicy.swift": ["OutfitActionPolicy.uncalledHelper"]},
        )

        _, unwired_after = check_policy.compute_policy_symbol_reachability(
            wired,
            {
                "Linkpoint/OutfitActionPolicy.swift": check_policy.strip_comments_and_strings(policy_src),
                "Linkpoint/OutfitsView.swift": check_policy.strip_comments_and_strings(view_with_caller),
            },
            non_policy,
        )
        self.assertEqual(unwired_after, {})

    def test_validate_unwired_policy_symbols_enforces_ceiling_slack_and_stale(self) -> None:
        wired = {"Linkpoint/APolicy.swift"}
        actual = {"Linkpoint/APolicy.swift": ["APolicy.foo"]}

        # Exact zero-slack match passes
        ok_baseline = {
            "max_unwired_policy_symbols": 1,
            "unwired_policy_symbols": {"Linkpoint/APolicy.swift": ["APolicy.foo"]},
        }
        self.assertEqual(
            check_policy.validate_unwired_policy_symbols(ok_baseline, wired, actual),
            [],
        )

        # Unlisted new uncalled symbol fails
        actual_with_new = {"Linkpoint/APolicy.swift": ["APolicy.foo", "APolicy.bar"]}
        errs_new = check_policy.validate_unwired_policy_symbols(ok_baseline, wired, actual_with_new)
        self.assertTrue(any("APolicy.bar" in e for e in errs_new))
        self.assertTrue(any("exceeds" in e for e in errs_new))

        # Stale wired symbol + ceiling slack fails
        errs_stale = check_policy.validate_unwired_policy_symbols(ok_baseline, wired, {})
        self.assertTrue(any("Stale unwired_policy_symbols" in e for e in errs_stale))
        self.assertTrue(any("exceeds actual unwired" in e for e in errs_stale))

        # Duplicate symbol in list fails
        dup_baseline = {
            "max_unwired_policy_symbols": 1,
            "unwired_policy_symbols": {"Linkpoint/APolicy.swift": ["APolicy.foo", "APolicy.foo"]},
        }
        errs_dup = check_policy.validate_unwired_policy_symbols(dup_baseline, wired, actual)
        self.assertTrue(any("Duplicate symbol" in e for e in errs_dup))

    def test_no_new_baseline_entries_forbids_new_symbols_and_ceiling_increases(self) -> None:
        base_json = json.dumps(
            {
                "max_unwired_policies": 1,
                "unwired_policies": {"Linkpoint/OldPolicy.swift": {}},
                "max_unwired_policy_symbols": 2,
                "unwired_policy_symbols": {
                    "Linkpoint/APolicy.swift": ["APolicy.oldOne", "APolicy.oldTwo"],
                },
            }
        )
        fake_proc = mock.Mock(returncode=0, stdout=base_json, stderr="")
        with mock.patch.object(check_policy.subprocess, "run", return_value=fake_proc):
            # Removing a symbol and lowering ceiling is allowed
            errs_ok = check_policy.check_no_new_baseline_entries(
                {"Linkpoint/OldPolicy.swift": {}},
                1,
                "origin/main",
                "scripts/policy-reachability-baseline.json",
                current_unwired_symbols={"Linkpoint/APolicy.swift": ["APolicy.oldOne"]},
                current_max_symbols=1,
            )
            self.assertEqual(errs_ok, [])

            # Adding a new uncalled symbol and raising ceiling is forbidden
            errs_bad = check_policy.check_no_new_baseline_entries(
                {"Linkpoint/OldPolicy.swift": {}},
                1,
                "origin/main",
                "scripts/policy-reachability-baseline.json",
                current_unwired_symbols={
                    "Linkpoint/APolicy.swift": ["APolicy.oldOne", "APolicy.oldTwo", "APolicy.newDead"],
                },
                current_max_symbols=3,
            )
            self.assertEqual(len(errs_bad), 2)
            self.assertIn("APolicy.newDead", errs_bad[0])
            self.assertIn("max_unwired_policy_symbols increased from 2", errs_bad[1])

        # Base ref predating unwired_policy_symbols does not fail on initial introduction
        legacy_base_json = json.dumps(
            {
                "max_unwired_policies": 2,
                "unwired_policies": {
                    "Linkpoint/OldPolicy.swift": {},
                    "Linkpoint/WiredNowPolicy.swift": {},
                },
            }
        )
        legacy_proc = mock.Mock(returncode=0, stdout=legacy_base_json, stderr="")
        with mock.patch.object(check_policy.subprocess, "run", return_value=legacy_proc):
            errs_legacy = check_policy.check_no_new_baseline_entries(
                {"Linkpoint/OldPolicy.swift": {}},
                1,
                "origin/main",
                "scripts/policy-reachability-baseline.json",
                current_unwired_symbols={"Linkpoint/APolicy.swift": ["APolicy.oldOne"]},
                current_max_symbols=1,
            )
            self.assertEqual(errs_legacy, [])

    def test_no_new_baseline_entries_allows_graduated_policy_symbols_and_rejects_excess(self) -> None:
        base_json = json.dumps(
            {
                "max_unwired_policies": 2,
                "unwired_policies": {
                    "Linkpoint/OldPolicy.swift": {},
                    "Linkpoint/GraduatedPolicy.swift": {},
                },
                "max_unwired_policy_symbols": 2,
                "unwired_policy_symbols": {
                    "Linkpoint/APolicy.swift": ["APolicy.oldOne", "APolicy.oldTwo"],
                },
            }
        )
        fake_proc = mock.Mock(returncode=0, stdout=base_json, stderr="")
        with mock.patch.object(check_policy.subprocess, "run", return_value=fake_proc):
            # Graduating GraduatedPolicy.swift out of unwired_policies may carry its
            # remaining unwired symbols into unwired_policy_symbols without violating the ratchet.
            errs_ok = check_policy.check_no_new_baseline_entries(
                {"Linkpoint/OldPolicy.swift": {}},
                1,
                "origin/main",
                "scripts/policy-reachability-baseline.json",
                current_unwired_symbols={
                    "Linkpoint/APolicy.swift": ["APolicy.oldOne", "APolicy.oldTwo"],
                    "Linkpoint/GraduatedPolicy.swift": [
                        "GraduatedPolicy.helperA",
                        "GraduatedPolicy.helperB",
                    ],
                },
                current_max_symbols=4,
            )
            self.assertEqual(errs_ok, [])

            # Non-graduated new symbols and ceilings above base + graduated remain forbidden.
            errs_bad = check_policy.check_no_new_baseline_entries(
                {"Linkpoint/OldPolicy.swift": {}},
                1,
                "origin/main",
                "scripts/policy-reachability-baseline.json",
                current_unwired_symbols={
                    "Linkpoint/APolicy.swift": [
                        "APolicy.oldOne",
                        "APolicy.oldTwo",
                        "APolicy.newDead",
                    ],
                    "Linkpoint/GraduatedPolicy.swift": [
                        "GraduatedPolicy.helperA",
                        "GraduatedPolicy.helperB",
                    ],
                },
                current_max_symbols=5,
            )
            self.assertEqual(len(errs_bad), 2)
            self.assertIn("APolicy.newDead", errs_bad[0])
            self.assertIn("max_unwired_policy_symbols increased", errs_bad[1])

    def test_no_new_baseline_entries_allows_preexisting_base_unwired_symbols_and_rejects_pr_regressions(
        self,
    ) -> None:
        base_json = json.dumps(
            {
                "max_unwired_policies": 1,
                "unwired_policies": {"Linkpoint/OldPolicy.swift": {}},
                "max_unwired_policy_symbols": 1,
                "unwired_policy_symbols": {
                    "Linkpoint/APolicy.swift": ["APolicy.oldOne"],
                },
            }
        )
        base_policy_swift = (
            "enum APolicy {\n"
            "    static func oldOne() {}\n"
            "    static func preExistingDead() {}\n"
            "    static func previouslyWired() {}\n"
            "}\n"
        )
        base_caller_swift = "func run() { APolicy.previouslyWired() }\n"

        def fake_run(cmd, **_kwargs):
            if cmd[:2] == ["git", "show"]:
                spec = cmd[2]
                if spec == "origin/main:scripts/policy-reachability-baseline.json":
                    return mock.Mock(returncode=0, stdout=base_json, stderr="")
                if spec == "origin/main:Linkpoint/APolicy.swift":
                    return mock.Mock(returncode=0, stdout=base_policy_swift, stderr="")
                if spec == "origin/main:Linkpoint/Caller.swift":
                    return mock.Mock(returncode=0, stdout=base_caller_swift, stderr="")
                return mock.Mock(returncode=128, stdout="", stderr="missing")
            if cmd[:2] == ["git", "grep"]:
                sym = cmd[5]
                if sym == "preExistingDead":
                    return mock.Mock(
                        returncode=0,
                        stdout="origin/main:Linkpoint/APolicy.swift\n",
                        stderr="",
                    )
                if sym == "previouslyWired":
                    return mock.Mock(
                        returncode=0,
                        stdout=(
                            "origin/main:Linkpoint/APolicy.swift\n"
                            "origin/main:Linkpoint/Caller.swift\n"
                        ),
                        stderr="",
                    )
                return mock.Mock(returncode=1, stdout="", stderr="")
            return mock.Mock(returncode=1, stdout="", stderr="unexpected")

        with mock.patch.object(check_policy.subprocess, "run", side_effect=fake_run):
            # Reconciling a symbol that was already declared and unwired in base_ref is allowed.
            errs_ok = check_policy.check_no_new_baseline_entries(
                {"Linkpoint/OldPolicy.swift": {}},
                1,
                "origin/main",
                "scripts/policy-reachability-baseline.json",
                current_unwired_symbols={
                    "Linkpoint/APolicy.swift": ["APolicy.oldOne", "APolicy.preExistingDead"],
                },
                current_max_symbols=2,
            )
            self.assertEqual(errs_ok, [])

            # Disconnecting a symbol that had a live caller in base_ref, or adding a brand-new
            # unwired symbol in the PR, remains strictly forbidden.
            errs_bad = check_policy.check_no_new_baseline_entries(
                {"Linkpoint/OldPolicy.swift": {}},
                1,
                "origin/main",
                "scripts/policy-reachability-baseline.json",
                current_unwired_symbols={
                    "Linkpoint/APolicy.swift": [
                        "APolicy.oldOne",
                        "APolicy.preExistingDead",
                        "APolicy.previouslyWired",
                        "APolicy.prNewDead",
                    ],
                },
                current_max_symbols=4,
            )
            self.assertEqual(len(errs_bad), 2)
            self.assertIn("APolicy.previouslyWired", errs_bad[0])
            self.assertIn("APolicy.prNewDead", errs_bad[0])
            self.assertNotIn("APolicy.preExistingDead", errs_bad[0])
            self.assertIn("max_unwired_policy_symbols increased", errs_bad[1])


if __name__ == "__main__":
    unittest.main()
