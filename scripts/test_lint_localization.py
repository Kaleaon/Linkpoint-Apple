#!/usr/bin/env python3
"""Unit tests for scripts/lint_localization.py."""

from __future__ import annotations

import json
import plistlib
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import lint_localization as ll


def _seed_minimal_repo(
    root: Path,
    *,
    view_source: str,
    extra_keys: dict[str, str] | None = None,
) -> None:
    linkpoint = root / "Linkpoint"
    scripts_dir = root / "scripts"
    linkpoint.mkdir(parents=True, exist_ok=True)
    scripts_dir.mkdir(parents=True, exist_ok=True)

    (linkpoint / "LocalePackCatalogPolicy.swift").write_text(
        """
        enum LocalePackCatalogPolicy {
            static let all = [
                entry("en", "English", "English", "en", "en", false, ["one", "other"]),
                entry("de", "German", "Deutsch", "de", "de", false, ["one", "other"]),
            ]
            static let bundledLocalizations: Set<String> = ["en", "de"]
        }
        """,
        encoding="utf-8",
    )

    with (linkpoint / "Info.plist").open("wb") as fh:
        plistlib.dump({"CFBundleLocalizations": ["en", "de"]}, fh)

    (linkpoint / "LocalizedStrings.swift").write_text(
        """
        public enum LocalizedStrings {
            public enum Shell {
                public enum Payment {
                    public static let spendGuardrailAcknowledge = L10nKey(rawValue: "shell.payment.spend_guardrail_acknowledge")
                }
                public enum WorldMap {
                    public static let teleportToRegionCoordsA11y = L10nKey(rawValue: "shell.world_map.teleport_to_region_coords_a11y")
                }
                public enum Common {
                    public static let `default` = L10nKey(rawValue: "shell.common.default")
                }
            }
        }
        """,
        encoding="utf-8",
    )

    strings_table: dict[str, dict] = {
        "shell.payment.spend_guardrail_acknowledge": {
            "localizations": {
                "en": {"stringUnit": {"state": "translated", "value": "I understand the spend warning"}},
                "de": {"stringUnit": {"state": "translated", "value": "Ich verstehe die Ausgabenwarnung"}},
            }
        },
        "shell.world_map.teleport_to_region_coords_a11y": {
            "localizations": {
                "en": {"stringUnit": {"state": "translated", "value": "Teleport to {region} ({x}, {y}, {z})"}},
                "de": {"stringUnit": {"state": "translated", "value": "Nach {region} ({x}, {y}, {z}) teleportieren"}},
            }
        },
        "shell.common.default": {
            "localizations": {
                "en": {"stringUnit": {"state": "translated", "value": "Default"}},
                "de": {"stringUnit": {"state": "translated", "value": "Standard"}},
            }
        },
    }
    if extra_keys:
        for key, en_val in extra_keys.items():
            strings_table[key] = {
                "localizations": {
                    "en": {"stringUnit": {"state": "translated", "value": en_val}},
                    "de": {"stringUnit": {"state": "translated", "value": f"DE: {en_val}"}},
                }
            }

    (linkpoint / "Localizable.xcstrings").write_text(
        json.dumps({"sourceLanguage": "en", "strings": strings_table, "version": "1.0"}, indent=2, sort_keys=True),
        encoding="utf-8",
    )
    (scripts_dir / "localization-passthrough-allowlist.json").write_text(
        json.dumps({"global": [], "perLocale": {}}, indent=2),
        encoding="utf-8",
    )
    (scripts_dir / "localization-view-allowlist.json").write_text(
        json.dumps({"allowlistedViews": []}, indent=2),
        encoding="utf-8",
    )
    (linkpoint / "SampleView.swift").write_text(view_source, encoding="utf-8")


class LintLocalizationMultilineTests(unittest.TestCase):
    def test_multiline_l10n_chains_pass(self) -> None:
        view_source = """
        import SwiftUI

        struct SampleView: View {
            @Environment(\\.locale) private var locale

            var body: some View {
                VStack {
                    Text(
                        L10n.Shell.Payment
                            .spendGuardrailAcknowledge
                            .localized(in: locale)
                    )
                    Text(
                        LocalizedStrings.Shell.WorldMap
                            .teleportToRegionCoordsA11y
                            .formatted(in: locale, values: ["region": "Sandbox", "x": "128", "y": "128", "z": "25"])
                    )
                    Text(
                        L10n.Shell.Common
                            .`default`
                            .key
                    )
                }
            }
        }
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_minimal_repo(root, view_source=view_source)
            errors = ll.lint(root)
            self.assertEqual(errors, [])

    def test_invalid_multiline_l10n_chain_is_flagged(self) -> None:
        view_source = """
        import SwiftUI

        struct SampleView: View {
            @Environment(\\.locale) private var locale

            var body: some View {
                Text(
                    L10n.Shell.Payment
                        .doesNotExist
                        .localized(in: locale)
                )
            }
        }
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_minimal_repo(root, view_source=view_source)
            errors = ll.lint(root)
            self.assertEqual(len(errors), 1)
            self.assertIn("unknown localization constant 'L10n.Shell.Payment.doesNotExist'", errors[0])

    def test_multiline_l10n_chain_with_dot_on_previous_line_passes(self) -> None:
        view_source = """
        import SwiftUI

        struct SampleView: View {
            @Environment(\\.locale) private var locale

            var body: some View {
                Text(
                    L10n.Shell.Payment.
                        spendGuardrailAcknowledge.
                        localized(in: locale)
                )
            }
        }
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_minimal_repo(root, view_source=view_source)
            errors = ll.lint(root)
            self.assertEqual(errors, [])


if __name__ == "__main__":
    unittest.main()
