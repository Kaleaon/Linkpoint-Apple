// Mirror cycle 416 (STAGED) — XCTest mirror of the b3e3f113
// Android contract assertions (DeclutterUiContractTest +
// DeveloperSettingsTest defaults/round-trip). Not executed: no
// Xcode on this VM — Apple proof pending. Source-string
// assertions from Android (world.contains(...)) become value
// assertions here; the shell-wiring strings are asserted via
// the pinned identifier constants.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class RenderStatsHudPolicyTests: XCTestCase {
    func testDefaultsOffAndKeyPinned() {
        // DeveloperSettingsTest: both default off.
        let state = RenderStatsHudState()
        XCTAssertFalse(state.showRenderStats)
        XCTAssertFalse(state.performanceMonitorEnabled)
        XCTAssertEqual(RenderStatsHudPolicy.defaultsKey, "show_render_stats")
        XCTAssertEqual(state.surface, .hidden)
        XCTAssertFalse(state.statsVisible)
    }

    func testSurfacePrecedenceElseIfGate() {
        // DeclutterUiContractTest: `else if (showRenderStats)`
        // gating `world_render_stats_overlay`.
        XCTAssertEqual(RenderStatsHudSurface.resolve(
            perfMonitorEnabled: true, showRenderStats: true
        ),
        .performanceMonitorOverlay)
        XCTAssertEqual(RenderStatsHudSurface.resolve(
            perfMonitorEnabled: true, showRenderStats: false
        ),
        .performanceMonitorOverlay)
        XCTAssertEqual(RenderStatsHudSurface.resolve(
            perfMonitorEnabled: false, showRenderStats: true
        ),
        .compactStrip)
        XCTAssertEqual(RenderStatsHudSurface.resolve(
            perfMonitorEnabled: false, showRenderStats: false
        ),
        .hidden)
        XCTAssertEqual(RenderStatsHudPolicy.overlayIdentifier,
                       "world_render_stats_overlay")
        XCTAssertEqual(RenderStatsHudPolicy.toggleChipIdentifier,
                       "world_stats_toggle_chip")
    }

    func testChipTapOnEnablesOnlyCompactStrip() {
        var state = RenderStatsHudState()
        let effects = state.tapStatsChip()
        XCTAssertTrue(state.showRenderStats)
        XCTAssertFalse(state.performanceMonitorEnabled)
        XCTAssertEqual(state.surface, .compactStrip)
        XCTAssertEqual(effects, [.persistShowRenderStats(true),
                                 .breadcrumb("Render stats HUD shown")])
        XCTAssertEqual(RenderStatsHudPolicy.chipLabel(statsVisible: true),
                       "Stats · ON")
        XCTAssertEqual(RenderStatsHudPolicy.chipLabel(statsVisible: false),
                       "Stats")
    }

    func testChipTapOffClearsPerfMonitorToo() {
        // Chip visible via perf monitor alone: tap clears both,
        // setShowRenderStats(false) ordered before perf-off.
        var state = RenderStatsHudState(showRenderStats: false,
                                        performanceMonitorEnabled: true)
        XCTAssertTrue(state.statsVisible)
        let effects = state.tapStatsChip()
        XCTAssertFalse(state.showRenderStats)
        XCTAssertFalse(state.performanceMonitorEnabled)
        XCTAssertEqual(state.surface, .hidden)
        XCTAssertEqual(effects, [.persistShowRenderStats(false),
                                 .breadcrumb("Render stats HUD hidden"),
                                 .persistPerformanceMonitor(false)])
    }

    func testDeveloperSettingsCopy() {
        XCTAssertEqual(
            RenderStatsHudPolicy.developerSettingsSubtitle(perfMonitorEnabled: false),
            "Uses World Tools Stats toggle (hidden by default)"
        )
        XCTAssertEqual(
            RenderStatsHudPolicy.developerSettingsSubtitle(perfMonitorEnabled: true),
            "Live renderer & memory HUD enabled on World view"
        )
        XCTAssertTrue(RenderStatsHudPolicy
            .developerSettingsSummary(perfMonitorEnabled: false)
            .contains("World Tools → Stats"))
        XCTAssertEqual(RenderStatsHudPolicy.worldToolsSubtitle,
                       "Photo, Stats, Gestures, Search, Camera & Tap Mode")
    }

    func testTogglePersistenceRoundTripAndReset() {
        let suiteName = "linkpoint.tests.render_stats.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = RenderStatsHudPreferences.load(from: defaults)
        XCTAssertEqual(initial, RenderStatsHudState(showRenderStats: false, performanceMonitorEnabled: false))

        var state = initial
        let showEffects = state.setShowRenderStats(true)
        RenderStatsHudPreferences.apply(showEffects, to: defaults)
        XCTAssertTrue(defaults.bool(forKey: RenderStatsHudPolicy.defaultsKey))
        XCTAssertFalse(defaults.bool(forKey: RenderStatsHudPolicy.performanceMonitorDefaultsKey))

        let perfEffects = state.setPerformanceMonitorEnabled(true)
        RenderStatsHudPreferences.apply(perfEffects, to: defaults)
        let reloaded = RenderStatsHudPreferences.load(from: defaults)
        XCTAssertTrue(reloaded.showRenderStats)
        XCTAssertTrue(reloaded.performanceMonitorEnabled)
        XCTAssertEqual(reloaded.surface, .performanceMonitorOverlay)

        RenderStatsHudPreferences.reset(in: defaults)
        let resetState = RenderStatsHudPreferences.load(from: defaults)
        XCTAssertFalse(resetState.showRenderStats)
        XCTAssertFalse(resetState.performanceMonitorEnabled)
        XCTAssertEqual(resetState.surface, .hidden)
    }

    func testCompactTelemetrySummaryLiveStaleAndEmpty() {
        XCTAssertEqual(
            RenderStatsHudPolicy.compactTelemetrySummary(snapshot: nil, nowMs: 10_000),
            "Sim — · TD — · Ping — · Loss —"
        )

        let snap = SharedStateSimStatsPolicy.SimTelemetrySnapshot(
            simFps: 22.0,
            timeDilation: 0.50,
            physicsFps: 21.5,
            pingRttMs: 310,
            packetLossRatio: 0.034,
            activeAgents: 40,
            activeScripts: 900,
            updatedAtMs: 10_000
        )
        XCTAssertEqual(
            RenderStatsHudPolicy.compactTelemetrySummary(snapshot: snap, nowMs: 12_000),
            "Sim 22.0 · TD 0.50 · Ping 310ms · Loss 3.4%"
        )
        XCTAssertEqual(
            RenderStatsHudPolicy.compactTelemetrySummary(snapshot: snap, nowMs: 20_000),
            "Sim 22.0 · TD 0.50 · Ping 310ms · Loss 3.4% · Stale"
        )
        XCTAssertTrue(
            RenderStatsHudPolicy.developerSettingsSummary(perfMonitorEnabled: true)
                .contains("SimStats")
        )
    }
}
