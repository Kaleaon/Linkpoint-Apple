// Linkpoint for iOS — dedicated scene lifecycle coordinator.
//
// Owns foreground/background transitions delegated from `SessionBridge.scenePhaseChanged(_:)`:
// - Requests bounded iOS background execution time via an injectable `BackgroundTaskDriver`
//   (backed by `UIApplication.shared` under `#if canImport(UIKit)`) to flush queued
//   diagnostic reports when automatic upload is enabled.
// - Cancels any in-flight flush and ends the background task immediately on expiration
//   or when returning to `.active`.
// - Reconciles the active session on `.active`, tearing down stale per-session state when
//   the underlying `ViewerSession` disconnected while suspended, or refreshing live session
//   state when still connected, and triggering an auto-upload flush when permitted.
//
// No `UIBackgroundModes` are claimed; this coordinator only uses standard finite
// `beginBackgroundTask` grace time and never blocks `@MainActor`.

import Foundation
#if canImport(SwiftUI)
    import SwiftUI
#endif
#if canImport(UIKit)
    import UIKit
#endif

/// Platform-neutral scene lifecycle phase handled by `AppLifecycleCoordinator`.
enum AppLifecyclePhase: Equatable {
    case active
    case inactive
    case background

    #if canImport(SwiftUI)
        init(_ phase: ScenePhase) {
            switch phase {
            case .active:
                self = .active
            case .inactive:
                self = .inactive
            case .background:
                self = .background
            @unknown default:
                self = .inactive
            }
        }
    #endif
}

/// Snapshot of the shell's session status inspected on foreground return.
enum LifecycleSessionStatus: Equatable {
    /// No active session is currently considered connected (e.g. login screen).
    case none
    /// The active session is still connected (or connecting/reconnecting).
    case connected
    /// The shell believed a session was connected, but the underlying session is now disconnected.
    case disconnected
}

/// Opaque token identifying a requested iOS background execution task.
struct BackgroundTaskToken: Hashable, Sendable {
    let rawValue: Int

    static let invalid = BackgroundTaskToken(rawValue: 0)
}

/// Injectable driver wrapping `UIApplication.shared` background task APIs so
/// lifecycle behavior can be unit-tested without UIKit.
@MainActor
protocol BackgroundTaskDriver: AnyObject {
    func beginBackgroundTask(
        withName name: String?,
        expirationHandler handler: (@MainActor () -> Void)?
    ) -> BackgroundTaskToken

    func endBackgroundTask(_ token: BackgroundTaskToken)
}

#if canImport(UIKit)
    /// Production `BackgroundTaskDriver` backed by `UIApplication.shared`.
    @MainActor
    final class UIApplicationBackgroundTaskDriver: BackgroundTaskDriver {
        func beginBackgroundTask(
            withName name: String?,
            expirationHandler handler: (@MainActor () -> Void)?
        ) -> BackgroundTaskToken {
            let identifier = UIApplication.shared.beginBackgroundTask(withName: name) {
                guard let handler else { return }
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        handler()
                    }
                } else {
                    DispatchQueue.main.sync {
                        MainActor.assumeIsolated {
                            handler()
                        }
                    }
                }
            }
            guard identifier != .invalid else {
                return .invalid
            }
            return BackgroundTaskToken(rawValue: identifier.rawValue)
        }

        func endBackgroundTask(_ token: BackgroundTaskToken) {
            guard token != .invalid else { return }
            UIApplication.shared.endBackgroundTask(
                UIBackgroundTaskIdentifier(rawValue: token.rawValue)
            )
        }
    }
#endif

/// Fallback `BackgroundTaskDriver` for non-UIKit platforms (e.g. macOS SwiftPM tests).
@MainActor
final class NoOpBackgroundTaskDriver: BackgroundTaskDriver {
    func beginBackgroundTask(
        withName name: String?,
        expirationHandler handler: (@MainActor () -> Void)?
    ) -> BackgroundTaskToken {
        _ = name
        _ = handler
        return .invalid
    }

    func endBackgroundTask(_ token: BackgroundTaskToken) {
        _ = token
    }
}

/// Coordinates iOS scene lifecycle transitions (`active`, `inactive`, `background`)
/// with bounded background diagnostics flushing and foreground session reconciliation.
@MainActor
final class AppLifecycleCoordinator {
    static let backgroundFlushTaskName = "app.linkpoint.viewer.diagnostics-flush"
    static let suspendedDisconnectMessage =
        "Your session disconnected while Linkpoint was in the background. Please sign in again."

    private let backgroundTaskDriver: BackgroundTaskDriver
    private let shouldAutoUpload: () -> Bool
    private let recordBreadcrumb: (String, String) -> Void
    private let flushDiagnostics: @Sendable () async -> Int
    private let checkSessionStatus: () -> LifecycleSessionStatus
    private let onSessionDisconnected: (String) -> Void
    private let onSessionStillConnected: () -> Void
    private let onForegroundAutoUpload: () -> Void

    private(set) var activeBackgroundTask: BackgroundTaskToken = .invalid
    private(set) var lastPhase: AppLifecyclePhase?
    private var backgroundFlushTask: Task<Void, Never>?

    init(
        backgroundTaskDriver: BackgroundTaskDriver? = nil,
        shouldAutoUpload: @escaping () -> Bool = { AutoBugReporter.shouldAutoUpload() },
        recordBreadcrumb: @escaping (String, String) -> Void = { category, message in
            AutoBugReporter.shared.recordBreadcrumb(category: category, message: message)
        },
        flushDiagnostics: @escaping @Sendable () async -> Int = {
            await DiagnosticsReporter.shared.flush()
        },
        checkSessionStatus: @escaping () -> LifecycleSessionStatus = { .none },
        onSessionDisconnected: @escaping (String) -> Void = { _ in },
        onSessionStillConnected: @escaping () -> Void = {},
        onForegroundAutoUpload: @escaping () -> Void = {}
    ) {
        if let backgroundTaskDriver {
            self.backgroundTaskDriver = backgroundTaskDriver
        } else {
            #if canImport(UIKit)
                self.backgroundTaskDriver = UIApplicationBackgroundTaskDriver()
            #else
                self.backgroundTaskDriver = NoOpBackgroundTaskDriver()
            #endif
        }
        self.shouldAutoUpload = shouldAutoUpload
        self.recordBreadcrumb = recordBreadcrumb
        self.flushDiagnostics = flushDiagnostics
        self.checkSessionStatus = checkSessionStatus
        self.onSessionDisconnected = onSessionDisconnected
        self.onSessionStillConnected = onSessionStillConnected
        self.onForegroundAutoUpload = onForegroundAutoUpload
    }

    deinit {
        backgroundFlushTask?.cancel()
    }

    /// True while a background diagnostics flush task is currently in flight.
    var isBackgroundFlushInFlight: Bool {
        backgroundFlushTask != nil
    }

    /// Handles a scene phase transition from `LinkpointApp` via `SessionBridge`.
    func handleScenePhase(_ phase: AppLifecyclePhase) {
        lastPhase = phase
        switch phase {
        case .active:
            handleDidBecomeActive()
        case .inactive:
            recordBreadcrumb("lifecycle", "Scene became inactive")
        case .background:
            handleDidEnterBackground()
        }
    }

    /// Cancels any in-flight background flush and ends the active background task token.
    func cancelBackgroundTask() {
        backgroundFlushTask?.cancel()
        backgroundFlushTask = nil
        endActiveBackgroundTaskIfNeeded()
    }

    private func handleDidBecomeActive() {
        recordBreadcrumb("lifecycle", "Scene became active")
        cancelBackgroundTask()

        switch checkSessionStatus() {
        case .disconnected:
            recordBreadcrumb("lifecycle", "Session disconnected while suspended; returning to login")
            onSessionDisconnected(Self.suspendedDisconnectMessage)
        case .connected:
            onSessionStillConnected()
        case .none:
            break
        }

        if shouldAutoUpload() {
            onForegroundAutoUpload()
        }
    }

    private func handleDidEnterBackground() {
        recordBreadcrumb("lifecycle", "Scene entered background")
        guard shouldAutoUpload() else { return }

        // Never leak a previous background task token if `.background` fires twice.
        cancelBackgroundTask()

        let token = backgroundTaskDriver.beginBackgroundTask(
            withName: Self.backgroundFlushTaskName
        ) { [weak self] in
            self?.handleBackgroundTaskExpiration()
        }
        guard token != .invalid else { return }
        activeBackgroundTask = token

        let flush = flushDiagnostics
        backgroundFlushTask = Task { [weak self] in
            _ = await flush()
            self?.finishBackgroundTask(expectedToken: token)
        }
    }

    private func handleBackgroundTaskExpiration() {
        recordBreadcrumb("lifecycle", "Background diagnostics flush expired")
        backgroundFlushTask?.cancel()
        backgroundFlushTask = nil
        endActiveBackgroundTaskIfNeeded()
    }

    private func finishBackgroundTask(expectedToken: BackgroundTaskToken) {
        guard activeBackgroundTask == expectedToken else { return }
        activeBackgroundTask = .invalid
        backgroundFlushTask = nil
        backgroundTaskDriver.endBackgroundTask(expectedToken)
    }

    private func endActiveBackgroundTaskIfNeeded() {
        let token = activeBackgroundTask
        guard token != .invalid else { return }
        activeBackgroundTask = .invalid
        backgroundTaskDriver.endBackgroundTask(token)
    }
}
