// AutomationEngineTests.swift — Pure-Swift unit tests for AutomationModels,
// AutomationRuleEngine, AutomationStorageCodec, and AutomationPersistenceStore.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// MARK: - Deterministic debounce test harness

private final class ManualDebounceScheduler {
    struct Pending {
        let delayMs: Int64
        let action: @MainActor () -> Void
        let token: AutomationCancellable
    }

    private(set) var scheduled: [Pending] = []

    func schedule(delayMs: Int64, action: @escaping @MainActor () -> Void) -> AutomationCancellable {
        var tokenRef: AutomationCancellable?
        let token = AutomationCancellable { [weak self] in
            guard let target = tokenRef else { return }
            self?.scheduled.removeAll { $0.token === target }
        }
        tokenRef = token
        scheduled.append(Pending(delayMs: delayMs, action: action, token: token))
        return token
    }

    @MainActor
    func fireAll() {
        let current = scheduled
        scheduled.removeAll()
        for item in current where !item.token.isCancelled {
            item.action()
        }
    }
}

@MainActor
final class AutomationEngineTests: XCTestCase {
    // MARK: - 1. Edge-triggered transitions (no cold-start or unchanged fire)

    func testEdgeTriggeredTransitionsDoNotFireOnColdStartOrUnchangedSnapshot() {
        var nowMs: Int64 = 10_000
        let rule = AutomationRule(
            id: "r_power",
            name: "Low Power Guard",
            routineId: BuiltInRoutines.batterySaver.id,
            triggerType: .lowPowerMode,
            enabled: true,
            debounceMs: 0,
            cooldownMs: 60_000
        )
        let engine = AutomationRuleEngine(
            rulesProvider: { [rule] },
            routinesProvider: { BuiltInRoutines.all },
            clockMs: { nowMs }
        )

        // Cold start already in Low Power Mode -> baseline only, no fire.
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: true))
        XCTAssertTrue(engine.events.isEmpty)

        // Repeated identical snapshot -> no fire.
        nowMs += 5_000
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: true))
        XCTAssertTrue(engine.events.isEmpty)

        // Revert to false, then transition false -> true -> fires once.
        nowMs += 5_000
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: false))
        XCTAssertTrue(engine.events.isEmpty)

        nowMs += 5_000
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: true))
        XCTAssertEqual(engine.events.count, 1)
        if case .fired(let firedRule, let routine, _, _) = engine.events.first {
            XCTAssertEqual(firedRule.id, rule.id)
            XCTAssertEqual(routine.id, BuiltInRoutines.batterySaver.id)
        } else {
            XCTFail("Expected .fired event on false -> true Low Power Mode transition")
        }
    }

    func testRegionAndParcelEnterTriggersMatchCaseInsensitively() {
        let nowMs: Int64 = 10_000
        let regionRule = AutomationRule(
            id: "r_region",
            name: "Club Region",
            routineId: BuiltInRoutines.clubMode.id,
            triggerType: .regionEnter,
            matchValue: "neon",
            enabled: true,
            debounceMs: 0,
            cooldownMs: 60_000
        )
        let engine = AutomationRuleEngine(
            rulesProvider: { [regionRule] },
            routinesProvider: { BuiltInRoutines.all },
            clockMs: { nowMs }
        )

        engine.onContextChanged(AutomationContextSnapshot(regionName: "Home Sim", regionHandle: 100))
        XCTAssertTrue(engine.events.isEmpty)

        engine.onContextChanged(AutomationContextSnapshot(regionName: "Neon Plaza", regionHandle: 200))
        XCTAssertEqual(engine.events.count, 1)
        if case .fired(let firedRule, _, let reason, _) = engine.events.first {
            XCTAssertEqual(firedRule.id, "r_region")
            XCTAssertTrue(reason.contains("Neon Plaza"))
        } else {
            XCTFail("Expected regionEnter rule to fire on arrival at Neon Plaza")
        }
    }

    // MARK: - 2. Debounce cancellation on revert

    func testDebounceCancelsWhenConditionRevertsBeforeTimerFires() {
        let scheduler = ManualDebounceScheduler()
        let rule = AutomationRule(
            id: "r_bg",
            name: "Stealth Background",
            routineId: BuiltInRoutines.stealthAway.id,
            triggerType: .appBackground,
            enabled: true,
            debounceMs: 15_000,
            cooldownMs: 60_000
        )
        let engine = AutomationRuleEngine(
            rulesProvider: { [rule] },
            routinesProvider: { BuiltInRoutines.all },
            debounceScheduler: { delayMs, action in
                scheduler.schedule(delayMs: delayMs, action: action)
            }
        )

        engine.onContextChanged(AutomationContextSnapshot(appInForeground: true))
        engine.onContextChanged(AutomationContextSnapshot(appInForeground: false))
        XCTAssertEqual(engine.pendingDebounceCount, 1)
        XCTAssertEqual(scheduler.scheduled.first?.delayMs, 15_000)

        // Return to foreground before debounce elapses -> pending timer cancelled.
        engine.onContextChanged(AutomationContextSnapshot(appInForeground: true))
        XCTAssertEqual(engine.pendingDebounceCount, 0)
        scheduler.fireAll()
        XCTAssertTrue(engine.events.isEmpty)
    }

    func testDebounceFiresWhenConditionRemainsActive() {
        let scheduler = ManualDebounceScheduler()
        let rule = AutomationRule(
            id: "r_thermal",
            name: "Thermal Guard",
            routineId: BuiltInRoutines.batterySaver.id,
            triggerType: .thermalThrottle,
            enabled: true,
            debounceMs: 5_000,
            cooldownMs: 60_000
        )
        let engine = AutomationRuleEngine(
            rulesProvider: { [rule] },
            routinesProvider: { BuiltInRoutines.all },
            debounceScheduler: { delayMs, action in
                scheduler.schedule(delayMs: delayMs, action: action)
            }
        )

        engine.onContextChanged(AutomationContextSnapshot(thermalThrottlingActive: false))
        engine.onContextChanged(AutomationContextSnapshot(thermalThrottlingActive: true))
        XCTAssertEqual(engine.pendingDebounceCount, 1)
        XCTAssertTrue(engine.events.isEmpty)

        scheduler.fireAll()
        XCTAssertEqual(engine.pendingDebounceCount, 0)
        XCTAssertEqual(engine.events.count, 1)
    }

    // MARK: - 3. Cooldown enforcement & reset

    func testCooldownSuppressesRefireUntilWindowElapsesOrReset() {
        var nowMs: Int64 = 100_000
        let rule = AutomationRule(
            id: "r_cool",
            name: "Power Guard",
            routineId: BuiltInRoutines.batterySaver.id,
            triggerType: .lowPowerOrThermal,
            enabled: true,
            debounceMs: 0,
            cooldownMs: 60_000
        )
        let engine = AutomationRuleEngine(
            rulesProvider: { [rule] },
            routinesProvider: { BuiltInRoutines.all },
            clockMs: { nowMs }
        )

        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: false))
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: true))
        XCTAssertEqual(engine.events.count, 1)

        // Stop any async task so single-flight is clear.
        engine.stopActiveRoutine()

        // 30s later (inside 60s cooldown): revert and re-trigger -> suppressed.
        nowMs += 30_000
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: false))
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: true))
        XCTAssertEqual(engine.events.count, 1)

        // 35s later (total 65s > 60s cooldown): revert and re-trigger -> fires again.
        nowMs += 35_000
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: false))
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: true))
        XCTAssertEqual(engine.events.count, 2)

        // Reset cooldowns -> fires immediately on next edge.
        engine.stopActiveRoutine()
        engine.resetCooldowns()
        nowMs += 1_000
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: false))
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: true))
        XCTAssertEqual(engine.events.count, 3)
    }

    // MARK: - 4. Infinite-teleport loop guard

    func testInfiniteTeleportLoopGuardBlocksRegionAndParcelTriggers() {
        let tpRoutine = QuickRoutine(
            id: "custom_tp",
            name: "Jump Home",
            summary: "Teleport Home",
            icon: .place,
            steps: [AutomationStepBuilders.landmarkStep(destination: "secondlife://Home/128/128/24")],
            isBuiltIn: false
        )

        XCTAssertTrue(AutomationStepBuilders.containsTeleportStep(tpRoutine))
        XCTAssertFalse(AutomationStepBuilders.isRoutineSafeForTrigger(tpRoutine, triggerType: .regionEnter))
        XCTAssertFalse(AutomationStepBuilders.isRoutineSafeForTrigger(tpRoutine, triggerType: .parcelEnter))
        XCTAssertTrue(AutomationStepBuilders.isRoutineSafeForTrigger(tpRoutine, triggerType: .lowPowerMode))

        let regionRule = AutomationRule(
            id: "r_tp_loop",
            name: "Loop Risk",
            routineId: tpRoutine.id,
            triggerType: .regionEnter,
            matchValue: "",
            enabled: true,
            debounceMs: 0,
            cooldownMs: 60_000
        )

        let engine = AutomationRuleEngine(
            rulesProvider: { [regionRule] },
            routinesProvider: { [tpRoutine] }
        )

        engine.onContextChanged(AutomationContextSnapshot(regionName: "Sim A", regionHandle: 1))
        engine.onContextChanged(AutomationContextSnapshot(regionName: "Sim B", regionHandle: 2))

        XCTAssertEqual(engine.events.count, 1)
        if case .blocked(let blockedRule, let reason, _) = engine.events.first {
            XCTAssertEqual(blockedRule.id, "r_tp_loop")
            XCTAssertTrue(reason.contains("teleport_to_slurl"))
        } else {
            XCTFail("Expected infinite-teleport loop guard to emit .blocked event")
        }
        XCTAssertFalse(engine.routineStatus.isRunning)
    }

    // MARK: - 5. Forbidden-tool stripping & runtime blocklist

    func testForbiddenToolsAreStrippedByCodecAndBlockedAtRuntime() {
        XCTAssertFalse(AutomationToolPolicy.isToolAllowedInRoutine("delete_object"))
        XCTAssertFalse(AutomationToolPolicy.isToolAllowedInRoutine("rez_object"))
        XCTAssertFalse(AutomationToolPolicy.isToolAllowedInRoutine("pay_resident"))
        XCTAssertFalse(AutomationToolPolicy.isToolAllowedInRoutine("unknown_hack_tool"))
        XCTAssertTrue(AutomationToolPolicy.isToolAllowedInRoutine("select_ao_set"))
        XCTAssertTrue(AutomationToolPolicy.isToolAllowedInRoutine("set_eep_environment"))

        let mixedRoutine = QuickRoutine(
            id: "custom_mixed",
            name: "Mixed Routine",
            summary: "",
            icon: .tune,
            steps: [
                QuickRoutineStep(label: "Delete Object", toolName: "delete_object"),
                AutomationStepBuilders.presenceStep(presence: "away"),
                QuickRoutineStep(label: "Pay Someone", toolName: "pay_resident"),
            ],
            isBuiltIn: false
        )

        let encoded = AutomationStorageCodec.encodeCustomRoutines([mixedRoutine])
        let decoded = AutomationStorageCodec.decodeCustomRoutines(encoded)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded[0].steps.count, 1)
        XCTAssertEqual(decoded[0].steps[0].toolName, "send_social_message")

        // Defense-in-depth runtime block if an unsanitized routine reaches the engine.
        let unsafeOnlyRoutine = QuickRoutine(
            id: "unsafe_build",
            name: "Build Attack",
            summary: "Bad",
            icon: .tune,
            steps: [QuickRoutineStep(label: "Rez", toolName: "rez_object")],
            isBuiltIn: false
        )
        let rule = AutomationRule(
            id: "r_unsafe",
            name: "Unsafe Rule",
            routineId: unsafeOnlyRoutine.id,
            triggerType: .lowPowerMode,
            enabled: true,
            debounceMs: 0,
            cooldownMs: 60_000
        )
        let engine = AutomationRuleEngine(
            rulesProvider: { [rule] },
            routinesProvider: { [unsafeOnlyRoutine] }
        )

        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: false))
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: true))

        XCTAssertEqual(engine.events.count, 1)
        if case .blocked(_, let reason, _) = engine.events.first {
            XCTAssertTrue(reason.contains("rez_object"))
        } else {
            XCTFail("Expected runtime tool blocklist to block rez_object")
        }
    }

    // MARK: - 6. Emergency Kill Switch

    func testEmergencyKillSwitchCancelsPendingDebouncesAndSuppressesFutureTriggers() {
        let scheduler = ManualDebounceScheduler()
        let rule = AutomationRule(
            id: "r_ks",
            name: "Thermal Guard",
            routineId: BuiltInRoutines.batterySaver.id,
            triggerType: .thermalThrottle,
            enabled: true,
            debounceMs: 5_000,
            cooldownMs: 60_000
        )
        let engine = AutomationRuleEngine(
            rulesProvider: { [rule] },
            routinesProvider: { BuiltInRoutines.all },
            debounceScheduler: { delayMs, action in
                scheduler.schedule(delayMs: delayMs, action: action)
            }
        )

        engine.onContextChanged(AutomationContextSnapshot(thermalThrottlingActive: false))
        engine.onContextChanged(AutomationContextSnapshot(thermalThrottlingActive: true))
        XCTAssertEqual(engine.pendingDebounceCount, 1)

        // Trigger Kill Switch -> pending debounce cancelled immediately.
        engine.triggerKillSwitch(source: "HUD")
        XCTAssertTrue(engine.isKillSwitchEngaged)
        XCTAssertEqual(engine.pendingDebounceCount, 0)
        scheduler.fireAll()
        XCTAssertTrue(engine.events.isEmpty)

        // Manual startRoutine also suppressed while Kill Switch is engaged.
        XCTAssertFalse(engine.startRoutine(BuiltInRoutines.photoMode))

        // Reset Kill Switch -> future edge triggers work again.
        engine.resetKillSwitch()
        XCTAssertFalse(engine.isKillSwitchEngaged)
        engine.onContextChanged(AutomationContextSnapshot(thermalThrottlingActive: false))
        engine.onContextChanged(AutomationContextSnapshot(thermalThrottlingActive: true))
        scheduler.fireAll()
        XCTAssertEqual(engine.events.count, 1)
    }

    // MARK: - 7. Undo Snapshot capture & restore

    func testUndoSnapshotCapturesBeforeRuleAndRestoresOnUndo() {
        var currentDrawDistance = 192
        var currentBatterySaver = false
        var restoredSnapshot: AutomationUndoSnapshot?

        let rule = AutomationRule(
            id: "r_undo",
            name: "Battery Guard",
            routineId: BuiltInRoutines.batterySaver.id,
            triggerType: .lowPowerMode,
            enabled: true,
            debounceMs: 0,
            cooldownMs: 60_000
        )

        let engine = AutomationRuleEngine(
            rulesProvider: { [rule] },
            routinesProvider: { BuiltInRoutines.all },
            stepExecutor: { step in
                if let draw = step.intArg("drawDistanceMeters") {
                    currentDrawDistance = draw
                }
                if let saver = step.arguments["batterySaverEnabled"]?.boolValue {
                    currentBatterySaver = saver
                }
                return AutomationStepExecutionResult(isError: false, message: "OK")
            },
            captureUndoProvider: {
                AutomationUndoSnapshot(
                    drawDistance: currentDrawDistance,
                    glowOn: true,
                    batterySaverEnabled: currentBatterySaver,
                    capturedAtMs: 42
                )
            },
            restoreUndoHandler: { snapshot in
                restoredSnapshot = snapshot
                currentDrawDistance = snapshot.drawDistance
                currentBatterySaver = snapshot.batterySaverEnabled
            }
        )

        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: false))
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: true))

        XCTAssertNotNil(engine.lastUndoSnapshot)
        XCTAssertEqual(engine.lastUndoSnapshot?.drawDistance, 192)
        XCTAssertEqual(engine.lastUndoSnapshot?.batterySaverEnabled, false)
        XCTAssertNotNil(engine.bannerState)

        // Simulate state changed by rule, then undo.
        currentDrawDistance = 64
        currentBatterySaver = true
        XCTAssertTrue(engine.undoLastExecution())
        XCTAssertEqual(restoredSnapshot?.drawDistance, 192)
        XCTAssertEqual(currentDrawDistance, 192)
        XCTAssertEqual(currentBatterySaver, false)
        XCTAssertNil(engine.lastUndoSnapshot)
        XCTAssertNil(engine.bannerState)
        XCTAssertFalse(engine.undoLastExecution())
    }

    // MARK: - 8. v1 JSON codec round-trips, fail-closed decode, & per-account persistence

    func testCodecRoundTripsAndFailsClosedOnCorruptOrWrongVersionPayloads() {
        let routine = QuickRoutine(
            id: "custom_club",
            name: "Club Night",
            summary: "Midnight · AO · Online",
            icon: .musicNote,
            steps: [
                AutomationStepBuilders.eepEnvironmentStep(mode: "preset", preset: "Midnight"),
                AutomationStepBuilders.aoSetStep(setName: "Dance", enabled: true),
                AutomationStepBuilders.presenceStep(presence: "online"),
            ],
            isBuiltIn: false
        )

        let encodedRoutines = AutomationStorageCodec.encodeCustomRoutines([routine])
        XCTAssertTrue(encodedRoutines.contains("\"schemaVersion\":1"))
        let decodedRoutines = AutomationStorageCodec.decodeCustomRoutines(encodedRoutines)
        XCTAssertEqual(decodedRoutines.count, 1)
        XCTAssertEqual(decodedRoutines[0].id, "custom_club")
        XCTAssertEqual(decodedRoutines[0].steps.count, 3)
        XCTAssertFalse(decodedRoutines[0].isBuiltIn)

        // Fail-closed on corrupt JSON or wrong schemaVersion.
        XCTAssertTrue(AutomationStorageCodec.decodeCustomRoutines("{not-json").isEmpty)
        XCTAssertTrue(
            AutomationStorageCodec.decodeCustomRoutines("{\"schemaVersion\":99,\"routines\":[]}").isEmpty
        )

        // Rules round-trip + Android wire-name compatibility.
        let rule = AutomationRule(
            id: "rule_home",
            name: "Home Sky",
            routineId: "custom_club",
            triggerType: .parcelEnter,
            matchValue: "Sanctuary",
            enabled: true,
            debounceMs: 4_000,
            cooldownMs: 90_000
        )
        let encodedRules = AutomationStorageCodec.encodeRules([rule])
        let decodedRules = AutomationStorageCodec.decodeRules(encodedRules)
        XCTAssertEqual(decodedRules, [rule])

        // Nil/blank returns nil so host can seed starter rules; corrupt JSON fails closed to [].
        XCTAssertNil(AutomationStorageCodec.decodeRules(nil))
        XCTAssertNil(AutomationStorageCodec.decodeRules("   "))
        XCTAssertEqual(AutomationStorageCodec.decodeRules("corrupt"), [])

        // Android BATTERY_SAVER wire compatibility.
        let androidJson = """
        {"schemaVersion":1,"rules":[{"id":"r1","name":"Saver","routineId":"builtin_battery_saver","triggerType":"BATTERY_SAVER","enabled":true}]}
        """
        let androidDecoded = AutomationStorageCodec.decodeRules(androidJson)
        XCTAssertEqual(androidDecoded?.first?.triggerType, .lowPowerMode)
    }

    func testPerAccountPersistenceIsolatesAccounts() throws {
        let suiteName = "linkpoint.test.automation.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AutomationPersistenceStore(defaults: defaults)
        let rA = QuickRoutine(
            id: "custom_a",
            name: "Account A Routine",
            summary: "Photo",
            icon: .photoCamera,
            steps: [AutomationStepBuilders.cameraStep(preset: "front")],
            isBuiltIn: false
        )
        store.saveCustomRoutines([rA], gridKey: "agni", accountName: "Alice Resident")
        store.saveRules([DefaultAutomationRules.thermalBatteryGuard], gridKey: "agni", accountName: "Alice Resident")

        XCTAssertEqual(store.loadCustomRoutines(gridKey: "agni", accountName: "Alice Resident").map(\.id), ["custom_a"])
        XCTAssertTrue(store.loadCustomRoutines(gridKey: "agni", accountName: "Bob Resident").isEmpty)
        XCTAssertEqual(store.loadRules(gridKey: "agni", accountName: "Alice Resident")?.count, 1)
        XCTAssertNil(store.loadRules(gridKey: "agni", accountName: "Bob Resident"))
    }

    // MARK: - 9. Async single-flight execution

    func testSingleFlightExecutionCompletesStepsSequentially() async {
        var executedTools: [String] = []
        let engine = AutomationRuleEngine(
            rulesProvider: { [] },
            routinesProvider: { BuiltInRoutines.all },
            stepExecutor: { step in
                executedTools.append(step.toolName)
                return AutomationStepExecutionResult(isError: false, message: "OK")
            }
        )

        let routine = QuickRoutine(
            id: "custom_seq",
            name: "Sequential Test",
            summary: "Two steps",
            icon: .tune,
            steps: [
                AutomationStepBuilders.cameraStep(preset: "front"),
                AutomationStepBuilders.presenceStep(presence: "online"),
            ],
            isBuiltIn: false
        )

        let completedStatus = await engine.runRoutineAndWait(routine)
        XCTAssertFalse(completedStatus.isRunning)
        if case .completed(let routineId, _, let stepsExecuted, _, _) = completedStatus {
            XCTAssertEqual(routineId, "custom_seq")
            XCTAssertEqual(stepsExecuted, 2)
        } else {
            XCTFail("Expected .completed status, got \(completedStatus)")
        }
        XCTAssertEqual(executedTools, ["set_camera_preset", "send_social_message"])
    }

    func testCancelledRoutineResumingDoesNotClobberNewRoutineStatus() async {
        var stepAContinuation: CheckedContinuation<AutomationStepExecutionResult, Never>?
        let routineA = QuickRoutine(
            id: "routine_a",
            name: "Routine A",
            summary: "Slow step",
            icon: .tune,
            steps: [AutomationStepBuilders.cameraStep(preset: "front")],
            isBuiltIn: false
        )
        let routineB = QuickRoutine(
            id: "routine_b",
            name: "Routine B",
            summary: "Fast step",
            icon: .tune,
            steps: [AutomationStepBuilders.presenceStep(presence: "online")],
            isBuiltIn: false
        )

        let engine = AutomationRuleEngine(
            rulesProvider: { [] },
            routinesProvider: { [routineA, routineB] },
            stepExecutor: { step in
                if step.toolName == "set_camera_preset" {
                    return await withCheckedContinuation { continuation in
                        stepAContinuation = continuation
                    }
                }
                return AutomationStepExecutionResult(isError: false, message: "OK")
            }
        )

        XCTAssertTrue(engine.startRoutine(routineA))
        for _ in 0 ..< 10 where stepAContinuation == nil {
            await Task.yield()
        }
        XCTAssertNotNil(stepAContinuation)

        engine.stopActiveRoutine(reason: "User stopped A")
        XCTAssertFalse(engine.routineStatus.isRunning)

        let statusB = await engine.runRoutineAndWait(routineB)
        if case .completed(let routineId, _, let stepsExecuted, _, _) = statusB {
            XCTAssertEqual(routineId, "routine_b")
            XCTAssertEqual(stepsExecuted, 1)
        } else {
            XCTFail("Expected routine B .completed status, got \(statusB)")
        }

        // Now resume cancelled routine A; it must not overwrite routine B's status.
        stepAContinuation?.resume(returning: AutomationStepExecutionResult(isError: false, message: "Late A"))
        await Task.yield()

        if case .completed(let routineId, _, let stepsExecuted, _, _) = engine.routineStatus {
            XCTAssertEqual(routineId, "routine_b")
            XCTAssertEqual(stepsExecuted, 1)
        } else {
            XCTFail("Expected routine B status to remain intact, got \(engine.routineStatus)")
        }
    }

    func testFiringRuleWhileRoutineRunningPreservesUndoSnapshotAndBanner() async {
        var stepContinuation: CheckedContinuation<AutomationStepExecutionResult, Never>?
        let routine1 = QuickRoutine(
            id: "routine_1",
            name: "Routine 1",
            summary: "First",
            icon: .tune,
            steps: [AutomationStepBuilders.cameraStep(preset: "front")],
            isBuiltIn: false
        )
        let routine2 = QuickRoutine(
            id: "routine_2",
            name: "Routine 2",
            summary: "Second",
            icon: .tune,
            steps: [AutomationStepBuilders.presenceStep(presence: "away")],
            isBuiltIn: false
        )
        let rule1 = AutomationRule(
            id: "rule_1",
            name: "Rule 1",
            routineId: "routine_1",
            triggerType: .lowPowerMode,
            enabled: true,
            debounceMs: 0,
            cooldownMs: 0
        )
        let rule2 = AutomationRule(
            id: "rule_2",
            name: "Rule 2",
            routineId: "routine_2",
            triggerType: .thermalThrottle,
            enabled: true,
            debounceMs: 0,
            cooldownMs: 0
        )

        var captureCount = 0
        let engine = AutomationRuleEngine(
            rulesProvider: { [rule1, rule2] },
            routinesProvider: { [routine1, routine2] },
            stepExecutor: { _ in
                await withCheckedContinuation { continuation in
                    stepContinuation = continuation
                }
            },
            captureUndoProvider: {
                captureCount += 1
                return AutomationUndoSnapshot(drawDistance: captureCount == 1 ? 128 : 64)
            }
        )

        engine.onContextChanged(AutomationContextSnapshot())
        engine.onContextChanged(AutomationContextSnapshot(lowPowerModeActive: true))
        for _ in 0 ..< 10 where stepContinuation == nil {
            await Task.yield()
        }
        XCTAssertNotNil(stepContinuation)

        XCTAssertTrue(engine.routineStatus.isRunning)
        XCTAssertEqual(engine.lastUndoSnapshot?.drawDistance, 128)
        XCTAssertEqual(engine.bannerState?.ruleName, "Rule 1")
        XCTAssertEqual(engine.bannerState?.isRunning, true)

        // Fire rule 2 while routine 1 is still running: must not clobber undo snapshot or banner.
        engine.onContextChanged(
            AutomationContextSnapshot(lowPowerModeActive: true, thermalThrottlingActive: true)
        )

        XCTAssertEqual(captureCount, 1)
        XCTAssertEqual(engine.lastUndoSnapshot?.drawDistance, 128)
        XCTAssertEqual(engine.bannerState?.ruleName, "Rule 1")
        XCTAssertEqual(engine.bannerState?.isRunning, true)

        stepContinuation?.resume(returning: AutomationStepExecutionResult(isError: false, message: "OK"))
        await Task.yield()
    }

    func testResetForAccountChangeClearsTransientState() {
        var scheduledActions: [() -> Void] = []
        let bgRule = AutomationRule(
            id: "rule_bg",
            name: "Background Rule",
            routineId: BuiltInRoutines.stealthAway.id,
            triggerType: .appBackground,
            enabled: true,
            debounceMs: 5_000,
            cooldownMs: 60_000
        )
        let powerRule = AutomationRule(
            id: "rule_power",
            name: "Power Rule",
            routineId: BuiltInRoutines.batterySaver.id,
            triggerType: .lowPowerMode,
            enabled: true,
            debounceMs: 5_000,
            cooldownMs: 60_000
        )
        let engine = AutomationRuleEngine(
            rulesProvider: { [bgRule, powerRule] },
            routinesProvider: { BuiltInRoutines.all },
            captureUndoProvider: { AutomationUndoSnapshot(drawDistance: 96) },
            clockMs: { 10_000 },
            debounceScheduler: { _, action in
                scheduledActions.append(action)
                return AutomationCancellable {}
            }
        )

        engine.onContextChanged(AutomationContextSnapshot(appInForeground: true))
        engine.onContextChanged(AutomationContextSnapshot(appInForeground: false))
        XCTAssertEqual(engine.pendingDebounceCount, 1)

        // Fire bgRule immediately to populate cooldown, undo snapshot, banner, and events.
        scheduledActions.first?()
        XCTAssertNotNil(engine.lastUndoSnapshot)
        XCTAssertNotNil(engine.bannerState)
        XCTAssertFalse(engine.events.isEmpty)

        // Schedule a pending debounce for powerRule while bgRule is on cooldown.
        engine.onContextChanged(
            AutomationContextSnapshot(lowPowerModeActive: true, appInForeground: false)
        )
        XCTAssertEqual(engine.pendingDebounceCount, 1)

        engine.resetForAccountChange()
        XCTAssertEqual(engine.pendingDebounceCount, 0)
        XCTAssertFalse(engine.routineStatus.isRunning)
        XCTAssertEqual(engine.routineStatus, QuickRoutineStatus.idle)
        XCTAssertNil(engine.lastUndoSnapshot)
        XCTAssertNil(engine.bannerState)
        XCTAssertTrue(engine.events.isEmpty)

        // Cooldown for bgRule was cleared, so a new transition at the same timestamp schedules again.
        engine.onContextChanged(AutomationContextSnapshot(appInForeground: true))
        engine.onContextChanged(AutomationContextSnapshot(appInForeground: false))
        XCTAssertEqual(engine.pendingDebounceCount, 1)
    }

    // MARK: - 10. Routine step reorder and delete helpers

    func testMoveStepHandlesBoundariesAdjacentSwapsAndUnknownIDs() {
        let stepA = QuickRoutineStep(id: "step_a", label: "EEP: Midday", toolName: AutomationStepKind.eepEnvironment.toolName)
        let stepB = QuickRoutineStep(id: "step_b", label: "Camera: Front", toolName: AutomationStepKind.camera.toolName)
        let stepC = QuickRoutineStep(id: "step_c", label: "Presence: Away", toolName: AutomationStepKind.presence.toolName)
        let steps = [stepA, stepB, stepC]

        // Moving the first step up is a no-op.
        XCTAssertEqual(
            AutomationStepBuilders.moveStep(steps, id: "step_a", delta: -1).map(\.id),
            ["step_a", "step_b", "step_c"]
        )

        // Moving the last step down is a no-op.
        XCTAssertEqual(
            AutomationStepBuilders.moveStep(steps, id: "step_c", delta: 1).map(\.id),
            ["step_a", "step_b", "step_c"]
        )

        // Swapping adjacent steps up and down.
        XCTAssertEqual(
            AutomationStepBuilders.moveStep(steps, id: "step_b", delta: -1).map(\.id),
            ["step_b", "step_a", "step_c"]
        )
        XCTAssertEqual(
            AutomationStepBuilders.moveStep(steps, id: "step_b", delta: 1).map(\.id),
            ["step_a", "step_c", "step_b"]
        )

        // Large deltas clamp safely to the ends of the array.
        XCTAssertEqual(
            AutomationStepBuilders.moveStep(steps, id: "step_a", delta: 10).map(\.id),
            ["step_b", "step_c", "step_a"]
        )
        XCTAssertEqual(
            AutomationStepBuilders.moveStep(steps, id: "step_c", delta: -10).map(\.id),
            ["step_c", "step_a", "step_b"]
        )

        // Unknown IDs and empty lists are ignored.
        XCTAssertEqual(
            AutomationStepBuilders.moveStep(steps, id: "missing", delta: 1).map(\.id),
            ["step_a", "step_b", "step_c"]
        )
        XCTAssertTrue(AutomationStepBuilders.moveStep([], id: "step_a", delta: 1).isEmpty)
    }

    func testDeleteStepRemovesMatchingIDAndIgnoresUnknownIDs() {
        let stepA = QuickRoutineStep(id: "step_a", label: "EEP: Midday", toolName: AutomationStepKind.eepEnvironment.toolName)
        let stepB = QuickRoutineStep(id: "step_b", label: "Camera: Front", toolName: AutomationStepKind.camera.toolName)
        let steps = [stepA, stepB]

        // Unknown ID leaves steps unchanged.
        XCTAssertEqual(
            AutomationStepBuilders.deleteStep(steps, id: "missing").map(\.id),
            ["step_a", "step_b"]
        )

        // Deleting by ID removes only the matching step.
        let afterFirstDelete = AutomationStepBuilders.deleteStep(steps, id: "step_a")
        XCTAssertEqual(afterFirstDelete.map(\.id), ["step_b"])

        // Deleting the final remaining step empties the list.
        let afterFinalDelete = AutomationStepBuilders.deleteStep(afterFirstDelete, id: "step_b")
        XCTAssertTrue(afterFinalDelete.isEmpty)
    }
}

final class RoutineBuilderNamePolicyTests: XCTestCase {
    func testBlankNameUsesLocalizedDefault() {
        XCTAssertEqual(
            RoutineBuilderNamePolicy.resolvedName(
                "  ", defaultName: "Benutzerdefinierte Routine"
            ),
            "Benutzerdefinierte Routine"
        )
        XCTAssertEqual(
            RoutineBuilderNamePolicy.resolvedName(
                "", defaultName: "Custom Routine"
            ),
            "Custom Routine"
        )
    }

    func testNamedRoutineKeepsTrimmedName() {
        XCTAssertEqual(
            RoutineBuilderNamePolicy.resolvedName(
                "  Morning  ", defaultName: "Custom Routine"
            ),
            "Morning"
        )
    }

    func testBrokenDefaultDegradesToEnglish() {
        for broken in ["", "  ",
                       "automation_custom_routine_default_name",
                       "Custom %1$@"] {
            XCTAssertEqual(
                RoutineBuilderNamePolicy.resolvedName(
                    "", defaultName: broken
                ),
                "Custom Routine"
            )
        }
    }

    func testSaveNeedsOnlySteps() {
        XCTAssertFalse(
            RoutineBuilderNamePolicy.canSave(stepCount: 0)
        )
        XCTAssertTrue(
            RoutineBuilderNamePolicy.canSave(stepCount: 1)
        )
    }
}

final class QuickRoutineStatusLabelsTests: XCTestCase {
    func testEnglishDefaultsAndCancelledMapping() {
        let labels = QuickRoutineStatusLabels.english
        XCTAssertEqual(
            labels.cancelledReason("Stopped by user"),
            "Stopped by user"
        )
        XCTAssertEqual(
            labels.cancelledReason(
                "Halted by Emergency Kill Switch"
            ),
            "Halted by Emergency Kill Switch"
        )
        XCTAssertEqual(
            labels.cancelledReason("Region changed"),
            "Region changed"
        )
        XCTAssertEqual(labels.triggerSourceUri, "URI link")
        XCTAssertEqual(labels.triggerSourceNfc, "NFC tag")
    }

    func testBlockedMessageBothWordings() {
        let labels = QuickRoutineStatusLabels.english
        for english in [
            "Blocked: Quick Routines cannot execute "
                + "world-building or restricted tool 'rez'.",
            "Blocked: Quick Routines cannot execute "
                + "restricted or build tool 'rez'.",
        ] {
            XCTAssertEqual(
                labels.failedMessage(
                    errorMessage: english,
                    failedToolName: "rez"
                ),
                "Blocked: Quick Routines cannot execute "
                    + "world-building or restricted tool "
                    + "'rez'."
            )
        }
        XCTAssertEqual(
            labels.failedMessage(
                errorMessage: "Network down",
                failedToolName: "rez"
            ),
            "Network down"
        )
    }

    func testResolveDegradesBrokenCatalog() {
        let labels = QuickRoutineStatusLabels.resolve {
            _ in "%1$@"
        }
        XCTAssertEqual(
            labels, QuickRoutineStatusLabels.english
        )
        let blank = QuickRoutineStatusLabels.resolve {
            _ in "  "
        }
        XCTAssertEqual(
            blank, QuickRoutineStatusLabels.english
        )
    }

    func testCustomTriggerAndCompletedPlural() {
        let labels = QuickRoutineStatusLabels.english
        XCTAssertEqual(
            labels.customTriggerSourceLabel("  Door  "),
            "Door"
        )
        XCTAssertEqual(
            labels.customTriggerSourceLabel(" "),
            "URI link"
        )
        XCTAssertEqual(
            labels.completedSummary(
                routineName: "Morning", stepsExecuted: 1,
                locale: Locale(identifier: "en")
            ),
            "Morning complete (1 step)"
        )
        XCTAssertEqual(
            labels.completedSummary(
                routineName: "Morning", stepsExecuted: 3,
                locale: Locale(identifier: "en")
            ),
            "Morning complete (3 steps)"
        )
        XCTAssertEqual(
            labels.completedSummary(
                routineName: "Morning", stepsExecuted: 3,
                locale: Locale(identifier: "de")
            ),
            "Morning abgeschlossen (3 Schritte)"
        )
    }
}
