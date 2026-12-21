# Session 1688 (iOS): Gestures quick-play labels i18n

Android aea0d64b rebuilt the in-world Gestures quick-play
sheet on the manager's localized world_gestures_* strings
plus the new world_gestures_open_manager link label in
all 11 locales. iOS GesturesView is the manager itself
(shell.gestures.* keys); it has no quick-play sheet and
none of the world_gestures_* catalog.

- Localizable.xcstrings: 31 world_gestures_* keys x11
  verbatim Android aea0d64b strings_world.xml
  (%1$s -> %1$@, %1$d -> %1$lld), textual sorted
  insertion, pre-existing entries asserted semantically
  unchanged, placeholder parity asserted per locale.
- Typed L10n.World gestures* keys + allKeys.
- WorldGesturesQuickPlayLabels appended to
  GesturesSheet.swift: per-field English degradation
  (blank / raw key / control chars / missing or
  duplicated placeholder), section-count and play-cd
  render helpers.
- Policy seam only: the quick-play sheet mount (play
  rows, gestures-enabled banner with play disabled
  while paused, Open Gestures manager link to
  GesturesView) is queued; no iOS gestures-enabled
  state exists yet, so none was invented.

CI at session start: 3f2fc949 / 0a4812b8 / 86cf037f
Swift Lint + ShellCheck failure class, Appetize
pending/cancelled. Android unchanged eb3506e4.
Queued: quick-play sheet mount, live Mini-Map corner
overlay (MinimapView is a full sheet, not mountable
in the HUD), drawer/Landmark/Stand band gating,
declutter 8/5/3/11, Chat Intelligence aeaafdbe,
tombstones 7792cb5c, MCP full-control, declutter-12,
on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM).
