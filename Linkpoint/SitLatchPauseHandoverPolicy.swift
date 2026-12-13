// Mirror cycle 533 (iOS): Android PR #373 merge
// ace173b6fdf450030344181aaa224c9b9b29e4ca "Fix ViewerSession
// sit-latch clock, pause parity, and handover coalescing"
// (head 093e670a, 5f +322/-62). Three state-machine fixes:
// (1) every sit/stand latch + pending-sit deadline reads the
// monotonic clock (never wall clock), ground-sit latch cleared
// on unconfirmed timeout; (2) simulator AgentPause parity is
// preserved across transport rebinds and RECONNECTING ->
// CONNECTED (background rebind keeps paused, foreground rebind
// resumes with incremented serial, foregrounding while not
// CONNECTED keeps paused so resume fires on reconnect, and
// reconnect re-arms the background pause timer); (3) overlapping
// network handovers coalesce into a follow-up rebind that breaks
// the active probe wait early instead of being dropped.
//
// iOS PARAMETERS (translation, never Android/macOS copy):
// single-window scenePhase lifecycle — .background arms the 10 s
// pause debounce inside the finite beginBackgroundTask window,
// .active resumes, .inactive is transient (Control Centre, call
// banner, app-switcher peek) and neither arms nor resumes;
// strict background limits mean after suspension only the
// persisted parity flags survive, so they — not timers — are
// the source of truth on relaunch/foreground. Touch/safe areas:
// no new surface. Monotonic source is mach_continuous_time
// (includes sleep), supplied by the shell; Date/wall clock and
// ProcessInfo.systemUptime (pauses in sleep) are NOT equivalent.
// Credited, not duplicated: MonotonicCircuitPingPolicy (cycle
// 481 ping schedule + original pause lifecycle — its reset-on-
// rebind rule is superseded by this parity contract),
// NetworkHandoverRecoveryPolicy (probe constants, rebind wire
// order), BackgroundSessionPolicy (cycle 426 background limits).
//
// Android defects recorded, NOT copied:
//  - handoverPending loop is unbounded: a flapping interface
//    can starve probe escalation forever. Here coalesced
//    follow-ups are capped (maxCoalescedFollowUps) and then the
//    probe/escalation path proceeds.
//  - pending flag set before the in-progress CAS can strand
//    true if the owner finishes between check and set; here a
//    single state machine owns pending/in-progress atomically.
//  - syncAgentPauseOnConnected / setForeground clear
//    agentPaused before the AgentResume send, and foreground
//    rebind only clears if still foregrounded after sending —
//    a failed send or a backgrounding mid-send inverts parity.
//    Here agentPaused clears only on confirmed resume send.
//  - followOwnAvatar else-branch clears the ground-sit latch
//    unconditionally when no sit is pending, killing a live
//    600 ms fast-update window; here it clears on confirmation
//    or expiry only (stand-up latch already behaved so).
// UNVERIFIED-ON-APPLE (no Xcode); Appetize owed G-533-2,
// live wiring G-533-1. Base untouched (U-67).

import Foundation

enum SitLatchPauseHandoverPolicy {
    static let standUpLatchMs: Int64 = 600
    static let sitOnGroundLatchMs: Int64 = 600
    static let sitTransitionGraceMs: Int64 = 3_000
    static let sitRequestTimeoutMs: Int64 = 5_000
    static let sitAutopilotTimeoutMs: Int64 = 15_000
    static let agentUpdateActiveMs: Int64 = 100
    static let foregroundIdleUpdateMs: Int64 = 1_000
    static let pausedIdleUpdateMs: Int64 = 2_000
    static let backgroundPauseDelayMs: Int64 = 10_000
    static let reconnectProbeMs: Int64 = 3_000
    static let reconnectProbePollMs: Int64 = 50
    /// Defect fix cap: Android coalesces without bound.
    static let maxCoalescedFollowUps = 3

    enum ConnectionState: Equatable {
        case connected, reconnecting, disconnected, loggingOut, other
    }

    /// iOS scenePhase, translated: only .background arms and
    /// only .active resumes; .inactive is a no-op.
    enum ScenePhaseKind: Equatable { case active, inactive, background }

    // MARK: - Sit / stand latches (monotonic only)

    enum SitEffect: Equatable {
        case cancelPendingSitRequest
        case clearSitCamera
        case sendAgentUpdate
    }

    struct SitLatchState: Equatable {
        private(set) var pendingSeated: Bool?
        private(set) var pendingUntilMs: Int64 = 0
        private(set) var standUpLatchUntilMs: Int64 = 0
        private(set) var sitOnGroundLatchUntilMs: Int64 = 0
        private(set) var pendingRequestDeadlineMs: Int64?
        private(set) var isSeated = false
        private(set) var isGroundSitting = false

        /// 0 is the "no latch" sentinel; a deadline landing
        /// exactly on 0 is nudged to 1 (Android exact).
        static func latchDeadline(now: Int64, durationMs: Int64) -> Int64 {
            let deadline = now &+ durationMs
            return deadline == 0 ? 1 : deadline
        }

        mutating func sitOnGround(now: Int64) -> [SitEffect] {
            pendingSeated = true
            pendingUntilMs = now &+ sitTransitionGraceMs
            standUpLatchUntilMs = 0
            sitOnGroundLatchUntilMs = Self.latchDeadline(
                now: now, durationMs: sitOnGroundLatchMs
            )
            pendingRequestDeadlineMs = nil
            isSeated = true
            isGroundSitting = true
            return [.clearSitCamera, .sendAgentUpdate]
        }

        mutating func standUp(now: Int64) -> [SitEffect] {
            pendingSeated = false
            pendingUntilMs = now &+ sitTransitionGraceMs
            sitOnGroundLatchUntilMs = 0
            standUpLatchUntilMs = Self.latchDeadline(
                now: now, durationMs: standUpLatchMs
            )
            pendingRequestDeadlineMs = nil
            isSeated = false
            isGroundSitting = false
            return [.clearSitCamera, .sendAgentUpdate]
        }

        /// Object sit confirmed by simulator response: pending
        /// seated, both latches cleared, grace re-armed.
        mutating func confirmObjectSit(now: Int64) {
            pendingRequestDeadlineMs = nil
            standUpLatchUntilMs = 0
            sitOnGroundLatchUntilMs = 0
            pendingSeated = true
            pendingUntilMs = now &+ sitTransitionGraceMs
            isGroundSitting = false
        }

        /// Sit request awaiting autopilot arrival / response;
        /// deadline on the monotonic clock (5 s / 15 s).
        mutating func requestSit(now: Int64, awaitingArrival: Bool) {
            standUpLatchUntilMs = 0
            pendingRequestDeadlineMs = now &+ (awaitingArrival
                ? sitAutopilotTimeoutMs : sitRequestTimeoutMs)
        }

        /// followOwnAvatar reconciliation. Confirmation clears
        /// the matching latch; grace expiry without confirmation
        /// reverts to simulator truth and clears BOTH latches
        /// (the PR #373 ground-latch cleanup); with nothing
        /// pending, latches clear on confirmation/expiry only.
        mutating func follow(
            simSeated: Bool, simGroundSitting: Bool,
            parented: Bool, now: Int64
        ) -> [SitEffect] {
            var effects: [SitEffect] = []
            if let deadline = pendingRequestDeadlineMs, now >= deadline {
                pendingRequestDeadlineMs = nil
                effects.append(.cancelPendingSitRequest)
            }
            if let pending = pendingSeated {
                if simSeated == pending {
                    pendingSeated = nil
                    if !simSeated { standUpLatchUntilMs = 0 }
                    if simGroundSitting { sitOnGroundLatchUntilMs = 0 }
                    if !parented { effects.append(.clearSitCamera) }
                    isSeated = simSeated
                    isGroundSitting = simGroundSitting
                } else if now >= pendingUntilMs {
                    pendingSeated = nil
                    standUpLatchUntilMs = 0
                    sitOnGroundLatchUntilMs = 0
                    if !parented { effects.append(.clearSitCamera) }
                    isSeated = simSeated
                    isGroundSitting = simGroundSitting
                }
            } else {
                if !simSeated || now >= standUpLatchUntilMs {
                    standUpLatchUntilMs = 0
                }
                if simGroundSitting || now >= sitOnGroundLatchUntilMs {
                    sitOnGroundLatchUntilMs = 0
                }
                if !parented { effects.append(.clearSitCamera) }
                isSeated = simSeated
                isGroundSitting = simGroundSitting
            }
            return effects
        }

        func agentUpdateDelayMs(
            now: Int64, controlActive: Bool,
            autopilotActive: Bool, agentPaused: Bool
        ) -> Int64 {
            if controlActive || autopilotActive
                || (standUpLatchUntilMs != 0 && now < standUpLatchUntilMs)
                || (sitOnGroundLatchUntilMs != 0
                    && now < sitOnGroundLatchUntilMs) {
                return agentUpdateActiveMs
            }
            return agentPaused ? pausedIdleUpdateMs : foregroundIdleUpdateMs
        }
    }

    // MARK: - AgentPause parity across rebind / reconnect

    enum PauseEffect: Equatable {
        case armPauseTimer(deadlineMs: Int64)
        case cancelPauseTimer
        case sendAgentPause(serial: Int64)
        case sendAgentResume(serial: Int64)
        case sendAgentUpdate
    }

    struct PauseParityState: Equatable {
        private(set) var inForeground = true
        private(set) var agentPaused = false
        private(set) var pauseDeadlineMs: Int64?
        private(set) var serial: Int64 = 0
        /// Resume effect emitted, awaiting send confirmation;
        /// agentPaused stays true until confirmed (defect fix).
        private(set) var resumeInFlight = false

        var idleUpdateMs: Int64 {
            agentPaused ? pausedIdleUpdateMs : foregroundIdleUpdateMs
        }

        private mutating func nextSerial() -> Int64 {
            serial &+= 1
            return serial
        }

        private mutating func resumeEffects() -> [PauseEffect] {
            guard agentPaused, !resumeInFlight else { return [] }
            resumeInFlight = true
            return [.sendAgentResume(serial: nextSerial()),
                    .sendAgentUpdate]
        }

        mutating func resumeSendConfirmed() {
            resumeInFlight = false
            agentPaused = false
        }

        /// Failed send: parity retained, next sync retries with
        /// a fresh serial.
        mutating func resumeSendFailed() { resumeInFlight = false }

        /// scenePhase translation of setForeground. Foregrounding
        /// outside CONNECTED keeps agentPaused so the resume
        /// fires on reconnect/rebind (PR #373); .inactive no-op.
        mutating func scenePhaseChanged(
            _ phase: ScenePhaseKind, state: ConnectionState, now: Int64
        ) -> [PauseEffect] {
            switch phase {
            case .inactive:
                return []
            case .active:
                inForeground = true
                var effects: [PauseEffect] = []
                if pauseDeadlineMs != nil {
                    pauseDeadlineMs = nil
                    effects.append(.cancelPauseTimer)
                }
                if state == .connected {
                    effects += resumeEffects()
                }
                return effects
            case .background:
                inForeground = false
                if !agentPaused, pauseDeadlineMs == nil,
                   state == .connected {
                    let deadline = now &+ backgroundPauseDelayMs
                    pauseDeadlineMs = deadline
                    return [.armPauseTimer(deadlineMs: deadline)]
                }
                return []
            }
        }

        /// Pause debounce expiry (host timer / tick).
        mutating func tick(now: Int64, state: ConnectionState)
            -> [PauseEffect] {
            guard !inForeground, !agentPaused,
                  let deadline = pauseDeadlineMs, now >= deadline,
                  state == .connected else { return [] }
            pauseDeadlineMs = nil
            agentPaused = true
            return [.sendAgentPause(serial: nextSerial())]
        }

        /// Transport rebind on the SAME circuit (PR #373):
        /// background preserves paused parity (arming the timer
        /// if needed); foreground cancels the timer and resumes
        /// if paused. Never a blanket reset.
        mutating func transportRebound(
            state: ConnectionState, now: Int64
        ) -> [PauseEffect] {
            if inForeground {
                var effects: [PauseEffect] = []
                if pauseDeadlineMs != nil {
                    pauseDeadlineMs = nil
                    effects.append(.cancelPauseTimer)
                }
                effects += resumeEffects()
                return effects
            }
            if !agentPaused, pauseDeadlineMs == nil,
               state == .connected {
                let deadline = now &+ backgroundPauseDelayMs
                pauseDeadlineMs = deadline
                return [.armPauseTimer(deadlineMs: deadline)]
            }
            return []
        }

        /// RECONNECTING -> CONNECTED (syncAgentPauseOnConnected):
        /// foreground + paused resumes; background + unpaused
        /// re-arms the debounce; background + paused is parity
        /// already correct — no effect.
        mutating func reconnectedToConnected(now: Int64) -> [PauseEffect] {
            if inForeground {
                var effects: [PauseEffect] = []
                if pauseDeadlineMs != nil {
                    pauseDeadlineMs = nil
                    effects.append(.cancelPauseTimer)
                }
                effects += resumeEffects()
                return effects
            }
            if !agentPaused, pauseDeadlineMs == nil {
                let deadline = now &+ backgroundPauseDelayMs
                pauseDeadlineMs = deadline
                return [.armPauseTimer(deadlineMs: deadline)]
            }
            return []
        }

        /// New region circuit only (connectToRegion): the one
        /// place Android still resets, rescheduling if
        /// backgrounded. Teardown clears everything.
        mutating func newRegionCircuit(
            state: ConnectionState, now: Int64
        ) -> [PauseEffect] {
            var effects: [PauseEffect] = []
            if pauseDeadlineMs != nil { effects.append(.cancelPauseTimer) }
            pauseDeadlineMs = nil
            agentPaused = false
            resumeInFlight = false
            if !inForeground, state == .connected {
                let deadline = now &+ backgroundPauseDelayMs
                pauseDeadlineMs = deadline
                effects.append(.armPauseTimer(deadlineMs: deadline))
            }
            return effects
        }

        mutating func teardown() {
            pauseDeadlineMs = nil
            agentPaused = false
            resumeInFlight = false
        }
    }

    // MARK: - Handover coalescing

    enum HandoverEffect: Equatable {
        case rebindTransport
        case breakProbeWait
        case enterReconnecting
        case escalateFullReconnect
        case restoredConnected
        case ignored
    }

    /// One owner, atomic pending/in-progress (defect fix).
    /// Overlapping handover during a probe sets pending and
    /// breaks the wait; the owner then rebinds immediately,
    /// bounded by maxCoalescedFollowUps.
    struct HandoverCoalescer: Equatable {
        private(set) var inProgress = false
        private(set) var pending = false
        private(set) var followUpsUsed = 0
        private(set) var probeDeadlineMs: Int64?

        mutating func handoverRequested(
            state: ConnectionState, now: Int64
        ) -> [HandoverEffect] {
            guard state == .connected || state == .reconnecting else {
                return [.ignored]
            }
            if inProgress {
                pending = true
                return [.breakProbeWait]
            }
            inProgress = true
            followUpsUsed = 0
            probeDeadlineMs = now &+ reconnectProbeMs
            return [.rebindTransport]
        }

        /// Probe wait finished (answered, timed out, or broken
        /// by a coalesced handover). Pending wins first —
        /// rebind to the newest interface immediately — until
        /// the follow-up cap, after which normal probe outcome
        /// handling proceeds (escalation cannot starve).
        mutating func probeFinished(
            answeredOnCurrentSocket: Bool,
            state: ConnectionState, now: Int64
        ) -> [HandoverEffect] {
            guard inProgress else { return [.ignored] }
            if pending, followUpsUsed < maxCoalescedFollowUps,
               state == .connected || state == .reconnecting {
                pending = false
                followUpsUsed += 1
                probeDeadlineMs = now &+ reconnectProbeMs
                return [.rebindTransport]
            }
            pending = false
            probeDeadlineMs = nil
            if answeredOnCurrentSocket {
                inProgress = false
                return state == .reconnecting
                    ? [.restoredConnected] : []
            }
            if state == .disconnected || state == .loggingOut {
                inProgress = false
                return [.ignored]
            }
            // First silent probe: RECONNECTING + one follow-up
            // probe; second silence escalates (host then calls
            // probeFinished again after the retry wait).
            if state == .connected {
                probeDeadlineMs = now &+ reconnectProbeMs
                return [.enterReconnecting, .rebindTransport]
            }
            inProgress = false
            return [.escalateFullReconnect]
        }

        mutating func teardown() {
            inProgress = false
            pending = false
            followUpsUsed = 0
            probeDeadlineMs = nil
        }
    }
}
