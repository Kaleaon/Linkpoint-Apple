#!/usr/bin/env python3
"""Deterministic Swift icon catalog generator for Linkpoint-Apple.

Reads `docs/design-tokens/icon-registry.v1.json` (synced from
`Kaleaon/linkpoint-design`) and generates `Linkpoint/LinkpointIcons.swift`
with typed semantic role namespaces, SF Symbol `systemName` values, and
explicit RTL flip metadata aligned with `DirectionalIcon.swift`.

Usage:
  python3 scripts/generate-linkpoint-icons.py           # regenerate Linkpoint/LinkpointIcons.swift
  python3 scripts/generate-linkpoint-icons.py --check   # verify Linkpoint/LinkpointIcons.swift is up-to-date
"""

from __future__ import annotations

import argparse
from collections import defaultdict
from decimal import Decimal
import hashlib
import json
from pathlib import Path
import re
import sys
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
REGISTRY_REL_PATH = Path("docs/design-tokens/icon-registry.v1.json")
OUTPUT_REL_PATH = Path("Linkpoint/LinkpointIcons.swift")

ROLE_NAMESPACE_MAP: dict[str, tuple[str, str]] = {
    "action": ("Action", "action"),
    "avatar": ("Avatar", "avatar"),
    "communication": ("Comms", "communication"),
    "inventory": ("Inventory", "inventory"),
    "layout": ("Layout", "layout"),
    "media": ("Media", "media"),
    "navigation": ("Nav", "navigation"),
    "status": ("Status", "status"),
    "system": ("System", "system"),
    "world": ("World", "world"),
}

SF_SYMBOL_RE = re.compile(r"^[a-z0-9]+(\.[a-z0-9]+)*$")
GIT_SHA_RE = re.compile(r"^[0-9a-f]{40}$")
CONTENT_HASH_RE = re.compile(r"^sha256:[0-9a-f]{64}$")

SWIFT_KEYWORDS = frozenset(
    {
        "associatedtype",
        "class",
        "deinit",
        "enum",
        "extension",
        "fileprivate",
        "func",
        "import",
        "init",
        "inout",
        "internal",
        "let",
        "open",
        "operator",
        "private",
        "precedencegroup",
        "protocol",
        "public",
        "rethrows",
        "static",
        "struct",
        "subscript",
        "typealias",
        "var",
        "break",
        "case",
        "catch",
        "continue",
        "default",
        "defer",
        "do",
        "else",
        "fallthrough",
        "for",
        "guard",
        "if",
        "in",
        "repeat",
        "return",
        "throw",
        "switch",
        "where",
        "while",
        "as",
        "false",
        "is",
        "nil",
        "self",
        "Self",
        "super",
        "throws",
        "true",
        "try",
    }
)


def _canonicalize_number(val: int | float) -> str:
    d = Decimal(str(val)).normalize()
    if d == 0:
        return "0"
    if d == d.to_integral_value():
        return str(int(d))
    return format(d, "f")


def _canonicalize_json(val: Any) -> str:
    if val is None:
        return "null"
    if isinstance(val, bool):
        return "true" if val else "false"
    if isinstance(val, (int, float)):
        return _canonicalize_number(val)
    if isinstance(val, str):
        return json.dumps(val, ensure_ascii=False)
    if isinstance(val, list):
        return "[" + ",".join(_canonicalize_json(v) for v in val) + "]"
    if isinstance(val, dict):
        items = sorted(val.items(), key=lambda kv: kv[0])
        return "{" + ",".join(
            f"{json.dumps(k, ensure_ascii=False)}:{_canonicalize_json(v)}"
            for k, v in items
        ) + "}"
    raise TypeError(f"Unsupported JSON value type: {type(val).__name__}")


def compute_content_hash(doc: dict[str, Any]) -> str:
    payload = {
        k: v
        for k, v in doc.items()
        if k not in ("sourceCommit", "contentHash", "sourceContentHash")
    }
    digest = hashlib.sha256(_canonicalize_json(payload).encode("utf-8")).hexdigest()
    return f"sha256:{digest}"


def to_camel_case(slug: str) -> str:
    parts = [p for p in slug.split("_") if p]
    if not parts:
        return ""
    head = parts[0].lower()
    tail = "".join(p[0].upper() + p[1:] for p in parts[1:])
    ident = head + tail
    if ident in SWIFT_KEYWORDS:
        return f"`{ident}`"
    return ident


def _swift_string(value: str) -> str:
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def validate_and_parse(registry_path: Path) -> list[dict[str, Any]]:
    if not registry_path.is_file():
        raise ValueError(f"Missing icon registry at {registry_path}")

    doc = json.loads(registry_path.read_text(encoding="utf-8"))
    if not isinstance(doc, dict):
        raise ValueError("icon-registry.v1.json root must be a JSON object")

    if doc.get("schemaVersion") != 1:
        raise ValueError(f"Unsupported schemaVersion: {doc.get('schemaVersion')!r}")

    source_commit = doc.get("sourceCommit")
    if not isinstance(source_commit, str) or not GIT_SHA_RE.match(source_commit):
        raise ValueError(f"Invalid sourceCommit: {source_commit!r}")

    expected_hash = compute_content_hash(doc)
    for field in ("contentHash", "sourceContentHash"):
        declared = doc.get(field)
        if not isinstance(declared, str) or not CONTENT_HASH_RE.match(declared):
            raise ValueError(f"Invalid {field}: {declared!r}")
        if declared != expected_hash:
            raise ValueError(
                f"{field} mismatch: declared {declared!r} != computed {expected_hash!r}"
            )

    raw_icons = doc.get("icons")
    if not isinstance(raw_icons, list) or not raw_icons:
        raise ValueError("icon-registry.v1.json 'icons' must be a non-empty array")

    parsed: list[dict[str, Any]] = []
    seen_keys: set[str] = set()
    seen_props: dict[tuple[str, str], str] = {}

    for idx, entry in enumerate(raw_icons):
        key = str(entry.get("key", "")).strip()
        if "." not in key:
            raise ValueError(f"icons[{idx}]: malformed key {key!r}")
        if key in seen_keys:
            raise ValueError(f"icons[{idx}]: duplicate key {key!r}")
        seen_keys.add(key)

        role = str(entry.get("semanticRole", "")).strip()
        if role not in ROLE_NAMESPACE_MAP:
            raise ValueError(f"icons[{idx}] ({key}): unknown semanticRole {role!r}")
        namespace, role_case = ROLE_NAMESPACE_MAP[role]

        slug = key.split(".", 1)[1]
        prop_name = to_camel_case(slug)
        if not prop_name:
            raise ValueError(f"icons[{idx}] ({key}): invalid property name")
        if (namespace, prop_name) in seen_props:
            raise ValueError(
                f"icons[{idx}] ({key}): collides with {seen_props[(namespace, prop_name)]} "
                f"at LinkpointIcons.{namespace}.{prop_name}"
            )
        seen_props[(namespace, prop_name)] = key

        stroke = entry.get("strokeGuidance")
        if not isinstance(stroke, dict) or not isinstance(stroke.get("mirrorInRtl"), bool):
            raise ValueError(f"icons[{idx}] ({key}): missing strokeGuidance.mirrorInRtl")
        mirror_in_rtl = stroke["mirrorInRtl"]

        sf = entry.get("appleSfSymbol")
        if not isinstance(sf, dict):
            raise ValueError(f"icons[{idx}] ({key}): missing appleSfSymbol object")
        sf_name = sf.get("name")
        if not isinstance(sf_name, str) or not SF_SYMBOL_RE.match(sf_name):
            raise ValueError(f"icons[{idx}] ({key}): invalid appleSfSymbol.name {sf_name!r}")
        req_flip = sf.get("requiresExplicitRtlFlip")
        if not isinstance(req_flip, bool):
            raise ValueError(
                f"icons[{idx}] ({key}): missing boolean appleSfSymbol.requiresExplicitRtlFlip"
            )
        if not mirror_in_rtl and req_flip:
            raise ValueError(
                f"icons[{idx}] ({key}): requiresExplicitRtlFlip=true conflicts with mirrorInRtl=false"
            )
        min_os = sf.get("minOsVersion")
        if min_os is not None and not isinstance(min_os, str):
            raise ValueError(f"icons[{idx}] ({key}): invalid appleSfSymbol.minOsVersion")

        parsed.append(
            {
                "key": key,
                "namespace": namespace,
                "roleCase": role_case,
                "propName": prop_name,
                "systemName": sf_name,
                "requiresExplicitRTLFlip": req_flip,
                "minOsVersion": min_os,
            }
        )

    return parsed


def render_swift(icons: list[dict[str, Any]]) -> str:
    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for icon in icons:
        grouped[icon["namespace"]].append(icon)

    lines: list[str] = [
        "// AUTO-GENERATED by scripts/generate-linkpoint-icons.py from docs/design-tokens/icon-registry.v1.json.",
        "// Do not edit by hand. Run `python3 scripts/generate-linkpoint-icons.py` to regenerate.",
        "",
        "import SwiftUI",
        "",
        "/// Semantic role categories matching linkpoint-design's canonical icon registry.",
        "public enum LinkpointIconRole: String, CaseIterable, Hashable, Sendable {",
        "    case action",
        "    case avatar",
        "    case communication",
        "    case inventory",
        "    case layout",
        "    case media",
        "    case navigation",
        "    case status",
        "    case system",
        "    case world",
        "}",
        "",
        "/// A typed canonical icon entry carrying its SF Symbol name and RTL mirroring policy.",
        "public struct LinkpointIcon: Hashable, Sendable {",
        "    public let key: String",
        "    public let semanticRole: LinkpointIconRole",
        "    public let systemName: String",
        "    public let requiresExplicitRTLFlip: Bool",
        "    public let minOsVersion: String?",
        "",
        "    public init(",
        "        key: String,",
        "        semanticRole: LinkpointIconRole,",
        "        systemName: String,",
        "        requiresExplicitRTLFlip: Bool = false,",
        "        minOsVersion: String? = nil",
        "    ) {",
        "        self.key = key",
        "        self.semanticRole = semanticRole",
        "        self.systemName = systemName",
        "        self.requiresExplicitRTLFlip = requiresExplicitRTLFlip",
        "        self.minOsVersion = minOsVersion",
        "    }",
        "}",
        "",
        "/// SwiftUI view rendering a `LinkpointIcon` with its canonical RTL mirroring policy.",
        "public struct LinkpointIconImage: View {",
        "    public let icon: LinkpointIcon",
        "",
        "    public init(_ icon: LinkpointIcon) {",
        "        self.icon = icon",
        "    }",
        "",
        "    public var body: some View {",
        "        Image(systemName: icon.systemName)",
        "            .flipsForRightToLeftLayoutDirection(icon.requiresExplicitRTLFlip)",
        "    }",
        "}",
        "",
        "/// Canonical Linkpoint icon catalog generated from docs/design-tokens/icon-registry.v1.json.",
        "public enum LinkpointIcons {",
        f"    public static let iconCount: Int = {len(icons)}",
        "",
    ]

    namespaces = sorted(grouped.keys())
    all_refs: list[str] = []
    for ns_idx, ns in enumerate(namespaces):
        lines.append(f"    public enum {ns} {{")
        ns_icons = sorted(grouped[ns], key=lambda item: item["propName"].strip("`"))
        for item in ns_icons:
            prop = item["propName"]
            all_refs.append(f"{ns}.{prop}")
            flip_literal = "true" if item["requiresExplicitRTLFlip"] else "false"
            min_os_arg = (
                f", minOsVersion: {_swift_string(item['minOsVersion'])}"
                if item["minOsVersion"] is not None
                else ""
            )
            lines.append(
                f"        public static let {prop} = LinkpointIcon("
                f"key: {_swift_string(item['key'])}, "
                f"semanticRole: .{item['roleCase']}, "
                f"systemName: {_swift_string(item['systemName'])}, "
                f"requiresExplicitRTLFlip: {flip_literal}"
                f"{min_os_arg})"
            )
        lines.append("    }")
        if ns_idx < len(namespaces) - 1:
            lines.append("")

    lines.extend(
        [
            "",
            "    /// All generated canonical icons in deterministic order.",
            "    public static let allIcons: [LinkpointIcon] = [",
        ]
    )
    for ref in all_refs:
        lines.append(f"        {ref},")
    lines.extend(
        [
            "    ]",
            "",
            "    private static let byKey: [String: LinkpointIcon] = Dictionary(",
            "        uniqueKeysWithValues: allIcons.map { ($0.key, $0) }",
            "    )",
            "",
            "    /// Look up a canonical icon by its dot-separated registry key.",
            "    public static func icon(forKey key: String) -> LinkpointIcon? {",
            "        byKey[key]",
            "    }",
            "}",
            "",
        ]
    )
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Generate or check Linkpoint/LinkpointIcons.swift from docs/design-tokens/icon-registry.v1.json."
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=REPO_ROOT,
        help="Repository root directory.",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="Verify generated LinkpointIcons.swift is up-to-date without modifying files.",
    )
    args = parser.parse_args(argv)

    repo_root = args.repo_root.resolve()
    registry_path = repo_root / REGISTRY_REL_PATH
    output_path = repo_root / OUTPUT_REL_PATH

    try:
        icons = validate_and_parse(registry_path)
    except Exception as exc:  # noqa: BLE001
        print(f"FAIL: icon registry validation error: {exc}", file=sys.stderr)
        return 1

    rendered = render_swift(icons)

    if args.check:
        if not output_path.is_file():
            print(
                f"FAIL: missing generated {OUTPUT_REL_PATH.as_posix()}; "
                "run `python3 scripts/generate-linkpoint-icons.py`.",
                file=sys.stderr,
            )
            return 1
        actual = output_path.read_text(encoding="utf-8")
        if actual != rendered:
            print(
                f"FAIL: {OUTPUT_REL_PATH.as_posix()} is out of date with {REGISTRY_REL_PATH.as_posix()}; "
                "run `python3 scripts/generate-linkpoint-icons.py`.",
                file=sys.stderr,
            )
            return 1
        print(
            f"OK: {OUTPUT_REL_PATH.as_posix()} is up to date ({len(icons)} icons from {REGISTRY_REL_PATH.as_posix()})."
        )
        return 0

    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text(rendered, encoding="utf-8")
    print(f"Generated {output_path.relative_to(repo_root)} ({len(icons)} icons).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
