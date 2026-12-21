# Session 1682 (iOS): HUD visibility catalog x11

Cycle-850 follow-up. Android 2679861b shipped the
hud_visibility_* strings (14 keys) in strings_world.xml
across 11 locales; iOS had the English labels struct and
Quick-Prefs toggles only (code search hud_visibility = 0).

- Localizable.xcstrings: 14 hud_visibility_* keys x11
  verbatim Android 2679861b (values -> en, values-pt-rBR
  -> pt-BR, values-zh-rCN -> zh-Hans; Android \' unescaped).
  Textual insertion at sorted position; pre-existing
  entries asserted semantically unchanged, no
  re-serialization churn.
- LocalizedStrings: typed L10n.Shell.QuickPrefs
  hudVisibility* keys + allKeys.
- HudClusterVisibilityLabels.localized(in:) / resolve
  with MicRecorderLabels-style per-field degradation
  (blank / raw key / stray % / control chars -> English).
- QuickPrefs hudVisibilityControls now binds
  .localized(in: locale) instead of .english.
- XCTest: resolve, per-field degradation, English parity.

Still queued: gating live cockpit clusters on the
visibility flags, restore chip, Chat Intelligence
aeaafdbe, tombstones 7792cb5c, MCP full-control,
BuildStudio 1436e802, declutter-12, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM).
