// Linkpoint for iOS — mobile network handover recovery /
// cancellable login+teleport (mirror cycle 424, STAGED).
//
// Swift translation of Android merge
// cd1ee0163fa9bc6feb4cdfcaac0071a13b852eda (PR #72, "Recover
// mobile network handovers, persist disconnect feedback, and
// make login/teleport flows cancellable", +1678/-233, parents
// 16c129fb + b41ab0ed), read exactly via PAT route
// (GH_LIMIT=1000000, STATUS 200): 19 files — core ViewerSession
// +287/-60, Http +116/-74, Caps/Circuit/Login/NetworkMonitor/
// ErrorRecoveryManager/Messages/Models, shell ViewerHost +
// AndroidConnectivityObserver + OkHttpViewerHttp + LoginScreen
// + ErrorRecoveryComponents + Root/DesignPackShells, tests
// MobileNetworkRecoveryTest +535 and
// MobileNetworkHandoverAndDisconnectUiTest +152.
// Landing BLOCKED on s896 flag — staged only, not landed to
// Kaleaon/Linkpoint-Apple (remote 22510a82). No Xcode here —
// Apple proof pending, UNVERIFIED-ON-APPLE.
//
// iOS parameters (translation, never Android/macOS copy):
// Swift/SwiftUI, touch, single-window phone/tablet, safe areas
// owned by shell, strict lifecycle/background limits. The
// shell feeds NWPathMonitor snapshots (interface identity =
// NWInterface name+type, the analogue of Android networkHandle)
// into this pure policy; URLSessionTask cancellation is the
// analogue of OkHttp Call.cancel()/socket close; scenePhase
// background DEFERS a rebind until .active because iOS suspends
// UDP sockets (Android has no such gate — flagged G-424-2).
// Pure value types only: no SwiftUI/UIKit/Network imports.
// Session/circuit/caps execution is base-candidate once U-67
// clears; base untouched this cycle.

import Foundation

enum NetworkHandoverRecoveryPolicy {
    // Android constants, exact.
    static let eventQueueMaxTransientFailures = 15
    static let eventQueueBaseBackoffMs: Int64 = 1_000
    static let eventQueuePollTimeoutMs = 100_000
    static let maxCapRefreshes = 4
    static let loginStepTimeoutMs = 20_000
    static let loginOverallTimeoutMs: Int64 = 45_000
    static let loginMaxRedirectSteps = 4
    static let teleportTimeoutMs: Int64 = 45_000
    static let reconnectProbeMs: Int64 = 3_000
    static let reconnectProbePollMs: Int64 = 50
    static let circuitTimeoutMaxRetries = 3
    static let circuitSocketTimeoutMs = 500
    static let minTouchTargetPt: Double = 44 // iOS floor (Android 48dp)

    enum ConnectionState: Equatable {
        case disconnected, connecting, connected, reconnecting, loggingOut
    }

    // MARK: - Network generation (BasicNetworkMonitor)

    struct NetworkGeneration: Equatable {
        private(set) var isOnline: Bool
        private(set) var generation: Int64 = 0
        init(initialOnline: Bool = true) { isOnline = initialOnline }

        /// setOnlineStatus: generation bumps ONLY on offline->online.
        mutating func setOnline(_ online: Bool) {
            let wasOnline = isOnline
            isOnline = online
            if !wasOnline && online { generation += 1 }
        }

        /// notifyNetworkHandover: forces online, always bumps.
        mutating func notifyHandover() {
            isOnline = true
            generation += 1
        }
    }

    // MARK: - Interface snapshot (AndroidConnectivityObserver)

    /// One NWPathMonitor snapshot. `interfaceID` nil = unknown.
    struct PathSnapshot: Equatable {
        var interfaceID: String?
        var online: Bool
    }

    enum SnapshotAction: Equatable {
        case markOffline // active (or unknown) interface lost
        case ignoreStaleOffline // abandoned interface; keep current
        case handover // different interface, still online
        case online // same/first interface online
    }

    struct InterfaceTracker: Equatable {
        private(set) var activeInterfaceID: String?
        private(set) var monitor: NetworkGeneration
        init(initialOnline: Bool = true) {
            monitor = NetworkGeneration(initialOnline: initialOnline)
        }

        var handoverCount: Int64 { monitor.generation }

        /// onNetworkSnapshot, exact Android transition table.
        @discardableResult
        mutating func apply(_ snapshot: PathSnapshot) -> SnapshotAction {
            if !snapshot.online {
                let matchesActive = snapshot.interfaceID == nil
                    || activeInterfaceID == nil
                    || activeInterfaceID == snapshot.interfaceID
                if matchesActive {
                    activeInterfaceID = nil
                    monitor.setOnline(false)
                    return .markOffline
                }
                return .ignoreStaleOffline
            }
            let prev = activeInterfaceID
            if let id = snapshot.interfaceID { activeInterfaceID = id }
            let switched = prev != nil && snapshot.interfaceID != nil
                && prev != snapshot.interfaceID
            if switched {
                monitor.notifyHandover()
                return .handover
            }
            monitor.setOnline(true)
            return .online
        }

        /// onUnavailable: clear handle, mark offline.
        mutating func unavailable() {
            activeInterfaceID = nil
            monitor.setOnline(false)
        }
    }

    /// Host reaction to a generation bump: rebind only when the
    /// generation advanced, we are online, and a session is live.
    /// iOS addition: defer while backgrounded (G-424-2).
    enum GenerationReaction: Equatable { case ignore, rebindNow, deferUntilActive }
    static func generationReaction(
        newGeneration: Int64, lastGeneration: Int64, isOnline: Bool,
        state: ConnectionState, appIsActive: Bool
    ) -> GenerationReaction {
        guard newGeneration > lastGeneration, isOnline,
              state == .connected || state == .reconnecting
        else { return .ignore }
        return appIsActive ? .rebindNow : .deferUntilActive
    }

    // MARK: - Circuit rebind (Circuit.rebind)

    /// Rebind replaces the socket in place: sequence, pending
    /// reliable, toAck and seen sets are PRESERVED; unacked
    /// reliable packets retransmit immediately; closed refuses.
    static func canRebindCircuit(closed: Bool) -> Bool { !closed }

    /// Session-level rebind gate: live state + root circuit +
    /// root rebind success; children rebind best-effort.
    static func canRebindTransport(
        state: ConnectionState, hasRootCircuit: Bool, rootRebindOK: Bool
    ) -> Bool {
        (state == .connected || state == .reconnecting)
            && hasRootCircuit && rootRebindOK
    }

    /// Post-rebind resend set per circuit, exact order.
    enum RebindMessage: Equatable {
        case useCircuitCode, agentUpdate, startPingCheck
    }

    static let rebindMessageOrder: [RebindMessage] =
        [.useCircuitCode, .agentUpdate, .startPingCheck]

    /// StartPingCheck wire fields: pingId u8 masked, oldestUnacked u32.
    static func startPingCheckFields(
        pingID: Int, oldestUnacked: Int = 0
    ) -> (pingID: UInt8, oldestUnacked: UInt32) {
        (UInt8(pingID & 0xFF), UInt32(oldestUnacked & 0xFFFF_FFFF))
    }

    /// Default agent position when region position is unknown.
    static let rebindDefaultPosition: (x: Float, y: Float, z: Float) =
        (128, 128, 30)

    /// Caps restart after rebind preserves the environment;
    /// a fresh region entry does not.
    static func shouldRequestEnvironment(
        preserveEnvironment: Bool, environmentIsFallback: Bool
    ) -> Bool { !preserveEnvironment || environmentIsFallback }

    // MARK: - EventQueue (Caps.EventQueue)

    enum EventQueueExit: Equatable { case cancelled, gone404, maxFailures }

    enum EventQueueStep: Equatable {
        case waitForOnline // paused offline; ack kept, no failure counted
        case exit(EventQueueExit)
        case heldPollContinue // 499/502/503/504: failures reset, ack kept
        case deliverAndContinue // 2xx: failures reset
        case transientFailure(backoffMs: Int64)
    }

    /// One poll outcome. `failures` is the count BEFORE this outcome.
    static func eventQueueStep(
        status: Int?, failures: Int, isOnline: Bool,
        maxTransientFailures: Int = eventQueueMaxTransientFailures,
        baseBackoffMs: Int64 = eventQueueBaseBackoffMs
    ) -> EventQueueStep {
        if !isOnline { return .waitForOnline }
        guard let status else {
            // Transport exception while online.
            let next = failures + 1
            if next >= maxTransientFailures { return .exit(.maxFailures) }
            return .transientFailure(
                backoffMs: min(baseBackoffMs * Int64(next), baseBackoffMs * 15)
            )
        }
        switch status {
        case 404: return .exit(.gone404)
        case 499, 502, 503, 504: return .heldPollContinue
        case 200 ..< 300: return .deliverAndContinue
        default:
            let next = failures + 1
            if next >= maxTransientFailures { return .exit(.maxFailures) }
            return .transientFailure(
                backoffMs: min(baseBackoffMs * Int64(next), baseBackoffMs * 15)
            )
        }
    }

    /// GONE_404 handling: refresh seed caps up to maxCapRefreshes
    /// times (delay base*goneRefreshes), then surface the error.
    /// goneRefreshes is post-increment (1-based).
    static func capRefreshDecision(
        goneRefreshes: Int, baseBackoffMs: Int64 = eventQueueBaseBackoffMs
    ) -> (refresh: Bool, delayMs: Int64) {
        if goneRefreshes >= maxCapRefreshes { return (false, 0) }
        return (true, baseBackoffMs * Int64(goneRefreshes))
    }

    /// 404 error is suppressed while refreshes remain; other
    /// event-queue errors surface as notices immediately.
    static func shouldSurfaceEventQueueError(_ message: String) -> Bool {
        !message.contains("HTTP 404")
    }

    // MARK: - Cancellable login (LoginClient + ViewerHost)

    /// Overall timeout surfaces as an IO-style error, never as
    /// cancellation; user cancellation stays cancellation.
    enum LoginAbort: Equatable { case userCancelled, timedOut(seconds: Int64) }
    static func loginTimeoutError(
        overallTimeoutMs: Int64 = loginOverallTimeoutMs
    ) -> LoginAbort { .timedOut(seconds: overallTimeoutMs / 1000) }

    /// cancelLogin: always drop the login task + return UI to
    /// idle; tear the session down only mid-connect/logout.
    static func cancelLoginTearsDownSession(state: ConnectionState) -> Bool {
        state == .connecting || state == .loggingOut
    }

    /// cancelConnection: no-op when already disconnected.
    static func cancelConnectionActs(state: ConnectionState) -> Bool {
        state != .disconnected
    }

    /// A finishing logout tears down only if it is still the
    /// current logout and state is still loggingOut (a newer
    /// session must not be killed by the old logout).
    static func logoutCompletionTearsDown(
        isCurrentLogout: Bool, state: ConnectionState
    ) -> Bool { isCurrentLogout && state == .loggingOut }

    /// HTTP cancellation contract: cancelling the awaiting task
    /// cancels the in-flight request immediately (test bound:
    /// abort observed < 1 s); a late response is dropped.
    static let httpCancelAbortBoundMs: Int64 = 1_000
    static func httpResultDelivered(taskActive: Bool) -> Bool { taskActive }

    // MARK: - Cancellable / deadline teleport

    enum TeleportPhase: Equatable {
        case contacting, preparing, arriving, completed, failed
    }

    /// Deadline fires only for the same attempt, not cancelled,
    /// still waiting, not already completed/failed.
    static func teleportDeadlineFires(
        cancelled: Bool, askedAtMs: Int64, attemptMatches: Bool,
        phase: TeleportPhase?
    ) -> Bool {
        !cancelled && askedAtMs != 0 && attemptMatches
            && phase != nil && phase != .completed && phase != .failed
    }

    /// Progress updates with requireActive are dropped when the
    /// session is gone or the teleport was cancelled — late
    /// packets never reopen a cancelled sheet.
    static func teleportProgressAccepted(
        hasSession: Bool, cancelled: Bool, requireActive: Bool
    ) -> Bool { !requireActive || (hasSession && !cancelled) }

    /// Preparing percent: floor 65 once preparing, never regress.
    static func preparingPercent(currentPercent: Int?) -> Int {
        let current = currentPercent ?? 40
        return current < 65 ? 65 : current
    }

    static let teleportContactingPercent = 40
    static let teleportArrivingPercent = 90

    // MARK: - Silence watchdog / reconnecting

    enum WatchdogAction: Equatable {
        case disconnectNow // no recovery manager wired
        case waitForOnline // offline: wait up to silence timeout
        case probeRebind // online: bounded rebind retries
        case alreadyRecovered // traffic resumed meanwhile
        case standDown // disconnected / logging out
    }

    static func watchdogAction(
        hasRecovery: Bool, isOnline: Bool, state: ConnectionState
    ) -> WatchdogAction {
        if state == .connected { return .alreadyRecovered }
        if state == .disconnected || state == .loggingOut { return .standDown }
        if !hasRecovery { return .disconnectNow }
        return isOnline ? .probeRebind : .waitForOnline
    }

    /// Any inbound circuit message while reconnecting restores
    /// connected and clears the active recovery error.
    static func inboundRestoresConnected(state: ConnectionState) -> Bool {
        state == .reconnecting
    }

    /// Probe success: newer inbound traffic than before rebind,
    /// or state already back to connected, within the probe window.
    static func probeSucceeded(
        lastReceivedAtMs: Int64, beforeMs: Int64, state: ConnectionState
    ) -> Bool { lastReceivedAtMs > beforeMs || state == .connected }

    // MARK: - Persistent disconnect notice (ViewerHost/LoginScreen)

    /// Catalog-resolved strings for the disconnect banner
    /// (session 1450). Defaults are the exact English policy
    /// strings, so the no-argument accessors below keep their
    /// Android-parity behaviour; the login host passes
    /// `L10n.Session.disconnect*` values for the user's
    /// locale. Templates carry `{detail}` / `{region}`
    /// placeholders substituted by the notice itself, which
    /// keeps this policy free of any localization import.
    struct DisconnectNoticeStrings: Equatable {
        var defaultReason: String = "The simulator stopped responding"
        var kickedTitle: String =
            NetworkHandoverRecoveryPolicy.disconnectKickedTitle
        var acknowledgeLabel: String =
            NetworkHandoverRecoveryPolicy.disconnectAcknowledgeLabel
        var reconnectLabel: String = "Reconnect"
        var reconnectToRegionTemplate: String = "Reconnect to {region}"
        var detailInRegionTemplate: String = "{detail} in {region}."
    }

    struct DisconnectNotice: Equatable {
        var reason: String
        var regionName: String?
        var timestampMs: Int64
        /// Mirror cycle 710 (Android 9235d34d): a simulator kick
        /// is not an ordinary drop. Auto-reconnect is already
        /// cancelled for a kick, so the login banner must not
        /// offer to resume the session from it.
        var kicked: Bool = false

        /// Exact Android formatting: blank reason defaults,
        /// trailing period stripped then re-added once, region
        /// appended only if not already named (case-insensitive).
        func formattedDetail() -> String {
            formattedDetail(strings: DisconnectNoticeStrings())
        }

        /// Localized form of `formattedDetail()`: same rules,
        /// with the default reason and the region template
        /// resolved by the host. A detail already ending in
        /// the CJK full stop keeps it instead of gaining an
        /// ASCII period, and the template never doubles it.
        func formattedDetail(strings: DisconnectNoticeStrings) -> String {
            var clean = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.isEmpty {
                clean = strings.defaultReason
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            while clean.hasSuffix(".") { clean.removeLast() }
            let region = regionName?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let region, !region.isEmpty,
               clean.range(of: region, options: .caseInsensitive) == nil {
                var detail = clean
                while detail.hasSuffix("。") { detail.removeLast() }
                return strings.detailInRegionTemplate
                    .replacingOccurrences(of: "{region}", with: region)
                    .replacingOccurrences(of: "{detail}", with: detail)
            }
            if clean.hasSuffix("。") { return clean }
            return "\(clean)."
        }

        var reconnectLabel: String {
            localizedReconnectLabel(strings: DisconnectNoticeStrings())
        }

        func localizedReconnectLabel(
            strings: DisconnectNoticeStrings
        ) -> String {
            if let region = regionName,
               !region.trimmingCharacters(in: .whitespaces).isEmpty {
                return strings.reconnectToRegionTemplate
                    .replacingOccurrences(of: "{region}", with: region)
            }
            return strings.reconnectLabel
        }

        /// Kicked notices carry the kicked title ahead of the
        /// detail; ordinary drops keep the detail alone, as
        /// before.
        var bannerMessage: String {
            localizedBannerMessage(strings: DisconnectNoticeStrings())
        }

        func localizedBannerMessage(
            strings: DisconnectNoticeStrings
        ) -> String {
            if kicked {
                return "\(strings.kickedTitle). "
                    + formattedDetail(strings: strings)
            }
            return formattedDetail(strings: strings)
        }

        /// The banner's one prominent control: Acknowledge for
        /// a kick, Reconnect for an ordinary drop.
        var primaryBannerLabel: String {
            localizedPrimaryBannerLabel(strings: DisconnectNoticeStrings())
        }

        func localizedPrimaryBannerLabel(
            strings: DisconnectNoticeStrings
        ) -> String {
            if kicked {
                return strings.acknowledgeLabel
            }
            return localizedReconnectLabel(strings: strings)
        }
    }

    /// Controls the login disconnect banner may offer
    /// (Android 9235d34d, exact): kicked is acknowledge-only
    /// -- no Reconnect, no dismiss, no retained chat; an
    /// ordinary drop keeps reconnect, dismiss, and retained
    /// chat when there is any.
    struct DisconnectBannerActions: Equatable {
        var showReconnect: Bool
        var showDismiss: Bool
        var showAcknowledge: Bool
        var showViewChat: Bool
    }

    static func disconnectBannerActions(
        kicked: Bool,
        hasRetainedChat: Bool
    ) -> DisconnectBannerActions {
        if kicked {
            return DisconnectBannerActions(
                showReconnect: false,
                showDismiss: false,
                showAcknowledge: true,
                showViewChat: false
            )
        }
        return DisconnectBannerActions(
            showReconnect: true,
            showDismiss: true,
            showAcknowledge: false,
            showViewChat: hasRetainedChat
        )
    }

    /// One live chat line retained across a disconnect for
    /// the post-disconnect strip (G-698-1; Android
    /// `hasRetainedLiveChat` / `PostDisconnectChatSheet`):
    /// live lines only -- stored-history rows never enter a
    /// snapshot, so the strip cannot surface a previous
    /// session's transcript.
    enum RetainedChatChannel: String, Equatable {
        case local
        case im
        case group

        /// Same-timestamp ordering across channels: local,
        /// then IM, then group (Android builds its local
        /// transcript first, then IM threads, then groups).
        var sortOrder: Int {
            switch self {
            case .local: return 0
            case .im: return 1
            case .group: return 2
            }
        }
    }

    struct RetainedChatLine: Equatable, Identifiable {
        var channel: RetainedChatChannel
        /// Base chat-row id; unique only within its channel,
        /// so identity carries the channel too.
        var entryId: Int64
        var fromName: String
        var text: String
        var outgoing: Bool
        var timestampMs: Int64

        var id: String { "\(channel.rawValue)-\(entryId)" }
    }

    struct RetainedChatSnapshot: Equatable {
        var lines: [RetainedChatLine]

        var isEmpty: Bool { lines.isEmpty }
    }

    /// Newest lines kept in a snapshot. Shell cap, not an
    /// Android constant: the strip is a glance-back surface,
    /// and the persisted chat log keeps the full record.
    static let retainedChatLineCap = 500

    /// Chronological snapshot across channels: blank lines
    /// dropped, ties broken by channel then entry id, only
    /// the newest `retainedChatLineCap` lines kept.
    static func retainedChatSnapshot(
        lines: [RetainedChatLine]
    ) -> RetainedChatSnapshot {
        let kept = lines
            .filter { !$0.text.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).isEmpty }
            .sorted { lhs, rhs in
                if lhs.timestampMs != rhs.timestampMs {
                    return lhs.timestampMs < rhs.timestampMs
                }
                if lhs.channel.sortOrder != rhs.channel.sortOrder {
                    return lhs.channel.sortOrder
                        < rhs.channel.sortOrder
                }
                return lhs.entryId < rhs.entryId
            }
        return RetainedChatSnapshot(
            lines: Array(kept.suffix(retainedChatLineCap))
        )
    }

    /// Notice is recorded only for unexpected drops, never for
    /// a user-initiated logout; starting a login clears it.
    static func shouldRecordDisconnectNotice(userInitiatedLogout: Bool) -> Bool {
        !userInitiatedLogout
    }

    /// Reconnect button gate, exact.
    static func canReconnect(
        working: Bool, name: String, password: String, tosAccepted: Bool
    ) -> Bool {
        !working
            && !name.trimmingCharacters(in: .whitespaces).isEmpty
            && !password.isEmpty && tosAccepted
    }

    static let disconnectTitle = "Session disconnected"
    static let disconnectKickedTitle = "You were disconnected"
    static let disconnectAcknowledgeLabel = "Acknowledge"
    static let disconnectDismissLabel = "Dismiss alert"
    static let cancelLabel = "Cancel"

    /// Manual retry: clear active error, drain queue, and rebind
    /// when a session is live/reconnecting.
    static func retryRebinds(state: ConnectionState) -> Bool {
        state == .reconnecting || state == .connected
    }

    // MARK: - Recovery redaction (ErrorRecoveryManager)

    static let sensitiveKeys: Set<String> = [
        "password", "pass", "token", "mfatoken", "mfahash", "auth",
        "authorization", "cookie", "secret", "credential", "credentials",
        "email", "ssn", "seedcapability", "seed_capability", "capability",
        "capurl", "cap_url", "sessionid", "session_id", "circuitcode",
        "circuit_code",
    ]

    static func isSensitiveKey(_ key: String) -> Bool {
        let lower = key.lowercased()
        if sensitiveKeys.contains(lower) { return true }
        return ["pass", "token", "secret", "session", "capability",
                "cap_url", "capurl", "seedcap"].contains { lower.contains($0) }
    }

    static func sanitize(_ data: [String: String?]) -> [String: String] {
        var out: [String: String] = [:]
        for (key, value) in data {
            out[key] = isSensitiveKey(key) ? "[REDACTED]" : (value ?? "null")
        }
        return out
    }

    /// Cancelling a retry task removes it from the queue and
    /// rethrows; it is not counted as a failed attempt.
    enum RetryCancellation: Equatable { case removeAndRethrow }
    static let retryCancellation = RetryCancellation.removeAndRethrow
}
