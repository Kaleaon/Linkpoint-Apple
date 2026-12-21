# Mirror cycle 873 (iOS) - preset-count badge plurals

Android `eadcda59` converted the preset-group count badge
from a single string to CLDR plurals in all 11 locales
(Publish #703 PluralsCandidate). iOS still resolved the
single-form `appearance.preset_count` (`{count} presets`
in every quantity, so 1 read "1 presets") and its
VoiceOver summary hardcoded English `\(count) presets`.

This leg, in iOS parameters (touch, single window,
safe areas; no macOS code): `appearance.preset_count`
becomes plural variations with the Android forms
verbatim (`%1$d` -> `%1$lld`; ar zero/one/two/few/many/
other, ru one/few/many/other, es/fr/it/pt-BR
one/many/other, en/de one/other, ja/ko/zh-Hans other),
catalog key count unchanged at 6094 and every other
entry byte-identical. `PresetGroupHeaderStrip` badge
and accessibility summary both resolve through
`AppLocalization.plural` in the in-app locale. English
other is byte-identical; one is new ("1 preset").

Also in the Android delta: `eccc1262` (null MCP
registration context) has no Swift analogue - no
optional-context provider or init-order hazard in the
iOS MCP approval path - and `df59ae79` only repairs
duplicated lines, not copied. Passthrough translations
`4a526899`/`b08ce6ea` stay queued.

UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
