// Linkpoint for iOS — presence widget + Control Center
// controls policy (mirror cycle 518).
//
// Swift translation of Android PR #393, merge
// bf74eede33fc67e52c71c43c6c538b018f28ccb3 (head f4815721,
// base 671b9b4e, 19 files; substantive: SessionPresenceStore
// +278, PresenceGlanceWidget +327, LinkpointQuickSettingsTiles
// +239, ViewerService/ViewerHost push wiring, tests +402;
// Gradle verification metadata not mirrored). Read exactly
// via PAT route. No Xcode here — UNVERIFIED-ON-APPLE.
//
// Credited prior iOS surface: MorePresenceStatus + presence
// chip/views (in-app status selection/display) and the
// background-session/notification policies. Gap mirrored
// here: the out-of-app presence surface — compact snapshot,
// push throttler, widget presentation model, quick-launch
// destinations, and voice/away toggle controls.
//
// iOS parameters (translation, never Android/macOS copy):
// WidgetKit home/lock-screen widget + iOS 18 Control Center
// controls instead of Glance + Quick Settings tiles; shared
// state via an App Group container, reloads strictly
// push-driven (WidgetCenter.reloadTimelines on publish, no
// periodic timeline — WidgetKit reload budget is finite and
// Android's updatePeriodMillis=0 rule carries over); deep
// links are linkpoint://widget/<destination> URLs the single
// window routes to its World/Chat/People tabs. Pure value
// types only; the widget extension + App Group wiring is
// catch-up G-518-1.
//
// Defects not copied: Android persists a connected snapshot
// and the widget read path can resurrect it after process
// death (tiles guard on service-running, the widget does
// not) — here a snapshot carries publishedAtMs and presents
// as Offline once older than maxSnapshotAgeMs unless the
// session republishes; Android throttler reads wall-clock
// millis — here callers pass monotonic ms and a regressed
// clock defers instead of flushing early.

import Foundation

enum PresenceWidgetPolicy {
    enum PresenceStatus: String, Equatable, CaseIterable {
        case online, away, busy
        var badge: String {
            switch self {
            case .online: return "Online"
            case .away: return "Away"
            case .busy: return "Busy"
            }
        }
    }

    /// Compact snapshot (Android SessionPresenceSnapshot).
    struct Snapshot: Equatable {
        var connected = false
        var regionName: String? = nil
        var onlineFriendsCount = 0
        var unreadImCount = 0
        var voiceActive = false
        var voiceMuted = false
        var presenceStatus: PresenceStatus = .online

        static let offline = Snapshot()

        var isAway: Bool {
            connected && (presenceStatus == .away || presenceStatus == .busy)
        }

        func normalized() -> Snapshot {
            if !connected { return .offline }
            var copy = self
            let trimmed = regionName?.trimmingCharacters(
                in: .whitespacesAndNewlines)
            copy.regionName = (trimmed?.isEmpty == false) ? trimmed : nil
            copy.onlineFriendsCount = max(onlineFriendsCount, 0)
            copy.unreadImCount = max(unreadImCount, 0)
            copy.voiceMuted = voiceActive ? voiceMuted : false
            return copy
        }
    }

    // MARK: - Push throttler (Android SessionPresenceThrottler)

    static let minPublishIntervalMs: Int64 = 750
    /// A persisted snapshot older than this presents Offline.
    static let maxSnapshotAgeMs: Int64 = 15 * 60 * 1_000

    struct Throttler: Equatable {
        private(set) var lastPublished: Snapshot? = nil
        private(set) var lastPublishedAtMs: Int64? = nil
        private(set) var pending: Snapshot? = nil
        var hasPending: Bool { pending != nil }

        static func isImmediatePriorityChange(
            _ previous: Snapshot, _ current: Snapshot
        ) -> Bool {
            previous.connected != current.connected
                || previous.regionName != current.regionName
                || previous.voiceActive != current.voiceActive
                || previous.voiceMuted != current.voiceMuted
                || previous.presenceStatus != current.presenceStatus
                || current.unreadImCount > previous.unreadImCount
        }

        /// Returns the snapshot to publish (persist + reload
        /// widget timelines + refresh controls), or nil when
        /// deduplicated/deferred. `nowMs` is monotonic.
        mutating func submit(
            _ candidate: Snapshot, nowMs: Int64,
            forceImmediate: Bool = false
        ) -> Snapshot? {
            let normalized = candidate.normalized()
            guard let previous = lastPublished,
                  let lastAt = lastPublishedAtMs else {
                lastPublished = normalized
                lastPublishedAtMs = nowMs
                pending = nil
                return normalized
            }
            if previous == normalized {
                pending = nil
                return nil
            }
            let elapsed = nowMs - lastAt
            let immediate = forceImmediate
                || Self.isImmediatePriorityChange(previous, normalized)
                || elapsed >= minPublishIntervalMs
            if immediate {
                lastPublished = normalized
                lastPublishedAtMs = nowMs
                pending = nil
                return normalized
            }
            pending = normalized
            return nil
        }

        mutating func flushIfDue(
            nowMs: Int64, force: Bool = false
        ) -> Snapshot? {
            guard let pendingSnapshot = pending,
                  let lastAt = lastPublishedAtMs else { return nil }
            if !force && (nowMs - lastAt) < minPublishIntervalMs {
                return nil
            }
            pending = nil
            if pendingSnapshot == lastPublished { return nil }
            lastPublished = pendingSnapshot
            lastPublishedAtMs = nowMs
            return pendingSnapshot
        }

        mutating func reset() {
            lastPublished = nil
            lastPublishedAtMs = nil
            pending = nil
        }
    }

    /// Staleness guard for the persisted App Group snapshot:
    /// a connected snapshot the session stopped republishing
    /// (process death, crash) must not present as live.
    static func presentableSnapshot(
        _ snapshot: Snapshot, publishedAtMs: Int64?, nowMs: Int64
    ) -> Snapshot {
        let normalized = snapshot.normalized()
        guard normalized.connected, let publishedAtMs else {
            return normalized.connected ? .offline : normalized
        }
        let age = nowMs - publishedAtMs
        if age < 0 || age > maxSnapshotAgeMs { return .offline }
        return normalized
    }

    // MARK: - Widget presentation (Android PresenceGlanceWidget)

    struct WidgetModel: Equatable {
        var regionTitle: String
        var statusBadge: String
        var friendsSummary: String
        var unreadImBadge: String?
        var isAway: Bool
    }

    static func widgetModel(_ snapshot: Snapshot) -> WidgetModel {
        let normalized = snapshot.normalized()
        if !normalized.connected {
            return WidgetModel(regionTitle: "Offline",
                               statusBadge: "Offline",
                               friendsSummary: "—",
                               unreadImBadge: nil, isAway: false)
        }
        let friends = normalized.onlineFriendsCount == 1
            ? "1 friend online"
            : "\(normalized.onlineFriendsCount) friends online"
        let badge: String?
        switch normalized.unreadImCount {
        case ...0: badge = nil
        case 100...: badge = "99+"
        default: badge = String(normalized.unreadImCount)
        }
        return WidgetModel(
            regionTitle: normalized.regionName ?? "—",
            statusBadge: normalized.presenceStatus.badge,
            friendsSummary: friends, unreadImBadge: badge,
            isAway: normalized.isAway)
    }

    enum Destination: String, Equatable, CaseIterable {
        case world, chat, people
        var label: String {
            switch self {
            case .world: return "World"
            case .chat: return "Chat"
            case .people: return "People"
            }
        }
        var deepLink: String { "linkpoint://widget/\(rawValue)" }
        static func parse(deepLink url: String) -> Destination? {
            let prefix = "linkpoint://widget/"
            guard url.hasPrefix(prefix) else { return nil }
            return Destination(rawValue: String(url.dropFirst(prefix.count)))
        }
    }

    // MARK: - Controls (Android Quick Settings tiles ->
    // iOS Control Center controls)

    enum ControlState: Equatable {
        case unavailable, inactive, active
    }

    struct ControlModel: Equatable {
        var state: ControlState
        var label: String
        var subtitle: String
    }

    static func voiceControl(_ snapshot: Snapshot) -> ControlModel {
        let normalized = snapshot.normalized()
        if !normalized.connected {
            return ControlModel(state: .unavailable,
                                label: "Linkpoint Voice",
                                subtitle: "Offline")
        }
        if !normalized.voiceActive {
            return ControlModel(state: .unavailable,
                                label: "Linkpoint Voice",
                                subtitle: "Voice off")
        }
        return normalized.voiceMuted
            ? ControlModel(state: .inactive, label: "Linkpoint Voice",
                           subtitle: "Muted")
            : ControlModel(state: .active, label: "Linkpoint Voice",
                           subtitle: "Mic live")
    }

    static func awayControl(_ snapshot: Snapshot) -> ControlModel {
        let normalized = snapshot.normalized()
        if !normalized.connected {
            return ControlModel(state: .unavailable,
                                label: "Linkpoint Away",
                                subtitle: "Offline")
        }
        switch normalized.presenceStatus {
        case .online:
            return ControlModel(state: .inactive,
                                label: "Linkpoint Away",
                                subtitle: "Online")
        case .away:
            return ControlModel(state: .active,
                                label: "Linkpoint Away",
                                subtitle: "Away")
        case .busy:
            return ControlModel(state: .active,
                                label: "Linkpoint Busy",
                                subtitle: "Busy")
        }
    }

    static func nextAwayToggleStatus(
        _ current: PresenceStatus
    ) -> PresenceStatus {
        current == .online ? .away : .online
    }

    /// Voice control tap: true when a mute toggle dispatches
    /// (only with a live voice session, Android parity).
    static func voiceTapDispatchesToggle(_ snapshot: Snapshot) -> Bool {
        let normalized = snapshot.normalized()
        return normalized.connected && normalized.voiceActive
    }

    /// Away control tap: target status, nil when offline.
    static func awayTapTarget(_ snapshot: Snapshot) -> PresenceStatus? {
        let normalized = snapshot.normalized()
        guard normalized.connected else { return nil }
        return nextAwayToggleStatus(normalized.presenceStatus)
    }

    // MARK: - App Group persistence keys (Android prefs parity)

    static let appGroupSuiteName = "group.app.linkpoint.presence"
    static let persistenceKeys = [
        "connected", "region_name", "online_friends", "unread_im",
        "voice_active", "voice_muted", "presence_status",
        "published_at_ms",
    ]
}
