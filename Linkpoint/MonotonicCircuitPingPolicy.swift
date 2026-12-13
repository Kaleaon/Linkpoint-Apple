// Mirror cycle 481 (iOS): Android PR #233 merge 164de5e8
// "feat(net): monotonic circuit pings with AgentPause background
// lifecycle" (head 203e0da7, 6f +848/-146, PAT-read), translated
// to iOS parameters: single-window scenePhase lifecycle, strict
// background limits — iOS grants only finite background time
// (beginBackgroundTask, system-determined) and then suspends the
// process, so the 10 s pause debounce must be armed on entering
// .background and the AgentPause send must complete inside that
// finite window; after suspension nothing runs (no timer, no
// ping) until foregrounding. .inactive is transient on iOS
// (Control Centre, call banner, app-switcher peek) and neither
// arms the pause timer nor resumes — only .background arms and
// only .active resumes. Touch/safe areas: no new surface.
//
// Bounded chunk: the pure contract — silence-anchored monotonic
// StartPingCheck scheduling (first probe after 2x ping interval
// of inbound silence, then one per ping interval, timeout after
// the 3rd unanswered probe's interval), packet-receipt reset,
// CompletePingCheck RTT, rebind/start reset, and the AgentPause /
// AgentResume lifecycle (10 s background debounce, shared serial,
// idle AgentUpdate 1 s foreground / 2 s paused, reset on login /
// teleport / rebind / teardown). All times are injected monotonic
// milliseconds: wall-clock jumps must never trigger resends,
// pings, or watchdog disconnects (Android defect fixed by #233).
// The iOS monotonic source matching Android elapsedRealtime
// (includes sleep) is mach_continuous_time, supplied by the shell;
// ProcessInfo.systemUptime pauses in sleep and is NOT equivalent.
// Live Circuit/ViewerSession wiring is linkpoint-base + shell,
// not duplicated here. AgentPause = Low 78, AgentResume = Low 79,
// both reliable, body agentId + sessionId + serial (base encodes;
// byte order not invented in this shell).
//
// Credited prior iOS work, not duplicated: BackgroundSessionPolicy
// (cycle 426 strict-background limits), BackgroundGraceReconnect,
// AppLifecycleCoordinator / SessionBridge.scenePhaseChanged,
// NetworkHandoverRecoveryPolicy (StartPingCheck wire fields).
// No AgentPause/monotonic-ping contract existed (code search 0).
//
// Android behaviours recorded, mirrored exactly: any inbound
// packet (not only CompletePingCheck) resets the ping counters;
// a CompletePingCheck with a mismatched id still clears awaiting
// state (RTT only recorded on id match). Timeout emits once
// until a packet/rebind resets it.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

enum MonotonicCircuitPingPolicy {
    // Android defaults, exact (Circuit.kt / ViewerSession.kt).
    static let pingIntervalMs: Int64 = 5_000
    /// Silence before first probe: pingSilenceMs default -1 ->
    /// pingIntervalMs * 2 (10 s at defaults; probes at 10/15/20 s,
    /// timeout at 25 s).
    static let defaultPingSilenceMs: Int64 = pingIntervalMs * 2
    /// pingTimeoutMs defaults to pingIntervalMs.
    static let defaultPingTimeoutMs: Int64 = pingIntervalMs
    static let maxUnansweredPings = 3
    static let backgroundPauseDelayMs: Int64 = 10_000
    static let foregroundIdleUpdateIntervalMs: Int64 = 1_000
    /// Was 5_000 before PR #233; now 2_000.
    static let backgroundIdleUpdateIntervalMs: Int64 = 2_000
    static let agentPauseLowId = 78
    static let agentResumeLowId = 79
    /// Pause-timer poll clamp in Android launchBackgroundPauseTimer.
    static let pauseTimerPollMaxMs: Int64 = 100
    static let pauseTimerPollMinMs: Int64 = 10

    struct PingConfig: Equatable {
        var pingIntervalMs: Int64 = MonotonicCircuitPingPolicy.pingIntervalMs
        /// Negative means derive: pingIntervalMs * 2.
        var pingSilenceMs: Int64 = -1
        /// Negative means derive: pingIntervalMs.
        var pingTimeoutMs: Int64 = -1
        var maxUnansweredPings: Int = MonotonicCircuitPingPolicy.maxUnansweredPings

        var effectiveSilenceMs: Int64 {
            pingSilenceMs >= 0 ? pingSilenceMs : pingIntervalMs * 2
        }
        var effectiveTimeoutMs: Int64 {
            pingTimeoutMs >= 0 ? pingTimeoutMs : pingIntervalMs
        }
    }

    enum PingAction: Equatable {
        case none
        case sendStartPingCheck(pingId: Int, oldestUnacked: Int)
        /// Emitted once, with the unanswered count, until reset.
        case timedOut(unanswered: Int)
    }

    /// Silence-anchored ping scheduler. Feed monotonic ms only.
    struct PingScheduler: Equatable {
        var config: PingConfig
        private(set) var silenceAnchorAt: Int64
        private(set) var lastReceivedAt: Int64
        private(set) var lastPongAt: Int64 = 0
        private(set) var lastPingRttMs: Int64 = -1
        private(set) var unansweredPings: Int = 0
        private(set) var isTimedOut: Bool = false
        private(set) var awaitingPong: Bool = false
        private(set) var lastPingId: Int = -1
        private(set) var lastPingSentAt: Int64 = 0
        private var pingIdCounter: Int = 0

        init(config: PingConfig = PingConfig(), now: Int64) {
            self.config = config
            self.silenceAnchorAt = now
            self.lastReceivedAt = now
        }

        /// Circuit.start() / rebind(): counters reset, probing
        /// resumes; lastReceivedAt is preserved (rebind test).
        mutating func reset(now: Int64) {
            silenceAnchorAt = now
            lastPingSentAt = 0
            awaitingPong = false
            unansweredPings = 0
            isTimedOut = false
        }

        /// Any valid inbound datagram from the simulator.
        mutating func onPacketReceived(now: Int64) {
            lastReceivedAt = now
            silenceAnchorAt = now
            lastPingSentAt = 0
            awaitingPong = false
            unansweredPings = 0
            isTimedOut = false
        }

        mutating func onCompletePingCheck(pingId: Int, now: Int64) {
            lastPongAt = now
            if awaitingPong && pingId == lastPingId {
                lastPingRttMs = max(0, now - lastPingSentAt)
            }
            awaitingPong = false
            unansweredPings = 0
            isTimedOut = false
        }

        /// Maintenance-loop tick (Android checkPing, exact order).
        mutating func check(now: Int64, oldestUnacked: Int) -> PingAction {
            if config.pingIntervalMs <= 0 || isTimedOut { return .none }
            if unansweredPings == 0 {
                guard now - silenceAnchorAt >= config.effectiveSilenceMs else {
                    return .none
                }
                unansweredPings = 1
                return sendPing(now: now, oldestUnacked: oldestUnacked)
            }
            guard now - lastPingSentAt >= config.effectiveTimeoutMs else {
                return .none
            }
            if unansweredPings >= config.maxUnansweredPings {
                isTimedOut = true
                awaitingPong = false
                return .timedOut(unanswered: unansweredPings)
            }
            unansweredPings += 1
            return sendPing(now: now, oldestUnacked: oldestUnacked)
        }

        private mutating func sendPing(now: Int64, oldestUnacked: Int) -> PingAction {
            pingIdCounter += 1
            let id = pingIdCounter & 0xFF
            lastPingId = id
            lastPingSentAt = now
            awaitingPong = true
            return .sendStartPingCheck(pingId: id, oldestUnacked: oldestUnacked)
        }
    }

    // MARK: - AgentPause / AgentResume lifecycle

    enum ScenePhaseKind: Equatable {
        case active
        case inactive
        case background
    }

    struct AgentPauseCommand: Equatable {
        var isPause: Bool
        var lowMessageId: Int { isPause ? agentPauseLowId : agentResumeLowId }
        var reliable: Bool { true }
        var serial: Int
    }

    enum PauseEffect: Equatable {
        case send(AgentPauseCommand)
        /// AgentResume is followed immediately by AgentUpdate.
        case sendAgentUpdate
        /// Shell should request finite background time so the
        /// debounce + AgentPause send can finish pre-suspension.
        case requestBackgroundTime
    }

    /// scenePhase-driven pause state. Feed monotonic ms only;
    /// after iOS suspension no tick fires until foregrounding,
    /// which is the resume path — never fake background sends.
    struct AgentPauseLifecycle: Equatable {
        private(set) var inForeground: Bool = true
        private(set) var agentPaused: Bool = false
        private(set) var pauseDeadline: Int64?
        private(set) var serial: Int = 0
        var backgroundPauseDelayMs: Int64 =
            MonotonicCircuitPingPolicy.backgroundPauseDelayMs

        var idleAgentUpdateIntervalMs: Int64 {
            agentPaused ? backgroundIdleUpdateIntervalMs
                        : foregroundIdleUpdateIntervalMs
        }

        mutating func scenePhaseChanged(
            _ phase: ScenePhaseKind, now: Int64, connected: Bool
        ) -> [PauseEffect] {
            switch phase {
            case .inactive:
                // Transient iOS state: hold, neither arm nor resume.
                return []
            case .active:
                inForeground = true
                pauseDeadline = nil
                guard agentPaused else { return [] }
                agentPaused = false
                guard connected else { return [] }
                serial += 1
                return [.send(AgentPauseCommand(isPause: false, serial: serial)),
                        .sendAgentUpdate]
            case .background:
                inForeground = false
                guard !agentPaused, pauseDeadline == nil, connected else {
                    return []
                }
                pauseDeadline = now + backgroundPauseDelayMs
                return [.requestBackgroundTime]
            }
        }

        /// Debounce tick; poll clamp mirrors Android (10...100 ms)
        /// so a wall-clock jump cannot fire the pause early — the
        /// deadline itself is monotonic.
        mutating func tick(now: Int64, connected: Bool) -> [PauseEffect] {
            guard let deadline = pauseDeadline, now >= deadline else {
                return []
            }
            pauseDeadline = nil
            guard !inForeground, !agentPaused, connected else { return [] }
            agentPaused = true
            serial += 1
            return [.send(AgentPauseCommand(isPause: true, serial: serial))]
        }

        func nextPollDelayMs(now: Int64) -> Int64? {
            guard let deadline = pauseDeadline else { return nil }
            let remaining = deadline - now
            return min(max(remaining, pauseTimerPollMinMs), pauseTimerPollMaxMs)
        }

        /// Login / teleport arrival / rebind (reschedule when still
        /// backgrounded) and teardown / teleport start (no
        /// reschedule): Android resetAgentPauseState, exact.
        mutating func reset(
            rescheduleIfBackgrounded: Bool, now: Int64, connected: Bool
        ) -> [PauseEffect] {
            pauseDeadline = nil
            agentPaused = false
            if rescheduleIfBackgrounded && !inForeground && connected {
                pauseDeadline = now + backgroundPauseDelayMs
                return [.requestBackgroundTime]
            }
            return []
        }
    }
}
