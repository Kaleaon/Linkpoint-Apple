# Mirror cycle 869 (iOS) - blank custom-theme name localizes

Apple d42e1c77..b09c7106 is s1702 alone (controller
short-action/stick 33 keys x11): the c868 stage already
landed there, so it is not duplicated. Android
164f0e30..06d02979 is four i18n commits; taken first:
ea79fa70, blank custom-theme name falls back to the
localized theme-studio placeholder instead of hardcoded
English (trimmed, capped at 48, blank localized value
falls back to the English default).

iOS gap verified at b09c7106: CustomThemeCodec
.normalizeThemeName always returned the English
defaultThemeName, even though
shell.appearance.theme_name_placeholder already carries
the same English value in all 11 locales. The codec now
takes localizedDefaultName (English default keeps tests
and previews stable) through normalizeThemeName,
validateThemeJson, toJsonString, parsePersistedOrNull,
encodeSharedTheme/encodeShareLink and decodeSharedTheme,
mirroring Android. Host wiring uses each surface's own
locale: RenderingSettingsStore resolves the placeholder
in appLocale for persisted parse, save, import and
appearance serialization; the Theme Studio and Appearance
sheets resolve it in the SwiftUI environment locale for
save and JSON export. iOS parameters: single-window
touch sheet, safe areas unchanged, pure name lookup with
no lifecycle or persistence-format change (the saved name
is simply the localized string, as on Android).

Queued, not taken this cycle: grid splash status/error
3983c2bf (9 keys), region flag b87bd57a (12), region
rating 06d02979 (4), parcel flags/ban, palette,
parcel-media, stream, l1 preset binding, voice-plan host
wiring, declutter/slash/ES2/MCP.

UNVERIFIED-ON-APPLE (no Xcode here).
