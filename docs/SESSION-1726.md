# Session 1726 (iOS) - shape-sync/rebake fallback i18n

Android 5c31eba0..6ff3b59f (13 commits, CI/merges/
guardrails) carries one i18n contract: a9618a04 makes
BodyShapeStudio's shape-sync and rebake actions pass
the existing localized
settings_outfits_error_shape_sync_failed /
bom_layer_error_rebake_unavailable fallbacks (x11,
strings_settings.xml) instead of surfacing hardcoded
English defaults on exception.

iOS gap: neither string exists in the catalog, and
there is no generic exception fallback to bind --
SsaShapeSyncCoordinator failures carry specific
messages (not-connected, missing
UpdateAvatarAppearance cap, HTTP detail) that must
not be flattened to a generic string. No caller was
invented and no specific message was replaced.

Mirrored the string contract: catalog
shell.outfits.error_shape_sync_failed +
shell.outfits.error_rebake_unavailable, 2 keys x11
verbatim Android @a9618a04 (6196->6198, pre-existing
entries unchanged), typed
L10n.Shell.Outfits.errorShapeSyncFailed /
errorRebakeUnavailable + allKeys, and
ShapeSyncFallbackLabels in SsaShapeSaveBakePolicy.swift
(per-field English degradation on blank / raw-key /
Android-key / placeholder / control-character values)
for the first generic-failure surface. 4 XCTest.
UNVERIFIED-ON-APPLE.
