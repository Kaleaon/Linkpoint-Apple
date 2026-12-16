// Mirror cycle 646 (iOS): live wiring for SessionRecoveryPolicy645.
//
// c645 landed the pure policy; this controller is the shell side
// it asked for. NWPathMonitor feeds online state and the root
// view feeds scenePhase; background/inactive defers exactly like
// offline (iOS suspends the process — no retry is faked while
// suspended, a deferred retry flushes exactly once on return to
// online + .active). Presentation is a non-modal safe-area
// banner (SessionRecoveryBannerView646): attempt x-of-max while
// reconnecting, waiting-for-network / waiting-for-foreground
// while deferred, recovered announced once, failed with a 44 pt
// Retry only when canRetry. Retry is exactly-once per failed
// presentation; announcements fire once per transition and never
// move VoiceOver focus (the view posts them politely).
//
// Live sources: the bridge's auto-relogin signals
// (isAutoReconnecting / reconnectingAttempt, fed from
// ContentView) drive reconnecting -> recovered, and since
// c648 the base recoveryState feed (linkpoint-base PR #33,
// probed dynamically by SessionBridge, mapped by
// SessionRecoveryBaseBridge648) drives `apply(...)` for
// caps/circuit recovery, winning while it has the banner
// raised. `onRetryRequested` tries base retryRecovery first
// and falls back to the bridge's reconnectSession verb.
// Execution stays in base/bridge — this type only decides
// presentation. UNVERIFIED-ON-APPLE.

import Foundation
#if canImport(Network)
    import Network
#endif

@MainActor
@Observable
final class SessionRecoveryLiveController646 {
    typealias Phase = SessionRecoveryPolicy645.Phase

    enum WaitingReason: Equatable {
        case offline
        case background
    }

    /// One announcement per transition; `sequence` lets the view
    /// tell a fresh announcement from a re-render of the same one.
    struct Announcement: Equatable {
        let phase: Phase
        let attempt: Int
        let maxRetries: Int
        let waiting: WaitingReason?
        let sequence: Int
    }

    private(set) var phase: Phase?
    private(set) var attempt = 0
    private(set) var maxRetries = 0
    /// Base/bridge canRetry (dead-letter queue non-empty). The
    /// shell additionally requires online + foreground, below.
    private(set) var baseCanRetry = false
    private(set) var isOnline = true
    private(set) var appIsActive = true
    private(set) var retryInFlight = false
    private(set) var pendingRetry = false
    private(set) var announcement: Announcement?

    /// Wired by the shell to the bridge retry verb. Called at
    /// most once per failed presentation.
    @ObservationIgnored var onRetryRequested: (() -> Void)?

    @ObservationIgnored private var baseMapper648 =
        SessionRecoveryBaseMapper648()
    @ObservationIgnored private var failedGeneration = 0
    @ObservationIgnored private var consumedGeneration = -1
    @ObservationIgnored private var announcementSequence = 0
    @ObservationIgnored private var lastAnnouncedKey: String?
    #if canImport(Network)
        @ObservationIgnored private var pathMonitor: NWPathMonitor?
    #endif

    var waitingReason: WaitingReason? {
        guard phase == .reconnecting || phase == .failed else {
            return nil
        }
        if !isOnline { return .offline }
        if !appIsActive { return .background }
        return nil
    }

    var isWaiting: Bool { waitingReason != nil }

    /// Retry shows only in the failed phase, only when base
    /// allows it, and only while a tap could actually run
    /// (online + foreground + not already consumed).
    var canRetry: Bool {
        phase == .failed && baseCanRetry && isOnline && appIsActive &&
            !retryInFlight && consumedGeneration != failedGeneration
    }

    var showsRetryButton: Bool { canRetry }

    var isVisible: Bool { phase != nil }

    // MARK: - Feeds

    /// Seam for the base recoveryState callback (and tests).
    func apply(
        phase newPhase: Phase, attempt newAttempt: Int,
        maxRetries newMaxRetries: Int, baseCanRetry newCanRetry: Bool
    ) {
        let isNewFailure = newPhase == .failed &&
            (phase != .failed || attempt != newAttempt)
        if isNewFailure {
            failedGeneration += 1
            retryInFlight = false
            pendingRetry = false
        }
        phase = newPhase
        attempt = max(newAttempt, 0)
        maxRetries = max(newMaxRetries, 0)
        baseCanRetry = newCanRetry
        announceIfTransition()
    }

    /// c648: live base recoveryState feed. Base-raised phases
    /// win over the shell auto-relogin feed below until base
    /// returns to IDLE; unknown/idle/stray-recovered snapshots
    /// change nothing (see SessionRecoveryBaseBridge648).
    func applyBaseSnapshot648(
        _ snapshot: SessionRecoveryBaseBridge648.Snapshot
    ) {
        switch baseMapper648.decide(snapshot) {
        case .ignore:
            break
        case .clear:
            clear()
        case .apply(let phase, let attempt, let maxRetries, let canRetry):
            apply(
                phase: phase, attempt: attempt,
                maxRetries: maxRetries, baseCanRetry: canRetry
            )
        }
    }

    /// Auto-relogin feed: attempt is 1-based while running.
    /// Defers while the base feed has the banner raised.
    func noteReconnecting(attempt: Int, maxRetries: Int) {
        guard !baseMapper648.baseFeedActive else { return }
        apply(
            phase: .reconnecting, attempt: max(attempt, 1),
            maxRetries: maxRetries, baseCanRetry: false
        )
    }

    /// Only a recovery that was actually in flight (or failed)
    /// announces recovered — a plain login never does.
    func noteRecovered() {
        guard !baseMapper648.baseFeedActive else { return }
        guard phase == .reconnecting || phase == .failed else {
            return
        }
        apply(
            phase: .recovered, attempt: attempt,
            maxRetries: maxRetries, baseCanRetry: false
        )
    }

    func noteFailed(canRetry: Bool) {
        apply(
            phase: .failed, attempt: attempt,
            maxRetries: maxRetries, baseCanRetry: canRetry
        )
    }

    func dismissRecovered() {
        guard phase == .recovered else { return }
        phase = nil
        lastAnnouncedKey = nil
    }

    func clear() {
        phase = nil
        attempt = 0
        maxRetries = 0
        baseCanRetry = false
        retryInFlight = false
        pendingRetry = false
        lastAnnouncedKey = nil
    }

    // MARK: - Environment (NWPathMonitor + scenePhase)

    func setOnline(_ online: Bool) {
        guard online != isOnline else { return }
        isOnline = online
        announceIfTransition()
        flushPendingRetryIfReady()
    }

    /// scenePhase feed: only .active counts as foreground;
    /// .inactive defers exactly like .background.
    func setAppActive(_ active: Bool) {
        guard active != appIsActive else { return }
        appIsActive = active
        announceIfTransition()
        flushPendingRetryIfReady()
    }

    func startPathMonitor() {
        #if canImport(Network)
            guard pathMonitor == nil else { return }
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { [weak self] path in
                let online = path.status == .satisfied
                Task { @MainActor [weak self] in
                    self?.setOnline(online)
                }
            }
            monitor.start(queue: DispatchQueue(
                label: "app.linkpoint.session-recovery.path"
            ))
            pathMonitor = monitor
        #endif
    }

    func stopPathMonitor() {
        #if canImport(Network)
            pathMonitor?.cancel()
            pathMonitor = nil
        #endif
    }

    // MARK: - Retry (exactly once per failed presentation)

    /// Returns true when the retry verb was invoked now. While
    /// offline/backgrounded the request is deferred, not dropped
    /// and not faked: it flushes once when both clear.
    @discardableResult
    func requestRetry() -> Bool {
        guard phase == .failed, baseCanRetry,
              consumedGeneration != failedGeneration,
              !retryInFlight else { return false }
        if isWaiting {
            pendingRetry = true
            return false
        }
        return fireRetry()
    }

    private func flushPendingRetryIfReady() {
        guard pendingRetry, !isWaiting else { return }
        pendingRetry = false
        _ = fireRetry()
    }

    private func fireRetry() -> Bool {
        guard phase == .failed, baseCanRetry,
              consumedGeneration != failedGeneration else {
            return false
        }
        consumedGeneration = failedGeneration
        retryInFlight = true
        onRetryRequested?()
        return true
    }

    // MARK: - Announce once per transition

    private func announceIfTransition() {
        guard let phase else { return }
        let waiting = waitingReason
        let key = "\(phase)|\(attempt)|\(maxRetries)|" +
            "\(String(describing: waiting))"
        guard key != lastAnnouncedKey else { return }
        lastAnnouncedKey = key
        announcementSequence += 1
        announcement = Announcement(
            phase: phase, attempt: attempt, maxRetries: maxRetries,
            waiting: waiting, sequence: announcementSequence
        )
    }
}
