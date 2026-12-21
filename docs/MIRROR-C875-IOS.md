# Mirror cycle 875 (iOS) - palette preset taglines i18n

Origin Apple ae142f84..f65167b7 is session 1710 alone
(parcel flag + ban/allowed i18n, Android ced67ac7):
already complete on iOS, verified-already, nothing to
mirror in.

Advanced instead the queued palette slice of Android
007b91f0: the five preset-group taglines
(settings_settings_theme_style_tagline_*) catalogued
x11 verbatim from Android (6111 -> 6116 keys,
pre-existing unchanged asserted), typed
L10n.Shell.Appearance.paletteTagline* in allKeys.
PaletteFamily.localizedTagline(locale:) resolves in
the in-app locale with per-field English degradation
(empty/raw-key -> the English tagline, which stays
byte-identical); the preset-group header strip and
its VoiceOver summary both use it. iOS parameters:
touch, single-window sheet, safe areas unchanged; no
macOS code.

Not taken from 007b91f0, disclosed: the preset-count
badge string is superseded on iOS by the c873 CLDR
plurals (appearance.preset_count), and the hero
"Graphics: <label>" badge has no iOS hero analogue
(no activeGraphicsLabel surface) - cataloguing it
would be a dead key.

UNVERIFIED-ON-APPLE (no Xcode in this sandbox;
swift_balance + replica checks only).
