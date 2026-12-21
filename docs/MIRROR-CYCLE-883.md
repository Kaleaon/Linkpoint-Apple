# Mirror cycle 883 (iOS) - appearance mode/CRT i18n

Apple d42460af..2e6be36d is s1719 calc + s1720 routine
EEP, so Android 164fd185..03b0573e was verified-already
(contract out, not duplicated). Android then moved
03b0573e..d5bbd617 (appearance mode + CRT status labels
localized); that bounded delta is mirrored here.
TrustedGridDomains (c882 staged) remains queued.

Mirrored d5bbd617: catalog settings_appearance_* 13
keys x11 verbatim Android @d5bbd617 (6166->6179,
pre-existing unchanged), typed
L10n.Shell.Appearance.modeLight/modeDark/crtOn/crtOff/
badgeCrt*/badgeGlass*/effectsPausedNote/palette*Cd
+allKeys, AppearanceStatusLabels seam (per-field
English degradation, paused wins over on/off).
Wired in in-app locale: preview-card CRT badge and
dark-mode badge (light badge stays Daylight, matching
Android enum_palette_family_daylight; English
byte-identical), palette-row icon/row accessibility
description (English now Light/Dark palette, matching
Android palette_*_cd). crt_on/off launcher status,
glass badges and effects-paused note are seam-ready:
the iOS preview has no power-policy paused state,
glass badge, or launcher subtitle surface yet.
UNVERIFIED-ON-APPLE (no Xcode).
