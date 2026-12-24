// Linkpoint for iOS — group chat sessions, group notices, and
// interactive pending offer cards (Android PR #5 mirror, cycle 82).
//
// PR #5 ("feat: group chat sessions, group notices, and interactive
// pending offer cards", Linkpoint-Android merge 0637ec86, parents
// 1440e2c4 + 92215f6c, merged 2026-12-02T20:37:27Z) landed its core
// half in the ANDROID TRUNK core (ViewerSession.kt / Models.kt /
// Messages.kt / Wire.kt / Caps.kt / Ics.kt), NOT in linkpoint-base
// commonMain — so this shell wires against the BASE surface that
// already exists, and records the trunk-only core behaviour as base
// follow-ups (B82-1…B82-4 in docs/GROUP-CHAT-NOTICES-OFFERS-IOS.md).
// Nothing here re-implements the core in Swift: the session, the
// group store and the wire verbs all live in linkpoint-base.
//
// BASE SURFACE THIS SHELL USES (verified read-only against
// base-seed, NOT assumed — see the parity spec for file:line pins):
// - `session.groups` — [GroupInfo] membership list (id / name /
//   acceptNotices / powers / insigniaId / contribution /
//   listInProfile).
// - `session.groupStore.chats` — [Uuid: GroupChatSession]; a group
//   session's id IS its group id; `joined` is true once the sim
//   confirmed the start (ChatterBoxSessionStartReply).
// - `session.groupStore.notices` — [Uuid: GroupNotice] full notices
//   by notice id; the pushed-notice IM path (dialog 32) and the
//   requested-notice path (dialog 37) feed this ONE store,
//   deduplicated by id. `session.groupStore.noticeLists` holds the
//   per-group summaries (GroupNoticesListReply, Low 59).
// - `session.groupStore.invites` — unanswered ChatterBox
//   invitations (GroupChatInvite).
// - `session.chat` — [ChatEntry]; group traffic lands here as
//   ChatKind.IM with sessionId == the group id (dialog 17
//   SESSION_SEND, and fromGroup dialog 0) — there is NO separate
//   base groupChat flow. The transcript filters `chat` by
//   sessionId, exactly as the trunk's GroupsChat filters its own
//   groupChat map; a group line NEVER appears in the 1-to-1 list.
// - `session.offers` — [PendingOffer]; the base subclasses are
//   Lure / Friend / Inventory / GroupInvite / ScriptDialog /
//   ScriptPermissions / LoadUrl. The trunk's names differ:
//   InventoryOffer == base Inventory, GroupInvitation == base
//   GroupInvite (the trunk's `fromAgentId` == base `fromId`).
// - Verbs: openGroupChat / sendGroupChat / leaveGroupChat /
//   requestGroupNotices / requestGroupNotice / sendGroupNotice /
//   respondToGroupNoticeAttachment / acceptOffer / declineOffer /
//   acceptGroupChatInvite / dismissGroupChatInvite /
//   setGroupAcceptNotices. Dialog numbers (base ImDialog, the
//   trunk's values match): SESSION_GROUP_START 15, SESSION_SEND
//   17, SESSION_DROP 18 (the trunk calls it SESSION_LEAVE —
//   same value), GROUP_NOTICE 32, GROUP_NOTICE_INVENTORY_ACCEPTED
//   33, GROUP_NOTICE_INVENTORY_DECLINED 34, GROUP_INVITATION 3,
//   INVENTORY_OFFERED 4, TASK_INVENTORY_OFFERED 9,
//   FRIENDSHIP_OFFERED 38, LURE_USER 22.
// - The base has NO attachment state on GroupNotice (the trunk's
//   NoticeAttachmentState AVAILABLE/ACCEPTED/DECLINED is
//   trunk-side): the shell tracks accepted/declined notice ids
//   locally in the bridge (see SessionBridge.groupChat), never
//   claimed as core state.
//
// iOS parameters honoured here (never a copy of the Android UI):
// - Touch-first, single-window phone/tablet: the Groups tab is a
//   NavigationStack list → session view (no multi-window, no
//   desktop menu bar — contrast macOS, which gets its own shell).
// - Safe areas: the session view lays out inside the safe area;
//   only the theme background extends under it.
// - Lifecycle: no background keepalive is assumed — a group
//   session opened here is re-opened on return when the bridge
//   re-reads session state; the view never claims a session is
//   live while the app was suspended.
// - .ics export is a ShareLink over a temp file (no EventKit
//   dependency, no calendar write without the resident's tap).
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. This file compiles under
// Xcode when the linkpoint-base XCFramework is linked — it has never
// been compiled here. Do not present a Linux-side check as an
// Apple build.

import Foundation
#if canImport(CoreTransferable)
    import CoreTransferable
#endif
#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

// MARK: - Trunk bounds (documented, NOT enforced here)

/// The trunk's bound on simultaneously open group sessions
/// (`MAX_ACTIVE_GROUP_SESSIONS = 16`, ViewerSession.kt): opening a
/// 17th evicts the oldest via SESSION_LEAVE (dialog 18). The BASE
/// has no cap — `openGroupChat` just notes the session — so this
/// shell cannot enforce it; the eviction is base follow-up B82-1.
/// The constant is pinned here so the bound is visible to the
/// shell and the vectors, not silently dropped.
enum GroupChatBounds {
    /// Trunk cap on open group sessions (see B82-1).
    static let maxActiveGroupSessions = 16
    /// Trunk cap on stored notices (`MAX_GROUP_NOTICES = 100`,
    /// drop-oldest; base GroupStore is unbounded — B82-1).
    static let maxGroupNotices = 100
    /// Trunk cap on lines kept per group session
    /// (`MAX_GROUP_CHAT_PER_SESSION = 500`; base `chat` is capped
    /// at 1000 lines TOTAL — B82-1).
    static let maxGroupChatPerSession = 500
}

/// Bounds and pure participant-validation helpers for ad-hoc ChatterBox
/// conference IMs (Firestorm / Second Life cap: 2 to 20 invited residents).
enum ConferenceImBounds {
    static let minParticipants = 2
    static let maxParticipants = 20
}

enum ConferenceImSelectionPolicy {
    /// Deduplicates participant IDs in selection order, excludes `selfId`, and
    /// clamps to `ConferenceImBounds.maxParticipants` (20).
    static func normalizedParticipants(
        _ participantIds: [UUID],
        excluding selfId: UUID? = nil
    ) -> [UUID] {
        var seen: Set<UUID> = []
        var result: [UUID] = []
        for id in participantIds {
            if let selfId, id == selfId { continue }
            guard seen.insert(id).inserted else { continue }
            result.append(id)
            if result.count >= ConferenceImBounds.maxParticipants {
                break
            }
        }
        return result
    }

    static func canStart(
        participantIds: [UUID],
        excluding selfId: UUID? = nil
    ) -> Bool {
        let count = normalizedParticipants(participantIds, excluding: selfId).count
        return count >= ConferenceImBounds.minParticipants
            && count <= ConferenceImBounds.maxParticipants
    }

    static func defaultTitle(forNames names: [String]) -> String {
        let cleaned = names
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return "Conference" }
        if cleaned.count <= 2 {
            return cleaned.joined(separator: ", ")
        }
        let head = cleaned.prefix(2).joined(separator: ", ")
        return "\(head) +\(cleaned.count - 2)"
    }
}

// MARK: - Shell models (mirrors of the base rows)

/// One line of a group chat session, built from a base `ChatEntry`
/// whose sessionId is the group id. The trunk's `GroupChatEntry`
/// (Models.kt) has the same fields; the id is the base chat row's
/// id (a chat-row sequence number, NOT a UUID — the trunk's
/// GroupChatEntry.id is a Long for the same reason).
struct GroupChatEntry: Identifiable, Equatable, ChatTranscriptLine {
    let id: Int64
    let groupId: UUID
    let fromId: UUID?
    let fromName: String
    let text: String
    let outgoing: Bool
    let timestampMs: Int64
    /// True when the grid held the message for offline delivery.
    let offline: Bool
    /// True when this line is a row of the chat service's stored
    /// history (base ChatEntry.history, U-54) — never a mention,
    /// never a notification.
    let history: Bool
    /// True when this live incoming line mentions the signed-in
    /// resident (mirror cycle 139) — the transcript highlights it.
    let isMention: Bool
}

/// A group chat session the base knows about, from
/// `groupStore.chats`: the session id IS the group id, and `joined`
/// is true once the simulator confirmed the start.
struct GroupChatSessionRow: Identifiable, Equatable {
    /// The session id — for a group session, the group id.
    let id: UUID
    let name: String?
    let joined: Bool
}

/// Whether the resident has answered a notice's attachment. The
/// base `GroupNotice` carries NO attachment state, so this is
/// shell-local (SessionBridge keeps the accepted/declined notice
/// ids; the trunk's NoticeAttachmentState is the same three
/// values, trunk-side).
enum GroupNoticeAttachmentState: Equatable, Sendable {
    case available
    case accepted
    case declined
}

/// One full group notice for the card, built from a base
/// `GroupNotice` (dialog 32 pushed / dialog 37 requested — the
/// subject + "|" + body text split and the attachment bucket
/// decode already happened in the base's `groupNoticeFromIm`).
/// `groupName` is resolved by the bridge from the membership
/// list, "—" when the group is unknown; `timestampMs` is the
/// base's `timestampSec` × 1000 (the trunk's GroupNotice carries
/// milliseconds).
struct GroupNoticeRow: Identifiable, Equatable, Sendable {
    /// The notice id (the IM session id).
    let id: UUID
    let groupId: UUID
    let groupName: String
    let fromName: String
    let subject: String
    let body: String
    let timestampMs: Int64
    let hasAttachment: Bool
    let attachmentAssetType: Int?
    let attachmentName: String?
    /// Shell-local answer state (see GroupNoticeAttachmentState).
    var attachmentState: GroupNoticeAttachmentState
}

/// One historical group notice summary from `session.groupStore.noticeLists`
/// (`GroupNoticesListReply`, Low 59). The full body and attachment item name
/// are fetched on demand via `requestGroupNotice(noticeId:)`.
struct GroupNoticeSummaryRow: Identifiable, Equatable, Sendable {
    let id: UUID
    let groupId: UUID
    let groupName: String
    let fromName: String
    let subject: String
    let timestampMs: Int64
    let hasAttachment: Bool
    let attachmentAssetType: Int?
}

/// Unified chronological row for the group notices panel, deduplicated by
/// notice UUID so live notices and fetched historical notices never render
/// duplicates. Full notices take precedence over summaries with the same UUID.
enum GroupNoticeListItem: Identifiable, Equatable, Sendable {
    case full(GroupNoticeRow)
    case summary(GroupNoticeSummaryRow)

    var id: UUID {
        switch self {
        case .full(let row): return row.id
        case .summary(let row): return row.id
        }
    }

    var groupId: UUID {
        switch self {
        case .full(let row): return row.groupId
        case .summary(let row): return row.groupId
        }
    }

    var groupName: String {
        switch self {
        case .full(let row): return row.groupName
        case .summary(let row): return row.groupName
        }
    }

    var fromName: String {
        switch self {
        case .full(let row): return row.fromName
        case .summary(let row): return row.fromName
        }
    }

    var subject: String {
        switch self {
        case .full(let row): return row.subject
        case .summary(let row): return row.subject
        }
    }

    var timestampMs: Int64 {
        switch self {
        case .full(let row): return row.timestampMs
        case .summary(let row): return row.timestampMs
        }
    }

    var hasAttachment: Bool {
        switch self {
        case .full(let row): return row.hasAttachment
        case .summary(let row): return row.hasAttachment
        }
    }

    var attachmentAssetType: Int? {
        switch self {
        case .full(let row): return row.attachmentAssetType
        case .summary(let row): return row.attachmentAssetType
        }
    }

    var fullNotice: GroupNoticeRow? {
        if case .full(let row) = self { return row }
        return nil
    }

    var summaryNotice: GroupNoticeSummaryRow? {
        if case .summary(let row) = self { return row }
        return nil
    }
}

/// Inline status feedback for notice list fetches and notice sends.
struct GroupNoticeStatusFeedback: Equatable, Sendable {
    let message: String
    let isError: Bool
}

/// Selected inventory attachment for composing a new group notice.
struct GroupNoticeAttachmentSelection: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let assetType: Int
}

/// Validation errors for composing a group notice.
enum GroupNoticeComposerValidationError: Equatable, Sendable {
    case emptySubject
    case bodyTooLong(currentCount: Int, maxLength: Int)

    var message: String {
        switch self {
        case .emptySubject:
            return "Enter a subject before sending the notice."
        case .bodyTooLong(let currentCount, let maxLength):
            return "Notice message is \(currentCount) characters (maximum \(maxLength))."
        }
    }
}

/// Validation result for the group notice composer.
struct GroupNoticeComposerValidationResult: Equatable, Sendable {
    let isValid: Bool
    let trimmedSubject: String
    let bodyCharacterCount: Int
    let remainingBodyCharacters: Int
    let error: GroupNoticeComposerValidationError?
}

/// Pure-Swift validator for the group notice composer matching Firestorm's
/// Groups - Notices tab rules (non-empty subject, 512-character body limit).
enum GroupNoticeComposerValidator {
    static let maxBodyLength = 512

    static func validate(subject: String, body: String) -> GroupNoticeComposerValidationResult {
        let trimmedSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let bodyCount = body.count
        let remaining = maxBodyLength - bodyCount

        if trimmedSubject.isEmpty {
            return GroupNoticeComposerValidationResult(
                isValid: false,
                trimmedSubject: trimmedSubject,
                bodyCharacterCount: bodyCount,
                remainingBodyCharacters: remaining,
                error: .emptySubject
            )
        }
        if bodyCount > maxBodyLength {
            return GroupNoticeComposerValidationResult(
                isValid: false,
                trimmedSubject: trimmedSubject,
                bodyCharacterCount: bodyCount,
                remainingBodyCharacters: remaining,
                error: .bodyTooLong(currentCount: bodyCount, maxLength: maxBodyLength)
            )
        }
        return GroupNoticeComposerValidationResult(
            isValid: true,
            trimmedSubject: trimmedSubject,
            bodyCharacterCount: bodyCount,
            remainingBodyCharacters: remaining,
            error: nil
        )
    }
}

/// Outcome of a `SocialChatStore.sendGroupNotice(...)` call.
enum GroupNoticeSendResult: Equatable, Sendable {
    case sent
    case unauthorized
    case validationFailed(GroupNoticeComposerValidationError)
    case disconnected
}

/// Pure-Swift helper for picking a single optional transferable inventory
/// item to attach to a group notice (landmarks, objects, notecards, textures,
/// and other transferable inventory items).
enum GroupNoticeAttachmentPickerLogic {
    static func defaultFolderId(in snapshot: InventorySnapshot) -> UUID? {
        snapshot.rootId
    }

    static func filterEntries(
        in snapshot: InventorySnapshot,
        currentFolderId: UUID,
        query: String
    ) -> InventoryVisibleEntries {
        InventorySharePickerPolicy.filterEntries(
            state: snapshot,
            currentFolderId: currentFolderId,
            query: query
        )
    }

    static func evaluateItem(
        in snapshot: InventorySnapshot,
        item: InventoryItemInfo
    ) -> InventoryShareCandidateEvaluation {
        InventorySharePickerPolicy.evaluateItem(state: snapshot, item: item)
    }

    static func canAttach(
        in snapshot: InventorySnapshot,
        item: InventoryItemInfo
    ) -> Bool {
        evaluateItem(in: snapshot, item: item).canShare
    }

    static func selection(
        for item: InventoryItemInfo
    ) -> GroupNoticeAttachmentSelection {
        let displayName = item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? assetTypeLabel(for: item.assetType)
            : item.name
        return GroupNoticeAttachmentSelection(
            id: item.id,
            name: displayName,
            assetType: item.assetType
        )
    }
}

/// Merges historical notice summaries from `noticeLists` with full notice rows
/// from `groupNotices`, deduplicated by notice UUID (full notices win over
/// summaries) and sorted newest first.
func mergeGroupNoticeItems(
    summariesByGroup: [UUID: [GroupNoticeSummaryRow]],
    fullNotices: [GroupNoticeRow],
    groupId: UUID? = nil,
    groupNames: [UUID: String] = [:]
) -> [GroupNoticeListItem] {
    var byId: [UUID: GroupNoticeListItem] = [:]

    if let groupId {
        for summary in summariesByGroup[groupId] ?? [] {
            let resolvedName = resolveNoticeGroupName(
                groupId: summary.groupId,
                fallback: summary.groupName,
                groupNames: groupNames
            )
            let normalized = GroupNoticeSummaryRow(
                id: summary.id,
                groupId: summary.groupId,
                groupName: resolvedName,
                fromName: summary.fromName,
                subject: summary.subject,
                timestampMs: summary.timestampMs,
                hasAttachment: summary.hasAttachment,
                attachmentAssetType: summary.attachmentAssetType
            )
            byId[summary.id] = .summary(normalized)
        }
    } else {
        for (_, summaries) in summariesByGroup {
            for summary in summaries {
                let resolvedName = resolveNoticeGroupName(
                    groupId: summary.groupId,
                    fallback: summary.groupName,
                    groupNames: groupNames
                )
                let normalized = GroupNoticeSummaryRow(
                    id: summary.id,
                    groupId: summary.groupId,
                    groupName: resolvedName,
                    fromName: summary.fromName,
                    subject: summary.subject,
                    timestampMs: summary.timestampMs,
                    hasAttachment: summary.hasAttachment,
                    attachmentAssetType: summary.attachmentAssetType
                )
                byId[summary.id] = .summary(normalized)
            }
        }
    }

    for notice in fullNotices {
        if let groupId, notice.groupId != groupId {
            continue
        }
        let resolvedName = resolveNoticeGroupName(
            groupId: notice.groupId,
            fallback: notice.groupName,
            groupNames: groupNames
        )
        let normalized = GroupNoticeRow(
            id: notice.id,
            groupId: notice.groupId,
            groupName: resolvedName,
            fromName: notice.fromName,
            subject: notice.subject,
            body: notice.body,
            timestampMs: notice.timestampMs,
            hasAttachment: notice.hasAttachment,
            attachmentAssetType: notice.attachmentAssetType,
            attachmentName: notice.attachmentName,
            attachmentState: notice.attachmentState
        )
        byId[notice.id] = .full(normalized)
    }

    return byId.values.sorted { lhs, rhs in
        if lhs.timestampMs != rhs.timestampMs {
            return lhs.timestampMs > rhs.timestampMs
        }
        return lhs.id.uuidString > rhs.id.uuidString
    }
}

private func resolveNoticeGroupName(
    groupId: UUID,
    fallback: String,
    groupNames: [UUID: String]
) -> String {
    if let resolved = groupNames[groupId], !resolved.isEmpty, resolved != "—" {
        return resolved
    }
    return fallback.isEmpty ? "—" : fallback
}

/// One unanswered chat-session invitation, from
/// `groupStore.invites`. A group session's invite has a sessionId
/// that is one of our groups; a conference invite's is not.
/// `voice` marks the voice-session form (no instantmessage block).
struct GroupChatInviteRow: Identifiable, Equatable {
    let id: UUID
    let sessionId: UUID
    let fromId: UUID
    let fromName: String
    let text: String
    let voice: Bool
}

/// Second Life group power bits (`roles_constants.h`) governing group notice
/// sending and receiving.
enum GroupNoticePowers {
    /// `GP_NOTICES_SEND` (`0x1ULL << 42`): Send group notices.
    static let sendNotices: UInt64 = 1 << 42
    /// `GP_NOTICES_RECEIVE` (`0x1ULL << 43`): Receive notices and view notice history.
    static let receiveNotices: UInt64 = 1 << 43
}

/// Outcome of attempting to send a group notice from `SocialChatStore`.
enum GroupNoticeSendOutcome: Equatable, Sendable {
    case sent
    case invalidInput(String)
    case unauthorized
    case unsupported
    case failed(String)
}

/// Pure-Swift validation rules for composing Second Life group notices
/// (dialog 32 `subject|body` wire limits from `panel_group_notices.xml`).
enum GroupNoticeComposerValidation {
    /// Maximum UTF-8 byte length for a group notice subject (`max_length_bytes="63"`).
    static let maxSubjectUtf8Bytes = 63
    /// Maximum UTF-8 byte length for a group notice message body (`max_length="511"`).
    static let maxBodyUtf8Bytes = 511

    struct ValidatedDraft: Equatable, Sendable {
        let subject: String
        let body: String
    }

    enum ValidationResult: Equatable, Sendable {
        case valid(ValidatedDraft)
        case invalid(String)
    }

    static func subjectUtf8ByteCount(_ subject: String) -> Int {
        subject.trimmingCharacters(in: .whitespacesAndNewlines).utf8.count
    }

    static func bodyUtf8ByteCount(_ body: String) -> Int {
        body.trimmingCharacters(in: .whitespacesAndNewlines).utf8.count
    }

    static func validate(subject: String, body: String) -> ValidationResult {
        let trimmedSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSubject.isEmpty else {
            return .invalid("Enter a subject before sending the notice.")
        }
        if trimmedSubject.utf8.count > maxSubjectUtf8Bytes {
            return .invalid("Notice subject must be \(maxSubjectUtf8Bytes) bytes or fewer.")
        }
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedBody.utf8.count > maxBodyUtf8Bytes {
            return .invalid("Notice message must be \(maxBodyUtf8Bytes) bytes or fewer.")
        }
        return .valid(ValidatedDraft(subject: trimmedSubject, body: trimmedBody))
    }
}

/// Eligibility rules for attaching an inventory item to a Second Life group
/// notice, matching `LLGiveInventory::isInventoryGroupGiveAcceptable` and
/// `LLGroupDropTarget::handleDragAndDrop` (`llpanelgroupnotices.cpp`).
enum GroupNoticeAttachmentEligibility {
    /// Asset types accepted as group notice attachments in Second Life.
    static let allowedAssetTypes: Set<Int> = [
        0, // Texture
        1, // Sound
        2, // Calling Card
        3, // Landmark
        5, // Clothing
        6, // Object
        7, // Notecard
        10, // LSL Script
        13, // Body Part
        20, // Animation
        21, // Gesture
        49, // Mesh
        56, // Settings
        57, // Material
    ]

    /// Required permission bits on the owner's effective mask (`ownerMask & baseMask`).
    static let requiredPermissionsMask: UInt32 =
        InventoryPermissions.permCopy | InventoryPermissions.permTransfer

    /// Returns true when `item` is a directly attachable inventory item whose
    /// owner and base permission masks both allow copy and transfer.
    static func isEligible(_ item: InventoryItemInfo) -> Bool {
        guard !item.isLink, allowedAssetTypes.contains(item.assetType) else {
            return false
        }
        let effectiveMask = item.effectiveAllowedMask()
        return (effectiveMask & requiredPermissionsMask) == requiredPermissionsMask
    }

    /// Display word for an attachable item's Second Life asset type.
    static func typeLabel(for assetType: Int) -> String {
        assetTypeLabel(for: assetType)
    }

    /// Resolves `item` (unwrapping loaded `AT_LINK` items) and verifies it is
    /// not in Trash and meets copy+transfer notice attachment rules.
    static func resolveEligibleItem(
        in snapshot: InventorySnapshot,
        item: InventoryItemInfo
    ) -> InventoryItemInfo? {
        guard !snapshot.isItemInTrash(item) else { return nil }
        let resolved = snapshot.resolveLinkedItem(item)
        guard !snapshot.isItemInTrash(resolved) else { return nil }
        guard isEligible(resolved) else { return nil }
        return resolved
    }
}

/// Second Life group power bits (`roles_constants.h`) governing group
/// administration: member invites, ejection, bans, role lifecycle,
/// role assignment, and ability changes.
enum GroupAdminPowers {
    /// `GP_NO_POWERS`: No powers.
    static let none: UInt64 = 0
    /// `GP_MEMBER_INVITE` (`1 << 1`): Invite residents to the group.
    static let inviteMembers: UInt64 = 1 << 1
    /// `GP_MEMBER_EJECT` (`1 << 2`): Eject members from the group.
    static let ejectMembers: UInt64 = 1 << 2
    /// `GP_MEMBER_OPTIONS` (`1 << 3`): Toggle member options.
    static let memberOptions: UInt64 = 1 << 3
    /// `GP_ROLE_CREATE` (`1 << 4`): Create custom roles.
    static let createRoles: UInt64 = 1 << 4
    /// `GP_ROLE_DELETE` (`1 << 5`): Delete custom roles.
    static let deleteRoles: UInt64 = 1 << 5
    /// `GP_ROLE_PROPERTIES` (`1 << 6`): Change role name, title, and description.
    static let changeRoleProperties: UInt64 = 1 << 6
    /// `GP_ROLE_ASSIGN_MEMBER_LIMITED` (`1 << 7`): Assign members to roles the officer already holds.
    static let assignLimitedRoles: UInt64 = 1 << 7
    /// `GP_ROLE_ASSIGN_MEMBER` (`1 << 8`): Assign members to any non-owner role.
    static let assignAnyRole: UInt64 = 1 << 8
    /// `GP_ROLE_REMOVE_MEMBER` (`1 << 9`): Remove members from roles.
    static let removeFromRoles: UInt64 = 1 << 9
    /// `GP_ROLE_CHANGE_ACTIONS` (`1 << 10`): Assign or remove abilities on roles.
    static let changeRoleAbilities: UInt64 = 1 << 10
    /// `GP_GROUP_CHANGE_IDENTITY` (`1 << 11`): Edit group charter, insignia, and enrollment.
    static let changeIdentity: UInt64 = 1 << 11
    /// `GP_SESSION_MODERATOR` (`1 << 37`): Moderate group chat text and voice sessions.
    static let sessionModerator: UInt64 = 1 << 37
    /// `GP_ACCOUNTING_ACCOUNTABLE` (`1 << 40`): View group L$ accounting summaries, details, and sales.
    static let accountingAccountable: UInt64 = 1 << 40
    /// `GP_NOTICES_SEND` (`1 << 42`): Send group notices.
    static let sendNotices: UInt64 = GroupNoticePowers.sendNotices
    /// `GP_NOTICES_RECEIVE` (`1 << 43`): Receive group notices and view notice history.
    static let receiveNotices: UInt64 = GroupNoticePowers.receiveNotices
    /// `GP_GROUP_BAN_ACCESS` (`1 << 51`): Manage the group ban list.
    static let banMembers: UInt64 = 1 << 51

    /// Second Life zero UUID identifying the built-in Everyone role.
    static let everyoneRoleId = UUID(uuidString: "00000000-0000-0000-0000-000000000000") ?? UUID()
}

/// One group from the membership list (`session.groups`).
struct GroupMembership: Identifiable, Equatable {
    let id: UUID
    let name: String
    let acceptNotices: Bool
    /// `AgentGroupDataUpdate` / `GroupInfo` group power bitmask (`ParcelGroupPowers` / `GroupNoticePowers` / `GroupAdminPowers`).
    let powers: UInt64
    /// Whether this group is listed in the resident's profile (`GroupInfo.listInProfile`).
    let listInProfile: Bool
    /// Personal land tier contribution in square meters (`GroupInfo.contribution`).
    let contribution: Int

    init(
        id: UUID,
        name: String,
        acceptNotices: Bool,
        powers: UInt64 = 0,
        listInProfile: Bool = true,
        contribution: Int = 0
    ) {
        self.id = id
        self.name = name
        self.acceptNotices = acceptNotices
        self.powers = powers
        self.listInProfile = listInProfile
        self.contribution = max(0, contribution)
    }

    /// Second Life `GP_NOTICES_SEND` group ability bit (`1 << 42`).
    static let sendNoticesPowerBit: UInt64 = GroupNoticePowers.sendNotices

    /// Alias for `sendNoticesPowerBit` (`GP_NOTICES_SEND`, `1 << 42`).
    static let sendNoticesPowerMask: UInt64 = sendNoticesPowerBit

    /// Second Life `GP_MEMBER_INVITE` group ability bit (`1 << 1`).
    static let inviteMembersPowerBit: UInt64 = GroupAdminPowers.inviteMembers

    /// Second Life `GP_MEMBER_EJECT` group ability bit (`1 << 2`).
    static let ejectMembersPowerBit: UInt64 = GroupAdminPowers.ejectMembers

    /// Second Life `GP_ROLE_CREATE` group ability bit (`1 << 4`).
    static let createRolesPowerBit: UInt64 = GroupAdminPowers.createRoles

    /// Second Life `GP_ROLE_DELETE` group ability bit (`1 << 5`).
    static let deleteRolesPowerBit: UInt64 = GroupAdminPowers.deleteRoles

    /// Second Life `GP_ROLE_PROPERTIES` group ability bit (`1 << 6`).
    static let changeRolePropertiesPowerBit: UInt64 = GroupAdminPowers.changeRoleProperties

    /// Second Life `GP_ROLE_ASSIGN_MEMBER_LIMITED` group ability bit (`1 << 7`).
    static let assignLimitedRolesPowerBit: UInt64 = GroupAdminPowers.assignLimitedRoles

    /// Second Life `GP_ROLE_ASSIGN_MEMBER` group ability bit (`1 << 8`).
    static let assignAnyRolePowerBit: UInt64 = GroupAdminPowers.assignAnyRole

    /// Second Life `GP_ROLE_REMOVE_MEMBER` group ability bit (`1 << 9`).
    static let removeFromRolesPowerBit: UInt64 = GroupAdminPowers.removeFromRoles

    /// Second Life `GP_ROLE_CHANGE_ACTIONS` group ability bit (`1 << 10`).
    static let changeRoleAbilitiesPowerBit: UInt64 = GroupAdminPowers.changeRoleAbilities

    /// Second Life `GP_GROUP_CHANGE_IDENTITY` group ability bit (`1 << 11`).
    static let changeIdentityPowerBit: UInt64 = GroupAdminPowers.changeIdentity

    /// Second Life `GP_SESSION_MODERATOR` group ability bit (`1 << 37`).
    static let sessionModeratorPowerBit: UInt64 = GroupAdminPowers.sessionModerator

    /// Second Life `GP_GROUP_BAN_ACCESS` group ability bit (`1 << 51`).
    static let banMembersPowerBit: UInt64 = GroupAdminPowers.banMembers

    /// Second Life `GP_ACCOUNTING_ACCOUNTABLE` group ability bit (`1 << 40`).
    static let accountingAccountablePowerBit: UInt64 = GroupAdminPowers.accountingAccountable

    /// True when the resident's group role includes the Second Life
    /// `GP_NOTICES_SEND` ability (`1 << 42`).
    var canSendNotices: Bool {
        (powers & GroupNoticePowers.sendNotices) != 0
    }

    /// True when `powers` includes `GP_NOTICES_RECEIVE` (`1 << 43`).
    var canReceiveNotices: Bool {
        (powers & GroupNoticePowers.receiveNotices) != 0
    }

    /// True when `powers` includes `GP_MEMBER_INVITE` (`1 << 1`).
    var canInviteMembers: Bool {
        (powers & GroupAdminPowers.inviteMembers) != 0
    }

    /// True when `powers` includes `GP_MEMBER_EJECT` (`1 << 2`).
    var canEjectMembers: Bool {
        (powers & GroupAdminPowers.ejectMembers) != 0
    }

    /// True when `powers` includes `GP_GROUP_BAN_ACCESS` (`1 << 51`).
    var canBanMembers: Bool {
        (powers & GroupAdminPowers.banMembers) != 0
    }

    /// True when `powers` includes `GP_ROLE_CREATE` (`1 << 4`).
    var canCreateRoles: Bool {
        (powers & GroupAdminPowers.createRoles) != 0
    }

    /// True when `powers` includes `GP_ROLE_DELETE` (`1 << 5`).
    var canDeleteRoles: Bool {
        (powers & GroupAdminPowers.deleteRoles) != 0
    }

    /// True when `powers` includes `GP_ROLE_PROPERTIES` (`1 << 6`).
    var canChangeRoleProperties: Bool {
        (powers & GroupAdminPowers.changeRoleProperties) != 0
    }

    /// True when `powers` includes `GP_ROLE_ASSIGN_MEMBER_LIMITED` (`1 << 7`).
    var canAssignLimitedRoles: Bool {
        (powers & GroupAdminPowers.assignLimitedRoles) != 0
    }

    /// True when `powers` includes `GP_ROLE_ASSIGN_MEMBER` (`1 << 8`).
    var canAssignAnyRole: Bool {
        (powers & GroupAdminPowers.assignAnyRole) != 0
    }

    /// True when the resident can assign members to at least some roles.
    var canAssignRoles: Bool {
        canAssignLimitedRoles || canAssignAnyRole
    }

    /// True when `powers` includes `GP_ROLE_REMOVE_MEMBER` (`1 << 9`).
    var canRemoveFromRoles: Bool {
        (powers & GroupAdminPowers.removeFromRoles) != 0
    }

    /// True when `powers` includes `GP_ROLE_CHANGE_ACTIONS` (`1 << 10`).
    var canChangeRoleAbilities: Bool {
        (powers & GroupAdminPowers.changeRoleAbilities) != 0
    }

    /// True when the resident can create, edit, delete, or change abilities on roles.
    var canManageRoles: Bool {
        canCreateRoles || canDeleteRoles || canChangeRoleProperties || canChangeRoleAbilities
    }

    /// True when the resident can modify member role assignments (assign or remove).
    var canModifyMemberRoles: Bool {
        canAssignRoles || canRemoveFromRoles
    }

    /// True when `powers` includes `GP_GROUP_CHANGE_IDENTITY` (`1 << 11`),
    /// permitting edits to group charter, insignia, and enrollment settings.
    var canEditGroupIdentity: Bool {
        (powers & GroupAdminPowers.changeIdentity) != 0
    }

    /// Alias for `canEditGroupIdentity` (`GP_GROUP_CHANGE_IDENTITY`, `1 << 11`).
    var canChangeIdentity: Bool {
        canEditGroupIdentity
    }

    /// True when `powers` includes `GP_SESSION_MODERATOR` (`1 << 37`),
    /// permitting text and voice moderation in group chat sessions.
    var canModerateChat: Bool {
        (powers & GroupAdminPowers.sessionModerator) != 0
    }

    /// True when `powers` includes `GP_ACCOUNTING_ACCOUNTABLE` (`1 << 40`),
    /// permitting access to Planning, Details, and Sales L$ statements.
    var canViewAccounting: Bool {
        (powers & GroupAdminPowers.accountingAccountable) != 0
    }

    /// Projection consumed by `ParcelAdminGatingPolicy`.
    var parcelAdminGroup: ParcelAdminGroup {
        ParcelAdminGroup(id: id, powers: powers)
    }
}

/// One resident entry in a group's member roster (`GroupMembersReply` / `GroupMemberData`).
struct GroupMemberRow: Identifiable, Equatable, Sendable {
    let id: UUID
    let groupId: UUID
    let name: String
    let title: String
    let onlineStatus: String
    let isOnline: Bool
    let contribution: Int
    let agentPowers: UInt64
    let isOwner: Bool
    let roleIds: Set<UUID>

    init(
        id: UUID,
        groupId: UUID,
        name: String,
        title: String = "",
        onlineStatus: String = "",
        isOnline: Bool = false,
        contribution: Int = 0,
        agentPowers: UInt64 = 0,
        isOwner: Bool = false,
        roleIds: Set<UUID> = []
    ) {
        self.id = id
        self.groupId = groupId
        self.name = name
        self.title = title
        self.onlineStatus = onlineStatus
        self.isOnline = isOnline
        self.contribution = max(0, contribution)
        self.agentPowers = agentPowers
        self.isOwner = isOwner
        self.roleIds = roleIds
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? id.uuidString : trimmed
    }
}

/// Source of the participant roster rendered in `GroupSessionView`.
enum GroupSessionRosterSource: Equatable, Sendable {
    /// Populated from live `ChatterBoxSessionAgentListUpdates` roster updates.
    case live
    /// Derived locally from active chat speakers, online group members, and
    /// active voice speakers when live roster updates are unavailable.
    case derivedFallback

    var statusNote: String? {
        switch self {
        case .live:
            return nil
        case .derivedFallback:
            return "Showing active speakers and online members (live session roster unavailable)."
        }
    }
}

/// One active participant row inside a group chat or conference IM session.
struct GroupSessionParticipantRow: Identifiable, Equatable, Sendable {
    let id: UUID
    let displayName: String
    let isModerator: Bool
    let isTextMuted: Bool
    let isVoiceMuted: Bool
    let isSpeaking: Bool

    init(
        id: UUID,
        displayName: String,
        isModerator: Bool = false,
        isTextMuted: Bool = false,
        isVoiceMuted: Bool = false,
        isSpeaking: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.isModerator = isModerator
        self.isTextMuted = isTextMuted
        self.isVoiceMuted = isVoiceMuted
        self.isSpeaking = isSpeaking
    }

    /// Resolved display label honoring RLVa `@shownames=n` (`hideResidentNames`)
    /// for remote residents while keeping the local resident's own name readable.
    func resolvedDisplayName(hideResidentNames: Bool, isSelf: Bool = false) -> String {
        if hideResidentNames, !isSelf {
            return "Resident"
        }
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(id.uuidString.prefix(8)) : trimmed
    }
}

/// Moderation actions sent via Second Life's `ChatSessionRequest` capability.
enum GroupChatModerationAction: String, CaseIterable, Equatable, Sendable {
    case muteText
    case allowText
    case muteVoice
    case allowVoice
    case muteAllText
    case allowAllText
    case muteAllVoice
    case allowAllVoice

    /// True when this action targets the whole session (`session update`)
    /// rather than a single resident (`mute update`).
    var isSessionWide: Bool {
        switch self {
        case .muteAllText, .allowAllText, .muteAllVoice, .allowAllVoice:
            return true
        case .muteText, .allowText, .muteVoice, .allowVoice:
            return false
        }
    }

    /// Second Life `ChatSessionRequest` `method` string.
    var wireMethod: String {
        isSessionWide ? "session update" : "mute update"
    }

    /// LLSD channel key inside `mute_info` / `moderated_mode` (`"text"` or `"voice"`).
    var wireChannel: String {
        switch self {
        case .muteText, .allowText, .muteAllText, .allowAllText:
            return "text"
        case .muteVoice, .allowVoice, .muteAllVoice, .allowAllVoice:
            return "voice"
        }
    }

    /// True when muting/restricting traffic; false when allowing traffic.
    var isMute: Bool {
        switch self {
        case .muteText, .muteVoice, .muteAllText, .muteAllVoice:
            return true
        case .allowText, .allowVoice, .allowAllText, .allowAllVoice:
            return false
        }
    }

    var menuTitle: String {
        switch self {
        case .muteText: return "Mute Text"
        case .allowText: return "Allow Text"
        case .muteVoice: return "Mute Voice"
        case .allowVoice: return "Allow Voice"
        case .muteAllText: return "Mute All Text"
        case .allowAllText: return "Allow All Text"
        case .muteAllVoice: return "Mute All Voice"
        case .allowAllVoice: return "Allow All Voice"
        }
    }

    var systemImage: String {
        switch self {
        case .muteText: return "text.bubble.fill"
        case .allowText: return "text.bubble"
        case .muteVoice: return "mic.slash.fill"
        case .allowVoice: return "mic.fill"
        case .muteAllText: return "nosign"
        case .allowAllText: return "checkmark.bubble"
        case .muteAllVoice: return "speaker.slash.fill"
        case .allowAllVoice: return "speaker.wave.2.fill"
        }
    }

    func successMessage(targetDisplayName: String?) -> String {
        let trimmedTarget = targetDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTarget: String
        if let trimmedTarget, !trimmedTarget.isEmpty {
            resolvedTarget = trimmedTarget
        } else {
            resolvedTarget = "resident"
        }
        switch self {
        case .muteText:
            return "Muted text for \(resolvedTarget)."
        case .allowText:
            return "Allowed text for \(resolvedTarget)."
        case .muteVoice:
            return "Muted voice for \(resolvedTarget)."
        case .allowVoice:
            return "Allowed voice for \(resolvedTarget)."
        case .muteAllText:
            return "Muted text for all participants."
        case .allowAllText:
            return "Allowed text for all participants."
        case .muteAllVoice:
            return "Muted voice for all participants."
        case .allowAllVoice:
            return "Allowed voice for all participants."
        }
    }
}

/// Outcome of a `ChatSessionRequest` group/conference moderation request.
enum GroupChatModerationOutcome: Equatable, Sendable {
    case succeeded(String)
    case unavailable(String)
    case failed(String)

    var message: String {
        switch self {
        case .succeeded(let msg), .unavailable(let msg), .failed(let msg):
            return msg
        }
    }

    var isError: Bool {
        switch self {
        case .succeeded:
            return false
        case .unavailable, .failed:
            return true
        }
    }
}

/// Pure-Swift participant roster merging and sorting for group and conference
/// sessions. Prefers live `ChatterBoxSessionAgentListUpdates` rows when present
/// and falls back cleanly to active chat speakers, online group members, and
/// active voice speakers otherwise.
enum GroupSessionParticipantRoster {
    static func merge(
        sessionId: UUID,
        liveParticipants: [GroupSessionParticipantRow]?,
        chatEntries: [GroupChatEntry],
        onlineGroupMembers: [GroupMemberRow],
        voiceParticipants: [VoiceParticipantRow],
        selfAgentId: UUID? = nil,
        selfDisplayName: String? = nil,
        selfIsModerator: Bool = false
    ) -> (rows: [GroupSessionParticipantRow], source: GroupSessionRosterSource) {
        let voiceById: [UUID: VoiceParticipantRow] = Dictionary(
            voiceParticipants.compactMap { row in
                guard let uuid = UUID(uuidString: row.id) else { return nil }
                return (uuid, row)
            },
            uniquingKeysWith: { first, _ in first }
        )

        if let liveParticipants, !liveParticipants.isEmpty {
            let enriched = liveParticipants.map { row -> GroupSessionParticipantRow in
                let voice = voiceById[row.id]
                return GroupSessionParticipantRow(
                    id: row.id,
                    displayName: row.displayName,
                    isModerator: row.isModerator,
                    isTextMuted: row.isTextMuted,
                    isVoiceMuted: row.isVoiceMuted || (voice?.muted == true),
                    isSpeaking: row.isSpeaking || (voice?.speaking == true)
                )
            }
            return (sort(enriched), .live)
        }

        var mergedById: [UUID: GroupSessionParticipantRow] = [:]

        for entry in chatEntries where entry.groupId == sessionId {
            guard let agentId = entry.fromId else { continue }
            let trimmed = entry.fromName.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = trimmed.isEmpty ? String(agentId.uuidString.prefix(8)) : trimmed
            if mergedById[agentId] == nil {
                mergedById[agentId] = GroupSessionParticipantRow(
                    id: agentId,
                    displayName: name
                )
            }
        }

        for member in onlineGroupMembers where member.groupId == sessionId && member.isOnline {
            let isMod = (member.agentPowers & GroupAdminPowers.sessionModerator) != 0 || member.isOwner
            if let existing = mergedById[member.id] {
                let bestName = existing.displayName.isEmpty ? member.displayName : existing.displayName
                mergedById[member.id] = GroupSessionParticipantRow(
                    id: member.id,
                    displayName: bestName,
                    isModerator: existing.isModerator || isMod,
                    isTextMuted: existing.isTextMuted,
                    isVoiceMuted: existing.isVoiceMuted,
                    isSpeaking: existing.isSpeaking
                )
            } else {
                mergedById[member.id] = GroupSessionParticipantRow(
                    id: member.id,
                    displayName: member.displayName,
                    isModerator: isMod
                )
            }
        }

        for (agentId, voice) in voiceById where voice.speaking || mergedById[agentId] != nil {
            if let existing = mergedById[agentId] {
                mergedById[agentId] = GroupSessionParticipantRow(
                    id: agentId,
                    displayName: existing.displayName,
                    isModerator: existing.isModerator,
                    isTextMuted: existing.isTextMuted,
                    isVoiceMuted: existing.isVoiceMuted || voice.muted,
                    isSpeaking: existing.isSpeaking || voice.speaking
                )
            } else {
                mergedById[agentId] = GroupSessionParticipantRow(
                    id: agentId,
                    displayName: voice.displayName,
                    isVoiceMuted: voice.muted,
                    isSpeaking: voice.speaking
                )
            }
        }

        if let selfAgentId {
            let resolvedSelfName: String = {
                if let name = selfDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !name.isEmpty {
                    return name
                }
                return mergedById[selfAgentId]?.displayName ?? "You"
            }()
            if let existing = mergedById[selfAgentId] {
                mergedById[selfAgentId] = GroupSessionParticipantRow(
                    id: selfAgentId,
                    displayName: resolvedSelfName,
                    isModerator: existing.isModerator || selfIsModerator,
                    isTextMuted: existing.isTextMuted,
                    isVoiceMuted: existing.isVoiceMuted,
                    isSpeaking: existing.isSpeaking
                )
            } else if !mergedById.isEmpty {
                mergedById[selfAgentId] = GroupSessionParticipantRow(
                    id: selfAgentId,
                    displayName: resolvedSelfName,
                    isModerator: selfIsModerator
                )
            }
        }

        return (sort(Array(mergedById.values)), .derivedFallback)
    }

    private static func sort(_ rows: [GroupSessionParticipantRow]) -> [GroupSessionParticipantRow] {
        rows.sorted { lhs, rhs in
            if lhs.isSpeaking != rhs.isSpeaking { return lhs.isSpeaking }
            if lhs.isModerator != rhs.isModerator { return lhs.isModerator }
            let order = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

/// Pure-Swift moderator permission and menu gating rules (D-VMM-3: hidden
/// completely for non-moderators, never disabled or greyed out).
enum GroupChatModerationRules {
    static func canModerateSession(
        hasActiveSession: Bool,
        isConference: Bool,
        membership: GroupMembership?,
        participants: [GroupSessionParticipantRow],
        selfAgentId: UUID?
    ) -> Bool {
        guard hasActiveSession else { return false }
        if let selfAgentId,
           participants.first(where: { $0.id == selfAgentId })?.isModerator == true {
            return true
        }
        if !isConference, membership?.canModerateChat == true {
            return true
        }
        return false
    }

    static func perParticipantActions(canModerate: Bool) -> [GroupChatModerationAction] {
        guard canModerate else { return [] }
        return [.muteText, .allowText, .muteVoice, .allowVoice]
    }

    static func sessionWideActions(canModerate: Bool) -> [GroupChatModerationAction] {
        guard canModerate else { return [] }
        return [.muteAllText, .allowAllText, .muteAllVoice, .allowAllVoice]
    }
}

/// Mirror cycle 979: live-roster eject gating (Android
/// 1381afec). Eject is a group-membership action, so it
/// never shows in an ad-hoc conference, never targets
/// self, requires the `GP_MEMBER_EJECT` power (the store
/// re-checks and refuses owners), and hides while an
/// eject for that resident is already in flight so a
/// double tap cannot queue a second request.
enum GroupRosterEjectPolicy {
    static func canShowEject(
        isConference: Bool,
        isSelf: Bool,
        canEjectMembers: Bool,
        isPending: Bool
    ) -> Bool {
        !isConference && !isSelf && canEjectMembers
            && !isPending
    }
}

/// One role in a group (`GroupRoleDataReply`).
struct GroupRoleRow: Identifiable, Equatable, Sendable {
    let id: UUID
    let groupId: UUID
    let name: String
    let title: String
    let description: String
    let powers: UInt64
    let memberCount: Int
    let isOwnerRole: Bool

    init(
        id: UUID,
        groupId: UUID,
        name: String,
        title: String,
        description: String = "",
        powers: UInt64 = 0,
        memberCount: Int = 0,
        isOwnerRole: Bool = false
    ) {
        self.id = id
        self.groupId = groupId
        self.name = name
        self.title = title
        self.description = description
        self.powers = powers
        self.memberCount = max(0, memberCount)
        self.isOwnerRole = isOwnerRole
    }

    /// True when this row represents the built-in Everyone role (`UUID.ZERO`).
    var isEveryoneRole: Bool {
        id == GroupAdminPowers.everyoneRoleId || name.caseInsensitiveCompare("Everyone") == .orderedSame
    }

    /// Custom roles can be deleted; built-in Everyone and Owners roles are protected.
    var isDeletable: Bool {
        !isEveryoneRole && !isOwnerRole
    }

    /// Custom roles and Everyone can have abilities edited; Owners is always full-power.
    var isAbilitiesEditable: Bool {
        !isOwnerRole
    }
}

/// One selectable active group title (`GroupTitlesReply`).
struct GroupTitleChoiceRow: Identifiable, Equatable, Sendable {
    var id: UUID { roleId }
    let groupId: UUID
    let roleId: UUID
    let title: String
    let isSelected: Bool
}

/// One banned resident entry in a group's ban list (`GroupBanRequest` / `GroupBanReply`).
struct GroupBanRow: Identifiable, Equatable, Sendable {
    var id: UUID { residentId }
    let groupId: UUID
    let residentId: UUID
    let residentName: String
    let bannedAtMs: Int64

    var displayName: String {
        let trimmed = residentName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? residentId.uuidString : trimmed
    }
}

/// Human-readable metadata for a Second Life group ability bit shown in the Roles tab.
struct GroupRoleAbilityDescriptor: Identifiable, Equatable, Sendable {
    let id: String
    let bit: UInt64
    let name: String
    let summary: String

    /// Standard Second Life group abilities exposed in Linkpoint's role editor.
    static let standardAbilities: [GroupRoleAbilityDescriptor] = [
        GroupRoleAbilityDescriptor(
            id: "invite_members",
            bit: GroupAdminPowers.inviteMembers,
            name: "Invite people to this group",
            summary: "Send group membership invitations."
        ),
        GroupRoleAbilityDescriptor(
            id: "eject_members",
            bit: GroupAdminPowers.ejectMembers,
            name: "Eject members from this group",
            summary: "Remove non-owner members from the group."
        ),
        GroupRoleAbilityDescriptor(
            id: "ban_members",
            bit: GroupAdminPowers.banMembers,
            name: "Manage group ban list",
            summary: "Ban or unban residents from joining the group."
        ),
        GroupRoleAbilityDescriptor(
            id: "create_roles",
            bit: GroupAdminPowers.createRoles,
            name: "Create roles",
            summary: "Create new custom roles in the group."
        ),
        GroupRoleAbilityDescriptor(
            id: "delete_roles",
            bit: GroupAdminPowers.deleteRoles,
            name: "Delete roles",
            summary: "Delete custom roles in the group."
        ),
        GroupRoleAbilityDescriptor(
            id: "change_role_properties",
            bit: GroupAdminPowers.changeRoleProperties,
            name: "Change role names, titles, and descriptions",
            summary: "Edit metadata for group roles."
        ),
        GroupRoleAbilityDescriptor(
            id: "assign_limited_roles",
            bit: GroupAdminPowers.assignLimitedRoles,
            name: "Assign members to assigner's roles",
            summary: "Assign members to roles the officer already holds."
        ),
        GroupRoleAbilityDescriptor(
            id: "assign_any_role",
            bit: GroupAdminPowers.assignAnyRole,
            name: "Assign members to any role",
            summary: "Assign members to any non-owner role."
        ),
        GroupRoleAbilityDescriptor(
            id: "remove_from_roles",
            bit: GroupAdminPowers.removeFromRoles,
            name: "Remove members from roles",
            summary: "Revoke non-owner role assignments from members."
        ),
        GroupRoleAbilityDescriptor(
            id: "change_role_abilities",
            bit: GroupAdminPowers.changeRoleAbilities,
            name: "Assign and remove abilities in roles",
            summary: "Modify ability bitmasks on editable roles."
        ),
        GroupRoleAbilityDescriptor(
            id: "send_notices",
            bit: GroupAdminPowers.sendNotices,
            name: "Send notices",
            summary: "Publish group notices to members."
        ),
        GroupRoleAbilityDescriptor(
            id: "receive_notices",
            bit: GroupAdminPowers.receiveNotices,
            name: "Receive notices and view past notices",
            summary: "Read incoming and historical group notices."
        ),
    ]

    static func activeAbilities(for powers: UInt64) -> [GroupRoleAbilityDescriptor] {
        standardAbilities.filter { (powers & $0.bit) != 0 }
    }
}

/// Editable draft for creating, copying, or updating a group role.
struct GroupRoleDraft: Equatable, Sendable {
    var roleId: UUID?
    var name: String
    var title: String
    var description: String
    var powers: UInt64
    var isCreate: Bool

    init(
        roleId: UUID? = nil,
        name: String = "",
        title: String = "",
        description: String = "",
        powers: UInt64 = GroupAdminPowers.receiveNotices,
        isCreate: Bool = true
    ) {
        self.roleId = roleId
        self.name = name
        self.title = title
        self.description = description
        self.powers = powers
        self.isCreate = isCreate
    }

    static func copy(from role: GroupRoleRow) -> GroupRoleDraft {
        let baseName = role.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let copyName = baseName.isEmpty ? "New Role" : "\(baseName) Copy"
        return GroupRoleDraft(
            roleId: nil,
            name: copyName,
            title: role.title,
            description: role.description,
            powers: role.powers,
            isCreate: true
        )
    }

    static func editing(_ role: GroupRoleRow) -> GroupRoleDraft {
        GroupRoleDraft(
            roleId: role.id,
            name: role.name,
            title: role.title,
            description: role.description,
            powers: role.powers,
            isCreate: false
        )
    }
}

/// Pure-Swift validation for creating or editing Second Life group roles.
enum GroupRoleValidation {
    static let maxNameLength = 63
    static let maxTitleLength = 63
    static let maxDescriptionLength = 255

    enum ValidationResult: Equatable, Sendable {
        case valid(GroupRoleDraft)
        case invalid(String)
    }

    static func validate(_ draft: GroupRoleDraft) -> ValidationResult {
        let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            return .invalid("Enter a role name before saving.")
        }
        guard trimmedName.count <= maxNameLength else {
            return .invalid("Role name must be \(maxNameLength) characters or fewer.")
        }
        let trimmedTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedTitle.count <= maxTitleLength else {
            return .invalid("Role title must be \(maxTitleLength) characters or fewer.")
        }
        let trimmedDescription = draft.description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedDescription.count <= maxDescriptionLength else {
            return .invalid("Role description must be \(maxDescriptionLength) characters or fewer.")
        }
        let normalized = GroupRoleDraft(
            roleId: draft.roleId,
            name: trimmedName,
            title: trimmedTitle,
            description: trimmedDescription,
            powers: draft.powers,
            isCreate: draft.isCreate
        )
        return .valid(normalized)
    }
}

/// Pure-Swift validation for batch group invitations matching Firestorm
/// `LLPanelGroupInvite` (maximum 100 residents per invite batch).
enum GroupInviteBatchValidation {
    /// Second Life viewer maximum invitees per batch (`MAX_GROUP_INVITES = 100`).
    static let maxBatchSize = 100

    enum ValidationResult: Equatable, Sendable {
        case valid([UUID])
        case invalid(String)
    }

    static func validate(residentIds: [UUID]) -> ValidationResult {
        var seen: Set<UUID> = []
        var unique: [UUID] = []
        for id in residentIds where seen.insert(id).inserted {
            unique.append(id)
        }
        guard !unique.isEmpty else {
            return .invalid("Select at least one resident to invite.")
        }
        guard unique.count <= maxBatchSize else {
            return .invalid("You can invite at most \(maxBatchSize) residents per batch.")
        }
        return .valid(unique)
    }
}

/// Pure-Swift search and pagination helper for large group member rosters.
enum GroupRosterFilter {
    static let defaultPageSize = 50

    struct Page: Equatable, Sendable {
        let items: [GroupMemberRow]
        let totalMatches: Int
        let hasMore: Bool
    }

    static func filterAndPaginate(
        members: [GroupMemberRow],
        query: String,
        visibleCount: Int
    ) -> Page {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched: [GroupMemberRow]
        if trimmed.isEmpty {
            matched = members
        } else {
            matched = members.filter { member in
                member.displayName.localizedCaseInsensitiveContains(trimmed)
                    || member.title.localizedCaseInsensitiveContains(trimmed)
            }
        }
        let sorted = matched.sorted { lhs, rhs in
            if lhs.isOwner != rhs.isOwner {
                return lhs.isOwner && !rhs.isOwner
            }
            if lhs.isOnline != rhs.isOnline {
                return lhs.isOnline && !rhs.isOnline
            }
            let nameOrder = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        let limit = max(1, visibleCount)
        let slice = Array(sorted.prefix(limit))
        return Page(
            items: slice,
            totalMatches: sorted.count,
            hasMore: sorted.count > slice.count
        )
    }
}

/// Editable draft for updating a group's charter and enrollment settings
/// (`UpdateGroupInfo`).
struct GroupInfoEditDraft: Equatable, Sendable {
    var charter: String
    var openEnrollment: Bool
    var membershipFee: Int
    var showInList: Bool
    var allowPublish: Bool
    var maturePublish: Bool
    var insigniaId: UUID?

    init(
        charter: String = "",
        openEnrollment: Bool = false,
        membershipFee: Int = 0,
        showInList: Bool = true,
        allowPublish: Bool = false,
        maturePublish: Bool = false,
        insigniaId: UUID? = nil
    ) {
        self.charter = charter
        self.openEnrollment = openEnrollment
        self.membershipFee = membershipFee
        self.showInList = showInList
        self.allowPublish = allowPublish
        self.maturePublish = maturePublish
        self.insigniaId = CapabilityAssetSentinelPolicy.snapshotOrInsigniaId(insigniaId)
    }

    static func fromProfile(_ profile: GridSearchGroupResult) -> GroupInfoEditDraft {
        GroupInfoEditDraft(
            charter: profile.charter,
            openEnrollment: profile.openEnrollment,
            membershipFee: profile.membershipFee,
            showInList: profile.showInList,
            allowPublish: profile.allowPublish,
            maturePublish: profile.maturePublish,
            insigniaId: profile.insigniaId
        )
    }
}

/// Pure-Swift validation for Second Life `UpdateGroupInfo` payloads.
enum GroupInfoEditValidation {
    /// Second Life viewer charter byte/character cap (`MAX_GROUP_CHARTER_LEN`).
    static let maxCharterLength = 511
    static let maxMembershipFee = 1_000_000

    enum ValidationResult: Equatable, Sendable {
        case valid(GroupInfoEditDraft)
        case invalid(String)
    }

    static func validate(_ draft: GroupInfoEditDraft) -> ValidationResult {
        let trimmedCharter = draft.charter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedCharter.count <= maxCharterLength else {
            return .invalid("Group charter must be \(maxCharterLength) characters or fewer.")
        }
        guard draft.membershipFee >= 0 else {
            return .invalid("Membership fee cannot be negative.")
        }
        guard draft.membershipFee <= maxMembershipFee else {
            return .invalid("Membership fee must be L$\(maxMembershipFee) or less.")
        }
        let normalized = GroupInfoEditDraft(
            charter: trimmedCharter,
            openEnrollment: draft.openEnrollment,
            membershipFee: draft.membershipFee,
            showInList: draft.showInList,
            allowPublish: draft.allowPublish,
            maturePublish: draft.maturePublish,
            insigniaId: draft.insigniaId
        )
        return .valid(normalized)
    }
}

/// Outcome of a Group Info administrative action in `SocialChatStore`.
enum GroupAdminActionOutcome: Equatable, Sendable {
    case succeeded(String)
    case offline(String)
    case unauthorized(String)
    case unsupported(String)
    case invalidInput(String)
    case failed(String)

    var isSuccess: Bool {
        if case .succeeded = self { return true }
        return false
    }

    var message: String {
        switch self {
        case .succeeded(let msg),
             .offline(let msg),
             .unauthorized(let msg),
             .unsupported(let msg),
             .invalidInput(let msg),
             .failed(let msg):
            return msg
        }
    }
}

/// One row of the Groups list: a member group, or a group the
/// shell knows only from an active session / chat traffic / a
/// notice (the trunk synthesises the same rows with the fallback
/// name from the notice, else "—", acceptNotices true).
struct GroupConversationRow: Identifiable, Equatable {
    let id: UUID
    let name: String
    /// True when the row came from the membership list.
    let isMember: Bool
}

/// A group the resident opened from outside the Groups sheet
/// (the trunk's `ViewerHost.groupTarget`): the sheet switches to
/// Groups and starts that session, then clears the target.
struct GroupTarget: Equatable {
    let id: UUID
    let name: String
}

// MARK: - Asset type labels (verbatim trunk mapping)

/// The offered item's type word, verbatim from the trunk's
/// `PendingOffer.assetTypeLabelFor` (Models.kt): 0 Texture,
/// 1 Sound, 2 Calling Card, 3 Landmark, 5 Clothing, 6 Object,
/// 7 Notecard, 8 Folder, 10 Script, 13 Body Part, 20 Animation,
/// 21 Gesture, 49 Mesh, 56 Settings, 57 Material, else "Item".
/// The base's `destinationFolderId` uses the same asset-type
/// numbers; the label is display-only and never drives a folder.
func assetTypeLabel(for assetType: Int) -> String {
    switch assetType {
    case 0: return "Texture"
    case 1: return "Sound"
    case 2: return "Calling Card"
    case 3: return "Landmark"
    case 5: return "Clothing"
    case 6: return "Object"
    case 7: return "Notecard"
    case 8: return "Folder"
    case 10: return "Script"
    case 13: return "Body Part"
    case 20: return "Animation"
    case 21: return "Gesture"
    case 49: return "Mesh"
    case 56: return "Settings"
    case 57: return "Material"
    default: return "Item"
    }
}

// MARK: - Localized asset type labels (mirror c871)

/// Android 63aac986 + 1bc7f74f: inventory-offer and
/// group-notice attachment type labels localized via
/// NotecardReaderLogic.typeLabelResForAssetType. The
/// sixteen notecard_asset_type_* catalog keys are
/// verbatim Android x11; English defaults reproduce
/// assetTypeLabel(for:) byte-for-byte, plus Android's
/// 11 -> Script (the trunk label maps only 10). Blank,
/// raw-key, placeholder, or control-character catalog
/// values degrade per-field to English.
struct AssetTypeLabels: Equatable {
    var animation = "Animation"
    var bodyPart = "Body Part"
    var callingCard = "Calling Card"
    var clothing = "Clothing"
    var folder = "Folder"
    var folderLink = "Folder link"
    var gesture = "Gesture"
    var item = "Item"
    var itemWithCode = "Item (%1$lld)"
    var landmark = "Landmark"
    var link = "Link"
    var linkSuffix = "%1$@ link"
    var material = "Material"
    var mesh = "Mesh"
    var notecard = "Notecard"
    var object = "Object"
    var script = "Script"
    var settings = "Settings"
    var sound = "Sound"
    var texture = "Texture"

    static let english = AssetTypeLabels()

    static func localized(
        in locale: Locale
    ) -> AssetTypeLabels {
        resolve { $0.localized(in: locale) }
    }

    func label(for assetType: Int) -> String {
        switch assetType {
        case 0: return texture
        case 1: return sound
        case 2: return callingCard
        case 3: return landmark
        case 5: return clothing
        case 6: return object
        case 7: return notecard
        case 8: return folder
        case 10, 11: return script
        case 13: return bodyPart
        case 20: return animation
        case 21: return gesture
        case 49: return mesh
        case 56: return settings
        case 57: return material
        default: return item
        }
    }

    /// Android f1e04ced inventory label: link and
    /// folder-link types, Folder/Material, and
    /// unknown types as Item (code).
    func inventoryLabel(for assetType: Int) -> String {
        switch assetType {
        case 24: return link
        case 25: return folderLink
        case 0, 1, 2, 3, 5, 6, 7, 8, 10, 11, 13,
             20, 21, 49, 56, 57:
            return label(for: assetType)
        default:
            return itemWithCode.replacingOccurrences(
                of: "%1$lld", with: String(assetType)
            )
        }
    }

    /// AT_LINK label once the effective type is
    /// known (Android link_suffix template).
    func linkLabel(
        effectiveAssetType: Int
    ) -> String {
        if effectiveAssetType == 24 { return link }
        return linkSuffix.replacingOccurrences(
            of: "%1$@",
            with: inventoryLabel(
                for: effectiveAssetType
            )
        )
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> AssetTypeLabels {
        typealias K = L10n.Shell.NotecardAssetType
        typealias I = L10n.Shell.InventoryAssetType
        return AssetTypeLabels(
            animation: plain(
                localized(K.animation), key: K.animation
            ) ?? english.animation,
            bodyPart: plain(
                localized(K.bodyPart), key: K.bodyPart
            ) ?? english.bodyPart,
            callingCard: plain(
                localized(K.callingCard),
                key: K.callingCard
            ) ?? english.callingCard,
            clothing: plain(
                localized(K.clothing), key: K.clothing
            ) ?? english.clothing,
            folder: plain(
                localized(K.folder), key: K.folder
            ) ?? english.folder,
            folderLink: plain(
                localized(I.folderLink),
                key: I.folderLink
            ) ?? english.folderLink,
            gesture: plain(
                localized(K.gesture), key: K.gesture
            ) ?? english.gesture,
            item: plain(
                localized(K.item), key: K.item
            ) ?? english.item,
            itemWithCode: template(
                localized(I.itemWithCode),
                key: I.itemWithCode, placeholder: "%1$lld"
            ) ?? english.itemWithCode,
            landmark: plain(
                localized(K.landmark), key: K.landmark
            ) ?? english.landmark,
            link: plain(
                localized(I.link), key: I.link
            ) ?? english.link,
            linkSuffix: template(
                localized(I.linkSuffix),
                key: I.linkSuffix, placeholder: "%1$@"
            ) ?? english.linkSuffix,
            material: plain(
                localized(K.material), key: K.material
            ) ?? english.material,
            mesh: plain(
                localized(K.mesh), key: K.mesh
            ) ?? english.mesh,
            notecard: plain(
                localized(K.notecard), key: K.notecard
            ) ?? english.notecard,
            object: plain(
                localized(K.object), key: K.object
            ) ?? english.object,
            script: plain(
                localized(K.script), key: K.script
            ) ?? english.script,
            settings: plain(
                localized(K.settings), key: K.settings
            ) ?? english.settings,
            sound: plain(
                localized(K.sound), key: K.sound
            ) ?? english.sound,
            texture: plain(
                localized(K.texture), key: K.texture
            ) ?? english.texture
        )
    }

    private static func template(
        _ value: String, key: L10nKey,
        placeholder: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let parts = trimmed.components(
            separatedBy: placeholder
        )
        guard parts.count == 2,
              trimmed != key.rawValue,
              !parts.joined().contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func plain(
        _ value: String, key: L10nKey
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - Groups list merge + preview (verbatim trunk rules)

/// Merge the membership list with the groups the shell knows from
/// an active session, group-chat traffic, or a received notice —
/// verbatim from the trunk's `GroupsChat` (`allGroups`):
/// memberships first, in membership order; then every extra id
/// (active sessions, then chat session ids, then notice group
/// ids) not already listed, with the fallback name taken from the
/// first notice for that group, else "—". The caller supplies
/// the extra ids in display order (the trunk's order is
/// session-start order; the bridge orders extras by resolved
/// name — the base's Swift maps lose insertion order, so arrival
/// order is NOT claimable here).
func mergeGroupConversations(
    memberships: [GroupMembership],
    activeSessionIds: [UUID],
    chatSessionIds: [UUID],
    notices: [GroupNoticeRow],
    sessionNames: [UUID: String] = [:]
) -> [GroupConversationRow] {
    var rows: [GroupConversationRow] = []
    rows.reserveCapacity(memberships.count)
    var seen: Set<UUID> = []
    seen.reserveCapacity(memberships.count)
    for membership in memberships {
        rows.append(GroupConversationRow(id: membership.id, name: membership.name, isMember: true))
        seen.insert(membership.id)
    }
    var firstNoticeNameByGroupId: [UUID: String] = [:]
    firstNoticeNameByGroupId.reserveCapacity(notices.count)
    for notice in notices where firstNoticeNameByGroupId[notice.groupId] == nil {
        firstNoticeNameByGroupId[notice.groupId] = notice.groupName
    }
    func appendExtra(_ extraId: UUID) {
        guard seen.insert(extraId).inserted else { return }
        let sessionName = sessionNames[extraId]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = (sessionName?.isEmpty == false ? sessionName : nil)
            ?? firstNoticeNameByGroupId[extraId]
            ?? "—"
        rows.append(GroupConversationRow(id: extraId, name: fallbackName, isMember: false))
    }
    for extraId in activeSessionIds {
        appendExtra(extraId)
    }
    for extraId in chatSessionIds {
        appendExtra(extraId)
    }
    for notice in notices {
        appendExtra(notice.groupId)
    }
    return rows
}

/// The list row's preview line, verbatim from the trunk's
/// `GroupsChat`: the last message ("from: text"), else the
/// live-session line, else the join-on-demand line.
/// Sender name as it may be shown under `@shownames=n` /
/// `@shownametags=n` (session 1484): other residents
/// anonymise to "Resident"; lock off keeps the name, or
/// `emptyFallback` when the sender name is empty. Callers
/// exempt object senders and outgoing lines themselves.
func shownamesDisplaySender(
    _ name: String,
    hideResidentNames: Bool,
    emptyFallback: String
) -> String {
    if hideResidentNames {
        return "Resident"
    }
    return name.isEmpty ? emptyFallback : name
}

func groupChatPreview(
    lastMessage: GroupChatEntry?,
    isActive: Bool,
    hideResidentNames: Bool = false
) -> String {
    if let last = lastMessage {
        let sender = hideResidentNames && !last.outgoing
            ? "Resident" : last.fromName
        return "\(sender): \(last.text)"
    }
    if isActive {
        return "Session active — tap to send a message"
    }
    return "Tap to join group chat on demand"
}

/// The session header's status line, verbatim from the trunk:
/// "Group session active" once the session is in the active set,
/// "Starting group session…" while the start is in flight.
func groupSessionStatus(isActive: Bool) -> String {
    isActive ? "Group session active" : "Starting group session…"
}

// MARK: - Pending offers (shell enum over the base subclasses)

/// One answerable pending offer for the banner, built from a base
/// `PendingOffer`. The trunk's `OffersBanner` handles exactly
/// these four kinds (Lure / Friend / InventoryOffer /
/// GroupInvitation); the base's ScriptDialog offers have their own
/// sheet already, and ScriptPermissions / LoadUrl have no banner
/// UI on iOS yet (O82-3) — they are filtered out by the bridge,
/// never silently rendered as another kind.
enum PendingOfferRow: Identifiable, Equatable {
    /// A teleport lure (IM dialog 22). Accept teleports; decline
    /// sends nothing (the trunk's decline arm removes it cleanly).
    case lure(id: UUID, fromId: UUID, fromName: String, text: String)
    /// An incoming teleport request (IM dialog 26). Accepting sends a
    /// `StartLure` teleport offer; declining sends no packet.
    case teleportRequest(id: UUID, fromId: UUID, fromName: String, text: String)
    /// A friendship offer (IM dialog 38).
    case friend(id: UUID, fromId: UUID, fromName: String, text: String)
    /// An inventory offer: dialog 4 from an agent (`fromTask`
    /// false, `objectId` the offered item/folder) or dialog 9
    /// from a scripted object (`fromTask` true, no item id).
    case inventory(id: UUID, fromId: UUID, fromName: String, text: String, assetType: Int, objectId: UUID?, fromTask: Bool)
    /// A group invitation (IM dialog 3): `fromId` is the GROUP
    /// id, `fee` the enrollment fee in L$ decoded from the
    /// binary bucket (0 = free to join), `transactionId` nil for
    /// an offline invitation (its answer goes by capability).
    case groupInvite(id: UUID, fromId: UUID, fromName: String, text: String, fee: Int, roleId: UUID, transactionId: UUID?, offline: Bool)

    var id: UUID {
        switch self {
        case .lure(let id, _, _, _): return id
        case .teleportRequest(let id, _, _, _): return id
        case .friend(let id, _, _, _): return id
        case .inventory(let id, _, _, _, _, _, _): return id
        case .groupInvite(let id, _, _, _, _, _, _, _): return id
        }
    }

    /// The sender id the Block button would mute — nil for a group
    /// invitation (there is no resident to block; the trunk sets
    /// the same nil).
    var blockableSenderId: UUID? {
        switch self {
        case .groupInvite: return nil
        case .lure(_, let fromId, _, _): return fromId
        case .teleportRequest(_, let fromId, _, _): return fromId
        case .friend(_, let fromId, _, _): return fromId
        case .inventory(_, let fromId, _, _, _, _, _): return fromId
        }
    }

    /// The sender display name corresponding to `blockableSenderId` (nil for group invitations).
    var blockableSenderName: String? {
        switch self {
        case .groupInvite: return nil
        case .lure(_, _, let fromName, _): return fromName
        case .teleportRequest(_, _, let fromName, _): return fromName
        case .friend(_, _, let fromName, _): return fromName
        case .inventory(_, _, let fromName, _, _, _, _): return fromName
        }
    }

    /// The banner's badge title, verbatim from the trunk.
    var badgeTitle: String {
        switch self {
        case .lure: return "Teleport Offer"
        case .teleportRequest: return "Teleport Request"
        case .friend: return "Friendship Offer"
        case .inventory(_, _, _, _, _, _, let fromTask):
            return fromTask ? "Object Inventory Offer" : "Inventory Offer"
        case .groupInvite: return "Group Invitation"
        }
    }

    /// The Accept button's label, verbatim from the trunk: a paid
    /// invitation discloses the fee on the button itself.
    var acceptLabel: String {
        switch self {
        case .groupInvite(_, _, _, _, let fee, _, _, _):
            return fee > 0 ? "Pay L$\(fee) & Join" : "Join Group"
        case .teleportRequest:
            return "Offer Teleport"
        default:
            return "Accept"
        }
    }

    /// The fee badge line for a group invitation, verbatim from
    /// the trunk (nil for every other kind).
    var feeBadgeText: String? {
        switch self {
        case .groupInvite(_, _, _, _, let fee, _, _, _):
            return fee > 0
                ? "Enrollment fee: L$\(fee) (charged upon joining)"
                : "Enrollment fee: L$0 (Free to join)"
        default:
            return nil
        }
    }

    /// The asset-type chip for an inventory offer (nil otherwise).
    var assetTypeChip: String? {
        switch self {
        case .inventory(_, _, _, _, let assetType, _, _):
            return assetTypeLabel(for: assetType)
        default:
            return nil
        }
    }

    /// The inventory offer's footnote, verbatim from the trunk:
    /// accepting files the item into its type's folder; declining
    /// an agent offer moves the pre-placed item to Trash.
    var inventoryFootnote: String? {
        switch self {
        case .inventory(_, _, _, _, let assetType, _, let fromTask):
            if fromTask {
                return "Accepting saves this \(assetTypeLabel(for: assetType).lowercased()) to your inventory."
            }
            return "Declining moves refused items safely to Trash."
        default:
            return nil
        }
    }
}

// MARK: - Group notices → .ics (verbatim trunk Ics rules)

/// One calendar event built from a group notice, for the .ics
/// share. The trunk's `IcsEvent` (Ics.kt) has the same fields;
/// the iOS translation keeps the values and the RFC 5545 output
/// byte-for-byte where the format pins them (PRODID, VALARM,
/// 75-octet fold, CRLF).
struct GroupNoticeIcsEvent: Equatable, Sendable {
    let uid: String
    let summary: String
    let start: Date
    let end: Date
    let description: String?
    let location: String?
    let stamp: Date
    /// Minutes before the start for popup reminders (15, trunk).
    let reminders: [Int]
}

/// The trunk's `Ics` object (Ics.kt), ported verbatim: the same
/// regexes, the same SLT zone (America/Los_Angeles), the same
/// parse order (ISO → US → bare time → next upcoming hour), the
/// same 60-minute default duration (minimum 15), the same 15-minute
/// reminder, the same escape / fold / file-name rules. The only
/// deliberate divergence is failure reporting: the trunk's `build`
/// throws on a bad event; Swift returns nil (see `build`).
enum GroupIcs {
    /// SLT is America/Los_Angeles (PST in December, PDT in
    /// summer) — the trunk's `SLT_ZONE`.
    static let sltTimeZone = TimeZone(identifier: "America/Los_Angeles")!

    private static func compileRegex(
        _ pattern: String,
        options: NSRegularExpression.Options = []
    ) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            preconditionFailure("Invalid regex pattern: \(error)")
        }
    }

    private static let isoDateTime = compileRegex(
        #"\b(20\d{2})-(\d{1,2})-(\d{1,2})(?:[T\s]+(\d{1,2}):(\d{2}))?\b"#
    )
    private static let usDateTime = compileRegex(
        #"\b(\d{1,2})/(\d{1,2})/(20\d{2})(?:\s+(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm|AM|PM)?)?\b"#
    )
    private static let timeAmpm = compileRegex(
        #"\b(\d{1,2})(?::(\d{2}))?\s*(am|pm|AM|PM)\s*(SLT|PST|PDT|UTC|GMT)?\b"#
    )
    private static let slurlPattern = compileRegex(
        #"secondlife://[^\s<>"]+"#, options: .caseInsensitive
    )
    private static let eventHint = compileRegex(
        #"\b(event|party|dj|live|meeting|class|show|concert|set|slt|am|pm|20\d{2}-\d{1,2}-\d{1,2})\b"#,
        options: .caseInsensitive
    )
    private static let zoneToken = compileRegex(
        #"\b(SLT|PST|PDT)\b"#, options: .caseInsensitive
    )
    private static let utcToken = compileRegex(
        #"\b(UTC|GMT)\b"#, options: .caseInsensitive
    )

    /// Heuristic for highlighting calendar export on
    /// event-oriented notices, verbatim from the trunk's
    /// `looksLikeEventNotice`: an event word, or a SLurl.
    static func looksLikeEventNotice(subject: String, body: String) -> Bool {
        let combined = "\(subject)\n\(body)"
        return eventHint.firstMatch(in: combined) != nil
            || slurlPattern.firstMatch(in: combined) != nil
    }

    /// Build an event from a notice, verbatim from the trunk's
    /// `fromGroupNotice`: the zone is SLT when the text names
    /// SLT/PST/PDT, UTC when it names UTC/GMT, else the caller's
    /// default (the trunk passes the system zone from the UI);
    /// the start is the first date/time the text carries, else the
    /// next upcoming hour; the location is the first SLurl; the
    /// description is "Group: …" + "From: …" + the body.
    static func event(
        for notice: GroupNoticeRow,
        now: Date = Date(),
        defaultTimeZone: TimeZone = .current,
        durationMinutes: Int = 60
    ) -> GroupNoticeIcsEvent {
        let combined = "\(notice.subject)\n\(notice.body)"
        let effectiveZone: TimeZone
        if zoneToken.firstMatch(in: combined) != nil {
            effectiveZone = sltTimeZone
        } else if utcToken.firstMatch(in: combined) != nil {
            effectiveZone = TimeZone(secondsFromGMT: 0)!
        } else {
            effectiveZone = defaultTimeZone
        }
        let start = parseNoticeStartInstant(combined, now: now, zone: effectiveZone)
        var header = ""
        if !notice.groupName.isEmpty && notice.groupName != "—" {
            header += "Group: \(notice.groupName)\n"
        }
        if !notice.fromName.isEmpty {
            header += "From: \(notice.fromName)\n"
        }
        if !notice.body.isEmpty {
            if !header.isEmpty { header += "\n" }
            header += notice.body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return GroupNoticeIcsEvent(
            uid: "\(notice.id.uuidString)@linkpoint",
            summary: notice.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (notice.groupName != "—" && !notice.groupName.isEmpty ? notice.groupName : "Second Life group notice")
                : notice.subject,
            start: start,
            end: start.addingTimeInterval(TimeInterval(max(durationMinutes, 15) * 60)),
            description: header.isEmpty ? nil : header,
            location: slurlPattern.firstMatch(in: combined).map { match(in: combined, $0) },
            stamp: now,
            reminders: [15]
        )
    }

    /// The trunk's `parseNoticeStartInstant`, in the same order:
    /// ISO date (time optional, default 12:00), US date (time +
    /// am/pm optional, default 12:00), bare time with am/pm (today
    /// in the token's zone, tomorrow when already past), else the
    /// next upcoming hour. An out-of-range date falls through to
    /// the next pattern, exactly as the trunk's runCatching does.
    static func parseNoticeStartInstant(_ text: String, now: Date, zone: TimeZone) -> Date {
        if let match = isoDateTime.firstMatch(in: text) {
            let groups = groupsOf(match, in: text)
            if let year = Int(groups[1]), let month = Int(groups[2]), let day = Int(groups[3]),
               (1 ... 12).contains(month), (1 ... 31).contains(day) {
                let hour = Int(groups[4]) ?? 12
                let minute = Int(groups[5]) ?? 0
                if (0 ... 23).contains(hour), (0 ... 59).contains(minute),
                   let date = dateInZone(year: year, month: month, day: day, hour: hour, minute: minute, zone: zone) {
                    return date
                }
            }
        }
        if let match = usDateTime.firstMatch(in: text) {
            let groups = groupsOf(match, in: text)
            if let month = Int(groups[1]), let day = Int(groups[2]), let year = Int(groups[3]),
               (1 ... 12).contains(month), (1 ... 31).contains(day) {
                let rawHour = Int(groups[4])
                let minute = Int(groups[5]) ?? 0
                let hour = rawHour.map { to24Hour($0, ampm: groups[6]) } ?? 12
                if (0 ... 23).contains(hour), (0 ... 59).contains(minute),
                   let date = dateInZone(year: year, month: month, day: day, hour: hour, minute: minute, zone: zone) {
                    return date
                }
            }
        }
        if let match = timeAmpm.firstMatch(in: text) {
            let groups = groupsOf(match, in: text)
            if let rawHour = Int(groups[1]), (1 ... 12).contains(rawHour) {
                let minute = Int(groups[2]) ?? 0
                let hour = to24Hour(rawHour, ampm: groups[3])
                let token = groups[4].uppercased()
                let tokenZone: TimeZone
                switch token {
                case "SLT", "PST", "PDT": tokenZone = sltTimeZone
                case "UTC", "GMT": tokenZone = TimeZone(secondsFromGMT: 0)!
                default: tokenZone = zone
                }
                if (0 ... 59).contains(minute) {
                    var calendar = Calendar(identifier: .gregorian)
                    calendar.timeZone = tokenZone
                    let today = calendar.dateComponents([.year, .month, .day], from: now)
                    var components = DateComponents()
                    components.year = today.year
                    components.month = today.month
                    components.day = today.day
                    components.hour = hour
                    components.minute = minute
                    if let candidate = calendar.date(from: components) {
                        if candidate > now { return candidate }
                        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: candidate) {
                            return tomorrow
                        }
                    }
                }
            }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let truncated = calendar.date(
            from: calendar.dateComponents([.year, .month, .day, .hour], from: now)
        )!
        return truncated.addingTimeInterval(3600)
    }

    /// The trunk's `to24Hour`: no am/pm → clamp 0...23; else the
    /// 12-hour value, pm adding 12 (12 pm stays 12, 12 am is 0).
    static func to24Hour(_ hour: Int, ampm: String) -> Int {
        if ampm.isEmpty { return min(max(hour, 0), 23) }
        let h = hour % 12
        return ampm.lowercased() == "pm" ? h + 12 : h
    }

    private static let icsDateFormatterLock = NSLock()
    private static let icsDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    /// The UTC `yyyyMMdd'T'HHmmss'Z'` stamp, verbatim from the
    /// trunk's `FORMAT`, backed by a thread-safe cached formatter.
    static func dateString(_ date: Date) -> String {
        icsDateFormatterLock.lock()
        defer { icsDateFormatterLock.unlock() }
        return icsDateFormatter.string(from: date)
    }

    /// Escape one content value, verbatim from the trunk's
    /// `escape`: backslash first, then ; and ,, then line breaks
    /// become \n.
    static func escape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    /// Fold a content line to 75 octets (not characters);
    /// continuation lines start with a space — verbatim from the
    /// trunk's `fold`.
    static func fold(_ line: String) -> String {
        guard line.utf8.count > 75 else { return line }
        var out: [String] = []
        var current = ""
        var size = 0
        for scalar in line.unicodeScalars {
            let bytes = scalar.utf8.count
            if size + bytes > 75 {
                out.append(current)
                current = " "
                size = 1
            }
            current.unicodeScalars.append(scalar)
            size += bytes
        }
        out.append(current)
        return out.joined(separator: "\r\n")
    }

    /// Build the .ics text (RFC 5545), verbatim from the trunk's
    /// `build`: VCALENDAR 2.0, PRODID
    /// "-//Linkpoint Viewer//Group notices//EN", one VEVENT with
    /// a 15-minute VALARM, CRLF line ends. Returns nil when the
    /// event is unbuildable (empty uid, a newline in the uid, or
    /// end not after start) — the trunk throws there; Swift has
    /// no throwing caller, so the failure is a nil, never a crash.
    static func build(_ event: GroupNoticeIcsEvent) -> String? {
        guard !event.uid.isEmpty,
              !event.uid.contains("\r"), !event.uid.contains("\n"),
              event.end > event.start else { return nil }
        var lines: [String] = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//Linkpoint Viewer//Group notices//EN",
            "CALSCALE:GREGORIAN",
            "BEGIN:VEVENT",
            "UID:\(event.uid)",
            "DTSTAMP:\(dateString(event.stamp))",
            "DTSTART:\(dateString(event.start))",
            "DTEND:\(dateString(event.end))",
            "SUMMARY:\(escape(event.summary.isEmpty ? "Second Life notice" : event.summary))",
        ]
        if let description = event.description, !description.isEmpty {
            lines.append("DESCRIPTION:\(escape(description))")
        }
        if let location = event.location, !location.isEmpty {
            lines.append("LOCATION:\(escape(location))")
        }
        for minutes in event.reminders where (0 ... 40320).contains(minutes) {
            lines += [
                "BEGIN:VALARM",
                "ACTION:DISPLAY",
                "DESCRIPTION:Reminder",
                "TRIGGER:-PT\(minutes)M",
                "END:VALARM",
            ]
        }
        lines += ["END:VEVENT", "END:VCALENDAR"]
        return lines.map(fold).joined(separator: "\r\n") + "\r\n"
    }

    /// The share file name, verbatim from the trunk's `fileName`:
    /// non-alphanumerics become "-", trimmed, at most 40 chars,
    /// "notice" when nothing is left, plus ".ics".
    static func fileName(summary: String) -> String {
        let base = summary
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let trimmed = String(base.prefix(40))
        return "\(trimmed.isEmpty ? "notice" : trimmed).ics"
    }

    // MARK: - Private helpers

    private static func dateInZone(year: Int, month: Int, day: Int, hour: Int, minute: Int, zone: TimeZone) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        return calendar.date(from: components)
    }

    /// Capture groups of a match as strings ("" when a group did
    /// not participate), indexed from 1 like the trunk's
    /// `groupValues`.
    private static func groupsOf(_ match: NSTextCheckingResult, in text: String) -> [String] {
        var out: [String] = [""]
        for index in 1 ..< match.numberOfRanges {
            let range = match.range(at: index)
            if range.location != NSNotFound, let swiftRange = Range(range, in: text) {
                out.append(String(text[swiftRange]))
            } else {
                out.append("")
            }
        }
        return out
    }

    private static func match(in text: String, _ result: NSTextCheckingResult) -> String {
        guard let swiftRange = Range(result.range, in: text) else { return "" }
        return String(text[swiftRange])
    }
}

#if canImport(CoreTransferable) && canImport(UniformTypeIdentifiers)
    enum GroupNoticeIcsExportError: Error {
        case unbuildableEvent
    }

    /// Lazy `Transferable` wrapper for exporting a `GroupNoticeRow` as
    /// an RFC 5545 `.ics` calendar file via `ShareLink`. Neither `.ics`
    /// text generation nor temporary file writes occur during SwiftUI
    /// view evaluation — both run only inside the `FileRepresentation`
    /// export closure when the user invokes Share.
    struct GroupNoticeIcsTransferable: Transferable, Sendable, Equatable {
        let notice: GroupNoticeRow

        /// Mirrors `GroupIcs.build(_:)`'s buildability guard without
        /// generating `.ics` text or touching the filesystem.
        var canExport: Bool {
            let uid = "\(notice.id.uuidString)@linkpoint"
            return !uid.isEmpty && !uid.contains("\r") && !uid.contains("\n")
        }

        /// Suggested share filename matching `GroupIcs.fileName(summary:)`.
        var suggestedFileName: String {
            let summary = notice.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (notice.groupName != "—" && !notice.groupName.isEmpty ? notice.groupName : "Second Life group notice")
                : notice.subject
            return GroupIcs.fileName(summary: summary)
        }

        /// Build the `.ics` text and write the temporary file on demand.
        /// Throws `GroupNoticeIcsExportError.unbuildableEvent` when
        /// `GroupIcs.build` returns `nil`.
        func writeTemporaryIcsFile(
            now: Date = Date(),
            defaultTimeZone: TimeZone = .current,
            directory: URL = FileManager.default.temporaryDirectory
        ) throws -> URL {
            let event = GroupIcs.event(for: notice, now: now, defaultTimeZone: defaultTimeZone)
            guard let text = GroupIcs.build(event) else {
                throw GroupNoticeIcsExportError.unbuildableEvent
            }
            let url = directory.appendingPathComponent(GroupIcs.fileName(summary: event.summary))
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        }

        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(exportedContentType: .calendarEvent) { item in
                let url = try item.writeTemporaryIcsFile()
                return SentTransferredFile(url)
            }
            .suggestedFileName { item in
                item.suggestedFileName
            }
        }
    }
#endif

private extension NSRegularExpression {
    /// The first match in `text`, or nil — the trunk's
    /// `Regex.find` / `containsMatchIn` shape.
    func firstMatch(in text: String) -> NSTextCheckingResult? {
        firstMatch(in: text, options: [], range: NSRange(text.startIndex..., in: text))
    }
}

// MARK: - Group Land & L$ Models (Firestorm LLPanelGroupLandMoney parity)

/// One parcel owned by a group, decoded from `PlacesReply` (`DFQ_GROUP_OWNED`).
struct GroupOwnedParcelRow: Identifiable, Equatable, Sendable {
    let id: String
    let ownerId: UUID
    let name: String
    let description: String
    let actualArea: Int
    let billableArea: Int
    let flags: Int
    let globalX: Double
    let globalY: Double
    let globalZ: Double
    let simName: String
    let snapshotId: UUID?
    let dwell: Float
    let price: Int

    init(
        id: String? = nil,
        ownerId: UUID,
        name: String,
        description: String = "",
        actualArea: Int,
        billableArea: Int = 0,
        flags: Int = 0,
        globalX: Double = 0,
        globalY: Double = 0,
        globalZ: Double = 0,
        simName: String = "",
        snapshotId: UUID? = nil,
        dwell: Float = 0,
        price: Int = 0
    ) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSim = simName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = id ?? "\(ownerId.uuidString)|\(trimmedSim)|\(Int(globalX))|\(Int(globalY))|\(trimmedName)"
        self.ownerId = ownerId
        self.name = trimmedName
        self.description = description
        self.actualArea = max(0, actualArea)
        self.billableArea = max(0, billableArea)
        self.flags = flags
        self.globalX = globalX
        self.globalY = globalY
        self.globalZ = globalZ
        self.simName = trimmedSim
        self.snapshotId = CapabilityAssetSentinelPolicy.snapshotOrInsigniaId(snapshotId)
        self.dwell = dwell
        self.price = price
    }

    /// Directory coordinates converted from Second Life global coordinates for
    /// `NavigationCoordinator.focusWorldMap` and `teleportFromInspector`.
    var directoryCoords: MapSearchTeleportPolicy.DirectoryCoords {
        MapSearchTeleportPolicy.directoryCoords(
            globalX: globalX,
            globalY: globalY,
            globalZ: globalZ,
            flags: Int64(flags)
        )
    }

    /// Formatted region + local coordinates label (e.g. `"Ahern (128, 128, 25)"`).
    var locationDisplay: String {
        let coords = directoryCoords
        if coords.hasPosition {
            let x = Int(coords.localX)
            let y = Int(coords.localY)
            let z = Int(coords.localZ)
            if !simName.isEmpty {
                return "\(simName) (\(x), \(y), \(z))"
            }
            return "(\(x), \(y), \(z))"
        }
        return simName.isEmpty ? "—" : simName
    }
}

/// Summary of group land usage, contributions, and over-limit status.
struct GroupLandQuotaSummary: Equatable, Sendable {
    let totalLandInUse: Int
    let totalContribution: Int
    let yourContribution: Int
    /// Maximum square meters this resident may contribute to the group (`nil` when grid tier cap is unavailable).
    let maxAvailableContribution: Int?

    /// Remaining available land tier (`max(0, totalContribution - totalLandInUse)`).
    var landAvailable: Int {
        max(0, totalContribution - totalLandInUse)
    }

    /// True when group-owned land exceeds total contributed tier.
    var isOverLimit: Bool {
        totalLandInUse > totalContribution
    }

    /// Deficit in square meters when `isOverLimit` is true (`0` otherwise).
    var overLimitDeficit: Int {
        max(0, totalLandInUse - totalContribution)
    }

    static func compute(
        parcels: [GroupOwnedParcelRow],
        members: [GroupMemberRow],
        membership: GroupMembership?,
        maxAvailableContribution: Int? = nil
    ) -> GroupLandQuotaSummary {
        let totalInUse = parcels.reduce(0) { $0 + max(0, $1.actualArea) }
        let yourContribution = max(0, membership?.contribution ?? 0)
        let memberContributionSum = members.reduce(0) { $0 + max(0, $1.contribution) }
        let totalContribution = max(memberContributionSum, yourContribution)
        return GroupLandQuotaSummary(
            totalLandInUse: totalInUse,
            totalContribution: totalContribution,
            yourContribution: yourContribution,
            maxAvailableContribution: maxAvailableContribution.map { max(0, $0) }
        )
    }
}

/// Validation result for editing personal land tier contribution (`SetGroupContribution`).
enum GroupContributionValidationResult: Equatable, Sendable {
    case valid(Int)
    case invalid(String)
}

enum GroupContributionValidation {
    /// Maximum reasonable tier value to prevent integer overflow on malformed input.
    static let absoluteUpperBound = 10_000_000

    static func validate(
        rawText: String,
        maxAvailableContribution: Int?
    ) -> GroupContributionValidationResult {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Int(trimmed) else {
            return .invalid("Enter a valid whole number in square meters.")
        }
        guard value >= 0 else {
            return .invalid("Land contribution cannot be negative.")
        }
        if let maxAvailableContribution, value > maxAvailableContribution {
            return .invalid("Contribution exceeds your available quota of \(maxAvailableContribution) m².")
        }
        if value > absoluteUpperBound {
            return .invalid("Land contribution exceeds the maximum allowed limit.")
        }
        return .valid(value)
    }
}

/// Sub-tabs inside the Group L$ Accounting section.
enum GroupAccountSubTab: String, CaseIterable, Identifiable, Sendable {
    case planning
    case details
    case sales

    var id: String { rawValue }
}

/// Group L$ Planning summary (`GroupAccountSummaryReply`, Low 354).
struct GroupAccountSummarySnapshot: Equatable, Sendable {
    let groupId: UUID
    let intervalDays: Int
    let currentInterval: Int
    let startDate: String
    let balance: Int
    let totalCredits: Int
    let totalDebits: Int
    let objectTaxCurrent: Int
    let lightTaxCurrent: Int
    let landTaxCurrent: Int
    let groupTaxCurrent: Int
    let parcelDirFeeCurrent: Int
    let objectTaxEstimate: Int
    let lightTaxEstimate: Int
    let landTaxEstimate: Int
    let groupTaxEstimate: Int
    let parcelDirFeeEstimate: Int
    let nonExemptMembers: Int
    let lastTaxDate: String
    let taxDate: String

    var currentTotalTax: Int {
        objectTaxCurrent + lightTaxCurrent + landTaxCurrent + groupTaxCurrent + parcelDirFeeCurrent
    }

    var estimatedTotalTax: Int {
        objectTaxEstimate + lightTaxEstimate + landTaxEstimate + groupTaxEstimate + parcelDirFeeEstimate
    }

    var netBalance: Int {
        totalCredits - totalDebits
    }
}

/// One line item from `GroupAccountDetailsReply` (Low 356).
struct GroupAccountDetailRow: Identifiable, Equatable, Sendable {
    let id: String
    let description: String
    let amount: Int

    init(id: String? = nil, description: String, amount: Int) {
        self.id = id ?? "\(description)|\(amount)"
        self.description = description
        self.amount = amount
    }
}

/// Group L$ Details statement (`GroupAccountDetailsReply`, Low 356).
struct GroupAccountDetailsSnapshot: Equatable, Sendable {
    let groupId: UUID
    let intervalDays: Int
    let currentInterval: Int
    let startDate: String
    let items: [GroupAccountDetailRow]

    var totalAmount: Int {
        items.reduce(0) { $0 + $1.amount }
    }
}

/// One sale/transaction row from `GroupAccountTransactionsReply` (Low 358).
struct GroupAccountTransactionRow: Identifiable, Equatable, Sendable {
    let id: String
    let time: String
    let user: String
    let typeCode: Int
    let item: String
    let amount: Int

    init(id: String? = nil, time: String, user: String, typeCode: Int, item: String, amount: Int) {
        self.id = id ?? "\(time)|\(user)|\(typeCode)|\(item)|\(amount)"
        self.time = time
        self.user = user
        self.typeCode = typeCode
        self.item = item
        self.amount = amount
    }
}

/// Group L$ Sales/Transactions history (`GroupAccountTransactionsReply`, Low 358).
struct GroupAccountTransactionsSnapshot: Equatable, Sendable {
    let groupId: UUID
    let intervalDays: Int
    let currentInterval: Int
    let startDate: String
    let items: [GroupAccountTransactionRow]

    var totalAmount: Int {
        items.reduce(0) { $0 + $1.amount }
    }
}

// MARK: - Contents picker type label (session 1716)

/// Android 0abc81d8 localized the Build Studio contents
/// row subtitle and icon content description via
/// InventoryActionLogic.assetTypeLabel(context); the iOS
/// contents tab already did both (s1714). The remaining
/// raw site was the add-to-object inventory picker row,
/// which rendered the English-only
/// InventoryActionLogic.assetTypeLabel. Picker rows now
/// resolve the same localized inventory label (script
/// 10/11 -> Script, link/folder-link, unknown keeps its
/// code) in the in-app locale; stored English typeLabel
/// stays for search.
enum ContentsInventoryPickerLabels {
    static func typeLabel(
        assetType: Int,
        labels: AssetTypeLabels = .english
    ) -> String {
        labels.inventoryLabel(for: assetType)
    }
}
