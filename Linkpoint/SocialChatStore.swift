// SocialChatStore.swift — @MainActor @Observable domain store for
// presence, group chat / notices / invites / offers, IM conversations,
// @mentions, group snooze, chat logs, script dialogs, Omnifilter/CmdLine,
// macros, and text-mode preferences.

import Foundation
import Observation

/// The outcome of one `SessionBridge.sendChatLine` call — what the
/// composer bar reports and whether the typed text clears.
///
/// s1339: moved here from ChatComposer.swift — Package.swift
/// excludes that app-only file from LinkpointCore while this
/// file is included, and the ungated sendChatLine (s1338)
/// references this type in the SwiftPM/macOS build.
enum ChatComposerOutcome: Equatable {
    /// The line went on the wire as chat — clear the field.
    case sent
    /// A CmdLine word consumed the line; the report is a local
    /// system line in chat — clear the field.
    case consumed
    /// A `/lua` macro line ran — clear the field.
    case macro
    /// A navigation or radar slash command ran locally in
    /// `NavigationCoordinator` — clear the field and surface the notice.
    case navigationHandled(notice: String?)
    /// A navigation or radar slash command could not execute (for example,
    /// target resident not nearby or no active region) — clear the field
    /// and surface the notice without sending public chat.
    case navigationNotice(String)
    /// No live session (or a transport error) — the text stays for
    /// retry.
    case notConnected
    /// Blank after trim — nothing happened.
    case empty
}

/// Result of sending an outbound `ScriptAnswerYes` (`Low 132`) reply to the simulator.
public enum ScriptPermissionSendOutcome: Equatable, Sendable {
    case sent(wireId: UInt32, answerBits: Int)
    case failed(String)
}

@MainActor
@Observable
final class SocialChatStore {
    // MARK: - Presence (mirror cycle 343)

    private(set) var presenceConfig: PresenceConfig
    /// Android 546aec92 outgoing-typing preferences
    /// (c891 labels, c892 policy); loaded at init,
    /// persisted by setChatTypingPreferences.
    private(set) var chatTypingPreferences: ChatTypingPreferences

    // MARK: - Group Chat / Notices / Invites / Offers (mirror cycle 82)

    private(set) var groupMemberships: [GroupMembership] = []
    private(set) var activeGroupId: UUID?
    private(set) var groupChatSessions: [GroupChatSessionRow] = []
    private(set) var groupNotices: [GroupNoticeRow] = []
    private(set) var groupNoticeSummariesByGroup: [UUID: [GroupNoticeSummaryRow]] = [:]
    private(set) var loadingNoticeListGroupIds: Set<UUID> = []
    private(set) var loadingNoticeDetailIds: Set<UUID> = []
    private(set) var sendingNoticeGroupIds: Set<UUID> = []
    private(set) var noticeStatusByGroup: [UUID: GroupNoticeStatusFeedback] = [:]
    private(set) var globalNoticeStatus: GroupNoticeStatusFeedback?
    private(set) var groupProfilesByGroup: [UUID: GridSearchGroupResult] = [:]
    private(set) var groupMembersByGroup: [UUID: [GroupMemberRow]] = [:]
    private(set) var groupRolesByGroup: [UUID: [GroupRoleRow]] = [:]
    private(set) var groupTitlesByGroup: [UUID: [GroupTitleChoiceRow]] = [:]
    private(set) var groupOwnTitlesByGroup: [UUID: String] = [:]
    private(set) var groupBansByGroup: [UUID: [GroupBanRow]] = [:]
    private(set) var groupOwnedParcelsByGroup: [UUID: [GroupOwnedParcelRow]] = [:]
    private(set) var groupAccountSummaryByGroup: [UUID: GroupAccountSummarySnapshot] = [:]
    private(set) var groupAccountDetailsByGroup: [UUID: GroupAccountDetailsSnapshot] = [:]
    private(set) var groupAccountTransactionsByGroup: [UUID: GroupAccountTransactionsSnapshot] = [:]
    private(set) var groupMaxLandContributionByGroup: [UUID: Int] = [:]
    private(set) var loadingGroupProfileIds: Set<UUID> = []
    private(set) var loadingGroupMembersIds: Set<UUID> = []
    private(set) var loadingGroupRolesIds: Set<UUID> = []
    private(set) var loadingGroupTitlesIds: Set<UUID> = []
    private(set) var loadingGroupBansIds: Set<UUID> = []
    private(set) var loadingGroupLandIds: Set<UUID> = []
    private(set) var updatingGroupContributionIds: Set<UUID> = []
    private(set) var loadingGroupAccountSummaryIds: Set<UUID> = []
    private(set) var loadingGroupAccountDetailsIds: Set<UUID> = []
    private(set) var loadingGroupAccountTransactionsIds: Set<UUID> = []
    private(set) var groupProfileErrorByGroup: [UUID: String] = [:]
    private(set) var groupMembersErrorByGroup: [UUID: String] = [:]
    private(set) var groupRolesErrorByGroup: [UUID: String] = [:]
    private(set) var groupTitlesErrorByGroup: [UUID: String] = [:]
    private(set) var groupBansErrorByGroup: [UUID: String] = [:]
    private(set) var groupLandErrorByGroup: [UUID: String] = [:]
    private(set) var groupAccountSummaryErrorByGroup: [UUID: String] = [:]
    private(set) var groupAccountDetailsErrorByGroup: [UUID: String] = [:]
    private(set) var groupAccountTransactionsErrorByGroup: [UUID: String] = [:]
    private(set) var groupAdminStatusByGroup: [UUID: GroupNoticeStatusFeedback] = [:]
    private(set) var sessionParticipantsBySession: [UUID: [GroupSessionParticipantRow]] = [:]
    private(set) var sessionRosterSourceBySession: [UUID: GroupSessionRosterSource] = [:]
    private(set) var moderationStatusBySession: [UUID: GroupNoticeStatusFeedback] = [:]
    private(set) var pendingModerationSessions: Set<UUID> = []
    private(set) var groupChatInvites: [GroupChatInviteRow] = []
    private(set) var pendingOffers: [PendingOfferRow] = []
    private(set) var groupChatEntries: [GroupChatEntry] = []
    private(set) var groupConversations: [GroupConversationRow] = []
    private(set) var lastGroupChatEntryByGroupId: [UUID: GroupChatEntry] = [:]
    private(set) var activeGroupSessionIds: Set<UUID> = []
    private(set) var groupNoticeCountsByGroupId: [UUID: Int] = [:]
    private(set) var groupTarget: GroupTarget?
    private(set) var conferenceTarget: GroupTarget?
    private(set) var groupSnoozes: [UUID: Int64] = [:]
    private(set) var resolvedGroupNames: [UUID: String] = [:]
    private(set) var cachedViewerUriAgentNames: [UUID: String] = [:]
    private(set) var inFlightViewerUriAgentLookups: Set<UUID> = []
    @ObservationIgnored private var completedViewerUriAgentLookups: Set<UUID> = []
    var pendingPaidOfferConfirmation: PendingOfferRow?

    // MARK: - Chat Translation & Active Gesture Triggers

    static let translateIncomingChatDefaultsKey = "linkpoint.chat.translate_incoming_chat"
    private(set) var translateIncomingChat: Bool = false
    private(set) var gestureTriggers: [LocalChatGestureTrigger] = []

    // MARK: - Chat Modernisation (mirror cycle 139)

    private(set) var localChatEntries: [LocalChatEntry] = []
    /// Session-scoped sent-line history shared across `WorldChatBar` and
    /// `LocalChatPaneView`; cleared in `resetForLogout()`.
    var localChatInputHistory = LocalChatInputHistory()
    /// Live chat retained across the last disconnect for
    /// the login banner's View-chat strip (G-698-1).
    /// Captured in `resetForLogout` before the entries
    /// clear; shown only beside an ordinary-drop notice
    /// (never kicked, never user logout -- the banner
    /// actions gate it), cleared when that notice is
    /// dismissed or acknowledged.
    private(set) var retainedChatSnapshot:
        NetworkHandoverRecoveryPolicy.RetainedChatSnapshot?
    private(set) var friendsList: [FriendRow] = []
    private(set) var nearbyResidents: [NearbyResidentRow] = []
    private(set) var recentPeople: [RecentPerson] = []
    private(set) var imTarget: ImTarget?
    private(set) var profileTarget: ResidentProfileTarget?
    private(set) var detachedImPartners: Set<UUID> = []
    private(set) var mentionCandidateNames: [String] = []
    private(set) var mutedResidentIds: Set<UUID> = []
    private(set) var muteListLoaded: Bool = false

    // MARK: - Wave 2: Capability Gates & Chat Link/Unread State

    /// Derived from runtime `linkpoint_base` capability probing for live
    /// `LoadURL` (`Low 194`) / `IM_GOTO_URL` (`28`) and `ScriptQuestion`
    /// (`Low 188`) / `ScriptAnswerYes` (`Low 132`) codecs.
    var supportsLiveNotificationProtocols: Bool {
        muteCapabilities.supportsLiveNotificationProtocols
    }

    /// Derived from runtime `linkpoint_base` capability probing (`ParcelInfoRequest` /
    /// `EventInfoRequest` directory inspector verbs).
    var supportsDirectoryParcelTeleport: Bool {
        muteCapabilities.directoryParcelTeleport
    }

    /// Derived from runtime `linkpoint_base` capability probing (`sendGroupNotice`,
    /// `requestGroupNotices`, and `setGroupAcceptNotices`).
    var supportsSendGroupNotice: Bool {
        muteCapabilities.sendGroupNotice
    }

    var supportsRequestGroupNotices: Bool {
        muteCapabilities.requestGroupNotices
    }

    var supportsSetGroupAcceptNotices: Bool {
        muteCapabilities.setGroupAcceptNotices
    }

    /// True only when the active bridge supports `sendGroupNotice` and the
    /// resident's membership in `groupId` includes `GP_NOTICES_SEND`.
    func canPublishGroupNotice(groupId: UUID) -> Bool {
        guard supportsSendGroupNotice else { return false }
        return groupMemberships.first(where: { $0.id == groupId })?.canSendNotices == true
    }

    /// Runtime `linkpoint_base` capability flags for Group Info administration.
    var supportsGroupMembers: Bool {
        muteCapabilities.groupMembers
    }

    var supportsGroupRoles: Bool {
        muteCapabilities.groupRoles
    }

    var supportsGroupTitles: Bool {
        muteCapabilities.groupTitles
    }

    var supportsGroupInvites: Bool {
        muteCapabilities.groupInvites
    }

    var supportsGroupEject: Bool {
        muteCapabilities.groupEject
    }

    var supportsGroupBans: Bool {
        muteCapabilities.groupBans
    }

    var supportsGroupRoleMutations: Bool {
        muteCapabilities.groupRoleMutations
    }

    var supportsGroupInfoUpdate: Bool {
        muteCapabilities.groupInfoUpdate
    }

    var supportsGroupLandParcels: Bool {
        muteCapabilities.groupLandParcels
    }

    var supportsGroupLandContribution: Bool {
        muteCapabilities.groupLandContribution
    }

    var supportsGroupAccounting: Bool {
        muteCapabilities.groupAccounting
    }

    func groupLandQuotaSummary(for groupId: UUID) -> GroupLandQuotaSummary {
        GroupLandQuotaSummary.compute(
            parcels: groupOwnedParcelsByGroup[groupId] ?? [],
            members: groupMembersByGroup[groupId] ?? [],
            membership: membership(for: groupId),
            maxAvailableContribution: groupMaxLandContributionByGroup[groupId]
        )
    }

    /// Memberships where the resident holds `GP_MEMBER_INVITE` (`1 << 1`).
    var invitableGroups: [GroupMembership] {
        groupMemberships.filter(\.canInviteMembers)
    }

    func membership(for groupId: UUID) -> GroupMembership? {
        groupMemberships.first(where: { $0.id == groupId })
    }

    func canEditGroupIdentity(groupId: UUID) -> Bool {
        hasActiveSession && (membership(for: groupId)?.canEditGroupIdentity == true)
    }

    /// Resolves the resident's active title in `groupId` from `ownTitles`,
    /// the selected `titleChoices` row, or the hydrated group profile.
    func activeGroupTitle(for groupId: UUID) -> String? {
        if let own = groupOwnTitlesByGroup[groupId]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !own.isEmpty {
            return own
        }
        if let selected = groupTitlesByGroup[groupId]?
            .first(where: \.isSelected)?
            .title
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !selected.isEmpty {
            return selected
        }
        if let memberTitle = groupProfilesByGroup[groupId]?
            .memberTitle
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !memberTitle.isEmpty {
            return memberTitle
        }
        return nil
    }

    func canInviteToGroup(groupId: UUID) -> Bool {
        hasActiveSession && (membership(for: groupId)?.canInviteMembers == true)
    }

    func canEjectFromGroup(groupId: UUID) -> Bool {
        hasActiveSession && (membership(for: groupId)?.canEjectMembers == true)
    }

    func canBanFromGroup(groupId: UUID) -> Bool {
        hasActiveSession && (membership(for: groupId)?.canBanMembers == true)
    }

    func canModifyMemberRoles(groupId: UUID) -> Bool {
        hasActiveSession && (membership(for: groupId)?.canModifyMemberRoles == true)
    }

    func canManageGroupRoles(groupId: UUID) -> Bool {
        hasActiveSession && (membership(for: groupId)?.canManageRoles == true)
    }

    /// Derived from runtime `linkpoint_base` capability probing (`UserReport` abuse report verb).
    var supportsUserReport: Bool {
        muteCapabilities.userReport
    }

    /// True only when connected to a live session and `linkpoint_base` exposes `UserReport`.
    var canSubmitAbuseReport: Bool {
        hasActiveSession && supportsUserReport
    }

    // MARK: - Slice 3: Server Mute List & Local Asset Blacklist

    private(set) var muteList: [MuteEntry] = []
    private(set) var muteListLoading: Bool = false
    private(set) var muteListStatusMessage: String?
    private(set) var muteCapabilities: LinkpointBaseCapabilities = .none
    @ObservationIgnored let assetBlacklistStore = AssetBlacklistStore()
    private(set) var assetBlacklistSnapshot: AssetBlacklistSnapshot = .empty
    @ObservationIgnored private var assetBlacklistPersistenceKey: String?

    private(set) var chatUnreadCounts: ChatUnreadCounts485 = ChatUnreadCounts485()
    @ObservationIgnored private var chatReadCursors = ChatReadCursorState()

    // MARK: - Layer A Social Suite & Notification Center

    private(set) var typingPeers: Set<String> = []
    @ObservationIgnored private var typingPeerExpiry = TypingPeerExpiryPolicy()
    @ObservationIgnored private var typingPeerExpiryTask: Task<Void, Never>?
    var imTargetPartner: (id: UUID, name: String)?
    private(set) var notifications: [NotificationRecord] = []
    private(set) var notificationDoNotDisturb: Bool = false
    var showingNotificationDrawer: Bool = false
    private(set) var pendingSettingsScrollTarget = NotificationsConnectionSettingsPolicy.ScrollTargetRequest(key: nil)
    private(set) var openSettingsRequestCount: Int = 0
    private(set) var pendingScriptPermissions: [ScriptPermissionPrompt] = []
    private(set) var scriptPermissionErrorMessage: String?
    private(set) var scriptPermissionAuditLog: [String] = []
    private(set) var groupUnreadCounts: [UUID: Int] = [:]
    private(set) var mutedResidents: [MutedResidentRecord] = []
    private(set) var lastSocialActionMessage: String?

    var notificationsDoNotDisturb: Bool { notificationDoNotDisturb }

    @ObservationIgnored let localContactsStore: LocalContactsStore
    @ObservationIgnored private let recentPeopleTracker = RecentPeopleTracker()
    @ObservationIgnored private let recentPeopleStore: RecentPeopleStore
    @ObservationIgnored private var recentPeopleAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var previousNearbyResidentIds: Set<UUID> = []
    @ObservationIgnored private var lastRecentLocalChatId: Int64 = Int64.min
    /// Mirror cycle 939: highest local-chat row id
    /// already offered to onLiveLocalChatEntry, so
    /// full-list republication never re-records a
    /// bubble. A stream whose ids restart below the
    /// watermark (new session) resets it.
    @ObservationIgnored private var lastOverheadChatId:
        Int64 = Int64.min
    @ObservationIgnored private var lastRecentImChatId: Int64 = Int64.min
    @ObservationIgnored private let muteStore: ResidentMuteStore
    @ObservationIgnored private let preferencesDefaults: UserDefaults
    @ObservationIgnored private var pendingTeleportRequests: [PendingOfferRow] = []
    @ObservationIgnored private var seenScriptPermissionOfferIds: Set<String> = []
    @ObservationIgnored private var seenLoadUrlOfferIds: Set<String> = []
    @ObservationIgnored var socialActionsGateway: any SocialActionsGateway = PendingBaseSocialActionsGateway()
    @ObservationIgnored var onSetVoicePeerMuted: ((UUID, Bool) -> Void)?
    /// Mirror cycle 939: live local-chat rows for the
    /// overhead chat-bubble host feed. Fired once per
    /// newly seen, mute-filtered, non-history,
    /// non-system row with a speaker id (watermark
    /// below); the viewport host maps rows to
    /// OverheadChatUtterance and records them on the
    /// render engine. Nil when no viewport is up.
    @ObservationIgnored var onLiveLocalChatEntry:
        ((LocalChatEntry) -> Void)?
    /// Mirror cycle 939: fired after mute filters are
    /// reapplied (mute/unmute/grid reconcile) so the
    /// host can purge already-recorded bubbles from
    /// newly muted speakers/owners.
    @ObservationIgnored var onMuteFiltersReapplied:
        (() -> Void)?
    /// In-app locale for persisted notification text
    /// (Android 5f1807bd fromContext): LinkpointApp
    /// keeps this on RenderingSettingsStore.appLocale;
    /// .current until wired, matching this file's
    /// locale-parameter defaults.
    @ObservationIgnored var notificationLocale: Locale = .current
    @ObservationIgnored var onLiveWebLinkNotification: ((NotificationRecord) -> Void)?
    @ObservationIgnored var onLiveSimulatorAlertNotification: ((NotificationRecord, [String: String]) -> Void)?

    @ObservationIgnored private let presenceAutoReplyPolicy = PresenceAutoReplyPolicy()
    @ObservationIgnored private var busyDndState = PresenceBusyDndPolicy.State()
    @ObservationIgnored private(set) var idleAutoAwayState = PresenceIdleAutoAwayPolicy.State()
    @ObservationIgnored private var idleAutoAwayTask: Task<Void, Never>?
    @ObservationIgnored private var lastIdleRescheduleMs: Int64 = 0
    @ObservationIgnored private var lastAutoReplyChatId: Int64 = Int64.min
    @ObservationIgnored private var lastGroupUnreadChatId: Int64 = Int64.min
    @ObservationIgnored private var notificationAccountId: String?
    @ObservationIgnored private var notificationNextId: Int64 = 1
    @ObservationIgnored private var recordedOfferNotificationIds: Set<String> = []
    @ObservationIgnored private var recordedDialogNotificationIds: Set<String> = []
    @ObservationIgnored private var answeredNoticeAttachments: [UUID: GroupNoticeAttachmentState] = [:]
    @ObservationIgnored private(set) var signedInAgentId: UUID?
    @ObservationIgnored private var signedInDisplayName: String?

    // MARK: - App-Only Excluded-Type State (UIKit / App Target)

    // c666: MacroPreferences is Foundation + linkpoint_base only and
    // MacroPreferences.swift is excluded from SwiftPM LinkpointCore,
    // while SessionBridge (both app targets) reads commandPrefix —
    // gate on !SWIFT_PACKAGE, not UIKit (d1b96a70 macOS job
    // 153437590509; c663 precedent).
    #if !SWIFT_PACKAGE
        private(set) var macroPreferences: MacroPreferences = .default
    #endif
    // c663: imChatEntries/scriptDialogs are platform-neutral
    // (ImChatEntry in LocalChatModel, ScriptDialog in the
    // app-target ScriptDialog.swift, both excluded from SwiftPM
    // LinkpointCore) and the macOS app target compiles
    // MessagesView/ScriptDialogView against them — gate on
    // !SWIFT_PACKAGE, not UIKit (cc441af8 Appetize macOS job
    // 153388983709; c660 precedent above).
    #if !SWIFT_PACKAGE
        private(set) var imChatEntries: [ImChatEntry] = []
        private(set) var scriptDialogs: [ScriptDialog] = []
    #endif
    // c660: omnifilter/cmdline/textmode/filter-log state is
    // platform-neutral (Foundation + linkpoint_base types, excluded
    // from SwiftPM LinkpointCore) and the macOS app target compiles
    // OmnifilterViews/AssetStreamingView against it — gate on
    // !SWIFT_PACKAGE, not UIKit (Appetize 49770465202 macOS job).
    #if !SWIFT_PACKAGE
        private(set) var omnifilterPreferences: OmnifilterPreferences = .default
        private(set) var cmdLinePreferences: CmdLinePreferences = .default
        private(set) var filterLogEntries: [FilterLogEntryRow] = []
        private(set) var textModePreferences: TextModePreferences = .default
    #endif

    // Reactive mention name sources (fed by FlowBridge, no `.value_` polling)
    @ObservationIgnored private var nearbyAvatarNames: [String] = []
    @ObservationIgnored private var friendNames: [String] = []

    // Account bindings & chat-log state
    private(set) var hasActiveSession: Bool = false
    @ObservationIgnored private(set) var capabilities: [String: String] = [:]
    @ObservationIgnored private(set) var endpointSecurityPolicy: EndpointSecurityPolicy = .publicOnly
    @ObservationIgnored private(set) var inFlightProfileFetchIds: Set<UUID> = []
    @ObservationIgnored private var inFlightProfileFetchCounts: [UUID: Int] = [:]
    @ObservationIgnored private(set) var inFlightProfileSummaryFetchIds: Set<UUID> = []
    @ObservationIgnored private var groupSnoozeAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var chatLogAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var lastRecordedChatId: Int64 = Int64.min
    @ObservationIgnored private var macroAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var omnifilterAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var cmdLineAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var textModeAccount: (gridKey: String, name: String)?
    @ObservationIgnored private var lastAutomationResult: MacroRunSummary?

    // Protocol-typed resident profile & social actions gateway (wired by SessionBridge)
    @ObservationIgnored var residentProfileGateway: any ResidentProfileGateway = PendingBaseResidentProfileGateway()
    @ObservationIgnored var groupChatModerationGateway: any GroupChatModerationGateway = UnavailableGroupChatModerationGateway()
    private(set) var cachedProfileDetails: [UUID: ResidentProfileDetails] = [:]
    private(set) var cachedProfileBornOn: [UUID: String] = [:]
    private(set) var profileLoadStates: [UUID: ResidentProfileLoadState] = [:]
    @ObservationIgnored var onProfileDetailsCached: ((UUID, ResidentProfileDetails) -> Void)?
    @ObservationIgnored var onProfileBornOnCached: ((UUID, String) -> Void)?
    @ObservationIgnored private var inFlightRadarProfileLookups: Set<UUID> = []
    @ObservationIgnored private var completedRadarProfileLookups: Set<UUID> = []
    @ObservationIgnored private var pendingRadarProfileQueue: [UUID] = []
    @ObservationIgnored private var pendingRadarProfileQueuedSet: Set<UUID> = []
    static let maxConcurrentRadarProfileLookups = 3

    // Session action callbacks (wired by SessionBridge)
    @ObservationIgnored var onOpenGroupChat: ((UUID) -> Void)?
    @ObservationIgnored var onStartConferenceIm: (([UUID], String?) -> UUID?)?
    @ObservationIgnored var onSendGroupChat: ((UUID, String) -> Bool)?
    @ObservationIgnored var onLeaveGroupChat: ((UUID) -> Void)?
    @ObservationIgnored var onRequestGroupNotices: ((UUID) -> Bool)?
    @ObservationIgnored var onRequestGroupNotice: ((UUID) -> Bool)?
    @ObservationIgnored var onActivateGroupTag: ((UUID, @escaping @MainActor (Result<Bool, Error>) -> Void) -> Void)?
    @ObservationIgnored var onLeaveGroup: ((UUID, @escaping @MainActor (Result<Void, Error>) -> Void) -> Void)?
    @ObservationIgnored var onSendGroupNotice: ((UUID, String, String, UUID?, @escaping @MainActor (Result<Void, Error>) -> Void) -> Void)?
    @ObservationIgnored var onAnswerGroupNoticeAttachment: ((GroupNoticeRow, Bool) -> Void)?
    @ObservationIgnored var onSetGroupAcceptNotices: ((UUID, Bool, Bool) -> Bool)?
    // Group Info Members, Roles, Titles, Invites, and Ban List callbacks (wired by SessionBridge)
    @ObservationIgnored var onRequestGroupProfile: ((UUID, @escaping @MainActor (Result<GridSearchGroupResult, Error>) -> Void) -> Void)?
    @ObservationIgnored var onRequestGroupMembers: ((UUID, @escaping @MainActor (Result<[GroupMemberRow], Error>) -> Void) -> Void)?
    @ObservationIgnored var onRequestGroupRoles: ((UUID, @escaping @MainActor (Result<[GroupRoleRow], Error>) -> Void) -> Void)?
    @ObservationIgnored var onRequestGroupTitles: ((UUID, @escaping @MainActor (Result<[GroupTitleChoiceRow], Error>) -> Void) -> Void)?
    @ObservationIgnored var onRequestGroupBans: ((UUID, @escaping @MainActor (Result<[GroupBanRow], Error>) -> Void) -> Void)?
    @ObservationIgnored var onUpdateGroupInfo: ((UUID, GroupInfoEditDraft, @escaping @MainActor (Result<Void, Error>) -> Void) -> Void)?
    @ObservationIgnored var onSetActiveGroupTitle: ((UUID, UUID, @escaping @MainActor (Result<Void, Error>) -> Void) -> Void)?
    @ObservationIgnored var onInviteGroupMembers: ((UUID, UUID, [UUID], @escaping @MainActor (Result<Void, Error>) -> Void) -> Void)?
    @ObservationIgnored var onEjectGroupMembers: ((UUID, [UUID], @escaping @MainActor (Result<Void, Error>) -> Void) -> Void)?
    @ObservationIgnored var onUpdateGroupMemberRoles: ((UUID, UUID, [UUID], [UUID], @escaping @MainActor (Result<Void, Error>) -> Void) -> Void)?
    @ObservationIgnored var onSaveGroupRole: ((UUID, GroupRoleDraft, @escaping @MainActor (Result<GroupRoleRow?, Error>) -> Void) -> Void)?
    @ObservationIgnored var onDeleteGroupRole: ((UUID, UUID, @escaping @MainActor (Result<Void, Error>) -> Void) -> Void)?
    @ObservationIgnored var onAddGroupBans: ((UUID, [UUID], @escaping @MainActor (Result<Void, Error>) -> Void) -> Void)?
    @ObservationIgnored var onRemoveGroupBans: ((UUID, [UUID], @escaping @MainActor (Result<Void, Error>) -> Void) -> Void)?
    // Group Land & L$ callbacks (wired by SessionBridge)
    @ObservationIgnored var onRequestGroupOwnedParcels: ((UUID, @escaping @MainActor (Result<[GroupOwnedParcelRow], Error>) -> Void) -> Void)?
    @ObservationIgnored var onSetGroupContribution: ((UUID, Int, @escaping @MainActor (Result<Void, Error>) -> Void) -> Void)?
    @ObservationIgnored var onRequestGroupAccountSummary: ((UUID, Int, Int, @escaping @MainActor (Result<GroupAccountSummarySnapshot, Error>) -> Void) -> Void)?
    @ObservationIgnored var onRequestGroupAccountDetails: ((UUID, Int, Int, @escaping @MainActor (Result<GroupAccountDetailsSnapshot, Error>) -> Void) -> Void)?
    @ObservationIgnored var onRequestGroupAccountTransactions: ((UUID, Int, Int, @escaping @MainActor (Result<GroupAccountTransactionsSnapshot, Error>) -> Void) -> Void)?
    @ObservationIgnored var onAcceptPendingOffer: ((PendingOfferRow) -> Void)?
    @ObservationIgnored var onDeclinePendingOffer: ((PendingOfferRow) -> Void)?
    @ObservationIgnored var onAcceptGroupChatInvite: ((GroupChatInviteRow) -> Void)?
    @ObservationIgnored var onDismissGroupChatInvite: ((GroupChatInviteRow) -> Void)?
    @ObservationIgnored var onSendInstantMessage: ((UUID, String) -> Bool)?
    @ObservationIgnored var onSendImTyping: ((UUID, Bool) -> Void)?
    /// Session 1750 local typing producer caller:
    /// SessionBridge binds these to ChatFromViewer
    /// START/STOP_TYPING ch0 and the AgentAnimation
    /// start/stop pair; the gate provider reports
    /// live-session + RLVa sendchat state so offline
    /// starts stay unmarked and retry (c904).
    @ObservationIgnored var onSendLocalTyping: ((Bool) -> Void)?
    @ObservationIgnored var onTypingAnimation: ((UUID, Bool) -> Void)?
    @ObservationIgnored var localTypingGateProvider:
        (() -> (connected: Bool, canSendChat: Bool))?
    /// Client-AO TYPING slot override; nil uses
    /// LocalTypingWire.defaultAnimationId.
    @ObservationIgnored var typingAnimationIdProvider:
        (() -> UUID?)?
    @ObservationIgnored var onLiveDirectMessageToast: (
        (_ id: String, _ partnerId: UUID, _ partnerName: String, _ body: String, _ timestampMs: Int64, _ isMuted: Bool) -> Void
    )?
    @ObservationIgnored var onLiveGroupMessageToast: (
        (_ id: String, _ groupId: UUID, _ groupName: String, _ senderName: String, _ body: String, _ timestampMs: Int64, _ isMuted: Bool, _ isSnoozed: Bool) -> Void
    )?
    @ObservationIgnored private var activeOutgoingTypingPartners: Set<UUID> = []
    @ObservationIgnored private var localTypingProducer =
        LocalTypingProducerState()
    @ObservationIgnored private var visibleImPartnerIds: Set<UUID> = []
    @ObservationIgnored private var visibleGroupIds: Set<UUID> = []
    @ObservationIgnored private var sendTypingAccountKey: String?
    @ObservationIgnored var onSetPresenceStatus: ((PresenceStatus) -> Void)?
    @ObservationIgnored var onUpdatePresenceConfig: ((PresenceConfig) -> Void)?
    @ObservationIgnored var onSnoozeGroup: ((UUID, Int64) -> Void)?
    @ObservationIgnored var onUnsnoozeGroup: ((UUID) -> Void)?
    @ObservationIgnored var onIsGroupSnoozed: ((UUID) -> Bool)?
    @ObservationIgnored var onSetNotificationDoNotDisturb: ((Bool) -> Void)?
    @ObservationIgnored var onClearFilterLog: (() -> Void)?
    @ObservationIgnored var onExportOmnifilterRuleSet: ((String) -> String?)?
    @ObservationIgnored var onOmnifilterSettingsText: (() -> String?)?
    @ObservationIgnored var onCmdLineSettingsText: (() -> String?)?
    @ObservationIgnored var onRunAutomationScriptText: ((String, @escaping (MacroRunSummary) -> Void) -> Void)?
    @ObservationIgnored var onRunConsoleCommand: ((String, @escaping (MacroRunSummary) -> Void) -> Void)?
    @ObservationIgnored var onRegisteredMacroCallbacks: (() -> [MacroCallbackSummary])?
    // Slice 3: Server Mute List & Local Asset Blacklist callbacks (wired by SessionBridge)
    @ObservationIgnored var onRequestMuteList: (() async -> [MuteEntry]?)?
    @ObservationIgnored var onAddMuteEntry: ((MuteEntry) async -> Bool)?
    @ObservationIgnored var onRemoveMuteEntry: ((MuteEntry) async -> Bool)?
    @ObservationIgnored var onLocalDerenderChanged: ((AssetBlacklistSnapshot) -> Void)?
    @ObservationIgnored var onSubmitAbuseReport: ((AbuseReportSubmission) async -> AbuseReportSubmissionResult)?
    // Live ScriptQuestion -> ScriptAnswerYes (Low 132) outbound hook (wired by SessionBridge)
    @ObservationIgnored var onAnswerScriptPermission: ((ScriptPermissionPrompt, Int, UInt32) -> ScriptPermissionSendOutcome)?
    // s1338: ungated from canImport(UIKit) — no UIKit API; macOS
    // WorldChatBar calls sendChatLine (Appetize 49656100983).
    @ObservationIgnored var onSendChatLine: ((String, LocalChatSpeechRange, Int, @escaping (ChatComposerOutcome) -> Void) -> Void)?
    /// Channel-0 navigation and radar slash-command hook (wired by `LinkpointApp`
    /// to `NavigationCoordinator.handleChatLine(_:range:)`).
    @ObservationIgnored var onHandleNavigationChatLine: ((String, RadarChatRange) -> NavigationSlashOutcome?)?
    #if !SWIFT_PACKAGE
        @ObservationIgnored var onApplyOmnifilterSettings: ((OmnifilterPreferences) -> Void)?
        @ObservationIgnored var onApplyCmdLineSettings: ((CmdLinePreferences) -> Void)?
        @ObservationIgnored var onImportOmnifilterRuleSet: ((String, String, @escaping (OmnifilterImportOutcome) -> Void) -> Void)?
        @ObservationIgnored var onApplyTextModeSettings: ((TextModePreferences) -> Void)?
    #endif
    #if !SWIFT_PACKAGE
        @ObservationIgnored var onApplyMacroSettings: ((MacroPreferences) -> Void)?
    #endif
    #if !SWIFT_PACKAGE
        @ObservationIgnored var onAnswerScriptDialog: ((ScriptDialog, Int) -> ScriptDialogSendOutcome)?
        @ObservationIgnored var onAnswerScriptDialogText: ((ScriptDialog, String) -> ScriptDialogSendOutcome)?
        @ObservationIgnored var onDismissScriptDialog: ((ScriptDialog) -> Void)?
    #endif

    init(
        chatLogStore: ChatLogStore? = ChatLogStore.appStore(),
        offlineOutboxStore: OfflineOutboxStore = .shared,
        muteDefaults: UserDefaults = .standard,
        recentPeopleRootDirectory: URL? = nil
    ) {
        self.chatLogStore = chatLogStore
        self.offlineOutboxStore = offlineOutboxStore
        self.localContactsStore = LocalContactsStore(defaults: muteDefaults)
        self.recentPeopleStore = RecentPeopleStore(rootDirectory: recentPeopleRootDirectory)
        self.muteStore = ResidentMuteStore(defaults: muteDefaults)
        self.preferencesDefaults = muteDefaults
        self.translateIncomingChat = muteDefaults.bool(forKey: Self.translateIncomingChatDefaultsKey)
        var initialPresence = PresenceStore.load(from: muteDefaults)
        initialPresence.status = .online
        self.presenceConfig = initialPresence
        self.chatTypingPreferences =
            ChatTypingPreferencesStore.load(from: muteDefaults)
    }

    // MARK: - Session Binding

    func bindSession(
        gridKey: String,
        name: String,
        agentId: String? = nil,
        displayName: String? = nil
    ) {
        hasActiveSession = true
        let nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
        if presenceConfig.status != .online {
            applyPresenceStatus(.online, isAutomatic: true, nowMs: nowMs)
        } else {
            busyDndState = PresenceBusyDndPolicy.State()
        }
        PresenceIdleAutoAwayPolicy.recordSessionConnected(nowMs: nowMs, state: &idleAutoAwayState)
        rescheduleIdleAutoAwayTimer(nowMs: nowMs)
        profileLoadStates = [:]
        signedInAgentId = agentId.flatMap { UUID(uuidString: $0) }
        signedInDisplayName = displayName ?? name
        localContactsStore.bindAccount(gridKey: gridKey, name: name)
        recentPeopleAccount = (gridKey: gridKey, name: name)
        previousNearbyResidentIds = []
        lastRecentLocalChatId = Int64.min
        lastRecentImChatId = Int64.min
        let persistedRecent = recentPeopleStore.load(gridKey: gridKey, name: name)
        recentPeople = recentPeopleTracker.hydrate(
            persistedRecent,
            selfId: signedInAgentId,
            knownNameLookup: { [weak self] id in
                self?.resolveViewerUriAgentName(for: id)
            }
        )
        muteStore.bindAccount(gridKey: gridKey, avatarName: name)
        mutedResidents = muteStore.entries
        mutedResidentIds = Set(mutedResidents.map(\.id))
        for muted in mutedResidents {
            onSetVoicePeerMuted?(muted.id, true)
        }
        socialActionsGateway.requestMuteList(hasSession: true)
        chatReadCursors.reset()
        chatUnreadCounts = ChatUnreadCounts485()
        groupSnoozeAccount = (gridKey: gridKey, name: name)
        groupSnoozes = GroupSnooze.pruneExpired(
            GroupSnooze.parse(GroupSnoozeStore.load(gridKey: gridKey, name: name)),
            nowMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        if let agentId, !agentId.isEmpty {
            restoreNotificationsForAccount(agentKey: agentId)
        }
        let typingAccountKey = (agentId?.isEmpty == false ? agentId : nil) ?? "\(gridKey)_\(name)"
        sendTypingAccountKey = typingAccountKey
        let accountSendTyping = PresenceStore.loadSendTyping(
            accountKey: typingAccountKey,
            fallback: true,
            from: preferencesDefaults
        )
        if presenceConfig.sendTyping != accountSendTyping {
            var updated = presenceConfig
            updated.sendTyping = accountSendTyping
            presenceConfig = updated
        }
        chatLogAccount = (gridKey: gridKey, name: name)
        lastRecordedChatId = Int64.min
        macroAccount = (gridKey: gridKey, name: name)
        omnifilterAccount = (gridKey: gridKey, name: name)
        cmdLineAccount = (gridKey: gridKey, name: name)
        textModeAccount = (gridKey: gridKey, name: name)
        loadAssetBlacklistForAccount(gridKey: gridKey, accountName: name)

        #if !SWIFT_PACKAGE
            macroPreferences = MacroPreferences.load(gridKey: gridKey, name: name)
            onApplyMacroSettings?(macroPreferences)
            textModePreferences = TextModePreferences.load(gridKey: gridKey, name: name)
            onApplyTextModeSettings?(textModePreferences)
            omnifilterPreferences = OmnifilterPreferences.load(gridKey: gridKey, name: name)
            cmdLinePreferences = CmdLinePreferences.load(gridKey: gridKey, name: name)
            onApplyOmnifilterSettings?(omnifilterPreferences)
            onApplyCmdLineSettings?(cmdLinePreferences)
        #endif
    }

    /// Reloads per-account chat/filter/macro/snooze preferences for the currently
    /// bound session after a backup restore completes.
    func reloadPersistedPreferencesForActiveAccount() {
        if let account = groupSnoozeAccount {
            groupSnoozes = GroupSnooze.pruneExpired(
                GroupSnooze.parse(GroupSnoozeStore.load(gridKey: account.gridKey, name: account.name)),
                nowMs: Int64(Date().timeIntervalSince1970 * 1_000)
            )
        }
        #if !SWIFT_PACKAGE
            if let account = macroAccount {
                macroPreferences = MacroPreferences.load(gridKey: account.gridKey, name: account.name)
                onApplyMacroSettings?(macroPreferences)
            }
            if let account = textModeAccount {
                textModePreferences = TextModePreferences.load(gridKey: account.gridKey, name: account.name)
                onApplyTextModeSettings?(textModePreferences)
            }
            if let account = omnifilterAccount {
                omnifilterPreferences = OmnifilterPreferences.load(gridKey: account.gridKey, name: account.name)
                onApplyOmnifilterSettings?(omnifilterPreferences)
            }
            if let account = cmdLineAccount {
                cmdLinePreferences = CmdLinePreferences.load(gridKey: account.gridKey, name: account.name)
                onApplyCmdLineSettings?(cmdLinePreferences)
            }
        #endif
    }

    // MARK: - Reactive StateFlow Intake (Zero `.value_` Polling)

    func applyGroupMemberships(_ rows: [GroupMembership]) {
        groupMemberships = rows
        for row in rows {
            if let clean = GroupInviteNameResolver.sanitizedGroupName(row.name) {
                resolvedGroupNames[row.id] = clean
            }
        }
        rebuildGroupConversations()
    }

    func applyGroupChatSessions(_ rows: [GroupChatSessionRow]) {
        groupChatSessions = rows
        rebuildActiveGroupSessionIds()
        rebuildGroupConversations()
    }

    func applyGroupNotices(_ rows: [GroupNoticeRow]) {
        let updatedRows = rows.map { row -> GroupNoticeRow in
            guard let localState = answeredNoticeAttachments[row.id] else {
                return row
            }
            var copy = row
            copy.attachmentState = localState
            return copy
        }
        groupNotices = updatedRows
        for notice in updatedRows {
            loadingNoticeDetailIds.remove(notice.id)
            if resolvedGroupNames[notice.groupId] == nil,
               let clean = GroupInviteNameResolver.sanitizedGroupName(notice.groupName) {
                resolvedGroupNames[notice.groupId] = clean
            }
        }
        rebuildGroupNoticeCountsByGroupId()
        rebuildGroupConversations()
    }

    func applyGroupNoticeSummaries(_ summariesByGroup: [UUID: [GroupNoticeSummaryRow]]) {
        groupNoticeSummariesByGroup = summariesByGroup
        for (groupId, summaries) in summariesByGroup {
            loadingNoticeListGroupIds.remove(groupId)
            if noticeStatusByGroup[groupId]?.isError == true {
                noticeStatusByGroup[groupId] = nil
            }
            for summary in summaries where resolvedGroupNames[groupId] == nil {
                if let clean = GroupInviteNameResolver.sanitizedGroupName(summary.groupName) {
                    resolvedGroupNames[groupId] = clean
                }
            }
        }
        if globalNoticeStatus?.isError == true {
            globalNoticeStatus = nil
        }
        rebuildGroupNoticeCountsByGroupId()
    }

    func applyGroupChatInvites(_ rows: [GroupChatInviteRow]) {
        groupChatInvites = rows
    }

    func applyPendingOffers(_ rows: [PendingOfferRow]) {
        let filteredCore = rows.filter { offer in
            guard let senderId = offer.blockableSenderId else { return true }
            return !muteStore.isMuted(agentId: senderId, name: offer.blockableSenderName)
        }
        let coreIds = Set(filteredCore.map(\.id))
        let remainingRequests = pendingTeleportRequests.filter { offer in
            guard !coreIds.contains(offer.id) else { return false }
            if let senderId = offer.blockableSenderId,
               muteStore.isMuted(agentId: senderId, name: offer.blockableSenderName) {
                return false
            }
            return true
        }
        pendingTeleportRequests = remainingRequests
        pendingOffers = filteredCore + remainingRequests
        if let pending = pendingPaidOfferConfirmation,
           !pendingOffers.contains(where: { $0.id == pending.id }) {
            pendingPaidOfferConfirmation = nil
        }
    }

    func applyLocalChatEntries(_ rows: [LocalChatEntry]) {
        let filtered = muteStore.filterLocalChat(rows)
        localChatEntries = filtered
        // Mirror cycle 939: overhead bubble host feed.
        // Rows arrive as full-list republications, so
        // emit only ids past the watermark; history,
        // system rows, and speaker-less rows never
        // become bubbles. Muted rows are already gone
        // (filterLocalChat above). Chat-type gating
        // (typing/debug) stays in OverheadChatBuffer.
        if let maxId = filtered.map(\.id).max() {
            if maxId < lastOverheadChatId {
                lastOverheadChatId = Int64.min
            }
            for entry in filtered
                where entry.id > lastOverheadChatId
                && !entry.history
                && entry.kind != .system
                && entry.fromId != nil {
                onLiveLocalChatEntry?(entry)
            }
            lastOverheadChatId = max(
                lastOverheadChatId, maxId
            )
        }
        var latestRecentSnapshot: [RecentPerson]?
        for entry in filtered {
            if let fromId = entry.fromId {
                noteResolvedAgentName(id: fromId, name: entry.fromName)
            }
            if entry.id > lastRecentLocalChatId {
                lastRecentLocalChatId = entry.id
                if let updated = recentPeopleTracker.recordLocalChatEntry(
                    entry,
                    selfId: signedInAgentId,
                    knownNameLookup: { [weak self] id in
                        self?.resolveViewerUriAgentName(for: id)
                    }
                ) {
                    latestRecentSnapshot = updated
                }
            }
        }
        if let latestRecentSnapshot {
            publishRecentPeople(latestRecentSnapshot)
        }
        recomputeChatUnreadCounts()
        rebuildMentionCandidates()
    }

    func applyGroupChatEntries(_ rows: [GroupChatEntry], logRecords: [ChatLogRecord] = []) {
        let filtered = muteStore.filterGroupChat(rows)
        groupChatEntries = filtered
        for entry in filtered {
            if let fromId = entry.fromId {
                noteResolvedAgentName(id: fromId, name: entry.fromName)
            }
        }
        for entry in filtered where entry.id > lastGroupUnreadChatId {
            lastGroupUnreadChatId = entry.id
            let snoozed = isGroupSnoozed(groupId: entry.groupId)
            if !entry.outgoing, !entry.history {
                if !snoozed {
                    groupUnreadCounts[entry.groupId, default: 0] += 1
                }
                let groupName = resolveGroupName(for: entry.groupId)
                onLiveGroupMessageToast?(
                    "group-\(entry.groupId.uuidString.lowercased())-\(entry.id)",
                    entry.groupId,
                    groupName,
                    entry.fromName,
                    entry.text,
                    entry.timestampMs,
                    false,
                    snoozed
                )
            }
        }
        if !logRecords.isEmpty {
            recordChatLogEntries(logRecords)
        }
        rebuildLastGroupChatEntryByGroupId()
        rebuildGroupConversations()
        recomputeChatUnreadCounts()
        rebuildMentionCandidates()
    }

    func applyNearbyAvatarNames(_ names: [String]) {
        nearbyAvatarNames = names
        rebuildMentionCandidates()
    }

    func applyFriendNames(_ names: [String]) {
        friendNames = names
        rebuildMentionCandidates()
    }

    func applyFriends(_ rows: [FriendRow]) {
        let sorted = FriendsDirectory.sortFriends(rows)
        friendsList = sorted
        for friend in sorted {
            noteResolvedAgentName(id: friend.id, name: friend.name)
        }
        friendNames = sorted.map(\.name).filter { !$0.isEmpty }
        let friendIds = Set(sorted.map(\.id))
        if !nearbyResidents.isEmpty {
            let updatedNearby = nearbyResidents.map { resident in
                NearbyResidentRow(
                    id: resident.id,
                    name: resident.name,
                    distanceMetres: resident.distanceMetres,
                    isFriend: friendIds.contains(resident.id)
                )
            }
            nearbyResidents = FriendsDirectory.sortNearby(updatedNearby)
        }
        rebuildMentionCandidates()
    }

    func applyNearbyResidents(_ rows: [NearbyResidentRow]) {
        let friendIds = Set(friendsList.map(\.id))
        let tagged = FriendsDirectory.nearbyWithIdentity(rows).map { resident in
            NearbyResidentRow(
                id: resident.id,
                name: resident.name,
                distanceMetres: resident.distanceMetres,
                isFriend: resident.isFriend || friendIds.contains(resident.id)
            )
        }
        nearbyResidents = FriendsDirectory.sortNearby(tagged)
        for resident in nearbyResidents {
            noteResolvedAgentName(id: resident.id, name: resident.name)
        }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
        let currentNearby = nearbyResidents.map { (id: $0.id, name: Optional($0.name)) }
        if let updated = recentPeopleTracker.recordNearbyUpdate(
            currentNearby: currentNearby,
            previousNearbyIds: previousNearbyResidentIds,
            timestampMs: nowMs,
            selfId: signedInAgentId,
            knownNameLookup: { [weak self] id in
                self?.resolveViewerUriAgentName(for: id)
            }
        ) {
            publishRecentPeople(updated)
        }
        previousNearbyResidentIds = Set(nearbyResidents.map(\.id))
        nearbyAvatarNames = nearbyResidents.map(\.name).filter { !$0.isEmpty }
        rebuildMentionCandidates()
    }

    func ingestRecentPeopleFromImEntries(_ entries: [ImChatEntry]) {
        var latestRecentSnapshot: [RecentPerson]?
        for entry in entries where entry.id > lastRecentImChatId {
            lastRecentImChatId = entry.id
            if let updated = recentPeopleTracker.recordImEntry(
                partnerId: entry.partnerId,
                fromId: entry.fromId,
                fromName: entry.fromName,
                outgoing: entry.outgoing,
                history: entry.history,
                timestampMs: entry.timestampMs,
                selfId: signedInAgentId,
                knownNameLookup: { [weak self] id in
                    self?.resolveViewerUriAgentName(for: id)
                }
            ) {
                latestRecentSnapshot = updated
            }
        }
        if let latestRecentSnapshot {
            publishRecentPeople(latestRecentSnapshot)
        }
    }

    /// Clears all tracked recent encounters in memory and deletes the active
    /// account's persisted recent-people file on disk.
    func clearRecentPeople() {
        recentPeople = recentPeopleTracker.clear()
        if let account = recentPeopleAccount {
            recentPeopleStore.clear(gridKey: account.gridKey, name: account.name)
        }
    }

    private func publishRecentPeople(_ snapshot: [RecentPerson]) {
        recentPeople = snapshot
        if let account = recentPeopleAccount {
            recentPeopleStore.save(snapshot, gridKey: account.gridKey, name: account.name)
        }
    }

    // s1385: apply* feed verbs are platform-neutral (state above is
    // !SWIFT_PACKAGE since c660/c663) and SessionBridge (both app
    // targets) calls them — gate on !SWIFT_PACKAGE, not UIKit
    // (7847567a Appetize macOS job 153459829885; c666 precedent).
    #if !SWIFT_PACKAGE
        func applyImChatEntries(_ rows: [ImChatEntry]) {
            let filtered = muteStore.filterImChat(rows)
            imChatEntries = filtered
            for entry in filtered {
                if let fromId = entry.fromId {
                    noteResolvedAgentName(id: fromId, name: entry.fromName)
                }
                let partnerName = entry.outgoing
                    ? (resolveViewerUriAgentName(for: entry.partnerId) ?? entry.partnerId.uuidString.lowercased())
                    : (entry.fromName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? (resolveViewerUriAgentName(for: entry.partnerId) ?? entry.partnerId.uuidString.lowercased())
                        : entry.fromName)
                recordOfflineOutboxImPeer(partnerId: entry.partnerId, displayName: partnerName)
            }
            ingestRecentPeopleFromImEntries(filtered)
            for entry in filtered where entry.id > lastAutoReplyChatId {
                lastAutoReplyChatId = entry.id
                guard !entry.outgoing, !entry.history else { continue }
                let senderId = entry.fromId ?? entry.partnerId
                typingPeers = NotificationCenterPolicy.typingPeers(
                    typingPeers,
                    dialog: 0,
                    from: senderId.uuidString.lowercased(),
                    fromGroup: false
                )
                typingPeerExpiry.noteStop(
                    peer: senderId.uuidString.lowercased()
                )
                let resolvedSenderName = entry.fromName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? (resolveViewerUriAgentName(for: entry.partnerId) ?? "Resident")
                    : entry.fromName
                onLiveDirectMessageToast?(
                    "im-\(entry.partnerId.uuidString.lowercased())-\(entry.id)",
                    entry.partnerId,
                    resolvedSenderName,
                    entry.text,
                    entry.timestampMs,
                    false
                )
            }
            var livePartners = Set(rows.map(\.partnerId))
            if let targetId = imTarget?.partnerId {
                livePartners.insert(targetId)
            }
            if let partnerTargetId = imTargetPartner?.id {
                livePartners.insert(partnerTargetId)
            }
            detachedImPartners = TornOffConversations.prune(
                detachedImPartners,
                livePartners: livePartners
            )
            recomputeChatUnreadCounts()
        }

        func applyFilterLog(_ rows: [FilterLogEntryRow]) {
            filterLogEntries = rows
        }

        func applyScriptDialogs(_ dialogs: [ScriptDialog]) {
            scriptDialogs = dialogs
        }
    #endif

    private func rebuildMentionCandidates() {
        var extraNames = groupChatEntries.map(\.fromName)
            + localChatEntries.filter { $0.kind != .system }.map(\.fromName)
        if friendsList.isEmpty { extraNames += friendNames }
        if nearbyResidents.isEmpty { extraNames += nearbyAvatarNames }
        mentionCandidateNames = PeopleListHelper.mentionCandidates(
            friends: friendsList,
            nearby: nearbyResidents,
            extraNames: extraNames,
            excluding: signedInDisplayName
        )
    }

    // MARK: - Presence (mirror cycle 343 + shell sync / Busy DND / idle auto-away)

    func setPresenceStatus(_ status: PresenceStatus) {
        applyPresenceStatus(status, isAutomatic: false)
    }

    private func applyPresenceStatus(
        _ status: PresenceStatus,
        isAutomatic: Bool,
        nowMs: Int64? = nil
    ) {
        let timestampMs = nowMs ?? Int64(Date().timeIntervalSince1970 * 1_000)
        let previousStatus = presenceConfig.status
        var updated = presenceConfig
        updated.status = status
        presenceConfig = updated

        let dndResult = PresenceBusyDndPolicy.handleStatusChange(
            from: previousStatus,
            to: status,
            currentDoNotDisturb: notificationDoNotDisturb,
            state: &busyDndState
        )
        if let nextDnd = dndResult.nextDoNotDisturb {
            notificationDoNotDisturb = nextDnd
            persistNotifications()
            onSetNotificationDoNotDisturb?(nextDnd)
        }

        if !isAutomatic {
            PresenceIdleAutoAwayPolicy.recordManualStatusChange(
                status,
                nowMs: timestampMs,
                state: &idleAutoAwayState
            )
        }
        rescheduleIdleAutoAwayTimer(nowMs: timestampMs)
        onSetPresenceStatus?(status)
    }

    func updatePresenceSettings(
        awayMessage: String,
        busyMessage: String,
        busyAutoDeclineTp: Bool,
        busyAutoDeclineInventory: Bool? = nil,
        busyAutoDeclineFriend: Bool? = nil,
        busyAutoDeclineGroupInvite: Bool? = nil,
        autoAwayTimeoutSeconds: Int? = nil,
        autoAwayOnBackground: Bool? = nil,
        onlineAutoResponseEnabled: Bool? = nil,
        onlineAutoResponseMessage: String? = nil,
        nonFriendAutoResponseEnabled: Bool? = nil,
        nonFriendAutoResponseMessage: String? = nil,
        mutedAutoResponseEnabled: Bool? = nil,
        mutedAutoResponseMessage: String? = nil,
        sendTyping: Bool? = nil
    ) {
        let effectiveSendTyping = sendTyping ?? presenceConfig.sendTyping
        let updated = PresenceConfig(
            status: presenceConfig.status,
            awayMessage: awayMessage,
            busyMessage: busyMessage,
            busyAutoDeclineTp: busyAutoDeclineTp,
            busyAutoDeclineInventory: busyAutoDeclineInventory ?? presenceConfig.busyAutoDeclineInventory,
            busyAutoDeclineFriend: busyAutoDeclineFriend ?? presenceConfig.busyAutoDeclineFriend,
            busyAutoDeclineGroupInvite: busyAutoDeclineGroupInvite ?? presenceConfig.busyAutoDeclineGroupInvite,
            autoAwayTimeoutSeconds: autoAwayTimeoutSeconds ?? presenceConfig.autoAwayTimeoutSeconds,
            autoAwayOnBackground: autoAwayOnBackground ?? presenceConfig.autoAwayOnBackground,
            onlineAutoResponseEnabled: onlineAutoResponseEnabled ?? presenceConfig.onlineAutoResponseEnabled,
            onlineAutoResponseMessage: onlineAutoResponseMessage ?? presenceConfig.onlineAutoResponseMessage,
            nonFriendAutoResponseEnabled: nonFriendAutoResponseEnabled ?? presenceConfig.nonFriendAutoResponseEnabled,
            nonFriendAutoResponseMessage: nonFriendAutoResponseMessage ?? presenceConfig.nonFriendAutoResponseMessage,
            mutedAutoResponseEnabled: mutedAutoResponseEnabled ?? presenceConfig.mutedAutoResponseEnabled,
            mutedAutoResponseMessage: mutedAutoResponseMessage ?? presenceConfig.mutedAutoResponseMessage,
            sendTyping: effectiveSendTyping
        )
        presenceConfig = updated
        PresenceStore.save(updated, to: preferencesDefaults)
        PresenceStore.saveSendTyping(
            effectiveSendTyping,
            accountKey: sendTypingAccountKey,
            to: preferencesDefaults
        )
        if !effectiveSendTyping {
            flushActiveOutgoingTypingStops()
        }
        onUpdatePresenceConfig?(updated)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1_000)
        rescheduleIdleAutoAwayTimer(nowMs: nowMs)
    }

    /// Updates the per-account `L10n.Settings.sendTyping` preference.
    /// Turning it off immediately transmits `IM_TYPING_STOP` for any active
    /// typing partner and suppresses all subsequent outgoing typing packets.
    func setSendTypingEnabled(_ enabled: Bool) {
        guard presenceConfig.sendTyping != enabled else { return }
        var updated = presenceConfig
        updated.sendTyping = enabled
        presenceConfig = updated
        PresenceStore.save(updated, to: preferencesDefaults)
        PresenceStore.saveSendTyping(
            enabled,
            accountKey: sendTypingAccountKey,
            to: preferencesDefaults
        )
        if !enabled {
            flushActiveOutgoingTypingStops()
        }
    }

    /// Applies the Android 546aec92 typing preferences:
    /// persists them and flushes matching stops
    /// immediately when a channel is disabled
    /// mid-typing (c892 IM transition; c904 local/
    /// animation producer, wired s1750).
    func setChatTypingPreferences(
        _ preferences: ChatTypingPreferences
    ) {
        guard chatTypingPreferences != preferences else { return }
        let old = chatTypingPreferences
        chatTypingPreferences = preferences
        ChatTypingPreferencesStore.save(
            preferences, to: preferencesDefaults
        )
        let actions = ChatTypingPreferencePolicy.transitionActions(
            from: old,
            to: preferences,
            activeChannels: activeOutgoingTypingPartners.isEmpty
                ? [] : [.instantMessage],
            animationPlaying: false
        )
        if actions.contains(.sendStop(.instantMessage)) {
            flushActiveOutgoingTypingStops()
        }
        let gate = localTypingGateProvider?()
            ?? (connected: false, canSendChat: false)
        dispatchLocalTypingActions(
            localTypingProducer.preferencesChanged(
                from: old, to: preferences,
                connected: gate.connected,
                canSendChat: gate.canSendChat
            )
        )
    }

    /// Composer typing edge for local chat (s1750):
    /// drives the c904 producer with the live gate
    /// and dispatches its actions to SessionBridge.
    func setLocalChatTyping(_ typing: Bool) {
        let gate = localTypingGateProvider?()
            ?? (connected: false, canSendChat: false)
        dispatchLocalTypingActions(
            localTypingProducer.setTyping(
                typing,
                preferences: chatTypingPreferences,
                connected: gate.connected,
                canSendChat: gate.canSendChat,
                animationId: typingAnimationIdProvider?()
                    ?? LocalTypingWire.defaultAnimationId
            )
        )
    }

    private func dispatchLocalTypingActions(
        _ actions: [LocalTypingProducerAction]
    ) {
        for action in actions {
            switch action {
            case .sendLocalStart:
                onSendLocalTyping?(true)
            case .sendLocalStop:
                onSendLocalTyping?(false)
            case .startAnimation(let id):
                onTypingAnimation?(id, true)
            case .stopAnimation(let id):
                onTypingAnimation?(id, false)
            }
        }
    }

    private func flushActiveOutgoingTypingStops() {
        let activePartners = activeOutgoingTypingPartners
        activeOutgoingTypingPartners.removeAll()
        for partnerId in activePartners {
            onSendImTyping?(partnerId, false)
        }
    }

    func recordUserInteraction(nowMs: Int64? = nil) {
        let timestampMs = nowMs ?? Int64(Date().timeIntervalSince1970 * 1_000)
        let action = PresenceIdleAutoAwayPolicy.recordUserInteraction(
            currentStatus: presenceConfig.status,
            nowMs: timestampMs,
            state: &idleAutoAwayState
        )
        if action == .restoreOnline {
            applyPresenceStatus(.online, isAutomatic: true, nowMs: timestampMs)
            return
        }
        guard idleAutoAwayState.isConnected,
              idleAutoAwayState.isForegroundActive,
              presenceConfig.status == .online,
              presenceConfig.autoAwayTimeoutSeconds > 0
        else {
            return
        }
        if timestampMs - lastIdleRescheduleMs >= 1_000 || idleAutoAwayTask == nil {
            rescheduleIdleAutoAwayTimer(nowMs: timestampMs)
        }
    }

    func handleIdleScenePhaseChanged(isForegroundActive: Bool, nowMs: Int64? = nil) {
        let timestampMs = nowMs ?? Int64(Date().timeIntervalSince1970 * 1_000)
        let action = PresenceIdleAutoAwayPolicy.recordScenePhase(
            isForegroundActive: isForegroundActive,
            autoAwayOnBackground: presenceConfig.autoAwayOnBackground,
            currentStatus: presenceConfig.status,
            nowMs: timestampMs,
            state: &idleAutoAwayState
        )
        switch action {
        case .setAutoAway:
            applyPresenceStatus(.away, isAutomatic: true, nowMs: timestampMs)
        case .restoreOnline:
            applyPresenceStatus(.online, isAutomatic: true, nowMs: timestampMs)
        case .none:
            break
        }
        if isForegroundActive {
            rescheduleIdleAutoAwayTimer(nowMs: timestampMs)
        } else {
            cancelIdleAutoAwayTimer()
        }
    }

    func evaluateIdleAutoAwayNow(nowMs: Int64? = nil) {
        let timestampMs = nowMs ?? Int64(Date().timeIntervalSince1970 * 1_000)
        let action = PresenceIdleAutoAwayPolicy.evaluateTimeout(
            currentStatus: presenceConfig.status,
            timeoutSeconds: presenceConfig.autoAwayTimeoutSeconds,
            nowMs: timestampMs,
            state: &idleAutoAwayState
        )
        if action == .setAutoAway {
            applyPresenceStatus(.away, isAutomatic: true, nowMs: timestampMs)
        }
    }

    private func cancelIdleAutoAwayTimer() {
        idleAutoAwayTask?.cancel()
        idleAutoAwayTask = nil
    }

    private func rescheduleIdleAutoAwayTimer(nowMs: Int64) {
        cancelIdleAutoAwayTimer()
        guard let remainingMs = PresenceIdleAutoAwayPolicy.remainingMilliseconds(
            currentStatus: presenceConfig.status,
            timeoutSeconds: presenceConfig.autoAwayTimeoutSeconds,
            nowMs: nowMs,
            state: idleAutoAwayState
        ) else {
            return
        }
        lastIdleRescheduleMs = nowMs
        idleAutoAwayTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(max(1, remainingMs)))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.evaluateIdleAutoAwayNow()
        }
    }

    // MARK: - Group Chat / Offers / Snooze Verbs

    /// Requests recent historical group notice summaries for every member group.
    func refreshGroupChat() {
        guard hasActiveSession else {
            globalNoticeStatus = GroupNoticeStatusFeedback(
                message: "Not connected. Reconnect to refresh group notices.",
                isError: true
            )
            return
        }
        let groupIds = groupMemberships.map(\.id)
        guard !groupIds.isEmpty else {
            globalNoticeStatus = nil
            return
        }
        var anyDispatched = false
        for groupId in groupIds where refreshGroupNotices(groupId: groupId) {
            anyDispatched = true
        }
        if anyDispatched {
            globalNoticeStatus = nil
        } else {
            globalNoticeStatus = GroupNoticeStatusFeedback(
                message: "Unable to refresh group notices right now.",
                isError: true
            )
        }
    }

    /// Requests recent historical notice summaries for a single group.
    @discardableResult
    func refreshGroupNotices(groupId: UUID) -> Bool {
        guard hasActiveSession else {
            loadingNoticeListGroupIds.remove(groupId)
            noticeStatusByGroup[groupId] = GroupNoticeStatusFeedback(
                message: "Not connected. Reconnect to refresh group notices.",
                isError: true
            )
            return false
        }
        loadingNoticeListGroupIds.insert(groupId)
        noticeStatusByGroup[groupId] = nil
        let dispatched = onRequestGroupNotices?(groupId) ?? false
        if !dispatched {
            loadingNoticeListGroupIds.remove(groupId)
            noticeStatusByGroup[groupId] = GroupNoticeStatusFeedback(
                message: "Could not request group notices. Check your connection and try again.",
                isError: true
            )
        }
        return dispatched
    }

    /// Fetches the full body and attachment metadata for a historical notice summary.
    @discardableResult
    func requestGroupNoticeDetail(noticeId: UUID, groupId: UUID? = nil) -> Bool {
        if groupNotices.contains(where: { $0.id == noticeId }) {
            loadingNoticeDetailIds.remove(noticeId)
            return true
        }
        guard hasActiveSession else {
            loadingNoticeDetailIds.remove(noticeId)
            let feedback = GroupNoticeStatusFeedback(
                message: "Not connected. Reconnect to open this notice.",
                isError: true
            )
            if let groupId {
                noticeStatusByGroup[groupId] = feedback
            } else {
                globalNoticeStatus = feedback
            }
            return false
        }
        loadingNoticeDetailIds.insert(noticeId)
        if let groupId {
            noticeStatusByGroup[groupId] = nil
        } else {
            globalNoticeStatus = nil
        }
        let dispatched = onRequestGroupNotice?(noticeId) ?? false
        if !dispatched {
            loadingNoticeDetailIds.remove(noticeId)
            let feedback = GroupNoticeStatusFeedback(
                message: "Could not load notice details. Try again.",
                isError: true
            )
            if let groupId {
                noticeStatusByGroup[groupId] = feedback
            } else {
                globalNoticeStatus = feedback
            }
        }
        return dispatched
    }

    /// True when the resident's group membership grants `GP_NOTICES_SEND` (`1 << 42`).
    func canSendGroupNotice(groupId: UUID) -> Bool {
        groupMemberships.first(where: { $0.id == groupId })?.canSendNotices ?? false
    }

    /// Member groups where the resident holds `GP_NOTICES_SEND` permission.
    var authorizedNoticeGroups: [GroupMembership] {
        groupMemberships.filter(\.canSendNotices)
    }

    /// Returns merged chronological notices (newest first), deduplicated by notice UUID.
    func mergedNotices(for groupId: UUID? = nil) -> [GroupNoticeListItem] {
        var names = resolvedGroupNames
        for membership in groupMemberships where !membership.name.isEmpty {
            names[membership.id] = membership.name
        }
        return mergeGroupNoticeItems(
            summariesByGroup: groupNoticeSummariesByGroup,
            fullNotices: groupNotices,
            groupId: groupId,
            groupNames: names
        )
    }

    /// Validates permissions and fields, dispatches `sendGroupNotice` via `linkpoint-base`,
    /// and triggers a notice list refresh for the group upon success.
    @discardableResult
    func sendGroupNotice(
        groupId: UUID,
        subject: String,
        body: String,
        attachmentItemId: UUID? = nil
    ) -> GroupNoticeSendResult {
        guard canSendGroupNotice(groupId: groupId) else {
            noticeStatusByGroup[groupId] = GroupNoticeStatusFeedback(
                message: "You do not have permission to send notices to this group.",
                isError: true
            )
            return .unauthorized
        }
        let validation = GroupNoticeComposerValidator.validate(subject: subject, body: body)
        if let error = validation.error {
            noticeStatusByGroup[groupId] = GroupNoticeStatusFeedback(
                message: error.message,
                isError: true
            )
            return .validationFailed(error)
        }
        guard hasActiveSession else {
            noticeStatusByGroup[groupId] = GroupNoticeStatusFeedback(
                message: "Not connected. Reconnect to send a group notice.",
                isError: true
            )
            return .disconnected
        }
        guard let handler = onSendGroupNotice else {
            noticeStatusByGroup[groupId] = GroupNoticeStatusFeedback(
                message: "Could not send group notice. Check your connection and try again.",
                isError: true
            )
            return .disconnected
        }
        sendingNoticeGroupIds.insert(groupId)
        var outcome: Result<Void, Error>?
        handler(
            groupId,
            validation.trimmedSubject,
            body.trimmingCharacters(in: .whitespacesAndNewlines),
            attachmentItemId
        ) { [weak self] result in
            outcome = result
            guard let self else { return }
            self.sendingNoticeGroupIds.remove(groupId)
            switch result {
            case .success:
                let sentFeedback = GroupNoticeStatusFeedback(
                    message: "Group notice sent.",
                    isError: false
                )
                _ = self.refreshGroupNotices(groupId: groupId)
                self.noticeStatusByGroup[groupId] = sentFeedback
                self.globalNoticeStatus = sentFeedback
                self.lastSocialActionMessage = sentFeedback.message
            case .failure(let error):
                let message = error.localizedDescription
                self.noticeStatusByGroup[groupId] = GroupNoticeStatusFeedback(
                    message: message,
                    isError: true
                )
                self.lastSocialActionMessage = message
            }
        }
        if case .failure = outcome {
            return .disconnected
        }
        sendingNoticeGroupIds.remove(groupId)
        return .sent
    }

    func clearGroupChat() {
        groupMemberships = []
        activeGroupId = nil
        groupChatSessions = []
        groupNotices = []
        groupNoticeSummariesByGroup = [:]
        loadingNoticeListGroupIds = []
        loadingNoticeDetailIds = []
        sendingNoticeGroupIds = []
        noticeStatusByGroup = [:]
        globalNoticeStatus = nil
        groupProfilesByGroup = [:]
        groupMembersByGroup = [:]
        groupRolesByGroup = [:]
        groupTitlesByGroup = [:]
        groupOwnTitlesByGroup = [:]
        groupBansByGroup = [:]
        groupOwnedParcelsByGroup = [:]
        groupAccountSummaryByGroup = [:]
        groupAccountDetailsByGroup = [:]
        groupAccountTransactionsByGroup = [:]
        groupMaxLandContributionByGroup = [:]
        loadingGroupProfileIds = []
        loadingGroupMembersIds = []
        loadingGroupRolesIds = []
        loadingGroupTitlesIds = []
        loadingGroupBansIds = []
        loadingGroupLandIds = []
        updatingGroupContributionIds = []
        loadingGroupAccountSummaryIds = []
        loadingGroupAccountDetailsIds = []
        loadingGroupAccountTransactionsIds = []
        groupProfileErrorByGroup = [:]
        groupMembersErrorByGroup = [:]
        groupRolesErrorByGroup = [:]
        groupTitlesErrorByGroup = [:]
        groupBansErrorByGroup = [:]
        groupLandErrorByGroup = [:]
        groupAccountSummaryErrorByGroup = [:]
        groupAccountDetailsErrorByGroup = [:]
        groupAccountTransactionsErrorByGroup = [:]
        groupAdminStatusByGroup = [:]
        sessionParticipantsBySession = [:]
        sessionRosterSourceBySession = [:]
        moderationStatusBySession = [:]
        pendingModerationSessions = []
        answeredNoticeAttachments = [:]
        groupChatInvites = []
        pendingOffers = []
        pendingPaidOfferConfirmation = nil
        resolvedGroupNames = [:]
        cachedViewerUriAgentNames = [:]
        inFlightViewerUriAgentLookups = []
        completedViewerUriAgentLookups = []
        pendingTeleportRequests = []
        groupChatEntries = []
        if !groupConversations.isEmpty {
            groupConversations = []
        }
        if !lastGroupChatEntryByGroupId.isEmpty {
            lastGroupChatEntryByGroupId = [:]
        }
        if !activeGroupSessionIds.isEmpty {
            activeGroupSessionIds = []
        }
        if !groupNoticeCountsByGroupId.isEmpty {
            groupNoticeCountsByGroupId = [:]
        }
        groupTarget = nil
        localChatEntries = []
        friendsList = []
        nearbyResidents = []
        imTarget = nil
        inFlightProfileFetchIds = []
        inFlightProfileFetchCounts = [:]
        inFlightProfileSummaryFetchIds = []
        profileTarget = nil
        detachedImPartners = []
        mutedResidents = []
        mutedResidentIds = []
        muteListLoaded = false
        cachedProfileDetails = [:]
        cachedProfileBornOn = [:]
        profileLoadStates = [:]
        inFlightRadarProfileLookups = []
        completedRadarProfileLookups = []
        pendingRadarProfileQueue = []
        pendingRadarProfileQueuedSet = []
        nearbyAvatarNames = []
        friendNames = []
        typingPeers = []
        clearTypingPeerExpiry()
        activeOutgoingTypingPartners.removeAll()
        localTypingProducer.disconnect()
        visibleImPartnerIds.removeAll()
        visibleGroupIds.removeAll()
        imTargetPartner = nil
        groupUnreadCounts = [:]
        lastAutoReplyChatId = Int64.min
        lastGroupUnreadChatId = Int64.min
        recordedOfferNotificationIds = []
        recordedDialogNotificationIds = []
        pendingScriptPermissions = []
        seenScriptPermissionOfferIds.removeAll()
        seenLoadUrlOfferIds.removeAll()
        scriptPermissionErrorMessage = nil
        scriptPermissionAuditLog = []
        presenceAutoReplyPolicy.clearHistory()
        mentionCandidateNames = []
        gestureTriggers = []
        conferenceTarget = nil
        #if canImport(UIKit)
            imChatEntries = []
        #endif
    }

    @ObservationIgnored private let chatLogStore: ChatLogStore?
    @ObservationIgnored private let offlineOutboxStore: OfflineOutboxStore

    func openGroupChat(groupId: UUID) {
        let groupName = resolveViewerUriGroupName(for: groupId) ?? "Group"
        groupTarget = GroupTarget(id: groupId, name: groupName)
        onOpenGroupChat?(groupId)
    }

    /// Active ad-hoc conference sessions (ChatterBox sessions whose ID is not one of the resident's groups).
    var conferenceSessions: [GroupChatSessionRow] {
        let memberIds = Set(groupMemberships.map(\.id))
        return groupChatSessions
            .filter { !memberIds.contains($0.id) }
            .sorted { ($0.name ?? "").localizedCaseInsensitiveCompare($1.name ?? "") == .orderedAscending }
    }

    /// Pending ad-hoc conference invitations (non-member ChatterBox invitations).
    var conferenceInvites: [GroupChatInviteRow] {
        let memberIds = Set(groupMemberships.map(\.id))
        return groupChatInvites.filter { !memberIds.contains($0.sessionId) }
    }

    /// Starts an ad-hoc ChatterBox conference IM with 2 to 20 selected friends.
    @discardableResult
    func startConferenceIm(participantIds: [UUID], title: String? = nil) -> UUID? {
        let normalized = ConferenceImSelectionPolicy.normalizedParticipants(
            participantIds,
            excluding: signedInAgentId
        )
        guard normalized.count >= ConferenceImBounds.minParticipants else { return nil }
        let resolvedTitle: String
        if let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            resolvedTitle = trimmed
        } else {
            let namesById = Dictionary(uniqueKeysWithValues: friendsList.map { ($0.id, $0.name) })
            let names = normalized.compactMap { namesById[$0] }
            resolvedTitle = ConferenceImSelectionPolicy.defaultTitle(forNames: names)
        }
        guard let sessionId = onStartConferenceIm?(normalized, resolvedTitle) else { return nil }
        if !groupChatSessions.contains(where: { $0.id == sessionId }) {
            groupChatSessions.append(GroupChatSessionRow(id: sessionId, name: resolvedTitle, joined: true))
            rebuildActiveGroupSessionIds()
            rebuildGroupConversations()
        }
        conferenceTarget = GroupTarget(id: sessionId, name: resolvedTitle)
        return sessionId
    }

    func openConferenceSession(id: UUID, name: String) {
        conferenceTarget = GroupTarget(id: id, name: name.isEmpty ? "Conference" : name)
    }

    func consumeConferenceTarget() {
        conferenceTarget = nil
    }

    func setTranslateIncomingChat(_ enabled: Bool) {
        translateIncomingChat = enabled
        preferencesDefaults.set(enabled, forKey: Self.translateIncomingChatDefaultsKey)
    }

    func toggleTranslateIncomingChat() {
        setTranslateIncomingChat(!translateIncomingChat)
    }

    func applyGestureTriggers(_ triggers: [LocalChatGestureTrigger]) {
        gestureTriggers = triggers
    }

    func upsertGestureTrigger(_ trigger: LocalChatGestureTrigger) {
        let trimmedTrigger = trigger.trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = gestureTriggers.filter { $0.itemId != trigger.itemId }
        if !trimmedTrigger.isEmpty {
            updated.append(
                LocalChatGestureTrigger(
                    itemId: trigger.itemId,
                    trigger: trimmedTrigger,
                    replaceWith: trigger.replaceWith.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            )
        }
        gestureTriggers = updated
    }

    func removeGestureTrigger(itemId: UUID) {
        gestureTriggers = gestureTriggers.filter { $0.itemId != itemId }
    }

    @discardableResult
    func sendGroupChat(groupId: UUID, text: String) -> Bool {
        onSendGroupChat?(groupId, text) ?? false
    }

    func leaveGroupChat(groupId: UUID) {
        onLeaveGroupChat?(groupId)
    }

    /// Synchronizes `activeGroupId` when a group tag is activated outside the Groups sheet
    /// (for example from Directory Search).
    func noteActiveGroupTag(_ groupId: UUID?) {
        activeGroupId = groupId
    }

    /// Activates the resident's group title/tag for `groupId` without opening or joining group chat.
    func activateGroupTag(
        groupId: UUID,
        name: String,
        completion: ((Bool, String) -> Void)? = nil
    ) {
        let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? resolveGroupName(for: groupId)
            : name
        guard hasActiveSession else {
            let message = "Not connected to Second Life."
            lastSocialActionMessage = message
            completion?(false, message)
            return
        }
        guard let handler = onActivateGroupTag else {
            let message = "Group tag activation is not available on this grid yet."
            lastSocialActionMessage = message
            completion?(false, message)
            return
        }
        handler(groupId) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let activated):
                if activated {
                    self.activeGroupId = groupId
                    let message = "Activated tag for \(displayName)."
                    self.lastSocialActionMessage = message
                    completion?(true, message)
                } else {
                    let message = "Could not activate tag for \(displayName)."
                    self.lastSocialActionMessage = message
                    completion?(false, message)
                }
            case .failure(let error):
                let message = error.localizedDescription
                self.lastSocialActionMessage = message
                completion?(false, message)
            }
        }
    }

    /// Permanently leaves group membership for `groupId`, closing any active group chat
    /// session and clearing `activeGroupId` if it matches the departed group.
    func leaveGroup(
        groupId: UUID,
        completion: ((Bool, String) -> Void)? = nil
    ) {
        let displayName = resolveGroupName(for: groupId)
        guard hasActiveSession else {
            let message = "Not connected to Second Life."
            lastSocialActionMessage = message
            completion?(false, message)
            return
        }
        guard let handler = onLeaveGroup else {
            let message = "Leaving groups is not available on this grid yet."
            lastSocialActionMessage = message
            completion?(false, message)
            return
        }
        handler(groupId) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                if self.activeGroupId == groupId {
                    self.activeGroupId = nil
                }
                if self.groupChatSessions.contains(where: { $0.id == groupId }) {
                    self.leaveGroupChat(groupId: groupId)
                }
                self.groupMemberships.removeAll { $0.id == groupId }
                self.groupChatSessions.removeAll { $0.id == groupId }
                self.groupNoticeSummariesByGroup.removeValue(forKey: groupId)
                self.rebuildActiveGroupSessionIds()
                self.rebuildGroupNoticeCountsByGroupId()
                self.rebuildGroupConversations()
                self.loadingNoticeListGroupIds.remove(groupId)
                self.sendingNoticeGroupIds.remove(groupId)
                self.noticeStatusByGroup.removeValue(forKey: groupId)
                self.groupProfilesByGroup.removeValue(forKey: groupId)
                self.groupMembersByGroup.removeValue(forKey: groupId)
                self.groupRolesByGroup.removeValue(forKey: groupId)
                self.groupTitlesByGroup.removeValue(forKey: groupId)
                self.groupOwnTitlesByGroup.removeValue(forKey: groupId)
                self.groupBansByGroup.removeValue(forKey: groupId)
                self.groupOwnedParcelsByGroup.removeValue(forKey: groupId)
                self.groupAccountSummaryByGroup.removeValue(forKey: groupId)
                self.groupAccountDetailsByGroup.removeValue(forKey: groupId)
                self.groupAccountTransactionsByGroup.removeValue(forKey: groupId)
                self.groupMaxLandContributionByGroup.removeValue(forKey: groupId)
                self.loadingGroupProfileIds.remove(groupId)
                self.loadingGroupMembersIds.remove(groupId)
                self.loadingGroupRolesIds.remove(groupId)
                self.loadingGroupTitlesIds.remove(groupId)
                self.loadingGroupBansIds.remove(groupId)
                self.loadingGroupLandIds.remove(groupId)
                self.updatingGroupContributionIds.remove(groupId)
                self.loadingGroupAccountSummaryIds.remove(groupId)
                self.loadingGroupAccountDetailsIds.remove(groupId)
                self.loadingGroupAccountTransactionsIds.remove(groupId)
                self.groupProfileErrorByGroup.removeValue(forKey: groupId)
                self.groupMembersErrorByGroup.removeValue(forKey: groupId)
                self.groupRolesErrorByGroup.removeValue(forKey: groupId)
                self.groupTitlesErrorByGroup.removeValue(forKey: groupId)
                self.groupBansErrorByGroup.removeValue(forKey: groupId)
                self.groupLandErrorByGroup.removeValue(forKey: groupId)
                self.groupAccountSummaryErrorByGroup.removeValue(forKey: groupId)
                self.groupAccountDetailsErrorByGroup.removeValue(forKey: groupId)
                self.groupAccountTransactionsErrorByGroup.removeValue(forKey: groupId)
                self.groupAdminStatusByGroup.removeValue(forKey: groupId)
                self.groupUnreadCounts.removeValue(forKey: groupId)
                if self.groupTarget?.id == groupId {
                    self.groupTarget = nil
                }
                let message = "Left \(displayName)."
                self.lastSocialActionMessage = message
                completion?(true, message)
            case .failure(let error):
                let message = error.localizedDescription
                self.lastSocialActionMessage = message
                completion?(false, message)
            }
        }
    }

    // MARK: - Group Info Hub (Profile, Members, Roles, Titles, Invites, Ban List)

    /// Applies a hydrated `GridSearchGroupResult` profile snapshot for `groupId`.
    func applyGroupProfile(_ profile: GridSearchGroupResult) {
        groupProfilesByGroup[profile.id] = profile
        loadingGroupProfileIds.remove(profile.id)
        groupProfileErrorByGroup.removeValue(forKey: profile.id)
        if let clean = GroupInviteNameResolver.sanitizedGroupName(profile.name) {
            resolvedGroupNames[profile.id] = clean
        }
        let trimmedTitle = profile.memberTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty {
            groupOwnTitlesByGroup[profile.id] = trimmedTitle
        }
    }

    /// Applies member roster rows for `groupId`. When `append` is true (streaming
    /// multi-packet UDP replies), merges new/updated rows by member UUID.
    func applyGroupMembers(
        _ rows: [GroupMemberRow],
        for groupId: UUID,
        append: Bool = false
    ) {
        if append {
            var byId = Dictionary(
                uniqueKeysWithValues: (groupMembersByGroup[groupId] ?? []).map { ($0.id, $0) }
            )
            for row in rows {
                byId[row.id] = row
                noteResolvedAgentName(id: row.id, name: row.name)
            }
            groupMembersByGroup[groupId] = Array(byId.values)
        } else {
            for row in rows {
                noteResolvedAgentName(id: row.id, name: row.name)
            }
            groupMembersByGroup[groupId] = rows
        }
        loadingGroupMembersIds.remove(groupId)
        groupMembersErrorByGroup.removeValue(forKey: groupId)
    }

    /// Applies group roles for `groupId`.
    func applyGroupRoles(_ roles: [GroupRoleRow], for groupId: UUID) {
        groupRolesByGroup[groupId] = roles.sorted { lhs, rhs in
            if lhs.isOwnerRole != rhs.isOwnerRole {
                return lhs.isOwnerRole && !rhs.isOwnerRole
            }
            if lhs.isEveryoneRole != rhs.isEveryoneRole {
                return !lhs.isEveryoneRole && rhs.isEveryoneRole
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        loadingGroupRolesIds.remove(groupId)
        groupRolesErrorByGroup.removeValue(forKey: groupId)
    }

    /// Applies selectable role titles for `groupId`.
    func applyGroupTitles(_ titles: [GroupTitleChoiceRow], for groupId: UUID) {
        groupTitlesByGroup[groupId] = titles
        loadingGroupTitlesIds.remove(groupId)
        groupTitlesErrorByGroup.removeValue(forKey: groupId)
        if let selected = titles.first(where: \.isSelected) {
            let trimmed = selected.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                groupOwnTitlesByGroup[groupId] = trimmed
            }
        }
    }

    /// Applies the resident's active group titles map from `groupStore.ownTitles`.
    func applyGroupOwnTitles(_ titlesByGroup: [UUID: String]) {
        for (groupId, title) in titlesByGroup {
            applyGroupOwnTitle(title, for: groupId)
        }
    }

    /// Records the resident's active title for `groupId`.
    func applyGroupOwnTitle(_ title: String, for groupId: UUID) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        groupOwnTitlesByGroup[groupId] = trimmed
        if var profile = groupProfilesByGroup[groupId] {
            profile.memberTitle = trimmed
            groupProfilesByGroup[groupId] = profile
        }
    }

    /// Applies banned residents for `groupId`, sorted most-recent first.
    func applyGroupBans(_ bans: [GroupBanRow], for groupId: UUID) {
        groupBansByGroup[groupId] = bans.sorted { lhs, rhs in
            if lhs.bannedAtMs != rhs.bannedAtMs {
                return lhs.bannedAtMs > rhs.bannedAtMs
            }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
        loadingGroupBansIds.remove(groupId)
        groupBansErrorByGroup.removeValue(forKey: groupId)
    }

    func clearGroupAdminStatus(for groupId: UUID) {
        groupAdminStatusByGroup.removeValue(forKey: groupId)
    }

    // MARK: - Group & Conference Session Participants + ChatSessionRequest Moderation

    /// Publishes live participant roster rows (e.g. from `ChatterBoxSessionAgentListUpdates`)
    /// for a group chat or conference IM session.
    func applySessionParticipants(
        _ rows: [GroupSessionParticipantRow],
        for sessionId: UUID,
        isLive: Bool = true
    ) {
        sessionParticipantsBySession[sessionId] = rows
        sessionRosterSourceBySession[sessionId] = isLive ? .live : .derivedFallback
    }

    /// Returns the resolved participant roster for `sessionId` together with
    /// whether it came from live `ChatterBoxSessionAgentListUpdates` or a local
    /// fallback merge of active chat speakers, online group members, and active
    /// voice speakers.
    func resolvedSessionParticipants(
        for sessionId: UUID,
        isConference: Bool,
        voiceParticipants: [VoiceParticipantRow] = [],
        selfDisplayName: String? = nil
    ) -> (rows: [GroupSessionParticipantRow], source: GroupSessionRosterSource) {
        let liveRows = sessionRosterSourceBySession[sessionId] == .live
            ? sessionParticipantsBySession[sessionId]
            : nil
        let onlineMembers = isConference ? [] : (groupMembersByGroup[sessionId] ?? [])
        let selfIsModerator = !isConference && (membership(for: sessionId)?.canModerateChat == true)
        return GroupSessionParticipantRoster.merge(
            sessionId: sessionId,
            liveParticipants: liveRows,
            chatEntries: groupChatEntries,
            onlineGroupMembers: onlineMembers,
            voiceParticipants: voiceParticipants,
            selfAgentId: signedInAgentId,
            selfDisplayName: selfDisplayName,
            selfIsModerator: selfIsModerator
        )
    }

    /// True when the signed-in resident holds moderator authority in `sessionId`
    /// (`GP_SESSION_MODERATOR` for a group chat, or moderator flag in the live
    /// roster for a group chat or ad-hoc conference IM).
    func canModerateSession(sessionId: UUID, isConference: Bool) -> Bool {
        GroupChatModerationRules.canModerateSession(
            hasActiveSession: hasActiveSession,
            isConference: isConference,
            membership: membership(for: sessionId),
            participants: sessionParticipantsBySession[sessionId] ?? [],
            selfAgentId: signedInAgentId
        )
    }

    /// Honest capability availability reported by `groupChatModerationGateway`.
    var groupChatModerationCapabilityStatus: CapabilityAvailability {
        groupChatModerationGateway.capabilityStatus
    }

    func clearModerationStatus(for sessionId: UUID) {
        moderationStatusBySession.removeValue(forKey: sessionId)
    }

    /// Executes a `ChatSessionRequest` text/voice moderation action for one
    /// participant or the whole session and records an inline status banner
    /// result in `moderationStatusBySession[sessionId]`.
    @discardableResult
    func moderateSession(
        sessionId: UUID,
        isConference: Bool,
        action: GroupChatModerationAction,
        targetAgentId: UUID? = nil,
        targetDisplayName: String? = nil
    ) async -> GroupChatModerationOutcome {
        guard canModerateSession(sessionId: sessionId, isConference: isConference) else {
            let outcome = GroupChatModerationOutcome.failed(
                "You do not have permission to moderate this session."
            )
            moderationStatusBySession[sessionId] = GroupNoticeStatusFeedback(
                message: outcome.message,
                isError: true
            )
            return outcome
        }

        pendingModerationSessions.insert(sessionId)
        defer { pendingModerationSessions.remove(sessionId) }

        let outcome = await groupChatModerationGateway.moderate(
            sessionId: sessionId,
            action: action,
            targetAgentId: targetAgentId,
            targetDisplayName: targetDisplayName,
            hasSession: hasActiveSession
        )

        moderationStatusBySession[sessionId] = GroupNoticeStatusFeedback(
            message: outcome.message,
            isError: outcome.isError
        )

        if !outcome.isError, var rows = sessionParticipantsBySession[sessionId] {
            rows = rows.map { row in
                if action.isSessionWide {
                    if row.isModerator { return row }
                    switch action {
                    case .muteAllText:
                        return GroupSessionParticipantRow(
                            id: row.id,
                            displayName: row.displayName,
                            isModerator: row.isModerator,
                            isTextMuted: true,
                            isVoiceMuted: row.isVoiceMuted,
                            isSpeaking: row.isSpeaking
                        )
                    case .allowAllText:
                        return GroupSessionParticipantRow(
                            id: row.id,
                            displayName: row.displayName,
                            isModerator: row.isModerator,
                            isTextMuted: false,
                            isVoiceMuted: row.isVoiceMuted,
                            isSpeaking: row.isSpeaking
                        )
                    case .muteAllVoice:
                        return GroupSessionParticipantRow(
                            id: row.id,
                            displayName: row.displayName,
                            isModerator: row.isModerator,
                            isTextMuted: row.isTextMuted,
                            isVoiceMuted: true,
                            isSpeaking: row.isSpeaking
                        )
                    case .allowAllVoice:
                        return GroupSessionParticipantRow(
                            id: row.id,
                            displayName: row.displayName,
                            isModerator: row.isModerator,
                            isTextMuted: row.isTextMuted,
                            isVoiceMuted: false,
                            isSpeaking: row.isSpeaking
                        )
                    case .muteText, .allowText, .muteVoice, .allowVoice:
                        return row
                    }
                } else if row.id == targetAgentId {
                    switch action {
                    case .muteText:
                        return GroupSessionParticipantRow(
                            id: row.id,
                            displayName: row.displayName,
                            isModerator: row.isModerator,
                            isTextMuted: true,
                            isVoiceMuted: row.isVoiceMuted,
                            isSpeaking: row.isSpeaking
                        )
                    case .allowText:
                        return GroupSessionParticipantRow(
                            id: row.id,
                            displayName: row.displayName,
                            isModerator: row.isModerator,
                            isTextMuted: false,
                            isVoiceMuted: row.isVoiceMuted,
                            isSpeaking: row.isSpeaking
                        )
                    case .muteVoice:
                        return GroupSessionParticipantRow(
                            id: row.id,
                            displayName: row.displayName,
                            isModerator: row.isModerator,
                            isTextMuted: row.isTextMuted,
                            isVoiceMuted: true,
                            isSpeaking: row.isSpeaking
                        )
                    case .allowVoice:
                        return GroupSessionParticipantRow(
                            id: row.id,
                            displayName: row.displayName,
                            isModerator: row.isModerator,
                            isTextMuted: row.isTextMuted,
                            isVoiceMuted: false,
                            isSpeaking: row.isSpeaking
                        )
                    case .muteAllText, .allowAllText, .muteAllVoice, .allowAllVoice:
                        return row
                    }
                }
                return row
            }
            sessionParticipantsBySession[sessionId] = rows
        }

        return outcome
    }

    private func recordGroupAdminOutcome(
        _ outcome: GroupAdminActionOutcome,
        for groupId: UUID,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        groupAdminStatusByGroup[groupId] = GroupNoticeStatusFeedback(
            message: outcome.message,
            isError: !outcome.isSuccess
        )
        lastSocialActionMessage = outcome.message
        completion?(outcome)
    }

    /// Requests hydrated `GroupProfile` metadata for `groupId`.
    func refreshGroupProfile(
        groupId: UUID,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard let handler = onRequestGroupProfile else {
            let message = "Group profile details are unavailable on this grid or base build."
            groupProfileErrorByGroup[groupId] = message
            recordGroupAdminOutcome(
                .unsupported(message),
                for: groupId,
                completion: completion
            )
            return
        }
        groupProfileErrorByGroup.removeValue(forKey: groupId)
        loadingGroupProfileIds.insert(groupId)
        handler(groupId) { [weak self] result in
            guard let self else { return }
            self.loadingGroupProfileIds.remove(groupId)
            switch result {
            case .success(let profile):
                self.applyGroupProfile(profile)
                completion?(.succeeded("Loaded group profile."))
            case .failure(let error):
                self.groupProfileErrorByGroup[groupId] = error.localizedDescription
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Requests the member roster for `groupId`.
    func refreshGroupMembers(
        groupId: UUID,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard let handler = onRequestGroupMembers else {
            let message = "Member roster loading is not supported on this grid or base build."
            groupMembersErrorByGroup[groupId] = message
            recordGroupAdminOutcome(
                .unsupported(message),
                for: groupId,
                completion: completion
            )
            return
        }
        groupMembersErrorByGroup.removeValue(forKey: groupId)
        loadingGroupMembersIds.insert(groupId)
        handler(groupId) { [weak self] result in
            guard let self else { return }
            self.loadingGroupMembersIds.remove(groupId)
            switch result {
            case .success(let rows):
                self.groupMembersErrorByGroup.removeValue(forKey: groupId)
                if !rows.isEmpty || self.groupMembersByGroup[groupId] == nil {
                    self.applyGroupMembers(rows, for: groupId, append: false)
                }
                completion?(.succeeded("Loaded member roster."))
            case .failure(let error):
                self.groupMembersErrorByGroup[groupId] = error.localizedDescription
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Requests the role list for `groupId`.
    func refreshGroupRoles(
        groupId: UUID,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard let handler = onRequestGroupRoles else {
            let message = "Group roles are not supported on this grid or base build."
            groupRolesErrorByGroup[groupId] = message
            recordGroupAdminOutcome(
                .unsupported(message),
                for: groupId,
                completion: completion
            )
            return
        }
        groupRolesErrorByGroup.removeValue(forKey: groupId)
        loadingGroupRolesIds.insert(groupId)
        handler(groupId) { [weak self] result in
            guard let self else { return }
            self.loadingGroupRolesIds.remove(groupId)
            switch result {
            case .success(let roles):
                self.groupRolesErrorByGroup.removeValue(forKey: groupId)
                if !roles.isEmpty || self.groupRolesByGroup[groupId] == nil {
                    self.applyGroupRoles(roles, for: groupId)
                }
                completion?(.succeeded("Loaded group roles."))
            case .failure(let error):
                self.groupRolesErrorByGroup[groupId] = error.localizedDescription
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Requests selectable active role titles for `groupId`.
    func refreshGroupTitles(
        groupId: UUID,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard let handler = onRequestGroupTitles else {
            let message = "Group role titles are not supported on this grid or base build."
            groupTitlesErrorByGroup[groupId] = message
            recordGroupAdminOutcome(
                .unsupported(message),
                for: groupId,
                completion: completion
            )
            return
        }
        groupTitlesErrorByGroup.removeValue(forKey: groupId)
        loadingGroupTitlesIds.insert(groupId)
        handler(groupId) { [weak self] result in
            guard let self else { return }
            self.loadingGroupTitlesIds.remove(groupId)
            switch result {
            case .success(let titles):
                self.groupTitlesErrorByGroup.removeValue(forKey: groupId)
                if !titles.isEmpty || self.groupTitlesByGroup[groupId] == nil {
                    self.applyGroupTitles(titles, for: groupId)
                }
                completion?(.succeeded("Loaded group titles."))
            case .failure(let error):
                self.groupTitlesErrorByGroup[groupId] = error.localizedDescription
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Requests the group ban list for `groupId`.
    func refreshGroupBans(
        groupId: UUID,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard let handler = onRequestGroupBans else {
            let message = "Group ban lists are not supported on this grid or base build."
            groupBansErrorByGroup[groupId] = message
            recordGroupAdminOutcome(
                .unsupported(message),
                for: groupId,
                completion: completion
            )
            return
        }
        groupBansErrorByGroup.removeValue(forKey: groupId)
        loadingGroupBansIds.insert(groupId)
        handler(groupId) { [weak self] result in
            guard let self else { return }
            self.loadingGroupBansIds.remove(groupId)
            switch result {
            case .success(let bans):
                self.groupBansErrorByGroup.removeValue(forKey: groupId)
                if !bans.isEmpty || self.groupBansByGroup[groupId] == nil {
                    self.applyGroupBans(bans, for: groupId)
                }
                completion?(.succeeded("Loaded group ban list."))
            case .failure(let error):
                self.groupBansErrorByGroup[groupId] = error.localizedDescription
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Updates a group's charter, open enrollment, and membership fee (`UpdateGroupInfo`).
    /// Requires `GP_GROUP_CHANGE_IDENTITY` (`1 << 11`) and bridge support.
    func updateGroupInfo(
        groupId: UUID,
        draft: GroupInfoEditDraft,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard membership(for: groupId)?.canEditGroupIdentity == true else {
            recordGroupAdminOutcome(
                .unauthorized("Your role does not include permission to edit group settings."),
                for: groupId,
                completion: completion
            )
            return
        }
        let validated: GroupInfoEditDraft
        switch GroupInfoEditValidation.validate(draft) {
        case .valid(let normalized):
            validated = normalized
        case .invalid(let reason):
            recordGroupAdminOutcome(.invalidInput(reason), for: groupId, completion: completion)
            return
        }
        guard let handler = onUpdateGroupInfo else {
            recordGroupAdminOutcome(
                .unsupported("Updating group settings is not supported on this grid or base build."),
                for: groupId,
                completion: completion
            )
            return
        }
        handler(groupId, validated) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                if var existing = self.groupProfilesByGroup[groupId] {
                    existing.charter = validated.charter
                    existing.openEnrollment = validated.openEnrollment
                    existing.membershipFee = validated.membershipFee
                    existing.showInList = validated.showInList
                    existing.allowPublish = validated.allowPublish
                    existing.maturePublish = validated.maturePublish
                    self.groupProfilesByGroup[groupId] = existing
                }
                self.recordGroupAdminOutcome(
                    .succeeded("Updated group settings."),
                    for: groupId,
                    completion: completion
                )
                if self.onRequestGroupProfile != nil {
                    self.refreshGroupProfile(groupId: groupId)
                }
            case .failure(let error):
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Switches the resident's active role title for `groupId`.
    func setActiveGroupTitle(
        groupId: UUID,
        roleId: UUID,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard membership(for: groupId) != nil else {
            recordGroupAdminOutcome(
                .unauthorized("Join this group before switching role titles."),
                for: groupId,
                completion: completion
            )
            return
        }
        guard let handler = onSetActiveGroupTitle else {
            recordGroupAdminOutcome(
                .unsupported("Switching role titles is not supported on this grid or base build."),
                for: groupId,
                completion: completion
            )
            return
        }
        handler(groupId, roleId) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                if let existing = self.groupTitlesByGroup[groupId] {
                    let updated = existing.map { choice in
                        GroupTitleChoiceRow(
                            groupId: choice.groupId,
                            roleId: choice.roleId,
                            title: choice.title,
                            isSelected: choice.roleId == roleId
                        )
                    }
                    self.groupTitlesByGroup[groupId] = updated
                    if let chosen = updated.first(where: { $0.roleId == roleId }) {
                        self.applyGroupOwnTitle(chosen.title, for: groupId)
                    }
                }
                self.activeGroupId = groupId
                self.recordGroupAdminOutcome(
                    .succeeded("Updated active group role title."),
                    for: groupId,
                    completion: completion
                )
            case .failure(let error):
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Invites one or more residents (up to 100 per batch) into `groupId` with `roleId`.
    func inviteGroupMembers(
        groupId: UUID,
        roleId: UUID,
        residentIds: [UUID],
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard membership(for: groupId)?.canInviteMembers == true else {
            recordGroupAdminOutcome(
                .unauthorized("Your role does not include permission to invite members."),
                for: groupId,
                completion: completion
            )
            return
        }
        let validatedIds: [UUID]
        switch GroupInviteBatchValidation.validate(residentIds: residentIds) {
        case .valid(let ids):
            validatedIds = ids
        case .invalid(let reason):
            recordGroupAdminOutcome(.invalidInput(reason), for: groupId, completion: completion)
            return
        }
        guard let handler = onInviteGroupMembers else {
            recordGroupAdminOutcome(
                .unsupported("Sending group invitations is not supported on this grid or base build."),
                for: groupId,
                completion: completion
            )
            return
        }
        handler(groupId, roleId, validatedIds) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                let count = validatedIds.count
                let msg = count == 1
                    ? "Sent group invitation."
                    : "Sent \(count) group invitations."
                self.recordGroupAdminOutcome(.succeeded(msg), for: groupId, completion: completion)
            case .failure(let error):
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Ejects one or more non-owner members from `groupId`.
    func ejectGroupMembers(
        groupId: UUID,
        memberIds: [UUID],
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard membership(for: groupId)?.canEjectMembers == true else {
            recordGroupAdminOutcome(
                .unauthorized("Your role does not include permission to eject members."),
                for: groupId,
                completion: completion
            )
            return
        }
        let uniqueIds = Array(Set(memberIds))
        guard !uniqueIds.isEmpty else {
            recordGroupAdminOutcome(.invalidInput("Select at least one member to eject."), for: groupId, completion: completion)
            return
        }
        if let roster = groupMembersByGroup[groupId],
           uniqueIds.contains(where: { id in roster.first(where: { $0.id == id })?.isOwner == true }) {
            recordGroupAdminOutcome(
                .unauthorized("Group owners cannot be ejected."),
                for: groupId,
                completion: completion
            )
            return
        }
        guard let handler = onEjectGroupMembers else {
            recordGroupAdminOutcome(
                .unsupported("Ejecting group members is not supported on this grid or base build."),
                for: groupId,
                completion: completion
            )
            return
        }
        handler(groupId, uniqueIds) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                let idSet = Set(uniqueIds)
                if var roster = self.groupMembersByGroup[groupId] {
                    roster.removeAll { idSet.contains($0.id) }
                    self.groupMembersByGroup[groupId] = roster
                }
                let msg = uniqueIds.count == 1
                    ? "Ejected member from group."
                    : "Ejected \(uniqueIds.count) members from group."
                self.recordGroupAdminOutcome(.succeeded(msg), for: groupId, completion: completion)
            case .failure(let error):
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Assigns and/or removes roles for a single member in `groupId`.
    func updateGroupMemberRoles(
        groupId: UUID,
        memberId: UUID,
        addRoleIds: [UUID],
        removeRoleIds: [UUID],
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard let member = membership(for: groupId) else {
            recordGroupAdminOutcome(
                .unauthorized("You are not a member of this group."),
                for: groupId,
                completion: completion
            )
            return
        }
        if !addRoleIds.isEmpty && !member.canAssignRoles {
            recordGroupAdminOutcome(
                .unauthorized("Your role does not include permission to assign roles."),
                for: groupId,
                completion: completion
            )
            return
        }
        if !removeRoleIds.isEmpty && !member.canRemoveFromRoles {
            recordGroupAdminOutcome(
                .unauthorized("Your role does not include permission to remove roles."),
                for: groupId,
                completion: completion
            )
            return
        }
        guard !addRoleIds.isEmpty || !removeRoleIds.isEmpty else {
            recordGroupAdminOutcome(.invalidInput("No role changes selected."), for: groupId, completion: completion)
            return
        }
        guard let handler = onUpdateGroupMemberRoles else {
            recordGroupAdminOutcome(
                .unsupported("Updating member roles is not supported on this grid or base build."),
                for: groupId,
                completion: completion
            )
            return
        }
        handler(groupId, memberId, addRoleIds, removeRoleIds) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                if var roster = self.groupMembersByGroup[groupId],
                   let index = roster.firstIndex(where: { $0.id == memberId }) {
                    let current = roster[index]
                    var nextRoles = current.roleIds
                    for id in addRoleIds { nextRoles.insert(id) }
                    for id in removeRoleIds { nextRoles.remove(id) }
                    roster[index] = GroupMemberRow(
                        id: current.id,
                        groupId: current.groupId,
                        name: current.name,
                        title: current.title,
                        onlineStatus: current.onlineStatus,
                        isOnline: current.isOnline,
                        agentPowers: current.agentPowers,
                        isOwner: current.isOwner,
                        roleIds: nextRoles
                    )
                    self.groupMembersByGroup[groupId] = roster
                }
                self.recordGroupAdminOutcome(.succeeded("Updated member roles."), for: groupId, completion: completion)
            case .failure(let error):
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Creates or updates a group role in `groupId`.
    func saveGroupRole(
        groupId: UUID,
        draft: GroupRoleDraft,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard let member = membership(for: groupId) else {
            recordGroupAdminOutcome(.unauthorized("You are not a member of this group."), for: groupId, completion: completion)
            return
        }
        if draft.isCreate {
            guard member.canCreateRoles else {
                recordGroupAdminOutcome(
                    .unauthorized("Your role does not include permission to create roles."),
                    for: groupId,
                    completion: completion
                )
                return
            }
        } else {
            guard member.canChangeRoleProperties || member.canChangeRoleAbilities else {
                recordGroupAdminOutcome(
                    .unauthorized("Your role does not include permission to edit roles."),
                    for: groupId,
                    completion: completion
                )
                return
            }
        }
        let validatedDraft: GroupRoleDraft
        switch GroupRoleValidation.validate(draft) {
        case .valid(let normalized):
            validatedDraft = normalized
        case .invalid(let reason):
            recordGroupAdminOutcome(.invalidInput(reason), for: groupId, completion: completion)
            return
        }
        guard let handler = onSaveGroupRole else {
            recordGroupAdminOutcome(
                .unsupported("Role editing is not supported on this grid or base build."),
                for: groupId,
                completion: completion
            )
            return
        }
        handler(groupId, validatedDraft) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let savedRole):
                if let savedRole {
                    var roles = self.groupRolesByGroup[groupId] ?? []
                    if let idx = roles.firstIndex(where: { $0.id == savedRole.id }) {
                        roles[idx] = savedRole
                    } else {
                        roles.append(savedRole)
                    }
                    self.applyGroupRoles(roles, for: groupId)
                }
                let msg = validatedDraft.isCreate
                    ? "Created role \(validatedDraft.name)."
                    : "Updated role \(validatedDraft.name)."
                self.recordGroupAdminOutcome(.succeeded(msg), for: groupId, completion: completion)
            case .failure(let error):
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Deletes a custom role from `groupId` (Everyone and Owners are protected).
    func deleteGroupRole(
        groupId: UUID,
        roleId: UUID,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard membership(for: groupId)?.canDeleteRoles == true else {
            recordGroupAdminOutcome(
                .unauthorized("Your role does not include permission to delete roles."),
                for: groupId,
                completion: completion
            )
            return
        }
        if roleId == GroupAdminPowers.everyoneRoleId {
            recordGroupAdminOutcome(
                .invalidInput("The built-in Everyone role cannot be deleted."),
                for: groupId,
                completion: completion
            )
            return
        }
        if let role = groupRolesByGroup[groupId]?.first(where: { $0.id == roleId }), !role.isDeletable {
            recordGroupAdminOutcome(
                .invalidInput("Built-in roles cannot be deleted."),
                for: groupId,
                completion: completion
            )
            return
        }
        guard let handler = onDeleteGroupRole else {
            recordGroupAdminOutcome(
                .unsupported("Deleting roles is not supported on this grid or base build."),
                for: groupId,
                completion: completion
            )
            return
        }
        handler(groupId, roleId) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                if var roles = self.groupRolesByGroup[groupId] {
                    roles.removeAll { $0.id == roleId }
                    self.groupRolesByGroup[groupId] = roles
                }
                self.recordGroupAdminOutcome(.succeeded("Deleted group role."), for: groupId, completion: completion)
            case .failure(let error):
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Adds one or more residents to the group ban list for `groupId`.
    func addGroupBans(
        groupId: UUID,
        residentIds: [UUID],
        residentNames: [UUID: String] = [:],
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard membership(for: groupId)?.canBanMembers == true else {
            recordGroupAdminOutcome(
                .unauthorized("Your role does not include permission to manage group bans."),
                for: groupId,
                completion: completion
            )
            return
        }
        let uniqueIds = Array(Set(residentIds))
        guard !uniqueIds.isEmpty else {
            recordGroupAdminOutcome(.invalidInput("Select at least one resident to ban."), for: groupId, completion: completion)
            return
        }
        if let roster = groupMembersByGroup[groupId],
           uniqueIds.contains(where: { id in roster.first(where: { $0.id == id })?.isOwner == true }) {
            recordGroupAdminOutcome(
                .unauthorized("Group owners cannot be banned."),
                for: groupId,
                completion: completion
            )
            return
        }
        guard let handler = onAddGroupBans else {
            recordGroupAdminOutcome(
                .unsupported("Managing group bans is not supported on this grid or base build."),
                for: groupId,
                completion: completion
            )
            return
        }
        handler(groupId, uniqueIds) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                var bans = self.groupBansByGroup[groupId] ?? []
                let existingIds = Set(bans.map(\.residentId))
                for id in uniqueIds where !existingIds.contains(id) {
                    let resolved = residentNames[id]
                        ?? self.cachedViewerUriAgentNames[id]
                        ?? id.uuidString
                    bans.append(GroupBanRow(
                        groupId: groupId,
                        residentId: id,
                        residentName: resolved,
                        bannedAtMs: nowMs
                    ))
                }
                self.applyGroupBans(bans, for: groupId)
                let idSet = Set(uniqueIds)
                if var roster = self.groupMembersByGroup[groupId] {
                    roster.removeAll { idSet.contains($0.id) }
                    self.groupMembersByGroup[groupId] = roster
                }
                let msg = uniqueIds.count == 1
                    ? "Added resident to group ban list."
                    : "Added \(uniqueIds.count) residents to group ban list."
                self.recordGroupAdminOutcome(.succeeded(msg), for: groupId, completion: completion)
            case .failure(let error):
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Removes one or more residents from the group ban list for `groupId`.
    func removeGroupBans(
        groupId: UUID,
        residentIds: [UUID],
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard membership(for: groupId)?.canBanMembers == true else {
            recordGroupAdminOutcome(
                .unauthorized("Your role does not include permission to manage group bans."),
                for: groupId,
                completion: completion
            )
            return
        }
        let uniqueIds = Array(Set(residentIds))
        guard !uniqueIds.isEmpty else {
            recordGroupAdminOutcome(.invalidInput("Select at least one banned resident to remove."), for: groupId, completion: completion)
            return
        }
        guard let handler = onRemoveGroupBans else {
            recordGroupAdminOutcome(
                .unsupported("Managing group bans is not supported on this grid or base build."),
                for: groupId,
                completion: completion
            )
            return
        }
        handler(groupId, uniqueIds) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                let idSet = Set(uniqueIds)
                if var bans = self.groupBansByGroup[groupId] {
                    bans.removeAll { idSet.contains($0.residentId) }
                    self.groupBansByGroup[groupId] = bans
                }
                let msg = uniqueIds.count == 1
                    ? "Removed resident from group ban list."
                    : "Removed \(uniqueIds.count) residents from group ban list."
                self.recordGroupAdminOutcome(.succeeded(msg), for: groupId, completion: completion)
            case .failure(let error):
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    // MARK: - Group Land & L$ State & Handlers

    func applyGroupOwnedParcels(_ parcels: [GroupOwnedParcelRow], for groupId: UUID) {
        groupOwnedParcelsByGroup[groupId] = parcels.sorted { lhs, rhs in
            let cmp = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return lhs.simName.localizedCaseInsensitiveCompare(rhs.simName) == .orderedAscending
        }
        groupLandErrorByGroup.removeValue(forKey: groupId)
    }

    func applyGroupMaxLandContribution(_ maxContribution: Int?, for groupId: UUID) {
        if let maxContribution {
            groupMaxLandContributionByGroup[groupId] = max(0, maxContribution)
        } else {
            groupMaxLandContributionByGroup.removeValue(forKey: groupId)
        }
    }

    func applyGroupAccountSummary(_ summary: GroupAccountSummarySnapshot) {
        groupAccountSummaryByGroup[summary.groupId] = summary
        groupAccountSummaryErrorByGroup.removeValue(forKey: summary.groupId)
    }

    func applyGroupAccountDetails(_ details: GroupAccountDetailsSnapshot) {
        groupAccountDetailsByGroup[details.groupId] = details
        groupAccountDetailsErrorByGroup.removeValue(forKey: details.groupId)
    }

    func applyGroupAccountTransactions(_ transactions: GroupAccountTransactionsSnapshot) {
        groupAccountTransactionsByGroup[transactions.groupId] = transactions
        groupAccountTransactionsErrorByGroup.removeValue(forKey: transactions.groupId)
    }

    /// Requests group-owned parcels via `PlacesQuery` (`DFQ_GROUP_OWNED`).
    /// Retains previously loaded parcel rows if a refresh fails or the session is offline.
    func refreshGroupOwnedParcels(
        groupId: UUID,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard let handler = onRequestGroupOwnedParcels else {
            let message = "Group land parcel queries are not supported on this grid or base build."
            groupLandErrorByGroup[groupId] = message
            recordGroupAdminOutcome(.unsupported(message), for: groupId, completion: completion)
            return
        }
        groupLandErrorByGroup.removeValue(forKey: groupId)
        loadingGroupLandIds.insert(groupId)
        handler(groupId) { [weak self] result in
            guard let self else { return }
            self.loadingGroupLandIds.remove(groupId)
            switch result {
            case .success(let parcels):
                self.applyGroupOwnedParcels(parcels, for: groupId)
                completion?(.succeeded("Loaded group-owned parcels."))
            case .failure(let error):
                self.groupLandErrorByGroup[groupId] = error.localizedDescription
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Validates and submits a personal land tier contribution update (`SetGroupContribution`).
    func setGroupContribution(
        groupId: UUID,
        rawContributionText: String,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        let maxQuota = groupMaxLandContributionByGroup[groupId]
        let contribution: Int
        switch GroupContributionValidation.validate(rawText: rawContributionText, maxAvailableContribution: maxQuota) {
        case .valid(let parsed):
            contribution = parsed
        case .invalid(let reason):
            recordGroupAdminOutcome(.invalidInput(reason), for: groupId, completion: completion)
            return
        }
        guard let handler = onSetGroupContribution else {
            recordGroupAdminOutcome(
                .unsupported("Updating group land contributions is not supported on this grid or base build."),
                for: groupId,
                completion: completion
            )
            return
        }
        updatingGroupContributionIds.insert(groupId)
        handler(groupId, contribution) { [weak self] result in
            guard let self else { return }
            self.updatingGroupContributionIds.remove(groupId)
            switch result {
            case .success:
                self.updateLocalMembershipContribution(groupId: groupId, contribution: contribution)
                self.recordGroupAdminOutcome(
                    .succeeded("Updated your land contribution to \(contribution) m²."),
                    for: groupId,
                    completion: completion
                )
            case .failure(let error):
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    private func updateLocalMembershipContribution(groupId: UUID, contribution: Int) {
        let clamped = max(0, contribution)
        if let idx = groupMemberships.firstIndex(where: { $0.id == groupId }) {
            let existing = groupMemberships[idx]
            groupMemberships[idx] = GroupMembership(
                id: existing.id,
                name: existing.name,
                acceptNotices: existing.acceptNotices,
                powers: existing.powers,
                listInProfile: existing.listInProfile,
                contribution: clamped
            )
        }
    }

    /// Requests the Group L$ Planning summary (`GroupAccountSummaryRequest`).
    /// Requires `GP_ACCOUNTING_ACCOUNTABLE` (`1 << 40`).
    func refreshGroupAccountSummary(
        groupId: UUID,
        intervalDays: Int = 7,
        currentInterval: Int = 0,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard membership(for: groupId)?.canViewAccounting == true else {
            let message = "Your group role does not include accounting permission."
            recordGroupAdminOutcome(.unauthorized(message), for: groupId, completion: completion)
            return
        }
        guard let handler = onRequestGroupAccountSummary else {
            let message = "Group L$ accounting is not supported on this grid or base build."
            groupAccountSummaryErrorByGroup[groupId] = message
            recordGroupAdminOutcome(.unsupported(message), for: groupId, completion: completion)
            return
        }
        let safeDays = max(1, intervalDays)
        let safeInterval = max(0, currentInterval)
        groupAccountSummaryErrorByGroup.removeValue(forKey: groupId)
        loadingGroupAccountSummaryIds.insert(groupId)
        handler(groupId, safeDays, safeInterval) { [weak self] result in
            guard let self else { return }
            self.loadingGroupAccountSummaryIds.remove(groupId)
            switch result {
            case .success(let summary):
                self.applyGroupAccountSummary(summary)
                completion?(.succeeded("Loaded group L$ summary."))
            case .failure(let error):
                self.groupAccountSummaryErrorByGroup[groupId] = error.localizedDescription
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Requests the Group L$ Details statement (`GroupAccountDetailsRequest`).
    /// Requires `GP_ACCOUNTING_ACCOUNTABLE` (`1 << 40`).
    func refreshGroupAccountDetails(
        groupId: UUID,
        intervalDays: Int = 7,
        currentInterval: Int = 0,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard membership(for: groupId)?.canViewAccounting == true else {
            let message = "Your group role does not include accounting permission."
            recordGroupAdminOutcome(.unauthorized(message), for: groupId, completion: completion)
            return
        }
        guard let handler = onRequestGroupAccountDetails else {
            let message = "Group L$ accounting details are not supported on this grid or base build."
            groupAccountDetailsErrorByGroup[groupId] = message
            recordGroupAdminOutcome(.unsupported(message), for: groupId, completion: completion)
            return
        }
        let safeDays = max(1, intervalDays)
        let safeInterval = max(0, currentInterval)
        groupAccountDetailsErrorByGroup.removeValue(forKey: groupId)
        loadingGroupAccountDetailsIds.insert(groupId)
        handler(groupId, safeDays, safeInterval) { [weak self] result in
            guard let self else { return }
            self.loadingGroupAccountDetailsIds.remove(groupId)
            switch result {
            case .success(let details):
                self.applyGroupAccountDetails(details)
                completion?(.succeeded("Loaded group L$ details."))
            case .failure(let error):
                self.groupAccountDetailsErrorByGroup[groupId] = error.localizedDescription
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Requests the Group L$ Sales/Transactions history (`GroupAccountTransactionsRequest`).
    /// Requires `GP_ACCOUNTING_ACCOUNTABLE` (`1 << 40`).
    func refreshGroupAccountTransactions(
        groupId: UUID,
        intervalDays: Int = 7,
        currentInterval: Int = 0,
        completion: ((GroupAdminActionOutcome) -> Void)? = nil
    ) {
        guard hasActiveSession else {
            recordGroupAdminOutcome(.offline("Not connected to Second Life."), for: groupId, completion: completion)
            return
        }
        guard membership(for: groupId)?.canViewAccounting == true else {
            let message = "Your group role does not include accounting permission."
            recordGroupAdminOutcome(.unauthorized(message), for: groupId, completion: completion)
            return
        }
        guard let handler = onRequestGroupAccountTransactions else {
            let message = "Group L$ sales history is not supported on this grid or base build."
            groupAccountTransactionsErrorByGroup[groupId] = message
            recordGroupAdminOutcome(.unsupported(message), for: groupId, completion: completion)
            return
        }
        let safeDays = max(1, intervalDays)
        let safeInterval = max(0, currentInterval)
        groupAccountTransactionsErrorByGroup.removeValue(forKey: groupId)
        loadingGroupAccountTransactionsIds.insert(groupId)
        handler(groupId, safeDays, safeInterval) { [weak self] result in
            guard let self else { return }
            self.loadingGroupAccountTransactionsIds.remove(groupId)
            switch result {
            case .success(let transactions):
                self.applyGroupAccountTransactions(transactions)
                completion?(.succeeded("Loaded group L$ sales."))
            case .failure(let error):
                self.groupAccountTransactionsErrorByGroup[groupId] = error.localizedDescription
                self.recordGroupAdminOutcome(.failed(error.localizedDescription), for: groupId, completion: completion)
            }
        }
    }

    /// Validates and sends a group notice with an optional inventory attachment.
    func sendGroupNotice(
        groupId: UUID,
        subject: String,
        body: String,
        attachmentItemId: UUID? = nil,
        completion: @escaping (Bool, String) -> Void
    ) {
        let trimmedSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSubject.isEmpty, !trimmedBody.isEmpty else {
            let message = "Subject and message are required."
            lastSocialActionMessage = message
            completion(false, message)
            return
        }
        guard hasActiveSession else {
            let message = "Not connected to Second Life."
            lastSocialActionMessage = message
            completion(false, message)
            return
        }
        guard let handler = onSendGroupNotice else {
            let message = "Sending group notices is not available on this grid yet."
            lastSocialActionMessage = message
            completion(false, message)
            return
        }
        handler(groupId, trimmedSubject, trimmedBody, attachmentItemId) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                let message = "Group notice sent."
                self.lastSocialActionMessage = message
                completion(true, message)
            case .failure(let error):
                let message = error.localizedDescription
                self.lastSocialActionMessage = message
                completion(false, message)
            }
        }
    }

    func answerGroupNoticeAttachment(notice: GroupNoticeRow, accept: Bool) {
        let nextState: GroupNoticeAttachmentState = accept ? .accepted : .declined
        answeredNoticeAttachments[notice.id] = nextState
        if let index = groupNotices.firstIndex(where: { $0.id == notice.id }) {
            var updated = groupNotices
            updated[index].attachmentState = nextState
            groupNotices = updated
        }
        onAnswerGroupNoticeAttachment?(notice, accept)
    }

    /// Sends a group notice (dialog 32) after verifying bridge capability,
    /// `GP_NOTICES_SEND` group power, and Second Life subject/body limits.
    /// Fails closed when capability or permission is missing.
    @discardableResult
    func publishGroupNotice(
        groupId: UUID,
        subject: String,
        body: String,
        attachmentItemId: UUID? = nil
    ) -> GroupNoticeSendOutcome {
        guard supportsSendGroupNotice else {
            return .unsupported
        }
        guard groupMemberships.first(where: { $0.id == groupId })?.canSendNotices == true else {
            return .unauthorized
        }
        // Mirror c767 guard (Android 609e42cc): empty subject
        // first (validation below reports it), then a
        // disconnected send surfaces the reconnecting copy
        // directly instead of a generic failure; the composer
        // keeps its draft on every non-send outcome.
        let reconnectingCopy =
            "Not connected. Reconnect to send a group notice."
        if GroupNoticeSendGuardPolicy.decision(
            subject: subject,
            isConnected: hasActiveSession
        ) == .disconnected {
            return .failed(reconnectingCopy)
        }
        let validated: GroupNoticeComposerValidation.ValidatedDraft
        switch GroupNoticeComposerValidation.validate(subject: subject, body: body) {
        case .valid(let draft):
            validated = draft
        case .invalid(let reason):
            return .invalidInput(reason)
        }
        guard let handler = onSendGroupNotice else {
            return .unsupported
        }
        var dispatchResult: Result<Void, Error>?
        handler(groupId, validated.subject, validated.body, attachmentItemId) { result in
            dispatchResult = result
        }
        switch dispatchResult {
        case .success:
            _ = requestGroupNotices(groupId: groupId)
            return .sent
        case .failure(let error):
            // Disconnect race: a failure carrying the exact
            // reconnecting copy stays the reconnecting message,
            // never the generic send-failed copy.
            if GroupNoticeSendGuardPolicy.failurePresentation(
                errorMessage: error.localizedDescription,
                reconnectingMessage: reconnectingCopy
            ) == .reconnecting {
                return .failed(reconnectingCopy)
            }
            return .failed(error.localizedDescription)
        case nil:
            return .failed("Unable to send group notice. Check your connection and try again.")
        }
    }

    /// Requests the group's notice list from the grid when supported by the bridge.
    @discardableResult
    func requestGroupNotices(groupId: UUID) -> Bool {
        guard supportsRequestGroupNotices, let handler = onRequestGroupNotices else {
            return false
        }
        return handler(groupId)
    }

    /// Updates whether the resident receives notices and/or lists `groupId` in
    /// their public profile, sending both current flags via `SetGroupAcceptNotices`
    /// and updating the local `GroupMembership` mirror on success.
    @discardableResult
    func setGroupAcceptNotices(
        groupId: UUID,
        acceptNotices: Bool,
        listInProfile: Bool? = nil
    ) -> Bool {
        guard supportsSetGroupAcceptNotices, let handler = onSetGroupAcceptNotices else {
            return false
        }
        let resolvedListInProfile = listInProfile
            ?? groupMemberships.first(where: { $0.id == groupId })?.listInProfile
            ?? true
        guard handler(groupId, acceptNotices, resolvedListInProfile) else {
            return false
        }
        if let index = groupMemberships.firstIndex(where: { $0.id == groupId }) {
            let current = groupMemberships[index]
            groupMemberships[index] = GroupMembership(
                id: current.id,
                name: current.name,
                acceptNotices: acceptNotices,
                powers: current.powers,
                listInProfile: resolvedListInProfile
            )
        }
        return true
    }

    /// Updates whether `groupId` is listed in the resident's public profile,
    /// preserving the current `acceptNotices` flag.
    @discardableResult
    func setGroupListInProfile(groupId: UUID, listInProfile: Bool) -> Bool {
        let currentAcceptNotices = groupMemberships.first(where: { $0.id == groupId })?.acceptNotices ?? true
        return setGroupAcceptNotices(
            groupId: groupId,
            acceptNotices: currentAcceptNotices,
            listInProfile: listInProfile
        )
    }

    /// Records a resolved group name from `CommerceInventoryStore` callbacks
    /// or future bridge group-profile RPC wiring.
    func noteResolvedGroupName(groupId: UUID, name: String) {
        guard let clean = GroupInviteNameResolver.sanitizedGroupName(name) else { return }
        resolvedGroupNames[groupId] = clean
    }

    /// Resolves a group's display name in priority order:
    /// 1. Current `groupMemberships`
    /// 2. Cached `resolvedGroupNames` (from memberships, `CommerceInventoryStore`
    ///    callbacks, or `noteResolvedGroupName`)
    /// 3. Received `groupNotices`
    /// 4. Parsed group name from `inviteText`
    /// 5. `"Invited group"` fallback (never a dash placeholder).
    func resolveGroupName(for groupId: UUID, inviteText: String? = nil) -> String {
        if let memberName = GroupInviteNameResolver.sanitizedGroupName(
            groupMemberships.first(where: { $0.id == groupId })?.name
        ) {
            return memberName
        }
        if let cachedName = GroupInviteNameResolver.sanitizedGroupName(resolvedGroupNames[groupId]) {
            return cachedName
        }
        if let noticeName = GroupInviteNameResolver.sanitizedGroupName(
            groupNotices.first(where: { $0.groupId == groupId })?.groupName
        ) {
            return noticeName
        }
        if let parsedName = GroupInviteNameResolver.parseGroupName(fromInviteText: inviteText) {
            return parsedName
        }
        return GroupInviteNameResolver.fallbackGroupName
    }

    /// Routes free offers directly to `acceptPendingOffer(_:)` and gates paid
    /// `.groupInvite` offers (`fee > 0`) behind `pendingPaidOfferConfirmation`.
    func requestAcceptPendingOffer(_ offer: PendingOfferRow) {
        if case .groupInvite(_, _, _, _, let fee, _, _, _) = offer, fee > 0 {
            pendingPaidOfferConfirmation = offer
            return
        }
        acceptPendingOffer(offer)
    }

    /// Confirms the currently staged paid group invite and submits acceptance.
    func confirmPendingPaidOffer() {
        guard let offer = pendingPaidOfferConfirmation else { return }
        pendingPaidOfferConfirmation = nil
        acceptPendingOffer(offer)
    }

    /// Cancels the currently staged paid group invite confirmation without accepting.
    func cancelPendingPaidOffer() {
        pendingPaidOfferConfirmation = nil
    }

    func acceptPendingOffer(_ offer: PendingOfferRow) {
        if pendingPaidOfferConfirmation?.id == offer.id {
            pendingPaidOfferConfirmation = nil
        }
        if case .teleportRequest(let id, let fromId, let fromName, let text) = offer {
            let request = TeleportRequestOffer(id: id, fromName: fromName, text: text, fromId: fromId)
            let isLocalOnlyRequest = pendingTeleportRequests.contains { $0.id == id }
            pendingTeleportRequests.removeAll { $0.id == id }
            pendingOffers.removeAll { $0.id == id }
            if !isLocalOnlyRequest, let onAcceptPendingOffer {
                onAcceptPendingOffer(offer)
            } else if request.accept() == .sendLure {
                _ = offerTeleport(toId: fromId, name: fromName)
            }
            resolveNotificationByReference(offer.id.uuidString, status: .resolved, summary: "Teleport Offered")
            return
        }
        onAcceptPendingOffer?(offer)
        resolveNotificationByReference(offer.id.uuidString, status: .resolved, summary: "Accepted")
    }

    func declinePendingOffer(_ offer: PendingOfferRow) {
        if pendingPaidOfferConfirmation?.id == offer.id {
            pendingPaidOfferConfirmation = nil
        }
        if case .teleportRequest(let id, let fromId, let fromName, let text) = offer {
            let request = TeleportRequestOffer(id: id, fromName: fromName, text: text, fromId: fromId)
            if request.refuse() == .noPacket {
                // Dialog-26 teleport request refusal sends no wire packet.
            }
            pendingTeleportRequests.removeAll { $0.id == id }
            pendingOffers.removeAll { $0.id == id }
            onDeclinePendingOffer?(offer)
            resolveNotificationByReference(offer.id.uuidString, status: .dismissed, summary: "Declined")
            return
        }
        onDeclinePendingOffer?(offer)
        resolveNotificationByReference(offer.id.uuidString, status: .dismissed, summary: "Declined")
    }

    func acceptGroupChatInvite(_ invite: GroupChatInviteRow) {
        onAcceptGroupChatInvite?(invite)
    }

    func dismissGroupChatInvite(_ invite: GroupChatInviteRow) {
        onDismissGroupChatInvite?(invite)
    }

    func consumeGroupTarget() {
        groupTarget = nil
    }

    func isGroupSnoozed(groupId: UUID) -> Bool {
        if let coreSnoozed = onIsGroupSnoozed?(groupId) {
            return coreSnoozed
        }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        return GroupSnooze.isSnoozed(groupSnoozes, groupId: groupId, nowMs: nowMs)
    }

    func snoozeGroup(groupId: UUID, durationMs: Int64 = GroupSnooze.defaultDurationMs) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        groupSnoozes = GroupSnooze.snooze(groupSnoozes, groupId: groupId, durationMs: durationMs, nowMs: nowMs)
        onSnoozeGroup?(groupId, durationMs)
        if let account = groupSnoozeAccount {
            GroupSnoozeStore.save(GroupSnooze.serialize(groupSnoozes), gridKey: account.gridKey, name: account.name)
        }
    }

    func unsnoozeGroup(groupId: UUID) {
        groupSnoozes = GroupSnooze.unsnooze(groupSnoozes, groupId: groupId)
        onUnsnoozeGroup?(groupId)
        if let account = groupSnoozeAccount {
            GroupSnoozeStore.save(GroupSnooze.serialize(groupSnoozes), gridKey: account.gridKey, name: account.name)
        }
    }

    // MARK: - IM Detach / Send

    func detachImConversation(partnerId: UUID) {
        detachedImPartners.insert(partnerId)
    }

    func reattachImConversation(partnerId: UUID) {
        detachedImPartners.remove(partnerId)
    }

    @discardableResult
    func sendInstantMessage(partnerId: UUID, text: String) -> Bool {
        let sent = onSendInstantMessage?(partnerId, text) ?? false
        if sent {
            let name = resolveViewerUriAgentName(for: partnerId) ?? partnerId.uuidString.lowercased()
            recordOfflineOutboxImPeer(partnerId: partnerId, displayName: name)
        }
        return sent
    }

    /// Transmits `IM_TYPING_START` (41) or `IM_TYPING_STOP` (42) for a 1-on-1
    /// IM partner when both `presenceConfig.sendTyping` and the
    /// `chatTypingPreferences.sendIm` preference allow it. A stop
    /// for an active partner is never gated. Never used for
    /// group chat or local chat.
    func sendImTyping(partnerId: UUID, typing: Bool) {
        if typing {
            guard presenceConfig.sendTyping,
                  ChatTypingPreferencePolicy.shouldSendTyping(
                      channel: .instantMessage,
                      isTyping: true,
                      preferences: chatTypingPreferences
                  )
            else { return }
            activeOutgoingTypingPartners.insert(partnerId)
            onSendImTyping?(partnerId, true)
        } else {
            guard activeOutgoingTypingPartners.remove(partnerId) != nil else { return }
            onSendImTyping?(partnerId, false)
        }
    }

    /// Marks whether a 1-on-1 IM conversation is currently open on screen so
    /// floating toasts for that partner are suppressed.
    func noteImConversationVisible(_ partnerId: UUID, visible: Bool) {
        if visible {
            visibleImPartnerIds.insert(partnerId)
        } else {
            visibleImPartnerIds.remove(partnerId)
        }
    }

    /// Marks whether a group chat conversation is currently open on screen so
    /// floating toasts for that group are suppressed.
    func noteGroupConversationVisible(_ groupId: UUID, visible: Bool) {
        if visible {
            visibleGroupIds.insert(groupId)
        } else {
            visibleGroupIds.remove(groupId)
        }
    }

    /// Returns whether `conversation` is currently open on screen.
    func isConversationVisible(_ conversation: ToastConversationKind) -> Bool {
        switch conversation {
        case .directMessage(let partnerId):
            return visibleImPartnerIds.contains(partnerId)
        case .groupMessage(let groupId):
            return visibleGroupIds.contains(groupId)
        }
    }

    /// Select a 1:1 IM partner to open in `MessagesView` (e.g. from
    /// `FriendsScreenView` or `ResidentProfileSheet`).
    func openIm(partnerId: UUID, partnerName: String) {
        imTarget = ImTarget(partnerId: partnerId, partnerName: partnerName)
        imTargetPartner = (id: partnerId, name: partnerName)
        recordOfflineOutboxImPeer(partnerId: partnerId, displayName: partnerName)
    }

    /// Clear `imTarget` and `imTargetPartner` once `MessagesView` has opened the thread.
    func consumeImTarget() {
        imTarget = nil
        imTargetPartner = nil
    }

    /// Present the unified `ResidentProfileSheet` for the given resident and
    /// kick off a live `AgentProfile` / UDP profile fetch when connected.
    func openProfile(id: UUID, name: String) {
        let cached = cachedProfileDetails[id]
        let initialState: ResidentProfileLoadState = {
            if !hasActiveSession {
                return .unavailable("Not connected to Second Life.")
            }
            return cached != nil ? .loaded : .loading
        }()
        profileTarget = buildProfileTarget(
            id: id,
            fallbackName: name,
            details: cached,
            loadState: initialState
        )
        guard hasActiveSession else { return }
        refreshProfile(id: id, fallbackName: name)
    }

    /// Resolve a resident by display name (or known UUID) and present the
    /// unified `ResidentProfileSheet`. Never fabricates a random UUID when
    /// the resident cannot be resolved in the current session.
    func openProfile(named name: String, knownId: UUID? = nil) {
        if let knownId, knownId != ResidentProfile.nilUUID {
            openProfile(id: knownId, name: name)
            return
        }
        let lower = name.lowercased()
        if let selfId = signedInAgentId,
           let selfName = signedInDisplayName?.lowercased(),
           selfName == lower {
            openProfile(id: selfId, name: signedInDisplayName ?? name)
            return
        }
        if let friend = friendsList.first(where: { $0.name.lowercased() == lower }) {
            openProfile(id: friend.id, name: friend.name)
            return
        }
        if let nearby = nearbyResidents.first(where: { $0.name.lowercased() == lower }) {
            openProfile(id: nearby.id, name: nearby.name)
            return
        }
        #if canImport(UIKit)
            if let entry = imChatEntries.last(where: { !$0.outgoing && $0.fromName.lowercased() == lower }) {
                openProfile(id: entry.fromId ?? entry.partnerId, name: entry.fromName)
                return
            }
        #endif
        if let entry = groupChatEntries.last(where: { $0.fromName.lowercased() == lower }),
           let fromId = entry.fromId {
            openProfile(id: fromId, name: entry.fromName)
            return
        }
        if let entry = localChatEntries.last(where: { $0.fromName.lowercased() == lower }),
           let fromId = entry.fromId {
            openProfile(id: fromId, name: entry.fromName)
            return
        }
        profileTarget = ResidentProfileTarget(
            id: ResidentProfile.nilUUID,
            name: name,
            loadState: .unavailable("Resident UUID not available in current session.")
        )
    }

    /// Present the unified `ResidentProfileSheet` for the currently signed-in resident.
    func openMyProfile(id: UUID?, name: String?) {
        guard let id else { return }
        openProfile(
            id: id,
            name: (name?.isEmpty == false ? name : nil) ?? "Resident"
        )
    }

    /// Dismiss the unified `ResidentProfileSheet`.
    func dismissProfile() {
        profileTarget = nil
    }

    /// Resolve a resident UUID from known social feeds when a chat
    /// row carries a name without a `fromId`.
    func resolveResidentId(
        name: String,
        selfId: UUID? = nil,
        signedInDisplayName: String? = nil
    ) -> UUID? {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }
        if let signedIn = signedInDisplayName?.lowercased(), signedIn == lower {
            return selfId
        }
        if let friend = friendsList.first(where: { $0.name.lowercased() == lower }) {
            return friend.id
        }
        if let nearby = nearbyResidents.first(where: { $0.name.lowercased() == lower }) {
            return nearby.id
        }
        #if canImport(UIKit)
            if let im = imChatEntries.last(where: { !$0.outgoing && $0.fromName.lowercased() == lower }) {
                return im.fromId ?? im.partnerId
            }
        #endif
        if let group = groupChatEntries.last(where: { $0.fromName.lowercased() == lower }),
           let fromId = group.fromId {
            return fromId
        }
        if let local = localChatEntries.last(where: { $0.fromName.lowercased() == lower }),
           let fromId = local.fromId {
            return fromId
        }
        return nil
    }

    // MARK: - Chat Logs (mirror cycle 340)

    var chatLogAccountKey: String? {
        guard let account = chatLogAccount else { return nil }
        return "\(account.gridKey)_\(account.name)"
    }

    var offlineOutboxAccountScope: String? {
        guard let account = chatLogAccount else { return nil }
        let scope = OfflineOutboxStore.canonicalAccountScope(
            gridKey: account.gridKey,
            accountName: account.name
        )
        return scope.isEmpty ? nil : scope
    }

    func recordOfflineOutboxImPeer(partnerId: UUID, displayName: String) {
        guard let scope = offlineOutboxAccountScope else { return }
        _ = offlineOutboxStore.recordImPeer(
            accountScope: scope,
            channelKey: "im_\(partnerId.uuidString.lowercased())",
            peerId: partnerId,
            displayName: displayName
        )
    }

    var chatLogAccountLabel: String {
        guard let account = chatLogAccount else { return "Not signed in" }
        return "\(account.name) (\(account.gridKey))"
    }

    var chatLogsEnabled: Bool {
        ChatLogPreferences.isEnabled()
    }

    func setChatLogsEnabled(_ enabled: Bool) {
        ChatLogPreferences.setEnabled(enabled)
    }

    /// Session 1494 host launch wiring: apply this device
    /// tier's chat-log caps to the privately owned store.
    /// The store clamps and enforces on lower through its
    /// own update anchor; a nil store (no Application
    /// Support) is skipped. Called by
    /// `DeviceTierPolicy.applyCurrentDeviceTier` from the
    /// app host at launch; re-applying the same caps is a
    /// no-op beyond the store's own enforcement check.
    func applyDeviceTierCaps(_ caps: DeviceTierStoreCaps) {
        chatLogStore?.updateMaxLogBytes(
            caps.chatLogMaxBytes,
            maxGlobalLogBytes: caps.chatLogGlobalMaxBytes
        )
    }

    /// The chat-log caps currently in force, or nil when
    /// this owner has no chat-log store. Readback for the
    /// launch wiring's tests and diagnostics; the store
    /// itself stays private to this owner.
    var chatLogCaps: (maxBytes: Int64, maxGlobalBytes: Int64)? {
        guard let chatLogStore else { return nil }
        return (chatLogStore.maxLogBytes, chatLogStore.maxGlobalLogBytes)
    }

    /// Session 1495 AssetCacheManager registration
    /// (Android `CONTRIBUTOR_CHAT_LOGS`, purgePriority
    /// 5 — chat transcripts are the most protected
    /// bounded store). A nil store registers as zero
    /// bytes with a no-op reclaimer, matching Android's
    /// nullable-ref providers. Android splits shared
    /// legacy vs per-grid bytes; the iOS store is one
    /// root across accounts, so all bytes are shared
    /// and the per-grid provider stays empty.
    func chatLogExternalStorageContributor()
        -> ExternalStorageContributor {
        let store = chatLogStore
        return ExternalStorageContributor(
            id: AssetCacheManager.contributorChatLogs,
            purgePriority: 5,
            bytesUsedProvider: {
                store?.totalBytesOnDisk() ?? 0
            },
            reclaimer: { bytesToFree in
                guard let store else { return PurgeResult() }
                let result = store.reclaimBytes(
                    bytesToFree: bytesToFree
                )
                return PurgeResult(
                    filesRemoved: result.filesTrimmed,
                    bytesFreed: result.bytesFreed
                )
            }
        )
    }

    func loadChatLogs() async -> [ChatLogRecord] {
        guard let key = chatLogAccountKey, let store = chatLogStore else { return [] }
        return await store.loadAllAsync(accountKey: key)
    }

    func loadOfflineChatLogs(gridKey: String, name: String) async -> [ChatLogRecord] {
        let trimmedGrid = gridKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedGrid.isEmpty, !trimmedName.isEmpty, let store = chatLogStore else { return [] }
        return await store.loadAllAsync(accountKey: "\(trimmedGrid)_\(trimmedName)")
    }

    func clearChatLogs() async {
        guard let key = chatLogAccountKey, let store = chatLogStore else { return }
        await store.clearAsync(accountKey: key)
    }

    private func recordChatLogEntries(_ records: [ChatLogRecord]) {
        guard ChatLogPreferences.isEnabled(), let key = chatLogAccountKey, let store = chatLogStore else { return }
        var fresh: [ChatLogRecord] = []
        for record in records where record.timestampMs > lastRecordedChatId {
            fresh.append(record)
            lastRecordedChatId = max(lastRecordedChatId, record.timestampMs)
        }
        if !fresh.isEmpty {
            store.enqueueAppendBatch(accountKey: key, records: fresh)
        }
    }

    // MARK: - Macros & Automation Script (U-59)

    private var automationScriptFileName: String {
        #if !SWIFT_PACKAGE
            macroPreferences.automationScriptName
        #else
            "automation.macro"
        #endif
    }

    func loadAutomationScriptText() -> String? {
        guard let account = macroAccount else { return nil }
        return MacroScriptStore.load(
            gridKey: account.gridKey,
            name: account.name,
            scriptName: automationScriptFileName
        )
    }

    @discardableResult
    func saveAutomationScriptText(_ text: String) -> Bool {
        guard let account = macroAccount else { return false }
        return MacroScriptStore.save(
            text,
            gridKey: account.gridKey,
            name: account.name,
            scriptName: automationScriptFileName
        )
    }

    func recordAutomationScriptResult(_ summary: MacroRunSummary) {
        lastAutomationResult = summary
    }

    func consumeAutomationScriptResult() -> MacroRunSummary? {
        defer { lastAutomationResult = nil }
        return lastAutomationResult
    }

    func runAutomationScriptText(_ text: String, completion: @escaping (MacroRunSummary) -> Void) {
        guard let handler = onRunAutomationScriptText else {
            completion(MacroRunSummary(outcomeText: "failed", stepsUsed: 0, logLines: [], errorText: "Not connected"))
            return
        }
        handler(text, completion)
    }

    func runConsoleCommand(line: String, completion: @escaping (MacroRunSummary) -> Void) {
        guard let handler = onRunConsoleCommand else {
            completion(MacroRunSummary(outcomeText: "failed", stepsUsed: 0, logLines: [], errorText: "Not connected"))
            return
        }
        handler(line, completion)
    }

    func registeredMacroCallbacks() -> [MacroCallbackSummary] {
        onRegisteredMacroCallbacks?() ?? []
    }

    // MARK: - App-Only Omnifilter / CmdLine / ScriptDialog / TextMode Verbs

    #if !SWIFT_PACKAGE
        func applyMacroSettings() {
            onApplyMacroSettings?(macroPreferences)
        }

        func updateMacroPreferences(_ preferences: MacroPreferences) {
            macroPreferences = preferences
            if let account = macroAccount {
                preferences.save(gridKey: account.gridKey, name: account.name)
            }
            applyMacroSettings()
        }
    #endif

    #if !SWIFT_PACKAGE
        func applyTextModeSettings() {
            onApplyTextModeSettings?(textModePreferences)
        }

        func updateTextModePreferences(_ preferences: TextModePreferences) {
            textModePreferences = preferences
            if let account = textModeAccount {
                preferences.save(gridKey: account.gridKey, name: account.name)
            }
            applyTextModeSettings()
        }

        func applyOmnifilterSettings() {
            onApplyOmnifilterSettings?(omnifilterPreferences)
        }

        func updateOmnifilterPreferences(_ preferences: OmnifilterPreferences) {
            omnifilterPreferences = preferences
            if let account = omnifilterAccount {
                preferences.save(gridKey: account.gridKey, name: account.name)
            }
            applyOmnifilterSettings()
        }

        func applyCmdLineSettings() {
            onApplyCmdLineSettings?(cmdLinePreferences)
        }

        func updateCmdLinePreferences(_ preferences: CmdLinePreferences) {
            cmdLinePreferences = preferences
            if let account = cmdLineAccount {
                preferences.save(gridKey: account.gridKey, name: account.name)
            }
            applyCmdLineSettings()
        }

        /// No-op compatibility hook: `filterLogEntries` updates reactively via `FlowBridge`.
        func refreshFilterLog() {}

        func clearFilterLog() {
            onClearFilterLog?()
            filterLogEntries = []
        }

        func importOmnifilterRuleSet(
            name: String,
            body: String,
            completion: @escaping (OmnifilterImportOutcome) -> Void
        ) {
            guard let handler = onImportOmnifilterRuleSet else {
                completion(.rejected(reason: "Not connected"))
                return
            }
            handler(name, body, completion)
        }

        func exportOmnifilterRuleSet(name: String) -> String? {
            onExportOmnifilterRuleSet?(name)
        }
    #endif

    #if !SWIFT_PACKAGE
        /// No-op compatibility hook: `scriptDialogs` updates reactively from `session.offers`.
        func refreshScriptDialogs() {}

        func clearScriptDialogs() {
            scriptDialogs = []
        }

        private func scriptDialogReferenceId(for dialog: ScriptDialog) -> String {
            NotificationCenterPolicy.scriptDialogRefId(
                objectId: dialog.objectId.uuidString,
                channel: dialog.channel,
                receivedAt: Int64(dialog.receivedAt.timeIntervalSince1970 * 1000)
            )
        }

        @discardableResult
        func answerScriptDialog(_ dialog: ScriptDialog, buttonIndex: Int) -> ScriptDialogSendOutcome {
            guard let handler = onAnswerScriptDialog else {
                return .refused("Not connected")
            }
            let outcome = handler(dialog, buttonIndex)
            if case .sent(let reply) = outcome {
                scriptDialogs.removeAll { $0.id == dialog.id }
                resolveNotificationByReference(
                    scriptDialogReferenceId(for: dialog),
                    status: .resolved,
                    summary: "Replied: \(reply.buttonLabel)"
                )
            }
            return outcome
        }

        @discardableResult
        func answerScriptDialogText(_ dialog: ScriptDialog, text: String) -> ScriptDialogSendOutcome {
            guard let handler = onAnswerScriptDialogText else {
                return .refused("Not connected")
            }
            let outcome = handler(dialog, text)
            if case .sent = outcome {
                scriptDialogs.removeAll { $0.id == dialog.id }
                resolveNotificationByReference(
                    scriptDialogReferenceId(for: dialog),
                    status: .resolved,
                    summary: "Replied"
                )
            }
            return outcome
        }

        func dismissScriptDialog(_ dialog: ScriptDialog) {
            onDismissScriptDialog?(dialog)
            scriptDialogs.removeAll { $0.id == dialog.id }
            resolveNotificationByReference(
                scriptDialogReferenceId(for: dialog),
                status: .dismissed,
                summary: "Dismissed"
            )
        }
    #endif

    // s1338: ungated from canImport(UIKit) — Foundation-only types
    // (LocalChatMode/LocalChatSpeechRange/ChatComposerOutcome);
    // returns .notConnected until SessionBridge wiring lands in
    // the macOS target. Not faked.
    func sendChatLine(
        _ line: String,
        mode: LocalChatMode,
        channel: Int32,
        completion: @escaping (ChatComposerOutcome) -> Void
    ) {
        let range = LocalChatSpeechRange(rawValue: Int(mode.rawValue)) ?? .say
        sendChatLine(line, speechRange: range, channel: Int(channel), completion: completion)
    }

    func sendChatLine(
        _ line: String,
        speechRange: LocalChatSpeechRange = .say,
        channel: Int = 0,
        completion: @escaping (ChatComposerOutcome) -> Void
    ) {
        if channel == 0, let navigationHandler = onHandleNavigationChatLine {
            let radarRange = RadarChatRange(rawValue: speechRange.rawValue) ?? .say
            switch navigationHandler(line, radarRange) {
            case .empty:
                completion(.empty)
                return
            case .handled(let notice):
                completion(.navigationHandled(notice: notice))
                return
            case .notice(let message):
                completion(.navigationNotice(message))
                return
            case .forwardToMacro, .sendChat, .none:
                break
            }
        }
        guard let handler = onSendChatLine else {
            completion(.notConnected)
            return
        }
        handler(line, speechRange, channel, completion)
    }

    // MARK: - Social Suite Helpers (Capabilities, Profiles, Mute List, Typing, Unread, Notification Center)

    func applyCapabilities(_ caps: [String: String]) {
        capabilities = caps
    }

    func applyEndpointSecurityPolicy(_ policy: EndpointSecurityPolicy) {
        endpointSecurityPolicy = policy
    }

    /// Executes the ordered Cycle 545 notification drawer gear shortcut
    /// effects (`NotificationsConnectionSettingsPolicy.drawerGearEffects()`):
    /// close the drawer, arm the one-shot scroll target for
    /// `settings_notifications_panel`, and request opening Settings.
    func handleNotificationDrawerSettingsShortcut() {
        for effect in NotificationsConnectionSettingsPolicy.drawerGearEffects() {
            switch effect {
            case .closeDrawer:
                showingNotificationDrawer = false
            case .armScrollTarget:
                pendingSettingsScrollTarget = NotificationsConnectionSettingsPolicy.ScrollTargetRequest(
                    key: SettingsPanelKey.notifications.rawValue
                )
            case .requestSettings:
                openSettingsRequestCount &+= 1
            case .switchToMoreDestination:
                break
            }
        }
    }

    func consumePendingSettingsScrollTarget() -> SettingsPanelKey? {
        pendingSettingsScrollTarget.consume()
    }

    func applyMutedResidents(_ entries: [MutedResidentEntry], loaded: Bool = true) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let records = entries.map { MutedResidentRecord(id: $0.id, name: $0.name, mutedAtMs: nowMs) }
        mutedResidents = muteStore.reconcileFromGrid(records)
        mutedResidentIds = Set(mutedResidents.map(\.id))
        muteListLoaded = loaded
        refreshProfileTargetIfNeeded()
        onMuteFiltersReapplied?()
    }

    func isResidentMuted(id: UUID) -> Bool {
        mutedResidentIds.contains(id) || muteStore.isMuted(agentId: id)
    }

    private func refreshProfileTargetIfNeeded(matching id: UUID? = nil) {
        guard let current = profileTarget, current.hasValidUUID else { return }
        if let id, current.id != id { return }
        profileTarget = buildProfileTarget(
            id: current.id,
            fallbackName: current.displayName,
            details: cachedProfileDetails[current.id],
            loadState: current.loadState
        )
    }

    private func buildProfileTarget(
        id: UUID,
        fallbackName: String,
        details: ResidentProfileDetails?,
        loadState: ResidentProfileLoadState
    ) -> ResidentProfileTarget {
        let isSelf = signedInAgentId == id
        let matchingFriend = friendsList.first(where: { $0.id == id })
        let matchingNearby = nearbyResidents.first(where: { $0.id == id })
        let resolvedName: String = {
            if let friend = matchingFriend, !friend.name.isEmpty { return friend.name }
            if let nearby = matchingNearby, !nearby.name.isEmpty { return nearby.name }
            if !fallbackName.isEmpty { return fallbackName }
            return id.uuidString
        }()
        let fetchedGroupNames: [String] = {
            if let fetched = details?.groups, !fetched.isEmpty {
                return fetched.map(\.name).filter { !$0.isEmpty }
            }
            if isSelf {
                return groupMemberships.map(\.name).filter { !$0.isEmpty }
            }
            return []
        }()
        let resolvedPicksLoadState: AsyncLoadState<[ResidentProfilePick]> = {
            if let details { return details.picksLoadState }
            if loadState == .loading { return .loading(label: nil) }
            return .idle
        }()
        let resolvedClassifiedsLoadState: AsyncLoadState<[ResidentProfileClassified]> = {
            if let details { return details.classifiedsLoadState }
            if loadState == .loading { return .loading(label: nil) }
            return .idle
        }()
        return ResidentProfileTarget(
            id: id,
            name: resolvedName,
            bio: details?.bio,
            firstLifeBio: details?.firstLifeBio,
            bornOn: details?.bornOn,
            partnerId: details?.partnerId,
            profileUrl: details?.profileUrl,
            imageId: details?.imageId,
            firstLifeImageId: details?.firstLifeImageId,
            picks: details?.picks ?? [],
            classifieds: details?.classifieds ?? [],
            picksLoadState: resolvedPicksLoadState,
            classifiedsLoadState: resolvedClassifiedsLoadState,
            groups: details?.groups ?? [],
            fetchedGroups: fetchedGroupNames,
            allowPublish: details?.allowPublish ?? false,
            isFriend: matchingFriend != nil,
            isOnlineOverride: details?.isOnline ?? matchingFriend?.online,
            distanceMeters: matchingNearby?.distanceMetres,
            isMuted: mutedResidentIds.contains(id) || muteStore.isMuted(agentId: id),
            isSelf: isSelf,
            loadState: loadState,
            notes: details?.notes
        )
    }

    func resolvedProfileTarget(id: UUID, fallbackName: String) -> ResidentProfileTarget {
        let cached = cachedProfileDetails[id]
        let loadState: ResidentProfileLoadState = {
            if !hasActiveSession {
                return .unavailable("Not connected to Second Life.")
            }
            if let recorded = profileLoadStates[id] {
                return recorded
            }
            return cached != nil ? .loaded : .loading
        }()
        return buildProfileTarget(
            id: id,
            fallbackName: fallbackName,
            details: cached,
            loadState: loadState
        )
    }

    func cachedBornOn(for id: UUID) -> String? {
        cachedProfileDetails[id]?.bornOn ?? cachedProfileBornOn[id]
    }

    func refreshProfile(id: UUID, fallbackName: String? = nil, force: Bool = false) {
        guard id != ResidentProfile.nilUUID else { return }
        let name = fallbackName ?? profileTarget?.displayName ?? "Resident"
        guard hasActiveSession else {
            let state: ResidentProfileLoadState = .unavailable("Not connected to Second Life.")
            profileLoadStates[id] = state
            if profileTarget?.id == id {
                profileTarget = buildProfileTarget(
                    id: id,
                    fallbackName: name,
                    details: cachedProfileDetails[id],
                    loadState: state
                )
            }
            return
        }
        guard force || !inFlightProfileFetchIds.contains(id) else { return }
        inFlightProfileFetchIds.insert(id)
        inFlightProfileFetchCounts[id, default: 0] += 1
        residentProfileGateway.fetchProfile(id: id, hasSession: hasActiveSession) { [weak self] outcome in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let remaining = max(0, (self.inFlightProfileFetchCounts[id] ?? 1) - 1)
                if remaining == 0 {
                    self.inFlightProfileFetchCounts.removeValue(forKey: id)
                    self.inFlightProfileFetchIds.remove(id)
                } else {
                    self.inFlightProfileFetchCounts[id] = remaining
                }
                self.inFlightViewerUriAgentLookups.remove(id)
                guard self.hasActiveSession else { return }
                self.completedViewerUriAgentLookups.insert(id)
                switch outcome {
                case .live(let details):
                    self.cachedProfileDetails[id] = details
                    self.profileLoadStates[id] = .loaded
                    self.onProfileDetailsCached?(id, details)
                    if let bornOn = details.bornOn, !bornOn.isEmpty {
                        self.cachedProfileBornOn[id] = bornOn
                        self.onProfileBornOnCached?(id, bornOn)
                    }
                    if self.profileTarget?.id == id {
                        self.profileTarget = self.buildProfileTarget(
                            id: id,
                            fallbackName: self.profileTarget?.displayName ?? name,
                            details: details,
                            loadState: .loaded
                        )
                    }
                case .unsupported(let reason):
                    let state: ResidentProfileLoadState = self.residentProfileGateway.capabilityStatus == .pendingBase
                        ? .pendingBaseVerb
                        : .unavailable(reason)
                    self.profileLoadStates[id] = state
                    if self.profileTarget?.id == id {
                        self.profileTarget = self.buildProfileTarget(
                            id: id,
                            fallbackName: self.profileTarget?.displayName ?? name,
                            details: self.cachedProfileDetails[id],
                            loadState: state
                        )
                    }
                case .failed(let reason):
                    let state: ResidentProfileLoadState = .unavailable(reason)
                    self.profileLoadStates[id] = state
                    if self.profileTarget?.id == id {
                        self.profileTarget = self.buildProfileTarget(
                            id: id,
                            fallbackName: self.profileTarget?.displayName ?? name,
                            details: self.cachedProfileDetails[id],
                            loadState: state
                        )
                    }
                }
            }
        }
    }

    func updateOwnProfile(
        _ draft: ResidentProfileEditDraft,
        completion: @escaping (SocialProfileGatewayOutcome<ResidentProfileDetails?>) -> Void
    ) {
        guard let selfId = signedInAgentId else {
            completion(.failed("Signed-in resident UUID is not available."))
            return
        }
        residentProfileGateway.updateOwnProfile(
            agentId: selfId,
            draft: draft,
            hasSession: hasActiveSession
        ) { [weak self] outcome in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if case .live(let refreshed) = outcome {
                    if let refreshed {
                        self.cachedProfileDetails[selfId] = refreshed
                        self.profileLoadStates[selfId] = .loaded
                        if let bornOn = refreshed.bornOn, !bornOn.isEmpty {
                            self.cachedProfileBornOn[selfId] = bornOn
                            self.onProfileBornOnCached?(selfId, bornOn)
                        }
                        if self.profileTarget?.id == selfId {
                            self.profileTarget = self.buildProfileTarget(
                                id: selfId,
                                fallbackName: self.profileTarget?.displayName ?? self.signedInDisplayName ?? "Resident",
                                details: refreshed,
                                loadState: .loaded
                            )
                        }
                    } else {
                        self.refreshProfile(id: selfId, force: true)
                    }
                }
                completion(outcome)
            }
        }
    }

    func savePick(_ draft: ResidentProfilePickDraft) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard let selfId = signedInAgentId else {
            return .failed("Signed-in resident UUID is not available.")
        }
        if let validationError = ResidentProfileWriteValidator.validatePick(draft) {
            return .failed(validationError)
        }
        guard let normalized = ResidentProfileWriteValidator.normalizedPick(draft) else {
            return .failed("Pick details are invalid.")
        }
        let outcome = await residentProfileGateway.savePick(
            agentId: selfId,
            draft: normalized,
            hasSession: hasActiveSession
        )
        if case .live(let refreshed) = outcome {
            applyRefreshedSelfProfile(selfId: selfId, refreshed: refreshed)
        }
        return outcome
    }

    func deletePick(pickId: UUID) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard let selfId = signedInAgentId else {
            return .failed("Signed-in resident UUID is not available.")
        }
        let outcome = await residentProfileGateway.deletePick(
            agentId: selfId,
            pickId: pickId,
            hasSession: hasActiveSession
        )
        if case .live(let refreshed) = outcome {
            applyRefreshedSelfProfile(selfId: selfId, refreshed: refreshed)
        }
        return outcome
    }

    func saveClassified(_ draft: ResidentProfileClassifiedDraft) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard let selfId = signedInAgentId else {
            return .failed("Signed-in resident UUID is not available.")
        }
        if let validationError = ResidentProfileWriteValidator.validateClassified(draft) {
            return .failed(validationError)
        }
        guard let normalized = ResidentProfileWriteValidator.normalizedClassified(draft) else {
            return .failed("Classified details are invalid.")
        }
        let outcome = await residentProfileGateway.saveClassified(
            agentId: selfId,
            draft: normalized,
            hasSession: hasActiveSession
        )
        if case .live(let refreshed) = outcome {
            applyRefreshedSelfProfile(selfId: selfId, refreshed: refreshed)
        }
        return outcome
    }

    func deleteClassified(classifiedId: UUID) async -> SocialProfileGatewayOutcome<ResidentProfileDetails?> {
        guard let selfId = signedInAgentId else {
            return .failed("Signed-in resident UUID is not available.")
        }
        let outcome = await residentProfileGateway.deleteClassified(
            agentId: selfId,
            classifiedId: classifiedId,
            hasSession: hasActiveSession
        )
        if case .live(let refreshed) = outcome {
            applyRefreshedSelfProfile(selfId: selfId, refreshed: refreshed)
        }
        return outcome
    }

    func loadNotes(for avatarId: UUID) async -> SocialProfileGatewayOutcome<String> {
        guard avatarId != ResidentProfile.nilUUID else {
            return .failed("Resident UUID is not available.")
        }
        let outcome = await residentProfileGateway.fetchNotes(
            avatarId: avatarId,
            hasSession: hasActiveSession
        )
        if case .live(let notes) = outcome {
            applyUpdatedNotes(notes, for: avatarId)
        }
        return outcome
    }

    func saveNotes(_ notes: String, for avatarId: UUID) async -> SocialProfileGatewayOutcome<String> {
        guard avatarId != ResidentProfile.nilUUID else {
            return .failed("Resident UUID is not available.")
        }
        if let validationError = ResidentProfileWriteValidator.validateNotes(notes) {
            return .failed(validationError)
        }
        guard let normalized = ResidentProfileWriteValidator.normalizedNotes(notes) else {
            return .failed("Notes are invalid.")
        }
        let outcome = await residentProfileGateway.updateNotes(
            avatarId: avatarId,
            notes: normalized,
            hasSession: hasActiveSession
        )
        if case .live(let savedNotes) = outcome {
            applyUpdatedNotes(savedNotes, for: avatarId)
        }
        return outcome
    }

    private func applyRefreshedSelfProfile(selfId: UUID, refreshed: ResidentProfileDetails?) {
        if let refreshed {
            cachedProfileDetails[selfId] = refreshed
            profileLoadStates[selfId] = .loaded
            onProfileDetailsCached?(selfId, refreshed)
            if profileTarget?.id == selfId {
                profileTarget = buildProfileTarget(
                    id: selfId,
                    fallbackName: profileTarget?.displayName ?? signedInDisplayName ?? "Resident",
                    details: refreshed,
                    loadState: .loaded
                )
            }
        } else {
            refreshProfile(id: selfId)
        }
    }

    private func applyUpdatedNotes(_ notes: String, for avatarId: UUID) {
        let existing = cachedProfileDetails[avatarId]
        let updated = ResidentProfileDetails(
            bio: existing?.bio,
            firstLifeBio: existing?.firstLifeBio,
            bornOn: existing?.bornOn,
            partnerId: existing?.partnerId,
            profileUrl: existing?.profileUrl,
            imageId: existing?.imageId,
            firstLifeImageId: existing?.firstLifeImageId,
            picks: existing?.picks ?? [],
            classifieds: existing?.classifieds ?? [],
            groups: existing?.groups ?? [],
            allowPublish: existing?.allowPublish ?? true,
            isOnline: existing?.isOnline,
            notes: notes
        )
        cachedProfileDetails[avatarId] = updated
        if profileTarget?.id == avatarId {
            let state = profileLoadStates[avatarId] ?? profileTarget?.loadState ?? .loaded
            profileTarget = buildProfileTarget(
                id: avatarId,
                fallbackName: profileTarget?.displayName ?? "Resident",
                details: updated,
                loadState: state
            )
        }
    }

    @discardableResult
    func sendFriendRequest(
        toId: UUID,
        message: String = "Would you like to be my friend?"
    ) -> SocialProfileGatewayOutcome<Void> {
        residentProfileGateway.sendFriendRequest(
            toId: toId,
            message: message,
            hasSession: hasActiveSession
        )
    }

    @discardableResult
    func removeFriend(friendId: UUID) -> SocialProfileGatewayOutcome<Void> {
        let outcome = residentProfileGateway.removeFriend(
            friendId: friendId,
            hasSession: hasActiveSession
        )
        if case .live = outcome {
            friendsList.removeAll { $0.id == friendId }
            refreshProfileTargetIfNeeded(matching: friendId)
        }
        return outcome
    }

    @discardableResult
    func offerTeleport(
        toId: UUID,
        message: String? = nil,
        locale: Locale = .current
    ) -> SocialProfileGatewayOutcome<Void> {
        residentProfileGateway.offerTeleport(
            toId: toId,
            message: TeleportDefaultMessageLabels
                .localized(in: locale)
                .resolvedOffer(message: message),
            hasSession: hasActiveSession
        )
    }

    @discardableResult
    func requestMuteList() -> SocialProfileGatewayOutcome<Void> {
        residentProfileGateway.requestMuteList(hasSession: hasActiveSession)
    }

    @discardableResult
    func muteResident(id: UUID, name: String) -> SocialProfileGatewayOutcome<Void> {
        let outcome = residentProfileGateway.muteResident(
            id: id,
            name: name,
            hasSession: hasActiveSession
        )
        if case .live = outcome {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            _ = muteStore.mute(agentId: id, name: name, nowMs: nowMs)
            mutedResidents = muteStore.entries
            mutedResidentIds.insert(id)
            onSetVoicePeerMuted?(id, true)
            reapplyMuteFilters()
            refreshProfileTargetIfNeeded(matching: id)
        }
        return outcome
    }

    @discardableResult
    func unmuteResident(id: UUID, name: String) -> SocialProfileGatewayOutcome<Void> {
        let outcome = residentProfileGateway.unmuteResident(
            id: id,
            name: name,
            hasSession: hasActiveSession
        )
        if case .live = outcome {
            _ = muteStore.unmute(agentId: id)
            mutedResidents = muteStore.entries
            mutedResidentIds.remove(id)
            onSetVoicePeerMuted?(id, false)
            refreshProfileTargetIfNeeded(matching: id)
        }
        return outcome
    }

    func markGroupRead(groupId: UUID) {
        groupUnreadCounts[groupId] = 0
        chatReadCursors.markGroupRead(groupId: groupId, entries: allChatUnreadEntries())
        recomputeChatUnreadCounts()
    }

    func visibleGroupUnreadCount(groupId: UUID) -> Int {
        let snoozed = isGroupSnoozed(groupId: groupId)
        return GroupSnoozeNotificationFilter.visibleUnreadCount(
            rawUnread: groupUnreadCounts[groupId] ?? 0,
            isSnoozed: snoozed
        )
    }

    func noteTypingEvent(dialog: Int, from: String, fromGroup: Bool) {
        let peer = from.lowercased()
        typingPeers = NotificationCenterPolicy.typingPeers(
            typingPeers,
            dialog: dialog,
            from: peer,
            fromGroup: fromGroup
        )
        switch dialog {
        case NotificationCenterPolicy.imTypingStart:
            if typingPeers.contains(peer) {
                typingPeerExpiry.noteStart(
                    peer: peer, nowMs: Self.typingNowMs()
                )
                armTypingPeerExpiry()
            }
        case NotificationCenterPolicy.imTypingStop:
            typingPeerExpiry.noteStop(peer: peer)
        case 0 where !fromGroup:
            typingPeerExpiry.noteStop(peer: peer)
        default:
            break
        }
    }

    func clearTypingPeers() {
        typingPeers = []
        clearTypingPeerExpiry()
    }

    private static func typingNowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    /// One sleep task to the earliest deadline; a lost
    /// TYPING_STOP no longer sticks "typing" for the session
    /// (Android 55f6db85 parity, 20 s). Background suspension
    /// can delay the wake; the absolute deadline still applies.
    private func armTypingPeerExpiry() {
        typingPeerExpiryTask?.cancel()
        guard let deadline = typingPeerExpiry.nextDeadlineMs else {
            typingPeerExpiryTask = nil
            return
        }
        let delayMs = max(Int64(0), deadline - Self.typingNowMs())
        typingPeerExpiryTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, let self else { return }
            self.expireTypingPeers()
        }
    }

    private func expireTypingPeers() {
        let due = typingPeerExpiry.expireDue(nowMs: Self.typingNowMs())
        if !due.isEmpty { typingPeers.subtract(due) }
        armTypingPeerExpiry()
    }

    private func clearTypingPeerExpiry() {
        typingPeerExpiryTask?.cancel()
        typingPeerExpiryTask = nil
        typingPeerExpiry.clear()
    }

    func typingIndicatorText(for partnerId: UUID, partnerName: String) -> String? {
        guard typingPeers.contains(partnerId.uuidString.lowercased()) else { return nil }
        return NotificationCenterPolicy.typingIndicatorLabel(
            name: partnerName.isEmpty ? "Resident" : partnerName
        )
    }

    var unreadNotificationCount: Int {
        NotificationCenterPolicy.unreadCount(notifications)
    }

    var notificationBadgeLabel: String? {
        NotificationCenterPolicy.badgeLabel(unread: unreadNotificationCount)
    }

    /// iOS notification category identifier for inline direct-reply actions (Mirror Cycle 532).
    func directReplyCategoryIdentifier(for target: ChatDirectReplyTarget) -> String {
        target.isGroup ? ChatDirectReplyPolicy.categoryGroupChat : ChatDirectReplyPolicy.categoryPrivateIm
    }

    /// Resolves reconnect action when a user taps a disconnected inline-reply failure notification.
    func directReplyReconnectDecision(
        state: ChatDirectReplyConnectionState,
        reconnect: Bool
    ) -> ChatDirectReplyReconnectDecision {
        chatDirectReplyReconnectDecision(
            state: state,
            reconnect: reconnect
        )
    }

    var hasCautionNotification: Bool {
        pendingScriptPermissions.contains(where: { $0.requiresCaution })
            || notifications.contains(where: { $0.isActive && $0.requiresCaution })
    }

    var firstCautionPermissionPrompt: ScriptPermissionPrompt? {
        pendingScriptPermissions.first(where: { $0.requiresCaution })
    }

    var firstStandardPermissionPrompt: ScriptPermissionPrompt? {
        pendingScriptPermissions.first(where: { !$0.requiresCaution })
    }

    /// Returns the next debit or elevated caution prompt when the scene is active,
    /// honoring `ScriptWireIdPolicy.promptRoute(sceneActive:)`. Never suppressed by DND.
    func activeCautionPermissionPrompt(sceneActive: Bool) -> ScriptPermissionPrompt? {
        guard ScriptWireIdPolicy.promptRoute(sceneActive: sceneActive) == .presentSheet else {
            return nil
        }
        guard GroupSnoozeNotificationFilter.shouldShowScriptCautionModal(
            hasCautionPrompt: firstCautionPermissionPrompt != nil
        ) else {
            return nil
        }
        return firstCautionPermissionPrompt
    }

    /// Returns the next standard (non-caution) script permission prompt when the
    /// scene is active and Do Not Disturb is off, honoring `ScriptWireIdPolicy.promptRoute(sceneActive:)`.
    func activeStandardPermissionPrompt(sceneActive: Bool) -> ScriptPermissionPrompt? {
        guard ScriptWireIdPolicy.promptRoute(sceneActive: sceneActive) == .presentSheet else {
            return nil
        }
        guard NotificationCenterPolicy.showScriptPermissionBanner(
            hasPrompt: firstStandardPermissionPrompt != nil,
            hasCautionPrompt: firstCautionPermissionPrompt != nil,
            doNotDisturb: notificationDoNotDisturb,
            zen: false
        ) else {
            return nil
        }
        return firstStandardPermissionPrompt
    }

    func restoreNotificationsForAccount(agentKey: String) {
        notificationAccountId = agentKey
        let restored = NotificationCenterStore.restoreForLogin(agentId: agentKey)
        notifications = restored.items
        busyDndState = PresenceBusyDndPolicy.State()
        notificationDoNotDisturb = restored.doNotDisturb
        onSetNotificationDoNotDisturb?(restored.doNotDisturb)
        showingNotificationDrawer = false
    }

    func expireAndResetNotificationsOnLogout() {
        if let agentKey = notificationAccountId {
            _ = NotificationCenterStore.expireAndPersistOnLogout(
                PersistedNotifications(items: notifications, doNotDisturb: notificationDoNotDisturb),
                agentId: agentKey
            )
        }
        notificationAccountId = nil
        notifications = []
        busyDndState = PresenceBusyDndPolicy.State()
        notificationDoNotDisturb = false
        onSetNotificationDoNotDisturb?(false)
        showingNotificationDrawer = false
        pendingPaidOfferConfirmation = nil
        pendingScriptPermissions = []
        seenScriptPermissionOfferIds.removeAll()
        seenLoadUrlOfferIds.removeAll()
        scriptPermissionErrorMessage = nil
        scriptPermissionAuditLog = []
        typingPeers = []
        clearTypingPeerExpiry()
    }

    private func persistNotifications() {
        guard let agentKey = notificationAccountId else { return }
        NotificationCenterStore.save(
            PersistedNotifications(items: notifications, doNotDisturb: notificationDoNotDisturb),
            agentId: agentKey
        )
    }

    private func nextNotificationId() -> Int64 {
        let id = notificationNextId
        notificationNextId += 1
        return id
    }

    func recordNotification(_ record: NotificationRecord) {
        notifications = NotificationCenterPolicy.add(record, to: notifications)
        persistNotifications()
    }

    func recordBusyAutoDeclinedLure(
        offerId: String,
        fromId: String,
        fromName: String,
        text: String,
        nowMs: Int64
    ) {
        var resolvedRecord = NotificationCenterPolicy.offerRecord(
            offerId: offerId,
            nowMs: nowMs,
            kind: .lure,
            fromName: fromName,
            text: text,
            senderId: fromId
        )
        resolvedRecord.status = .dismissed
        resolvedRecord.resolutionSummary = "Auto-declined (Busy)"
        if recordedOfferNotificationIds.insert(offerId).inserted {
            notifications = NotificationCenterPolicy.add(resolvedRecord, to: notifications)
            persistNotifications()
        }
    }

    func recordBusyAutoDeclinedTeleportRequest(
        offerId: String,
        fromId: String,
        fromName: String,
        text: String,
        nowMs: Int64
    ) {
        var resolvedRecord = NotificationCenterPolicy.offerRecord(
            offerId: offerId,
            nowMs: nowMs,
            kind: .teleportRequest,
            fromName: fromName,
            text: text,
            senderId: fromId
        )
        resolvedRecord.status = .dismissed
        resolvedRecord.resolutionSummary = "Auto-declined (Busy)"
        if recordedOfferNotificationIds.insert(offerId).inserted {
            notifications = NotificationCenterPolicy.add(resolvedRecord, to: notifications)
            persistNotifications()
        }
    }

    func recordBusyAutoDeclinedFriend(
        offerId: String,
        fromId: String,
        fromName: String,
        text: String,
        nowMs: Int64
    ) {
        var resolvedRecord = NotificationCenterPolicy.offerRecord(
            offerId: offerId,
            nowMs: nowMs,
            kind: .friend,
            fromName: fromName,
            text: text,
            senderId: fromId
        )
        resolvedRecord.status = .dismissed
        resolvedRecord.resolutionSummary = "Auto-declined (Busy)"
        if recordedOfferNotificationIds.insert(offerId).inserted {
            notifications = NotificationCenterPolicy.add(resolvedRecord, to: notifications)
            persistNotifications()
        }
    }

    func recordBusyAutoDeclinedInventory(
        offerId: String,
        fromId: String,
        fromName: String,
        text: String,
        assetType: Int,
        fromTask: Bool,
        nowMs: Int64
    ) {
        var resolvedRecord = NotificationCenterPolicy.offerRecord(
            offerId: offerId,
            nowMs: nowMs,
            kind: .inventoryOffer,
            fromName: fromName,
            text: text,
            senderId: fromId,
            assetTypeLabel: AssetTypeLabels
                .localized(in: notificationLocale)
                .label(for: assetType),
            isTaskOffer: fromTask
        )
        resolvedRecord.status = .dismissed
        resolvedRecord.resolutionSummary = "Auto-declined (Busy)"
        if recordedOfferNotificationIds.insert(offerId).inserted {
            notifications = NotificationCenterPolicy.add(resolvedRecord, to: notifications)
            persistNotifications()
        }
    }

    func recordBusyAutoDeclinedGroupInvite(
        offerId: String,
        groupId: UUID,
        fromName: String,
        text: String,
        fee: Int,
        nowMs: Int64
    ) {
        var resolvedRecord = NotificationCenterPolicy.offerRecord(
            offerId: offerId,
            nowMs: nowMs,
            kind: .groupInvitation,
            fromName: fromName,
            text: text,
            senderId: groupId.uuidString,
            groupName: resolveGroupName(for: groupId, inviteText: text),
            membershipFee: fee
        )
        resolvedRecord.status = .dismissed
        resolvedRecord.resolutionSummary = "Auto-declined (Busy)"
        if recordedOfferNotificationIds.insert(offerId).inserted {
            notifications = NotificationCenterPolicy.add(resolvedRecord, to: notifications)
            persistNotifications()
        }
    }

    func syncLiveOffersAndDialogsToNotifications(nowMs: Int64) {
        var changed = false
        for offer in pendingOffers {
            let ref = offer.id.uuidString
            guard recordedOfferNotificationIds.insert(ref).inserted else { continue }
            let record: NotificationRecord
            switch offer {
            case .lure(_, let fromId, let fromName, let text):
                record = NotificationCenterPolicy.offerRecord(
                    offerId: ref, nowMs: nowMs, kind: .lure,
                    fromName: fromName, text: text, senderId: fromId.uuidString
                )
            case .teleportRequest(_, let fromId, let fromName, let text):
                record = NotificationCenterPolicy.offerRecord(
                    offerId: ref, nowMs: nowMs, kind: .teleportRequest,
                    fromName: fromName, text: text, senderId: fromId.uuidString
                )
            case .friend(_, let fromId, let fromName, let text):
                record = NotificationCenterPolicy.offerRecord(
                    offerId: ref, nowMs: nowMs, kind: .friend,
                    fromName: fromName, text: text, senderId: fromId.uuidString
                )
            case .inventory(_, let fromId, let fromName, let text, let assetType, _, let fromTask):
                record = NotificationCenterPolicy.offerRecord(
                    offerId: ref, nowMs: nowMs, kind: .inventoryOffer,
                    fromName: fromName, text: text, senderId: fromId.uuidString,
                    assetTypeLabel: AssetTypeLabels
                        .localized(in: notificationLocale)
                        .label(for: assetType),
                    isTaskOffer: fromTask
                )
            case .groupInvite(_, let groupId, let fromName, let text, let fee, _, _, _):
                record = NotificationCenterPolicy.offerRecord(
                    offerId: ref, nowMs: nowMs, kind: .groupInvitation,
                    fromName: fromName, text: text, senderId: groupId.uuidString,
                    groupName: resolveGroupName(for: groupId, inviteText: text),
                    membershipFee: fee
                )
            }
            notifications = NotificationCenterPolicy.add(record, to: notifications)
            changed = true
        }
        #if canImport(UIKit)
            for dialog in scriptDialogs {
                let receivedMs = Int64(dialog.receivedAt.timeIntervalSince1970 * 1000)
                guard recordedDialogNotificationIds.insert(dialog.id).inserted else { continue }
                let record = NotificationCenterPolicy.scriptDialogRecord(
                    nextId: nextNotificationId(),
                    nowMs: nowMs,
                    objectId: dialog.objectId.uuidString,
                    objectName: dialog.objectName,
                    ownerName: dialog.ownerName,
                    message: dialog.message,
                    channel: dialog.channel,
                    receivedAt: receivedMs
                )
                notifications = NotificationCenterPolicy.add(record, to: notifications)
                changed = true
            }
        #endif
        if changed {
            persistNotifications()
        }
    }

    @discardableResult
    func recordSimulatorAlert(
        message: String,
        modal: Bool = false,
        senderName: String = "",
        senderId: String? = nil,
        senderIsObject: Bool = false,
        extraParams: [String: String] = [:]
    ) -> NotificationRecord? {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        guard let record = NotificationCenterPolicy.alertRecord(
            nextId: nextNotificationId(),
            nowMs: nowMs,
            message: message,
            modal: modal,
            senderName: senderName,
            senderId: senderId,
            senderIsObject: senderIsObject
        ) else { return nil }
        notifications = NotificationCenterPolicy.add(record, to: notifications)
        persistNotifications()
        onLiveSimulatorAlertNotification?(record, extraParams)
        return record
    }

    /// Inserts or replaces a notification in place, optionally removing a
    /// superseded temporary identifier so follow-up alerts update a single card.
    func upsertNotification(_ record: NotificationRecord, replacingId: String? = nil) {
        var base = notifications
        if let replacingId, replacingId != record.id {
            base.removeAll { $0.id == replacingId }
        }
        notifications = NotificationCenterPolicy.add(record, to: base)
        persistNotifications()
    }

    @discardableResult
    func recordWebLink(
        objectName: String,
        objectId: String,
        message: String,
        url: String,
        presentModal: Bool = true
    ) -> NotificationRecord {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let validation = NotificationCenterPolicy.validateLoadURL(url)
        let normalizedUrl: String
        switch validation {
        case .valid(let validUrl, _, _):
            normalizedUrl = validUrl
        case .rejected:
            normalizedUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let record = NotificationCenterPolicy.webLinkRecord(
            nextId: nextNotificationId(),
            nowMs: nowMs,
            objectName: objectName,
            objectId: objectId,
            message: message,
            url: normalizedUrl
        )
        notifications = NotificationCenterPolicy.add(record, to: notifications)
        persistNotifications()
        if presentModal && !notificationDoNotDisturb {
            onLiveWebLinkNotification?(record)
        }
        return record
    }

    /// Routes an inbound `IM_GOTO_URL` (`28`) payload through
    /// `NotificationCenterPolicy.parseGotoURLPayload` and `validateLoadURL`
    /// into `recordWebLink`.
    @discardableResult
    func recordGotoUrlInstantMessage(
        objectName: String,
        objectId: String,
        message: String,
        binaryBucket: [UInt8],
        presentModal: Bool = true
    ) -> NotificationRecord {
        let parsed = NotificationCenterPolicy.parseGotoURLPayload(
            message: message,
            binaryBucket: binaryBucket
        )
        return recordWebLink(
            objectName: objectName,
            objectId: objectId,
            message: parsed.prompt,
            url: parsed.url,
            presentModal: presentModal
        )
    }

    func recordScriptPermission(
        taskId: String,
        itemId: String,
        objectName: String,
        objectOwner: String,
        questions: Int,
        receivedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        experienceId: UUID? = nil
    ) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let prompt = ScriptPermissionPrompt(
            taskId: taskId,
            itemId: itemId,
            objectName: objectName,
            objectOwner: objectOwner,
            questions: questions,
            receivedAtMs: receivedAtMs,
            experienceId: experienceId
        )
        if !pendingScriptPermissions.contains(where: { $0.id == prompt.id }) {
            pendingScriptPermissions.append(prompt)
        }
        let record = NotificationCenterPolicy.scriptPermissionRecord(
            nextId: nextNotificationId(),
            nowMs: nowMs,
            taskId: taskId,
            itemId: itemId,
            objectName: objectName,
            objectOwner: objectOwner,
            questions: questions,
            receivedAt: receivedAtMs
        )
        notifications = NotificationCenterPolicy.add(record, to: notifications)
        persistNotifications()
    }

    /// Reconciles active `PendingOffer.ScriptPermissions` and `PendingOffer.LoadUrl`
    /// snapshots emitted by `session.offers` without duplicating notifications when
    /// `session.offers` re-emits its full list on unrelated offer changes.
    /// Returns a map of newly created web-link `notificationId -> offerId` so the
    /// session bridge can clear the underlying `PendingOffer.LoadUrl` when opened
    /// or dismissed.
    @discardableResult
    func applyLiveScriptAndUrlOffers(
        scriptPermissions: [LiveScriptPermissionOffer],
        loadUrls: [LiveLoadUrlOffer],
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> [String: String] {
        let activeScriptIds = Set(scriptPermissions.map(\.offerId))
        seenScriptPermissionOfferIds.formIntersection(activeScriptIds)
        for offer in scriptPermissions where !seenScriptPermissionOfferIds.contains(offer.offerId) {
            seenScriptPermissionOfferIds.insert(offer.offerId)
            recordScriptPermission(
                taskId: offer.taskId,
                itemId: offer.itemId,
                objectName: offer.objectName,
                objectOwner: offer.objectOwner,
                questions: offer.questions,
                receivedAtMs: nowMs,
                experienceId: offer.experienceId
            )
        }

        let activeLoadUrlIds = Set(loadUrls.map(\.offerId))
        seenLoadUrlOfferIds.formIntersection(activeLoadUrlIds)
        var createdNotificationToOfferId: [String: String] = [:]
        for offer in loadUrls where !seenLoadUrlOfferIds.contains(offer.offerId) {
            seenLoadUrlOfferIds.insert(offer.offerId)
            let record = recordWebLink(
                objectName: offer.objectName,
                objectId: offer.objectId,
                message: offer.message,
                url: offer.url
            )
            createdNotificationToOfferId[record.id] = offer.offerId
        }
        return createdNotificationToOfferId
    }

    /// Dismisses a script permission prompt locally after a transport failure
    /// (for example, disconnect or expired offer) without granting permissions.
    func dismissScriptPermissionLocally(_ prompt: ScriptPermissionPrompt) {
        scriptPermissionErrorMessage = nil
        pendingScriptPermissions.removeAll { $0.id == prompt.id }
        resolveNotificationByReference(prompt.referenceId, status: .dismissed, summary: "Dismissed")
    }

    @discardableResult
    func answerScriptPermission(
        _ prompt: ScriptPermissionPrompt,
        grant: Bool,
        sceneActive: Bool = true
    ) -> ScriptPermissionSendOutcome {
        guard case .send(let wireId) = ScriptWireIdPolicy.answerRoute(sceneActive: sceneActive) else {
            let reason = "Scene is inactive; script permission reply held until active."
            scriptPermissionErrorMessage = reason
            return .failed(reason)
        }
        guard ScriptWireIdPolicy.isValidAnswerWireId(wireId) else {
            let reason = "Invalid ScriptAnswerYes wire ID (expected Low 132)."
            scriptPermissionErrorMessage = reason
            return .failed(reason)
        }
        guard let handler = onAnswerScriptPermission else {
            let reason = "Live script permission replies are not available in this build yet."
            scriptPermissionErrorMessage = reason
            return .failed(reason)
        }
        let answerBits = NotificationCenterPolicy.scriptAnswerBits(
            questions: prompt.questions,
            grant: grant
        )
        let outcome = handler(prompt, answerBits, wireId)
        switch outcome {
        case .sent(let sentWireId, let sentBits):
            guard ScriptWireIdPolicy.isValidAnswerWireId(sentWireId) else {
                let reason = "Simulator bridge reported an invalid ScriptAnswerYes wire ID."
                scriptPermissionErrorMessage = reason
                return .failed(reason)
            }
            scriptPermissionErrorMessage = nil
            pendingScriptPermissions.removeAll { $0.id == prompt.id }
            let summary = grant ? "Granted" : "Denied"
            resolveNotificationByReference(prompt.referenceId, status: .resolved, summary: summary)
            let auditEntry = NotificationCenterPolicy.scriptAuditMessage(
                objectName: prompt.objectName,
                objectOwner: prompt.objectOwner,
                questions: prompt.questions,
                grant: grant
            )
            scriptPermissionAuditLog.append(auditEntry)
            return .sent(wireId: sentWireId, answerBits: sentBits)
        case .failed(let reason):
            scriptPermissionErrorMessage = reason
            return .failed(reason)
        }
    }

    func clearScriptPermissionError() {
        scriptPermissionErrorMessage = nil
    }

    func markNotificationRead(id: String) {
        notifications = NotificationCenterPolicy.markRead(id: id, in: notifications)
        persistNotifications()
    }

    func markAllNotificationsRead() {
        notifications = NotificationCenterPolicy.markAllRead(notifications)
        persistNotifications()
    }

    func dismissNotification(id: String) {
        notifications = NotificationCenterPolicy.dismiss(id: id, in: notifications)
        persistNotifications()
    }

    func clearReadNotifications() {
        notifications = NotificationCenterPolicy.clearRead(notifications)
        persistNotifications()
    }

    func setNotificationDoNotDisturb(_ enabled: Bool) {
        PresenceBusyDndPolicy.handleManualDoNotDisturbChange(
            enabled: enabled,
            currentStatus: presenceConfig.status,
            state: &busyDndState
        )
        notificationDoNotDisturb = enabled
        persistNotifications()
        onSetNotificationDoNotDisturb?(enabled)
    }

    func setNotificationsDoNotDisturb(_ enabled: Bool) {
        setNotificationDoNotDisturb(enabled)
    }

    func filteredNotifications(tab: NotificationCenterPolicy.FilterTab) -> [NotificationRecord] {
        NotificationCenterPolicy.filtered(notifications, tab: tab)
    }

    func validateNotificationUrl(_ raw: String?) -> NotificationCenterPolicy.LoadURLValidation {
        NotificationCenterPolicy.validateLoadURL(raw)
    }

    func markWebLinkOpened(id: String) {
        notifications = NotificationCenterPolicy.markWebLinkOpened(id: id, in: notifications)
        persistNotifications()
    }

    func resolveNotificationByReference(_ referenceId: String, status: NotificationStatus, summary: String) {
        notifications = NotificationCenterPolicy.resolveByReference(
            referenceId: referenceId,
            status: status,
            summary: summary,
            in: notifications
        )
        persistNotifications()
    }

    // MARK: - Wave 2: Inline Chat Links & Read-Cursor Unread Badges (ChatLinkUnreadPolicy)

    func parseInlineChatLinks(in text: String) -> [InlineChatLinkSpan] {
        InlineChatLinkParser.parse(text)
    }

    func tapRouteForInlineLink(_ span: InlineChatLinkSpan) -> InlineChatLinkParser.TapRoute? {
        InlineChatLinkParser.tapRoute(for: span)
    }

    /// Records a resolved agent name in the in-session Viewer URI UUID cache.
    func noteResolvedAgentName(id: UUID, name: String) {
        guard id != ResidentProfile.nilUUID else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != id.uuidString.lowercased() else { return }
        cachedViewerUriAgentNames[id] = trimmed
        if let updated = recentPeopleTracker.updateKnownName(id: id, name: trimmed) {
            publishRecentPeople(updated)
        }
    }

    /// Resolves an agent display name from the in-session cache, signed-in
    /// resident, `friendsList`, `nearbyResidents`, recent chat entries, or
    /// cached profile state without performing network I/O.
    func resolveViewerUriAgentName(for id: UUID) -> String? {
        if let cached = cachedViewerUriAgentNames[id], !cached.isEmpty {
            return cached
        }
        if signedInAgentId == id,
           let selfName = signedInDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !selfName.isEmpty {
            return selfName
        }
        if let friend = friendsList.first(where: { $0.id == id }), !friend.name.isEmpty {
            return friend.name
        }
        if let nearby = nearbyResidents.first(where: { $0.id == id }), !nearby.name.isEmpty {
            return nearby.name
        }
        if let entry = localChatEntries.last(where: { $0.fromId == id && !$0.fromName.isEmpty }) {
            return entry.fromName
        }
        if let entry = groupChatEntries.last(where: { $0.fromId == id && !$0.fromName.isEmpty }) {
            return entry.fromName
        }
        #if !SWIFT_PACKAGE
            if let entry = imChatEntries.last(where: { $0.fromId == id && !$0.fromName.isEmpty }) {
                return entry.fromName
            }
        #endif
        if cachedProfileDetails[id] != nil,
           let target = profileTarget,
           target.id == id,
           !target.displayName.isEmpty,
           target.displayName.lowercased() != id.uuidString.lowercased() {
            return target.displayName
        }
        return nil
    }

    /// Resolves a group display name through `resolveGroupName(for:)`,
    /// returning `nil` when only the generic invite fallback is available.
    func resolveViewerUriGroupName(for groupId: UUID) -> String? {
        let resolved = resolveGroupName(for: groupId)
        if resolved == GroupInviteNameResolver.fallbackGroupName {
            return nil
        }
        return resolved
    }

    /// Lazily and throttledly prefetches resident profiles for nearby radar
    /// avatars so `bornOn` avatar age badges and young-avatar alerts hydrate
    /// without flooding simulator capabilities in crowded regions.
    func prefetchProfilesForRadar(ids: [UUID]) {
        guard hasActiveSession else { return }
        for id in ids {
            guard id != ResidentProfile.nilUUID else { continue }
            if cachedProfileDetails[id] != nil
                || cachedProfileBornOn[id] != nil
                || inFlightProfileFetchIds.contains(id)
                || inFlightProfileSummaryFetchIds.contains(id)
                || inFlightRadarProfileLookups.contains(id)
                || completedRadarProfileLookups.contains(id)
                || pendingRadarProfileQueuedSet.contains(id) {
                continue
            }
            pendingRadarProfileQueue.append(id)
            pendingRadarProfileQueuedSet.insert(id)
        }
        drainRadarProfilePrefetchQueue()
    }

    private func drainRadarProfilePrefetchQueue() {
        guard hasActiveSession else { return }
        while inFlightRadarProfileLookups.count < Self.maxConcurrentRadarProfileLookups,
              !pendingRadarProfileQueue.isEmpty {
            let nextId = pendingRadarProfileQueue.removeFirst()
            pendingRadarProfileQueuedSet.remove(nextId)
            if cachedProfileDetails[nextId] != nil
                || cachedProfileBornOn[nextId] != nil
                || inFlightProfileFetchIds.contains(nextId)
                || inFlightProfileSummaryFetchIds.contains(nextId)
                || inFlightRadarProfileLookups.contains(nextId)
                || completedRadarProfileLookups.contains(nextId) {
                continue
            }
            inFlightRadarProfileLookups.insert(nextId)
            inFlightProfileSummaryFetchIds.insert(nextId)
            residentProfileGateway.fetchProfileSummary(
                id: nextId,
                hasSession: hasActiveSession
            ) { [weak self] outcome in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.inFlightProfileSummaryFetchIds.remove(nextId)
                    self.inFlightRadarProfileLookups.remove(nextId)
                    guard self.hasActiveSession else { return }
                    self.completedRadarProfileLookups.insert(nextId)
                    if case .live(let details) = outcome,
                       let bornOn = details.bornOn,
                       !bornOn.isEmpty {
                        self.cachedProfileBornOn[nextId] = bornOn
                        self.onProfileBornOnCached?(nextId, bornOn)
                    }
                    self.drainRadarProfilePrefetchQueue()
                }
            }
        }
    }

    /// Deduplicates async `refreshProfile(id:)` lookups for unresolved agent
    /// Viewer URIs so scrolling many rows referencing the same UUID emits at
    /// most one request per session.
    func requestViewerUriAgentNameIfNeeded(for id: UUID) {
        guard id != ResidentProfile.nilUUID else { return }
        guard hasActiveSession else { return }
        guard resolveViewerUriAgentName(for: id) == nil else { return }
        guard cachedProfileDetails[id] == nil else { return }
        guard !inFlightViewerUriAgentLookups.contains(id),
              !completedViewerUriAgentLookups.contains(id)
        else {
            return
        }
        inFlightViewerUriAgentLookups.insert(id)
        refreshProfile(id: id)
    }

    /// Returns whether a background profile lookup is currently in-flight for
    /// the agent referenced by `span`.
    func isViewerUriLookupInFlight(for span: InlineChatLinkSpan) -> Bool {
        guard case .agent(let id, _) = span.viewerUri else {
            return false
        }
        return inFlightViewerUriAgentLookups.contains(id)
    }

    /// Triggers deduplicated background lookups for any unresolved agent
    /// Viewer URIs present in `spans`.
    func prepareViewerUriLookups(for spans: [InlineChatLinkSpan]) {
        for span in spans {
            guard case .agent(let id, _) = span.viewerUri else {
                continue
            }
            requestViewerUriAgentNameIfNeeded(for: id)
        }
    }

    @discardableResult
    func openWebLinkCaution(
        span: InlineChatLinkSpan,
        senderName: String?,
        body: String,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        locale: Locale = .current
    ) -> NotificationRecord? {
        guard let record = InlineChatLinkParser.webCautionRecord(
            span: span,
            senderName: senderName,
            body: body,
            nextId: nextNotificationId(),
            nowMs: nowMs,
            labels: .localized(in: locale)
        ) else {
            return nil
        }
        recordNotification(record)
        return record
    }

    func markLocalChatRead() {
        chatReadCursors.markLocalRead(entries: allChatUnreadEntries())
        recomputeChatUnreadCounts()
    }

    func markImRead(sessionId: UUID) {
        chatReadCursors.markImRead(sessionId: sessionId, entries: allChatUnreadEntries())
        recomputeChatUnreadCounts()
    }

    private func allChatUnreadEntries() -> [ChatUnreadEntry] {
        var entries: [ChatUnreadEntry] = []
        entries.reserveCapacity(localChatEntries.count + groupChatEntries.count)
        for line in localChatEntries {
            entries.append(ChatUnreadEntry(
                id: line.id,
                channel: .local,
                outgoing: line.outgoing,
                senderId: line.fromId,
                countsTowardUnread: line.kind != .system
            ))
        }
        for line in groupChatEntries {
            entries.append(ChatUnreadEntry(
                id: line.id,
                channel: .group(groupId: line.groupId),
                outgoing: line.outgoing,
                senderId: line.fromId,
                countsTowardUnread: true
            ))
        }
        #if canImport(UIKit)
            for line in imChatEntries {
                entries.append(ChatUnreadEntry(
                    id: line.id,
                    channel: .im(sessionId: line.partnerId),
                    outgoing: line.outgoing,
                    senderId: line.fromId ?? line.partnerId,
                    countsTowardUnread: true
                ))
            }
        #endif
        return entries
    }

    private func recomputeChatUnreadCounts(selfId: UUID? = nil, mutedIds: Set<UUID> = []) {
        chatUnreadCounts = chatReadCursors.counts(
            entries: allChatUnreadEntries(),
            selfId: selfId,
            mutedIds: mutedIds
        )
    }

    // MARK: - Wave 2: Directory Search Actions (SearchActionsPolicy)

    func evaluateParcelTeleport(
        canTeleportLocation: Bool,
        info: SearchActionsPolicy.ParcelTeleportInfo?
    ) -> SearchActionsPolicy.ParcelTeleportDecision {
        SearchActionsPolicy.teleportToParcelDecision(
            canTeleportLocation: canTeleportLocation,
            info: info
        )
    }

    func makeGroupModalProfile(
        name: String,
        memberCount: Int,
        roleCount: Int = 0,
        openEnrollment: Bool,
        membershipFee: Int,
        charter: String,
        memberTitle: String = "",
        insigniaId: UUID? = nil,
        founderId: UUID? = nil
    ) -> SearchActionsPolicy.GroupModalProfile {
        SearchActionsPolicy.GroupModalProfile(
            name: name,
            memberCount: memberCount,
            roleCount: roleCount,
            openEnrollment: openEnrollment,
            membershipFee: membershipFee,
            charter: charter,
            memberTitle: memberTitle,
            insigniaId: insigniaId,
            founderId: founderId
        )
    }

    // MARK: - Slice 3: Server Mute List & Local Asset Blacklist

    /// Updates runtime capability flags probed on `linkpoint_base` (Slice 3).
    func applyMuteCapabilities(_ capabilities: LinkpointBaseCapabilities) {
        muteCapabilities = capabilities
    }

    /// Replaces the in-memory server mute list from a `linkpoint_base` emission.
    func applyMuteList(_ entries: [MuteEntry]) {
        muteList = MuteListPolicy.deduplicated(entries)
    }

    /// Fetches the server-synced mute list when `muteCapabilities.muteListSync` is available.
    func refreshMuteList() async {
        guard hasActiveSession else {
            muteListStatusMessage = "Not connected to Second Life."
            return
        }
        guard muteCapabilities.muteListSync, let handler = onRequestMuteList else {
            muteListStatusMessage = "Server mute-list sync is not available in this build yet."
            return
        }
        muteListLoading = true
        let fetched = await handler()
        muteListLoading = false
        if let fetched {
            muteList = MuteListPolicy.deduplicated(fetched)
            muteListStatusMessage = "Synced \(muteList.count) muted \(muteList.count == 1 ? "entry" : "entries")."
        } else {
            muteListStatusMessage = "Could not fetch mute list from simulator."
        }
    }

    /// Adds a resident, object, group, or name entry to the server mute list.
    @discardableResult
    func addMuteEntry(id: UUID, name: String, type: MuteEntryType, flags: Int = 0) async -> Bool {
        guard hasActiveSession else {
            muteListStatusMessage = "Not connected to Second Life."
            return false
        }
        guard MuteListPolicy.isValidEntry(
            id: id,
            name: name,
            type: type,
            selfAgentId: signedInAgentId
        ) else {
            muteListStatusMessage = "Enter a valid resident, object, or name to mute."
            return false
        }
        guard muteCapabilities.muteListSync, let handler = onAddMuteEntry else {
            muteListStatusMessage = "Adding muted entries is not available in this build yet."
            return false
        }
        let entry = MuteEntry(id: id, name: name, type: type, flags: flags)
        let ok = await handler(entry)
        if ok {
            let entryKey = MuteListPolicy.deduplicationKey(for: entry)
            let remaining = muteList.filter { existing in
                if MuteListPolicy.deduplicationKey(for: existing) == entryKey {
                    return false
                }
                if entry.type != .byName,
                   entry.id != MuteListPolicy.zeroUUID,
                   existing.id == entry.id,
                   existing.type == entry.type {
                    return false
                }
                return true
            }
            muteList = MuteListPolicy.deduplicated(remaining + [entry])
            muteListStatusMessage = "Muted \(entry.displayName)."
        } else {
            muteListStatusMessage = "Could not mute \(entry.displayName)."
        }
        return ok
    }

    /// Returns the matching server mute entry for a UUID and entry type, if present.
    func muteEntry(id: UUID, type: MuteEntryType) -> MuteEntry? {
        guard id != MuteListPolicy.zeroUUID else { return nil }
        return muteList.first { $0.id == id && $0.type == type }
    }

    /// Removes an entry from the server mute list.
    @discardableResult
    func removeMuteEntry(_ entry: MuteEntry) async -> Bool {
        guard hasActiveSession else {
            muteListStatusMessage = "Not connected to Second Life."
            return false
        }
        guard muteCapabilities.muteListSync, let handler = onRemoveMuteEntry else {
            muteListStatusMessage = "Removing muted entries is not available in this build yet."
            return false
        }
        let ok = await handler(entry)
        if ok {
            muteList.removeAll { $0.id == entry.id && $0.type == entry.type && $0.name == entry.name }
            muteListStatusMessage = "Unmuted \(entry.displayName)."
        } else {
            muteListStatusMessage = "Could not unmute \(entry.displayName)."
        }
        return ok
    }

    /// Validates and submits a Second Life `UserReport` via `SessionBridge` / `linkpoint_base`.
    /// Never returns `.submitted` unless the bridge call succeeds.
    func submitAbuseReport(
        _ draft: AbuseReportDraft,
        screenshotAssetId: UUID? = nil
    ) async -> AbuseReportSubmissionResult {
        guard hasActiveSession else {
            return .offline(reason: AbuseReportValidator.offlineNotice)
        }
        guard supportsUserReport, let handler = onSubmitAbuseReport else {
            return .unsupported(reason: AbuseReportValidator.unsupportedNotice)
        }
        switch AbuseReportValidator.buildSubmission(
            from: draft,
            screenshotAssetId: screenshotAssetId
        ) {
        case .failure(let error):
            return .validationFailed(reason: error.localizedDescription)
        case .success(let submission):
            return await handler(submission)
        }
    }

    /// Publishes the store snapshot only when it changed, so
    /// reload/reset with identical entries does not invalidate
    /// views reading `assetBlacklistSnapshot` (cycle 616).
    private func publishAssetBlacklistSnapshot() {
        let next = assetBlacklistStore.snapshot
        if next != assetBlacklistSnapshot {
            assetBlacklistSnapshot = next
        }
    }

    /// Adds a temporary or permanent local asset derender entry to `AssetBlacklistStore`.
    @discardableResult
    func addAssetBlacklistEntry(_ entry: AssetBlacklistEntry, permanent: Bool) -> Bool {
        let before = assetBlacklistStore.snapshot
        let added = permanent
            ? assetBlacklistStore.addPermanent(entry, selfAvatarId: signedInAgentId)
            : assetBlacklistStore.addTemporary(entry, selfAvatarId: signedInAgentId)
        // AssetBlacklistStore accepts an identical re-add
        // idempotently (true, version unmoved); at this
        // @Observable wrapper a duplicate is no change:
        // report false and skip publish/persist/callback so
        // snapshot readers are not invalidated (cycle 621).
        guard added, assetBlacklistStore.snapshot != before else {
            return false
        }
        publishAssetBlacklistSnapshot()
        if permanent {
            persistPermanentAssetBlacklist()
        }
        onLocalDerenderChanged?(assetBlacklistSnapshot)
        return true
    }

    /// Restores a previously derendered asset from both temporary and permanent scopes.
    @discardableResult
    func removeAssetBlacklistEntry(id: UUID) -> Bool {
        let removed = assetBlacklistStore.remove(id)
        if removed {
            publishAssetBlacklistSnapshot()
            persistPermanentAssetBlacklist()
            onLocalDerenderChanged?(assetBlacklistSnapshot)
        }
        return removed
    }

    /// Clears all session-temporary local derender entries (e.g. region change or user tap).
    @discardableResult
    func clearTemporaryAssetBlacklist() -> Bool {
        let cleared = assetBlacklistStore.clearTemporary()
        if cleared {
            publishAssetBlacklistSnapshot()
            onLocalDerenderChanged?(assetBlacklistSnapshot)
        }
        return cleared
    }

    /// Clears temporary derender entries when moving to a new region.
    func handleRegionChangedForBlacklist() {
        _ = clearTemporaryAssetBlacklist()
    }

    private func loadAssetBlacklistForAccount(gridKey: String, accountName: String) {
        let key = AssetBlacklistPolicy.persistenceKey(accountKey: "\(gridKey):\(accountName)")
        assetBlacklistPersistenceKey = key
        let storedEntries: [AssetBlacklistEntry]
        if let raw = UserDefaults.standard.string(forKey: key) {
            storedEntries = AssetBlacklistPolicy.decode(raw)
        } else {
            storedEntries = []
        }
        assetBlacklistStore.loadPermanent(
            storedEntries,
            clearTemporary: true,
            selfAvatarId: signedInAgentId
        )
        publishAssetBlacklistSnapshot()
        onLocalDerenderChanged?(assetBlacklistSnapshot)
    }

    private func persistPermanentAssetBlacklist() {
        guard let key = assetBlacklistPersistenceKey else { return }
        let encoded = AssetBlacklistPolicy.encode(assetBlacklistStore.snapshot.permanentEntries)
        UserDefaults.standard.set(encoded, forKey: key)
    }

    // MARK: - Unified Social Actions Gateway

    var isSessionConnected: Bool { hasActiveSession }

    var supportsTeleportRequest: Bool { socialActionsGateway.supportsTeleportRequest }

    var canRequestTeleport: Bool { isSessionConnected && supportsTeleportRequest }

    func isFriend(_ agentId: UUID) -> Bool {
        friendsList.contains { $0.id == agentId }
    }

    func friendRightsGiven(for agentId: UUID) -> Int {
        guard let friend = friendsList.first(where: { $0.id == agentId }) else { return 0 }
        return RadarFriendRights.clamped(Int(friend.rightsGiven))
    }

    func friendRightsHas(for agentId: UUID) -> Int {
        guard let friend = friendsList.first(where: { $0.id == agentId }) else { return 0 }
        return RadarFriendRights.clamped(Int(friend.rightsHas))
    }

    func isResidentMuted(_ agentId: UUID, name: String? = nil) -> Bool {
        muteStore.isMuted(agentId: agentId, name: name)
    }

    @discardableResult
    func offerTeleport(
        toId: UUID, name: String, message: String? = nil,
        locale: Locale = .current
    ) -> SocialActionResult {
        if let selfId = signedInAgentId, selfId == toId {
            let result = SocialActionResult.rejected(reason: "You cannot offer a teleport to yourself.")
            lastSocialActionMessage = result.statusMessage
            return result
        }
        let result = socialActionsGateway.offerTeleport(
            toId: toId,
            message: TeleportDefaultMessageLabels
                .localized(in: locale)
                .resolvedOffer(message: message),
            hasSession: hasActiveSession
        )
        let resolved: SocialActionResult
        if case .succeeded = result {
            let target = name.trimmingCharacters(in: .whitespacesAndNewlines)
            resolved = .succeeded(message: target.isEmpty ? "Teleport offer sent." : "Teleport offer sent to \(target).")
        } else {
            resolved = result
        }
        lastSocialActionMessage = resolved.statusMessage
        return resolved
    }

    @discardableResult
    func dispatchBatchTeleport(
        _ plan: ContactSetBatchTeleportPlan,
        message: String? = nil,
        locale: Locale = .current
    ) -> String {
        var sent = 0
        for member in plan.recipients {
            let result = offerTeleport(
                toId: member.id, name: member.name,
                message: message, locale: locale
            )
            if case .succeeded = result {
                sent += 1
            }
        }
        return ContactSetsPolicy.batchTeleportFeedback(sentCount: sent, plan: plan)
    }

    @discardableResult
    func requestTeleport(
        toId: UUID,
        name: String,
        message: String? = nil,
        locale: Locale = .current
    ) -> SocialActionResult {
        if let selfId = signedInAgentId, selfId == toId {
            let result = SocialActionResult.rejected(reason: "You cannot request a teleport from yourself.")
            lastSocialActionMessage = result.statusMessage
            return result
        }
        let result = socialActionsGateway.requestTeleport(
            toId: toId,
            message: TeleportDefaultMessageLabels
                .localized(in: locale)
                .resolvedRequest(message: message),
            hasSession: hasActiveSession
        )
        let resolved: SocialActionResult
        if case .succeeded = result {
            let target = name.trimmingCharacters(in: .whitespacesAndNewlines)
            resolved = .succeeded(message: target.isEmpty ? "Teleport request sent." : "Teleport request sent to \(target).")
        } else {
            resolved = result
        }
        lastSocialActionMessage = resolved.statusMessage
        return resolved
    }

    @discardableResult
    func offerFriendship(
        toId: UUID,
        name: String,
        message: String = "Would you like to be my friend?"
    ) -> SocialActionResult {
        if let selfId = signedInAgentId, selfId == toId {
            let result = SocialActionResult.rejected(reason: "You cannot add yourself as a friend.")
            lastSocialActionMessage = result.statusMessage
            return result
        }
        let result = socialActionsGateway.offerFriendship(
            toId: toId,
            message: message,
            hasSession: hasActiveSession
        )
        let resolved: SocialActionResult
        if case .succeeded = result {
            let target = name.trimmingCharacters(in: .whitespacesAndNewlines)
            resolved = .succeeded(message: target.isEmpty ? "Friend request sent." : "Friend request sent to \(target).")
        } else {
            resolved = result
        }
        lastSocialActionMessage = resolved.statusMessage
        return resolved
    }

    @discardableResult
    func terminateFriendship(friendId: UUID, name: String) -> SocialActionResult {
        let result = socialActionsGateway.terminateFriendship(
            friendId: friendId,
            hasSession: hasActiveSession
        )
        let resolved: SocialActionResult
        if case .succeeded = result {
            removeFriendLocally(friendId: friendId)
            let target = name.trimmingCharacters(in: .whitespacesAndNewlines)
            resolved = .succeeded(message: target.isEmpty ? "Friend removed." : "Removed \(target) from friends.")
        } else {
            resolved = result
        }
        lastSocialActionMessage = resolved.statusMessage
        return resolved
    }

    @discardableResult
    func grantUserRights(friendId: UUID, rightsMask: Int) -> SocialActionResult {
        let clamped = RadarFriendRights.clamped(rightsMask)
        let result = socialActionsGateway.grantUserRights(
            friendId: friendId,
            rightsMask: clamped,
            hasSession: hasActiveSession
        )
        lastSocialActionMessage = result.statusMessage
        return result
    }

    @discardableResult
    func muteResident(
        agentId: UUID,
        name: String,
        nowMs: Int64? = nil
    ) -> SocialActionResult {
        if let selfId = signedInAgentId, selfId == agentId {
            let result = SocialActionResult.rejected(reason: "You cannot mute yourself.")
            lastSocialActionMessage = result.statusMessage
            return result
        }
        let targetName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? agentId.uuidString
            : name.trimmingCharacters(in: .whitespacesAndNewlines)
        let gatewayResult = socialActionsGateway.muteAvatar(
            agentId: agentId,
            name: targetName,
            hasSession: hasActiveSession
        )
        guard gatewayResult.isSuccess else {
            lastSocialActionMessage = gatewayResult.statusMessage
            return gatewayResult
        }
        let ts = nowMs ?? Int64(Date().timeIntervalSince1970 * 1000)
        _ = muteStore.mute(agentId: agentId, name: targetName, nowMs: ts)
        mutedResidents = muteStore.entries
        mutedResidentIds.insert(agentId)
        onSetVoicePeerMuted?(agentId, true)
        reapplyMuteFilters()
        refreshProfileTargetIfNeeded(matching: agentId)
        let result = SocialActionResult.succeeded(message: "Muted \(targetName).")
        lastSocialActionMessage = result.statusMessage
        return result
    }

    @discardableResult
    func unmuteResident(agentId: UUID, name: String) -> SocialActionResult {
        let existingName = mutedResidents.first(where: { $0.id == agentId })?.name
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetName = existingName ?? (trimmed.isEmpty ? agentId.uuidString : trimmed)
        let gatewayResult = socialActionsGateway.unmuteAvatar(
            agentId: agentId,
            name: targetName,
            hasSession: hasActiveSession
        )
        guard gatewayResult.isSuccess else {
            lastSocialActionMessage = gatewayResult.statusMessage
            return gatewayResult
        }
        _ = muteStore.unmute(agentId: agentId)
        mutedResidents = muteStore.entries
        mutedResidentIds.remove(agentId)
        onSetVoicePeerMuted?(agentId, false)
        refreshProfileTargetIfNeeded(matching: agentId)
        let result = SocialActionResult.succeeded(message: "Unmuted \(targetName).")
        lastSocialActionMessage = result.statusMessage
        return result
    }

    /// Reconcile the persistent mute store with a grid-synced mute list
    /// snapshot (`session.muteStore.entries`) and mirror voice peer mutes.
    func applyGridMuteEntries(_ entries: [MutedResidentRecord]) {
        let previousIds = Set(mutedResidents.map(\.id))
        let reconciled = muteStore.reconcileFromGrid(entries)
        mutedResidents = reconciled
        let currentIds = Set(reconciled.map(\.id))
        mutedResidentIds = currentIds
        muteListLoaded = true
        for addedId in currentIds.subtracting(previousIds) {
            onSetVoicePeerMuted?(addedId, true)
        }
        for removedId in previousIds.subtracting(currentIds) {
            onSetVoicePeerMuted?(removedId, false)
        }
        reapplyMuteFilters()
        refreshProfileTargetIfNeeded()
    }

    /// Decode and apply an incoming `ChangeUserRights` (Low 321) packet
    /// using `RadarWire.decodeChangeUserRights` and
    /// `RadarFriendList.applyingChangeUserRights`.
    @discardableResult
    func applyChangeUserRightsPacket(_ body: Data, selfAgentId: UUID? = nil) -> Bool {
        guard let decoded = RadarWire.decodeChangeUserRights(body),
              let me = selfAgentId ?? signedInAgentId else {
            return false
        }
        let radarFriends = friendsList.map {
            RadarFriend(
                id: $0.id,
                name: $0.name,
                rightsGiven: Int($0.rightsGiven),
                rightsHas: Int($0.rightsHas)
            )
        }
        let updated = RadarFriendList.applyingChangeUserRights(
            radarFriends,
            agentId: me,
            messageAgentId: decoded.agentId,
            rights: decoded.rights
        )
        let byId = Dictionary(uniqueKeysWithValues: updated.map { ($0.id, $0) })
        let updatedRows = friendsList.map { row -> FriendRow in
            guard let patched = byId[row.id] else { return row }
            return FriendRow(
                id: row.id,
                name: row.name,
                online: row.online,
                rightsGiven: Int32(RadarFriendRights.clamped(patched.rightsGiven)),
                rightsHas: Int32(RadarFriendRights.clamped(patched.rightsHas))
            )
        }
        applyFriends(updatedRows)
        return true
    }

    /// Decode and apply an incoming `TerminateFriendship` (Low 300) packet
    /// using `RadarWire.decodeTerminateFriendship`.
    @discardableResult
    func applyTerminateFriendshipPacket(_ body: Data, selfAgentId: UUID? = nil) -> Bool {
        guard let decoded = RadarWire.decodeTerminateFriendship(body) else {
            return false
        }
        let me = selfAgentId ?? signedInAgentId
        let removedId: UUID
        if let me, decoded.agentId == me {
            removedId = decoded.exFriendId
        } else if let me, decoded.exFriendId == me {
            removedId = decoded.agentId
        } else {
            removedId = decoded.exFriendId
        }
        removeFriendLocally(friendId: removedId)
        return true
    }

    /// Surface an incoming IM dialog-26 `TeleportRequestOffer` in the
    /// pending offers flow (suppressing requests from muted senders and
    /// auto-declining when busy auto-decline is enabled).
    func receiveTeleportRequest(_ offer: TeleportRequestOffer, nowMs: Int64? = nil) {
        guard !muteStore.isMuted(agentId: offer.fromId, name: offer.fromName) else {
            return
        }
        let timestampMs = nowMs ?? Int64(Date().timeIntervalSince1970 * 1000)
        if presenceConfig.status == .busy && presenceConfig.busyAutoDeclineTp {
            recordBusyAutoDeclinedTeleportRequest(
                offerId: offer.id.uuidString,
                fromId: offer.fromId.uuidString,
                fromName: offer.fromName,
                text: offer.text,
                nowMs: timestampMs
            )
            return
        }
        let row = PendingOfferRow.teleportRequest(
            id: offer.id,
            fromId: offer.fromId,
            fromName: offer.fromName,
            text: offer.text
        )
        pendingTeleportRequests.removeAll { $0.id == offer.id }
        pendingTeleportRequests.append(row)
        pendingOffers.removeAll { $0.id == offer.id }
        pendingOffers.append(row)
        syncLiveOffersAndDialogsToNotifications(nowMs: timestampMs)
    }

    private func removeFriendLocally(friendId: UUID) {
        applyFriends(friendsList.filter { $0.id != friendId })
        refreshProfileTargetIfNeeded(matching: friendId)
    }

    private func rebuildGroupConversations() {
        var sessionNames: [UUID: String] = [:]
        sessionNames.reserveCapacity(groupChatSessions.count)
        for session in groupChatSessions {
            if let name = session.name {
                sessionNames[session.id] = name
            }
        }
        let updated = mergeGroupConversations(
            memberships: groupMemberships,
            activeSessionIds: groupChatSessions.map(\.id),
            chatSessionIds: groupChatEntries.map(\.groupId),
            notices: groupNotices,
            sessionNames: sessionNames
        )
        if updated != groupConversations {
            groupConversations = updated
        }
    }

    private func rebuildActiveGroupSessionIds() {
        let updated = Set(groupChatSessions.map(\.id))
        if updated != activeGroupSessionIds {
            activeGroupSessionIds = updated
        }
    }

    private func rebuildLastGroupChatEntryByGroupId() {
        var updated: [UUID: GroupChatEntry] = [:]
        for entry in groupChatEntries {
            updated[entry.groupId] = entry
        }
        if updated != lastGroupChatEntryByGroupId {
            lastGroupChatEntryByGroupId = updated
        }
    }

    private func rebuildGroupNoticeCountsByGroupId() {
        var noticeIdsByGroupId: [UUID: Set<UUID>] = [:]
        for (groupId, summaries) in groupNoticeSummariesByGroup where !summaries.isEmpty {
            var ids = noticeIdsByGroupId[groupId] ?? []
            ids.reserveCapacity(ids.count + summaries.count)
            for summary in summaries {
                ids.insert(summary.id)
            }
            noticeIdsByGroupId[groupId] = ids
        }
        for notice in groupNotices {
            noticeIdsByGroupId[notice.groupId, default: []].insert(notice.id)
        }
        let updated = noticeIdsByGroupId.mapValues(\.count)
        if updated != groupNoticeCountsByGroupId {
            groupNoticeCountsByGroupId = updated
        }
    }

    private func reapplyMuteFilters() {
        localChatEntries = muteStore.filterLocalChat(localChatEntries)
        groupChatEntries = muteStore.filterGroupChat(groupChatEntries)
        rebuildLastGroupChatEntryByGroupId()
        rebuildGroupConversations()
        // s1390: imChatEntries is !SWIFT_PACKAGE (c663); the
        // ungated filterImChat (s1389) must not pull the
        // property into SwiftPM LinkpointCore (d9804d86
        // Appetize sim/mac SwiftPM compile failure).
        #if !SWIFT_PACKAGE
            imChatEntries = muteStore.filterImChat(imChatEntries)
        #endif
        pendingTeleportRequests = pendingTeleportRequests.filter { offer in
            guard let senderId = offer.blockableSenderId else { return true }
            return !muteStore.isMuted(agentId: senderId, name: offer.blockableSenderName)
        }
        pendingOffers = pendingOffers.filter { offer in
            guard let senderId = offer.blockableSenderId else { return true }
            return !muteStore.isMuted(agentId: senderId, name: offer.blockableSenderName)
        }
        recomputeChatUnreadCounts()
        onMuteFiltersReapplied?()
    }

    /// Snapshots the live (non-history) local, IM, and
    /// group lines before a logout reset clears them --
    /// Android's retained live chat, in iOS store form.
    /// An empty result clears any older snapshot, so a
    /// later disconnect never resurrects an earlier one.
    func captureRetainedChatSnapshot() {
        typealias Line = NetworkHandoverRecoveryPolicy
            .RetainedChatLine
        var lines: [Line] = localChatEntries
            .filter { !$0.history }
            .map {
                Line(
                    channel: .local, entryId: $0.id,
                    fromName: $0.fromName, text: $0.text,
                    outgoing: $0.outgoing,
                    timestampMs: $0.timestampMs
                )
            }
        lines += groupChatEntries
            .filter { !$0.history }
            .map {
                Line(
                    channel: .group, entryId: $0.id,
                    fromName: $0.fromName, text: $0.text,
                    outgoing: $0.outgoing,
                    timestampMs: $0.timestampMs
                )
            }
        #if !SWIFT_PACKAGE
            lines += imChatEntries
                .filter { !$0.history }
                .map {
                    Line(
                        channel: .im, entryId: $0.id,
                        fromName: $0.fromName, text: $0.text,
                        outgoing: $0.outgoing,
                        timestampMs: $0.timestampMs
                    )
                }
        #endif
        let snapshot = NetworkHandoverRecoveryPolicy
            .retainedChatSnapshot(lines: lines)
        retainedChatSnapshot = snapshot.isEmpty ? nil : snapshot
    }

    /// Android `clearRetainedChat` for the strip: dismissing
    /// or acknowledging the disconnect notice drops the
    /// retained lines with it.
    func clearRetainedChat() {
        retainedChatSnapshot = nil
    }

    // MARK: - Logout Reset

    func resetForLogout() {
        captureRetainedChatSnapshot()
        cancelIdleAutoAwayTimer()
        PresenceIdleAutoAwayPolicy.recordSessionDisconnected(state: &idleAutoAwayState)
        busyDndState = PresenceBusyDndPolicy.State()
        var resetPresence = presenceConfig
        resetPresence.status = .online
        presenceConfig = resetPresence
        hasActiveSession = false
        lastSocialActionMessage = nil
        signedInAgentId = nil
        signedInDisplayName = nil
        localContactsStore.resetForLogout()
        recentPeopleAccount = nil
        previousNearbyResidentIds = []
        lastRecentLocalChatId = Int64.min
        lastRecentImChatId = Int64.min
        recentPeople = recentPeopleTracker.clear()
        muteList = []
        muteListLoading = false
        muteListStatusMessage = nil
        muteCapabilities = .none
        _ = assetBlacklistStore.clearTemporary()
        publishAssetBlacklistSnapshot()
        assetBlacklistPersistenceKey = nil
        expireAndResetNotificationsOnLogout()
        chatReadCursors.reset()
        chatUnreadCounts = ChatUnreadCounts485()
        localChatInputHistory.clear()
        clearGroupChat()
        groupSnoozeAccount = nil
        groupSnoozes = [:]
        chatLogAccount = nil
        lastRecordedChatId = Int64.min
        macroAccount = nil
        omnifilterAccount = nil
        cmdLineAccount = nil
        textModeAccount = nil
        lastAutomationResult = nil
        #if canImport(UIKit)
            clearScriptDialogs()
            filterLogEntries = []
        #endif
    }
}
