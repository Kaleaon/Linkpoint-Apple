#!/usr/bin/env python3
"""Unit tests for Apple form-factor token parity and guardrail contract adapters."""

from __future__ import annotations

import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_form_factor_tokens_parity as ff_parity  # noqa: E402
import check_l10n_and_rtl_guardrails as rtl_guardrails  # noqa: E402


def _copy_form_factor_files(tmp_root: Path) -> None:
    for rel in (
        ff_parity.FORM_FACTOR_CONTRACT_REL,
        ff_parity.GUARDRAIL_CONTRACT_REL,
        ff_parity.ADAPTIVE_COCKPIT_REL,
        ff_parity.DESKTOP_SHELL_REL,
        ff_parity.LINKPOINT_APP_REL,
    ):
        src = REPO_ROOT / rel
        dst = tmp_root / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)


def _load_live_guardrail_contract() -> dict:
    return json.loads(
        (REPO_ROOT / ff_parity.GUARDRAIL_CONTRACT_REL).read_text(encoding="utf-8")
    )


class AppleFormFactorParityTests(unittest.TestCase):
    def test_live_repo_passes_form_factor_parity(self) -> None:
        errors = ff_parity.check_repo(REPO_ROOT)
        self.assertEqual(errors, [], msg="\n".join(errors))

    def test_fails_when_split_cockpit_breakpoint_diverges(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _copy_form_factor_files(root)
            cockpit_path = root / ff_parity.ADAPTIVE_COCKPIT_REL
            cockpit_path.write_text(
                cockpit_path.read_text(encoding="utf-8").replace(
                    "static let wideLayoutMinWidth: CGFloat = 840",
                    "static let wideLayoutMinWidth: CGFloat = 720",
                ),
                encoding="utf-8",
            )
            errors = ff_parity.check_repo(root)
            self.assertTrue(
                any("wideLayoutMinWidth" in err for err in errors),
                msg=f"Expected wideLayoutMinWidth error, got: {errors}",
            )

    def test_fails_when_macos_default_viewport_diverges(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _copy_form_factor_files(root)
            desktop_path = root / ff_parity.DESKTOP_SHELL_REL
            desktop_path.write_text(
                desktop_path.read_text(encoding="utf-8").replace(
                    "LpViewport(widthPx: 1280, heightPx: 800)",
                    "LpViewport(widthPx: 1024, heightPx: 768)",
                ),
                encoding="utf-8",
            )
            errors = ff_parity.check_repo(root)
            self.assertTrue(
                any("macOS initialViewport" in err for err in errors),
                msg=f"Expected macOS initialViewport error, got: {errors}",
            )

    def test_fails_when_detachable_window_id_diverges(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _copy_form_factor_files(root)
            desktop_path = root / ff_parity.DESKTOP_SHELL_REL
            desktop_path.write_text(
                desktop_path.read_text(encoding="utf-8").replace(
                    'case buildStudio = "linkpoint.window.build-studio"',
                    'case buildStudio = "linkpoint.window.builder"',
                ),
                encoding="utf-8",
            )
            errors = ff_parity.check_repo(root)
            self.assertTrue(
                any("LinkpointDesktopWindow IDs" in err for err in errors),
                msg=f"Expected LinkpointDesktopWindow IDs error, got: {errors}",
            )

    def test_fails_when_visionos_immersive_space_id_diverges(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _copy_form_factor_files(root)
            app_path = root / ff_parity.LINKPOINT_APP_REL
            app_path.write_text(
                app_path.read_text(encoding="utf-8").replace(
                    'static let immersiveSpaceId = "LinkpointImmersiveWorld"',
                    'static let immersiveSpaceId = "OtherImmersiveSpace"',
                ),
                encoding="utf-8",
            )
            errors = ff_parity.check_repo(root)
            self.assertTrue(
                any("immersiveSpaceId" in err for err in errors),
                msg=f"Expected immersiveSpaceId error, got: {errors}",
            )


class AppleGuardrailContractAdapterTests(unittest.TestCase):
    def test_theme_typography_adapter_reads_banned_colors_from_contract(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "Linkpoint").mkdir(parents=True)
            contract_path = root / ff_parity.GUARDRAIL_CONTRACT_REL
            contract_path.parent.mkdir(parents=True)
            contract = _load_live_guardrail_contract()
            contract["rawColors"]["apple"]["bannedColorLiterals"].append("purple")
            contract_path.write_text(json.dumps(contract, indent=2), encoding="utf-8")

            (root / "Linkpoint" / "SampleView.swift").write_text(
                "import SwiftUI\nstruct SampleView: View {\n    var body: some View { Color.purple }\n}\n",
                encoding="utf-8",
            )
            proc = subprocess.run(
                [sys.executable, str(REPO_ROOT / "scripts" / "check-theme-typography.py"), str(root)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("Color.purple", proc.stderr)

    def test_accessible_controls_adapter_reads_banned_controls_from_contract(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "Linkpoint").mkdir(parents=True)
            contract_path = root / ff_parity.GUARDRAIL_CONTRACT_REL
            contract_path.parent.mkdir(parents=True)
            contract = _load_live_guardrail_contract()
            contract["accessibleControlWrappers"]["apple"]["bannedRawControls"].append("Stepper")
            contract_path.write_text(json.dumps(contract, indent=2), encoding="utf-8")

            (root / "Linkpoint" / "SampleView.swift").write_text(
                'import SwiftUI\nstruct SampleView: View {\n    var body: some View { Stepper("Qty", value: .constant(1)) }\n}\n',
                encoding="utf-8",
            )
            proc = subprocess.run(
                ["sh", str(REPO_ROOT / "scripts" / "check-accessible-controls.sh"), str(root)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("raw Stepper(", proc.stderr)

    def test_focus_rings_adapter_reads_window_radius_from_contract(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "Linkpoint").mkdir(parents=True)
            (root / "scripts").mkdir(parents=True)
            (root / "scripts" / "plain-button-ceilings.txt").write_text("# empty\n", encoding="utf-8")
            contract_path = root / ff_parity.GUARDRAIL_CONTRACT_REL
            contract_path.parent.mkdir(parents=True)
            contract = _load_live_guardrail_contract()
            contract["focusRingPairing"]["apple"]["windowRadiusLines"] = 1
            contract_path.write_text(json.dumps(contract, indent=2), encoding="utf-8")

            (root / "Linkpoint" / "SampleView.swift").write_text(
                "import SwiftUI\n"
                "struct SampleView: View {\n"
                "    var body: some View {\n"
                "        Text(\"Hi\")\n"
                "            .focusable(true)\n"
                "            .padding()\n"
                "            .padding()\n"
                "            .linkpointFocusRing(isFocused: true)\n"
                "    }\n"
                "}\n",
                encoding="utf-8",
            )
            proc = subprocess.run(
                ["sh", str(REPO_ROOT / "scripts" / "check-focus-rings.sh"), str(root)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn(".focusable() without", proc.stderr)

    def test_rtl_guardrails_adapter_reads_banned_symbols_from_contract(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            lp = root / "Linkpoint"
            lp.mkdir(parents=True)
            contract_path = root / ff_parity.GUARDRAIL_CONTRACT_REL
            contract_path.parent.mkdir(parents=True)
            contract = _load_live_guardrail_contract()
            contract["rtlDirectionalSymbols"]["apple"]["bannedUnmirroredSymbols"].append(
                "arrow.right.circle"
            )
            contract_path.write_text(json.dumps(contract, indent=2), encoding="utf-8")

            (lp / "LocalizedStrings.swift").write_text("", encoding="utf-8")
            (lp / "Localizable.xcstrings").write_text(
                json.dumps({"sourceLanguage": "en", "strings": {}, "version": "1.0"}),
                encoding="utf-8",
            )
            (lp / "SampleView.swift").write_text(
                'let icon = Image(systemName: "arrow.right.circle")\n',
                encoding="utf-8",
            )
            violations = rtl_guardrails.check_repo(root)
            self.assertTrue(
                any(v.rule == "rtl-directional-symbol" and "arrow.right.circle" in v.message for v in violations),
                msg=f"Expected contract-driven arrow.right.circle violation, got: {violations}",
            )


if __name__ == "__main__":
    unittest.main()
