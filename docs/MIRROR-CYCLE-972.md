# Mirror cycle 972 — iOS leg

Target: Android 705a4c2c..4b2a1bdc (ahead 169, Stitch train).
Taken: e5500925 inventory creation-date / Since Logoff filters —
the bounded genuine contract iOS lacked (no InventoryDateFilter
in the Apple tree at 2f4fff8f). Other delta groups (ARCore/GLES,
Stargate/Pip-Boy chrome, Wear OS, CI) are Android-only or
already-queued iOS work (requeue-on-evict, deselect verb/signal,
local-texture promotion — s1837 queue, not duplicated here).

Landed: `Linkpoint/InventoryDateFilterPolicy.swift` (pure
InventoryDateFilter/InventoryDateDirection, Foundation-only) +
`LinkpointTests/InventoryDateFilterPolicyTests.swift` (6 XCTest)
+ pbxproj registration. iOS parameters: sheet-based filter UI and
44pt targets when wired; anchors are caller-supplied session
state. Defect not copied: Android sinceLogoff with no anchor
matched everything via anchor 0; here no anchor matches nothing.

Owed: filter-sheet UI + strings (8 keys x11 locales on Android),
persisted last-logoff stamp, inventory list wiring, Appetize /
on-device verdict. UNVERIFIED-ON-APPLE (no Xcode on this VM);
CI pending.
