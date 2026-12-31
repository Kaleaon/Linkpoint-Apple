#!/usr/bin/env python3
"""Verify Linkpoint-Apple macOS, visionOS, and adaptive split-cockpit constants match synced form-factor-tokens.v1.json."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import sys

FORM_FACTOR_CONTRACT_REL = Path("tools/ci/contracts/form-factor-tokens.v1.json")
GUARDRAIL_CONTRACT_REL = Path("tools/ci/contracts/guardrail-contracts.v1.json")
ADAPTIVE_COCKPIT_REL = Path("Linkpoint/AdaptiveSplitCockpit.swift")
DESKTOP_SHELL_REL = Path("Linkpoint/DesktopShellControls.swift")
LINKPOINT_APP_REL = Path("Linkpoint/LinkpointApp.swift")


def _extract_swift_number(text: str, name: str) -> float | None:
    match = re.search(rf"\bstatic\s+let\s+{re.escape(name)}\b[^=]*=\s*([0-9]+(?:\.[0-9]+)?)\b", text)
    return float(match.group(1)) if match else None


def _extract_swift_string(text: str, name: str) -> str | None:
    match = re.search(rf'\bstatic\s+let\s+{re.escape(name)}\b[^=]*=\s*"([^"]+)"', text)
    return match.group(1) if match else None


def _extract_swift_bool(text: str, name: str) -> bool | None:
    match = re.search(rf"\bstatic\s+let\s+{re.escape(name)}\b[^=]*=\s*(true|false)\b", text)
    if not match:
        return None
    return match.group(1) == "true"


def check_repo(repo_root: Path) -> list[str]:
    errors: list[str] = []

    ff_path = repo_root / FORM_FACTOR_CONTRACT_REL
    gr_path = repo_root / GUARDRAIL_CONTRACT_REL
    cockpit_path = repo_root / ADAPTIVE_COCKPIT_REL
    desktop_path = repo_root / DESKTOP_SHELL_REL
    app_path = repo_root / LINKPOINT_APP_REL

    for rel, path in (
        (FORM_FACTOR_CONTRACT_REL, ff_path),
        (GUARDRAIL_CONTRACT_REL, gr_path),
        (ADAPTIVE_COCKPIT_REL, cockpit_path),
        (DESKTOP_SHELL_REL, desktop_path),
        (LINKPOINT_APP_REL, app_path),
    ):
        if not path.is_file():
            errors.append(f"Missing required file: {rel.as_posix()}")

    if errors:
        return errors

    try:
        ff = json.loads(ff_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        return [f"{FORM_FACTOR_CONTRACT_REL.as_posix()}: invalid JSON: {exc}"]

    try:
        json.loads(gr_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        return [f"{GUARDRAIL_CONTRACT_REL.as_posix()}: invalid JSON: {exc}"]

    desktop_spatial = ff.get("desktopAndSpatial", {})
    cockpit_cfg = desktop_spatial.get("adaptiveSplitCockpit", {})
    macos_cfg = desktop_spatial.get("macOs", {})
    vision_cfg = desktop_spatial.get("visionOs", {})

    cockpit_text = cockpit_path.read_text(encoding="utf-8")
    desktop_text = desktop_path.read_text(encoding="utf-8")
    app_text = app_path.read_text(encoding="utf-8")

    # 1. AdaptiveSplitCockpit.swift geometry parity
    for swift_name, json_key in (
        ("wideLayoutMinWidth", "wideLayoutMinWidthPt"),
        ("minPaneWidth", "minPaneWidthPt"),
        ("maxPaneWidth", "maxPaneWidthPt"),
        ("minTouchTarget", "minTouchTargetPt"),
        ("toggleRailWidth", "toggleRailWidthPt"),
    ):
        actual = _extract_swift_number(cockpit_text, swift_name)
        expected = cockpit_cfg.get(json_key)
        if actual is None or expected is None or abs(actual - float(expected)) > 1e-6:
            errors.append(
                f"{ADAPTIVE_COCKPIT_REL.as_posix()}: {swift_name}={actual!r} does not match "
                f"{FORM_FACTOR_CONTRACT_REL.as_posix()} adaptiveSplitCockpit.{json_key}={expected!r}"
            )

    actual_default_visible = _extract_swift_bool(cockpit_text, "defaultVisible")
    if actual_default_visible != cockpit_cfg.get("defaultVisible"):
        errors.append(
            f"{ADAPTIVE_COCKPIT_REL.as_posix()}: defaultVisible={actual_default_visible!r} does not match "
            f"{FORM_FACTOR_CONTRACT_REL.as_posix()} ({cockpit_cfg.get('defaultVisible')!r})"
        )

    for swift_name, json_key in (
        ("paneTestTag", "paneTestTag"),
        ("collapseTestTag", "collapseTestTag"),
        ("toggleIdentifier", "toggleIdentifier"),
    ):
        actual_str = _extract_swift_string(cockpit_text, swift_name)
        expected_str = cockpit_cfg.get(json_key)
        if actual_str != expected_str:
            errors.append(
                f"{ADAPTIVE_COCKPIT_REL.as_posix()}: {swift_name}={actual_str!r} does not match "
                f"{FORM_FACTOR_CONTRACT_REL.as_posix()} adaptiveSplitCockpit.{json_key}={expected_str!r}"
            )

    pane_block = re.search(r"enum\s+SplitCockpitPane\b[^{]*\{(.*?)\n\s*var\s+id:", cockpit_text, re.DOTALL)
    actual_panes = re.findall(r"\bcase\s+([a-zA-Z0-9_]+)\b", pane_block.group(1)) if pane_block else []
    expected_panes = cockpit_cfg.get("panes", [])
    if actual_panes != expected_panes:
        errors.append(
            f"{ADAPTIVE_COCKPIT_REL.as_posix()}: SplitCockpitPane cases {actual_panes!r} do not match "
            f"{FORM_FACTOR_CONTRACT_REL.as_posix()} adaptiveSplitCockpit.panes={expected_panes!r}"
        )

    # 2. DesktopShellControls.swift macOS detachable windows, viewports, and drag thresholds
    actual_window_ids = re.findall(r'case\s+\w+\s*=\s*"(linkpoint\.window\.[a-z0-9-]+)"', desktop_text)
    expected_window_ids = macos_cfg.get("detachableWindowIds", [])
    if actual_window_ids != expected_window_ids:
        errors.append(
            f"{DESKTOP_SHELL_REL.as_posix()}: LinkpointDesktopWindow IDs {actual_window_ids!r} do not match "
            f"{FORM_FACTOR_CONTRACT_REL.as_posix()} macOs.detachableWindowIds={expected_window_ids!r}"
        )

    default_vp = macos_cfg.get("defaultViewportPx", {})
    expected_mac_vp = (default_vp.get("width"), default_vp.get("height"))
    mac_vp_match = re.search(
        r"#if\s+os\(macOS\)\s+return\s+LpViewport\(widthPx:\s*(\d+),\s*heightPx:\s*(\d+)\)",
        desktop_text,
    )
    actual_mac_vp = (int(mac_vp_match.group(1)), int(mac_vp_match.group(2))) if mac_vp_match else None
    if actual_mac_vp != expected_mac_vp:
        errors.append(
            f"{DESKTOP_SHELL_REL.as_posix()}: macOS initialViewport={actual_mac_vp!r} does not match "
            f"{FORM_FACTOR_CONTRACT_REL.as_posix()} macOs.defaultViewportPx={expected_mac_vp!r}"
        )

    compact_vp = macos_cfg.get("compactFallbackViewportPx", {})
    expected_compact_vp = (compact_vp.get("width"), compact_vp.get("height"))
    compact_vp_match = re.search(
        r"#else\s+return\s+LpViewport\(widthPx:\s*(\d+),\s*heightPx:\s*(\d+)\)",
        desktop_text,
    )
    actual_compact_vp = (
        (int(compact_vp_match.group(1)), int(compact_vp_match.group(2))) if compact_vp_match else None
    )
    if actual_compact_vp != expected_compact_vp:
        errors.append(
            f"{DESKTOP_SHELL_REL.as_posix()}: compact fallback initialViewport={actual_compact_vp!r} does not match "
            f"{FORM_FACTOR_CONTRACT_REL.as_posix()} macOs.compactFallbackViewportPx={expected_compact_vp!r}"
        )

    for swift_name, json_key in (
        ("secondaryDragThresholdPt", "secondaryDragThresholdPt"),
        ("middleDragThresholdPt", "middleDragThresholdPt"),
    ):
        actual = _extract_swift_number(desktop_text, swift_name)
        expected = macos_cfg.get(json_key)
        if actual is None or expected is None or abs(actual - float(expected)) > 1e-6:
            errors.append(
                f"{DESKTOP_SHELL_REL.as_posix()}: {swift_name}={actual!r} does not match "
                f"{FORM_FACTOR_CONTRACT_REL.as_posix()} macOs.{json_key}={expected!r}"
            )

    # 3. visionOS spatial chrome parity
    actual_immersive_id = _extract_swift_string(app_text, "immersiveSpaceId")
    expected_immersive_id = vision_cfg.get("immersiveSpaceId")
    if actual_immersive_id != expected_immersive_id:
        errors.append(
            f"{LINKPOINT_APP_REL.as_posix()}: immersiveSpaceId={actual_immersive_id!r} does not match "
            f"{FORM_FACTOR_CONTRACT_REL.as_posix()} visionOs.immersiveSpaceId={expected_immersive_id!r}"
        )

    min_touch = _extract_swift_number(cockpit_text, "minTouchTarget")
    min_gaze = vision_cfg.get("minAngularGazeTargetPt")
    if min_touch is None or min_gaze is None or min_touch < float(min_gaze):
        errors.append(
            f"{ADAPTIVE_COCKPIT_REL.as_posix()}: minTouchTarget={min_touch!r} is below "
            f"{FORM_FACTOR_CONTRACT_REL.as_posix()} visionOs.minAngularGazeTargetPt={min_gaze!r}"
        )

    return errors


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Verify macOS, visionOS, and adaptive split-cockpit constants against synced form-factor-tokens.v1.json."
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path(__file__).resolve().parents[2],
        help="Path to repository root.",
    )
    args = parser.parse_args(argv)
    errors = check_repo(args.repo_root.resolve())
    if errors:
        print(
            f"[check_form_factor_tokens_parity] FAIL: {len(errors)} parity violation(s):",
            file=sys.stderr,
        )
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1
    print(
        "[check_form_factor_tokens_parity] OK: AdaptiveSplitCockpit (840pt breakpoint, 5 panes), "
        "macOS chrome (1280x800 viewport, 4 detachable windows), and visionOS spatial contracts match synced form-factor-tokens.v1.json."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
