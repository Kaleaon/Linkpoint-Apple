import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
private final class MockBackgroundTaskDriver: BackgroundTaskDriver {
    struct BegunTask {
        let token: BackgroundTaskToken
        let name: String?
        let expirationHandler: (@MainActor () -> Void)?
    }

    var nextTokenValue = 1
    var shouldReturnInvalid = false
    private(set) var begunTasks: [BegunTask] = []
    private(set) var endedTokens: [BackgroundTaskToken] = []

    func beginBackgroundTask(
        withName name: String?,
        expirationHandler handler: (@MainActor () -> Void)?
    ) -> BackgroundTaskToken {
        if shouldReturnInvalid {
            return .invalid
        }
        let token = BackgroundTaskToken(rawValue: nextTokenValue)
        nextTokenValue += 1
        begunTasks.append(BegunTask(token: token, name: name, expirationHandler: handler))
        return token
    }

    func endBackgroundTask(_ token: BackgroundTaskToken) {
        endedTokens.append(token)
    }

    func expireLastTask() {
        begunTasks.last?.expirationHandler?()
    }
}

final class AppLifecycleCoordinatorTests: XCTestCase {
    // MARK: - Background diagnostics flush & expiration

    @MainActor
    func testBackgroundBeginsTaskAwaitsFlushAndEndsTaskOnCompletion() async {
        let driver = MockBackgroundTaskDriver()
        var breadcrumbs: [(String, String)] = []
        let flushStarted = expectation(description: "flush started")
        let flushCanFinish = AsyncGate()

        let coordinator = AppLifecycleCoordinator(
            backgroundTaskDriver: driver,
            shouldAutoUpload: { true },
            recordBreadcrumb: { category, message in
                breadcrumbs.append((category, message))
            },
            flushDiagnostics: {
                flushStarted.fulfill()
                await flushCanFinish.wait()
                return 2
            }
        )

        coordinator.handleScenePhase(.background)

        XCTAssertEqual(driver.begunTasks.count, 1)
        XCTAssertEqual(driver.begunTasks[0].name, AppLifecycleCoordinator.backgroundFlushTaskName)
        XCTAssertEqual(coordinator.activeBackgroundTask, driver.begunTasks[0].token)
        XCTAssertTrue(coordinator.isBackgroundFlushInFlight)
        XCTAssertTrue(driver.endedTokens.isEmpty)
        XCTAssertTrue(breadcrumbs.contains { $0.0 == "lifecycle" && $0.1.contains("background") })

        await fulfillment(of: [flushStarted], timeout: 2.0)
        // Still running until the flush completes.
        XCTAssertTrue(driver.endedTokens.isEmpty)

        await flushCanFinish.signal()

        // Allow the MainActor completion hop to end the background task.
        await waitUntil { !coordinator.isBackgroundFlushInFlight && !driver.endedTokens.isEmpty }

        XCTAssertEqual(driver.endedTokens, [driver.begunTasks[0].token])
        XCTAssertEqual(coordinator.activeBackgroundTask, .invalid)
        XCTAssertFalse(coordinator.isBackgroundFlushInFlight)
    }

    @MainActor
    func testBackgroundExpirationCancelsInFlightFlushAndEndsTaskImmediately() async {
        let driver = MockBackgroundTaskDriver()
        let flushStarted = expectation(description: "flush started")
        let flushObservedCancellation = expectation(description: "flush observed cancellation")

        let coordinator = AppLifecycleCoordinator(
            backgroundTaskDriver: driver,
            shouldAutoUpload: { true },
            recordBreadcrumb: { _, _ in },
            flushDiagnostics: {
                flushStarted.fulfill()
                do {
                    try await Task.sleep(nanoseconds: 30_000_000_000)
                } catch {
                    if Task.isCancelled {
                        flushObservedCancellation.fulfill()
                    }
                }
                return 0
            }
        )

        coordinator.handleScenePhase(.background)
        await fulfillment(of: [flushStarted], timeout: 2.0)

        XCTAssertEqual(driver.begunTasks.count, 1)
        let token = driver.begunTasks[0].token
        XCTAssertTrue(driver.endedTokens.isEmpty)

        // Expiration handler must cancel the flush and end the task synchronously.
        driver.expireLastTask()

        XCTAssertEqual(driver.endedTokens, [token])
        XCTAssertEqual(coordinator.activeBackgroundTask, .invalid)
        XCTAssertFalse(coordinator.isBackgroundFlushInFlight)

        await fulfillment(of: [flushObservedCancellation], timeout: 2.0)

        // Ensure the cancelled task unwinding does NOT double-end the token.
        await Task.yield()
        XCTAssertEqual(driver.endedTokens, [token])
    }

    @MainActor
    func testBackgroundSkipsTaskWhenAutoUploadIsDisabled() async {
        let driver = MockBackgroundTaskDriver()
        let flushCounter = AsyncCounter()
        var breadcrumbs: [(String, String)] = []

        let coordinator = AppLifecycleCoordinator(
            backgroundTaskDriver: driver,
            shouldAutoUpload: { false },
            recordBreadcrumb: { category, message in
                breadcrumbs.append((category, message))
            },
            flushDiagnostics: {
                await flushCounter.increment()
                return 0
            }
        )

        coordinator.handleScenePhase(.background)

        XCTAssertTrue(driver.begunTasks.isEmpty)
        XCTAssertTrue(driver.endedTokens.isEmpty)
        XCTAssertEqual(coordinator.activeBackgroundTask, .invalid)
        XCTAssertFalse(coordinator.isBackgroundFlushInFlight)
        let flushCalls = await flushCounter.value
        XCTAssertEqual(flushCalls, 0)
        XCTAssertTrue(breadcrumbs.contains { $0.0 == "lifecycle" && $0.1.contains("background") })
    }

    // MARK: - Foreground reconciliation & auto-upload gating

    @MainActor
    func testActiveCancelsLingeringBackgroundTaskAndReconcilesDisconnectedSession() async {
        let driver = MockBackgroundTaskDriver()
        let flushStarted = expectation(description: "flush started")
        let flushCancelled = expectation(description: "flush cancelled on active")
        var sessionStatus: LifecycleSessionStatus = .disconnected
        var disconnectNotices: [String] = []
        var stillConnectedRefreshCount = 0
        var foregroundFlushCount = 0

        let coordinator = AppLifecycleCoordinator(
            backgroundTaskDriver: driver,
            shouldAutoUpload: { true },
            recordBreadcrumb: { _, _ in },
            flushDiagnostics: {
                flushStarted.fulfill()
                do {
                    try await Task.sleep(nanoseconds: 30_000_000_000)
                } catch {
                    if Task.isCancelled {
                        flushCancelled.fulfill()
                    }
                }
                return 0
            },
            checkSessionStatus: { sessionStatus },
            onSessionDisconnected: { message in
                disconnectNotices.append(message)
                sessionStatus = .none
            },
            onSessionStillConnected: {
                stillConnectedRefreshCount += 1
            },
            onForegroundAutoUpload: {
                foregroundFlushCount += 1
            }
        )

        coordinator.handleScenePhase(.background)
        await fulfillment(of: [flushStarted], timeout: 2.0)
        let bgToken = driver.begunTasks[0].token

        coordinator.handleScenePhase(.active)

        XCTAssertEqual(driver.endedTokens, [bgToken])
        XCTAssertEqual(coordinator.activeBackgroundTask, .invalid)
        XCTAssertEqual(disconnectNotices, [AppLifecycleCoordinator.suspendedDisconnectMessage])
        XCTAssertEqual(stillConnectedRefreshCount, 0)
        XCTAssertEqual(foregroundFlushCount, 1)

        await fulfillment(of: [flushCancelled], timeout: 2.0)
    }

    @MainActor
    func testActiveRefreshesLiveSessionWhenStillConnected() {
        let driver = MockBackgroundTaskDriver()
        var disconnectCount = 0
        var refreshCount = 0

        let coordinator = AppLifecycleCoordinator(
            backgroundTaskDriver: driver,
            shouldAutoUpload: { false },
            recordBreadcrumb: { _, _ in },
            checkSessionStatus: { .connected },
            onSessionDisconnected: { _ in disconnectCount += 1 },
            onSessionStillConnected: { refreshCount += 1 }
        )

        coordinator.handleScenePhase(.active)

        XCTAssertEqual(disconnectCount, 0)
        XCTAssertEqual(refreshCount, 1)
    }

    @MainActor
    func testActiveTriggersForegroundAutoUploadOnlyWhenEnabledAndNotInTestHarness() {
        let driver = MockBackgroundTaskDriver()
        var autoUploadAllowed = false
        var foregroundFlushCount = 0

        let coordinator = AppLifecycleCoordinator(
            backgroundTaskDriver: driver,
            shouldAutoUpload: { autoUploadAllowed },
            recordBreadcrumb: { _, _ in },
            onForegroundAutoUpload: { foregroundFlushCount += 1 }
        )

        // Disabled -> must not flush.
        coordinator.handleScenePhase(.active)
        XCTAssertEqual(foregroundFlushCount, 0)

        // Enabled -> flushes once per `.active` transition.
        autoUploadAllowed = true
        coordinator.handleScenePhase(.active)
        XCTAssertEqual(foregroundFlushCount, 1)

        // Default production predicate suppresses uploads inside XCTest harness.
        XCTAssertTrue(AutoBugReporter.isTestHarness)
        XCTAssertFalse(AutoBugReporter.shouldAutoUpload())

        var defaultPredicateFlushCount = 0
        let defaultCoordinator = AppLifecycleCoordinator(
            backgroundTaskDriver: driver,
            onForegroundAutoUpload: { defaultPredicateFlushCount += 1 }
        )
        defaultCoordinator.handleScenePhase(.active)
        XCTAssertEqual(defaultPredicateFlushCount, 0)
    }

    @MainActor
    func testInactiveRecordsBreadcrumbWithoutTeardownOrBackgroundTask() {
        let driver = MockBackgroundTaskDriver()
        var breadcrumbs: [(String, String)] = []
        var disconnectCount = 0
        var refreshCount = 0
        var foregroundFlushCount = 0

        let coordinator = AppLifecycleCoordinator(
            backgroundTaskDriver: driver,
            shouldAutoUpload: { true },
            recordBreadcrumb: { category, message in
                breadcrumbs.append((category, message))
            },
            checkSessionStatus: { .disconnected },
            onSessionDisconnected: { _ in disconnectCount += 1 },
            onSessionStillConnected: { refreshCount += 1 },
            onForegroundAutoUpload: { foregroundFlushCount += 1 }
        )

        coordinator.handleScenePhase(.inactive)

        XCTAssertEqual(coordinator.lastPhase, .inactive)
        XCTAssertTrue(driver.begunTasks.isEmpty)
        XCTAssertEqual(disconnectCount, 0)
        XCTAssertEqual(refreshCount, 0)
        XCTAssertEqual(foregroundFlushCount, 0)
        XCTAssertTrue(breadcrumbs.contains { $0.0 == "lifecycle" && $0.1.contains("inactive") })
    }

    // MARK: - App-Host Integration (Xcode Linkpoint.app Host)

    #if !canImport(LinkpointCore) && canImport(UIKit)
        @MainActor
        func testSessionBridgeClearLiveSessionStateAndResolvedInfoPlistMetadata() {
            let info = Bundle.main.infoDictionary ?? [:]
            XCTAssertEqual(info["CFBundleIdentifier"] as? String, "app.linkpoint.viewer")
            XCTAssertEqual(info["CFBundleShortVersionString"] as? String, "2.0.0")
            XCTAssertEqual(info["CFBundleVersion"] as? String, "1")

            let localNetworkDesc = info["NSLocalNetworkUsageDescription"] as? String ?? ""
            XCTAssertFalse(localNetworkDesc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            let micDesc = info["NSMicrophoneUsageDescription"] as? String ?? ""
            XCTAssertFalse(micDesc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            let backgroundModes = info["UIBackgroundModes"] as? [String] ?? []
            XCTAssertEqual(backgroundModes, ["audio"])
            XCTAssertFalse(backgroundModes.contains("voip"))

            let bridge = SessionBridge()
            bridge.clearLiveSessionState(nextState: .failed(message: AppLifecycleCoordinator.suspendedDisconnectMessage))
            XCTAssertEqual(
                bridge.state,
                .failed(message: AppLifecycleCoordinator.suspendedDisconnectMessage)
            )
            bridge.clearLiveSessionState(nextState: .idle)
            XCTAssertEqual(bridge.state, .idle)
        }
    #endif

    // MARK: - Helpers

    @MainActor
    private func waitUntil(
        timeoutSeconds: TimeInterval = 2.0,
        condition: @MainActor () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while !condition() && Date() < deadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}

private actor AsyncCounter {
    private(set) var value: Int = 0

    func increment() {
        value += 1
    }
}

private actor AsyncGate {
    private var signaled = false
    private var continuations: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if signaled { return }
        await withCheckedContinuation { continuation in
            continuations.append(continuation)
        }
    }

    func signal() {
        signaled = true
        let pending = continuations
        continuations.removeAll()
        for continuation in pending {
            continuation.resume()
        }
    }
}
