// Linkpoint for iOS — MCP bridge lifecycle policy
// (mirror cycle 436, STAGED behind the s896 execution-risk flag).
//
// Swift translation of Android PR80 merge
// ea44e0243807be709214bcf84a2a6652e1b7a803 "fix(mcp): handle
// Android 15+ FGS timeout and tighten McpBridgeService lifecycle"
// (7 files, +476/-28). Pure, testable policy core; landing wires it
// to the (not-yet-existing) iOS MCP bridge — iOS has no Mcp code and
// declares no UIBackgroundModes today, so this file claims none.
//
// iOS parameters (translation, never an Android copy):
// - No foreground service, no dataSync quota, no persistent
//   notification/kill-switch action: iOS gives a suspended app no
//   such surface and none is faked. The bridge runs only while the
//   single-window app is foregrounded (touch UI enable toggle),
//   plus a bounded UIApplication background-task assertion whose
//   expiry handler is the onTimeout analogue: tear down at once.
// - START_NOT_STICKY everywhere -> never auto-resurrect: relaunch
//   without an explicit user enable does not restart the bridge
//   (Android null-intent path), and the enabled preference is
//   cleared on timeout / task-removal / disable / start failure,
//   but NOT on the null-intent path (verbatim Android asymmetry).
// - stopWithTask=true -> scene disconnect / app termination tears
//   the bridge down and clears the preference.
// - Idle watchdog verbatim: 60 s checks, stop after 15 min idle
//   disconnected / 60 min idle connected, activity = every
//   processJsonRpc call (core McpLocalServer.lastActivityAtMs,
//   base-candidate; base is U-67 in flight and untouched).
// - Safe areas / entitlements / sandbox: no new entitlement, no
//   background mode, loopback/LAN binding stays behind the existing
//   user-facing scope + bearer-token policy from the MCP contract.

import Foundation

enum McpBridgeLifecycle {
    /// Idle stop while the viewer session is disconnected (15 min).
    static let idleDisconnectedTimeoutMs: Int64 = 15 * 60 * 1_000
    /// Idle stop while the viewer session is connected (60 min).
    static let idleConnectedTimeoutMs: Int64 = 60 * 60 * 1_000
    /// Watchdog evaluation interval (60 s, fixed delay).
    static let idleWatchdogCheckIntervalMs: Int64 = 60 * 1_000
    /// Android start-failure message when the session is uninitialised.
    static let uninitialisedMessage = "Viewer session is not initialized yet."
    static let startFailureFallback = "Could not start MCP server"
    static let foregroundStartFailureFallback =
        "Could not start MCP foreground service"
}

enum McpBridgeStatus: Equatable {
    case stopped
    case starting
    case running
    case failed(String)
}

/// Side effects the shell performs, in order. iOS names:
/// `endBackgroundAssertion` replaces Android's foreground-
/// notification removal; `requestStop` replaces stopSelf.
enum McpBridgeEffect: Equatable {
    case cancelIdleWatchdog
    case closeServerAndRelay
    case clearEnabledPreference
    case setStatusStopped
    case setStatusFailed(String)
    case endBackgroundAssertion
    case requestStop
    case startIdleWatchdog
    case triggerKillSwitch
    case updateKillSwitchNotice
}

/// Bounded start/stop state machine. Every stop path is idempotent:
/// repeating it re-emits the same teardown effects and never
/// resurrects the bridge; only an explicit enabled start does.
final class McpBridgeLifecyclePolicy {
    private(set) var status: McpBridgeStatus = .stopped
    /// Core lastActivityAtMs analogue: set at construction, reset on
    /// server start, refreshed by every JSON-RPC request — including
    /// unparseable ones (Android updates before parsing).
    private(set) var lastActivityAtMs: Int64
    private var serverRunning = false

    init(nowMs: Int64) {
        lastActivityAtMs = nowMs
    }

    /// Explicit start (Android onStartCommand, non-null intent).
    /// Restart is bounded: watchdog cancelled and any previous
    /// server/relay closed before the new start, every time.
    func start(enabled: Bool, sessionInitialised: Bool) -> [McpBridgeEffect] {
        guard enabled else { return shutdown(clearEnabledPref: true,
                                              updateStatusToStopped: true) }
        guard sessionInitialised else {
            status = .failed(McpBridgeLifecycle.uninitialisedMessage)
            return [.setStatusFailed(McpBridgeLifecycle.uninitialisedMessage),
                    .endBackgroundAssertion, .requestStop]
        }
        status = .starting
        return [.cancelIdleWatchdog, .closeServerAndRelay]
    }

    /// Server+relay up: activity clock resets, watchdog starts.
    func startSucceeded(nowMs: Int64) -> [McpBridgeEffect] {
        serverRunning = true
        lastActivityAtMs = nowMs
        status = .running
        return [.startIdleWatchdog]
    }

    /// Start threw: status Failed (not Stopped), preference cleared.
    func startFailed(message: String?) -> [McpBridgeEffect] {
        let text = message ?? McpBridgeLifecycle.startFailureFallback
        status = .failed(text)
        return [.setStatusFailed(text)] + shutdown(clearEnabledPref: true,
                                                   updateStatusToStopped: false)
    }

    /// Foreground-service start itself threw (ViewerHost analogue:
    /// the shell could not even begin the background assertion).
    func foregroundStartFailed(message: String?) -> [McpBridgeEffect] {
        let text = message ?? McpBridgeLifecycle.foregroundStartFailureFallback
        status = .failed(text)
        return [.clearEnabledPreference, .setStatusFailed(text)]
    }

    /// Kill switch: agent actions halt, bridge keeps running.
    func killSwitch() -> [McpBridgeEffect] {
        [.triggerKillSwitch, .updateKillSwitchNotice]
    }

    /// Relaunch with no explicit start (Android null intent):
    /// never resurrect, preference deliberately NOT cleared.
    func relaunchWithoutExplicitStart() -> [McpBridgeEffect] {
        shutdown(clearEnabledPref: false, updateStatusToStopped: true)
    }

    /// Background-assertion expiry (Android onTimeout, both the
    /// API 35 typed and API 34 fallback): stop immediately.
    func backgroundExpiry() -> [McpBridgeEffect] {
        shutdown(clearEnabledPref: true, updateStatusToStopped: true)
    }

    /// Scene disconnect / termination (Android onTaskRemoved +
    /// stopWithTask): same clean teardown, preference cleared.
    func taskRemoved() -> [McpBridgeEffect] {
        shutdown(clearEnabledPref: true, updateStatusToStopped: true)
    }

    /// Every JSON-RPC request counts as activity, parse or not.
    func noteJsonRpcActivity(nowMs: Int64) {
        lastActivityAtMs = nowMs
    }

    /// Idle watchdog evaluation. Returns true iff it stopped the
    /// bridge. No server -> no-op; idle is clamped at zero;
    /// threshold depends on live session connection state.
    func evaluateIdleWatchdog(nowMs: Int64,
                              sessionConnected: Bool) -> (stopped: Bool,
                                                           effects: [McpBridgeEffect]) {
        guard serverRunning else { return (false, []) }
        let idleMs = max(nowMs - lastActivityAtMs, 0)
        let threshold = sessionConnected
            ? McpBridgeLifecycle.idleConnectedTimeoutMs
            : McpBridgeLifecycle.idleDisconnectedTimeoutMs
        guard idleMs >= threshold else { return (false, []) }
        return (true, shutdown(clearEnabledPref: true,
                               updateStatusToStopped: true))
    }

    /// Destroy: teardown, but a Failed status is preserved
    /// (Android onDestroy never overwrites Failed with Stopped).
    func destroy() -> [McpBridgeEffect] {
        serverRunning = false
        var effects: [McpBridgeEffect] = [.cancelIdleWatchdog,
                                          .closeServerAndRelay,
                                          .endBackgroundAssertion]
        if case .failed = status {
            // preserve
        } else {
            status = .stopped
            effects.append(.setStatusStopped)
        }
        return effects
    }

    /// The one shutdown path (Android shutdownAndStop), effect
    /// order verbatim: cancel watchdog, close server+relay, clear
    /// preference if asked, status if asked, end assertion, stop.
    private func shutdown(clearEnabledPref: Bool,
                          updateStatusToStopped: Bool) -> [McpBridgeEffect] {
        serverRunning = false
        var effects: [McpBridgeEffect] = [.cancelIdleWatchdog,
                                          .closeServerAndRelay]
        if clearEnabledPref { effects.append(.clearEnabledPreference) }
        if updateStatusToStopped {
            status = .stopped
            effects.append(.setStatusStopped)
        }
        effects.append(.endBackgroundAssertion)
        effects.append(.requestStop)
        return effects
    }
}
