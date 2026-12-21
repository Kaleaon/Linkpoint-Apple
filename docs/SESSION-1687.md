# Session 1687 (iOS): Build Studio status/sale i18n

Android 1436e802 localized the Build Studio multi-select
status, sale-type chips (reusing inventory_properties_sale_*),
and blank texture name; iOS hardcoded all three in English.

- Localizable.xcstrings: 7 keys x11 verbatim Android
  1436e802 (strings_world.xml + strings.xml), textual
  sorted insertion, pre-existing entries asserted
  semantically unchanged.
- Typed L10n.Shell.BuildStudio blankTextureName /
  statusMultiSelectOn / statusMultiSelectOff / saleNone /
  saleOriginal / saleCopy / saleContents + allKeys.
- BuildStudioSaleAndStatusLabels appended to
  BuildStudioSheetView.swift with per-field English
  degradation; blank-texture button and sale-type picker
  now bind localized labels in the in-app locale.
- WorldViewportHostView multi-select toggle gains a
  localized accessibility value (Android status wording;
  iOS has no status banner for the toggle).

Queued: declutter 8/5/3/11, Gestures aea0d64b, Chat
Intelligence aeaafdbe, tombstones 7792cb5c, MCP
full-control, declutter-12, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM).
