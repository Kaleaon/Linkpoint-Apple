// AutomationRuleEngine.swift — Pure-Swift event-driven automation rule engine
// and @MainActor @Observable Apple coordinator with live ProcessInfo power/thermal
// telemetry, edge-triggered transitions, debounce/cooldown timers, teleport loop
// guard, destructive tool blocklist, single-flight execution, Emergency Kill
// Switch, and Undo Snapshot capture/restore.

import Foundation
import Observation

// MARK: - Rule engine events & step execution result

/// Outcome of executing a single `QuickRoutineStep`.
struct AutomationStepExecutionResult: Equatable, Sendable {
    var isError: Bool
    var message: String

    init(isError: Bool = false, message: String = "") {
        self.isError = isError
        self.message = message
    }
}

/// Event emitted by `AutomationRuleEngine` when an automatic rule fires or is blocked.
enum AutomationRuleEvent: Equatable, Sendable {
    case fired(
        rule: AutomationRule,
        routine: QuickRoutine,
        reason: String,
        triggeredAtMs: Int64
    )
    case blocked(
        rule: AutomationRule,
        reason: String,
        timestampMs: Int64
    )
}

/// Token representing a scheduled debounce callback that can be cancelled on revert.
final class AutomationCancellable: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private let onCancel: () -> Void

    init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        if cancelled {
            lock.unlock()
            return
        }
        cancelled = true
        lock.unlock()
        onCancel()
    }
}

// MARK: - Pure-Swift AutomationRuleEngine

/// Pure-Swift event-driven automation engine evaluating `AutomationRule` bindings
/// against debounced transitions from region, parcel, Low Power / Thermal state,
/// and app foreground/background lifecycle.
///
/// Guardrails enforced unconditionally:
/// 1. Edge-triggered transitions only (no spurious firing on cold start or unchanged snapshots).
/// 2. Per-rule debounce window: if the condition reverts before `debounceMs` elapses,
///    the pending trigger is cancelled immediately.
/// 3. Per-rule cooldown timer: a rule cannot re-fire within `cooldownMs`.
/// 4. Infinite-teleport loop guard: rules bound to `regionEnter` or `parcelEnter` are
///    blocked from running any routine containing `teleport_to_slurl`.
/// 5. Destructive / world-build tool blocklist: any routine containing disallowed or
///    unknown tools is always blocked.
/// 6. Single-flight execution: at most one routine runs at a time.
/// 7. Emergency Kill Switch: cancels all pending debounced triggers and active routine
///    immediately and suppresses automatic evaluation until reset.
/// 8. Undo Snapshot capture before automatic rule execution and one-tap restore.
@MainActor
final class AutomationRuleEngine {
    static let killSwitchReason = "Halted by Emergency Kill Switch"
    static let defaultStopReason = "Stopped by user"

    private(set) var isKillSwitchEngaged: Bool = false
    private(set) var killSwitchSource: String?
    private(set) var routineStatus: QuickRoutineStatus = .idle
    private(set) var events: [AutomationRuleEvent] = []
    private(set) var lastUndoSnapshot: AutomationUndoSnapshot?
    private(set) var bannerState: AutomationBannerState?

    private var previousSnapshot: AutomationContextSnapshot?
    private var pendingDebounces: [String: AutomationCancellable] = [:]
    private var lastFiredAtMs: [String: Int64] = [:]
    private var activeExecutionTask: Task<Void, Never>?
    private var activeExecutionId: UInt64 = 0
    private var stopRequested: Bool = false
    private var stopReason: String = AutomationRuleEngine.defaultStopReason
    private var nextExecutionId: UInt64 = 1

    private let rulesProvider: () -> [AutomationRule]
    private let routinesProvider: () -> [QuickRoutine]
    private let stepExecutor: @MainActor (QuickRoutineStep) async -> AutomationStepExecutionResult
    private let captureUndoProvider: (() -> AutomationUndoSnapshot)?
    private let restoreUndoHandler: ((AutomationUndoSnapshot) -> Void)?
    private let onStatusChange: ((QuickRoutineStatus) -> Void)?
    private let onBannerChange: ((AutomationBannerState?) -> Void)?
    private let onEvent: ((AutomationRuleEvent) -> Void)?
    private let clockMs: () -> Int64
    private let debounceScheduler: (Int64, @escaping @MainActor () -> Void) -> AutomationCancellable

    init(
        rulesProvider: @escaping () -> [AutomationRule],
        routinesProvider: @escaping () -> [QuickRoutine],
        stepExecutor: @escaping @MainActor (QuickRoutineStep) async -> AutomationStepExecutionResult = { step in
            AutomationStepExecutionResult(isError: false, message: "Executed \(step.label)")
        },
        captureUndoProvider: (() -> AutomationUndoSnapshot)? = nil,
        restoreUndoHandler: ((AutomationUndoSnapshot) -> Void)? = nil,
        onStatusChange: ((QuickRoutineStatus) -> Void)? = nil,
        onBannerChange: ((AutomationBannerState?) -> Void)? = nil,
        onEvent: ((AutomationRuleEvent) -> Void)? = nil,
        clockMs: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1_000) },
        debounceScheduler: ((Int64, @escaping @MainActor () -> Void) -> AutomationCancellable)? = nil
    ) {
        self.rulesProvider = rulesProvider
        self.routinesProvider = routinesProvider
        self.stepExecutor = stepExecutor
        self.captureUndoProvider = captureUndoProvider
        self.restoreUndoHandler = restoreUndoHandler
        self.onStatusChange = onStatusChange
        self.onBannerChange = onBannerChange
        self.onEvent = onEvent
        self.clockMs = clockMs
        self.debounceScheduler = debounceScheduler ?? { delayMs, action in
            let task = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(max(0, delayMs)) * 1_000_000)
                if !Task.isCancelled {
                    action()
                }
            }
            return AutomationCancellable {
                task.cancel()
            }
        }
    }

    // MARK: - Context evaluation

    /// Feed a new `AutomationContextSnapshot`. The first snapshot establishes the
    /// baseline without firing rules; subsequent transitions schedule debounced
    /// evaluations.
    func onContextChanged(_ next: AutomationContextSnapshot) {
        if isKillSwitchEngaged {
            cancelAllPendingDebounces()
            previousSnapshot = next
            return
        }

        guard let prev = previousSnapshot else {
            previousSnapshot = next
            return
        }
        previousSnapshot = next

        let rules = rulesProvider()
        for rule in rules {
            if !rule.enabled {
                cancelRule(rule.id)
                continue
            }

            // If a condition reverted while a debounce timer was pending, cancel immediately.
            if !isConditionActive(rule: rule, snapshot: next) {
                cancelRule(rule.id)
                continue
            }

            guard let reason = evaluateTransitionReason(rule: rule, prev: prev, next: next) else {
                continue
            }
            scheduleDebouncedExecution(rule: rule, expectedSnapshot: next, reason: reason)
        }
    }

    /// Number of currently pending debounced triggers (useful for diagnostics & unit tests).
    var pendingDebounceCount: Int {
        pendingDebounces.count
    }

    /// Cancel any pending debounced trigger for `ruleId` (e.g. when disabled or deleted).
    func cancelRule(_ ruleId: String) {
        if let pending = pendingDebounces.removeValue(forKey: ruleId) {
            pending.cancel()
        }
    }

    /// Clear all cooldown timestamps.
    func resetCooldowns() {
        lastFiredAtMs.removeAll()
    }

    /// Reset transient per-account automation state (pending debounces, active
    /// routine, cooldowns, undo snapshot, status banner, and event log) when
    /// switching accounts.
    func resetForAccountChange() {
        cancelAllPendingDebounces()
        stopActiveRoutine(reason: "Account changed")
        lastFiredAtMs.removeAll()
        lastUndoSnapshot = nil
        updateBannerState(nil)
        events.removeAll()
        updateRoutineStatus(.idle)
    }

    // MARK: - Emergency Kill Switch

    /// Engage the Emergency Kill Switch: immediately cancels all pending debounced
    /// triggers, halts any running routine, and suppresses further automatic evaluation
    /// until `resetKillSwitch()` is called.
    func triggerKillSwitch(source: String = "Studio") {
        isKillSwitchEngaged = true
        killSwitchSource = source
        cancelAllPendingDebounces()
        stopActiveRoutine(reason: Self.killSwitchReason)
    }

    /// Clear the Emergency Kill Switch so routines and automatic rules can run again.
    func resetKillSwitch() {
        isKillSwitchEngaged = false
        killSwitchSource = nil
    }

    // MARK: - Single-flight routine execution

    /// Launch `routine` asynchronously with single-flight enforcement.
    /// Returns `false` if another routine is already running or if the kill switch is engaged.
    @discardableResult
    func startRoutine(
        _ routine: QuickRoutine,
        triggerSource: String? = nil
    ) -> Bool {
        if isKillSwitchEngaged {
            return false
        }
        if routineStatus.isRunning {
            return false
        }

        // Defense-in-depth guardrail: never execute forbidden or unknown tools.
        if let forbidden = routine.steps.first(where: { !AutomationToolPolicy.isToolAllowedInRoutine($0.toolName) }) {
            let index = routine.steps.firstIndex(of: forbidden) ?? 0
            updateRoutineStatus(
                .failed(
                    routineId: routine.id,
                    routineName: routine.name,
                    stepIndex: index,
                    totalSteps: routine.steps.count,
                    failedStepLabel: forbidden.label,
                    failedToolName: forbidden.toolName,
                    errorMessage: "Blocked: Quick Routines cannot execute restricted or build tool '\(forbidden.toolName)'."
                )
            )
            return false
        }

        guard !routine.steps.isEmpty else { return false }

        stopRequested = false
        stopReason = Self.defaultStopReason
        activeExecutionId &+= 1
        let executionId = activeExecutionId
        let firstStep = routine.steps[0]
        updateRoutineStatus(
            .running(
                routineId: routine.id,
                routineName: routine.name,
                stepIndex: 0,
                totalSteps: routine.steps.count,
                stepLabel: firstStep.label,
                stepToolName: firstStep.toolName,
                triggerSource: triggerSource
            )
        )

        activeExecutionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.executeRoutineSteps(routine, triggerSource: triggerSource, executionId: executionId)
        }
        return true
    }

    /// Execute a routine synchronously to completion (awaitable; single-flight).
    @discardableResult
    func runRoutineAndWait(
        _ routine: QuickRoutine,
        triggerSource: String? = nil
    ) async -> QuickRoutineStatus {
        guard startRoutine(routine, triggerSource: triggerSource) else {
            return routineStatus
        }
        await activeExecutionTask?.value
        return routineStatus
    }

    /// Request immediate cancellation of the active routine, if any.
    func stopActiveRoutine(reason: String = AutomationRuleEngine.defaultStopReason) {
        stopRequested = true
        stopReason = reason
        activeExecutionId &+= 1
        activeExecutionTask?.cancel()
        if case .running(let routineId, let routineName, let stepIndex, _, _, _, _) = routineStatus {
            updateRoutineStatus(
                .cancelled(
                    routineId: routineId,
                    routineName: routineName,
                    stepsExecuted: stepIndex,
                    reason: reason
                )
            )
        }
        activeExecutionTask = nil
    }

    /// Dismiss the current routine completion/failure status back to `.idle`.
    func dismissRoutineStatus() {
        if !routineStatus.isRunning {
            updateRoutineStatus(.idle)
        }
    }

    // MARK: - Undo Snapshot capture & restore

    /// Restore the last captured `AutomationUndoSnapshot` and clear the Undo banner.
    @discardableResult
    func undoLastExecution() -> Bool {
        guard let snapshot = lastUndoSnapshot else { return false }
        lastUndoSnapshot = nil
        restoreUndoHandler?(snapshot)
        updateBannerState(nil)
        return true
    }

    /// Dismiss the non-blocking Stop / Undo banner.
    func dismissBanner() {
        updateBannerState(nil)
    }

    // MARK: - Internal scheduling & execution

    private func scheduleDebouncedExecution(
        rule: AutomationRule,
        expectedSnapshot: AutomationContextSnapshot,
        reason: String
    ) {
        let nowMs = clockMs()
        if let lastFired = lastFiredAtMs[rule.id], (nowMs - lastFired) < rule.cooldownMs {
            return
        }

        cancelRule(rule.id)

        if rule.debounceMs <= 0 {
            executeRuleIfEligible(rule: rule, snapshot: expectedSnapshot, reason: reason)
            return
        }

        let token = debounceScheduler(rule.debounceMs) { [weak self] in
            guard let self else { return }
            self.pendingDebounces.removeValue(forKey: rule.id)
            guard let current = self.previousSnapshot else { return }
            guard self.isConditionActive(rule: rule, snapshot: current) else { return }
            guard let latestRule = self.rulesProvider().first(where: { $0.id == rule.id }),
                  latestRule.enabled
            else {
                return
            }
            self.executeRuleIfEligible(rule: latestRule, snapshot: current, reason: reason)
        }
        pendingDebounces[rule.id] = token
    }

    private func executeRuleIfEligible(
        rule: AutomationRule,
        snapshot: AutomationContextSnapshot,
        reason: String
    ) {
        let nowMs = clockMs()
        if isKillSwitchEngaged {
            emitEvent(.blocked(rule: rule, reason: Self.killSwitchReason, timestampMs: nowMs))
            return
        }

        if let lastFired = lastFiredAtMs[rule.id], (nowMs - lastFired) < rule.cooldownMs {
            return
        }

        guard let routine = routinesProvider().first(where: { $0.id == rule.routineId }) else {
            return
        }

        // Guardrail 1: Never run destructive, world-build, or unknown tools in automated rules.
        if let forbidden = routine.steps.first(where: { !AutomationToolPolicy.isToolAllowedInRoutine($0.toolName) }) {
            let blockMsg = "Blocked automatic rule '\(rule.name)': tool '\(forbidden.toolName)' is not permitted."
            emitEvent(.blocked(rule: rule, reason: blockMsg, timestampMs: nowMs))
            return
        }

        // Guardrail 2: Infinite-teleport loop guard on region/parcel arrival triggers.
        if rule.triggerType.blocksTeleportSteps && AutomationStepBuilders.containsTeleportStep(routine) {
            let blockMsg = "Blocked automatic rule '\(rule.name)': teleport_to_slurl is disallowed on \(rule.triggerType.rawValue) triggers."
            emitEvent(.blocked(rule: rule, reason: blockMsg, timestampMs: nowMs))
            return
        }

        guard isConditionActive(rule: rule, snapshot: snapshot) else { return }
        guard !routineStatus.isRunning && !routine.steps.isEmpty else { return }

        let previousUndoSnapshot = lastUndoSnapshot
        let previousBannerState = bannerState

        // Capture Undo Snapshot before executing the automatic rule.
        if let captured = captureUndoProvider?() {
            lastUndoSnapshot = captured
        }

        let executionId = nextExecutionId
        nextExecutionId &+= 1
        updateBannerState(
            AutomationBannerState(
                executionId: executionId,
                ruleName: rule.name,
                routineName: routine.name,
                message: reason,
                canUndo: lastUndoSnapshot != nil,
                isRunning: true
            )
        )

        let started = startRoutine(routine, triggerSource: reason)
        if started {
            lastFiredAtMs[rule.id] = nowMs
            emitEvent(
                .fired(
                    rule: rule,
                    routine: routine,
                    reason: reason,
                    triggeredAtMs: nowMs
                )
            )
        } else {
            lastUndoSnapshot = previousUndoSnapshot
            updateBannerState(previousBannerState)
        }
    }

    private func executeRoutineSteps(
        _ routine: QuickRoutine,
        triggerSource: String?,
        executionId: UInt64
    ) async {
        var completedSteps = 0
        for (index, step) in routine.steps.enumerated() {
            guard executionId == activeExecutionId else { return }

            if stopRequested || Task.isCancelled || isKillSwitchEngaged {
                let reason = isKillSwitchEngaged ? Self.killSwitchReason : stopReason
                updateRoutineStatus(
                    .cancelled(
                        routineId: routine.id,
                        routineName: routine.name,
                        stepsExecuted: completedSteps,
                        reason: reason
                    )
                )
                activeExecutionTask = nil
                return
            }

            updateRoutineStatus(
                .running(
                    routineId: routine.id,
                    routineName: routine.name,
                    stepIndex: index,
                    totalSteps: routine.steps.count,
                    stepLabel: step.label,
                    stepToolName: step.toolName,
                    triggerSource: triggerSource
                )
            )

            let result = await stepExecutor(step)

            guard executionId == activeExecutionId else { return }

            if stopRequested || Task.isCancelled || isKillSwitchEngaged {
                let reason = isKillSwitchEngaged ? Self.killSwitchReason : stopReason
                updateRoutineStatus(
                    .cancelled(
                        routineId: routine.id,
                        routineName: routine.name,
                        stepsExecuted: completedSteps,
                        reason: reason
                    )
                )
                activeExecutionTask = nil
                return
            }

            if result.isError {
                updateRoutineStatus(
                    .failed(
                        routineId: routine.id,
                        routineName: routine.name,
                        stepIndex: index,
                        totalSteps: routine.steps.count,
                        failedStepLabel: step.label,
                        failedToolName: step.toolName,
                        errorMessage: result.message.isEmpty ? "Step '\(step.label)' failed." : result.message
                    )
                )
                activeExecutionTask = nil
                return
            }

            completedSteps += 1
        }

        guard executionId == activeExecutionId else { return }

        updateRoutineStatus(
            .completed(
                routineId: routine.id,
                routineName: routine.name,
                stepsExecuted: completedSteps,
                summary: triggerSource ?? "\(routine.name) complete (\(completedSteps) steps)",
                triggerSource: triggerSource
            )
        )
        activeExecutionTask = nil
    }

    private func updateRoutineStatus(_ next: QuickRoutineStatus) {
        routineStatus = next
        onStatusChange?(next)
        if var banner = bannerState {
            switch next {
            case .running(_, _, _, _, _, _, let triggerSource):
                if triggerSource != nil && !banner.isRunning {
                    banner.isRunning = true
                    updateBannerState(banner)
                }
            case .completed(_, _, _, _, let triggerSource):
                if banner.isRunning {
                    banner.isRunning = false
                    if let triggerSource {
                        banner.message = triggerSource
                    }
                    banner.canUndo = lastUndoSnapshot != nil
                    updateBannerState(banner)
                }
            case .cancelled, .failed:
                if banner.isRunning {
                    banner.isRunning = false
                    banner.canUndo = lastUndoSnapshot != nil
                    updateBannerState(banner)
                }
            case .idle:
                break
            }
        }
    }

    private func updateBannerState(_ next: AutomationBannerState?) {
        bannerState = next
        onBannerChange?(next)
    }

    private func emitEvent(_ event: AutomationRuleEvent) {
        events.append(event)
        if events.count > 64 {
            events.removeFirst(events.count - 64)
        }
        onEvent?(event)
    }

    private func cancelAllPendingDebounces() {
        for token in pendingDebounces.values {
            token.cancel()
        }
        pendingDebounces.removeAll()
    }

    // MARK: - Trigger condition & transition evaluation

    private func isConditionActive(
        rule: AutomationRule,
        snapshot: AutomationContextSnapshot
    ) -> Bool {
        switch rule.triggerType {
        case .regionEnter:
            return matchesLocation(matchValue: rule.matchValue, actualName: snapshot.regionName)
        case .parcelEnter:
            return matchesLocation(matchValue: rule.matchValue, actualName: snapshot.parcelName)
        case .lowPowerMode:
            return snapshot.lowPowerModeActive
        case .thermalThrottle:
            return snapshot.thermalThrottlingActive
        case .lowPowerOrThermal:
            return snapshot.lowPowerModeActive || snapshot.thermalThrottlingActive
        case .appBackground:
            return !snapshot.appInForeground
        }
    }

    private func evaluateTransitionReason(
        rule: AutomationRule,
        prev: AutomationContextSnapshot,
        next: AutomationContextSnapshot
    ) -> String? {
        switch rule.triggerType {
        case .regionEnter:
            let regionChanged = next.regionHandle != prev.regionHandle
                || !caseInsensitiveEqual(next.regionName, prev.regionName)
            guard regionChanged && matchesLocation(matchValue: rule.matchValue, actualName: next.regionName) else {
                return nil
            }
            let name = next.regionName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return "\(rule.name) ran on arrival at \(name.isEmpty ? "region" : name)"

        case .parcelEnter:
            let parcelChanged = next.parcelLocalId != prev.parcelLocalId
                || next.regionHandle != prev.regionHandle
                || !caseInsensitiveEqual(next.parcelName, prev.parcelName)
            guard parcelChanged && matchesLocation(matchValue: rule.matchValue, actualName: next.parcelName) else {
                return nil
            }
            let name = next.parcelName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return "\(rule.name) ran on entering \(name.isEmpty ? "parcel" : name)"

        case .lowPowerMode:
            if !prev.lowPowerModeActive && next.lowPowerModeActive {
                return "\(rule.name) ran when Low Power Mode activated"
            }
            return nil

        case .thermalThrottle:
            if !prev.thermalThrottlingActive && next.thermalThrottlingActive {
                return "\(rule.name) ran on thermal throttling"
            }
            return nil

        case .lowPowerOrThermal:
            let prevActive = prev.lowPowerModeActive || prev.thermalThrottlingActive
            let nextActive = next.lowPowerModeActive || next.thermalThrottlingActive
            if !prevActive && nextActive {
                let cause = next.thermalThrottlingActive ? "thermal throttling" : "Low Power Mode"
                return "\(rule.name) ran on \(cause)"
            }
            return nil

        case .appBackground:
            if prev.appInForeground && !next.appInForeground {
                return "\(rule.name) ran when app moved to background"
            }
            return nil
        }
    }

    private func matchesLocation(matchValue: String, actualName: String?) -> Bool {
        let candidate = actualName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !candidate.isEmpty else { return false }
        let filter = matchValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if filter.isEmpty { return true }
        return candidate.range(of: filter, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private func caseInsensitiveEqual(_ lhs: String?, _ rhs: String?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case (let a?, let b?): return a.caseInsensitiveCompare(b) == .orderedSame
        default: return false
        }
    }
}

// MARK: - @MainActor @Observable App Coordinator

/// App-level observable coordinator owning `AutomationRuleEngine`, per-account
/// persistence (`automation_custom_routines_v1` / `automation_rules_v1`), live
/// Apple `ProcessInfo` power/thermal observers, and SwiftUI Studio actions.
@MainActor
@Observable
final class AutomationCoordinator {
    private(set) var customRoutines: [QuickRoutine] = []
    private(set) var allRoutines: [QuickRoutine] = BuiltInRoutines.all
    private(set) var rules: [AutomationRule] = DefaultAutomationRules.starterRules
    private(set) var routineStatus: QuickRoutineStatus = .idle
    private(set) var bannerState: AutomationBannerState?
    private(set) var isKillSwitchEngaged: Bool = false
    private(set) var isLowPowerModeEnabled: Bool = false
    private(set) var thermalState: ProcessInfo.ThermalState = .nominal
    private(set) var appInForeground: Bool = true
    private(set) var currentRegionName: String?
    private(set) var currentRegionHandle: Int64?
    private(set) var currentParcelLocalId: Int?
    private(set) var currentParcelName: String?
    private(set) var recentEvents: [AutomationRuleEvent] = []

    var isThermalThrottlingActive: Bool {
        thermalState == .serious || thermalState == .critical
    }

    var thermalStateLabel: String {
        switch thermalState {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Nominal"
        }
    }

    @ObservationIgnored private let persistence: AutomationPersistenceStore
    @ObservationIgnored private var activeGridKey: String = "default"
    @ObservationIgnored private var activeAccountName: String = "workspace"
    @ObservationIgnored private var engine: AutomationRuleEngine?
    @ObservationIgnored private var powerObserver: NSObjectProtocol?
    @ObservationIgnored private var thermalObserver: NSObjectProtocol?

    @ObservationIgnored var stepExecutor: (@MainActor (QuickRoutineStep) async -> AutomationStepExecutionResult)?
    @ObservationIgnored var captureUndoSnapshot: (() -> AutomationUndoSnapshot)?
    @ObservationIgnored var restoreUndoSnapshot: ((AutomationUndoSnapshot) -> Void)?

    init(
        persistence: AutomationPersistenceStore = AutomationPersistenceStore(),
        startSystemObservers: Bool = true
    ) {
        self.persistence = persistence
        self.engine = AutomationRuleEngine(
            rulesProvider: { [weak self] in self?.rules ?? [] },
            routinesProvider: { [weak self] in self?.allRoutines ?? BuiltInRoutines.all },
            stepExecutor: { [weak self] step in
                if let executor = self?.stepExecutor {
                    return await executor(step)
                }
                return AutomationStepExecutionResult(isError: false, message: "Executed \(step.label)")
            },
            captureUndoProvider: { [weak self] in
                self?.captureUndoSnapshot?() ?? AutomationUndoSnapshot()
            },
            restoreUndoHandler: { [weak self] snapshot in
                self?.restoreUndoSnapshot?(snapshot)
            },
            onStatusChange: { [weak self] status in
                self?.routineStatus = status
            },
            onBannerChange: { [weak self] banner in
                self?.bannerState = banner
            },
            onEvent: { [weak self] event in
                guard let self else { return }
                self.recentEvents.append(event)
                if self.recentEvents.count > 32 {
                    self.recentEvents.removeFirst(self.recentEvents.count - 32)
                }
            }
        )

        loadForAccount(gridKey: activeGridKey, accountName: activeAccountName)
        refreshSystemPowerAndThermal(notifyEngine: false)
        publishContextSnapshot()

        if startSystemObservers {
            installSystemObservers()
        }
    }

    deinit {
        if let powerObserver {
            NotificationCenter.default.removeObserver(powerObserver)
        }
        if let thermalObserver {
            NotificationCenter.default.removeObserver(thermalObserver)
        }
    }

    // MARK: - Account / Workspace scoping

    func setAccount(gridKey: String?, accountName: String?) {
        let resolvedGrid = (gridKey?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "default"
        let resolvedName = (accountName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "workspace"
        let accountChanged = resolvedGrid != activeGridKey || resolvedName != activeAccountName
        activeGridKey = resolvedGrid
        activeAccountName = resolvedName
        if accountChanged {
            engine?.resetForAccountChange()
            recentEvents.removeAll()
        }
        loadForAccount(gridKey: resolvedGrid, accountName: resolvedName)
    }

    private func loadForAccount(gridKey: String, accountName: String) {
        let loadedRoutines = persistence.loadCustomRoutines(gridKey: gridKey, accountName: accountName)
        customRoutines = loadedRoutines
        allRoutines = BuiltInRoutines.all + loadedRoutines
        rules = persistence.loadRules(gridKey: gridKey, accountName: accountName)
            ?? DefaultAutomationRules.starterRules
    }

    // MARK: - Live Apple telemetry & session context feeds

    private func installSystemObservers() {
        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshSystemPowerAndThermal(notifyEngine: true)
            }
        }

        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshSystemPowerAndThermal(notifyEngine: true)
            }
        }
    }

    func refreshSystemPowerAndThermal(notifyEngine: Bool = true) {
        let info = ProcessInfo.processInfo
        isLowPowerModeEnabled = info.isLowPowerModeEnabled
        thermalState = info.thermalState
        if notifyEngine {
            publishContextSnapshot()
        }
    }

    func updateAppForeground(_ isForeground: Bool) {
        guard appInForeground != isForeground else { return }
        appInForeground = isForeground
        publishContextSnapshot()
    }

    func updateLocation(
        regionName: String?,
        regionHandle: Int64?,
        parcelLocalId: Int?,
        parcelName: String?
    ) {
        currentRegionName = regionName
        currentRegionHandle = regionHandle
        currentParcelLocalId = parcelLocalId
        currentParcelName = parcelName
        publishContextSnapshot()
    }

    private func publishContextSnapshot() {
        let snapshot = AutomationContextSnapshot(
            regionName: currentRegionName,
            regionHandle: currentRegionHandle,
            parcelLocalId: currentParcelLocalId,
            parcelName: currentParcelName,
            lowPowerModeActive: isLowPowerModeEnabled,
            thermalThrottlingActive: isThermalThrottlingActive,
            appInForeground: appInForeground
        )
        engine?.onContextChanged(snapshot)
    }

    // MARK: - Routine & rule actions

    @discardableResult
    func runRoutine(_ routine: QuickRoutine) -> Bool {
        engine?.startRoutine(routine, triggerSource: nil) ?? false
    }

    func stopActiveRoutine() {
        engine?.stopActiveRoutine()
    }

    func dismissRoutineStatus() {
        engine?.dismissRoutineStatus()
    }

    func triggerKillSwitch(source: String = "Studio") {
        engine?.triggerKillSwitch(source: source)
        isKillSwitchEngaged = engine?.isKillSwitchEngaged ?? true
    }

    func resetKillSwitch() {
        engine?.resetKillSwitch()
        isKillSwitchEngaged = engine?.isKillSwitchEngaged ?? false
    }

    @discardableResult
    func undoLastAutomationExecution() -> Bool {
        engine?.undoLastExecution() ?? false
    }

    func dismissBanner() {
        engine?.dismissBanner()
    }

    func saveCustomRoutine(_ routine: QuickRoutine) {
        guard let sanitized = AutomationStorageCodec.sanitizeRoutine(routine) else { return }
        var updated = customRoutines
        if let idx = updated.firstIndex(where: { $0.id == sanitized.id }) {
            updated[idx] = sanitized
        } else {
            updated.append(sanitized)
        }
        customRoutines = updated
        allRoutines = BuiltInRoutines.all + updated
        persistence.saveCustomRoutines(updated, gridKey: activeGridKey, accountName: activeAccountName)
    }

    func deleteCustomRoutine(id routineId: String) {
        let updatedRoutines = customRoutines.filter { $0.id != routineId }
        customRoutines = updatedRoutines
        allRoutines = BuiltInRoutines.all + updatedRoutines
        persistence.saveCustomRoutines(updatedRoutines, gridKey: activeGridKey, accountName: activeAccountName)

        let remainingRules = rules.filter { $0.routineId != routineId }
        if remainingRules.count != rules.count {
            for removed in rules where removed.routineId == routineId {
                engine?.cancelRule(removed.id)
            }
            rules = remainingRules
            persistence.saveRules(remainingRules, gridKey: activeGridKey, accountName: activeAccountName)
        }
    }

    func moveCustomRoutines(fromOffsets source: IndexSet, toOffset destination: Int) {
        var updated = customRoutines
        let moving = source.sorted().map { updated[$0] }
        for idx in source.sorted(by: >) {
            updated.remove(at: idx)
        }
        let adjustedDest = destination - source.filter { $0 < destination }.count
        let clampedDest = min(max(adjustedDest, 0), updated.count)
        updated.insert(contentsOf: moving, at: clampedDest)
        customRoutines = updated
        allRoutines = BuiltInRoutines.all + updated
        persistence.saveCustomRoutines(updated, gridKey: activeGridKey, accountName: activeAccountName)
    }

    func moveCustomRoutine(id routineId: String, delta: Int) {
        guard let index = customRoutines.firstIndex(where: { $0.id == routineId }) else { return }
        let target = min(max(index + delta, 0), customRoutines.count - 1)
        guard target != index else { return }
        var updated = customRoutines
        let item = updated.remove(at: index)
        updated.insert(item, at: target)
        customRoutines = updated
        allRoutines = BuiltInRoutines.all + updated
        persistence.saveCustomRoutines(updated, gridKey: activeGridKey, accountName: activeAccountName)
    }

    func saveAutomationRule(_ rule: AutomationRule) {
        let sanitized = rule.sanitized()
        guard !sanitized.routineId.isEmpty else { return }
        var updated = rules
        if let idx = updated.firstIndex(where: { $0.id == sanitized.id }) {
            updated[idx] = sanitized
        } else {
            updated.append(sanitized)
        }
        rules = updated
        persistence.saveRules(updated, gridKey: activeGridKey, accountName: activeAccountName)
        if !sanitized.enabled {
            engine?.cancelRule(sanitized.id)
        }
    }

    func setAutomationRuleEnabled(id ruleId: String, enabled: Bool) {
        let updated = rules.map { rule -> AutomationRule in
            guard rule.id == ruleId else { return rule }
            var copy = rule
            copy.enabled = enabled
            return copy
        }
        rules = updated
        persistence.saveRules(updated, gridKey: activeGridKey, accountName: activeAccountName)
        if !enabled {
            engine?.cancelRule(ruleId)
        }
    }

    func deleteAutomationRule(id ruleId: String) {
        engine?.cancelRule(ruleId)
        let updated = rules.filter { $0.id != ruleId }
        rules = updated
        persistence.saveRules(updated, gridKey: activeGridKey, accountName: activeAccountName)
    }
}
