#!/usr/bin/env python3
"""Lint Linkpoint iOS localization catalogue and SwiftUI view usage.

Enforces:
1. No bare `String(localized:)` calls in SwiftUI views (`Linkpoint/*.swift`).
   Locale-aware resolution must go through `LocalizedStrings.resolve(_:locale:)`
   / `L10nKey.localized(in:)` (which passes an explicit `Locale` via
   `LocalizedStringResource`).
2. Every typed `L10nKey(rawValue:)` in `Linkpoint/LocalizedStrings.swift`
   exists in `Linkpoint/Localizable.xcstrings` without duplicates.
3. Every `L10n.<Path>` / `LocalizedStrings.<Path>` key reference in
   `Linkpoint/*.swift` resolves to a defined constant in `LocalizedStrings.swift`.
4. Every key (100% of entries, dotted and non-dotted) in
   `Linkpoint/Localizable.xcstrings` has non-empty `state: "translated"` entries
   for all 11 bundle locales (`en`, `es`, `fr`, `de`, `it`, `pt-BR`, `ru`, `ja`,
   `ko`, `zh-Hans`, `ar`), exact CLDR plural forms per locale, matching
   `{placeholder}` variables, and no unallowlisted English passthroughs.
5. No catalog translation contains disallowed non-Apple platform terminology
   (`Android`, `Android Keystore`, `OpenGL ES`, `GLES`) outside the explicit
   3-key explanatory allowlist.
6. No SwiftUI view file outside `scripts/localization-view-allowlist.json`
   contains hardcoded English UI literals, and the allowlist contains no
   stale entries.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

REQUIRED_LOCALES = ("en", "es", "fr", "de", "it", "pt-BR", "ru", "ja", "ko", "zh-Hans", "ar")
REQUIRED_PLURAL_FORMS: dict[str, tuple[str, ...]] = {
    "en": ("one", "other"),
    "es": ("one", "many", "other"),
    "fr": ("one", "many", "other"),
    "de": ("one", "other"),
    "it": ("one", "many", "other"),
    "pt-BR": ("one", "many", "other"),
    "ru": ("one", "few", "many", "other"),
    "ja": ("other",),
    "ko": ("other",),
    "zh-Hans": ("other",),
    "ar": ("zero", "one", "two", "few", "many", "other"),
}
PLACEHOLDER_RE = re.compile(r"\{([a-zA-Z_][a-zA-Z0-9_]*)\}")
BARE_STRING_LOCALIZED_RE = re.compile(r"\bString\s*\(\s*localized\s*:")
STRING_LITERAL_LOCALIZED_RE = re.compile(r'\bString\s*\(\s*localized\s*:\s*"')
L10N_KEY_DEF_RE = re.compile(r'L10nKey\s*\(\s*rawValue\s*:\s*"([^"]+)"\s*\)')
RAW_LSK_RE = re.compile(r'\bLocalizedStringKey\s*\(\s*"([^"]+)"\s*\)')
L10N_REF_RE = re.compile(
    r"\b(?:L10n|LocalizedStrings)\.([A-Z][A-Za-z0-9_]*(?:\.(?:`[A-Za-z_][A-Za-z0-9_]*`|[A-Za-z_][A-Za-z0-9_]*))+)"
)
HELPER_MEMBERS = {"key", "rawValue", "localized", "formatted"}

DISALLOWED_PLATFORM_TERM_RE = re.compile(
    r"\b(?:Android\s+Keystore|Android|OpenGL\s+ES|GLES)\b",
    re.IGNORECASE,
)
PLATFORM_TERMINOLOGY_ALLOWLIST = frozenset(
    {
        "shell.ao.this_is_the_d261_client",
        "shell.graphics.switch_between_full_metal_filament",
        "shell.local_region.hosting_runs_only_while_the",
    }
)

PASSTHROUGH_GLOBAL_ALLOWLIST = frozenset(
    {
        'chat.channel_short',
        'common.ok',
        'diagnostics.ping_rtt',
        'docked.animesh',
        'docked.avatar',
        'inventory.action.tp_destination',
        'outfits.badge.bom',
        'render_engine_filament_name',
        'screen.radar',
        'settings.restrained_love',
        'settings.tcp_tls',
        'shell.action.lod',
        'shell.app_shell.lod',
        'shell.calendar.slt_time_zone_name',
        'shell.camera.zoom',
        'shell.chat.channel_short',
        'shell.connected.lod',
        'shell.director.catmull_rom',
        'shell.docked.avatar',
        'shell.docked.filter_animesh',
        'shell.docked.im',
        'shell.docked.zen',
        'shell.help.report_issue_on_github',
        'shell.inventory_ext.teleport_destination_label',
        'shell.macro.command_placeholder',
        'shell.omnifilter.cmdline',
        'shell.omnifilter.omnifilter',
        'shell.outfits.bom',
        'shell.text_mode.animesh',
        'shell.ui.zoom_x',
        'shell.world_controls.axis_zoom',
        'snapshot.sl_j2k_dimensions',
        'tab_radar',
    }
)

PASSTHROUGH_PER_LOCALE_ALLOWLIST: dict[str, frozenset[str]] = {
    'es': frozenset(
        {
            'notecard.bytes_utf8',
            'screen.chat',
            'settings.scripts',
            'shell.action.director',
            'shell.app_shell.director',
            'shell.chat.segment_local',
            'shell.connected.director',
            'shell.docked.console_error',
            'shell.docked.local',
            'shell.docked.local_id',
            'shell.docked.no',
            'shell.graphics.general',
            'shell.inventory_ext.chip_script',
            'shell.lod.avatar_lod_factor',
            'shell.lod.lod_factor',
            'shell.macro.error_format',
            'shell.text_mode.avatar',
            'shell.ui.error',
            'tab_chat',
        }
    ),
    'fr': frozenset(
        {
            'blacklist.filter.permanent',
            'camera.label.mode_value',
            'camera.label.position_value',
            'camera.label.rotation_value',
            'chat.command.me',
            'chat.messages.title',
            'chrome.sections',
            'commerce_mesh_upload_description',
            'common.actions',
            'common.mode',
            'inventory.field.mode',
            'more_contacts_label',
            'parcel.description',
            'parcel.permissions',
            'parcel.section.administration',
            'screen.cache',
            'screen.chat',
            'screen.diagnostics',
            'screen.transactions',
            'search.inspector.duration_minutes',
            'session.teleport.destination',
            'settings.scripts',
            'settings.session_info',
            'shell.app_shell.cache',
            'shell.app_shell.diagnostics',
            'shell.app_shell.notifications_count_header',
            'shell.app_shell.notifications_title',
            'shell.asset_blacklist.permanent',
            'shell.asset_blacklist.session',
            'shell.blacklist.permanent',
            'shell.calendar.minutes_count',
            'shell.camera.mode',
            'shell.camera.position',
            'shell.chat.segment_local',
            'shell.chat.segment_messages',
            'shell.common.format',
            'shell.connected.session_id',
            'shell.connected.session_value',
            'shell.contacts.message_action',
            'shell.docked.actions',
            'shell.docked.agent',
            'shell.docked.description',
            'shell.docked.filter_avatars',
            'shell.docked.local',
            'shell.docked.session',
            'shell.groups.paid_invite_message_label',
            'shell.help.version_label',
            'shell.inventory.alpha',
            'shell.inventory_ext.chip_animation',
            'shell.inventory_ext.chip_script',
            'shell.inventory_ext.chip_texture',
            'shell.inventory_ext.mode_header',
            'shell.login.viewer_version',
            'shell.macro.callback_rule_line',
            'shell.notifications.section_count',
            'shell.notifications.title',
            'shell.omnifilter.action',
            'shell.omnifilter.section',
            'shell.sound.microphone',
            'shell.text_mode.animations',
            'shell.text_mode.avatar',
            'shell.ui.destination',
            'shell.ui.distance',
            'shell.ui.message',
            'shell.ui.type',
            'shell.ui.volume',
            'shell.upload.conversion',
            'shell.upload.description',
            'shell.upload.dimensions',
            'shell.world.cam',
            'shell.world_map.mode_destinations',
            'shell_notification_center_notifications',
            'sound.section.microphone',
            'streaming.section.cache_upper',
            'tab_chat',
            'updates.version_build',
        }
    ),
    'de': frozenset(
        {
            'ao.runtime.slot_value',
            'camera.label.position_value',
            'chat.local.sender_system',
            'chat.sender.system',
            'commerce_grid_search_teleport',
            'common.details',
            'common.offline',
            'common.online',
            'common.status_label',
            'diagnostics.simulator_fps',
            'docked.teleport_status',
            'group.chat.live_badge',
            'login.grid',
            'login.grid_name',
            'login.start.region',
            'map.region.agents_online',
            'more_outfits_short',
            'more_section_viewer_system',
            'notices.offline_im',
            'parcel.audio_stream',
            'radar.region_coords_value',
            'screen.cache',
            'screen.chat',
            'screen.offlinegrid',
            'screen.outfits',
            'screen.teleport',
            'search.inspector.region',
            'search.inspector.status',
            'settings.chat_and_im',
            'settings.system_match',
            'shell.ao.asset_uuid',
            'shell.ao.slot',
            'shell.app_shell.cache',
            'shell.app_shell.teleport_action',
            'shell.camera.position',
            'shell.common.details',
            'shell.common.format',
            'shell.common.name',
            'shell.common.status',
            'shell.connected.region',
            'shell.connected.region_value',
            'shell.contacts.details_section',
            'shell.contacts.offline_status',
            'shell.contacts.online_status',
            'shell.director.keyframe',
            'shell.docked.agent',
            'shell.docked.avatar_position',
            'shell.docked.local_region_hosting_lan',
            'shell.docked.poser_title',
            'shell.docked.region',
            'shell.docked.region_handle',
            'shell.docked.teleport',
            'shell.docked.teleport_status',
            'shell.groups.live',
            'shell.help.grid_label',
            'shell.help.region_label',
            'shell.help.renderer_label',
            'shell.help.version_label',
            'shell.inventory.alpha',
            'shell.inventory_ext.chip_animation',
            'shell.local_region.hosting',
            'shell.lod.mesh_lod',
            'shell.login.grid',
            'shell.login.start_region',
            'shell.login.viewer_version',
            'shell.macro.callbacks',
            'shell.macro.callbacks_header',
            'shell.outfits.title',
            'shell.radar.region_coords',
            'shell.rlva.rlva_status',
            'shell.sound.live',
            'shell.streaming.asset_streaming',
            'shell.teleport.region',
            'shell.ui.d_pad',
            'shell.ui.lod_debug_overlay',
            'shell.ui.offline',
            'shell.ui.online',
            'shell.ui.region',
            'shell.ui.status',
            'shell.ui.teleport_phase',
            'shell.world_map.agents_online',
            'shell.world_map.grid_coords',
            'shell_login_expressive_viewer',
            'social_info_teleport',
            'streaming.section.cache_upper',
            'tab_chat',
            'voice.section.moderation',
            'world_map.agents_online',
        }
    ),
    'it': frozenset(
        {
            'ao.runtime.slot_value',
            'chat.command.me',
            'chrome.backspace',
            'chrome.linkpoint_logo',
            'chrome.topbar.account_menu_a11y',
            'common.directory',
            'common.offline',
            'common.online',
            'docked.console_input',
            'login.password',
            'map.region.agents_online',
            'notices.offline_im',
            'screen.cache',
            'screen.chat',
            'search.inspector.area',
            'search.inspector.duration_minutes',
            'settings.nav_layout',
            'shell.action.privacy',
            'shell.ao.slot',
            'shell.app_shell.cache',
            'shell.app_shell.password_placeholder',
            'shell.app_shell.privacy',
            'shell.app_shell.section_chat_privacy',
            'shell.connected.privacy',
            'shell.contacts.offline_status',
            'shell.contacts.online_status',
            'shell.docked.console_input',
            'shell.docked.local_region_hosting_lan',
            'shell.docked.no',
            'shell.docked.poser_title',
            'shell.help.renderer_label',
            'shell.inventory_ext.chip_script',
            'shell.inventory_ext.chip_texture',
            'shell.local_region.hosting',
            'shell.lod.lod_debug',
            'shell.lod.mesh_lod',
            'shell.macro.console_title',
            'shell.section.chat_privacy',
            'shell.text_mode.avatar',
            'shell.ui.d_pad',
            'shell.ui.offline',
            'shell.ui.online',
            'shell.ui.volume',
            'shell.upload.file',
            'shell.world_map.agents_online',
            'shell.world_map.directory',
            'streaming.section.cache_upper',
            'tab_chat',
            'teleport.slurl_input',
            'world_map.agents_online',
        }
    ),
    'pt-BR': frozenset(
        {
            'common.item',
            'common.offline',
            'common.online',
            'common.status_label',
            'login.grid',
            'login.login_uri',
            'login.login_uri_placeholder',
            'map.region.agents_online',
            'notecard.bytes_utf8',
            'notices.offline_im',
            'screen.cache',
            'screen.gridconsole',
            'screen.login',
            'screen.offlinegrid',
            'search.inspector.status',
            'settings.nav_layout',
            'settings.scripts',
            'shell.app_shell.cache',
            'shell.app_shell.external_teleport_grid_host',
            'shell.chat.segment_local',
            'shell.common.status',
            'shell.connected.grid_host_value',
            'shell.connected.slurl_grid_host',
            'shell.contacts.offline_status',
            'shell.contacts.online_status',
            'shell.docked.grid_console_title',
            'shell.docked.local',
            'shell.docked.local_id',
            'shell.docked.vector_grid',
            'shell.help.grid_label',
            'shell.inventory_ext.chip_script',
            'shell.inventory_ext.item_section',
            'shell.inventory_ext.window_since_login',
            'shell.login.grid',
            'shell.macro.console_title',
            'shell.rlva.rlva_status',
            'shell.text_mode.avatar',
            'shell.ui.ao_status',
            'shell.ui.offline',
            'shell.ui.online',
            'shell.ui.status',
            'shell.ui.volume',
            'shell.world_map.agents_online',
            'shell.world_map.grid_coords',
            'shell_login_sgc_dialing_console_grid_link',
            'streaming.section.cache_upper',
            'world_map.agents_online',
        }
    ),
    'ja': frozenset(
        {
            'chat.command.me',
            'shell.login.viewer_version',
            'shell.macro.callback_rule_line',
        }
    ),
}

UI_LITERAL_RE = re.compile(
    r"""(?:\b(?:Text|Button|Label|Section|TextField|SecureField|Picker|Toggle|LabeledContent|GroupBox|NavigationLink|Stepper|Menu|DisclosureGroup|CommandMenu|AccessibleSwitchRow|AccessibleInlineToggle|AccessibleLabeledSlider|UnavailableCapabilityRow)\s*\(\s*|\.(?:navigationTitle|accessibilityLabel|accessibilityHint|alert|confirmationDialog|help)\s*\(\s*)(?:(?:title|label|prompt)\s*:\s*)?"((?:[^"\\]|\\.)+)" """.strip(),
    re.MULTILINE | re.DOTALL,
)
SWIFT_INTERP_RE = re.compile(r"\\\([^)]*\)")
ENGLISH_WORD_RE = re.compile(r"[A-Za-z]{2,}")


def strip_comments_preserving_lines(source: str) -> str:
    """Replace Swift line and block comments with spaces while keeping newlines."""
    out: list[str] = []
    i = 0
    n = len(source)
    while i < n:
        if source[i : i + 2] == "//":
            while i < n and source[i] != "\n":
                out.append(" ")
                i += 1
        elif source[i : i + 2] == "/*":
            depth = 1
            out.append("  ")
            i += 2
            while i < n and depth > 0:
                if source[i : i + 2] == "/*":
                    depth += 1
                    out.append("  ")
                    i += 2
                elif source[i : i + 2] == "*/":
                    depth -= 1
                    out.append("  ")
                    i += 2
                else:
                    out.append("\n" if source[i] == "\n" else " ")
                    i += 1
        elif source[i] == '"':
            if source[i : i + 3] == '"""':
                out.append('"""')
                i += 3
                while i < n and source[i : i + 3] != '"""':
                    out.append(source[i])
                    i += 1
                if i < n:
                    out.append('"""')
                    i += 3
            else:
                out.append('"')
                i += 1
                while i < n and source[i] != '"':
                    if source[i] == "\\" and i + 1 < n:
                        out.append(source[i : i + 2])
                        i += 2
                    else:
                        out.append(source[i])
                        i += 1
                if i < n:
                    out.append('"')
                    i += 1
        else:
            out.append(source[i])
            i += 1
    return "".join(out)


def strip_string_literals_preserving_lines(source: str) -> str:
    """Replace string literal contents with spaces so refs inside strings are ignored."""
    out: list[str] = []
    i = 0
    n = len(source)
    while i < n:
        if source[i] == '"':
            if source[i : i + 3] == '"""':
                out.append("   ")
                i += 3
                while i < n and source[i : i + 3] != '"""':
                    out.append("\n" if source[i] == "\n" else " ")
                    i += 1
                if i < n:
                    out.append("   ")
                    i += 3
            else:
                out.append(" ")
                i += 1
                while i < n and source[i] != '"':
                    if source[i] == "\\" and i + 1 < n:
                        out.append("  ")
                        i += 2
                    else:
                        out.append("\n" if source[i] == "\n" else " ")
                        i += 1
                if i < n:
                    out.append(" ")
                    i += 1
        else:
            out.append(source[i])
            i += 1
    return "".join(out)


def parse_defined_l10n_paths(localized_strings_source: str) -> tuple[set[str], list[str]]:
    """Return (defined_paths, raw_keys) parsed from LocalizedStrings.swift."""
    defined_paths: set[str] = set()
    raw_keys: list[str] = []
    enum_stack: list[tuple[str, int]] = []
    brace_depth = 0

    cleaned = strip_comments_preserving_lines(localized_strings_source)
    enum_decl_re = re.compile(r"\b(?:public\s+)?enum\s+([A-Za-z_][A-Za-z0-9_]*)\b")
    ext_decl_re = re.compile(r"\b(?:public\s+)?extension\s+(?:LocalizedStrings|L10n)\.([A-Za-z_][A-Za-z0-9_.]*)\b")
    let_decl_re = re.compile(
        r'\b(?:public\s+)?static\s+let\s+(`?[A-Za-z_][A-Za-z0-9_]*`?)\s*=\s*L10nKey\s*\(\s*rawValue\s*:\s*"([^"]+)"\s*\)'
    )

    for line in cleaned.splitlines():
        enum_match = enum_decl_re.search(line)
        ext_match = ext_decl_re.search(line)
        let_match = let_decl_re.search(line)

        if let_match:
            prop_name, raw_key = let_match.group(1).strip("`"), let_match.group(2)
            raw_keys.append(raw_key)
            # Drop the outer `LocalizedStrings` enum from the path prefix.
            ns_parts = [name for name, _ in enum_stack if name != "LocalizedStrings"]
            if ns_parts:
                defined_paths.add(".".join(ns_parts + [prop_name]))

        opens = line.count("{")
        closes = line.count("}")
        if enum_match and opens > 0:
            enum_stack.append((enum_match.group(1), brace_depth + 1))
        elif ext_match and opens > 0:
            for part in ext_match.group(1).split("."):
                enum_stack.append((part, brace_depth + 1))
        brace_depth += opens - closes
        while enum_stack and brace_depth < enum_stack[-1][1]:
            enum_stack.pop()

    return defined_paths, raw_keys


def line_number_at(text: str, offset: int) -> int:
    return text.count("\n", 0, offset) + 1


def find_hardcoded_ui_literals(source: str) -> list[tuple[int, str]]:
    """Return (line_no, literal) pairs for hardcoded English SwiftUI UI strings."""
    no_comments = strip_comments_preserving_lines(source)
    hits: list[tuple[int, str]] = []
    for match in UI_LITERAL_RE.finditer(no_comments):
        val = match.group(1)
        static_part = SWIFT_INTERP_RE.sub(" ", val)
        if not ENGLISH_WORD_RE.search(static_part):
            continue
        if " " not in val and ("." in val or "_" in val) and val == val.lower():
            continue
        line_no = line_number_at(source, match.start())
        hits.append((line_no, val))
    return hits


def lint(repo_root: Path) -> list[str]:
    errors: list[str] = []
    linkpoint_dir = repo_root / "Linkpoint"
    xcstrings_path = linkpoint_dir / "Localizable.xcstrings"
    localized_strings_path = linkpoint_dir / "LocalizedStrings.swift"

    if not xcstrings_path.is_file():
        return [f"Missing string catalogue: {xcstrings_path}"]
    if not localized_strings_path.is_file():
        return [f"Missing typed localization table: {localized_strings_path}"]

    try:
        catalog = json.loads(xcstrings_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        return [f"Invalid JSON in {xcstrings_path}: {exc}"]

    strings_table = catalog.get("strings")
    if not isinstance(strings_table, dict):
        return [f"Missing 'strings' object in {xcstrings_path}"]

    # 1. Parse LocalizedStrings.swift definitions and validate against catalogue.
    localized_source = localized_strings_path.read_text(encoding="utf-8")
    defined_paths, raw_keys = parse_defined_l10n_paths(localized_source)

    if not defined_paths:
        errors.append(f"No L10nKey constants found in {localized_strings_path}")

    seen_keys: set[str] = set()
    for raw_key in raw_keys:
        if raw_key in seen_keys:
            errors.append(f"Duplicate L10nKey rawValue '{raw_key}' in LocalizedStrings.swift")
        seen_keys.add(raw_key)
        if raw_key not in strings_table:
            errors.append(
                f"Typed key '{raw_key}' in LocalizedStrings.swift is missing from Localizable.xcstrings"
            )

    # Ensure every L10nKey(rawValue:) occurrence was accounted for.
    for match in L10N_KEY_DEF_RE.finditer(strip_comments_preserving_lines(localized_source)):
        raw_key = match.group(1)
        if raw_key not in strings_table:
            line_no = line_number_at(localized_source, match.start())
            errors.append(
                f"LocalizedStrings.swift:{line_no}: key '{raw_key}' not found in Localizable.xcstrings"
            )

    # 2. Check translation parity across all 11 bundle locales for 100% of catalog keys,
    #    enforce CLDR plural forms, state == "translated", placeholder parity,
    #    platform terminology hygiene, and anti-English passthrough checks.
    keys_to_check = sorted(strings_table.keys())
    for key in keys_to_check:
        entry = strings_table.get(key)
        if not isinstance(entry, dict):
            errors.append(f"Localizable.xcstrings: key '{key}' is missing or malformed")
            continue
        localizations = entry.get("localizations", {})
        if not isinstance(localizations, dict):
            errors.append(f"Localizable.xcstrings: key '{key}' has no localizations")
            continue
        placeholders_by_locale: dict[str, set[str]] = {}
        simple_values_by_locale: dict[str, str] = {}
        for loc in REQUIRED_LOCALES:
            loc_entry = localizations.get(loc)
            values: list[str] = []
            if isinstance(loc_entry, dict):
                unit = loc_entry.get("stringUnit")
                if isinstance(unit, dict) and isinstance(unit.get("value"), str):
                    unit_val = unit["value"]
                    if unit.get("state") != "translated":
                        errors.append(
                            f"Localizable.xcstrings: key '{key}' ({loc}) must have state 'translated', "
                            f"found '{unit.get('state')}'"
                        )
                    values.append(unit_val)
                    simple_values_by_locale[loc] = unit_val
                else:
                    plural_map = loc_entry.get("variations", {}).get("plural")
                    if isinstance(plural_map, dict):
                        for req_qty in REQUIRED_PLURAL_FORMS[loc]:
                            if req_qty not in plural_map:
                                errors.append(
                                    f"Localizable.xcstrings: plural key '{key}' ({loc}) is missing '{req_qty}' variant"
                                )
                        for qty, variant_obj in plural_map.items():
                            if isinstance(variant_obj, dict):
                                v_unit = variant_obj.get("stringUnit")
                                if isinstance(v_unit, dict) and isinstance(v_unit.get("value"), str):
                                    if v_unit.get("state") != "translated":
                                        errors.append(
                                            f"Localizable.xcstrings: plural key '{key}' ({loc}.{qty}) must have "
                                            f"state 'translated', found '{v_unit.get('state')}'"
                                        )
                                    v = v_unit["value"]
                                    if "%lld" not in v:
                                        errors.append(
                                            f"Localizable.xcstrings: plural key '{key}' ({loc}.{qty}) must contain %lld"
                                        )
                                    values.append(v)
            if not values or any(not v.strip() for v in values):
                errors.append(
                    f"Localizable.xcstrings: key '{key}' is missing non-empty '{loc}' translation"
                )
                continue
            loc_placeholders: set[str] = set()
            for value in values:
                loc_placeholders.update(PLACEHOLDER_RE.findall(value))
                if "%@" in value:
                    errors.append(
                        f"Localizable.xcstrings: key '{key}' ({loc}) uses '%@' instead of '{{var}}' placeholder"
                    )
                if key not in PLATFORM_TERMINOLOGY_ALLOWLIST:
                    term_match = DISALLOWED_PLATFORM_TERM_RE.search(value)
                    if term_match:
                        errors.append(
                            f"Localizable.xcstrings: key '{key}' ({loc}) contains disallowed "
                            f"platform terminology '{term_match.group(0)}'"
                        )
            placeholders_by_locale[loc] = loc_placeholders
        if len(placeholders_by_locale) == len(REQUIRED_LOCALES):
            en_ph = placeholders_by_locale["en"]
            for loc in REQUIRED_LOCALES[1:]:
                if placeholders_by_locale[loc] != en_ph:
                    errors.append(
                        f"Localizable.xcstrings: key '{key}' placeholder mismatch for '{loc}': "
                        f"expected {sorted(en_ph)}, got {sorted(placeholders_by_locale[loc])}"
                    )
        en_simple = simple_values_by_locale.get("en")
        if en_simple is not None:
            en_static = PLACEHOLDER_RE.sub("", en_simple)
            if ENGLISH_WORD_RE.search(en_static) and key not in PASSTHROUGH_GLOBAL_ALLOWLIST:
                for loc in REQUIRED_LOCALES[1:]:
                    loc_simple = simple_values_by_locale.get(loc)
                    if loc_simple == en_simple and key not in PASSTHROUGH_PER_LOCALE_ALLOWLIST.get(loc, frozenset()):
                        errors.append(
                            f"Localizable.xcstrings: key '{key}' ({loc}) is an unallowlisted English passthrough: {en_simple!r}"
                        )

    # 3. Scan all Swift files in Linkpoint/ for bare String(localized:) and unknown L10n references.
    swift_files = sorted(linkpoint_dir.glob("*.swift"))
    for swift_path in swift_files:
        source = swift_path.read_text(encoding="utf-8")
        no_comments = strip_comments_preserving_lines(source)
        code_only = strip_string_literals_preserving_lines(no_comments)

        if swift_path.name in ("LocalizedStrings.swift", "AppLocalization.swift"):
            for match in STRING_LITERAL_LOCALIZED_RE.finditer(no_comments):
                line_no = line_number_at(source, match.start())
                errors.append(
                    f"{swift_path.relative_to(repo_root)}:{line_no}: "
                    "bare String(localized: \"...\") is forbidden; use LocalizedStringResource(locale:)"
                )
        else:
            for match in BARE_STRING_LOCALIZED_RE.finditer(code_only):
                line_no = line_number_at(source, match.start())
                errors.append(
                    f"{swift_path.relative_to(repo_root)}:{line_no}: "
                    "bare String(localized:) ignores .environment(\\.locale); "
                    "use L10n.<Key>.key or L10n.<Key>.localized(in: locale)"
                )

        # Check explicit LocalizedStringKey("...") literals exist in the catalogue.
        for match in RAW_LSK_RE.finditer(no_comments):
            raw_key = match.group(1)
            if raw_key not in strings_table:
                line_no = line_number_at(source, match.start())
                errors.append(
                    f"{swift_path.relative_to(repo_root)}:{line_no}: "
                    f"LocalizedStringKey(\"{raw_key}\") is missing from Localizable.xcstrings"
                )

        # Check every L10n.<Path> / LocalizedStrings.<Path> reference is defined.
        for match in L10N_REF_RE.finditer(code_only):
            parts = [p.strip("`") for p in match.group(1).split(".")]
            if len(parts) > 2 and parts[-1] in HELPER_MEMBERS:
                parts.pop()
            if len(parts) < 2:
                continue
            ref_path = ".".join(parts)
            if ref_path not in defined_paths:
                line_no = line_number_at(source, match.start())
                errors.append(
                    f"{swift_path.relative_to(repo_root)}:{line_no}: "
                    f"unknown localization constant 'L10n.{ref_path}'"
                )

    # 4. Ratchet check: reject hardcoded English UI literals in migrated or new SwiftUI views.
    allowlist_path = repo_root / "scripts" / "localization-view-allowlist.json"
    if not allowlist_path.is_file():
        errors.append(f"Missing SwiftUI view allowlist: {allowlist_path}")
    else:
        try:
            allowlist_doc = json.loads(allowlist_path.read_text(encoding="utf-8"))
            allowlisted_list = allowlist_doc.get("allowlistedViews")
            if not isinstance(allowlisted_list, list) or not all(
                isinstance(item, str) for item in allowlisted_list
            ):
                errors.append(
                    f"Invalid 'allowlistedViews' array in {allowlist_path.relative_to(repo_root)}"
                )
                allowlisted_views: set[str] = set()
            else:
                allowlisted_views = set(allowlisted_list)
        except json.JSONDecodeError as exc:
            errors.append(f"Invalid JSON in {allowlist_path.relative_to(repo_root)}: {exc}")
            allowlisted_views = set()

        swift_files_by_name = {p.name: p for p in swift_files}
        for fname in sorted(allowlisted_views):
            if fname not in swift_files_by_name:
                errors.append(
                    f"{allowlist_path.relative_to(repo_root)}: stale entry '{fname}' "
                    "(file does not exist in Linkpoint/)"
                )

        for swift_path in swift_files:
            source = swift_path.read_text(encoding="utf-8")
            if ": View" not in source and "import SwiftUI" not in source:
                continue
            hits = find_hardcoded_ui_literals(source)
            if swift_path.name in allowlisted_views:
                if not hits:
                    errors.append(
                        f"{allowlist_path.relative_to(repo_root)}: stale entry '{swift_path.name}' "
                        "(view has 0 hardcoded English UI literals — remove it from the allowlist)"
                    )
            else:
                for line_no, literal in hits:
                    errors.append(
                        f"{swift_path.relative_to(repo_root)}:{line_no}: "
                        f"hardcoded English UI literal \"{literal}\" — migrate to L10n.<Key>"
                    )

    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description="Lint Linkpoint localization catalogue and SwiftUI views.")
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path(__file__).resolve().parent.parent,
        help="Path to the Linkpoint-Apple repository root.",
    )
    args = parser.parse_args()

    errors = lint(args.repo_root)
    if errors:
        print(f"Localization lint FAILED with {len(errors)} error(s):", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    print("Localization lint PASSED (0 errors).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
