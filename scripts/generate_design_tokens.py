#!/usr/bin/env python3
"""Deterministic Swift design-token generator and parity guardrail.

Reads the vendored platform-neutral schema v6 canonical token bundle at
`DesignTokens/canonical-tokens.json`, validates its schema v6 contract and
`contentHash`, and generates checked-in Swift catalogs:
  - `Linkpoint/Palettes.swift` (64 canonical palettes)
  - `Linkpoint/LayoutPacks.swift` (21 canonical layout packs)

Uses Python 3 standard library modules only so it runs cleanly on Linux CI
runners without Xcode or Node.js.

Usage:
  python3 scripts/generate_design_tokens.py          # Regenerate Swift files
  python3 scripts/generate_design_tokens.py --check  # Validate snapshot & check drift
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import pathlib
import re
import sys
from typing import Any

EXPECTED_SCHEMA_VERSION = 6
EXPECTED_SCHEMA_ID = (
    "https://kaleaon.github.io/linkpoint-design/schemas/canonical-tokens.schema.v6.json"
)
EXPECTED_SOURCE_URL = "https://github.com/Kaleaon/linkpoint-design"
EXPECTED_PALETTE_COUNT = 64
EXPECTED_LAYOUT_COUNT = 21

PALETTE_COLOR_KEYS = (
    "bg",
    "surf",
    "surf2",
    "ink",
    "ink2",
    "muted",
    "pri",
    "onpri",
    "priC",
    "onpriC",
    "sec",
    "onsec",
    "sec2",
    "bdg",
    "onbdg",
    "info",
    "outv",
    "ok",
    "onok",
    "err",
    "onerr",
    "warn",
    "onwarn",
    "sky1",
    "sky2",
    "gnd",
    "gnd2",
)

SURFACE_TOKEN_KEYS = (
    "surfaceDim",
    "surfaceContainerLowest",
    "surfaceContainerLow",
    "surfaceContainer",
    "surfaceContainerHigh",
    "surfaceContainerHighest",
    "surfaceBright",
)

HEX6_RE = re.compile(r"^#[0-9A-Fa-f]{6}$")
HEX8_RE = re.compile(r"^#[0-9A-Fa-f]{8}$")
SHA256_RE = re.compile(r"^sha256:[0-9a-f]{64}$")
COMMIT_RE = re.compile(r"^([0-9a-f]{40}|unknown)$")

FAMILY_ENUM_TO_SWIFT = {
    "TERMINAL_NEON": ".terminalNeon",
    "CONSOLE_AMBER": ".consoleAmber",
    "METAL_JEWEL": ".metalJewel",
    "DAYLIGHT": ".daylight",
}

NAV_CHROME_TO_SWIFT = {
    "BOTTOM_DOCK": ".bottomDock",
    "BOTTOM_EDITORIAL": ".bottomEditorial",
    "BOTTOM_TERMINAL": ".bottomTerminal",
    "BRUTALIST": ".brutalist",
    "COMPACT_DOCK": ".compactDock",
    "CYBERPUNK": ".cyberpunk",
    "FRUTIGER_AERO": ".frutigerAero",
    "LCARS_SPLIT_FRAME": ".lcarsSplitFrame",
    "LEFT_RAIL": ".leftRail",
    "LIQUID_GLASS": ".liquidGlass",
    "M3_EXPRESSIVE": ".m3Expressive",
    "MAC_AQUA": ".macAqua",
    "ORBITAL_HUD": ".orbitalHud",
    "PIP_BOY": ".pipBoy",
    "PSP_XMB": ".pspXmb",
    "SKEUOMORPH": ".skeuomorph",
    "STARGATE_COMMAND": ".stargateCommand",
    "SWISS_GRID": ".swissGrid",
    "TOP_PIVOT": ".topPivot",
    "WIN95_CLASSIC": ".win95Classic",
    "WINAMP_CLASSIC": ".winampClassic",
}

LAYOUT_KEY_TO_SWIFT_IDENT = {
    "polished": "polished",
    "terminal": "terminal",
    "lcars": "lcars",
    "metro": "metro",
    "rule_rail": "ruleRail",
    "press": "press",
    "orbital": "orbital",
    "compact": "compact",
    "pipboy": "pipBoy",
    "stargate": "stargate",
    "liquid_glass": "liquidGlass",
    "m3_expressive": "m3Expressive",
    "winamp": "winamp",
    "win95": "win95",
    "frutiger_aero": "frutigerAero",
    "psp_xmb": "pspXmb",
    "mac_aqua": "macAqua",
    "swiss": "swiss",
    "brutalist": "brutalist",
    "skeuomorph": "skeuomorph",
    "cyberpunk": "cyberpunk",
}

FONT_FAMILY_TO_SWIFT = {
    "Monospace": ".monospaced",
    "SansSerif": ".default",
    "Serif": ".serif",
}

HEAD_STYLE_TO_SWIFT = {
    "STACK": ".stack",
    "SWEEP": ".sweep",
    "PIVOT": ".pivot",
    "RULE": ".rule",
    "EDITORIAL": ".editorial",
    "TITLEBAR": ".titlebar",
}

CARD_STYLE_TO_SWIFT = {
    "BOX": ".box",
    "CRT": ".crt",
    "FLAT": ".flat",
    "SOFT": ".soft",
    "BEVEL": ".bevel",
    "GLOSS": ".gloss",
    "FROSTED": ".frosted",
    "RULE": ".rule",
    "QUIET": ".quiet",
    "CAP": ".cap",
    "TONAL": ".tonal",
    "CHAMFER": ".chamfer",
}

SEG_STYLE_TO_SWIFT = {
    "FILL": ".fill",
    "PIVOT": ".pivot",
    "TEXT": ".text",
}

MOTION_PROFILE_TO_SWIFT = {
    "REDUCED": ".reduced",
    "STANDARD": ".standard",
    "EXPRESSIVE": ".expressive",
}

SHADOW_POLICY_TO_SWIFT = {
    "BEVEL": ".bevel",
    "ELEVATED": ".elevated",
    "NONE": ".none",
}

DESKTOP_HEADER_STYLE_TO_SWIFT = {
    "EDITORIAL": ".editorial",
    "FLAT": ".flat",
    "GEOMETRIC_STEPPED": ".geometricStepped",
    "GLASS": ".glass",
    "LCARS_ELBOW": ".lcarsElbow",
    "RULE": ".rule",
    "STANDARD": ".standard",
    "TERMINAL_BAR": ".terminalBar",
}

DESKTOP_CORNER_STYLE_TO_SWIFT = {
    "PILL": ".pill",
    "QUIET": ".quiet",
    "ROUNDED": ".rounded",
    "SHARP": ".sharp",
}

DESKTOP_TEXT_TRANSFORM_TO_SWIFT = {
    "LOWERCASE": ".lowercase",
    "NONE": ".none",
    "UPPERCASE": ".uppercase",
}

DESKTOP_DOCK_ALIGNMENT_TO_SWIFT = {
    "CENTER": ".center",
    "LEFT": ".left",
    "RIGHT": ".right",
}

DESKTOP_ACCENT_BAND_TO_SWIFT = {
    "PRIMARY": ".primary",
    "SECONDARY": ".secondary",
}

HEADLINE_WEIGHT_BY_CHROME = {
    "TOP_PIVOT": ".light",
    "PSP_XMB": ".light",
    "LCARS_SPLIT_FRAME": ".bold",
    "BOTTOM_TERMINAL": ".bold",
    "ORBITAL_HUD": ".bold",
    "PIP_BOY": ".bold",
    "STARGATE_COMMAND": ".bold",
    "M3_EXPRESSIVE": ".bold",
    "WINAMP_CLASSIC": ".bold",
    "WIN95_CLASSIC": ".bold",
    "BRUTALIST": ".bold",
    "CYBERPUNK": ".bold",
}


def format_json_deterministic(
    value: Any, indent_level: int = 0, key_prefix_len: int = 0
) -> str:
    """Match linkpoint-design's formatJsonDeterministic byte-for-byte."""
    indent = "  " * indent_level
    child_indent = "  " * (indent_level + 1)

    if value is None or isinstance(value, (bool, int, float, str)):
        return json.dumps(value, ensure_ascii=False)

    if isinstance(value, list):
        if len(value) == 0:
            return "[]"
        all_primitive = all(
            item is None or isinstance(item, (bool, int, float, str))
            for item in value
        )
        if all_primitive:
            single_line = (
                "["
                + ", ".join(json.dumps(item, ensure_ascii=False) for item in value)
                + "]"
            )
            if len(indent) + key_prefix_len + len(single_line) <= 80:
                return single_line
        items = [
            f"{child_indent}{format_json_deterministic(item, indent_level + 1)}"
            for item in value
        ]
        return "[\n" + ",\n".join(items) + f"\n{indent}]"

    if isinstance(value, dict):
        entries = list(value.items())
        if len(entries) == 0:
            return "{}"
        lines = []
        for k, v in entries:
            key_part = f"{json.dumps(k, ensure_ascii=False)}: "
            rendered = format_json_deterministic(v, indent_level + 1, len(key_part))
            lines.append(f"{child_indent}{key_part}{rendered}")
        return "{\n" + ",\n".join(lines) + f"\n{indent}}}"

    raise TypeError(f"Unsupported JSON value type: {type(value)!r}")


def compute_content_hash(bundle: dict[str, Any]) -> str:
    """Compute the schema v6 SHA-256 contentHash excluding provenance fields."""
    payload_core = {
        "$schema": bundle["$schema"],
        "source": bundle["source"],
        "schemaVersion": bundle["schemaVersion"],
        "desktopAdaptation": bundle["desktopAdaptation"],
        "layoutAliases": bundle["layoutAliases"],
        "paletteAliases": bundle["paletteAliases"],
        "layouts": bundle["layouts"],
        "palettes": bundle["palettes"],
    }
    canonical = format_json_deterministic(payload_core, 0, 0)
    digest = hashlib.sha256(canonical.encode("utf-8")).hexdigest()
    return f"sha256:{digest}"


def validate_bundle(bundle: dict[str, Any]) -> list[str]:
    """Validate the vendored schema v6 canonical token bundle and contentHash."""
    errors: list[str] = []

    if not isinstance(bundle, dict):
        return ["Top-level bundle must be a JSON object"]

    if bundle.get("$schema") != EXPECTED_SCHEMA_ID:
        errors.append(
            f"Unexpected $schema: {bundle.get('$schema')!r} (expected {EXPECTED_SCHEMA_ID!r})"
        )
    if bundle.get("source") != EXPECTED_SOURCE_URL:
        errors.append(
            f"Unexpected source: {bundle.get('source')!r} (expected {EXPECTED_SOURCE_URL!r})"
        )
    if bundle.get("schemaVersion") != EXPECTED_SCHEMA_VERSION:
        errors.append(
            f"Unexpected schemaVersion: {bundle.get('schemaVersion')!r} (expected {EXPECTED_SCHEMA_VERSION})"
        )

    source_commit = bundle.get("sourceCommit")
    if not isinstance(source_commit, str) or not COMMIT_RE.match(source_commit):
        errors.append(f"Invalid sourceCommit: {source_commit!r}")

    content_hash = bundle.get("contentHash")
    if not isinstance(content_hash, str) or not SHA256_RE.match(content_hash):
        errors.append(f"Invalid contentHash format: {content_hash!r}")

    palettes = bundle.get("palettes")
    if not isinstance(palettes, list) or len(palettes) != EXPECTED_PALETTE_COUNT:
        actual = len(palettes) if isinstance(palettes, list) else type(palettes).__name__
        errors.append(
            f"Expected {EXPECTED_PALETTE_COUNT} palettes, got {actual}"
        )
    else:
        seen_palette_keys: set[str] = set()
        for idx, pal in enumerate(palettes):
            key = pal.get("key") if isinstance(pal, dict) else None
            if not isinstance(key, str) or not key:
                errors.append(f"palettes[{idx}] missing non-empty key")
                continue
            if key in seen_palette_keys:
                errors.append(f"Duplicate palette key: {key!r}")
            seen_palette_keys.add(key)

            if pal.get("family") not in FAMILY_ENUM_TO_SWIFT:
                errors.append(f"Palette {key!r} has invalid family: {pal.get('family')!r}")

            colors = pal.get("colors")
            if not isinstance(colors, dict):
                errors.append(f"Palette {key!r} missing colors object")
            else:
                for ck in PALETTE_COLOR_KEYS:
                    val = colors.get(ck)
                    if not isinstance(val, str) or not HEX6_RE.match(val):
                        errors.append(f"Palette {key!r} invalid colors.{ck}: {val!r}")

            surfaces = pal.get("surfaceTokens")
            if not isinstance(surfaces, dict):
                errors.append(f"Palette {key!r} missing surfaceTokens object")
            else:
                for sk in SURFACE_TOKEN_KEYS:
                    val = surfaces.get(sk)
                    if not isinstance(val, str) or not HEX6_RE.match(val):
                        errors.append(
                            f"Palette {key!r} invalid surfaceTokens.{sk}: {val!r}"
                        )

            if not isinstance(pal.get("effects"), dict):
                errors.append(f"Palette {key!r} missing effects object")
            if not isinstance(pal.get("desktopAdaptation"), dict):
                errors.append(f"Palette {key!r} missing desktopAdaptation object")

    layouts = bundle.get("layouts")
    if not isinstance(layouts, list) or len(layouts) != EXPECTED_LAYOUT_COUNT:
        actual = len(layouts) if isinstance(layouts, list) else type(layouts).__name__
        errors.append(
            f"Expected {EXPECTED_LAYOUT_COUNT} layouts, got {actual}"
        )
    else:
        seen_layout_keys: set[str] = set()
        for idx, lay in enumerate(layouts):
            key = lay.get("key") if isinstance(lay, dict) else None
            if not isinstance(key, str) or not key:
                errors.append(f"layouts[{idx}] missing non-empty key")
                continue
            if key in seen_layout_keys:
                errors.append(f"Duplicate layout key: {key!r}")
            seen_layout_keys.add(key)

            if key not in LAYOUT_KEY_TO_SWIFT_IDENT:
                errors.append(f"Unmapped layout key for Swift identifier: {key!r}")
            if lay.get("navChrome") not in NAV_CHROME_TO_SWIFT:
                errors.append(
                    f"Layout {key!r} invalid navChrome: {lay.get('navChrome')!r}"
                )
            if lay.get("shadowPolicy") not in SHADOW_POLICY_TO_SWIFT:
                errors.append(
                    f"Layout {key!r} invalid shadowPolicy: {lay.get('shadowPolicy')!r}"
                )
            nav_r = lay.get("navIndicatorRadiusDp")
            if not isinstance(nav_r, dict) or not all(
                k in nav_r for k in ("topStart", "topEnd", "bottomEnd", "bottomStart")
            ):
                errors.append(f"Layout {key!r} invalid navIndicatorRadiusDp")
            if not isinstance(lay.get("desktopAdaptation"), dict):
                errors.append(f"Layout {key!r} missing desktopAdaptation object")

    if not errors:
        computed = compute_content_hash(bundle)
        if computed != content_hash:
            errors.append(
                f"contentHash mismatch: snapshot has {content_hash}, computed {computed}"
            )

    return errors


def swift_string(value: str) -> str:
    escaped = (
        value.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
        .replace("\r", "\\r")
        .replace("\t", "\\t")
    )
    return f'"{escaped}"'


def swift_number(value: int | float) -> str:
    if isinstance(value, bool):
        raise TypeError("Expected number, got bool")
    if isinstance(value, int):
        return str(value)
    if math.isfinite(value) and value == int(value):
        return str(int(value))
    return repr(value)


def hex6_to_argb_uint32(hex6: str) -> str:
    return f"0xFF{hex6[1:].upper()}"


def render_desktop_shadow(shadow: dict[str, Any], indent: str) -> str:
    if not shadow["enabled"]:
        return ".none"
    raw_hex = shadow["color"]
    if not HEX8_RE.match(raw_hex):
        raise ValueError(f"Invalid RGBA hex shadow color: {raw_hex!r}")
    rgb_hex = f"0xFF{raw_hex[1:7].upper()}"
    alpha_byte = int(raw_hex[7:9], 16)
    alpha_expr = (
        "0"
        if alpha_byte == 0
        else ("1" if alpha_byte == 255 else f"{alpha_byte}.0 / 255.0")
    )
    color_expr = ".black" if rgb_hex == "0xFF000000" else f"LinkpointRGB(hex: {rgb_hex})"
    return (
        "DesktopShadowSpec(\n"
        f"{indent}    enabled: true,\n"
        f"{indent}    offsetX: {swift_number(shadow['offsetXDp'])},\n"
        f"{indent}    offsetY: {swift_number(shadow['offsetYDp'])},\n"
        f"{indent}    blurRadius: {swift_number(shadow['blurRadiusDp'])},\n"
        f"{indent}    colorAlpha: {alpha_expr},\n"
        f"{indent}    color: {color_expr}\n"
        f"{indent})"
    )


def render_desktop_adaptation(da: dict[str, Any], indent: str) -> str:
    wc = da["windowChrome"]
    mb = da["menuBar"]
    tb = da["taskbar"]
    ch = da["cameraHud"]
    sw = da["sweep"]
    i1 = indent + "    "
    i2 = indent + "        "
    return (
        "DesktopAdaptation(\n"
        f"{i1}windowChrome: DesktopWindowChromeTokens(\n"
        f"{i2}titleBarHeight: {swift_number(wc['titleBarHeightDp'])},\n"
        f"{i2}headerStyle: {DESKTOP_HEADER_STYLE_TO_SWIFT[wc['headerStyle']]},\n"
        f"{i2}cornerStyle: {DESKTOP_CORNER_STYLE_TO_SWIFT[wc['cornerStyle']]},\n"
        f"{i2}panelRadius: {swift_number(wc['panelRadiusDp'])},\n"
        f"{i2}controlRadius: {swift_number(wc['controlRadiusDp'])},\n"
        f"{i2}borderWidth: {swift_number(wc['borderWidthDp'])},\n"
        f"{i2}shadow: {render_desktop_shadow(wc['shadow'], i2)}\n"
        f"{i1}),\n"
        f"{i1}menuBar: DesktopMenuBarTokens(\n"
        f"{i2}height: {swift_number(mb['heightDp'])},\n"
        f"{i2}fontSize: {swift_number(mb['fontSizeSp'])},\n"
        f"{i2}letterSpacingEm: {swift_number(mb['letterSpacingEm'])},\n"
        f"{i2}textTransform: {DESKTOP_TEXT_TRANSFORM_TO_SWIFT[mb['textTransform']]},\n"
        f"{i2}dropdownRadius: {swift_number(mb['dropdownRadiusDp'])},\n"
        f"{i2}dropdownShadow: {render_desktop_shadow(mb['dropdownShadow'], i2)}\n"
        f"{i1}),\n"
        f"{i1}taskbar: DesktopTaskbarTokens(\n"
        f"{i2}height: {swift_number(tb['heightDp'])},\n"
        f"{i2}buttonRadius: {swift_number(tb['buttonRadiusDp'])},\n"
        f"{i2}dockAlignment: {DESKTOP_DOCK_ALIGNMENT_TO_SWIFT[tb['dockAlignment']]},\n"
        f"{i2}quickChatBorderRadius: {swift_number(tb['quickChatBorderRadiusDp'])}\n"
        f"{i1}),\n"
        f"{i1}cameraHud: DesktopCameraHudTokens(\n"
        f"{i2}panelRadius: {swift_number(ch['panelRadiusDp'])},\n"
        f"{i2}buttonRadius: {swift_number(ch['buttonRadiusDp'])},\n"
        f"{i2}shadow: {render_desktop_shadow(ch['shadow'], i2)}\n"
        f"{i1}),\n"
        f"{i1}sweep: DesktopSweepTokens(\n"
        f"{i2}elbowWidth: {swift_number(sw['elbowWidthDp'])},\n"
        f"{i2}titleCapRadius: {swift_number(sw['titleCapRadiusDp'])},\n"
        f"{i2}accentBand: {DESKTOP_ACCENT_BAND_TO_SWIFT[sw['accentBand']]},\n"
        f"{i2}showElbowBar: {'true' if sw['showElbowBar'] else 'false'}\n"
        f"{i1})\n"
        f"{indent})"
    )


def render_palette_effects(effects: dict[str, Any], indent: str) -> str:
    metallic = effects.get("metallic") if isinstance(effects.get("metallic"), dict) else {}
    shadows = effects.get("shadows") if isinstance(effects.get("shadows"), dict) else {}
    shimmer = effects.get("shimmer") if isinstance(effects.get("shimmer"), dict) else {}
    blur = effects.get("blur") if isinstance(effects.get("blur"), dict) else {}
    gradients = effects.get("gradients") if isinstance(effects.get("gradients"), dict) else {}
    overlays = effects.get("overlays") if isinstance(effects.get("overlays"), dict) else {}

    metallic_enabled = bool(metallic.get("enabled", False))
    metallic_variant = metallic.get("variant")
    metallic_intensity = metallic.get("intensity", 0)
    shadows_enabled = bool(shadows.get("enabled", False))
    shadow_elevation = shadows.get("elevation", 0)
    shadow_blur = shadows.get("blur", 0)
    shadow_color = shadows.get("color")
    shimmer_enabled = bool(shimmer.get("enabled", False))
    blur_enabled = bool(blur.get("enabled", False))
    gradients_enabled = bool(gradients.get("enabled", False))
    overlays_enabled = bool(overlays.get("enabled", False))

    variant_expr = swift_string(str(metallic_variant)) if metallic_variant is not None else "nil"
    shadow_color_expr = swift_string(str(shadow_color)) if shadow_color is not None else "nil"

    i1 = indent + "    "
    return (
        "PaletteEffects(\n"
        f"{i1}metallicEnabled: {'true' if metallic_enabled else 'false'},\n"
        f"{i1}metallicVariant: {variant_expr},\n"
        f"{i1}metallicIntensity: {swift_number(metallic_intensity)},\n"
        f"{i1}shadowsEnabled: {'true' if shadows_enabled else 'false'},\n"
        f"{i1}shadowElevation: {swift_number(shadow_elevation)},\n"
        f"{i1}shadowBlur: {swift_number(shadow_blur)},\n"
        f"{i1}shadowColorHex: {shadow_color_expr},\n"
        f"{i1}shimmerEnabled: {'true' if shimmer_enabled else 'false'},\n"
        f"{i1}blurEnabled: {'true' if blur_enabled else 'false'},\n"
        f"{i1}gradientsEnabled: {'true' if gradients_enabled else 'false'},\n"
        f"{i1}overlaysEnabled: {'true' if overlays_enabled else 'false'}\n"
        f"{indent})"
    )


def generate_palettes_swift(bundle: dict[str, Any]) -> str:
    """Generate deterministic Swift source for Linkpoint/Palettes.swift."""
    # Deduplicate identical DesktopAdaptation definitions into private static constants
    # to keep generated Swift concise and fast to type-check.
    da_index_by_key: dict[str, str] = {}
    da_defs: list[tuple[str, dict[str, Any]]] = []
    for pal in bundle["palettes"]:
        da = pal["desktopAdaptation"]
        sig = format_json_deterministic(da, 0, 0)
        if sig not in da_index_by_key:
            const_name = f"desktopAdaptation{len(da_defs)}"
            da_index_by_key[sig] = const_name
            da_defs.append((const_name, da))

    lines: list[str] = [
        "// Generated from DesignTokens/canonical-tokens.json by",
        "// scripts/generate_design_tokens.py — DO NOT EDIT BY HAND.",
        f"// Schema version: {bundle['schemaVersion']}",
        f"// Source commit: {bundle['sourceCommit']}",
        f"// Content hash: {bundle['contentHash']}",
        "",
        "import Foundation",
        "",
        f"/// The {len(bundle['palettes'])} canonical schema v{bundle['schemaVersion']} Ktheme colour packs.",
        "enum Palettes {",
        f"    static let schemaVersion: Int = {bundle['schemaVersion']}",
        f"    static let sourceCommit: String = {swift_string(bundle['sourceCommit'])}",
        f"    static let contentHash: String = {swift_string(bundle['contentHash'])}",
        "",
    ]

    for const_name, da in da_defs:
        rendered = render_desktop_adaptation(da, "    ")
        lines.append(f"    private static let {const_name} = {rendered}")
        lines.append("")

    lines.append("    static let all: [PaletteDef] = [")
    for pal in bundle["palettes"]:
        da_sig = format_json_deterministic(pal["desktopAdaptation"], 0, 0)
        da_ref = da_index_by_key[da_sig]
        surfaces = pal["surfaceTokens"]
        lines.append("        PaletteDef(")
        lines.append(f"            key: {swift_string(pal['key'])},")
        lines.append(f"            name: {swift_string(pal['name'])},")
        lines.append(f"            light: {'true' if pal['light'] else 'false'},")
        lines.append(f"            note: {swift_string(pal['note'])},")
        lines.append("            tokens: [")
        for ck in PALETTE_COLOR_KEYS:
            lines.append(
                f"                {swift_string(ck)}: {hex6_to_argb_uint32(pal['colors'][ck])},"
            )
        lines.append("            ],")
        lines.append(f"            canonicalId: {swift_string(pal['canonicalId'])},")
        lines.append(f"            explicitFamily: {FAMILY_ENUM_TO_SWIFT[pal['family']]},")
        lines.append("            surfaceTokens: PaletteSurfaceTokens(")
        for idx, sk in enumerate(SURFACE_TOKEN_KEYS):
            comma = "," if idx < len(SURFACE_TOKEN_KEYS) - 1 else ""
            lines.append(
                f"                {sk}: {hex6_to_argb_uint32(surfaces[sk])}{comma}"
            )
        lines.append("            ),")
        lines.append(
            f"            effects: {render_palette_effects(pal['effects'], '            ')},"
        )
        lines.append(f"            desktopAdaptation: {da_ref}")
        lines.append("        ),")
    lines.append("    ]")
    lines.append("")

    lines.append("    static let paletteAliases: [String: String] = [")
    for alias in sorted(bundle["paletteAliases"].keys()):
        target = bundle["paletteAliases"][alias]
        lines.append(f"        {swift_string(alias)}: {swift_string(target)},")
    lines.append("    ]")
    lines.append("")

    lines.extend(
        [
            "    /// The app default: the first canonical palette (ink).",
            "    static let `default`: PaletteDef = all[0]",
            "",
            "    static func resolveKey(_ key: String?) -> String? {",
            "        guard let key else { return nil }",
            "        let trimmed = key.trimmingCharacters(in: .whitespaces)",
            "        guard !trimmed.isEmpty else { return nil }",
            "        let mapped = paletteAliases[trimmed] ?? trimmed",
            "        return all.contains { $0.key == mapped } ? mapped : nil",
            "    }",
            "",
            "    static func byKey(_ key: String?) -> PaletteDef {",
            "        guard let resolved = resolveKey(key) else { return `default` }",
            "        return all.first { $0.key == resolved } ?? `default`",
            "    }",
            "}",
            "",
        ]
    )

    return "\n".join(lines)


def generate_layout_packs_swift(bundle: dict[str, Any]) -> str:
    """Generate deterministic Swift source for Linkpoint/LayoutPacks.swift."""
    da_index_by_key: dict[str, str] = {}
    da_defs: list[tuple[str, dict[str, Any]]] = []

    top_da = bundle["desktopAdaptation"]
    top_sig = format_json_deterministic(top_da, 0, 0)
    da_index_by_key[top_sig] = "defaultDesktopAdaptation"
    da_defs.append(("defaultDesktopAdaptation", top_da))

    for lay in bundle["layouts"]:
        da = lay["desktopAdaptation"]
        sig = format_json_deterministic(da, 0, 0)
        if sig not in da_index_by_key:
            const_name = f"layoutDesktopAdaptation{len(da_defs)}"
            da_index_by_key[sig] = const_name
            da_defs.append((const_name, da))

    lines: list[str] = [
        "// Generated from DesignTokens/canonical-tokens.json by",
        "// scripts/generate_design_tokens.py — DO NOT EDIT BY HAND.",
        f"// Schema version: {bundle['schemaVersion']}",
        f"// Source commit: {bundle['sourceCommit']}",
        f"// Content hash: {bundle['contentHash']}",
        "",
        "import Foundation",
        "import SwiftUI",
        "",
        f"/// The {len(bundle['layouts'])} canonical schema v{bundle['schemaVersion']} layout packs.",
        "enum LayoutPacks {",
        f"    static let schemaVersion: Int = {bundle['schemaVersion']}",
        f"    static let sourceCommit: String = {swift_string(bundle['sourceCommit'])}",
        f"    static let contentHash: String = {swift_string(bundle['contentHash'])}",
        "",
    ]

    for idx, (const_name, da) in enumerate(da_defs):
        vis = "static let" if idx == 0 else "private static let"
        rendered = render_desktop_adaptation(da, "    ")
        lines.append(f"    {vis} {const_name} = {rendered}")
        lines.append("")

    ident_order: list[str] = []
    for lay in bundle["layouts"]:
        ident = LAYOUT_KEY_TO_SWIFT_IDENT[lay["key"]]
        ident_order.append(ident)
        chrome = lay["navChrome"]
        weight = HEADLINE_WEIGHT_BY_CHROME.get(chrome, ".semibold")
        nav_r = lay["navIndicatorRadiusDp"]
        look = lay["look"]
        da_sig = format_json_deterministic(lay["desktopAdaptation"], 0, 0)
        da_ref = da_index_by_key[da_sig]

        measure_part = (
            f", measure: {swift_number(look['measureDp'])}"
            if "measureDp" in look and look["measureDp"] is not None
            else ""
        )

        lines.append(f"    static let {ident} = LayoutPack(")
        lines.append(f"        key: {swift_string(lay['key'])},")
        lines.append(f"        name: {swift_string(lay['name'])},")
        lines.append(f"        subtitle: {swift_string(lay['subtitle'])},")
        lines.append(f"        navChrome: {NAV_CHROME_TO_SWIFT[chrome]},")
        lines.append(
            f"        cornerSmall: {swift_number(lay['cornerSmallDp'])}, "
            f"cornerMedium: {swift_number(lay['cornerMediumDp'])}, "
            f"cornerLarge: {swift_number(lay['cornerLargeDp'])},"
        )
        lines.append(f"        borderWidth: {swift_number(lay['borderWidthDp'])},")
        lines.append(
            f"        useVoidBackground: {'true' if lay['useVoidBackground'] else 'false'},"
        )
        lines.append(
            f"        uppercaseHeaders: {'true' if lay['uppercaseHeaders'] else 'false'},"
        )
        lines.append(
            f"        displayDesign: {FONT_FAMILY_TO_SWIFT[lay['displayFontFamily']]}, "
            f"bodyDesign: {FONT_FAMILY_TO_SWIFT[lay['bodyFontFamily']]},"
        )
        lines.append(f"        spacingUnit: {swift_number(lay['spacingUnitDp'])},")
        lines.append(
            f"        headerLetterSpacing: {swift_number(lay['headerLetterSpacing'])},"
        )
        lines.append(f"        headlineWeight: {weight},")
        lines.append(f"        canonicalId: {swift_string(lay['canonicalId'])},")
        lines.append(
            "        navIndicatorRadius: CornerRadiiPt("
            f"topStart: {swift_number(nav_r['topStart'])}, "
            f"topEnd: {swift_number(nav_r['topEnd'])}, "
            f"bottomEnd: {swift_number(nav_r['bottomEnd'])}, "
            f"bottomStart: {swift_number(nav_r['bottomStart'])}),"
        )
        lines.append(
            f"        displayFontToken: {swift_string(lay['displayFontToken'])},"
        )
        lines.append(f"        bodyFontToken: {swift_string(lay['bodyFontToken'])},")
        lines.append(f"        cornerProfile: {swift_string(lay['cornerProfile'])},")
        lines.append(f"        densityProfile: {swift_string(lay['densityProfile'])},")
        lines.append(
            f"        motionProfile: {MOTION_PROFILE_TO_SWIFT[lay['motionProfile']]},"
        )
        lines.append(
            f"        canonicalShadowPolicy: {SHADOW_POLICY_TO_SWIFT[lay['shadowPolicy']]},"
        )
        lines.append(
            "        canonicalLook: LayoutLook("
            f"head: {HEAD_STYLE_TO_SWIFT[look['head']]}, "
            f"card: {CARD_STYLE_TO_SWIFT[look['card']]}, "
            f"seg: {SEG_STYLE_TO_SWIFT[look['seg']]}, "
            f"chips: {'true' if look['chips'] else 'false'}, "
            f"gap: {swift_number(look['gapDp'])}{measure_part}),"
        )
        lines.append(f"        desktopAdaptation: {da_ref}")
        lines.append("    )")
        lines.append("")

    lines.append("    static let all: [LayoutPack] = [")
    for ident in ident_order:
        lines.append(f"        {ident},")
    lines.append("    ]")
    lines.append("")
    lines.append("    static let `default`: LayoutPack = polished")
    lines.append("")
    lines.append("    static let layoutAliases: [String: String] = [")
    for alias in sorted(bundle["layoutAliases"].keys()):
        target = bundle["layoutAliases"][alias]
        lines.append(f"        {swift_string(alias)}: {swift_string(target)},")
    lines.append("    ]")
    lines.append("")
    lines.extend(
        [
            "    static func resolveKey(_ key: String?) -> String? {",
            "        guard let key else { return nil }",
            "        let trimmed = key.trimmingCharacters(in: .whitespaces)",
            "        guard !trimmed.isEmpty else { return nil }",
            "        let mapped = layoutAliases[trimmed] ?? trimmed",
            "        return all.contains { $0.key == mapped } ? mapped : nil",
            "    }",
            "",
            "    static func byKey(_ key: String?) -> LayoutPack {",
            "        guard let resolved = resolveKey(key) else { return `default` }",
            "        return all.first { $0.key == resolved } ?? `default`",
            "    }",
            "}",
            "",
        ]
    )

    return "\n".join(lines)


def run_codegen(repo_root: pathlib.Path, check_only: bool) -> int:
    snapshot_path = repo_root / "DesignTokens" / "canonical-tokens.json"
    palettes_path = repo_root / "Linkpoint" / "Palettes.swift"
    layouts_path = repo_root / "Linkpoint" / "LayoutPacks.swift"

    if not snapshot_path.is_file():
        print(f"FAIL: vendored snapshot not found at {snapshot_path}", file=sys.stderr)
        return 1

    try:
        bundle = json.loads(snapshot_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        print(f"FAIL: invalid JSON in {snapshot_path}: {exc}", file=sys.stderr)
        return 1

    errors = validate_bundle(bundle)
    if errors:
        print(
            f"FAIL: canonical-tokens.json validation failed ({len(errors)} error(s)):",
            file=sys.stderr,
        )
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    expected_files = {
        palettes_path: generate_palettes_swift(bundle),
        layouts_path: generate_layout_packs_swift(bundle),
    }

    if check_only:
        drifted: list[str] = []
        for target_path, expected_content in expected_files.items():
            if not target_path.is_file():
                drifted.append(f"{target_path.relative_to(repo_root)} (missing)")
                continue
            actual_content = target_path.read_text(encoding="utf-8")
            if actual_content != expected_content:
                drifted.append(str(target_path.relative_to(repo_root)))
        if drifted:
            print(
                "FAIL: generated Swift design-token catalogs drifted from "
                "DesignTokens/canonical-tokens.json:",
                file=sys.stderr,
            )
            for path_str in drifted:
                print(f"  - {path_str}", file=sys.stderr)
            print(
                "Run `python3 scripts/generate_design_tokens.py` to regenerate.",
                file=sys.stderr,
            )
            return 1
        print(
            f"OK: schema v{bundle['schemaVersion']} design tokens verified "
            f"({len(bundle['palettes'])} palettes, {len(bundle['layouts'])} layouts, "
            f"hash={bundle['contentHash']})."
        )
        return 0

    for target_path, expected_content in expected_files.items():
        target_path.parent.mkdir(parents=True, exist_ok=True)
        target_path.write_text(expected_content, encoding="utf-8")

    print(
        f"Generated Linkpoint/Palettes.swift ({len(bundle['palettes'])} palettes) "
        f"and Linkpoint/LayoutPacks.swift ({len(bundle['layouts'])} layouts) "
        f"[schema v{bundle['schemaVersion']}, hash={bundle['contentHash']}]."
    )
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Generate or verify Swift design-token catalogs from DesignTokens/canonical-tokens.json"
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="Validate snapshot, verify contentHash, and fail if generated Swift files drifted",
    )
    parser.add_argument(
        "--repo-root",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parent.parent,
        help="Repository root directory",
    )
    args = parser.parse_args(argv)
    return run_codegen(args.repo_root.resolve(), check_only=args.check)


if __name__ == "__main__":
    raise SystemExit(main())
