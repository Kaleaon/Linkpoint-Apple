#!/usr/bin/env python3
"""Unit tests for tools/ci/check_l10n_and_rtl_guardrails.py."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_l10n_and_rtl_guardrails as guardrails


def _make_valid_xcstrings(keys: dict[str, str]) -> dict:
    strings: dict[str, dict] = {}
    for key, en_value in keys.items():
        localizations = {}
        for locale in guardrails.REQUIRED_LOCALES:
            localizations[locale] = {
                "stringUnit": {
                    "state": "translated",
                    "value": en_value,
                }
            }
        strings[key] = {"localizations": localizations}
    return {"sourceLanguage": "en", "strings": strings, "version": "1.0"}


def _seed_clean_repo(root: Path) -> None:
    lp = root / "Linkpoint"
    lp.mkdir(parents=True, exist_ok=True)
    (lp / "LocalizedStrings.swift").write_text(
        'let k1 = L10nKey(rawValue: "sample.greeting")\n'
        'let k2 = L10nKey(rawValue: "sample.welcome")\n',
        encoding="utf-8",
    )
    (lp / "Localizable.xcstrings").write_text(
        json.dumps(
            _make_valid_xcstrings(
                {
                    "sample.greeting": "Hello",
                    "sample.welcome": "Welcome {name}",
                }
            )
        ),
        encoding="utf-8",
    )
    (lp / "DirectionalIcon.swift").write_text(
        'let allowed = "chevron.right"\n',
        encoding="utf-8",
    )
    (lp / "WorldMovementPad.swift").write_text(
        'let physicalTurn = "chevron.left"\n',
        encoding="utf-8",
    )
    (lp / "SampleView.swift").write_text(
        '// Text(mode.rawValue) in comment should be ignored\n'
        '/* Image(systemName: "chevron.right") in block comment */\n'
        'let ok = Text(mode.labelKey.key)\n'
        '.linkpointSheetChrome(title: L10n.Shell.Common.done)\n',
        encoding="utf-8",
    )


class GuardrailTests(unittest.TestCase):
    def test_clean_repo_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_clean_repo(root)
            violations = guardrails.check_repo(root)
            self.assertEqual(violations, [])

    def test_detects_raw_value_text(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_clean_repo(root)
            (root / "Linkpoint" / "BadView.swift").write_text(
                "var body: some View { Text(mode.rawValue) }\n",
                encoding="utf-8",
            )
            violations = guardrails.check_repo(root)
            rules = [v.rule for v in violations]
            self.assertIn("raw-value-text", rules)

    def test_detects_verbatim_sheet_chrome_title(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_clean_repo(root)
            (root / "Linkpoint" / "BadSheet.swift").write_text(
                '.linkpointSheetChrome(title: "Settings")\n'
                'SheetChromeModifier(title: "Other")\n',
                encoding="utf-8",
            )
            violations = guardrails.check_repo(root)
            rules = [v.rule for v in violations]
            self.assertEqual(rules.count("sheet-chrome-verbatim"), 2)

    def test_detects_unmirrored_directional_symbol_and_literal_prompt(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_clean_repo(root)
            (root / "Linkpoint" / "BadRtlView.swift").write_text(
                'Image(systemName: "chevron.right")\n'
                'Label("Detach", systemImage: "arrow.up.right.square")\n'
                'Text(">")\n',
                encoding="utf-8",
            )
            violations = guardrails.check_repo(root)
            rules = [v.rule for v in violations]
            self.assertEqual(rules.count("rtl-directional-symbol"), 2)
            self.assertEqual(rules.count("rtl-literal-prompt"), 1)

    def test_detects_missing_locale_and_placeholder_mismatch(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_clean_repo(root)
            xc = _make_valid_xcstrings(
                {
                    "sample.greeting": "Hello",
                    "sample.welcome": "Welcome {name}",
                }
            )
            del xc["strings"]["sample.greeting"]["localizations"]["ar"]
            xc["strings"]["sample.welcome"]["localizations"]["fr"]["stringUnit"]["value"] = (
                "Bienvenue {wrong}"
            )
            (root / "Linkpoint" / "Localizable.xcstrings").write_text(
                json.dumps(xc),
                encoding="utf-8",
            )
            violations = guardrails.check_repo(root)
            messages = "\n".join(v.message for v in violations)
            self.assertIn('locale "ar"', messages)
            self.assertIn("placeholder mismatch", messages)

    def test_detects_missing_key_in_xcstrings(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_clean_repo(root)
            (root / "Linkpoint" / "LocalizedStrings.swift").write_text(
                'let k1 = L10nKey(rawValue: "sample.missing")\n',
                encoding="utf-8",
            )
            violations = guardrails.check_repo(root)
            self.assertTrue(any("missing from" in v.message for v in violations))

    def test_accepts_valid_plural_variations_and_flags_empty_variant(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            _seed_clean_repo(root)
            (root / "Linkpoint" / "LocalizedStrings.swift").write_text(
                'let k1 = L10nKey(rawValue: "sample.items")\n',
                encoding="utf-8",
            )
            localizations = {
                locale: {
                    "variations": {
                        "plural": {
                            "one": {
                                "stringUnit": {
                                    "state": "translated",
                                    "value": "%lld item",
                                }
                            },
                            "other": {
                                "stringUnit": {
                                    "state": "translated",
                                    "value": "%lld items",
                                }
                            },
                        }
                    }
                }
                for locale in guardrails.REQUIRED_LOCALES
            }
            xc = {
                "sourceLanguage": "en",
                "strings": {"sample.items": {"localizations": localizations}},
                "version": "1.0",
            }
            (root / "Linkpoint" / "Localizable.xcstrings").write_text(
                json.dumps(xc),
                encoding="utf-8",
            )
            self.assertEqual(guardrails.check_repo(root), [])

            xc["strings"]["sample.items"]["localizations"]["de"]["variations"]["plural"]["other"]["stringUnit"]["value"] = "   "
            (root / "Linkpoint" / "Localizable.xcstrings").write_text(
                json.dumps(xc),
                encoding="utf-8",
            )
            violations = guardrails.check_repo(root)
            self.assertTrue(any('locale "de"' in v.message for v in violations))


if __name__ == "__main__":
    unittest.main()
