// XCTest mirror of BackgroundSessionVectors.py (cycle 426,
// STAGED). Apple proof pending — no Xcode on this VM.
import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BackgroundSessionPolicyTests: XCTestCase {
    typealias P = BackgroundSessionPolicy

    func testDefaultsExact() {
        let s = P.Settings()
        XCTAssertTrue(s.autoReconnect)
        XCTAssertTrue(s.notifyImGroup)
        XCTAssertFalse(s.notifyLocalChat)
        XCTAssertTrue(s.keepConnection)
        XCTAssertEqual(P.toggleRows.count, 3)
        XCTAssertEqual(P.maxAutoReloginAttempts, 10)
        XCTAssertEqual(P.autoReloginDelayMs, 3_000)
        XCTAssertEqual(P.reloginStartLocation, "last")
    }

    func testRetainedClearedOnLogoutAndAltSwitch() {
        var r = P.RetainedLogin()
        r.recordLogin(gridKey: "agni", name: "Resident", secret: "pw")
        r.wasConnected = true
        XCTAssertEqual(r.effectiveSecret(savedPassword: "saved"), "pw")
        r.clearForLogoutOrAltSwitch()
        XCTAssertFalse(r.userWantsConnected)
        XCTAssertEqual(r.secret, "")
        XCTAssertEqual(r.effectiveSecret(savedPassword: "saved"), "saved")
    }

    func testReloginDecisionGates() {
        var r = P.RetainedLogin()
        r.recordLogin(gridKey: "agni", name: "Resident", secret: "pw")
        r.wasConnected = true
        let s = P.Settings()
        XCTAssertEqual(P.reloginDecision(
            retained: r, settings: s, jobAlreadyRunning: false,
            savedPassword: "", scene: .active
        ), .schedule)
        XCTAssertEqual(P.reloginDecision(
            retained: r, settings: s, jobAlreadyRunning: true,
            savedPassword: "", scene: .active
        ), .alreadyRunning)
        XCTAssertEqual(P.reloginDecision(
            retained: r, settings: s, jobAlreadyRunning: false,
            savedPassword: "", scene: .background
        ), .deferUntilActive)
        var off = P.Settings(); off.autoReconnect = false
        XCTAssertEqual(P.reloginDecision(
            retained: r, settings: off, jobAlreadyRunning: false,
            savedPassword: "", scene: .active
        ), .notEligible)
    }

    func testAttemptGatesAndGiveUp() {
        var r = P.RetainedLogin()
        r.recordLogin(gridKey: "agni", name: "Resident", secret: "pw")
        let s = P.Settings()
        XCTAssertEqual(P.attemptGate(
            attempt: 9, retained: r, settings: s,
            state: .disconnected, scene: .active
        ), .waitDelayThenLogin)
        XCTAssertEqual(P.attemptGate(
            attempt: 10, retained: r, settings: s,
            state: .disconnected, scene: .active
        ), .giveUp)
        XCTAssertEqual(P.afterDelayGate(
            retained: r, state: .reconnecting, scene: .active
        ),
        .stopNotDisconnected)
        XCTAssertEqual(P.resolveOutcome(
            state: .disconnected, needsMfa: true, loginFailed: false,
            waitedMs: 0, userWantsConnected: true
        ), .stopMfa)
        XCTAssertNil(P.resolveOutcome(
            state: .connecting, needsMfa: false, loginFailed: false,
            waitedMs: 1_000, userWantsConnected: true
        ))
    }

    func testNotificationMatrix() {
        let s = P.Settings()
        XCTAssertTrue(P.shouldNotify(
            kind: .im, outgoing: false, settings: s, scene: .background
        ))
        XCTAssertTrue(P.shouldNotify(
            kind: .objectIm, outgoing: false, settings: s, scene: .background
        ))
        XCTAssertFalse(P.shouldNotify(
            kind: .local, outgoing: false, settings: s, scene: .background
        ))
        XCTAssertFalse(P.shouldNotify(
            kind: .system, outgoing: false, settings: s, scene: .background
        ))
        XCTAssertFalse(P.shouldNotify(
            kind: .im, outgoing: true, settings: s, scene: .background
        ))
        XCTAssertFalse(P.shouldNotify(
            kind: .im, outgoing: false, settings: s, scene: .active
        ))
        XCTAssertFalse(P.shouldNotify(
            kind: .im, outgoing: false, settings: s, scene: .inactive
        ))
        XCTAssertTrue(P.shouldNotifyGroup(
            outgoing: false, settings: s, scene: .background
        ))
    }

    func testFreshnessSuppressesHistory() {
        var cf = P.ChatFreshness()
        XCTAssertEqual(cf.freshIDs([1, 2, 3]), [])
        XCTAssertEqual(cf.freshIDs([1, 2, 3, 4, 5]), [4, 5])
        XCTAssertEqual(cf.freshIDs([4, 5]), [])
        var gf = P.GroupFreshness()
        XCTAssertEqual(gf.freshIDs(byGroup: ["g1": [1, 2, 3, 4, 5]]), [:])
        XCTAssertEqual(
            gf.freshIDs(byGroup: ["g1": [1, 2, 3, 4, 5, 6, 7]]),
            ["g1": [6, 7]]
        )
        XCTAssertEqual(
            gf.freshIDs(byGroup: ["g1": [1, 2, 3, 4, 5, 6, 7]]), [:]
        )
    }

    // Android PR #382: first message of a newly active group and
    // messages past the 500-entry cap must notify; an empty
    // snapshot must not reset watermarks (Android clears them,
    // re-notifying re-emitted history — not copied).
    func testGroupFreshnessFirstMessagePastCapAndEmptyRetains() {
        var gf = P.GroupFreshness()
        XCTAssertEqual(gf.freshIDs(byGroup: [:]), [:])
        XCTAssertEqual(gf.freshIDs(byGroup: ["g1": [1]]), ["g1": [1]])
        XCTAssertEqual(
            gf.freshIDs(byGroup: ["g1": [1], "g2": [600]]),
            ["g2": [600]]
        )
        XCTAssertEqual(gf.freshIDs(byGroup: [:]), [:])
        XCTAssertEqual(
            gf.freshIDs(byGroup: ["g1": [1], "g2": [600]]), [:]
        )
        var capped = P.GroupFreshness()
        XCTAssertEqual(
            capped.freshIDs(byGroup: ["g": Array(1 ... 500).map(Int64.init)]),
            [:]
        )
        XCTAssertEqual(
            capped.freshIDs(byGroup: ["g": Array(2 ... 501).map(Int64.init)]),
            ["g": [501]]
        )
    }

    func testDoNotDisturbSuppressesChatAndGroup() {
        let s = P.Settings()
        XCTAssertFalse(P.shouldNotify(
            kind: .im, outgoing: false, settings: s,
            scene: .background, doNotDisturb: true
        ))
        XCTAssertFalse(P.shouldNotify(
            kind: .local, outgoing: false, settings: s,
            scene: .background, doNotDisturb: true
        ))
        XCTAssertFalse(P.shouldNotifyGroup(
            outgoing: false, settings: s, scene: .background,
            doNotDisturb: true
        ))
        XCTAssertTrue(P.shouldNotifyGroup(
            outgoing: false, settings: s, scene: .background,
            doNotDisturb: false
        ))
    }

    @MainActor
    func testDndSuppressesButAdvancesWatermarks() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        var posted: [BackgroundSessionNotificationPayload] = []
        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            postNotification: { posted.append($0) },
            currentConnectionState: { .connected },
            sleepMs: { _ in }
        )
        controller.handleSceneActivityChanged(.background)
        let history = [BackgroundSessionChatInput(
            id: 10, kind: .im, outgoing: false,
            fromName: "Bob", text: "Old", sessionKey: "sess-bob"
        )]
        let groupHistory: [String: [BackgroundSessionGroupInput]] = [
            "grp-1": [BackgroundSessionGroupInput(
                id: 20, groupID: "grp-1", outgoing: false,
                fromName: "Carol", text: "Old group"
            )],
        ]
        controller.evaluateIncomingMessages(
            chatEntries: history, groupEntriesByGroup: groupHistory,
            groupNames: ["grp-1": "Builders"]
        )
        XCTAssertTrue(posted.isEmpty)
        let fresh = history + [BackgroundSessionChatInput(
            id: 11, kind: .im, outgoing: false,
            fromName: "Bob", text: "During DND", sessionKey: "sess-bob"
        )]
        let freshGroup: [String: [BackgroundSessionGroupInput]] = [
            "grp-1": groupHistory["grp-1"]! + [BackgroundSessionGroupInput(
                id: 21, groupID: "grp-1", outgoing: false,
                fromName: "Carol", text: "Group during DND"
            )],
        ]
        controller.evaluateIncomingMessages(
            chatEntries: fresh, groupEntriesByGroup: freshGroup,
            groupNames: ["grp-1": "Builders"], doNotDisturb: true
        )
        XCTAssertTrue(posted.isEmpty)
        controller.evaluateIncomingMessages(
            chatEntries: fresh, groupEntriesByGroup: freshGroup,
            groupNames: ["grp-1": "Builders"], doNotDisturb: false
        )
        XCTAssertTrue(posted.isEmpty)
        let newerGroup: [String: [BackgroundSessionGroupInput]] = [
            "grp-1": freshGroup["grp-1"]! + [BackgroundSessionGroupInput(
                id: 22, groupID: "grp-1", outgoing: false,
                fromName: "Carol", text: "After DND"
            )],
        ]
        controller.evaluateIncomingMessages(
            chatEntries: fresh, groupEntriesByGroup: newerGroup,
            groupNames: ["grp-1": "Builders"], doNotDisturb: false
        )
        XCTAssertEqual(posted.count, 1)
        XCTAssertEqual(posted[0].body, "After DND")
        XCTAssertEqual(posted[0].threadIdentifier, "group_grp-1")
    }

    func testNotificationContentShaping() {
        let c = P.NotificationContent(
            title: "  ", text: String(repeating: "x", count: 500),
            rawID: 0xFFFF
        )
        XCTAssertEqual(c.title, "Linkpoint")
        XCTAssertEqual(c.body.count, 240)
        XCTAssertEqual(c.expandedBody.count, 500)
        XCTAssertEqual(c.requestID, 2000 + 0x3FF)
        XCTAssertEqual(P.groupTitle(groupName: nil, fromName: "Alice"),
                       "Group · Alice")
        XCTAssertEqual(P.groupTitle(groupName: "Builders", fromName: "Alice"),
                       "Builders · Alice")
    }

    func testBackgroundPromiseHonesty() {
        let s = P.Settings()
        XCTAssertEqual(P.backgroundPromise(scene: .active, settings: s),
                       .fullSession)
        XCTAssertEqual(P.backgroundPromise(scene: .background, settings: s),
                       .finiteGraceThenSuspend)
        var off = P.Settings(); off.keepConnection = false
        XCTAssertEqual(P.backgroundPromise(scene: .background, settings: off),
                       .suspendPromptly)
    }

    // MARK: - Preference persistence & lifecycle bridging tests (gap G-426-3)

    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suite = "app.linkpoint.tests.bg.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    func testSettingsStoreDefaultsAndPersistence() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        // Fresh UserDefaults resolves to exact BackgroundSessionPolicy defaults.
        let initial = BackgroundSessionSettingsStore.load(defaults: defaults)
        XCTAssertEqual(initial, P.Settings())
        XCTAssertTrue(initial.autoReconnect)
        XCTAssertTrue(initial.notifyImGroup)
        XCTAssertFalse(initial.notifyLocalChat)
        XCTAssertTrue(initial.keepConnection)

        // Persisting toggled values survives reload under exact keys.
        var updated = P.Settings()
        updated.autoReconnect = false
        updated.notifyImGroup = false
        updated.notifyLocalChat = true
        updated.keepConnection = false
        BackgroundSessionSettingsStore.save(updated, defaults: defaults)

        XCTAssertEqual(defaults.object(forKey: "auto_reconnect") as? Bool, false)
        XCTAssertEqual(defaults.object(forKey: "notify_im_group") as? Bool, false)
        XCTAssertEqual(defaults.object(forKey: "notify_local_chat") as? Bool, true)
        XCTAssertEqual(defaults.object(forKey: "keep_wifi_on") as? Bool, false)

        let reloaded = BackgroundSessionSettingsStore.load(defaults: defaults)
        XCTAssertEqual(reloaded, updated)
    }

    @MainActor
    func testBackgroundGraceTaskStartsOnceAndEndsCleanlyOnForegroundOrExpiration() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var beginCount = 0
        var endCount = 0
        var connectionState: P.ConnectionState = .connected

        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            beginBackgroundTask: {
                beginCount += 1
                return true
            },
            endBackgroundTask: {
                endCount += 1
            },
            currentConnectionState: { connectionState },
            sleepMs: { _ in }
        )

        // Entering .background while connected with keepConnection=true starts one task.
        controller.handleSceneActivityChanged(.background)
        XCTAssertEqual(beginCount, 1)
        XCTAssertEqual(endCount, 0)
        XCTAssertTrue(controller.backgroundTaskActive)

        // Duplicate .background callback does not leak a second task.
        controller.handleSceneActivityChanged(.background)
        XCTAssertEqual(beginCount, 1)

        // Returning to .active ends the task cleanly once.
        controller.handleSceneActivityChanged(.active)
        XCTAssertEqual(endCount, 1)
        XCTAssertFalse(controller.backgroundTaskActive)

        // Expiration handler also ends the task cleanly without double-ending.
        controller.handleSceneActivityChanged(.background)
        XCTAssertEqual(beginCount, 2)
        controller.handleBackgroundTaskExpired()
        controller.handleBackgroundTaskExpired()
        XCTAssertEqual(endCount, 2)
        XCTAssertFalse(controller.backgroundTaskActive)

        // Disabling keepConnection prevents starting a background task.
        var off = controller.settings
        off.keepConnection = false
        controller.updateSettings(off)
        controller.handleSceneActivityChanged(.background)
        XCTAssertEqual(beginCount, 2)
        XCTAssertFalse(controller.backgroundTaskActive)

        // Disconnected session does not start a background task even if keepConnection=true.
        var on = controller.settings
        on.keepConnection = true
        controller.updateSettings(on)
        connectionState = .disconnected
        controller.handleSceneActivityChanged(.background)
        XCTAssertEqual(beginCount, 2)
    }

    @MainActor
    func testIncomingMessagesNotifyOnlyInBackgroundAndSuppressHistory() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var posted: [BackgroundSessionNotificationPayload] = []
        var authRequests = 0

        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            postNotification: { posted.append($0) },
            requestNotificationAuth: { authRequests += 1 },
            currentConnectionState: { .connected },
            sleepMs: { _ in }
        )

        // Login with default notifyImGroup=true requests notification auth on demand.
        controller.recordConnectedLogin(gridKey: "agni", name: "Alice", secret: "pw")
        XCTAssertEqual(authRequests, 1)

        // First emission is history: seeds freshness, posts zero alerts even if backgrounded.
        controller.handleSceneActivityChanged(.background)
        let history = [
            BackgroundSessionChatInput(
                id: 10, kind: .im, outgoing: false,
                fromName: "Bob", text: "Old IM", sessionKey: "sess-bob"
            ),
        ]
        let groupHistory: [String: [BackgroundSessionGroupInput]] = [
            "grp-1": [
                BackgroundSessionGroupInput(
                    id: 20, groupID: "grp-1", outgoing: false,
                    fromName: "Carol", text: "Old group msg"
                ),
            ],
        ]
        controller.evaluateIncomingMessages(
            chatEntries: history,
            groupEntriesByGroup: groupHistory,
            groupNames: ["grp-1": "Builders"]
        )
        XCTAssertTrue(posted.isEmpty)

        // Second emission in .background: incoming IM + group post grouped alerts (240-char cap);
        // outgoing IM, system, and local (notifyLocalChat=false) post zero alerts.
        let longBody = String(repeating: "a", count: 350)
        let freshChat = history + [
            BackgroundSessionChatInput(
                id: 11, kind: .im, outgoing: false,
                fromName: "Bob", text: longBody, sessionKey: "sess-bob"
            ),
            BackgroundSessionChatInput(
                id: 12, kind: .im, outgoing: true,
                fromName: "Alice", text: "My reply", sessionKey: "sess-bob"
            ),
            BackgroundSessionChatInput(
                id: 13, kind: .local, outgoing: false,
                fromName: "Dave", text: "Nearby", sessionKey: nil
            ),
            BackgroundSessionChatInput(
                id: 14, kind: .system, outgoing: false,
                fromName: "System", text: "Region notice", sessionKey: nil
            ),
        ]
        let freshGroup: [String: [BackgroundSessionGroupInput]] = [
            "grp-1": groupHistory["grp-1"]! + [
                BackgroundSessionGroupInput(
                    id: 21, groupID: "grp-1", outgoing: false,
                    fromName: "Carol", text: "New group alert"
                ),
            ],
        ]
        controller.evaluateIncomingMessages(
            chatEntries: freshChat,
            groupEntriesByGroup: freshGroup,
            groupNames: ["grp-1": "Builders"]
        )

        XCTAssertEqual(posted.count, 2)
        XCTAssertEqual(posted[0].title, "Bob")
        XCTAssertEqual(posted[0].body.count, 240)
        XCTAssertEqual(posted[0].threadIdentifier, "im_sess-bob")
        XCTAssertEqual(posted[1].title, "Builders · Carol")
        XCTAssertEqual(posted[1].body, "New group alert")
        XCTAssertEqual(posted[1].threadIdentifier, "group_grp-1")

        // .inactive suppresses all notifications while still advancing watermarks.
        posted.removeAll()
        controller.handleSceneActivityChanged(.inactive)
        let inactiveChat = freshChat + [
            BackgroundSessionChatInput(
                id: 15, kind: .im, outgoing: false,
                fromName: "Bob", text: "During Control Center", sessionKey: "sess-bob"
            ),
        ]
        controller.evaluateIncomingMessages(
            chatEntries: inactiveChat,
            groupEntriesByGroup: freshGroup,
            groupNames: ["grp-1": "Builders"]
        )
        XCTAssertTrue(posted.isEmpty)

        // Enabling notifyLocalChat triggers auth request and allows local chat in .background.
        var nextSettings = controller.settings
        nextSettings.notifyLocalChat = true
        controller.updateSettings(nextSettings)
        XCTAssertEqual(authRequests, 2)

        controller.handleSceneActivityChanged(.background)
        let localChat = inactiveChat + [
            BackgroundSessionChatInput(
                id: 16, kind: .local, outgoing: false,
                fromName: "Dave", text: "Hello nearby", sessionKey: nil
            ),
        ]
        controller.evaluateIncomingMessages(
            chatEntries: localChat,
            groupEntriesByGroup: freshGroup,
            groupNames: ["grp-1": "Builders"]
        )
        XCTAssertEqual(posted.count, 1)
        XCTAssertEqual(posted[0].title, "Dave")
        XCTAssertEqual(posted[0].threadIdentifier, "local_chat")
    }

    @MainActor
    func testAutoReloginDefersInBackgroundAndSucceedsOnActiveAtLastLocation() async {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var connectionState: P.ConnectionState = .connected
        var loginFailed = false
        var reloginCalls: [(String, String, String, P.ReloginRequest)] = []
        var observedStatuses: [String] = []
        var sleepDurations: [Int64] = []

        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { connectionState },
            isNeedsMfa: { false },
            isLoginFailed: { loginFailed },
            performRelogin: { gridKey, name, secret, request in
                reloginCalls.append((gridKey, name, secret, request))
                if reloginCalls.count == 1 {
                    loginFailed = true
                    connectionState = .disconnected
                } else {
                    loginFailed = false
                    connectionState = .connected
                }
            },
            onReloginStateChanged: { active, status, _ in
                if active { observedStatuses.append(status) }
            },
            sleepMs: { ms in
                sleepDurations.append(ms)
            }
        )

        controller.recordConnectedLogin(gridKey: "agni", name: "Alice Resident", secret: "s3cr3t")
        // Verify password is never persisted to UserDefaults.
        let persistedValues = defaults.dictionaryRepresentation().values.compactMap { $0 as? String }
        XCTAssertFalse(persistedValues.contains("s3cr3t"))

        // Drop connection while in .background: relogin must defer and burn zero attempts.
        controller.handleSceneActivityChanged(.background)
        connectionState = .disconnected
        XCTAssertEqual(controller.evaluateReloginIfNeeded(), .deferUntilActive)
        XCTAssertTrue(reloginCalls.isEmpty)

        // Return to .active: schedules relogin with 3 s delay, "last" start, "Reconnecting…" status.
        controller.handleSceneActivityChanged(.active)
        await controller.waitForAutoReloginTask()

        XCTAssertEqual(reloginCalls.count, 2)
        XCTAssertEqual(reloginCalls[0].0, "agni")
        XCTAssertEqual(reloginCalls[0].1, "Alice Resident")
        XCTAssertEqual(reloginCalls[0].2, "s3cr3t")
        XCTAssertEqual(reloginCalls[0].3.start, "last")
        XCTAssertEqual(reloginCalls[0].3.mfaToken, "")
        XCTAssertTrue(observedStatuses.contains("Reconnecting…"))
        XCTAssertTrue(sleepDurations.contains(P.autoReloginDelayMs))
        XCTAssertFalse(controller.isAutoReconnecting)
    }

    @MainActor
    func testAutoReloginStopsImmediatelyOnMfaAndClearsOnLogout() async {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var connectionState: P.ConnectionState = .disconnected
        var needsMfa = false
        var reloginCount = 0

        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { connectionState },
            isNeedsMfa: { needsMfa },
            isLoginFailed: { false },
            performRelogin: { _, _, _, _ in
                reloginCount += 1
                needsMfa = true
            },
            sleepMs: { _ in }
        )

        controller.recordConnectedLogin(gridKey: "agni", name: "Alice", secret: "pw")
        connectionState = .disconnected
        controller.handleSceneActivityChanged(.active)
        await controller.waitForAutoReloginTask()

        // Stopped on the very first MFA demand instead of retrying 10 times.
        XCTAssertEqual(reloginCount, 1)
        XCTAssertFalse(controller.isAutoReconnecting)

        // Explicit logout / alt switch clears retained credentials and prevents relogin.
        controller.clearForLogoutOrAltSwitch()
        XCTAssertFalse(controller.retainedLogin.userWantsConnected)
        XCTAssertEqual(controller.retainedLogin.secret, "")
        XCTAssertEqual(controller.evaluateReloginIfNeeded(), .notEligible)
    }

    @MainActor
    func testForegroundDisconnectEdgeStartsInlineAutoReloginAtLastAndKeepsShellMounted() async {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SessionLifecycleStore(defaults: defaults)
        let session = ConnectedSession(
            agentId: "11111111-1111-1111-1111-111111111111",
            sessionId: "sess-1",
            displayName: "Alice Resident",
            regionName: "Sandbox"
        )
        store.updateState(.connected(session))

        var connectionState: P.ConnectionState = .connected
        var loginFailed = false
        var reloginCalls: [(String, String, String, P.ReloginRequest)] = []
        var observedAttempts: [Int] = []
        var shellEverUnmounted = false

        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { connectionState },
            isNeedsMfa: { false },
            isLoginFailed: { loginFailed },
            performRelogin: { gridKey, name, secret, request in
                reloginCalls.append((gridKey, name, secret, request))
                if store.activeShellSession == nil {
                    shellEverUnmounted = true
                }
                if reloginCalls.count == 1 {
                    loginFailed = true
                    connectionState = .disconnected
                } else {
                    loginFailed = false
                    connectionState = .connected
                    store.updateState(.connected(session))
                }
            },
            onDisconnectDetected: { reasonKey in
                connectionState = .disconnected
                store.updateState(.disconnected(DisconnectedSession(
                    session: session,
                    reasonKey: reasonKey,
                    isReconnecting: false,
                    needsPassword: false,
                    needsMfa: false,
                    errorMessage: nil
                )))
            },
            onReloginStateChanged: { active, status, attempt in
                store.applyReloginState(active: active, statusText: status, attempt: attempt)
                if store.activeShellSession == nil {
                    shellEverUnmounted = true
                }
                if active && attempt > 0 {
                    observedAttempts.append(attempt)
                }
            },
            sleepMs: { _ in }
        )

        controller.recordConnectedLogin(gridKey: "agni", name: "Alice Resident", secret: "ram-only-secret")
        let decision = controller.handleDisconnectEdge(
            reasonKey: BackgroundGraceReconnectPolicy.disconnectedBySimulatorKey
        )
        XCTAssertEqual(decision, .schedule)
        await controller.waitForAutoReloginTask()

        XCTAssertFalse(shellEverUnmounted)
        XCTAssertEqual(store.activeShellSession, session)
        XCTAssertEqual(reloginCalls.count, 2)
        XCTAssertEqual(reloginCalls[0].3.start, "last")
        XCTAssertEqual(reloginCalls[0].3.mfaToken, "")
        XCTAssertEqual(observedAttempts, [1, 2])
        XCTAssertEqual(store.state, .connected(session))
        XCTAssertFalse(controller.isAutoReconnecting)
    }

    @MainActor
    func testPostSuspensionExpiredForegroundReturnEvaluatesHealthFirstAndStartsAutoRelogin() async {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var currentTime = Date(timeIntervalSince1970: 10_000)
        var beginCount = 0
        var endCount = 0
        var connectionState: P.ConnectionState = .connected
        var events: [String] = []

        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            now: { currentTime },
            beginBackgroundTask: {
                beginCount += 1
                return true
            },
            endBackgroundTask: {
                endCount += 1
            },
            currentConnectionState: { connectionState },
            performRelogin: { _, _, _, request in
                events.append("relogin:\(request.start)")
                connectionState = .connected
            },
            onDisconnectDetected: { reasonKey in
                events.append("disconnect:\(reasonKey)")
                connectionState = .disconnected
            },
            sleepMs: { _ in }
        )

        controller.recordConnectedLogin(gridKey: "agni", name: "Alice Resident", secret: "pw")
        controller.handleSceneActivityChanged(.background)
        XCTAssertEqual(beginCount, 1)
        XCTAssertEqual(endCount, 0)

        // OS expires the grace window and 75 seconds pass (>= 60 s UDP silence timeout).
        controller.handleBackgroundTaskExpired()
        XCTAssertEqual(endCount, 1)
        currentTime = currentTime.addingTimeInterval(75)

        // Return to .active: health evaluation runs BEFORE handleSceneActivityChanged(.active).
        let healthDecision = controller.evaluateForegroundHealthAndReconnect(
            isSessionConnected: true,
            coreIsConnected: true
        )
        XCTAssertEqual(
            healthDecision,
            .transitionToDisconnected(reasonKey: BackgroundGraceReconnectPolicy.disconnectedNoResponseKey)
        )
        await controller.waitForAutoReloginTask()

        XCTAssertEqual(
            events,
            [
                "disconnect:\(BackgroundGraceReconnectPolicy.disconnectedNoResponseKey)",
                "relogin:last",
            ]
        )
        XCTAssertEqual(beginCount, 1)
        XCTAssertEqual(endCount, 1)
    }

    @MainActor
    func testDisablingAutoReconnectCancelsActiveLoopAndFallsBackToManualBanner() async {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SessionLifecycleStore(defaults: defaults)
        let session = ConnectedSession(
            agentId: "22222222-2222-2222-2222-222222222222",
            sessionId: "sess-2",
            displayName: "Bob Resident",
            regionName: "Main"
        )
        store.updateState(.disconnected(DisconnectedSession(
            session: session,
            reasonKey: BackgroundGraceReconnectPolicy.disconnectedBySimulatorKey,
            isReconnecting: false,
            needsPassword: false,
            needsMfa: false,
            errorMessage: nil
        )))

        var reloginCalls = 0
        var controllerRef: BackgroundSessionLifecycleController?
        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { .disconnected },
            performRelogin: { _, _, _, _ in
                reloginCalls += 1
            },
            onReloginStateChanged: { active, status, attempt in
                store.applyReloginState(active: active, statusText: status, attempt: attempt)
            },
            sleepMs: { _ in
                if let ctrl = controllerRef {
                    var updated = ctrl.settings
                    updated.autoReconnect = false
                    ctrl.updateSettings(updated)
                }
                await Task.yield()
            }
        )
        controllerRef = controller

        controller.recordConnectedLogin(gridKey: "agni", name: "Bob Resident", secret: "pw")
        XCTAssertEqual(controller.evaluateReloginIfNeeded(), .schedule)
        await controller.waitForAutoReloginTask()

        XCTAssertEqual(reloginCalls, 0)
        XCTAssertFalse(controller.isAutoReconnecting)
        XCTAssertEqual(store.activeShellSession, session)
        if case .disconnected(let disconnected) = store.state {
            XCTAssertFalse(disconnected.isAutoReconnecting)
            XCTAssertEqual(disconnected.reconnectingAttempt, 0)
        } else {
            XCTFail("Expected state to remain .disconnected with mounted shell")
        }
    }

    @MainActor
    func testFatalAuthFailureStopsAutoReloginImmediatelyAndClearsInMemoryCredentials() async {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var fatalAuth = false
        var reloginCount = 0
        var controllerRef: BackgroundSessionLifecycleController?

        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { .disconnected },
            isNeedsMfa: { false },
            isLoginFailed: { fatalAuth },
            isFatalAuthFailure: { fatalAuth },
            performRelogin: { _, _, _, _ in
                reloginCount += 1
                fatalAuth = BackgroundGraceReconnectPolicy.isFatalAuthFailure(code: "bad_credentials")
                controllerRef?.handleFatalAuthFailure()
            },
            sleepMs: { _ in }
        )
        controllerRef = controller

        controller.recordConnectedLogin(gridKey: "agni", name: "Alice", secret: "wrong-pw")
        XCTAssertEqual(controller.evaluateReloginIfNeeded(), .schedule)
        await controller.waitForAutoReloginTask()

        XCTAssertEqual(reloginCount, 1)
        XCTAssertFalse(controller.isAutoReconnecting)
        XCTAssertFalse(controller.retainedLogin.userWantsConnected)
        XCTAssertEqual(controller.retainedLogin.secret, "")
        XCTAssertEqual(controller.evaluateReloginIfNeeded(), .notEligible)
    }

    @MainActor
    func testExhaustingTenAttemptsCallsOnReloginGaveUpAndKeepsShellMountedInManualMode() async {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SessionLifecycleStore(defaults: defaults)
        let session = ConnectedSession(
            agentId: "33333333-3333-3333-3333-333333333333",
            sessionId: "sess-3",
            displayName: "Carol Resident",
            regionName: "Ahern"
        )
        store.updateState(.disconnected(DisconnectedSession(
            session: session,
            reasonKey: BackgroundGraceReconnectPolicy.disconnectedNoResponseKey,
            isReconnecting: false,
            needsPassword: false,
            needsMfa: false,
            errorMessage: nil
        )))

        var reloginCount = 0
        var gaveUpCount = 0
        var recordedAttempts: [Int] = []

        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { .disconnected },
            isNeedsMfa: { false },
            isLoginFailed: { true },
            performRelogin: { _, _, _, _ in
                reloginCount += 1
            },
            onReloginStateChanged: { active, status, attempt in
                store.applyReloginState(active: active, statusText: status, attempt: attempt)
                if active && attempt > 0 {
                    recordedAttempts.append(attempt)
                }
            },
            onReloginGaveUp: {
                gaveUpCount += 1
            },
            sleepMs: { _ in }
        )

        controller.recordConnectedLogin(gridKey: "agni", name: "Carol Resident", secret: "pw")
        XCTAssertEqual(controller.evaluateReloginIfNeeded(), .schedule)
        await controller.waitForAutoReloginTask()

        XCTAssertEqual(reloginCount, P.maxAutoReloginAttempts)
        XCTAssertEqual(recordedAttempts, Array(1 ... P.maxAutoReloginAttempts))
        XCTAssertEqual(gaveUpCount, 1)
        XCTAssertFalse(controller.isAutoReconnecting)
        XCTAssertEqual(store.activeShellSession, session)
        if case .disconnected(let disconnected) = store.state {
            XCTAssertFalse(disconnected.isAutoReconnecting)
            XCTAssertEqual(disconnected.reconnectingAttempt, 0)
        } else {
            XCTFail("Expected state to remain .disconnected after 10 attempts")
        }
    }

    @MainActor
    func testLeavingActiveDefersReloginWithoutBurningAttemptsAndResumesOnActive() async {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var connectionState: P.ConnectionState = .disconnected
        var reloginCount = 0
        var didMoveInactive = false
        var controllerRef: BackgroundSessionLifecycleController?

        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { connectionState },
            performRelogin: { _, _, _, _ in
                reloginCount += 1
                connectionState = .connected
            },
            sleepMs: { _ in
                if !didMoveInactive {
                    didMoveInactive = true
                    controllerRef?.handleSceneActivityChanged(.inactive)
                }
            }
        )
        controllerRef = controller

        controller.recordConnectedLogin(gridKey: "agni", name: "Dave Resident", secret: "pw")
        XCTAssertEqual(controller.evaluateReloginIfNeeded(), .schedule)
        await controller.waitForAutoReloginTask()

        // Left .active during the 3 s delay: zero login attempts burned.
        XCTAssertEqual(reloginCount, 0)
        XCTAssertFalse(controller.isAutoReconnecting)

        // Returning to .active resumes relogin and connects on the first attempt.
        controller.handleSceneActivityChanged(.active)
        await controller.waitForAutoReloginTask()

        XCTAssertEqual(reloginCount, 1)
        XCTAssertEqual(connectionState, .connected)
    }

    @MainActor
    func testAllowBackgroundGraceTaskFalseTracksElapsedTimeWithoutRequestingTask() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var currentTime = Date(timeIntervalSince1970: 5_000)
        var beginCount = 0

        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            now: { currentTime },
            beginBackgroundTask: {
                beginCount += 1
                return true
            },
            currentConnectionState: { .connected },
            sleepMs: { _ in }
        )

        controller.handleSceneActivityChanged(.background, allowBackgroundGraceTask: false)
        XCTAssertEqual(beginCount, 0)
        XCTAssertFalse(controller.backgroundTaskActive)

        currentTime = currentTime.addingTimeInterval(30)
        let snapshot = controller.consumeForegroundTransitionSnapshot()
        XCTAssertEqual(snapshot.elapsedBackgroundSeconds ?? -1, 30, accuracy: 0.001)
        XCTAssertFalse(snapshot.didExpire)
    }

    @MainActor
    func testAutoReloginRequestRespectsAccountSavePasswordPreference() async {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        var connectionState: P.ConnectionState = .disconnected
        var capturedRequests: [P.ReloginRequest] = []
        var savePrefEnabled = true

        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { connectionState },
            savePasswordPreference: { gridKey, name in
                XCTAssertEqual(gridKey, "agni")
                XCTAssertEqual(name, "Eve Resident")
                return savePrefEnabled
            },
            performRelogin: { _, _, _, request in
                capturedRequests.append(request)
                connectionState = .connected
            },
            sleepMs: { _ in }
        )

        controller.recordConnectedLogin(gridKey: "agni", name: "Eve Resident", secret: "pw")
        XCTAssertEqual(controller.evaluateReloginIfNeeded(), .schedule)
        await controller.waitForAutoReloginTask()

        XCTAssertEqual(capturedRequests.count, 1)
        XCTAssertEqual(capturedRequests[0].savePassword, true)

        connectionState = .disconnected
        savePrefEnabled = false
        XCTAssertEqual(controller.evaluateReloginIfNeeded(), .schedule)
        await controller.waitForAutoReloginTask()

        XCTAssertEqual(capturedRequests.count, 2)
        XCTAssertEqual(capturedRequests[1].savePassword, false)
    }

    // Session 1814: keepalive schedule wiring in the controller.
    @MainActor
    func testKeepaliveScheduleArmRescheduleKeepAndForegroundCancel() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { .connected },
            sleepMs: { _ in }
        )
        typealias G = BackgroundGraceReconnectPolicy
        let keepalive = G.KeepaliveScheduleTarget(
            mode: .keepalive, delayMs: 25_000
        )
        // Foreground sync never arms.
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(agentPaused: true), .none
        )
        XCTAssertNil(controller.keepaliveScheduleTarget)
        controller.handleSceneActivityChanged(.background)
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(agentPaused: true),
            .arm(keepalive)
        )
        XCTAssertEqual(controller.keepaliveScheduleTarget, keepalive)
        // Redundant sync keeps; backoff reschedules over keepalive.
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(agentPaused: true), .keep
        )
        let backoff = G.KeepaliveScheduleTarget(
            mode: .reconnectBackoff, delayMs: 4_000
        )
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(
                agentPaused: true,
                autoReconnectPhase: .scheduled(delayMs: 4_000)
            ),
            .reschedule(backoff)
        )
        // Heartbeat blocks reschedule; stored target is untouched.
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(
                agentPaused: true,
                autoReconnectPhase: .scheduled(delayMs: 8_000),
                heartbeatActive: true
            ),
            .keep
        )
        XCTAssertEqual(controller.keepaliveScheduleTarget, backoff)
        // Foreground return cancels automatically.
        controller.handleSceneActivityChanged(.active)
        XCTAssertNil(controller.keepaliveScheduleTarget)
    }

    @MainActor
    func testKeepaliveScheduleCancelledOnLogoutAndExpiry() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { .connected },
            sleepMs: { _ in }
        )
        controller.handleSceneActivityChanged(.background)
        _ = controller.syncKeepaliveSchedule(agentPaused: true)
        XCTAssertNotNil(controller.keepaliveScheduleTarget)
        controller.clearForLogoutOrAltSwitch()
        XCTAssertNil(controller.keepaliveScheduleTarget)
        _ = controller.syncKeepaliveSchedule(agentPaused: true)
        XCTAssertNotNil(controller.keepaliveScheduleTarget)
        controller.handleBackgroundTaskExpired()
        XCTAssertNil(controller.keepaliveScheduleTarget)
        // Eligibility loss cancels even during a heartbeat.
        _ = controller.syncKeepaliveSchedule(agentPaused: true)
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(
                agentPaused: true, online: false, heartbeatActive: true
            ),
            .cancel
        )
        XCTAssertNil(controller.keepaliveScheduleTarget)
    }

    // Mirror cycle 955: bridge feed sequence -- background entry
    // before the pause debounce (unpaused) arms nothing, the
    // AgentPause tick arms keepalive, going offline cancels, and
    // coming back online while still paused re-arms.
    @MainActor
    func testKeepaliveBridgeFeedSequence() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { .connected },
            sleepMs: { _ in }
        )
        typealias G = BackgroundGraceReconnectPolicy
        let keepalive = G.KeepaliveScheduleTarget(
            mode: .keepalive, delayMs: 25_000
        )
        controller.handleSceneActivityChanged(.background)
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(
                agentPaused: false, online: true
            ), .none
        )
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(
                agentPaused: true, online: true
            ),
            .arm(keepalive)
        )
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(
                agentPaused: true, online: false
            ), .cancel
        )
        XCTAssertNil(controller.keepaliveScheduleTarget)
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(
                agentPaused: true, online: true
            ),
            .arm(keepalive)
        )
        // Confirmed AgentResume (unpaused) drops the deadline.
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(
                agentPaused: false, online: true
            ), .cancel
        )
        XCTAssertNil(controller.keepaliveScheduleTarget)
    }

    // s1815: controller-tracked auto-reconnect phase feeds the
    // keepalive sync -- a scheduled backoff reschedules over
    // keepalive even unpaused, attempting falls back to
    // keepalive while paused, exhausted with no pause cancels.
    @MainActor
    func testAutoReconnectPhaseFeedsKeepaliveSchedule() {
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { .connected },
            sleepMs: { _ in }
        )
        typealias G = BackgroundGraceReconnectPolicy
        let keepalive = G.KeepaliveScheduleTarget(
            mode: .keepalive, delayMs: 25_000
        )
        let backoff = G.KeepaliveScheduleTarget(
            mode: .reconnectBackoff, delayMs: 3_000
        )
        controller.handleSceneActivityChanged(.background)
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(
                agentPaused: true, online: true
            ),
            .arm(keepalive)
        )
        controller.updateAutoReconnectPhase(.scheduled(delayMs: 3_000))
        XCTAssertEqual(controller.keepaliveScheduleTarget, backoff)
        controller.updateAutoReconnectPhase(.attempting)
        XCTAssertEqual(controller.keepaliveScheduleTarget, keepalive)
        // Unpaused: keepalive drops, scheduled backoff still arms.
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(
                agentPaused: false, online: true
            ), .cancel
        )
        controller.updateAutoReconnectPhase(.scheduled(delayMs: 3_000))
        XCTAssertEqual(controller.keepaliveScheduleTarget, backoff)
        controller.updateAutoReconnectPhase(.exhausted)
        XCTAssertNil(controller.keepaliveScheduleTarget)
        XCTAssertEqual(controller.autoReconnectPhase, .exhausted)
    }

    // s1817: heartbeat execution source -- budget clamp,
    // tracked flag blocks arm/reschedule mid-flush, nested
    // trigger coalesces, flag clears and re-sync arms after.
    @MainActor
    func testBackgroundHeartbeatExecutionSource() async {
        typealias G = BackgroundGraceReconnectPolicy
        XCTAssertEqual(G.heartbeatWorkBudgetMs(0), 1)
        XCTAssertEqual(G.heartbeatWorkBudgetMs(3_500), 3_500)
        XCTAssertEqual(G.heartbeatWorkBudgetMs(99_999), 4_999)
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { .connected },
            sleepMs: { _ in }
        )
        controller.handleSceneActivityChanged(.background)
        var nestedRan = true
        var syncDuring: G.KeepaliveSyncAction?
        let ran = await controller.executeBackgroundHeartbeat {
            XCTAssertTrue(controller.heartbeatActive)
            syncDuring = controller.syncKeepaliveSchedule(
                agentPaused: true, online: true
            )
            nestedRan = await controller
                .executeBackgroundHeartbeat {}
        }
        XCTAssertTrue(ran)
        XCTAssertFalse(nestedRan)
        XCTAssertEqual(syncDuring, .keep)
        XCTAssertFalse(controller.heartbeatActive)
        // Re-sync after the flush arms the owed keepalive.
        XCTAssertEqual(
            controller.keepaliveScheduleTarget,
            G.KeepaliveScheduleTarget(
                mode: .keepalive, delayMs: 25_000
            )
        )
    }

    // c957: tick driver -- armed keepalive target fires the
    // flush after its delay, consumes the target so completion
    // re-arms the next interval; a cancel during a heartbeat
    // (foreground return) blocks the completion re-sync.
    @MainActor
    func testKeepaliveTickDriverFiresFlushAndRearms() async {
        final class Counter {
            var sleeps: [Int64] = []
            var flushes = 0
        }
        let counter = Counter()
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { .connected },
            sleepMs: { ms in
                counter.sleeps.append(ms)
                if counter.sleeps.count > 1 {
                    try? await Task.sleep(for: .seconds(3_600))
                }
            },
            heartbeatFlush: { counter.flushes += 1 }
        )
        typealias G = BackgroundGraceReconnectPolicy
        let keepalive = G.KeepaliveScheduleTarget(
            mode: .keepalive, delayMs: 25_000
        )
        controller.handleSceneActivityChanged(.background)
        XCTAssertEqual(
            controller.syncKeepaliveSchedule(
                agentPaused: true, online: true
            ),
            .arm(keepalive)
        )
        for _ in 0 ..< 500
            where counter.flushes == 0 || counter.sleeps.count < 2 {
            await Task.yield()
        }
        XCTAssertEqual(counter.flushes, 1)
        XCTAssertEqual(counter.sleeps, [25_000, 25_000])
        XCTAssertEqual(controller.keepaliveScheduleTarget, keepalive)
        XCTAssertFalse(controller.heartbeatActive)
        // Foreground return cancels target and tick.
        controller.handleSceneActivityChanged(.active)
        XCTAssertNil(controller.keepaliveScheduleTarget)
        // Cancel mid-heartbeat: completion must not re-arm.
        controller.handleSceneActivityChanged(.background)
        _ = controller.syncKeepaliveSchedule(
            agentPaused: true, online: true
        )
        XCTAssertEqual(controller.keepaliveScheduleTarget, keepalive)
        let ran = await controller.executeBackgroundHeartbeat {
            controller.handleSceneActivityChanged(.active)
        }
        XCTAssertTrue(ran)
        XCTAssertFalse(controller.heartbeatActive)
        XCTAssertNil(controller.keepaliveScheduleTarget)
    }

    // c958: backoff wake -- a stale scheduled backoff with no
    // relogin loop running expires at its deadline, clears the
    // phase, and releases the target; cancelAutoRelogin clears
    // a scheduled phase immediately. No background login.
    @MainActor
    func testStaleBackoffWakeAndCancelClearPhase() async {
        final class Counter { var sleeps: [Int64] = [] }
        let counter = Counter()
        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = BackgroundSessionLifecycleController(
            defaults: defaults,
            currentConnectionState: { .connected },
            sleepMs: { ms in
                counter.sleeps.append(ms)
                if counter.sleeps.count > 1 {
                    try? await Task.sleep(for: .seconds(3_600))
                }
            }
        )
        typealias G = BackgroundGraceReconnectPolicy
        controller.handleSceneActivityChanged(.background)
        _ = controller.syncKeepaliveSchedule(
            agentPaused: false, online: true
        )
        XCTAssertNil(controller.keepaliveScheduleTarget)
        controller.updateAutoReconnectPhase(
            .scheduled(delayMs: 3_000)
        )
        XCTAssertEqual(
            controller.keepaliveScheduleTarget,
            G.KeepaliveScheduleTarget(
                mode: .reconnectBackoff, delayMs: 3_000
            )
        )
        for _ in 0 ..< 500
            where controller.autoReconnectPhase != .idle {
            await Task.yield()
        }
        XCTAssertEqual(controller.autoReconnectPhase, .idle)
        XCTAssertNil(controller.keepaliveScheduleTarget)
        XCTAssertEqual(counter.sleeps, [3_000])
        // Cancel clears a fresh scheduled phase at once; the
        // parked tick must not resurrect the target.
        controller.updateAutoReconnectPhase(
            .scheduled(delayMs: 3_000)
        )
        XCTAssertNotNil(controller.keepaliveScheduleTarget)
        controller.cancelAutoRelogin()
        XCTAssertEqual(controller.autoReconnectPhase, .idle)
        XCTAssertNil(controller.keepaliveScheduleTarget)
        controller.handleSceneActivityChanged(.active)
    }
}
