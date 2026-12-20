# Session 1635 (iOS) — cache-operation status labels

Android 18e78ee0 localized cache move/clear/purge and
grid-removal status messages (20 settings_cache_operation_*
keys x11). Landed here: the four clear running/success
labels with a live iOS surface, as shell.cache.operation_*
x11 verbatim Android translations.

- CacheOperationStatus + CacheOperationStatusLabels
  (CacheSettingsView.swift) with localized(in:) in the
  sheet locale; blank/raw-key catalog values degrade to
  English.
- RenderingSettingsStore publishes cacheOperationStatus:
  clearing on enqueue, cleared on completion; a stale
  session generation clears the status instead of leaving
  a stuck running message. CacheSettingsView shows it as
  a footnote status row (settings_cache_operation_status).
- Typed L10n.Shell.Cache keys + allKeys; XCTest.

Queued (no iOS surface / no honest signal): move and
already-external/internal (no external storage, D75.3),
purge and grid-remove (no iOS UI), failure labels (iOS
clear calls report no failure), skipped and
maintenance-complete. UNVERIFIED-ON-APPLE.
