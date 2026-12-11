# RENDER-STATS-HUD-IOS — mirror cycle 416 (STAGED)

Source: Android `b3e3f113104f62e5b53bcc1937bfb9afa1f5defe`
(parent `087c87c7`), patch pinned as `Android-b3e3f113.patch`.

## Contract mirrored

- **Pref**: `show_render_stats`, default **false** (compact strip
  opt-in; previously always-on). Companion
  `performance_monitor_enabled` also default false.
- **Host**: `showRenderStats` state seeded from pref;
  `setShowRenderStats` persists, publishes, breadcrumbs
  `settings` / "Render stats HUD shown|hidden" — in that order.
- **Surface precedence**: perf-monitor overlay if enabled, else
  compact strip `else if (showRenderStats)`
  (id `world_render_stats_overlay`), else hidden.
- **World Tools**: subtitle gains Stats ("Photo, Stats,
  Gestures, Search, Camera & Tap Mode"); Stats chip
  (id `world_stats_toggle_chip`, label `Stats` / `Stats · ON`,
  active when either HUD is on). Tap ON enables only the
  compact strip; tap OFF clears **both** toggles (perf monitor
  included), `setShowRenderStats(false)` ordered first.
- **Tools-row active indicator** gains
  `showRenderStats || perfMonitorEnabled`.
- **DeveloperSettings copy**: perf panel subtitle/summary
  reworded to point at World Tools → Stats (verbatim in policy).

## iOS translation (not macOS, not a copy)

Swift/SwiftUI, touch, single-window, safe-area-owned strip,
Filament/Metal, iosArm64/simulator XCFramework. Android 48dp
chip height → 44pt iOS minimum touch target; Speed icon → SF
Symbol (shell confirms at first Xcode build). Policy is pure
value types; shell owns UserDefaults/@AppStorage, SwiftUI
strip + chip, and the existing iOS stats source.

## Gaps

- **G-416-1** Shell wiring at landing: SwiftUI compact strip
  (field formatting pre-dates b3e3f113 — reuse existing iOS
  stats source, do not invent fields), chip in World Tools,
  persistence + breadcrumb sink, pbxproj entries.
- **G-416-2** Accessibility copy pinned verbatim names
  "OpenGL ES"; iOS renders via Metal — confirm wording (and
  SF Symbol) at landing, don't silently drift.
- **G-416-3** No Xcode on this VM: XCTest not executed,
  Apple proof pending.
