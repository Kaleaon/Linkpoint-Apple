// SocialActionsGateway.swift — Pure-Swift protocol-typed gateway for
// resident social actions (teleport offers/requests, friendship offers,
// friend removal, friend rights, and avatar mute-list synchronization),
// plus persistent mute-list storage and destructive-action confirmation
// specs.
//
// Follows the CapabilityGateways.swift pattern: `SocialChatStore` owns
// all resident social actions and delegates wire dispatch to its
// `SocialActionsGateway` (wired to live `linkpoint_base.ViewerSession`
// verbs by `SessionBridge`).

import Foundation

/// Outcome of a resident social action dispatched through
/// `SocialActionsGateway` and `SocialChatStore`.
enum SocialActionResult: Equatable, Sendable {
    /// The action was dispatched to the live session (or applied locally).
    case succeeded(message: String)
    /// The runtime does not yet export the underlying protocol verb.
    case unsupported(reason: String)
    /// No active grid session is connected.
    case disconnected(reason: String)
    /// The request was rejected by local validation (for example, targeting self).
    case rejected(reason: String)
    /// The live dispatch failed with an explicit error message.
    case failed(reason: String)

    var isSuccess: Bool {
        if case .succeeded = self { return true }
        return false
    }

    var statusMessage: String {
        switch self {
        case .succeeded(let message):
            return message
        case .unsupported(let reason),
             .disconnected(let reason),
             .rejected(let reason),
             .failed(let reason):
            return reason
        }
    }
}

/// Protocol-typed gateway for resident social actions backed by
/// `linkpoint_base.ViewerSession` in live app builds and injectable mocks
/// in pure-Swift unit tests.
protocol SocialActionsGateway {
    /// Honest capability availability for social actions.
    var capabilityStatus: CapabilityAvailability { get }

    /// Whether IM dialog-26 `TeleportRequest` sending is supported by the
    /// underlying runtime.
    var supportsTeleportRequest: Bool { get }

    /// Send a `StartLure` teleport offer to `toId`.
    func offerTeleport(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult

    /// Send an IM dialog-26 `TeleportRequest` to `toId` asking for a lure.
    func requestTeleport(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult

    /// Send an IM dialog-38 friendship offer to `toId`.
    func offerFriendship(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult

    /// Send `TerminateFriendship` (Low 300) for `friendId`.
    func terminateFriendship(friendId: UUID, hasSession: Bool) -> SocialActionResult

    /// Send `GrantUserRights` (Low 320) for `friendId` with a clamped
    /// `RadarFriendRights` bitmask.
    func grantUserRights(friendId: UUID, rightsMask: Int, hasSession: Bool) -> SocialActionResult

    /// Add `agentId` to the grid mute list (`UpdateMuteListEntry`).
    func muteAvatar(agentId: UUID, name: String, hasSession: Bool) -> SocialActionResult

    /// Remove `agentId` from the grid mute list (`RemoveMuteListEntry`).
    func unmuteAvatar(agentId: UUID, name: String, hasSession: Bool) -> SocialActionResult

    /// Request a fresh mute-list sync from the grid (`MuteListRequest`).
    func requestMuteList(hasSession: Bool)
}

/// Default pure-Swift fallback gateway used before `SessionBridge` wires
/// live `ViewerSession` verbs (or in unit tests without a mock gateway).
struct PendingBaseSocialActionsGateway: SocialActionsGateway {
    static let disconnectedReason = "Not connected to Second Life."
    static let unsupportedReason = "This social action requires a live grid session."

    var capabilityStatus: CapabilityAvailability { .pendingBase }
    var supportsTeleportRequest: Bool { false }

    func offerTeleport(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult {
        _ = (toId, message)
        guard hasSession else { return .disconnected(reason: Self.disconnectedReason) }
        return .unsupported(reason: Self.unsupportedReason)
    }

    func requestTeleport(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult {
        _ = (toId, message)
        guard hasSession else { return .disconnected(reason: Self.disconnectedReason) }
        return .unsupported(reason: Self.unsupportedReason)
    }

    func offerFriendship(toId: UUID, message: String, hasSession: Bool) -> SocialActionResult {
        _ = (toId, message)
        guard hasSession else { return .disconnected(reason: Self.disconnectedReason) }
        return .unsupported(reason: Self.unsupportedReason)
    }

    func terminateFriendship(friendId: UUID, hasSession: Bool) -> SocialActionResult {
        _ = friendId
        guard hasSession else { return .disconnected(reason: Self.disconnectedReason) }
        return .unsupported(reason: Self.unsupportedReason)
    }

    func grantUserRights(friendId: UUID, rightsMask: Int, hasSession: Bool) -> SocialActionResult {
        _ = (friendId, rightsMask)
        guard hasSession else { return .disconnected(reason: Self.disconnectedReason) }
        return .unsupported(reason: Self.unsupportedReason)
    }

    func muteAvatar(agentId: UUID, name: String, hasSession: Bool) -> SocialActionResult {
        _ = (agentId, name)
        guard hasSession else { return .disconnected(reason: Self.disconnectedReason) }
        return .unsupported(reason: Self.unsupportedReason)
    }

    func unmuteAvatar(agentId: UUID, name: String, hasSession: Bool) -> SocialActionResult {
        _ = (agentId, name)
        guard hasSession else { return .disconnected(reason: Self.disconnectedReason) }
        return .unsupported(reason: Self.unsupportedReason)
    }

    func requestMuteList(hasSession: Bool) {
        _ = hasSession
    }
}

// MARK: - Persistent Resident Mute Store

/// One muted resident persisted locally and reconciled with the grid mute list.
struct MutedResidentRecord: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    let mutedAtMs: Int64

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? id.uuidString : trimmed
    }
}

/// Pure-Swift persistent mute store keyed per account (`gridKey` + avatar name).
/// Persists across reconnects in `UserDefaults`, reconciles with grid mute-list
/// snapshots, and filters local chat, group chat, and 1:1 IM entries.
final class ResidentMuteStore {
    private static let keyPrefix = "linkpoint.muted_residents.v1."

    private let defaults: UserDefaults
    private var accountKey: String?
    private(set) var entries: [MutedResidentRecord] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Bind the store to an account and load any persisted mutes for it.
    func bindAccount(gridKey: String, avatarName: String) {
        let normalizedGrid = gridKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedName = avatarName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let key = "\(Self.keyPrefix)\(normalizedGrid).\(normalizedName)"
        accountKey = key
        entries = load(forKey: key)
    }

    /// Check whether a resident is muted by UUID (preferred) or case-insensitive name.
    func isMuted(agentId: UUID?, name: String? = nil) -> Bool {
        // Mirror cycle 1080 (Android 4c91bf99 silence
        // codec): the nil UUID is no identity. A stored
        // nil entry matched every nil-sender row, so
        // unattributed chat was filtered as if muted.
        // Partial-zero UUIDs are real ids and still match.
        if let agentId, agentId != MuteListPolicy.zeroUUID,
           entries.contains(where: { $0.id == agentId }) {
            return true
        }
        if let rawName = name?.trimmingCharacters(in: .whitespacesAndNewlines), !rawName.isEmpty {
            let lower = rawName.lowercased()
            if entries.contains(where: { !$0.name.isEmpty && $0.name.lowercased() == lower }) {
                return true
            }
        }
        return false
    }

    /// Add or update a muted resident and persist immediately.
    @discardableResult
    func mute(agentId: UUID, name: String, nowMs: Int64) -> MutedResidentRecord {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let record = MutedResidentRecord(
            id: agentId,
            name: trimmedName.isEmpty ? agentId.uuidString : trimmedName,
            mutedAtMs: nowMs
        )
        entries.removeAll { $0.id == agentId }
        guard agentId != MuteListPolicy.zeroUUID else {
            // Cycle 1080: never store a nil mute; the
            // returned record is unpersisted. Any legacy
            // nil entry is dropped above and saved out.
            persist()
            return record
        }
        entries.append(record)
        entries.sort {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
        persist()
        return record
    }

    /// Remove a muted resident by UUID and persist immediately.
    /// Returns the removed record if the resident was muted.
    @discardableResult
    func unmute(agentId: UUID) -> MutedResidentRecord? {
        guard let index = entries.firstIndex(where: { $0.id == agentId }) else {
            return nil
        }
        let removed = entries.remove(at: index)
        persist()
        return removed
    }

    /// Reconcile the store with a grid-authoritative mute list snapshot.
    /// Returns the merged entries sorted alphabetically by display name.
    @discardableResult
    func reconcileFromGrid(_ gridEntries: [MutedResidentRecord]) -> [MutedResidentRecord] {
        var byId: [UUID: MutedResidentRecord] = [:]
        for entry in gridEntries
        where entry.id != MuteListPolicy.zeroUUID {
            byId[entry.id] = entry
        }
        entries = byId.values.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
        persist()
        return entries
    }

    /// Filter incoming local chat entries, preserving system notices and outgoing lines.
    func filterLocalChat(_ rows: [LocalChatEntry]) -> [LocalChatEntry] {
        guard !entries.isEmpty else { return rows }
        return rows.filter { entry in
            if entry.outgoing || entry.kind == .system {
                return true
            }
            return !isMuted(agentId: entry.fromId, name: entry.fromName)
        }
    }

    /// Filter incoming group chat entries, preserving outgoing lines.
    func filterGroupChat(_ rows: [GroupChatEntry]) -> [GroupChatEntry] {
        guard !entries.isEmpty else { return rows }
        return rows.filter { entry in
            if entry.outgoing {
                return true
            }
            return !isMuted(agentId: entry.fromId, name: entry.fromName)
        }
    }

    /// Filter incoming 1:1 IM entries, preserving outgoing messages.
    /// Ungated (s1389): `ImChatEntry` is platform-neutral and the
    /// macOS app target's `applyImChatEntries` caller is
    /// `!SWIFT_PACKAGE`, so a UIKit gate left macOS without the
    /// member (ffed02da Appetize macOS job 153516881613).
    func filterImChat(_ rows: [ImChatEntry]) -> [ImChatEntry] {
        guard !entries.isEmpty else { return rows }
        return rows.filter { entry in
            if entry.outgoing {
                return true
            }
            let senderId = entry.fromId ?? entry.partnerId
            return !isMuted(agentId: senderId, name: entry.fromName)
        }
    }

    private func load(forKey key: String) -> [MutedResidentRecord] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([MutedResidentRecord].self, from: data) else {
            return []
        }
        return decoded
            .filter { $0.id != MuteListPolicy.zeroUUID }
            .sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    private func persist() {
        guard let key = accountKey,
              let data = try? JSONEncoder().encode(
                  entries.filter {
                      $0.id != MuteListPolicy.zeroUUID
                  }) else {
            return
        }
        defaults.set(data, forKey: key)
    }
}

// MARK: - Destructive Social Action Confirmation Policy

/// Destructive resident social actions that require explicit user
/// confirmation before dispatch, reusing `ConfirmDestructiveSpec` from
/// `ConfirmDestructiveUndoPolicy.swift`.
enum SocialDestructiveAction: Equatable {
    case removeFriend(id: UUID, name: String)
    case muteResident(id: UUID, name: String)
    case grantModifyObjects(id: UUID, name: String)
}

enum SocialDestructiveConfirmationPolicy {
    static func spec(for action: SocialDestructiveAction) -> ConfirmDestructiveSpec {
        switch action {
        case .removeFriend(_, let name):
            let display = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "this resident" : name
            return ConfirmDestructiveSpec(
                title: "Remove Friend?",
                message: "Removes \(display) from your friends list and revokes shared friend permissions. This action runs on the grid.",
                confirmLabel: "Remove Friend",
                confirmAccessibilityId: "social_remove_friend_confirm"
            )
        case .muteResident(_, let name):
            let display = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "this resident" : name
            return ConfirmDestructiveSpec(
                title: "Mute \(display)?",
                message: "Hides future local chat, IMs, and voice from \(display) and syncs the mute to the grid.",
                confirmLabel: "Mute Resident",
                confirmAccessibilityId: "social_mute_resident_confirm"
            )
        case .grantModifyObjects(_, let name):
            let display = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "this resident" : name
            return ConfirmDestructiveSpec(
                title: "Allow Object Modification?",
                message: "Allows \(display) to edit, delete, or take your objects in-world. This permission takes effect on the grid immediately.",
                confirmLabel: "Grant Permission",
                confirmAccessibilityId: "social_grant_modify_objects_confirm"
            )
        }
    }
}
