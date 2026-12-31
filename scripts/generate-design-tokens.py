#!/usr/bin/env python3
"""Deterministic Swift design-token generator for Linkpoint-Apple.

Reads design-tokens/canonical-tokens.json (schema v4 exported from
Kaleaon/linkpoint-design) and generates:
  1. Linkpoint/Palettes.swift (complete generated file: 64 palettes, 27 color
     keys, 7 explicit M3 surfaceTokens, Ktheme effects metadata, and
     paletteAliases)
  2. The generated LayoutPacks block in Linkpoint/Theme.swift (21 layout packs
     with v4 corner/spacing/navIndicatorRadius/profile tokens and
     layoutAliases)

Usage:
  python3 scripts/generate-design-tokens.py          # write generated files
  python3 scripts/generate-design-tokens.py --check  # verify parity (CI mode)
"""

from __future__ import annotations

import argparse
import json
import pathlib
import sys
from typing import Any

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
DEFAULT_SNAPSHOT = REPO_ROOT / "design-tokens" / "canonical-tokens.json"
DEFAULT_PALETTES_PATH = REPO_ROOT / "Linkpoint" / "Palettes.swift"
DEFAULT_THEME_PATH = REPO_ROOT / "Linkpoint" / "Theme.swift"

LAYOUT_PACKS_BEGIN = "// BEGIN GENERATED: LayoutPacks (do not edit by hand — run python3 scripts/generate-design-tokens.py)"
LAYOUT_PACKS_END = "// END GENERATED: LayoutPacks"

PALETTE_COLOR_KEYS = [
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
]

SURFACE_TOKEN_KEYS = [
    "surfaceDim",
    "surfaceContainerLowest",
    "surfaceContainerLow",
    "surfaceContainer",
    "surfaceContainerHigh",
    "surfaceContainerHighest",
    "surfaceBright",
]

FAMILY_TO_SWIFT = {
    "TERMINAL_NEON": ".terminalNeon",
    "CONSOLE_AMBER": ".consoleAmber",
    "METAL_JEWEL": ".metalJewel",
    "DAYLIGHT": ".daylight",
}

NAV_CHROME_TO_SWIFT = {
    "BOTTOM_DOCK": ".bottomDock",
    "POLISHED": ".bottomDock",
    "BOTTOM_TERMINAL": ".bottomTerminal",
    "LCARS_SPLIT_FRAME": ".lcarsSplitFrame",
    "TOP_PIVOT": ".topPivot",
    "LEFT_RAIL": ".leftRail",
    "BOTTOM_EDITORIAL": ".bottomEditorial",
    "ORBITAL_HUD": ".orbitalHud",
    "ORBITAL": ".orbitalHud",
    "COMPACT_DOCK": ".compactDock",
    "PIP_BOY": ".pipBoy",
    "STARGATE_COMMAND": ".stargateCommand",
    "STARGATE": ".stargateCommand",
    "LIQUID_GLASS": ".liquidGlass",
    "WINAMP_CLASSIC": ".winampClassic",
    "WINAMP": ".winampClassic",
    "WIN95_CLASSIC": ".win95Classic",
    "FRUTIGER_AERO": ".frutigerAero",
    "PSP_XMB": ".pspXmb",
    "MAC_AQUA": ".macAqua",
    "M3_EXPRESSIVE": ".m3Expressive",
    "SWISS_GRID": ".swissGrid",
    "BRUTALIST": ".brutalist",
    "SKEUOMORPH": ".skeuomorph",
    "CYBERPUNK": ".cyberpunk",
}

LAYOUT_KEY_TO_SWIFT_IDENT = {
    "terminal": "terminal",
    "pipboy": "pipBoy",
    "win95": "win95",
    "swiss": "swiss",
    "brutalist": "brutalist",
    "skeuomorph": "skeuomorph",
    "lcars": "lcars",
    "metro": "metro",
    "frutiger_aero": "frutigerAero",
    "rule_rail": "ruleRail",
    "press": "press",
    "liquid_glass": "liquidGlass",
    "m3_expressive": "m3Expressive",
    "cyberpunk": "cyberpunk",
    "polished": "polished",
    "orbital": "orbital",
    "compact": "compact",
    "stargate": "stargate",
    "winamp": "winamp",
    "psp_xmb": "pspXmb",
    "mac_aqua": "macAqua",
}

FONT_FAMILY_TO_SWIFT = {
    "Monospace": ".monospaced",
    "SansSerif": ".default",
    "Serif": ".serif",
}

CORNER_PROFILE_TO_SWIFT = {
    "SHARP": ".sharp",
    "ROUNDED": ".rounded",
    "PILLED": ".pilled",
}

DENSITY_PROFILE_TO_SWIFT = {
    "COMPACT": ".compact",
    "STANDARD": ".standard",
    "COMFORTABLE": ".comfortable",
}

MOTION_PROFILE_TO_SWIFT = {
    "STANDARD": ".standard",
    "EXPRESSIVE": ".expressive",
}


def swift_string(value: str) -> str:
    escaped = (
        value.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
        .replace("\r", "\\r")
        .replace("\t", "\\t")
    )
    return f'"{escaped}"'


def hex_to_u32(hex_color: str) -> str:
    raw = hex_color.strip()
    if raw.startswith("#"):
        raw = raw[1:]
    if len(raw) == 6:
        return f"0xFF{raw.upper()}"
    if len(raw) == 8:
        return f"0x{raw.upper()}"
    raise ValueError(f"Invalid hex color: {hex_color!r}")


def fmt_number(value: int | float) -> str:
    if isinstance(value, bool):
        raise TypeError("Unexpected bool for number")
    if isinstance(value, int) or float(value).is_integer():
        return str(int(value))
    return f"{float(value):g}"


def headline_weight_for(nav_chrome_swift: str) -> str:
    if nav_chrome_swift in {".topPivot", ".pspXmb"}:
        return ".light"
    if nav_chrome_swift in {
        ".lcarsSplitFrame",
        ".bottomTerminal",
        ".orbitalHud",
        ".pipBoy",
        ".stargateCommand",
        ".m3Expressive",
        ".winampClassic",
        ".win95Classic",
        ".brutalist",
        ".cyberpunk",
    }:
        return ".bold"
    return ".semibold"


def render_effects(effects: dict[str, Any], indent: str) -> str:
    parts: list[str] = []

    metallic = effects.get("metallic")
    if isinstance(metallic, dict):
        grad = metallic.get("gradient")
        if isinstance(grad, dict):
            grad_expr = (
                "PaletteMetallicGradient("
                f"base: {hex_to_u32(grad['base'])}, "
                f"highlight: {hex_to_u32(grad['highlight'])}, "
                f"shadow: {hex_to_u32(grad['shadow'])}, "
                f"shimmer: {hex_to_u32(grad['shimmer'])})"
            )
        else:
            grad_expr = "nil"
        parts.append(
            f"{indent}    metallic: PaletteMetallicEffect("
            f"enabled: {'true' if metallic.get('enabled', False) else 'false'}, "
            f"variant: {swift_string(str(metallic.get('variant', '')))}, "
            f"gradient: {grad_expr}, "
            f"intensity: {fmt_number(metallic.get('intensity', 0))})"
        )

    shadows = effects.get("shadows")
    if isinstance(shadows, dict):
        parts.append(
            f"{indent}    shadows: PaletteShadowEffect("
            f"enabled: {'true' if shadows.get('enabled', False) else 'false'}, "
            f"elevation: {fmt_number(shadows.get('elevation', 0))}, "
            f"blur: {fmt_number(shadows.get('blur', 0))}, "
            f"color: {swift_string(str(shadows.get('color', '#00000000')))})"
        )

    blur = effects.get("blur")
    if isinstance(blur, dict):
        parts.append(
            f"{indent}    blur: PaletteBlurEffect("
            f"enabled: {'true' if blur.get('enabled', False) else 'false'}, "
            f"radius: {fmt_number(blur.get('radius', 0))})"
        )

    shimmer = effects.get("shimmer")
    if isinstance(shimmer, dict):
        parts.append(
            f"{indent}    shimmer: PaletteShimmerEffect("
            f"enabled: {'true' if shimmer.get('enabled', False) else 'false'}, "
            f"speed: {fmt_number(shimmer.get('speed', 0))}, "
            f"intensity: {fmt_number(shimmer.get('intensity', 0))}, "
            f"angle: {fmt_number(shimmer.get('angle', 0))})"
        )

    gradients = effects.get("gradients")
    if isinstance(gradients, dict):
        stops = gradients.get("stops", [])
        stop_exprs = [
            f"PaletteGradientStop(offset: {fmt_number(s['offset'])}, color: {hex_to_u32(s['color'])})"
            for s in stops
        ]
        stops_lit = "[" + ", ".join(stop_exprs) + "]"
        parts.append(
            f"{indent}    gradients: PaletteGradientEffect("
            f"enabled: {'true' if gradients.get('enabled', False) else 'false'}, "
            f"angle: {fmt_number(gradients.get('angle', 0))}, "
            f"stops: {stops_lit})"
        )

    overlays = effects.get("overlays")
    if isinstance(overlays, dict):
        parts.append(
            f"{indent}    overlays: PaletteOverlayEffect("
            f"enabled: {'true' if overlays.get('enabled', False) else 'false'}, "
            f"color: {hex_to_u32(overlays['color'])}, "
            f"opacity: {fmt_number(overlays.get('opacity', 0))}, "
            f"blendMode: {swift_string(str(overlays.get('blendMode', 'normal')))})"
        )

    if not parts:
        return "PaletteEffects()"
    inner = ",\n".join(parts)
    return f"PaletteEffects(\n{inner}\n{indent})"


def render_palettes_swift(snapshot: dict[str, Any]) -> str:
    schema_version = snapshot["schemaVersion"]
    source_commit = snapshot.get("sourceCommit", "unknown")
    content_hash = snapshot.get("contentHash", "unknown")
    palettes = snapshot["palettes"]
    palette_aliases = snapshot.get("paletteAliases", {})

    lines: list[str] = [
        f"// Generated from design-tokens/canonical-tokens.json (schema v{schema_version},",
        f"// linkpoint-design @ {source_commit[:8]}, {content_hash})",
        "// by scripts/generate-design-tokens.py — DO NOT EDIT BY HAND.",
        "",
        "import Foundation",
        "",
        f"/// The {len(palettes)} canonical schema v{schema_version} Ktheme colour packs.",
        "enum Palettes {",
        "    static let all: [PaletteDef] = [",
    ]

    for pal in palettes:
        key = pal["androidKey"]
        name = pal["name"]
        light = "true" if pal["light"] else "false"
        note = pal["note"]
        family_swift = FAMILY_TO_SWIFT[pal["family"]]
        colors = pal["colors"]
        surface_tokens = pal["surfaceTokens"]
        effects = pal.get("effects", {})

        lines.append(
            f"        PaletteDef("
            f"key: {swift_string(key)}, "
            f"name: {swift_string(name)}, "
            f"light: {light}, "
            f"note: {swift_string(note)}, "
            f"tokens: ["
        )
        for ck in PALETTE_COLOR_KEYS:
            if ck not in colors:
                raise ValueError(f"Palette {key!r} missing color key {ck!r}")
            lines.append(f'            "{ck}": {hex_to_u32(colors[ck])},')
        lines.append("        ], canonicalFamily: " + family_swift + ", surfaceTokens: [")
        for sk in SURFACE_TOKEN_KEYS:
            if sk not in surface_tokens:
                raise ValueError(f"Palette {key!r} missing surfaceToken {sk!r}")
            lines.append(f'            "{sk}": {hex_to_u32(surface_tokens[sk])},')
        effects_swift = render_effects(effects, "        ")
        lines.append(f"        ], effects: {effects_swift}),")

    lines.append("    ]")
    lines.append("")
    lines.append("    /// Backward-compatible palette key aliases from canonical-tokens.json.")
    lines.append("    static let paletteAliases: [String: String] = [")
    for alias_key in sorted(palette_aliases.keys()):
        lines.append(
            f"        {swift_string(alias_key)}: {swift_string(palette_aliases[alias_key])},"
        )
    lines.append("    ]")
    lines.append("")
    lines.append("    /// The app default: the first palette (ink) — the same")
    lines.append("    /// fallback Android's `Palettes.byKey` uses for an")
    lines.append("    /// unknown / missing key.")
    lines.append("    static let `default`: PaletteDef = all[0]")
    lines.append("")
    lines.append("    /// Resolves a palette key or alias to a canonical palette key, or nil if unknown.")
    lines.append("    static func resolveKey(_ key: String?) -> String? {")
    lines.append("        guard let key else { return nil }")
    lines.append("        let trimmed = key.trimmingCharacters(in: .whitespaces)")
    lines.append("        guard !trimmed.isEmpty else { return nil }")
    lines.append("        let resolved = paletteAliases[trimmed] ?? trimmed")
    lines.append("        return all.contains { $0.key == resolved } ? resolved : nil")
    lines.append("    }")
    lines.append("")
    lines.append("    static func byKey(_ key: String?) -> PaletteDef {")
    lines.append("        guard let resolved = resolveKey(key) else { return `default` }")
    lines.append("        return all.first { $0.key == resolved } ?? `default`")
    lines.append("    }")
    lines.append("}")
    lines.append("")
    return "\n".join(lines)


def render_layout_packs_block(snapshot: dict[str, Any]) -> str:
    layouts = snapshot["layouts"]
    layout_aliases = snapshot.get("layoutAliases", {})

    lines: list[str] = [
        LAYOUT_PACKS_BEGIN,
        "enum LayoutPacks {",
    ]

    all_idents: list[str] = []
    for idx, lay in enumerate(layouts):
        key = lay["androidKey"]
        ident = LAYOUT_KEY_TO_SWIFT_IDENT[key]
        all_idents.append(ident)
        nav_chrome_swift = NAV_CHROME_TO_SWIFT[lay["navChrome"]]
        display_design = FONT_FAMILY_TO_SWIFT[lay["displayFontFamily"]]
        body_design = FONT_FAMILY_TO_SWIFT[lay["bodyFontFamily"]]
        nav_r = lay["navIndicatorRadiusDp"]
        corner_profile = CORNER_PROFILE_TO_SWIFT[lay["cornerProfile"]]
        density_profile = DENSITY_PROFILE_TO_SWIFT[lay["densityProfile"]]
        motion_profile = MOTION_PROFILE_TO_SWIFT[lay["motionProfile"]]
        weight = headline_weight_for(nav_chrome_swift)

        lines.append(f"    static let {ident} = LayoutPack(")
        lines.append(f"        key: {swift_string(key)},")
        lines.append(f"        name: {swift_string(lay['name'])},")
        lines.append(f"        subtitle: {swift_string(lay['subtitle'])},")
        lines.append(f"        navChrome: {nav_chrome_swift},")
        lines.append(
            f"        cornerSmall: {fmt_number(lay['cornerSmallDp'])}, "
            f"cornerMedium: {fmt_number(lay['cornerMediumDp'])}, "
            f"cornerLarge: {fmt_number(lay['cornerLargeDp'])},"
        )
        lines.append(f"        borderWidth: {fmt_number(lay['borderWidthDp'])},")
        lines.append(
            f"        useVoidBackground: {'true' if lay['useVoidBackground'] else 'false'},"
        )
        lines.append(
            f"        uppercaseHeaders: {'true' if lay['uppercaseHeaders'] else 'false'},"
        )
        lines.append(
            f"        displayDesign: {display_design}, bodyDesign: {body_design},"
        )
        lines.append(f"        spacingUnit: {fmt_number(lay['spacingUnitDp'])},")
        lines.append(
            f"        headerLetterSpacing: {fmt_number(lay['headerLetterSpacing'])},"
        )
        lines.append(f"        headlineWeight: {weight},")
        lines.append(
            "        navIndicatorRadius: NavIndicatorRadius("
            f"topStart: {fmt_number(nav_r['topStart'])}, "
            f"topEnd: {fmt_number(nav_r['topEnd'])}, "
            f"bottomEnd: {fmt_number(nav_r['bottomEnd'])}, "
            f"bottomStart: {fmt_number(nav_r['bottomStart'])}),"
        )
        lines.append(f"        cornerProfile: {corner_profile},")
        lines.append(f"        densityProfile: {density_profile},")
        lines.append(f"        motionProfile: {motion_profile}")
        lines.append("    )")
        if idx < len(layouts) - 1:
            lines.append("")

    lines.append("")
    lines.append("    /// Backward-compatible layout key aliases from canonical-tokens.json.")
    lines.append("    static let layoutAliases: [String: String] = [")
    for alias_key in sorted(layout_aliases.keys()):
        lines.append(
            f"        {swift_string(alias_key)}: {swift_string(layout_aliases[alias_key])},"
        )
    lines.append("    ]")
    lines.append("")
    lines.append("    static let all: [LayoutPack] = [")
    for ident in all_idents:
        lines.append(f"        {ident},")
    lines.append("    ]")
    lines.append("    static let `default`: LayoutPack = polished")
    lines.append("")
    lines.append("    static func byKey(_ key: String?) -> LayoutPack {")
    lines.append("        guard let key else { return `default` }")
    lines.append("        let trimmed = key.trimmingCharacters(in: .whitespaces)")
    lines.append(
        "        let resolved = layoutAliases[trimmed] ?? SemanticLookPrimitivesPolicy.canonicalAliases[trimmed] ?? trimmed"
    )
    lines.append("        return all.first { $0.key == resolved } ?? `default`")
    lines.append("    }")
    lines.append("}")
    lines.append(LAYOUT_PACKS_END)
    return "\n".join(lines)


def splice_layout_packs(theme_source: str, new_block: str) -> str:
    start_idx = theme_source.find(LAYOUT_PACKS_BEGIN)
    if start_idx == -1:
        raise ValueError(
            f"Missing start marker {LAYOUT_PACKS_BEGIN!r} in Theme.swift"
        )
    end_idx = theme_source.find(LAYOUT_PACKS_END, start_idx)
    if end_idx == -1:
        raise ValueError(
            f"Missing end marker {LAYOUT_PACKS_END!r} in Theme.swift"
        )
    end_idx += len(LAYOUT_PACKS_END)
    return theme_source[:start_idx] + new_block + theme_source[end_idx:]


def validate_snapshot(snapshot: dict[str, Any]) -> None:
    if snapshot.get("schemaVersion") != 4:
        raise ValueError(
            f"Expected schemaVersion 4, got {snapshot.get('schemaVersion')!r}"
        )
    palettes = snapshot.get("palettes", [])
    layouts = snapshot.get("layouts", [])
    if len(palettes) != 64:
        raise ValueError(f"Expected 64 canonical palettes, got {len(palettes)}")
    if len(layouts) != 21:
        raise ValueError(f"Expected 21 canonical layouts, got {len(layouts)}")


def run(
    snapshot_path: pathlib.Path,
    palettes_path: pathlib.Path,
    theme_path: pathlib.Path,
    check: bool,
) -> int:
    snapshot = json.loads(snapshot_path.read_text(encoding="utf-8"))
    validate_snapshot(snapshot)

    expected_palettes = render_palettes_swift(snapshot)
    layout_block = render_layout_packs_block(snapshot)
    current_theme = theme_path.read_text(encoding="utf-8")
    expected_theme = splice_layout_packs(current_theme, layout_block)

    if check:
        drifted: list[str] = []
        current_palettes = (
            palettes_path.read_text(encoding="utf-8")
            if palettes_path.exists()
            else ""
        )
        if current_palettes != expected_palettes:
            drifted.append(str(palettes_path))
        if current_theme != expected_theme:
            drifted.append(str(theme_path))
        if drifted:
            print(
                "FAIL: Generated Swift design token files have drifted from "
                f"{snapshot_path}:",
                file=sys.stderr,
            )
            for path in drifted:
                print(f"  - {path}", file=sys.stderr)
            print(
                "Run `python3 scripts/generate-design-tokens.py` to regenerate.",
                file=sys.stderr,
            )
            return 1
        print(
            f"OK: Design token catalogs match {snapshot_path.name} "
            f"(schema v{snapshot['schemaVersion']}, "
            f"{len(snapshot['palettes'])} palettes, "
            f"{len(snapshot['layouts'])} layouts)."
        )
        return 0

    palettes_path.write_text(expected_palettes, encoding="utf-8")
    theme_path.write_text(expected_theme, encoding="utf-8")
    print(
        f"Generated {palettes_path} ({len(snapshot['palettes'])} palettes) and "
        f"updated {theme_path} ({len(snapshot['layouts'])} layouts)."
    )
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Generate Swift design token catalogs from canonical-tokens.json."
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="Verify generated files match canonical-tokens.json without modifying them.",
    )
    parser.add_argument(
        "--snapshot",
        type=pathlib.Path,
        default=DEFAULT_SNAPSHOT,
        help="Path to canonical-tokens.json snapshot.",
    )
    parser.add_argument(
        "--palettes-out",
        type=pathlib.Path,
        default=DEFAULT_PALETTES_PATH,
        help="Path to generated Palettes.swift.",
    )
    parser.add_argument(
        "--theme-out",
        type=pathlib.Path,
        default=DEFAULT_THEME_PATH,
        help="Path to Theme.swift containing the generated LayoutPacks block.",
    )
    args = parser.parse_args(argv)
    return run(args.snapshot, args.palettes_out, args.theme_out, args.check)


if __name__ == "__main__":
    raise SystemExit(main())
