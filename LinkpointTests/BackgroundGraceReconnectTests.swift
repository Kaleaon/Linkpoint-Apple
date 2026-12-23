import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BackgroundGraceReconnectTests: XCTestCase {
    typealias P = BackgroundGraceReconnectPolicy

    func testConstantsAndLocalizationKeys() {
        XCTAssertEqual(P.backgroundTaskName, "app.linkpoint.viewer.session-keepalive")
        XCTAssertEqual(P.udpSilenceTimeoutSeconds, 60.0)
        XCTAssertGreaterThanOrEqual(P.minTouchTargetPt, 44.0)
        XCTAssertEqual(P.retryReconnectionKey, "offlinegrid.retry_reconnection")
        XCTAssertEqual(P.reconnectGridKey, "settings.reconnect_grid")
        XCTAssertEqual(P.disconnectedNoResponseKey, "session.disconnected.no_response")
        XCTAssertEqual(P.disconnectedBySimulatorKey, "session.disconnected.by_simulator")
    }

    func testBriefAppSwitchStartsAndEndsBackgroundTaskCleanly() {
        var tracker = P.BackgroundTaskTracker()
        let t0 = Date(timeIntervalSince1970: 1_000)

        // Not connected -> no background task requested.
        XCTAssertFalse(tracker.prepareForBackground(isConnected: false, now: t0))
        XCTAssertFalse(tracker.hasActiveTask)

        // Connected -> background task requested and tracked.
        XCTAssertTrue(tracker.prepareForBackground(isConnected: true, now: t0))
        XCTAssertNil(tracker.recordStartedTask(id: 42))
        XCTAssertTrue(tracker.hasActiveTask)

        // Return within 25 s grace window -> ends task cleanly, stays connected.
        let t1 = t0.addingTimeInterval(20)
        let snapshot = tracker.handleBecomeActive(now: t1)
        XCTAssertEqual(snapshot.taskIdToEnd, 42)
        XCTAssertEqual(snapshot.elapsedBackgroundSeconds ?? -1, 20, accuracy: 0.001)
        XCTAssertFalse(snapshot.didExpire)
        XCTAssertFalse(tracker.hasActiveTask)

        // Second becomeActive is a safe no-op (no double-end).
        let second = tracker.handleBecomeActive(now: t1.addingTimeInterval(1))
        XCTAssertNil(second.taskIdToEnd)
        XCTAssertNil(second.elapsedBackgroundSeconds)

        let decision = P.evaluateForegroundHealth(
            coreIsConnected: true,
            elapsedBackgroundSeconds: snapshot.elapsedBackgroundSeconds,
            didExpire: snapshot.didExpire
        )
        XCTAssertEqual(decision, .stayConnectedAndRefresh(scheduleWatchdogRecheck: true))
    }

    func testExpirationHandlerEndsTaskOnceAndExtendedSuspensionDisconnects() {
        var tracker = P.BackgroundTaskTracker()
        let t0 = Date(timeIntervalSince1970: 2_000)

        XCTAssertTrue(tracker.prepareForBackground(isConnected: true, now: t0))
        XCTAssertNil(tracker.recordStartedTask(id: 99))

        // OS expires the grace window.
        XCTAssertEqual(tracker.handleExpiration(), 99)
        XCTAssertFalse(tracker.hasActiveTask)
        // Repeated expiration never double-ends.
        XCTAssertNil(tracker.handleExpiration())

        // User returns after 90 s (beyond 60 s UDP silence timeout).
        let snapshot = tracker.handleBecomeActive(now: t0.addingTimeInterval(90))
        XCTAssertNil(snapshot.taskIdToEnd)
        XCTAssertEqual(snapshot.elapsedBackgroundSeconds ?? -1, 90, accuracy: 0.001)
        XCTAssertTrue(snapshot.didExpire)

        // Even if core state has not yet ticked, 90 s >= 60 s silence timeout triggers recovery.
        let decision = P.evaluateForegroundHealth(
            coreIsConnected: true,
            elapsedBackgroundSeconds: snapshot.elapsedBackgroundSeconds,
            didExpire: snapshot.didExpire
        )
        XCTAssertEqual(decision, .transitionToDisconnected(reasonKey: P.disconnectedNoResponseKey))
    }

    func testCoreDisconnectedOnForegroundTriggersRecovery() {
        let decision = P.evaluateForegroundHealth(
            coreIsConnected: false,
            elapsedBackgroundSeconds: 10,
            didExpire: false
        )
        XCTAssertEqual(decision, .transitionToDisconnected(reasonKey: P.disconnectedBySimulatorKey))

        let expiredDecision = P.evaluateForegroundHealth(
            coreIsConnected: false,
            elapsedBackgroundSeconds: 75,
            didExpire: true
        )
        XCTAssertEqual(expiredDecision, .transitionToDisconnected(reasonKey: P.disconnectedNoResponseKey))
    }

    func testDoubleStartNeverLeaksPreviousTaskIdentifier() {
        var tracker = P.BackgroundTaskTracker()
        let t0 = Date(timeIntervalSince1970: 3_000)

        XCTAssertTrue(tracker.prepareForBackground(isConnected: true, now: t0))
        XCTAssertNil(tracker.recordStartedTask(id: 7))
        // If another start arrives before end, the prior id is returned for cleanup.
        XCTAssertEqual(tracker.recordStartedTask(id: 8), 7)
        XCTAssertEqual(tracker.activeTaskId, 8)
        XCTAssertEqual(tracker.resetForLogoutOrTermination(), 8)
        XCTAssertFalse(tracker.hasActiveTask)
    }

    func testInvalidTaskIdentifierMarksExpiredWithoutLeaking() {
        var tracker = P.BackgroundTaskTracker()
        let t0 = Date(timeIntervalSince1970: 4_000)

        XCTAssertTrue(tracker.prepareForBackground(isConnected: true, now: t0))
        XCTAssertNil(tracker.recordStartedTask(id: P.invalidTaskIdentifier))
        XCTAssertFalse(tracker.hasActiveTask)
        XCTAssertTrue(tracker.didExpire)
    }

    func testInMemoryReconnectContextClearsPasswordOnlyOnFatalAuthFailure() {
        var context: P.InMemoryReconnectContext? = P.InMemoryReconnectContext(
            gridKey: "agni",
            avatarName: "Jane Resident",
            startLocation: "last",
            password: "secret-in-ram-only"
        )
        XCTAssertTrue(context?.hasPassword ?? false)

        // Transient grid/network error keeps in-memory password for one-tap retry.
        let transient = P.handleReconnectFailure(
            code: "login_failed",
            mfaRequired: false,
            message: "Grid temporarily unavailable",
            context: &context
        )
        XCTAssertFalse(transient.clearedPassword)
        XCTAssertFalse(transient.needsPassword)
        XCTAssertFalse(transient.needsMfa)
        XCTAssertTrue(context?.hasPassword ?? false)

        // MFA challenge keeps in-memory password and requests MFA code.
        let mfa = P.handleReconnectFailure(
            code: "mfa_required",
            mfaRequired: true,
            message: "Enter your authenticator code",
            context: &context
        )
        XCTAssertFalse(mfa.clearedPassword)
        XCTAssertFalse(mfa.needsPassword)
        XCTAssertTrue(mfa.needsMfa)
        XCTAssertTrue(context?.hasPassword ?? false)

        // Fatal auth failure immediately clears the in-memory password.
        let fatal = P.handleReconnectFailure(
            code: "bad_credentials",
            mfaRequired: false,
            message: "Invalid username or password",
            context: &context
        )
        XCTAssertTrue(fatal.clearedPassword)
        XCTAssertTrue(fatal.needsPassword)
        XCTAssertFalse(fatal.needsMfa)
        XCTAssertFalse(context?.hasPassword ?? true)
    }

    func testKeepaliveScheduleTargetMirrorsAndroidBackoff() {
        typealias CS = BackgroundSessionPolicy.ConnectionState
        func target(
            _ state: CS, paused: Bool = false, online: Bool = true,
            phase: P.AutoReconnectPhase = .idle,
            foreground: Bool = false, stopped: Bool = false
        ) -> P.KeepaliveScheduleTarget? {
            P.resolveScheduleTarget(
                stopped: stopped, connectionState: state,
                agentPaused: paused, online: online,
                autoReconnectPhase: phase, inForeground: foreground
            )
        }
        // Scheduled backoff arms even disconnected + unpaused.
        XCTAssertEqual(
            target(.disconnected, phase: .scheduled(delayMs: 2_000)),
            P.KeepaliveScheduleTarget(
                mode: .reconnectBackoff, delayMs: 2_000
            )
        )
        XCTAssertEqual(
            target(.disconnected, phase: .scheduled(delayMs: -5))?.delayMs, 0
        )
        // Backoff wins over keepalive.
        XCTAssertEqual(
            target(.connected, paused: true,
                   phase: .scheduled(delayMs: 4_000))?.mode,
            .reconnectBackoff
        )
        // Paused connected/reconnecting holds the 25 s interval.
        XCTAssertEqual(
            target(.connected, paused: true),
            P.KeepaliveScheduleTarget(mode: .keepalive, delayMs: 25_000)
        )
        XCTAssertEqual(target(.reconnecting, paused: true)?.mode, .keepalive)
        XCTAssertNil(target(.connected))
        // Non-scheduled phases never arm a backoff deadline.
        for phase in [P.AutoReconnectPhase.idle, .waitingForNetwork,
                      .attempting, .exhausted] {
            XCTAssertNil(target(.disconnected, phase: phase))
        }
        // Foreground / offline / logout / stopped cancel all.
        XCTAssertNil(target(.disconnected,
                            phase: .scheduled(delayMs: 2_000),
                            foreground: true))
        XCTAssertNil(target(.connected, paused: true, online: false))
        XCTAssertNil(target(.loggingOut,
                            phase: .scheduled(delayMs: 2_000)))
        XCTAssertNil(target(.connected, paused: true, stopped: true))
    }

    func testKeepaliveSyncActionArmRescheduleKeepCancel() {
        let backoff2 = P.KeepaliveScheduleTarget(
            mode: .reconnectBackoff, delayMs: 2_000
        )
        let backoff4 = P.KeepaliveScheduleTarget(
            mode: .reconnectBackoff, delayMs: 4_000
        )
        let keepalive25 = P.KeepaliveScheduleTarget(
            mode: .keepalive, delayMs: 25_000
        )
        let backoff25 = P.KeepaliveScheduleTarget(
            mode: .reconnectBackoff, delayMs: 25_000
        )
        XCTAssertEqual(
            P.keepaliveSyncAction(
                current: nil, next: backoff2, heartbeatActive: false
            ),
            .arm(backoff2)
        )
        XCTAssertEqual(
            P.keepaliveSyncAction(
                current: backoff2, next: backoff2, heartbeatActive: false
            ),
            .keep
        )
        XCTAssertEqual(
            P.keepaliveSyncAction(
                current: backoff2, next: backoff4, heartbeatActive: false
            ),
            .reschedule(backoff4)
        )
        // Mode change reschedules even at an equal delay.
        XCTAssertEqual(
            P.keepaliveSyncAction(
                current: backoff25, next: keepalive25,
                heartbeatActive: false
            ),
            .reschedule(keepalive25)
        )
        XCTAssertEqual(
            P.keepaliveSyncAction(
                current: backoff2, next: nil, heartbeatActive: false
            ),
            .cancel
        )
        XCTAssertEqual(
            P.keepaliveSyncAction(
                current: nil, next: nil, heartbeatActive: false
            ),
            .none
        )
        // Active heartbeat blocks arm/reschedule, not cancel.
        XCTAssertEqual(
            P.keepaliveSyncAction(
                current: backoff2, next: backoff4, heartbeatActive: true
            ),
            .keep
        )
        XCTAssertEqual(
            P.keepaliveSyncAction(
                current: backoff2, next: nil, heartbeatActive: true
            ),
            .cancel
        )
    }

    func testImmediateBackgroundPauseOnAutoReconnect() {
        XCTAssertTrue(P.immediateBackgroundPause(
            inForeground: false, isAutoReconnect: true,
            reconnectSnapshotActive: false
        ))
        XCTAssertTrue(P.immediateBackgroundPause(
            inForeground: false, isAutoReconnect: false,
            reconnectSnapshotActive: true
        ))
        XCTAssertFalse(P.immediateBackgroundPause(
            inForeground: true, isAutoReconnect: true,
            reconnectSnapshotActive: true
        ))
        XCTAssertFalse(P.immediateBackgroundPause(
            inForeground: false, isAutoReconnect: false,
            reconnectSnapshotActive: false
        ))
    }
}
