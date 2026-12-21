# Session 1720 - routine EEP preset + default name i18n

CI b71f4614/d42460af Lint + Swift Lint + Appetize all
completed/failure. Android delta since 164fd185 is one
commit, 03b0573e (routine EEP preset chips + blank-name
default localized).

Mirrored: catalog automation_custom_routine_default_name
+ world_quick_prefs_sky_preset_sunrise x11 verbatim
Android @03b0573e (6164->6166, pre-existing unchanged),
typed L10n.Shell.Automation.customRoutineDefaultName +
L10n.World.quickPrefsSkyPresetSunrise with allKeys.
Routine builder EEP picker now shows
preset.localizedLabel(in: locale) (existing
world_quick_prefs_sky_preset_* x11) while the stored
step preset stays the canonical English preset.label.
Blank routine name now saves under the localized
default via RoutineBuilderNamePolicy (Save gated only
on steps; blank/raw-key/placeholder default degrades
to English "Custom Routine", byte-identical English).

Disclosed divergence: Android routine options are
Region/Sunrise/Midday/Sunset/Midnight; iOS
QuickSkyPreset is Region/Midday/Portrait/Sunset/
Midnight with no Sunrise case (its sun values are the
Quick-Prefs set), so no Sunrise case was invented --
the sunrise key is catalog/typed seam-ready for when
a Sunrise preset exists.

UNVERIFIED-ON-APPLE (no Xcode here).
