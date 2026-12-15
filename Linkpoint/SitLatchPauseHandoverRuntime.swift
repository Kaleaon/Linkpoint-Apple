// Linkpoint/SitLatchPauseHandoverRuntime.swift
// Pure-Swift monotonic clock adapter (mach_continuous_time on Darwin) and
// effect executor bridging SitLatchPauseHandoverPolicy +
// NetworkHandoverRecoveryPolicy.InterfaceTracker into SessionBridge without
// importing UIKit, Network, or linkpoint_base (so LinkpointCore stays
// compilable and testable via `swift test`).

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif
import Foundation

protocol MonotonicMillisecondClock {
    func nowMs() -> Int64
}

/// Monotonic clock backed by `mach_continuous_time()` on Apple platforms so
/// device sleep intervals count toward pause and sit-latch deadlines (never
/// `Date` or `ProcessInfo.systemUptime`).
struct MachContinuousMillisecondClock: MonotonicMillisecondClock {
    #if canImport(Darwin)
        private let numer: UInt64
        private let denom: UInt64

        init() {
            var info = mach_timebase_info_data_t()
            mach_timebase_info(&info)
            numer = UInt64(info.numer)
            denom = info.denom == 0 ? 1 : UInt64(info.denom)
        }

        func nowMs() -> Int64 {
            let ticks = mach_continuous_time()
            let quot = ticks / denom
            let rem = ticks % denom
            let nanoseconds = quot &* numer &+ (rem &* numer) / denom
            return Int64(bitPattern: nanoseconds / 1_000_000)
        }
    #else
        init() {}

        func nowMs() -> Int64 {
            #if canImport(Glibc)
                var ts = timespec()
                if clock_gettime(CLOCK_BOOTTIME, &ts) == 0 {
                    return Int64(ts.tv_sec) &* 1_000 &+ Int64(ts.tv_nsec / 1_000_000)
                }
            #endif
            return 0
        }
    #endif
}

/// Pure-Swift runtime executor for `SitLatchPauseHandoverPolicy` and
/// `NetworkHandoverRecoveryPolicy.InterfaceTracker`. Owned by `SessionBridge`
/// on `@MainActor` and unit-tested directly under `swift test`.
final class SitLatchPauseHandoverExecutor {
    private let clock: MonotonicMillisecondClock

    private(set) var sitLatch = SitLatchPauseHandoverPolicy.SitLatchState()
    private(set) var pauseParity = SitLatchPauseHandoverPolicy.PauseParityState()
    private(set) var handoverCoalescer = SitLatchPauseHandoverPolicy.HandoverCoalescer()
    private(set) var interfaceTracker = NetworkHandoverRecoveryPolicy.InterfaceTracker()

    var onSendAgentUpdate: (() -> Void)?
    var onClearSitCamera: (() -> Void)?
    var onCancelPendingSitRequest: (() -> Void)?
    var onSitStateChanged: ((Bool, Bool) -> Void)?
    var onArmPauseTimer: ((Int64) -> Void)?
    var onCancelPauseTimer: (() -> Void)?
    var onSendAgentPause: ((Int64) -> Void)?
    var onSendAgentResume: ((Int64, @escaping (Bool) -> Void) -> Void)?
    var onRebindTransport: (() -> Void)?
    var onBreakProbeWait: (() -> Void)?
    var onEnterReconnecting: (() -> Void)?
    var onEscalateFullReconnect: (() -> Void)?
    var onRestoredConnected: (() -> Void)?

    init(clock: MonotonicMillisecondClock = MachContinuousMillisecondClock()) {
        self.clock = clock
    }

    func nowMs() -> Int64 {
        clock.nowMs()
    }

    // MARK: - Sit / Stand Latches

    func sitOnGround() {
        let effects = sitLatch.sitOnGround(now: clock.nowMs())
        onSitStateChanged?(sitLatch.isSeated, sitLatch.isGroundSitting)
        executeSitEffects(effects)
    }

    func standUp() {
        let effects = sitLatch.standUp(now: clock.nowMs())
        onSitStateChanged?(sitLatch.isSeated, sitLatch.isGroundSitting)
        executeSitEffects(effects)
    }

    func confirmObjectSit() {
        sitLatch.confirmObjectSit(now: clock.nowMs())
        onSitStateChanged?(sitLatch.isSeated, sitLatch.isGroundSitting)
    }

    func requestSit(awaitingArrival: Bool) {
        sitLatch.requestSit(now: clock.nowMs(), awaitingArrival: awaitingArrival)
    }

    func reconcileOwnAvatar(simSeated: Bool, simGroundSitting: Bool, parented: Bool) {
        let prevSeated = sitLatch.isSeated
        let prevGround = sitLatch.isGroundSitting
        let effects = sitLatch.follow(
            simSeated: simSeated,
            simGroundSitting: simGroundSitting,
            parented: parented,
            now: clock.nowMs()
        )
        if sitLatch.isSeated != prevSeated || sitLatch.isGroundSitting != prevGround {
            onSitStateChanged?(sitLatch.isSeated, sitLatch.isGroundSitting)
        }
        executeSitEffects(effects)
    }

    // MARK: - ScenePhase & AgentPause Parity

    func handleScenePhase(
        _ phase: SitLatchPauseHandoverPolicy.ScenePhaseKind,
        connectionState: SitLatchPauseHandoverPolicy.ConnectionState
    ) {
        let effects = pauseParity.scenePhaseChanged(
            phase,
            state: connectionState,
            now: clock.nowMs()
        )
        executePauseEffects(effects)
    }

    func handlePauseTimerExpired(connectionState: SitLatchPauseHandoverPolicy.ConnectionState) {
        let effects = pauseParity.tick(now: clock.nowMs(), state: connectionState)
        executePauseEffects(effects)
    }

    func handleTransportRebound(connectionState: SitLatchPauseHandoverPolicy.ConnectionState) {
        let effects = pauseParity.transportRebound(state: connectionState, now: clock.nowMs())
        executePauseEffects(effects)
    }

    func handleReconnectedToConnected() {
        let effects = pauseParity.reconnectedToConnected(now: clock.nowMs())
        executePauseEffects(effects)
    }

    func handleNewRegionCircuit(connectionState: SitLatchPauseHandoverPolicy.ConnectionState) {
        let effects = pauseParity.newRegionCircuit(state: connectionState, now: clock.nowMs())
        executePauseEffects(effects)
    }

    // MARK: - Network Handover Coalescing

    @discardableResult
    func handleNetworkPathSnapshot(
        _ snapshot: NetworkHandoverRecoveryPolicy.PathSnapshot,
        connectionState: SitLatchPauseHandoverPolicy.ConnectionState
    ) -> NetworkHandoverRecoveryPolicy.SnapshotAction {
        let action = interfaceTracker.apply(snapshot)
        if action == .handover {
            let effects = handoverCoalescer.handoverRequested(
                state: connectionState,
                now: clock.nowMs()
            )
            executeHandoverEffects(effects)
        }
        return action
    }

    func handleProbeFinished(
        answeredOnCurrentSocket: Bool,
        connectionState: SitLatchPauseHandoverPolicy.ConnectionState
    ) {
        let effects = handoverCoalescer.probeFinished(
            answeredOnCurrentSocket: answeredOnCurrentSocket,
            state: connectionState,
            now: clock.nowMs()
        )
        executeHandoverEffects(effects)
    }

    func teardown() {
        sitLatch = SitLatchPauseHandoverPolicy.SitLatchState()
        pauseParity.teardown()
        handoverCoalescer.teardown()
        onCancelPauseTimer?()
        onSitStateChanged?(false, false)
    }

    // MARK: - Effect Dispatch

    private func executeSitEffects(_ effects: [SitLatchPauseHandoverPolicy.SitEffect]) {
        for effect in effects {
            switch effect {
            case .cancelPendingSitRequest:
                onCancelPendingSitRequest?()
            case .clearSitCamera:
                onClearSitCamera?()
            case .sendAgentUpdate:
                onSendAgentUpdate?()
            }
        }
    }

    private func executePauseEffects(_ effects: [SitLatchPauseHandoverPolicy.PauseEffect]) {
        for effect in effects {
            switch effect {
            case .armPauseTimer(let deadlineMs):
                onArmPauseTimer?(deadlineMs)
            case .cancelPauseTimer:
                onCancelPauseTimer?()
            case .sendAgentPause(let serial):
                onSendAgentPause?(serial)
            case .sendAgentResume(let serial):
                if let sendResume = onSendAgentResume {
                    sendResume(serial) { [weak self] confirmed in
                        if confirmed {
                            self?.pauseParity.resumeSendConfirmed()
                        } else {
                            self?.pauseParity.resumeSendFailed()
                        }
                    }
                } else {
                    pauseParity.resumeSendFailed()
                }
            case .sendAgentUpdate:
                onSendAgentUpdate?()
            }
        }
    }

    private func executeHandoverEffects(_ effects: [SitLatchPauseHandoverPolicy.HandoverEffect]) {
        for effect in effects {
            switch effect {
            case .rebindTransport:
                onRebindTransport?()
            case .breakProbeWait:
                onBreakProbeWait?()
            case .enterReconnecting:
                onEnterReconnecting?()
            case .escalateFullReconnect:
                onEscalateFullReconnect?()
            case .restoredConnected:
                onRestoredConnected?()
            case .ignored:
                break
            }
        }
    }
}
