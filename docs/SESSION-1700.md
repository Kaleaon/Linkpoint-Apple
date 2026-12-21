# Session 1700 - sky preset chip labels i18n

CI 39ed1f63 Lint + Swift Lint failure, Appetize
pending; 049cb5d8 same, Appetize cancelled. Android
01e768d2..45ac1b21 is one controller-hotspot i18n
commit, queued.

Took queued bebdcae5 (phototools sky-preset chips +
default pick name). iOS had no
world_quick_prefs_sky_preset_* catalog keys at all:
QuickSkyPreset.label hardcoded English into the
QuickPrefs sky chips and the docked phototools sky
list. Catalog now carries all six Android keys
(region/midday/golden_hour/portrait/sunset/midnight)
verbatim x11, typed L10n.World quickPrefsSkyPreset*
keys + allKeys, and QuickSkyPreset.localizedLabel
with per-field degradation to the English label
(blank/raw-key/control/percent values rejected).
QuickPrefs chips, the phototools sky list, and the
capture-lighting context value bind the in-app
locale; identifiers/testTags stay English, matching
Android. iOS has no Golden Hour preset case (its
five are region/midday/portrait/sunset/midnight), so
that key is catalog parity only. The bebdcae5
social_profile_pick_default_name half has no iOS
surface: pick saving validates a name
(ResidentProfileWriteValidator) and no blank-title
"My Pick" fallback exists, so none was invented;
that key stays queued for a blank-title surface.
"Region Default" capture wording is unchanged.

UNVERIFIED-ON-APPLE (no Xcode here).
