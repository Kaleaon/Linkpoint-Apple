# LOCALIZATION-CATALOG-IOS — Mirror cycle 457A (iOS leg, STAGED)

2026-12-11 ~12:20 CST. Sub-chunk A only: catalog + coverage
guardrail + plurals/format/fallback policy. Call-sites are
457B. Source read exactly via PAT route (gh.py, GH_LIMIT=
1000000, STATUS 200): Android PR #115 feature
188999315f0a0a76770556d2035a2c4719290bd8 (66f +2168/-873,
parent abbdd3dd77388387cfc8e0e6d4cbae73919d3254, merge
e3216501). HEAD form: 27a1c8a80bbe99bca29badd30ed31b8428baeff7
(consolidation, no strings_*.xml touched) and
6030ffad5dff400e1e24774ceda0dbaec5b20fd0 (catalog delta:
19 keys removed, 3 added, 1 renamed, 4 reworded). Apple
head 22510a82, base ecf69357 untouched (shell-only chunk,
U-67 not claimed). Disk 68 GB.

## Android contract (exact)

- Five domain catalogs, res/values/ only — source locale
  en, NO values-<locale> in the feature; debug pseudolocale
  en-rXA via isPseudoLocalesEnabled=true (build.gradle.kts
  +1). Feature counts: shell 226, settings 159, world
  154+4 plurals, social 157+3, commerce 58+1 = 754 strings
  + 8 plurals. HEAD counts: 223 / 156 / 153+4 / 148+3 /
  58+1 = 738 + 8. No arrays, no translatable=false, one
  formatted=false (cache-eviction "90%" sentence).
- Format: numbered positional %1$s..%7$s, %1$d, %2$d, %%
  once; indices contiguous from 1 everywhere (verified
  over all 746 HEAD entries by the vectors).
- Plurals (8, each one+other, each %1$d):
  upload_cost_linden, chat_group_notice_count,
  chat_group_notices_button, radar_nearby_count_header,
  world_gestures_active_subtitle,
  world_gestures_active_section,
  world_gestures_inventory_section,
  world_gesture_step_count. Only notice_count and
  step_count differ one/other in English.
- Guardrail UiLocalizationCoverageTest (+271): (1) coverage
  localized/(localized+hardcoded Text literals) >= 0.95
  over >= 55 UI files, 79 exempt exact tokens, 16 exempt
  units for interpolated literals, offenders sampled 15;
  (2) model layer @StringRes IDs + sealed
  RenderFallbackReason (GlesVersionTooLow,
  FilamentInitFailed), no English prose; (3) core surfaces
  stringResource/pluralStringResource + pseudolocales;
  (4) catalogs well-formed, duplicate-free (kind,name),
  positional format, plurals one+other, >=400 strings,
  >=5 plurals.
- Render keys (7): render_engine_{filament,gles}_{name,
  subtitle}, render_fallback_{gles_too_low %1$d.%2$d,
  filament_init_failed %1$s, running_gles %1$s}.

## Existing iOS surface credited / conflicts

- LanguagePreference.swift (U-63) already owns preference
  file, resolver ladder (exact->parent->same-language->en),
  supported en/fr/ja, community codes, {name} substitution.
  This chunk extends it; it does not re-decide language
  selection. Localizable.xcstrings: 350 dotted core keys,
  en/fr/ja complete, no plural variations.
- CONFLICT 1 (namespaces): dotted core keys + {name} vs
  snake_case shell keys + positional %n$. Both stay; never
  rename a key across namespaces. At landing the 746 shell
  entries join the same xcstrings as distinct keys.
- CONFLICT 2 (locale completeness): shell catalog is
  en-only; fr/ja fall back to English for these entries.
  The 350-key fr/ja completeness must not be quoted for
  the shell catalog — localeCoverage() reports per-locale.
- CONFLICT 3 (pseudolocale): Android en-rXA is a debug
  build flag; iOS analogue is the scheme pseudolanguage
  en-XA at landing, not shipped code. pseudoLocalize() is
  the testable transform only.
- iOS has no GLES engine (Filament/Metal): render_fallback
  GLES keys are catalog parity; no iOS call-site constructs
  glesVersionTooLow. Do not invent a GLES path.
- The Swift coverage guardrail honestly FAILS on today's
  iOS tree (Text("...") literals everywhere, call-sites
  are 457B). Staging the gate is not passing it.

## Staged files

- LocalizationCatalogPolicy.swift — domains/counts, format
  validation, catalog validation, plural selection,
  fallback ladder, coverage guardrail (Swift literal
  scanner), pseudolocalize, RenderFallbackReasonPolicy.
- LocalizationCatalogManifest.json — all 746 HEAD entries
  (key/domain/kind/en text or variants), generated
  programmatically from the feature patches + 6030ffad
  delta; the landing input for the xcstrings merge.
- LocalizationCatalogPolicyTests.swift — 7 XCTest.
- LocalizationCatalogVectors.py — python mirror + manifest
  validation (every entry format-checked).
- LANDING-NOTE.md.

## Gaps / catch-up

- s896 flag blocks landing (not re-asked); Xcode proof
  pending, UNVERIFIED-ON-APPLE.
- 457B: migrate iOS call-sites to String(localized:)/
  LocalizedStringKey, plural variations in xcstrings,
  scheme pseudolanguage check, coverage >= 0.95 over the
  iOS UI files, Dynamic Type/safe-area truncation pass.
- fr/ja translation of the 746 shell entries is owed
  (native-speaker review, same class as the core table);
  until then English fallback is the honest state.
