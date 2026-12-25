# Mirror cycle 1035 (iOS): CLICK_ACTION_IGNORE pick pass-through

Android 2f96d54d (in ba6dc07e..72a95b9d) filtered
CLICK_ACTION_IGNORE prims in WorldPicker with mode-aware
pass-through. Apple 93c061c7..c6a9efff (s1914 particle
StartAge) and 910fcfff (s1915 baked-channel) verified,
not duplicated.

iOS audit at 910fcfff: WorldClickAction carried the wire
values incl. ignore=9, but no effective-action inheritance
and no ignore pass-through existed (code search
resolveEffective/ignoreClickAction/clickActionIgnore: 0).

Landed in Linkpoint/WorldPickActionPolicy.swift:
WorldClickActionNode + WorldClickActionIgnorePolicy --
resolveEffective (non-avatar .touch prims inherit first
non-.touch ancestor action, max 8 hops, stop before avatar
parent, missing-parent fallbackRoot non-avatar/not-self
only), shouldSkipInPick (pass-through on + non-avatar +
effective .ignore; .disabled blocks; avatars never skip),
ignoreClickActionIgnore mode rule (build selection or
build pick filter keeps IGNORE prims selectable).
XCTest testClickActionIgnore1035 mirrors Android
WorldPickerTest rows (direct/inherited ignore, disabled,
avatar/seat, fallback, mode).

iOS parameters: pure policy for the single-window touch
viewport; caller applies shouldSkipInPick before any
candidate-cap accounting and supplies scene nodes/lookup.
No safe-area, lifecycle, or entitlement change.
UNVERIFIED-ON-APPLE (no Xcode here). Wiring the live
picker/coordinator call sites remains catch-up.
