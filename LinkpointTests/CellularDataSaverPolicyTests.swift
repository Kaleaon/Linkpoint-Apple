// Pure-Swift unit tests for Adaptive Cellular & iOS Low Data Mode Saver,
// per-session metered traffic budget tracking, non-destructive Wi-Fi preference
// restoration, session-scoped "Play anyway" override, and Apple Low Power /
// Thermal frame-pacing governor.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CellularDataSaverPolicyTests: XCTestCase {
    // MARK: - Mode × Preset Matrix & Trigger Detection

    func testOffModeNeverActivatesAcrossAllNetworkPaths() {
        let paths: [NetworkDataPathState] = [
            .unmeteredWiFi,
            .cellular,
            .lowDataMode,
            .cellularAndLowDataMode,
        ]
        for preset in CellularDataSaverPreset.allCases {
            let prefs = CellularDataSaverPreferences(mode: .off, preset: preset, budgetWarningMb: 250)
            for path in paths {
                let caps = CellularDataSaverPolicy.resolve(
                    preferences: prefs,
                    pathState: path,
                    savedMaxTextureDimension: 1024,
                    savedPredictivePreloadingEnabled: true,
                    savedParcelAudioEnabled: true
                )
                XCTAssertFalse(caps.isActive)
                XCTAssertEqual(caps.triggerReason, .inactive)
                XCTAssertEqual(caps.effectiveMaxTextureDimension, 1024)
                XCTAssertFalse(caps.suspendPredictivePreloading)
                XCTAssertTrue(caps.effectivePredictivePreloadingEnabled)
                XCTAssertFalse(caps.pauseMeteredParcelAudio)
                XCTAssertTrue(caps.effectiveParcelAudioAllowed)
            }
        }
    }

    func testAutoModeDistinguishesExpensiveConstrainedBothAndWiFi() {
        let balancedPrefs = CellularDataSaverPreferences(mode: .autoOnMeteredOrLowData, preset: .balanced)
        let strictPrefs = CellularDataSaverPreferences(mode: .autoOnMeteredOrLowData, preset: .strict)

        // Unmetered Wi-Fi -> Standby
        let wifiCaps = CellularDataSaverPolicy.resolve(
            preferences: balancedPrefs,
            pathState: .unmeteredWiFi,
            savedMaxTextureDimension: 1024,
            savedPredictivePreloadingEnabled: true,
            savedParcelAudioEnabled: true
        )
        XCTAssertFalse(wifiCaps.isActive)
        XCTAssertEqual(wifiCaps.triggerReason, .inactive)
        XCTAssertEqual(wifiCaps.effectiveMaxTextureDimension, 1024)
        XCTAssertTrue(wifiCaps.effectivePredictivePreloadingEnabled)
        XCTAssertTrue(wifiCaps.effectiveParcelAudioAllowed)

        // Cellular / hotspot (isExpensive only) -> Active · Cellular (512 px balanced)
        let cellularCaps = CellularDataSaverPolicy.resolve(
            preferences: balancedPrefs,
            pathState: .cellular,
            savedMaxTextureDimension: 1024,
            savedPredictivePreloadingEnabled: true,
            savedParcelAudioEnabled: true
        )
        XCTAssertTrue(cellularCaps.isActive)
        XCTAssertEqual(cellularCaps.triggerReason, .cellular)
        XCTAssertEqual(cellularCaps.triggerReason.badgeLabel, "Active · Cellular")
        XCTAssertEqual(cellularCaps.effectiveMaxTextureDimension, 512)
        XCTAssertTrue(cellularCaps.suspendPredictivePreloading)
        XCTAssertFalse(cellularCaps.effectivePredictivePreloadingEnabled)
        XCTAssertTrue(cellularCaps.pauseMeteredParcelAudio)
        XCTAssertFalse(cellularCaps.effectiveParcelAudioAllowed)

        // iOS Low Data Mode on Wi-Fi (isConstrained only) -> Active · Low Data Mode (256 px strict)
        let lowDataCaps = CellularDataSaverPolicy.resolve(
            preferences: strictPrefs,
            pathState: .lowDataMode,
            savedMaxTextureDimension: 1024,
            savedPredictivePreloadingEnabled: true,
            savedParcelAudioEnabled: true
        )
        XCTAssertTrue(lowDataCaps.isActive)
        XCTAssertEqual(lowDataCaps.triggerReason, .lowDataMode)
        XCTAssertEqual(lowDataCaps.triggerReason.badgeLabel, "Active · Low Data Mode")
        XCTAssertEqual(lowDataCaps.effectiveMaxTextureDimension, 256)
        XCTAssertTrue(lowDataCaps.suspendPredictivePreloading)
        XCTAssertTrue(lowDataCaps.pauseMeteredParcelAudio)

        // Both Cellular + Low Data Mode -> Active · Cellular & Low Data Mode
        let bothCaps = CellularDataSaverPolicy.resolve(
            preferences: strictPrefs,
            pathState: .cellularAndLowDataMode,
            savedMaxTextureDimension: 1024,
            savedPredictivePreloadingEnabled: true,
            savedParcelAudioEnabled: true
        )
        XCTAssertTrue(bothCaps.isActive)
        XCTAssertEqual(bothCaps.triggerReason, .cellularAndLowDataMode)
        XCTAssertEqual(bothCaps.triggerReason.badgeLabel, "Active · Cellular & Low Data Mode")
        XCTAssertEqual(bothCaps.effectiveMaxTextureDimension, 256)
    }

    func testAlwaysOnModeActivatesOnUnmeteredWiFiAndRespectsLowerSavedTextureCap() {
        let balancedAlways = CellularDataSaverPreferences(mode: .alwaysOn, preset: .balanced)
        let strictAlways = CellularDataSaverPreferences(mode: .alwaysOn, preset: .strict)

        let wifiBalanced = CellularDataSaverPolicy.resolve(
            preferences: balancedAlways,
            pathState: .unmeteredWiFi,
            savedMaxTextureDimension: 1024,
            savedPredictivePreloadingEnabled: true,
            savedParcelAudioEnabled: true
        )
        XCTAssertTrue(wifiBalanced.isActive)
        XCTAssertEqual(wifiBalanced.triggerReason, .alwaysOn)
        XCTAssertEqual(wifiBalanced.effectiveMaxTextureDimension, 512)
        XCTAssertTrue(wifiBalanced.suspendPredictivePreloading)
        XCTAssertTrue(wifiBalanced.pauseMeteredParcelAudio)

        // Never raises a lower saved texture cap
        let lowerSaved = CellularDataSaverPolicy.resolve(
            preferences: balancedAlways,
            pathState: .unmeteredWiFi,
            savedMaxTextureDimension: 256,
            savedPredictivePreloadingEnabled: false,
            savedParcelAudioEnabled: false
        )
        XCTAssertEqual(lowerSaved.effectiveMaxTextureDimension, 256)
        XCTAssertFalse(lowerSaved.effectivePredictivePreloadingEnabled)
        XCTAssertFalse(lowerSaved.effectiveParcelAudioAllowed)

        // Strict caps to 256 px
        let wifiStrict = CellularDataSaverPolicy.resolve(
            preferences: strictAlways,
            pathState: .unmeteredWiFi,
            savedMaxTextureDimension: 1024,
            savedPredictivePreloadingEnabled: true,
            savedParcelAudioEnabled: true
        )
        XCTAssertEqual(wifiStrict.effectiveMaxTextureDimension, 256)
    }

    // MARK: - Non-Destructive Wi-Fi Restoration & Preloader Integration

    @MainActor
    func testNonDestructiveRestorationOnReturnToUnmeteredWiFi() {
        let suiteName = "CellularDataSaverPolicyTests.restore.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let monitor = NetworkDataSaverMonitor(defaults: defaults, initialPathState: .unmeteredWiFi)
        let store = RenderingSettingsStore()

        var savedPrefs = store.graphicsRenderPreferences
        savedPrefs.predictiveTexturePreloading = true
        store.updateGraphicsRenderPreferences(savedPrefs)

        // Step 1: Enter cellular / Low Data Mode
        monitor.applyPathState(.lowDataMode)
        let constrainedCaps = monitor.runtimeCaps(
            savedMaxTextureDimension: 1024,
            savedPredictivePreloadingEnabled: store.graphicsRenderPreferences.predictiveTexturePreloading,
            savedParcelAudioEnabled: true
        )
        store.applyDataSaverCaps(constrainedCaps)

        XCTAssertTrue(store.dataSaverCaps.isActive)
        XCTAssertEqual(store.effectiveMaxTextureDimension, 512)
        XCTAssertFalse(store.effectivePredictivePreloadingEnabled)
        XCTAssertFalse(store.predictivePreloader.effectiveEnabled)
        // Saved Wi-Fi preference must NOT be mutated
        XCTAssertTrue(store.graphicsRenderPreferences.predictiveTexturePreloading)
        XCTAssertTrue(store.predictivePreloader.enabled)

        // Step 2: Return to unmetered Wi-Fi -> immediately restores saved Wi-Fi values
        monitor.applyPathState(.unmeteredWiFi)
        let restoredCaps = monitor.runtimeCaps(
            savedMaxTextureDimension: 1024,
            savedPredictivePreloadingEnabled: store.graphicsRenderPreferences.predictiveTexturePreloading,
            savedParcelAudioEnabled: true
        )
        store.applyDataSaverCaps(restoredCaps)

        XCTAssertFalse(store.dataSaverCaps.isActive)
        XCTAssertEqual(store.effectiveMaxTextureDimension, 1024)
        XCTAssertTrue(store.effectivePredictivePreloadingEnabled)
        XCTAssertTrue(store.predictivePreloader.effectiveEnabled)
        XCTAssertTrue(store.graphicsRenderPreferences.predictiveTexturePreloading)
    }

    // MARK: - Session-Scoped "Play Anyway" Override

    @MainActor
    func testPlayAnywayOverrideAllowsMeteredParcelAudioAndResetsOnDisconnect() {
        let suiteName = "CellularDataSaverPolicyTests.playAnyway.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let monitor = NetworkDataSaverMonitor(defaults: defaults, initialPathState: .cellular)

        let pausedCaps = monitor.runtimeCaps(
            savedPredictivePreloadingEnabled: true,
            savedParcelAudioEnabled: true
        )
        XCTAssertTrue(pausedCaps.pauseMeteredParcelAudio)
        XCTAssertFalse(pausedCaps.effectiveParcelAudioAllowed)
        XCTAssertFalse(pausedCaps.parcelAudioPlayAnywayActive)

        // User taps "Play anyway" for this session
        monitor.setParcelAudioPlayAnywayOverride(true)
        let overriddenCaps = monitor.runtimeCaps(
            savedPredictivePreloadingEnabled: true,
            savedParcelAudioEnabled: true
        )
        XCTAssertTrue(overriddenCaps.isActive)
        XCTAssertFalse(overriddenCaps.pauseMeteredParcelAudio)
        XCTAssertTrue(overriddenCaps.effectiveParcelAudioAllowed)
        XCTAssertTrue(overriddenCaps.parcelAudioPlayAnywayActive)

        // Disconnect resets the session-scoped override
        monitor.resetSessionOverridesForDisconnect()
        XCTAssertFalse(monitor.parcelAudioPlayAnywayOverride)
        let afterDisconnectCaps = monitor.runtimeCaps(
            savedPredictivePreloadingEnabled: true,
            savedParcelAudioEnabled: true
        )
        XCTAssertTrue(afterDisconnectCaps.pauseMeteredParcelAudio)
        XCTAssertFalse(afterDisconnectCaps.effectiveParcelAudioAllowed)
    }

    // MARK: - Per-Session Metered MB Budget Tracker

    func testTrafficBudgetTrackerThresholdsAndReset() {
        XCTAssertEqual(CellularDataBudgetThreshold.presetOptionsMb, [nil, 100, 250, 500, 1000])

        var tracker = CellularTrafficBudgetTracker(budgetThresholdMb: 100)
        XCTAssertEqual(tracker.sessionMeteredBytes, 0)
        XCTAssertFalse(tracker.isBudgetWarningActive)
        XCTAssertNil(tracker.warningMessage)

        // Unmetered and non-positive bytes are ignored
        tracker.recordBytes(50 * 1_048_576, isMeteredOrConstrained: false)
        tracker.recordBytes(0, isMeteredOrConstrained: true)
        tracker.recordBytes(-1024, isMeteredOrConstrained: true)
        XCTAssertEqual(tracker.sessionMeteredBytes, 0)

        // 50 MB metered -> 50% progress, no warning yet
        tracker.recordBytes(50 * 1_048_576, isMeteredOrConstrained: true)
        XCTAssertEqual(tracker.sessionMegabytes, 50.0, accuracy: 0.001)
        XCTAssertEqual(tracker.budgetProgress ?? -1, 0.5, accuracy: 0.001)
        XCTAssertFalse(tracker.isBudgetWarningActive)

        // Another 50 MB metered -> 100 MB threshold reached (non-blocking warning)
        tracker.recordBytes(50 * 1_048_576, isMeteredOrConstrained: true)
        XCTAssertTrue(tracker.isBudgetWarningActive)
        XCTAssertEqual(tracker.budgetProgress ?? -1, 1.0, accuracy: 0.001)
        XCTAssertNotNil(tracker.warningMessage)

        // Raising threshold to 250 MB clears warning; nil disables warnings
        tracker.budgetThresholdMb = 250
        XCTAssertFalse(tracker.isBudgetWarningActive)
        tracker.budgetThresholdMb = nil
        XCTAssertNil(tracker.budgetProgress)
        XCTAssertFalse(tracker.isBudgetWarningActive)

        // Manual reset clears counter
        tracker.budgetThresholdMb = 100
        tracker.reset()
        XCTAssertEqual(tracker.sessionMeteredBytes, 0)
        XCTAssertFalse(tracker.isBudgetWarningActive)
    }

    // MARK: - Preferences Persistence

    func testPreferencesRoundTripInUserDefaults() {
        let suiteName = "CellularDataSaverPolicyTests.prefs.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let saved = CellularDataSaverPreferences(
            mode: .alwaysOn,
            preset: .strict,
            budgetWarningMb: 500
        )
        saved.save(defaults: defaults)

        let loaded = CellularDataSaverPreferences.load(defaults: defaults)
        XCTAssertEqual(loaded, saved)

        // Clearing budget removes key cleanly
        let cleared = CellularDataSaverPreferences(
            mode: .off,
            preset: .balanced,
            budgetWarningMb: nil
        )
        cleared.save(defaults: defaults)
        XCTAssertEqual(CellularDataSaverPreferences.load(defaults: defaults), cleared)
    }

    // MARK: - Apple Low Power / Thermal Frame-Pacing Governor

    func testThermalPowerGovernorEcoCapAndProMotionGuidance() {
        // Unconstrained nominal on ProMotion 120 Hz -> native 120 FPS
        let proMotion = AppleThermalPowerGovernor.resolve(
            thermalState: .nominal,
            isLowPowerModeEnabled: false,
            nativeRefreshHz: 120
        )
        XCTAssertEqual(proMotion.mode, .nativeUnconstrained)
        XCTAssertEqual(proMotion.targetFps, 120)
        XCTAssertFalse(proMotion.isEcoCapActive)
        XCTAssertTrue(proMotion.badgeText.contains("ProMotion 120 Hz"))

        // Unconstrained nominal on 60 Hz -> native 60 FPS
        let standard60 = AppleThermalPowerGovernor.resolve(
            thermalState: .nominal,
            isLowPowerModeEnabled: false,
            nativeRefreshHz: 60
        )
        XCTAssertEqual(standard60.mode, .nativeUnconstrained)
        XCTAssertEqual(standard60.targetFps, 60)
        XCTAssertFalse(standard60.isEcoCapActive)

        // Fair thermal (Low Power off) -> warm balanced, keeps native refresh
        let fair = AppleThermalPowerGovernor.resolve(
            thermalState: .fair,
            isLowPowerModeEnabled: false,
            nativeRefreshHz: 120
        )
        XCTAssertEqual(fair.mode, .thermalFairBalanced)
        XCTAssertEqual(fair.targetFps, 120)
        XCTAssertFalse(fair.isEcoCapActive)

        // Low Power Mode enabled -> 30 FPS eco cap even when thermally nominal
        let lowPower = AppleThermalPowerGovernor.resolve(
            thermalState: .nominal,
            isLowPowerModeEnabled: true,
            nativeRefreshHz: 120
        )
        XCTAssertEqual(lowPower.mode, .ecoCap30Fps)
        XCTAssertEqual(lowPower.targetFps, 30)
        XCTAssertTrue(lowPower.isEcoCapActive)
        XCTAssertTrue(lowPower.badgeText.contains("Low Power Mode"))

        // Serious & Critical thermal states -> 30 FPS eco cap even with Low Power off
        for hotState: ProcessInfo.ThermalState in [.serious, .critical] {
            let hot = AppleThermalPowerGovernor.resolve(
                thermalState: hotState,
                isLowPowerModeEnabled: false,
                nativeRefreshHz: 120
            )
            XCTAssertEqual(hot.mode, .ecoCap30Fps)
            XCTAssertEqual(hot.targetFps, 30)
            XCTAssertTrue(hot.isEcoCapActive)
        }
    }

    // MARK: - ParcelAudioStreamStateMachine & TextureFetchSource Data Saver Integration

    func testParcelAudioStreamStateMachineNonDestructiveDataSaverGate() {
        var machine = ParcelAudioStreamStateMachine()
        let streamA = "https://stream.example.com/parcel-a"
        let streamB = "https://stream.example.com/parcel-b"

        XCTAssertEqual(machine.setPlaybackEnabled(true), .none)
        XCTAssertEqual(
            machine.updateParcelMusicUrl(streamA),
            .loadAndPlay(URL(string: streamA)!)
        )
        machine.noteBackendStatus(.playing)
        XCTAssertEqual(machine.playbackState, .playing(url: streamA))

        // Pausing for Data Saver tears down active stream without mutating playbackEnabled.
        XCTAssertEqual(machine.setPausedByDataSaver(true), .stopAndRelease)
        XCTAssertTrue(machine.playbackEnabled)
        XCTAssertTrue(machine.isPausedByDataSaver)
        XCTAssertEqual(machine.playbackState, .stopped)

        // Crossing into a new parcel while paused by Data Saver defers loading.
        XCTAssertEqual(machine.updateParcelMusicUrl(streamB), .none)
        XCTAssertEqual(machine.playbackState, .stopped)

        // Lifting Data Saver (or tapping "Play anyway") automatically resumes the latest parcel stream.
        XCTAssertEqual(
            machine.setPausedByDataSaver(false),
            .loadAndPlay(URL(string: streamB)!)
        )
        XCTAssertFalse(machine.isPausedByDataSaver)
        XCTAssertTrue(machine.playbackEnabled)
    }

    @MainActor
    func testTextureFetchSourceDynamicMaxDimensionAndTrafficRecording() async {
        let suiteName = "CellularDataSaverPolicyTests.texture.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let monitor = NetworkDataSaverMonitor(defaults: defaults, initialPathState: .cellular)
        monitor.setMode(.autoOnMeteredOrLowData)
        monitor.setPreset(.balanced)

        let recorded = expectation(description: "bytes recorded")
        let source = ViewerAssetTextureFetchSource(
            capabilityUrlProvider: { "https://sim.example.com/cap/viewer-asset" },
            isAssetFetchAllowed: { true },
            onBytesTransferred: { bytes in
                Task { @MainActor in
                    monitor.recordTraffic(bytes: bytes)
                    recorded.fulfill()
                }
            },
            dataLoader: { _ in
                (Data(repeating: 0xAB, count: 524_288), 200)
            }
        )

        XCTAssertEqual(source.maxDimension, 1024)
        source.setMaxDimension(512)
        XCTAssertEqual(source.maxDimension, 512)
        source.setMaxDimension(256)
        XCTAssertEqual(source.maxDimension, 256)
        source.setMaxDimension(1024)
        XCTAssertEqual(source.maxDimension, 1024)

        _ = await source.fetchDecodedImage(id: UUID())
        await fulfillment(of: [recorded], timeout: 2.0)
        XCTAssertEqual(monitor.sessionMeteredBytes, 524_288)
    }
}

// Session 1742: thermal/Low Power guidance transitions must notify
// onStateChanged (SessionBridge -> syncDataSaverPolicyToRuntime ->
// applyDataSaverCaps -> syncPredictivePreloaderGate) so the reactive
// predictive-preloading gate re-syncs mid-session; unchanged guidance
// must not fire spurious syncs.
final class ThermalGuidanceNotificationTests: XCTestCase {
    @MainActor
    func testThermalGuidanceChangeNotifiesOnce() {
        let suiteName = "ThermalGuidanceNotificationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let monitor = NetworkDataSaverMonitor(
            defaults: defaults, initialPathState: .unmeteredWiFi
        )
        var notifications = 0
        monitor.onStateChanged = { notifications += 1 }

        let nominal = AppleThermalPowerGovernor.resolve(
            thermalState: .nominal, isLowPowerModeEnabled: false,
            nativeRefreshHz: 60
        )
        let serious = AppleThermalPowerGovernor.resolve(
            thermalState: .serious, isLowPowerModeEnabled: false,
            nativeRefreshHz: 60
        )
        let lowPower = AppleThermalPowerGovernor.resolve(
            thermalState: .nominal, isLowPowerModeEnabled: true,
            nativeRefreshHz: 60
        )

        monitor.applyThermalPowerGuidance(nominal)
        let baseline = notifications
        monitor.applyThermalPowerGuidance(nominal)
        XCTAssertEqual(notifications, baseline)
        monitor.applyThermalPowerGuidance(serious)
        XCTAssertEqual(notifications, baseline + 1)
        XCTAssertEqual(monitor.thermalPowerGuidance, serious)
        monitor.applyThermalPowerGuidance(serious)
        XCTAssertEqual(notifications, baseline + 1)
        monitor.applyThermalPowerGuidance(lowPower)
        XCTAssertEqual(notifications, baseline + 2)
        XCTAssertTrue(monitor.thermalPowerGuidance.isLowPowerModeEnabled)
    }
}
