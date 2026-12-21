#!/usr/bin/env python3
"""Static guardrail verifying visionOS xcrun vtool platform identifiers.

Apple cctools (misc/vtool.c kPlatforms) accepts:
  - visionOS device (PLATFORM_VISIONOS): "visionos" or "11"
  - visionOS Simulator (PLATFORM_VISIONOSSIMULATOR): "visionossim" or "12"

Invalid spellings such as "visionossimulator", "xrsimulator", or "xros" fail
on macOS runners only after several minutes of Kotlin/Native compilation. This
check validates synthesize_xros_framework calls in
scripts/build-linkpoint-base-xcframework.sh (and any literal
`vtool -set-build-version` platform arguments in scripts/*.sh) during lint.
"""

from __future__ import annotations

import pathlib
import shlex
import sys

VALID_VISIONOS_VTOOL_PLATFORMS = frozenset({"visionos", "visionossim", "11", "12"})

EXPECTED_PLATFORM_BY_PLIST = {
    "XROS": frozenset({"visionos", "11"}),
    "XRSimulator": frozenset({"visionossim", "12"}),
}

# Valid cctools vtool platform names / numeric IDs accepted by -set-build-version.
VALID_ALL_VTOOL_PLATFORMS = frozenset(
    {
        "macos",
        "ios",
        "tvos",
        "watchos",
        "bridgeos",
        "maccatalyst",
        "iossim",
        "tvossim",
        "watchossim",
        "driverkit",
        "visionos",
        "visionossim",
        "firmware",
        "sepos",
        "1",
        "2",
        "3",
        "4",
        "5",
        "6",
        "7",
        "8",
        "9",
        "10",
        "11",
        "12",
        "13",
        "14",
    }
)


def is_shell_variable(token: str) -> bool:
    return "$" in token


def check_build_script(script_path: pathlib.Path) -> tuple[list[str], int]:
    errors: list[str] = []
    call_count = 0

    if not script_path.is_file():
        return [f"{script_path}: file not found"], 0

    lines = script_path.read_text(encoding="utf-8").splitlines()
    for lineno, raw_line in enumerate(lines, start=1):
        stripped = raw_line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if stripped.startswith("synthesize_xros_framework()"):
            continue

        try:
            tokens = shlex.split(raw_line, comments=True)
        except ValueError:
            # Skip lines with shell syntax (e.g. heredocs/unbalanced quotes on
            # unrelated lines) unless they mention synthesize_xros_framework.
            if "synthesize_xros_framework" in stripped:
                errors.append(
                    f"{script_path}:{lineno}: failed to parse synthesize_xros_framework invocation"
                )
            continue

        if not tokens or tokens[0] != "synthesize_xros_framework":
            continue

        call_count += 1
        if len(tokens) < 5:
            errors.append(
                f"{script_path}:{lineno}: synthesize_xros_framework expects 4 arguments "
                f"(src_fw, dst_fw, vtool_platform, plist_platform), got {len(tokens) - 1}"
            )
            continue

        vtool_platform = tokens[3]
        plist_platform = tokens[4]

        if vtool_platform not in VALID_VISIONOS_VTOOL_PLATFORMS:
            allowed = ", ".join(sorted(VALID_VISIONOS_VTOOL_PLATFORMS))
            errors.append(
                f"{script_path}:{lineno}: invalid vtool platform {vtool_platform!r} "
                f"(allowed: {allowed})"
            )
            continue

        expected_for_plist = EXPECTED_PLATFORM_BY_PLIST.get(plist_platform)
        if expected_for_plist is not None and vtool_platform not in expected_for_plist:
            expected_str = ", ".join(sorted(expected_for_plist))
            errors.append(
                f"{script_path}:{lineno}: vtool platform {vtool_platform!r} does not match "
                f"plist platform {plist_platform!r} (expected one of: {expected_str})"
            )

    if call_count == 0:
        errors.append(
            f"{script_path}: no synthesize_xros_framework invocations found"
        )

    return errors, call_count


def check_literal_vtool_calls(script_paths: list[pathlib.Path]) -> list[str]:
    errors: list[str] = []
    for script_path in script_paths:
        if not script_path.is_file():
            continue
        lines = script_path.read_text(encoding="utf-8").splitlines()
        for lineno, raw_line in enumerate(lines, start=1):
            stripped = raw_line.strip()
            if not stripped or stripped.startswith("#"):
                continue
            if "-set-build-version" not in stripped:
                continue
            try:
                tokens = shlex.split(raw_line, comments=True)
            except ValueError:
                continue
            for idx, token in enumerate(tokens):
                if token == "-set-build-version" and idx + 1 < len(tokens):
                    platform_arg = tokens[idx + 1]
                    if is_shell_variable(platform_arg):
                        continue
                    if platform_arg not in VALID_ALL_VTOOL_PLATFORMS:
                        errors.append(
                            f"{script_path}:{lineno}: invalid literal vtool -set-build-version "
                            f"platform {platform_arg!r}"
                        )
    return errors


def main(argv: list[str]) -> int:
    repo_root = pathlib.Path(__file__).resolve().parent.parent

    if len(argv) > 2:
        print(f"Usage: {argv[0]} [path-to-build-linkpoint-base-xcframework.sh]", file=sys.stderr)
        return 2

    if len(argv) == 2:
        target_script = pathlib.Path(argv[1])
        scripts_to_scan = [target_script]
    else:
        target_script = repo_root / "scripts" / "build-linkpoint-base-xcframework.sh"
        scripts_to_scan = sorted((repo_root / "scripts").glob("*.sh"))

    errors, call_count = check_build_script(target_script)
    errors.extend(check_literal_vtool_calls(scripts_to_scan))

    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1

    print(
        f"OK: {call_count} synthesize_xros_framework call(s) in "
        f"{target_script.name} use valid vtool platform identifiers."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
