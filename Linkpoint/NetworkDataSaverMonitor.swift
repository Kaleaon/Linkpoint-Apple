// Linkpoint for Apple — Native NWPathMonitor & Thermal/Power observer for
// Adaptive Cellular & iOS Low Data Mode Saver.
//
// Observes BOTH `NWPath.isExpensive` (cellular / personal hotspot) AND
// `NWPath.isConstrained` (iOS Low Data Mode), plus Apple `ProcessInfo`
// thermal state and Low Power Mode notifications. Guards `Network` behind
// `#if canImport(Network)` so `LinkpointCore` and `LinkpointTests` compile
// and run cleanly on macOS, iOS, visionOS, and Linux.

import Foundation
import Observation
#if canImport(Network)
    import Network
#endif

@MainActor
@Observable
final class NetworkDataSaverMonitor {
    /// Persisted Data Saver preferences (mode, preset, optional MB warning).
    private(set) var preferences: CellularDataSaverPreferences
    /// Live network path cost/constraint flags from `NWPathMonitor`.
    private(set) var pathState: NetworkDataPathState = .unmeteredWiFi
    /// Per-session metered traffic counter & non-blocking warning state.
    private(set) var trafficTracker: CellularTrafficBudgetTracker
    /// Session-scoped "Play anyway" override for metered parcel audio.
    /// Always reset on disconnect/logout.
    private(set) var parcelAudioPlayAnywayOverride: Bool = false
    /// Live Apple `ProcessInfo.ThermalState` + Low Power Mode pacing guidance.
    private(set) var thermalPowerGuidance: ThermalPowerPacingGuidance

    /// Callback invoked on MainActor whenever network path, mode, preset,
    /// session override, or thermal/Low Power guidance changes so
    /// `RenderingSettingsStore` and `ParcelAudioPlayerController` stay
    /// synchronized immediately. `SessionBridge` routes it to
    /// `syncDataSaverPolicyToRuntime()`, which re-applies Data Saver caps
    /// and re-syncs the reactive predictive-preloading gate (s1741).
    @ObservationIgnored var onStateChanged: (() -> Void)?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var isMonitoring = false
    @ObservationIgnored private var thermalObserver: NSObjectProtocol?
    @ObservationIgnored private var lowPowerObserver: NSObjectProtocol?
    #if canImport(Network)
        @ObservationIgnored private var pathMonitor: NWPathMonitor?
    #endif

    init(
        defaults: UserDefaults = .standard,
        initialPathState: NetworkDataPathState = .unmeteredWiFi
    ) {
        self.defaults = defaults
        let loaded = CellularDataSaverPreferences.load(defaults: defaults)
        self.preferences = loaded
        self.pathState = initialPathState
        self.trafficTracker = CellularTrafficBudgetTracker(
            sessionMeteredBytes: 0,
            budgetThresholdMb: loaded.budgetWarningMb
        )
        self.thermalPowerGuidance = AppleThermalPowerGovernor.current()
    }

    deinit {
        #if canImport(Network)
            pathMonitor?.cancel()
        #endif
        if let thermalObserver {
            NotificationCenter.default.removeObserver(thermalObserver)
        }
        if let lowPowerObserver {
            NotificationCenter.default.removeObserver(lowPowerObserver)
        }
    }

    // MARK: - Derived Status

    var triggerReason: CellularDataSaverTriggerReason {
        CellularDataSaverPolicy.resolveTriggerReason(
            mode: preferences.mode,
            pathState: pathState
        )
    }

    var isDataSaverActive: Bool {
        triggerReason.isActive
    }

    var sessionMeteredBytes: Int64 {
        trafficTracker.sessionMeteredBytes
    }

    var sessionMeteredMegabytes: Double {
        trafficTracker.sessionMegabytes
    }

    var formattedSessionMegabytes: String {
        trafficTracker.formattedSessionMegabytes
    }

    var isBudgetWarningActive: Bool {
        trafficTracker.isBudgetWarningActive
    }

    var budgetWarningMessage: String? {
        trafficTracker.warningMessage
    }

    /// Computes non-destructive runtime caps from the caller's saved Wi-Fi
    /// preferences without ever mutating them.
    func runtimeCaps(
        savedMaxTextureDimension: Int = CellularDataSaverPolicy.defaultSavedMaxTextureDimension,
        savedPredictivePreloadingEnabled: Bool,
        savedParcelAudioEnabled: Bool
    ) -> CellularDataSaverRuntimeCaps {
        CellularDataSaverPolicy.resolve(
            preferences: preferences,
            pathState: pathState,
            savedMaxTextureDimension: savedMaxTextureDimension,
            savedPredictivePreloadingEnabled: savedPredictivePreloadingEnabled,
            savedParcelAudioEnabled: savedParcelAudioEnabled,
            parcelAudioPlayAnywayOverride: parcelAudioPlayAnywayOverride
        )
    }

    // MARK: - Live System Monitoring

    func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true
        refreshThermalPowerGuidance()

        #if canImport(Network)
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { [weak self] path in
                let nextState = NetworkDataPathState(
                    isExpensive: path.isExpensive,
                    isConstrained: path.isConstrained,
                    isSatisfied: path.status == .satisfied
                )
                Task { @MainActor [weak self] in
                    self?.applyPathState(nextState)
                }
            }
            monitor.start(queue: DispatchQueue(label: "app.linkpoint.data-saver-path-monitor", qos: .utility))
            pathMonitor = monitor
        #endif

        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshThermalPowerGuidance()
            }
        }

        lowPowerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshThermalPowerGuidance()
            }
        }
    }

    func stopMonitoring() {
        isMonitoring = false
        #if canImport(Network)
            pathMonitor?.cancel()
            pathMonitor = nil
        #endif
        if let thermalObserver {
            NotificationCenter.default.removeObserver(thermalObserver)
            self.thermalObserver = nil
        }
        if let lowPowerObserver {
            NotificationCenter.default.removeObserver(lowPowerObserver)
            self.lowPowerObserver = nil
        }
    }

    // MARK: - Mutations & Session Lifecycle

    func applyPathState(_ next: NetworkDataPathState) {
        guard pathState != next else { return }
        pathState = next
        onStateChanged?()
    }

    func setMode(_ mode: CellularDataSaverMode) {
        guard preferences.mode != mode else { return }
        preferences.mode = mode
        preferences.save(defaults: defaults)
        onStateChanged?()
    }

    func setPreset(_ preset: CellularDataSaverPreset) {
        guard preferences.preset != preset else { return }
        preferences.preset = preset
        preferences.save(defaults: defaults)
        onStateChanged?()
    }

    func setBudgetWarningMb(_ thresholdMb: Int?) {
        let sanitized = CellularDataBudgetThreshold.sanitize(thresholdMb)
        guard preferences.budgetWarningMb != sanitized else { return }
        preferences.budgetWarningMb = sanitized
        preferences.save(defaults: defaults)
        trafficTracker.budgetThresholdMb = sanitized
    }

    /// Records network bytes transferred during the active session. Only counts
    /// bytes while the current path is metered/constrained or Data Saver is active.
    func recordTraffic(bytes: Int64) {
        trafficTracker.recordBytes(
            bytes,
            isMeteredOrConstrained: pathState.isMeteredOrLowData || isDataSaverActive
        )
    }

    func resetSessionTrafficCounter() {
        trafficTracker.reset()
    }

    /// Enables or clears the session-scoped "Play anyway" override for metered
    /// parcel audio. Automatically cleared on disconnect/logout.
    func setParcelAudioPlayAnywayOverride(_ allow: Bool) {
        guard parcelAudioPlayAnywayOverride != allow else { return }
        parcelAudioPlayAnywayOverride = allow
        onStateChanged?()
    }

    /// Resets session-scoped state ("Play anyway" override) when disconnecting
    /// or logging out. User preferences remain persisted.
    func resetSessionOverridesForDisconnect() {
        let hadOverride = parcelAudioPlayAnywayOverride
        parcelAudioPlayAnywayOverride = false
        if hadOverride {
            onStateChanged?()
        }
    }

    func refreshThermalPowerGuidance(nativeRefreshHz: Float? = nil) {
        applyThermalPowerGuidance(
            AppleThermalPowerGovernor.current(nativeRefreshHz: nativeRefreshHz)
        )
    }

    /// Applies freshly resolved thermal/Low Power guidance, notifying
    /// `onStateChanged` only on an actual change. Before s1742 the
    /// thermal and Low Power observers refreshed guidance silently, so
    /// a mid-session thermal-protection or Low Power Mode transition
    /// never re-synced the reactive predictive-preloading gate until
    /// some unrelated Data Saver or preference change. Change-only
    /// notification keeps `startMonitoring()` and settings-appear
    /// refreshes from firing spurious runtime syncs.
    func applyThermalPowerGuidance(_ guidance: ThermalPowerPacingGuidance) {
        guard thermalPowerGuidance != guidance else { return }
        thermalPowerGuidance = guidance
        onStateChanged?()
    }
}
