# Mirror cycle 484 (iOS) — slot-managed World HUD + tool hub

Android PR #278 (merge `7ba8e83b`, feature `4e861ba7`, head
`979a28e9`; 19 files +2243/-1947, PAT-read; Android head had
moved to `b28b84cb` via tooling PR #246 during the read):
unconditional safe-drawing insets; 4 HUD slots (top-start
Voice/Quick/Tools pills, top-end Zen, single-item top-center
priority banner, thumb-zone bottom bar); persisted
`ThumbstickPlacement` LEFT/RIGHT/AUTO_HIDE (`thumbstick_placement`)
mirroring movement pad vs Cam/Fly across bottom corners;
consolidated Cam bottom sheet (modes, angle presets, bookmarks,
zoom/pitch, hover height -0.5..0.5 m) replacing floating panels;
categorized World Tools bottom sheet (In-World Daily 3-column
grid, conditional Safety & Integrations, Open-in-More deep links
with return-to-World); minimap auto-hide under sheets; duplicate
stand/camera-mode chips and QuickPrefs sections removed; default
chrome estimate <=15% on 390x844, controls >=48 dp.

Credited: cycle 474 HudSlotCoordinatorPolicy (PR #238 slots/
overlays/dismissal), cycle 347 WorldToolsMenu (flat drawer,
superseded in shape), QuickPrefsViews, movement pad/cluster,
minimap. Host SwiftUI sheet mounting is catch-up (base U-67).

iOS bounded chunk: `WorldHudSlotArchitecturePolicy.swift`
(placement persistence keys + fromKey, bottom-slot mirroring in
leading/trailing corners, AUTO_HIDE reveal state, banner queue
with zen/DND gates encoded once, sheet/minimap/safe-area rules,
categorized tools model with typed More destinations, Cam sheet
+ hover snap/step, QuickPrefs retained/removed lists) + 8 XCTest
behaviour tests + pbxproj C484 ids. iOS translation: `.sheet`
detents + swipe-down/close (no system Back), safe areas in Zen
too, scenePhase/keyboard/zen reset of reveal state.

Defects not copied: chrome formula asserted as guarantee while
omitting mute/XR/stats/banner/padding areas (kept as named
estimate + measured-extras parameter); AUTO_HIDE with no idle
timer and reveal flag surviving placement/zen/keyboard changes;
banner gates scattered at call site; stringly-typed More
destinations with silent fall-through; pick/shared-media counted
as "bottom sheet" (renamed, rule preserved); source-string tests.

UNVERIFIED-ON-APPLE: no Xcode/swift on VM; Appetize verdict owed.
Owed: SwiftUI host mounting (sheets, pad mirroring, banner slot),
UserDefaults wiring, first-Xcode/Appetize run.
