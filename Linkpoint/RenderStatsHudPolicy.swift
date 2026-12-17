// Linkpoint for iOS — compact render-stats HUD toggle policy
// (mirror cycle 416, STAGED).
//
// Swift translation of Android
// b3e3f113104f62e5b53bcc1937bfb9afa1f5defe (parent 087c87c7,
// "feat(viewer): add compact render stats HUD toggle to World
// Tools"): Prefs.kt +5 (blob 5a54a686…), ViewerHost.kt +8
// (a3dfd659…), WorldScreen.kt +32/−4 (c48a9a29…),
// DeveloperSettingsScreen.kt +2/−2 (1ad73c95…), contract tests
// DeclutterUiContractTest +2 (c27929ae…), DeveloperSettingsTest
// +6/−1 (c1259789…). Full patch pinned beside this file as
// Android-b3e3f113.patch.
//
// iOS parameters (translation, never a copy of Android/macOS
// shell): Swift/SwiftUI, touch, single-window phone/tablet, safe
// areas owned by the shell, Filament on Metal over the
// iosArm64/iosSimulatorArm64 XCFramework. This file is pure
// value-type policy — no SwiftUI/UIKit, no Filament/Metal calls.
// The shell binds `showRenderStats` to @AppStorage/UserDefaults
// under the same key, renders the compact strip inside the safe
// area, and feeds it the existing iOS stats source (strip field
// formatting pre-dates b3e3f113 and is not re-specified here).
// Android's 48dp chip min-height translates to the iOS 44pt
// minimum touch target; Android's Speed icon translates to the
// SF Symbol "gauge.with.dots.needle.33percent" (shell choice,
// TODO(first-Xcode-build): confirm symbol availability on the
// deployment target). Accessibility copy is pinned verbatim from
// Android for now — it names OpenGL ES while iOS renders via
// Metal; wording is a landing decision (gap G-416-2), not a
// silent edit here.

import Foundation

enum RenderStatsHudPolicy {
    /// Prefs key, verbatim from Android Prefs.showRenderStats.
    static let defaultsKey = "show_render_stats"
    /// Pre-existing companion pref (Android default also false).
    static let performanceMonitorDefaultsKey = "performance_monitor_enabled"
    /// Both HUDs default OFF — the compact strip is opt-in via
    /// World Tools → Stats, never shown by default.
    static let defaultShowRenderStats = false
    static let defaultPerformanceMonitorEnabled = false

    /// Accessibility/test identifiers, verbatim from Android
    /// testTags so contract tests assert the same strings.
    static let overlayIdentifier = "world_render_stats_overlay"
    static let toggleChipIdentifier = "world_stats_toggle_chip"

    /// World Tools panel subtitle after b3e3f113 (Stats inserted).
    static let worldToolsSubtitle =
        "Photo, Stats, Gestures, Search, Camera & Tap Mode"

    /// iOS translation of Android's 48dp chip min-height.
    static let chipMinTouchHeightPt: Double = 44

    static func chipLabel(statsVisible: Bool) -> String {
        statsVisible ? "Stats · ON" : "Stats"
    }

    static func chipAccessibilityLabel(statsVisible: Bool) -> String {
        statsVisible
            ? "Hide Filament and OpenGL ES render stats"
            : "Show Filament and OpenGL ES render stats"
    }

    /// DeveloperSettings perf-panel copy after b3e3f113, verbatim.
    static func developerSettingsSubtitle(perfMonitorEnabled: Bool) -> String {
        perfMonitorEnabled
            ? "Live renderer & memory HUD enabled on World view"
            : "Uses World Tools Stats toggle (hidden by default)"
    }

    static func developerSettingsSummary(perfMonitorEnabled: Bool) -> String {
        perfMonitorEnabled
            ? "Enabled — overlays real-time Metal FPS, frame time (ms), drawn/culled object counts, VRAM budget usage, GPU skinning, mipmap preloading, and live SimStats (Sim FPS, Time Dilation, Ping RTT, Packet Loss) on World view."
            : "Disabled — compact render and simulator stats remain hidden unless turned on via World Tools → Stats."
    }

    /// Compact single-line simulator & network telemetry summary appended next to
    /// local Metal metrics in the World stats HUD. Marks aged samples explicitly
    /// as `Stale` so stale readings are never presented as live.
    static func compactTelemetrySummary(
        snapshot: SharedStateSimStatsPolicy.SimTelemetrySnapshot?,
        nowMs: Int64
    ) -> String {
        guard let snapshot, snapshot.updatedAtMs > 0 else {
            return "Sim — · TD — · Ping — · Loss —"
        }
        let simFps = snapshot.simFps.map { String(format: "%.1f", $0) } ?? "—"
        let dilation = snapshot.timeDilation.map { String(format: "%.2f", $0) } ?? "—"
        let ping = snapshot.pingRttMs.map { "\($0)ms" } ?? "—"
        let loss = snapshot.packetLossRatio.map {
            String(format: "%.1f%%", min(100.0, max(0.0, $0 * 100.0)))
        } ?? "—"
        var summary = "Sim \(simFps) · TD \(dilation) · Ping \(ping) · Loss \(loss)"
        if !snapshot.isLive(nowMs: nowMs) {
            summary += " · Stale"
        }
        return summary
    }

    /// Breadcrumb the host records on every setShowRenderStats,
    /// mirroring Android ViewerHost (category "settings").
    static func breadcrumb(enabled: Bool) -> String {
        "Render stats HUD \(enabled ? "shown" : "hidden")"
    }
}

/// Which stats surface the world view shows. Precedence is the
/// core of b3e3f113: the full Performance Monitor overlay wins;
/// the compact strip is the `else if (showRenderStats)` branch;
/// with both off, nothing renders (previously the strip was
/// always-on in the else branch).
enum RenderStatsHudSurface: Equatable {
    case performanceMonitorOverlay
    case compactStrip
    case hidden

    static func resolve(perfMonitorEnabled: Bool,
                        showRenderStats: Bool) -> RenderStatsHudSurface {
        if perfMonitorEnabled { return .performanceMonitorOverlay }
        if showRenderStats { return .compactStrip }
        return .hidden
    }
}

/// Value-type mirror of the two host toggles + the Stats chip
/// transition. Persistence is injected so the shell owns
/// UserDefaults; `setShowRenderStats` writes through exactly
/// like Android (pref first, then published state, then
/// breadcrumb — order pinned, effects returned for the shell).
struct RenderStatsHudState: Equatable {
    var showRenderStats: Bool
    var performanceMonitorEnabled: Bool

    init(showRenderStats: Bool = RenderStatsHudPolicy.defaultShowRenderStats,
         performanceMonitorEnabled: Bool =
             RenderStatsHudPolicy.defaultPerformanceMonitorEnabled) {
        self.showRenderStats = showRenderStats
        self.performanceMonitorEnabled = performanceMonitorEnabled
    }

    /// Chip active state / label driver: either HUD counts.
    var statsVisible: Bool { showRenderStats || performanceMonitorEnabled }

    var surface: RenderStatsHudSurface {
        .resolve(perfMonitorEnabled: performanceMonitorEnabled,
                 showRenderStats: showRenderStats)
    }

    /// The World Tools tools-row "something active" indicator
    /// gains `showRenderStats || perfMonitorEnabled` in
    /// b3e3f113; this is that term.
    var contributesToToolsActiveIndicator: Bool { statsVisible }

    /// One Stats-chip tap. Turning OFF clears BOTH toggles (the
    /// compact strip and, if on, the Performance Monitor) so the
    /// chip never lies about a still-visible overlay; turning ON
    /// enables only the compact strip, never the full monitor.
    /// Returns the ordered effects for the shell to apply
    /// (persist + breadcrumb), mirroring Android's call order:
    /// setShowRenderStats first, then setPerformanceMonitorEnabled.
    mutating func tapStatsChip() -> [RenderStatsHudEffect] {
        if statsVisible {
            var effects = setShowRenderStats(false)
            if performanceMonitorEnabled {
                performanceMonitorEnabled = false
                effects.append(.persistPerformanceMonitor(false))
            }
            return effects
        }
        return setShowRenderStats(true)
    }

    mutating func setShowRenderStats(_ enabled: Bool) -> [RenderStatsHudEffect] {
        showRenderStats = enabled
        return [.persistShowRenderStats(enabled),
                .breadcrumb(RenderStatsHudPolicy.breadcrumb(enabled: enabled))]
    }

    mutating func setPerformanceMonitorEnabled(_ enabled: Bool) -> [RenderStatsHudEffect] {
        performanceMonitorEnabled = enabled
        return [.persistPerformanceMonitor(enabled)]
    }
}

enum RenderStatsHudEffect: Equatable {
    case persistShowRenderStats(Bool)
    case persistPerformanceMonitor(Bool)
    case breadcrumb(String)
}

/// UserDefaults persistence helper for `RenderStatsHudPolicy` toggles
/// (`show_render_stats` and `performance_monitor_enabled`).
enum RenderStatsHudPreferences {
    static func load(from defaults: UserDefaults = .standard) -> RenderStatsHudState {
        let showStats = defaults.object(forKey: RenderStatsHudPolicy.defaultsKey) as? Bool
            ?? RenderStatsHudPolicy.defaultShowRenderStats
        let perfMonitor = defaults.object(forKey: RenderStatsHudPolicy.performanceMonitorDefaultsKey) as? Bool
            ?? RenderStatsHudPolicy.defaultPerformanceMonitorEnabled
        return RenderStatsHudState(
            showRenderStats: showStats,
            performanceMonitorEnabled: perfMonitor
        )
    }

    static func saveShowRenderStats(_ enabled: Bool, to defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: RenderStatsHudPolicy.defaultsKey)
    }

    static func savePerformanceMonitorEnabled(_ enabled: Bool, to defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: RenderStatsHudPolicy.performanceMonitorDefaultsKey)
    }

    static func apply(_ effects: [RenderStatsHudEffect], to defaults: UserDefaults = .standard) {
        for effect in effects {
            switch effect {
            case .persistShowRenderStats(let enabled):
                saveShowRenderStats(enabled, to: defaults)
            case .persistPerformanceMonitor(let enabled):
                savePerformanceMonitorEnabled(enabled, to: defaults)
            case .breadcrumb:
                break
            }
        }
    }

    static func reset(in defaults: UserDefaults = .standard) {
        saveShowRenderStats(RenderStatsHudPolicy.defaultShowRenderStats, to: defaults)
        savePerformanceMonitorEnabled(RenderStatsHudPolicy.defaultPerformanceMonitorEnabled, to: defaults)
    }
}
