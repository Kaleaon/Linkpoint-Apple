// Linkpoint for iOS — local live regions + non-modal panel
// focus policy (mirror cycle 497).
//
// Source: Android PR #268 "Extend local live regions and
// non-modal panel focus across Compose UI", merge
// f3131b1cecb583d32e74550402e3d0df36c50fb6 (20 files
// +1455/-92). PR #237 is tooling-only, not this target.
//
// Prior iOS credit (not re-mirrored): AccessibleControls.swift
// already carries linkpointPoliteStatus/linkpointAssertiveAlert
// (VoiceOver announcement convention), the original
// ChatAnnouncementCoalescer (scrollback baseline, outgoing/
// muted filter, 1.5 s throttle), formatCoalescedChatAnnouncement,
// and merged-row spoken descriptions. This file adds only the
// PR #268 delta as pure policy: group-chat coalescing with
// per-group high-water marks, suppress-without-replay,
// discardPending, transition-keyed Auto-Pilot/waypoint
// announcements, the single MCP approval expiry warning,
// structured slash-command dispatch results, and the
// non-modal panel focus transfer/restore decision.
//
// iOS translation (touch, single-window, safe areas, strict
// lifecycle; never a macOS copy): Compose LiveRegionMode /
// paneTitle / FocusRequester have no iOS analogue. Polite vs
// assertive stays the existing VoiceOver announcement
// convention; panel focus is an @AccessibilityFocusState
// decision (header element id in, restore element id out) for
// the live wiring, which is owed — no view is rewired here.
//
// Defects in the Android shape NOT copied:
// - suppress cleared ALL pending (chat suppress dropped queued
//   group announcements and vice versa); here suppress drops
//   only its own channel's pending.
// - blank text/sender checks were isBlank on Android but the
//   existing iOS coalescer used isEmpty; whitespace-only text
//   is filtered and whitespace-only sender reads "Unknown".
// - high-water marks assumed id-sorted snapshots and could
//   regress on out-of-order rows; marks only move forward.
// - focus restore fired on dispose even if transfer never
//   happened; restore is emitted only after a transfer and
//   only to a still-present restore target.
//
// UNVERIFIED-ON-APPLE (no Xcode in sandbox; Appetize owed).

import Foundation

// MARK: - Group-chat coalesced formatting (PR #268)

enum LiveRegionsPanelFocusPolicy {
    /// Formats one or more newly arrived group-chat entries
    /// coalesced within one throttle window. Exact Android
    /// copy: single with/without group label, burst with/
    /// without group label, empty -> "".
    static func formatCoalescedGroupChatAnnouncement(
        entries: [GroupChatEntry],
        groupNames: [UUID: String] = [:],
        labels: ChatAnnouncementPluralLabels = .english
    ) -> String {
        guard let latest = entries.last else { return "" }
        let sender = latest.fromName.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Unknown" : latest.fromName
        let groupLabel = groupNames[latest.groupId].flatMap {
            $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0
        }
        if entries.count == 1 {
            if let groupLabel {
                return "Incoming in \(groupLabel) from \(sender): \(latest.text)"
            }
            return "Incoming group message from \(sender): \(latest.text)"
        }
        if let groupLabel {
            return labels.newGroupMessagesLatestIn(
                count: entries.count, group: groupLabel,
                sender: sender, body: latest.text
            )
        }
        return labels.newGroupMessagesLatest(
            count: entries.count, sender: sender, body: latest.text
        )
    }

    /// TransitionPoliteAnnouncer gate: only a non-blank
    /// announcement renders/updates the polite live region.
    static func transitionAnnouncement(_ announcement: String) -> String? {
        let trimmed = announcement.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - Chat + group coalescer (PR #268 delta)

/// Unified pending queue over chat/IM and group-chat entries,
/// mirroring the extended Android ChatAnnouncementCoalescer.
/// First ingest of each channel establishes its baseline
/// (per-group for group chat) so scrollback is never spoken.
/// `suppress` advances the high-water mark and drops that
/// channel's pending so suppressed arrivals never replay.
final class LiveRegionChatCoalescer {
    let throttleMs: Int64
    let labels: ChatAnnouncementPluralLabels

    private enum PendingItem {
        case chat(AccessibleChatEntry)
        case group(GroupChatEntry, groupName: String?)
    }

    private var initialized = false
    private var lastSeenId: Int64 = .min
    private var initializedGroup = false
    private var lastSeenGroupIds: [UUID: Int64] = [:]
    private var lastEmitMs: Int64 = .min
    private var pending: [PendingItem] = []

    var hasPending: Bool { !pending.isEmpty }

    init(
        throttleMs: Int64 = AccessibleControlsDefaults.chatAnnounceThrottleMs,
        labels: ChatAnnouncementPluralLabels = .english
    ) {
        self.throttleMs = throttleMs
        self.labels = labels
    }

    /// Clears queued announcements without resetting marks.
    func discardPending() {
        pending.removeAll()
    }

    @discardableResult
    func ingest(
        _ entries: [AccessibleChatEntry],
        mutedIds: Set<UUID> = [],
        suppress: Bool = false
    ) -> Bool {
        if !initialized {
            initialized = true
            lastSeenId = entries.map(\.id).max() ?? .min
            return false
        }
        var added = false
        for entry in entries {
            if entry.id <= lastSeenId { continue }
            lastSeenId = max(lastSeenId, entry.id)
            if suppress { continue }
            if entry.outgoing { continue }
            if let fromId = entry.fromId, mutedIds.contains(fromId) { continue }
            if entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            pending.append(.chat(entry))
            added = true
        }
        if suppress {
            pending.removeAll { if case .chat = $0 { return true }; return false }
            return false
        }
        return added
    }

    @discardableResult
    func ingestGroupChat(
        _ entries: [GroupChatEntry],
        groupNames: [UUID: String] = [:],
        mutedIds: Set<UUID> = [],
        suppress: Bool = false
    ) -> Bool {
        if !initializedGroup {
            initializedGroup = true
            for entry in entries {
                lastSeenGroupIds[entry.groupId] =
                    max(lastSeenGroupIds[entry.groupId] ?? .min, entry.id)
            }
            return false
        }
        var added = false
        for entry in entries {
            let prev = lastSeenGroupIds[entry.groupId] ?? .min
            if entry.id <= prev { continue }
            lastSeenGroupIds[entry.groupId] = max(prev, entry.id)
            if suppress { continue }
            if entry.outgoing { continue }
            if let fromId = entry.fromId, mutedIds.contains(fromId) { continue }
            if entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            pending.append(.group(entry, groupName: groupNames[entry.groupId]))
            added = true
        }
        if suppress {
            pending.removeAll { if case .group = $0 { return true }; return false }
            return false
        }
        return added
    }

    func remainingDelayMs(nowMs: Int64) -> Int64 {
        if pending.isEmpty { return 0 }
        if lastEmitMs == .min { return throttleMs }
        return max(0, throttleMs - max(0, nowMs - lastEmitMs))
    }

    /// Flushes if the throttle window elapsed (or forced).
    /// All-chat and all-group snapshots use their exact
    /// formatters; a mixed snapshot speaks the burst count
    /// with the latest sender/body, as Android does.
    func flush(nowMs: Int64, force: Bool = false) -> String? {
        if pending.isEmpty { return nil }
        if !force && lastEmitMs != .min && (nowMs - lastEmitMs) < throttleMs {
            return nil
        }
        let snapshot = pending
        pending.removeAll()
        lastEmitMs = nowMs
        let chatEntries: [AccessibleChatEntry] = snapshot.compactMap {
            if case .chat(let entry) = $0 { return entry }
            return nil
        }
        if chatEntries.count == snapshot.count {
            return AccessibleControlsDefaults.formatCoalescedChatAnnouncement(
                entries: chatEntries, labels: labels
            )
        }
        let groupItems: [(GroupChatEntry, String?)] = snapshot.compactMap {
            if case .group(let entry, let name) = $0 { return (entry, name) }
            return nil
        }
        if groupItems.count == snapshot.count {
            var names: [UUID: String] = [:]
            for (entry, name) in groupItems {
                if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty {
                    names[entry.groupId] = name
                }
            }
            return LiveRegionsPanelFocusPolicy.formatCoalescedGroupChatAnnouncement(
                entries: groupItems.map(\.0), groupNames: names,
                labels: labels
            )
        }
        switch snapshot[snapshot.count - 1] {
        case .chat(let entry):
            let sender = entry.fromName.trimmingCharacters(in: .whitespaces).isEmpty
                ? "Unknown" : entry.fromName
            let body = AccessibleControlsDefaults.formatChatBodyText(entry: entry)
            return labels.newMessagesLatest(
                count: snapshot.count, sender: sender, body: body
            )
        case .group(let entry, _):
            let sender = entry.fromName.trimmingCharacters(in: .whitespaces).isEmpty
                ? "Unknown" : entry.fromName
            return labels.newMessagesLatest(
                count: snapshot.count, sender: sender, body: entry.text
            )
        }
    }
}

// MARK: - Auto-Pilot / waypoint transition announcements

struct AutoPilotTransitionSnapshot: Equatable {
    let key: String
    let active: Bool
    let activeAnnouncement: String?
    let stoppedAnnouncement: String
}

/// Mirror cycle 830 (iOS): localized Auto-Pilot VoiceOver
/// announcement templates, mirroring Android
/// 8940b465..89689b88 `AutoPilotAnnouncementLabels` +
/// `world_minimap_autopilot_*` (7 keys x11 locales).
/// English defaults preserve the pre-existing announcements
/// exactly; `localized(in:)` resolves the catalog at
/// announcement-build time (single-window touch shell,
/// VoiceOver polite live region — no macOS parameters), so
/// a locale change re-resolves instead of freezing a String.
/// Degradation follows the cycle-822 planet-label rule: a
/// blank, raw-key, stray-`%`, placeholder-less named, or
/// control-character template falls back to English (keeping
/// the name) rather than reaching VoiceOver raw, and
/// substitution is literal so a `%` in a name is never a
/// specifier. No live minimap strip call site exists yet on
/// iOS — wiring lands with that surface, no fake caller.
struct AutoPilotAnnouncementLabels: Equatable {
    var active = "Autopilot Active"
    var stopped = "Auto-Pilot stopped"
    var following = "Following %1$@"
    var walkingTo = "Walking to %1$@"
    var arrived = "Arrived at %1$@"
    var walkingToWaypoint = "Walking to waypoint %1$@"
    var waypointEnded = "Waypoint navigation ended"

    static let english = AutoPilotAnnouncementLabels()

    static func localized(in locale: Locale) -> AutoPilotAnnouncementLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> AutoPilotAnnouncementLabels {
        AutoPilotAnnouncementLabels(
            active: plain(
                localized(L10n.Shell.Minimap.autopilotActive),
                fallback: english.active
            ),
            stopped: plain(
                localized(L10n.Shell.Minimap.autopilotAnnounceStopped),
                fallback: english.stopped
            ),
            following: template(
                localized(L10n.Shell.Minimap.autopilotAnnounceFollowing),
                fallback: english.following
            ),
            walkingTo: template(
                localized(L10n.Shell.Minimap.autopilotAnnounceWalkingTo),
                fallback: english.walkingTo
            ),
            arrived: template(
                localized(L10n.Shell.Minimap.autopilotAnnounceArrived),
                fallback: english.arrived
            ),
            walkingToWaypoint: template(
                localized(
                    L10n.Shell.Minimap.autopilotAnnounceWalkingToWaypoint
                ),
                fallback: english.walkingToWaypoint
            ),
            waypointEnded: plain(
                localized(
                    L10n.Shell.Minimap.autopilotAnnounceWaypointEnded
                ),
                fallback: english.waypointEnded
            )
        )
    }

    private static func plain(_ value: String, fallback: String) -> String {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              !trimmed.contains("%"),
              !trimmed.hasPrefix("shell.minimap."),
              !trimmed.hasPrefix("world_minimap_"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return fallback }
        return trimmed
    }

    private static func template(
        _ value: String, fallback: String
    ) -> String {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let placeholder = trimmed.contains("%1$@") ? "%1$@" : "%1$s"
        let parts = trimmed.components(separatedBy: placeholder)
        guard parts.count == 2,
              !parts[0].contains("%"),
              !parts[1].contains("%"),
              !trimmed.hasPrefix("shell.minimap."),
              !trimmed.hasPrefix("world_minimap_"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return fallback }
        return parts[0] + "%1$@" + parts[1]
    }

    /// Literal placeholder substitution (never String(format:)
    /// with the name near the format position).
    func render(_ template: String, name: String) -> String {
        template.replacingOccurrences(of: "%1$@", with: name)
    }
}

enum AutoPilotAnnouncementHelper {
    static func snapshot(
        for state: AutoPilotState,
        labels: AutoPilotAnnouncementLabels = .english
    ) -> AutoPilotTransitionSnapshot {
        switch state {
        case .idle:
            return AutoPilotTransitionSnapshot(
                key: "autopilot:idle", active: false,
                activeAnnouncement: nil,
                stoppedAnnouncement: labels.stopped
            )
        case .following(let targetId, let targetName, _):
            return AutoPilotTransitionSnapshot(
                key: "autopilot:following:\(targetId.uuidString.lowercased())",
                active: true,
                activeAnnouncement: labels.render(
                    labels.following, name: targetName
                ),
                stoppedAnnouncement: labels.stopped
            )
        case .walkingTo(let label, let targetX, let targetY, _, _):
            return AutoPilotTransitionSnapshot(
                key: "autopilot:walking:\(label):\(Int(targetX.rounded())):\(Int(targetY.rounded()))",
                active: true,
                activeAnnouncement: labels.render(
                    labels.walkingTo, name: label
                ),
                stoppedAnnouncement: labels.render(
                    labels.arrived, name: label
                )
            )
        }
    }

    /// Waypoint wins over Auto-Pilot state when present;
    /// blank label falls back to "(x, y)".
    static func snapshot(
        waypointLabel: String?,
        waypointX: Float?,
        waypointY: Float?,
        autoPilotState: AutoPilotState,
        labels: AutoPilotAnnouncementLabels = .english
    ) -> AutoPilotTransitionSnapshot {
        guard let waypointX, let waypointY else {
            return snapshot(for: autoPilotState, labels: labels)
        }
        let destLabel: String
        if let waypointLabel,
           !waypointLabel.trimmingCharacters(in: .whitespaces).isEmpty {
            destLabel = waypointLabel
        } else {
            destLabel = "(\(Int(waypointX.rounded())), \(Int(waypointY.rounded())))"
        }
        return AutoPilotTransitionSnapshot(
            key: "waypoint:\(destLabel):\(Int(waypointX.rounded())):\(Int(waypointY.rounded()))",
            active: true,
            activeAnnouncement: labels.render(
                labels.walkingToWaypoint, name: destLabel
            ),
            stoppedAnnouncement: labels.waypointEnded
        )
    }
}

/// Emits polite speech only on discrete transitions; repeated
/// snapshots (10 Hz distance ticks, same key) never re-speak.
/// The stopped message is the previous active snapshot's.
final class AutoPilotAnnouncementTracker {
    private var lastKey: String?
    private var wasActive = false
    private var lastStoppedMessage: String

    init(labels: AutoPilotAnnouncementLabels = .english) {
        lastStoppedMessage = labels.stopped
    }

    func onTransition(_ snapshot: AutoPilotTransitionSnapshot) -> String? {
        if snapshot.key == lastKey { return nil }
        let prevWasActive = wasActive
        lastKey = snapshot.key
        wasActive = snapshot.active
        if snapshot.active {
            lastStoppedMessage = snapshot.stoppedAnnouncement
            return snapshot.activeAnnouncement
        }
        return prevWasActive ? lastStoppedMessage : nil
    }
}

// MARK: - MCP approval announcements

enum McpHudAnnouncementDefaults {
    static let expiryWarningThresholdSec: Int64 = 10

    static func formatExpiryWarningAnnouncement(
        toolTitle: String, remainingSec: Int64
    ) -> String {
        "\(max(1, remainingSec)) seconds remaining to approve or deny \(toolTitle)."
    }

    static func formatKillSwitchAlert() -> String {
        "MCP emergency kill switch engaged. All agent actions halted."
    }

    static func formatPendingCountStatus(pendingCount: Int) -> String {
        switch pendingCount {
        case 0: return "No pending MCP approvals."
        case 1: return "1 pending MCP approval."
        default: return "\(pendingCount) pending MCP approvals."
        }
    }
}

/// At most one expiry warning per approval request (one
/// instance per request id), when the countdown first reaches
/// the 10 s threshold; 500 ms ticks never spam speech.
final class McpApprovalExpiryTracker {
    private var warned = false

    func onTick(remainingSec: Int64, toolTitle: String) -> String? {
        if warned || remainingSec <= 0
            || remainingSec > McpHudAnnouncementDefaults.expiryWarningThresholdSec {
            return nil
        }
        warned = true
        return McpHudAnnouncementDefaults.formatExpiryWarningAnnouncement(
            toolTitle: toolTitle, remainingSec: remainingSec
        )
    }
}

// MARK: - Slash-command dispatch result

/// Structured dispatch outcome: valid commands announce
/// politely, unmatched resident queries/errors assertively,
/// and error preserves the input text (clearInput false).
enum SlashCommandDispatchResult: Equatable {
    case ignored
    case chatSent
    case status(message: String)
    case error(message: String, clearInput: Bool = false)

    var clearInput: Bool {
        switch self {
        case .ignored: return false
        case .chatSent, .status: return true
        case .error(_, let clear): return clear
        }
    }

    enum AnnouncementKind: Equatable {
        case none
        case polite
        case assertive
    }

    var announcement: (kind: AnnouncementKind, message: String?) {
        switch self {
        case .ignored, .chatSent:
            return (.none, nil)
        case .status(let message):
            return (.polite, message)
        case .error(let message, _):
            return (.assertive, message)
        }
    }
}

// MARK: - Non-modal panel focus decision

/// Pure transfer/restore decision for a non-modal panel
/// (WCAG 2.4.3 / G59), in iOS parameters: element ids for
/// @AccessibilityFocusState, single window, no keyboard
/// focus ring. Transfer on mount or focus-key change;
/// restore on dispose only if a transfer happened and the
/// restore target is still present.
struct NonModalPanelFocusPolicy: Equatable {
    private(set) var focusedPanelId: String?
    private var lastFocusKey: String?

    enum Action: Equatable {
        case none
        case transfer(panelId: String)
        case restore(elementId: String)
    }

    mutating func panelMounted(
        panelId: String, focusKey: String
    ) -> Action {
        if focusedPanelId == panelId && lastFocusKey == focusKey {
            return .none
        }
        focusedPanelId = panelId
        lastFocusKey = focusKey
        return .transfer(panelId: panelId)
    }

    mutating func panelDisposed(
        panelId: String, restoreElementId: String?, restoreTargetPresent: Bool
    ) -> Action {
        guard focusedPanelId == panelId else { return .none }
        focusedPanelId = nil
        lastFocusKey = nil
        guard let restoreElementId, restoreTargetPresent else { return .none }
        return .restore(elementId: restoreElementId)
    }
}
