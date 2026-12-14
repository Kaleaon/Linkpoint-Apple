// SocialChatStore.swift — @MainActor @Observable domain store for
// presence, group chat / notices / invites / offers, IM conversations,
// @mentions, group snooze, chat logs, script dialogs, Omnifilter/CmdLine,
// macros, and text-mode preferences.

import Foundation
import Observation

@MainActor
@Observable
final class SocialChatStore {
    // MARK: - Presence (mirror cycle 343)

    private(set) var presenceConfig: PresenceConfig

    // MARK: - Group Chat / Notices / Invites / Offers (mirror cycle 82)

    private(set) var groupMemberships: [GroupMembership] = []
    private(set) var groupChatSessions: [GroupChatSessionRow] = []
    private(set) var groupNotices: [GroupNoticeRow] = []
    private(set) var groupChatInvites: [GroupChatInviteRow] = []
    private(set) var pendingOffers: [PendingOfferRow] = []
    private(set) var groupChatEntries: [GroupChatEntry] = []
    private(set) var groupTarget: GroupTarget?
    private(set) var groupSnoozes: [UUID: Int64] = [:]

    // MARK: - Chat Modernisation (mirror cycle 139)

    private(set) var localChatEntries: [LocalChatEntry] = []
    private(set) var friendsList: [FriendRow] = []
    private(set) var nearbyResidents: [NearbyResidentRow] = []
    private(set) var imTarget: ImTarget?
    private(set) var detachedImPartners: Set<UUID> = []
    private(set) var mentionCandidateNames: [String] = []
    private(set) var mutedResidents: [MutedResidentEntry] = []
    private(set) var mutedResidentIds: Set<UUID> = []
    private(set) var muteListLoaded: Bool = false

    // MARK: - Wave 2: Capability Gates & Chat Link/Unread State

    /// `linkpoint-base` does not yet export live `LoadURL` / `ScriptQuestion`
    /// notification wire codecs (U-67). Local persistence and drawer state
    /// remain live while wire replies stay explicitly capability-gated.
    let supportsLiveNotificationProtocols = false
    /// `linkpoint-base` does not yet export `teleportToParcel` / `ParcelInfoRequest`
    /// directory search verbs (U-67).
    let supportsDirectoryParcelTeleport = false

    private(set) var chatUnreadCounts: ChatUnreadCounts485 = ChatUnreadCounts485()
    @ObservationIgnored private var chatReadCursors = ChatReadCursorState()

    // MARK: - Layer A Social Suite & Notification Center

    private(set) var friendEntries: [FriendEntry] = []
    private(set) var nearbyAvatars: [NearbyResidentEntry] = []
    private(set) var typingPeers: Set<String> = []
    var residentProfileTarget: ResidentProfile?
    var imTargetPartner: (id: UUID, name: String)?
    private(set) var notifications: [NotificationRecord] = []
    private(set) var notificationDoNotDisturb: Bool = false
    var showingNotificationDrawer: Bool = false
    var pendingWebLinkModal: NotificationRecord?
    private(set) var pendingScriptPermissions: [ScriptPermissionPrompt] = []
    private(set) var groupUnreadCounts: [UUID: Int] = [:]

    var notificationsDoNotDisturb: Bool { notificationDoNotDisturb }

    @ObservationIgnored private let presenceAutoReplyPolicy = PresenceAutoReplyPolicy()
    @ObservationIgnored private var lastAutoReplyChatId: Int64 = Int64.min
    @ObservationIgnored private var lastGroupUnreadChatId: Int64 = Int64.min
    @ObservationIgnored private var notificationAccountId: String?
    @ObservationIgnored private var notificationNextId: Int64 = 1
    @ObservationIgnored private var recordedOfferNotificationIds: Set<String> = []
    @ObservationIgnored private var recordedDialogNotificationIds: Set<String> = []
    @ObservationIgnored private var signedInAgentId: UUID?
    @ObservationIgnored private var signedInDisplayName: String?

    // MARK: - App-Only Excluded-Type State (UIKit / App Target)

    #if canImport(UIKit)
        private(set) var imChatEntries: [ImChatEntry] = []
        private(set) var scriptDialogs: [ScriptDialog] = []
        private(set) var omnifilterPreferences: OmnifilterPreferences = .default
        private(set) var cmdLinePreferences: CmdLinePreferences = .default
        private(set) var filterLogEntries: [FilterLogEntryRow] = []
        private(set) var macroPreferences: MacroPreferences = .default
        private(set) var textModePreferences: TextModePreferences = .default
    #endif

    // Reactive mention name sources (fed by FlowBridge, no `.value_` polling)
    @ObservationIgnored private var nearbyAvatarNames: [String] = []
    @ObservationIgnored private var friendNames: [String] = []

    // Account bindings & chat-log state
    @ObservationIgnored private var hasActiveSession: Bool = false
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
    @ObservationIgnored private var cachedProfileDetails: [UUID: ResidentProfileDetails] = [:]

    // Session action callbacks (wired by SessionBridge)
    @ObservationIgnored var onOpenGroupChat: ((UUID) -> Void)?
    @ObservationIgnored var onSendGroupChat: ((UUID, String) -> Bool)?
    @ObservationIgnored var onLeaveGroupChat: ((UUID) -> Void)?
    @ObservationIgnored var onAnswerGroupNoticeAttachment: ((GroupNoticeRow, Bool) -> Void)?
    @ObservationIgnored var onAcceptPendingOffer: ((PendingOfferRow) -> Void)?
    @ObservationIgnored var onDeclinePendingOffer: ((PendingOfferRow) -> Void)?
    @ObservationIgnored var onAcceptGroupChatInvite: ((GroupChatInviteRow) -> Void)?
    @ObservationIgnored var onDismissGroupChatInvite: ((GroupChatInviteRow) -> Void)?
    @ObservationIgnored var onSendInstantMessage: ((UUID, String) -> Bool)?
    @ObservationIgnored var onSetPresenceStatus: ((PresenceStatus) -> Void)?
    @ObservationIgnored var onClearFilterLog: (() -> Void)?
    @ObservationIgnored var onExportOmnifilterRuleSet: ((String) -> String?)?
    @ObservationIgnored var onOmnifilterSettingsText: (() -> String?)?
    @ObservationIgnored var onCmdLineSettingsText: (() -> String?)?
    @ObservationIgnored var onRunAutomationScriptText: ((String, @escaping (MacroRunSummary) -> Void) -> Void)?
    @ObservationIgnored var onRunConsoleCommand: ((String, @escaping (MacroRunSummary) -> Void) -> Void)?
    @ObservationIgnored var onRegisteredMacroCallbacks: (() -> [MacroCallbackSummary])?
    #if canImport(UIKit)
        @ObservationIgnored var onApplyOmnifilterSettings: ((OmnifilterPreferences) -> Void)?
        @ObservationIgnored var onApplyCmdLineSettings: ((CmdLinePreferences) -> Void)?
        @ObservationIgnored var onImportOmnifilterRuleSet: ((String, String, @escaping (OmnifilterImportOutcome) -> Void) -> Void)?
        @ObservationIgnored var onSendChatLine: ((String, LocalChatSpeechRange, Int, @escaping (ChatComposerOutcome) -> Void) -> Void)?
        @ObservationIgnored var onApplyMacroSettings: ((MacroPreferences) -> Void)?
        @ObservationIgnored var onApplyTextModeSettings: ((TextModePreferences) -> Void)?
        @ObservationIgnored var onAnswerScriptDialog: ((ScriptDialog, Int) -> ScriptDialogSendOutcome)?
        @ObservationIgnored var onAnswerScriptDialogText: ((ScriptDialog, String) -> ScriptDialogSendOutcome)?
        @ObservationIgnored var onDismissScriptDialog: ((ScriptDialog) -> Void)?
    #endif

    init() {
        let storedPresence = PresenceStore.load()
        self.presenceConfig = PresenceConfig(
            status: .online,
            awayMessage: storedPresence.awayMessage,
            busyMessage: storedPresence.busyMessage,
            busyAutoDeclineTp: storedPresence.busyAutoDeclineTp
        )
    }

    // MARK: - Session Binding

    func bindSession(
        gridKey: String,
        name: String,
        agentId: String? = nil,
        displayName: String? = nil
    ) {
        hasActiveSession = true
        signedInAgentId = agentId.flatMap { UUID(uuidString: $0) }
        signedInDisplayName = displayName ?? name
        chatReadCursors.reset()
        chatUnreadCounts = ChatUnreadCounts485()
        groupSnoozeAccount = (gridKey: gridKey, name: name)
        #if canImport(UIKit)
            groupSnoozes = GroupSnooze.pruneExpired(
                GroupSnooze.parse(GroupSnoozeStore.load(gridKey: gridKey, name: name)),
                nowMs: Int64(Date().timeIntervalSince1970 * 1000)
            )
        #endif
        if let agentId, !agentId.isEmpty {
            restoreNotificationsForAccount(agentKey: agentId)
        }
        chatLogAccount = (gridKey: gridKey, name: name)
        lastRecordedChatId = Int64.min
        macroAccount = (gridKey: gridKey, name: name)
        omnifilterAccount = (gridKey: gridKey, name: name)
        cmdLineAccount = (gridKey: gridKey, name: name)
        textModeAccount = (gridKey: gridKey, name: name)

        #if canImport(UIKit)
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

    // MARK: - Reactive StateFlow Intake (Zero `.value_` Polling)

    func applyGroupMemberships(_ rows: [GroupMembership]) {
        groupMemberships = rows
    }

    func applyGroupChatSessions(_ rows: [GroupChatSessionRow]) {
        groupChatSessions = rows
    }

    func applyGroupNotices(_ rows: [GroupNoticeRow]) {
        groupNotices = rows
    }

    func applyGroupChatInvites(_ rows: [GroupChatInviteRow]) {
        groupChatInvites = rows
    }

    func applyPendingOffers(_ rows: [PendingOfferRow]) {
        pendingOffers = rows
    }

    func applyLocalChatEntries(_ rows: [LocalChatEntry]) {
        localChatEntries = rows
        recomputeChatUnreadCounts()
        rebuildMentionCandidates()
    }

    func applyGroupChatEntries(_ rows: [GroupChatEntry], logRecords: [ChatLogRecord] = []) {
        groupChatEntries = rows
        for entry in rows where entry.id > lastGroupUnreadChatId {
            lastGroupUnreadChatId = entry.id
            let snoozed: Bool = {
                #if canImport(UIKit)
                    return isGroupSnoozed(groupId: entry.groupId)
                #else
                    return false
                #endif
            }()
            if !entry.outgoing, !entry.history, !snoozed {
                groupUnreadCounts[entry.groupId, default: 0] += 1
            }
        }
        if !logRecords.isEmpty {
            recordChatLogEntries(logRecords)
        }
        recomputeChatUnreadCounts()
        rebuildMentionCandidates()
    }

    func applyNearbyAvatars(_ rows: [NearbyResidentEntry]) {
        nearbyAvatars = PeopleListHelper.sortedNearby(rows)
        nearbyAvatarNames = nearbyAvatars.map(\.name).filter { !$0.isEmpty }
        rebuildMentionCandidates()
    }

    func applyFriendsList(_ rows: [FriendEntry]) {
        friendEntries = PeopleListHelper.sortedFriends(rows)
        friendNames = friendEntries.map(\.name).filter { !$0.isEmpty }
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
    }

    func applyNearbyResidents(_ rows: [NearbyResidentRow]) {
        let friendIds = Set(friendsList.map(\.id))
        let tagged = rows.map { resident in
            NearbyResidentRow(
                id: resident.id,
                name: resident.name,
                distanceMetres: resident.distanceMetres,
                isFriend: resident.isFriend || friendIds.contains(resident.id)
            )
        }
        nearbyResidents = FriendsDirectory.sortNearby(tagged)
    }

    #if canImport(UIKit)
        func applyImChatEntries(_ rows: [ImChatEntry]) {
            imChatEntries = rows
            var pendingAutoReplies: [(partnerId: UUID, text: String)] = []
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            for entry in rows where entry.id > lastAutoReplyChatId {
                lastAutoReplyChatId = entry.id
                guard !entry.outgoing, !entry.history else { continue }
                let senderId = entry.fromId ?? entry.partnerId
                typingPeers = NotificationCenterPolicy.typingPeers(
                    typingPeers,
                    dialog: 0,
                    from: senderId.uuidString.lowercased(),
                    fromGroup: false
                )
                if let reply = presenceAutoReplyPolicy.evaluateReply(
                    config: presenceConfig,
                    senderId: senderId,
                    selfId: signedInAgentId,
                    fromGroup: false,
                    isStandardAgentIm: true,
                    nowMs: nowMs
                ) {
                    pendingAutoReplies.append((partnerId: entry.partnerId, text: reply))
                }
            }
            for autoReply in pendingAutoReplies {
                _ = sendInstantMessage(partnerId: autoReply.partnerId, text: autoReply.text)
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
        if friendEntries.isEmpty { extraNames += friendNames }
        if nearbyAvatars.isEmpty { extraNames += nearbyAvatarNames }
        mentionCandidateNames = PeopleListHelper.mentionCandidates(
            friends: friendEntries,
            nearby: nearbyAvatars,
            extraNames: extraNames,
            excluding: signedInDisplayName
        )
    }

    // MARK: - Presence (mirror cycle 343)

    func setPresenceStatus(_ status: PresenceStatus) {
        presenceConfig = PresenceConfig(
            status: status,
            awayMessage: presenceConfig.awayMessage,
            busyMessage: presenceConfig.busyMessage,
            busyAutoDeclineTp: presenceConfig.busyAutoDeclineTp
        )
        onSetPresenceStatus?(status)
    }

    func updatePresenceSettings(awayMessage: String, busyMessage: String, busyAutoDeclineTp: Bool) {
        let updated = PresenceConfig(
            status: presenceConfig.status,
            awayMessage: awayMessage,
            busyMessage: busyMessage,
            busyAutoDeclineTp: busyAutoDeclineTp
        )
        presenceConfig = updated
        PresenceStore.save(updated)
    }

    // MARK: - Group Chat / Offers / Snooze Verbs

    /// No-op compatibility hook: groups, notices, invites, offers, and chat
    /// update reactively via `FlowBridge`.
    func refreshGroupChat() {}

    func clearGroupChat() {
        groupMemberships = []
        groupChatSessions = []
        groupNotices = []
        groupChatInvites = []
        pendingOffers = []
        groupChatEntries = []
        groupTarget = nil
        localChatEntries = []
        friendsList = []
        nearbyResidents = []
        imTarget = nil
        detachedImPartners = []
        mutedResidents = []
        mutedResidentIds = []
        muteListLoaded = false
        cachedProfileDetails = [:]
        nearbyAvatarNames = []
        friendNames = []
        friendEntries = []
        nearbyAvatars = []
        typingPeers = []
        residentProfileTarget = nil
        imTargetPartner = nil
        groupUnreadCounts = [:]
        lastAutoReplyChatId = Int64.min
        lastGroupUnreadChatId = Int64.min
        recordedOfferNotificationIds = []
        recordedDialogNotificationIds = []
        pendingScriptPermissions = []
        presenceAutoReplyPolicy.clearHistory()
        mentionCandidateNames = []
        #if canImport(UIKit)
            imChatEntries = []
        #endif
    }

    @ObservationIgnored private let chatLogStore = ChatLogStore.appStore()

    func openGroupChat(groupId: UUID) {
        let groupName = groupMemberships.first(where: { $0.id == groupId })?.name ?? "Group"
        groupTarget = GroupTarget(id: groupId, name: groupName)
        onOpenGroupChat?(groupId)
    }

    @discardableResult
    func sendGroupChat(groupId: UUID, text: String) -> Bool {
        onSendGroupChat?(groupId, text) ?? false
    }

    func leaveGroupChat(groupId: UUID) {
        onLeaveGroupChat?(groupId)
    }

    func answerGroupNoticeAttachment(notice: GroupNoticeRow, accept: Bool) {
        onAnswerGroupNoticeAttachment?(notice, accept)
    }

    func acceptPendingOffer(_ offer: PendingOfferRow) {
        onAcceptPendingOffer?(offer)
        resolveNotificationByReference(offer.id.uuidString, status: .resolved, summary: "Accepted")
    }

    func declinePendingOffer(_ offer: PendingOfferRow) {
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

    #if canImport(UIKit)
        func isGroupSnoozed(groupId: UUID) -> Bool {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            return GroupSnooze.isSnoozed(groupSnoozes, groupId: groupId, nowMs: nowMs)
        }

        func snoozeGroup(groupId: UUID, durationMs: Int64) {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            groupSnoozes = GroupSnooze.snooze(groupSnoozes, groupId: groupId, durationMs: durationMs, nowMs: nowMs)
            if let account = groupSnoozeAccount {
                GroupSnoozeStore.save(GroupSnooze.serialize(groupSnoozes), gridKey: account.gridKey, name: account.name)
            }
        }

        func unsnoozeGroup(groupId: UUID) {
            groupSnoozes = GroupSnooze.unsnooze(groupSnoozes, groupId: groupId)
            if let account = groupSnoozeAccount {
                GroupSnoozeStore.save(GroupSnooze.serialize(groupSnoozes), gridKey: account.gridKey, name: account.name)
            }
        }
    #endif

    // MARK: - IM Detach / Send

    func detachImConversation(partnerId: UUID) {
        detachedImPartners.insert(partnerId)
    }

    func reattachImConversation(partnerId: UUID) {
        detachedImPartners.remove(partnerId)
    }

    @discardableResult
    func sendInstantMessage(partnerId: UUID, text: String) -> Bool {
        onSendInstantMessage?(partnerId, text) ?? false
    }

    /// Select a 1:1 IM partner to open in `MessagesView` (e.g. from
    /// `FriendsView` or `ResidentProfileSheet`).
    func openIm(partnerId: UUID, partnerName: String) {
        imTarget = ImTarget(partnerId: partnerId, partnerName: partnerName)
        imTargetPartner = (id: partnerId, name: partnerName)
    }

    /// Clear `imTarget` and `imTargetPartner` once `MessagesView` has opened the thread.
    func consumeImTarget() {
        imTarget = nil
        imTargetPartner = nil
    }

    /// Present the unified `ResidentProfileSheet` for the given resident.
    func openProfile(id: UUID, name: String) {
        openResidentProfile(id: id, fallbackName: name)
    }

    /// Present the unified `ResidentProfileSheet` for the currently signed-in resident.
    func openMyProfile(id: UUID?, name: String?) {
        guard let id else { return }
        openResidentProfile(
            id: id,
            fallbackName: (name?.isEmpty == false ? name : nil) ?? "Resident"
        )
    }

    /// Dismiss the unified `ResidentProfileSheet`.
    func dismissProfile() {
        dismissResidentProfile()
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

    func loadChatLogs() -> [ChatLogRecord] {
        guard let key = chatLogAccountKey, let store = chatLogStore else { return [] }
        return store.loadAll(accountKey: key)
    }

    func clearChatLogs() {
        guard let key = chatLogAccountKey, let store = chatLogStore else { return }
        store.clear(accountKey: key)
    }

    private func recordChatLogEntries(_ records: [ChatLogRecord]) {
        guard ChatLogPreferences.isEnabled(), let key = chatLogAccountKey, let store = chatLogStore else { return }
        var fresh: [ChatLogRecord] = []
        for record in records where record.timestampMs > lastRecordedChatId {
            fresh.append(record)
            lastRecordedChatId = max(lastRecordedChatId, record.timestampMs)
        }
        if !fresh.isEmpty {
            store.appendBatch(accountKey: key, records: fresh)
        }
    }

    // MARK: - Macros & Automation Script (U-59)

    private var automationScriptFileName: String {
        #if canImport(UIKit)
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

    #if canImport(UIKit)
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
            guard let handler = onSendChatLine else {
                completion(.notConnected)
                return
            }
            handler(line, speechRange, channel, completion)
        }

        /// No-op compatibility hook: `scriptDialogs` updates reactively from `session.offers`.
        func refreshScriptDialogs() {}

        func clearScriptDialogs() {
            scriptDialogs = []
        }

        @discardableResult
        func answerScriptDialog(_ dialog: ScriptDialog, buttonIndex: Int) -> ScriptDialogSendOutcome {
            guard let handler = onAnswerScriptDialog else {
                return .refused("Not connected")
            }
            let outcome = handler(dialog, buttonIndex)
            if case .sent = outcome {
                scriptDialogs.removeAll { $0.id == dialog.id }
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
            }
            return outcome
        }

        func dismissScriptDialog(_ dialog: ScriptDialog) {
            onDismissScriptDialog?(dialog)
            scriptDialogs.removeAll { $0.id == dialog.id }
        }
    #endif

    // MARK: - Social Suite Helpers (Profiles, Mute List, Typing, Unread, Notification Center)

    func applyMutedResidents(_ entries: [MutedResidentEntry], loaded: Bool = true) {
        mutedResidents = entries
        mutedResidentIds = Set(entries.map(\.id))
        muteListLoaded = loaded
        if let current = residentProfileTarget, current.hasValidUUID {
            let nowMuted = mutedResidentIds.contains(current.id)
            if current.isMuted != nowMuted {
                residentProfileTarget = buildResidentProfile(
                    id: current.id,
                    fallbackName: current.displayName,
                    details: cachedProfileDetails[current.id],
                    loadState: current.loadState
                )
            }
        }
    }

    func isResidentMuted(id: UUID) -> Bool {
        mutedResidentIds.contains(id)
    }

    private func buildResidentProfile(
        id: UUID,
        fallbackName: String,
        details: ResidentProfileDetails?,
        loadState: ResidentProfileLoadState
    ) -> ResidentProfile {
        let isSelf = signedInAgentId == id
        let resolvedFriends: [FriendEntry] = friendEntries.isEmpty
            ? friendsList.map { FriendEntry(id: $0.id, name: $0.name, isOnline: $0.online) }
            : friendEntries
        let resolvedNearby: [NearbyResidentEntry] = nearbyAvatars.isEmpty
            ? nearbyResidents.map { NearbyResidentEntry(id: $0.id, name: $0.name, distanceMeters: $0.distanceMetres) }
            : nearbyAvatars
        let sharedGroupNames: [String] = {
            if let fetched = details?.groups, !fetched.isEmpty {
                return fetched.map(\.name).filter { !$0.isEmpty }
            }
            if isSelf {
                return groupMemberships.map(\.name).filter { !$0.isEmpty }
            }
            return []
        }()
        return ResidentProfileBuilder.build(
            id: id,
            fallbackName: fallbackName,
            friends: resolvedFriends,
            nearby: resolvedNearby,
            sharedGroups: sharedGroupNames,
            details: details,
            isMuted: mutedResidentIds.contains(id),
            isSelf: isSelf,
            loadState: loadState
        )
    }

    func openResidentProfile(id: UUID, fallbackName: String) {
        let cached = cachedProfileDetails[id]
        let initialState: ResidentProfileLoadState = {
            if !hasActiveSession {
                return .unavailable("Not connected to Second Life.")
            }
            return cached != nil ? .loaded : .loading
        }()
        residentProfileTarget = buildResidentProfile(
            id: id,
            fallbackName: fallbackName,
            details: cached,
            loadState: initialState
        )
        guard hasActiveSession else { return }
        refreshResidentProfile(id: id, fallbackName: fallbackName)
    }

    func refreshResidentProfile(id: UUID, fallbackName: String? = nil) {
        guard id != ResidentProfile.nilUUID else { return }
        let name = fallbackName ?? residentProfileTarget?.displayName ?? "Resident"
        guard hasActiveSession else {
            if residentProfileTarget?.id == id {
                residentProfileTarget = buildResidentProfile(
                    id: id,
                    fallbackName: name,
                    details: cachedProfileDetails[id],
                    loadState: .unavailable("Not connected to Second Life.")
                )
            }
            return
        }
        residentProfileGateway.fetchProfile(id: id, hasSession: hasActiveSession) { [weak self] outcome in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch outcome {
                case .live(let details):
                    self.cachedProfileDetails[id] = details
                    if self.residentProfileTarget?.id == id {
                        self.residentProfileTarget = self.buildResidentProfile(
                            id: id,
                            fallbackName: self.residentProfileTarget?.displayName ?? name,
                            details: details,
                            loadState: .loaded
                        )
                    }
                case .unsupported(let reason):
                    if self.residentProfileTarget?.id == id {
                        let state: ResidentProfileLoadState = self.residentProfileGateway.capabilityStatus == .pendingBase
                            ? .pendingBaseVerb
                            : .unavailable(reason)
                        self.residentProfileTarget = self.buildResidentProfile(
                            id: id,
                            fallbackName: self.residentProfileTarget?.displayName ?? name,
                            details: self.cachedProfileDetails[id],
                            loadState: state
                        )
                    }
                case .failed(let reason):
                    if self.residentProfileTarget?.id == id {
                        self.residentProfileTarget = self.buildResidentProfile(
                            id: id,
                            fallbackName: self.residentProfileTarget?.displayName ?? name,
                            details: self.cachedProfileDetails[id],
                            loadState: .unavailable(reason)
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
                        if self.residentProfileTarget?.id == selfId {
                            self.residentProfileTarget = self.buildResidentProfile(
                                id: selfId,
                                fallbackName: self.residentProfileTarget?.displayName ?? self.signedInDisplayName ?? "Resident",
                                details: refreshed,
                                loadState: .loaded
                            )
                        }
                    } else {
                        self.refreshResidentProfile(id: selfId)
                    }
                }
                completion(outcome)
            }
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
            friendEntries.removeAll { $0.id == friendId }
            if let current = residentProfileTarget, current.id == friendId {
                residentProfileTarget = buildResidentProfile(
                    id: current.id,
                    fallbackName: current.displayName,
                    details: cachedProfileDetails[current.id],
                    loadState: current.loadState
                )
            }
        }
        return outcome
    }

    @discardableResult
    func offerTeleport(
        toId: UUID,
        message: String = "Join me"
    ) -> SocialProfileGatewayOutcome<Void> {
        residentProfileGateway.offerTeleport(
            toId: toId,
            message: message,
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
            if !mutedResidentIds.contains(id) {
                mutedResidents.append(MutedResidentEntry(id: id, name: name))
                mutedResidentIds.insert(id)
            }
            if let current = residentProfileTarget, current.id == id {
                residentProfileTarget = buildResidentProfile(
                    id: current.id,
                    fallbackName: current.displayName,
                    details: cachedProfileDetails[current.id],
                    loadState: current.loadState
                )
            }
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
            mutedResidents.removeAll { $0.id == id }
            mutedResidentIds.remove(id)
            if let current = residentProfileTarget, current.id == id {
                residentProfileTarget = buildResidentProfile(
                    id: current.id,
                    fallbackName: current.displayName,
                    details: cachedProfileDetails[current.id],
                    loadState: current.loadState
                )
            }
        }
        return outcome
    }

    func openResidentProfile(named name: String, knownId: UUID? = nil) {
        if let knownId, knownId != ResidentProfile.nilUUID {
            openResidentProfile(id: knownId, fallbackName: name)
            return
        }
        let lower = name.lowercased()
        if let selfId = signedInAgentId,
           let selfName = signedInDisplayName?.lowercased(),
           selfName == lower {
            openResidentProfile(id: selfId, fallbackName: signedInDisplayName ?? name)
            return
        }
        if let friend = friendEntries.first(where: { $0.name.lowercased() == lower }) {
            openResidentProfile(id: friend.id, fallbackName: friend.displayName)
            return
        }
        if let friend = friendsList.first(where: { $0.name.lowercased() == lower }) {
            openResidentProfile(id: friend.id, fallbackName: friend.name)
            return
        }
        if let nearby = nearbyAvatars.first(where: { $0.name.lowercased() == lower }) {
            openResidentProfile(id: nearby.id, fallbackName: nearby.displayName)
            return
        }
        if let nearby = nearbyResidents.first(where: { $0.name.lowercased() == lower }) {
            openResidentProfile(id: nearby.id, fallbackName: nearby.name)
            return
        }
        #if canImport(UIKit)
            if let entry = imChatEntries.last(where: { !$0.outgoing && $0.fromName.lowercased() == lower }) {
                openResidentProfile(id: entry.fromId ?? entry.partnerId, fallbackName: entry.fromName)
                return
            }
        #endif
        if let entry = groupChatEntries.last(where: { $0.fromName.lowercased() == lower }),
           let fromId = entry.fromId {
            openResidentProfile(id: fromId, fallbackName: entry.fromName)
            return
        }
        if let entry = localChatEntries.last(where: { $0.fromName.lowercased() == lower }),
           let fromId = entry.fromId {
            openResidentProfile(id: fromId, fallbackName: entry.fromName)
            return
        }
        residentProfileTarget = ResidentProfile(
            id: ResidentProfile.nilUUID,
            displayName: name,
            isFriend: false,
            isOnline: nil,
            distanceMeters: nil,
            sharedGroups: [],
            bio: nil,
            loadState: .unavailable("Resident UUID not available in current session.")
        )
    }

    func dismissResidentProfile() {
        residentProfileTarget = nil
    }

    func openImConversation(partnerId: UUID, partnerName: String) {
        imTargetPartner = (id: partnerId, name: partnerName)
        imTarget = ImTarget(partnerId: partnerId, partnerName: partnerName)
    }

    func markGroupRead(groupId: UUID) {
        groupUnreadCounts[groupId] = 0
        chatReadCursors.markGroupRead(groupId: groupId, entries: allChatUnreadEntries())
        recomputeChatUnreadCounts()
    }

    func visibleGroupUnreadCount(groupId: UUID) -> Int {
        let snoozed: Bool = {
            #if canImport(UIKit)
                return isGroupSnoozed(groupId: groupId)
            #else
                return false
            #endif
        }()
        return GroupSnoozeNotificationFilter.visibleUnreadCount(
            rawUnread: groupUnreadCounts[groupId] ?? 0,
            isSnoozed: snoozed
        )
    }

    func noteTypingEvent(dialog: Int, from: String, fromGroup: Bool) {
        typingPeers = NotificationCenterPolicy.typingPeers(
            typingPeers,
            dialog: dialog,
            from: from.lowercased(),
            fromGroup: fromGroup
        )
    }

    func clearTypingPeers() {
        typingPeers = []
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

    var hasCautionNotification: Bool {
        pendingScriptPermissions.contains(where: { $0.requiresCaution })
            || notifications.contains(where: { $0.isActive && $0.requiresCaution })
    }

    var firstCautionPermissionPrompt: ScriptPermissionPrompt? {
        pendingScriptPermissions.first(where: { $0.requiresCaution })
    }

    func restoreNotificationsForAccount(agentKey: String) {
        notificationAccountId = agentKey
        let restored = NotificationCenterStore.restoreForLogin(agentId: agentKey)
        notifications = restored.items
        notificationDoNotDisturb = restored.doNotDisturb
        showingNotificationDrawer = false
        pendingWebLinkModal = nil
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
        notificationDoNotDisturb = false
        showingNotificationDrawer = false
        pendingWebLinkModal = nil
        pendingScriptPermissions = []
        typingPeers = []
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

    func syncLiveOffersAndDialogsToNotifications(nowMs: Int64) {
        var changed = false
        let groupNamesById = Dictionary(uniqueKeysWithValues: groupMemberships.map { ($0.id, $0.name) })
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
            case .friend(_, let fromId, let fromName, let text):
                record = NotificationCenterPolicy.offerRecord(
                    offerId: ref, nowMs: nowMs, kind: .friend,
                    fromName: fromName, text: text, senderId: fromId.uuidString
                )
            case .inventory(_, let fromId, let fromName, let text, let assetType, _, let fromTask):
                record = NotificationCenterPolicy.offerRecord(
                    offerId: ref, nowMs: nowMs, kind: .inventoryOffer,
                    fromName: fromName, text: text, senderId: fromId.uuidString,
                    assetTypeLabel: assetTypeLabel(for: assetType), isTaskOffer: fromTask
                )
            case .groupInvite(_, let fromId, let fromName, let text, let fee, _, _, _):
                record = NotificationCenterPolicy.offerRecord(
                    offerId: ref, nowMs: nowMs, kind: .groupInvitation,
                    fromName: fromName, text: text, senderId: fromId.uuidString,
                    groupName: groupNamesById[fromId] ?? fromName, membershipFee: fee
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

    func recordSimulatorAlert(
        message: String,
        modal: Bool = false,
        senderName: String = "",
        senderId: String? = nil,
        senderIsObject: Bool = false
    ) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        guard let record = NotificationCenterPolicy.alertRecord(
            nextId: nextNotificationId(),
            nowMs: nowMs,
            message: message,
            modal: modal,
            senderName: senderName,
            senderId: senderId,
            senderIsObject: senderIsObject
        ) else { return }
        notifications = NotificationCenterPolicy.add(record, to: notifications)
        persistNotifications()
    }

    func recordWebLink(
        objectName: String,
        objectId: String,
        message: String,
        url: String,
        presentModal: Bool = true
    ) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let record = NotificationCenterPolicy.webLinkRecord(
            nextId: nextNotificationId(),
            nowMs: nowMs,
            objectName: objectName,
            objectId: objectId,
            message: message,
            url: url
        )
        notifications = NotificationCenterPolicy.add(record, to: notifications)
        persistNotifications()
        if presentModal && !notificationDoNotDisturb {
            pendingWebLinkModal = record
        }
    }

    func recordScriptPermission(
        taskId: String,
        itemId: String,
        objectName: String,
        objectOwner: String,
        questions: Int,
        receivedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let prompt = ScriptPermissionPrompt(
            taskId: taskId,
            itemId: itemId,
            objectName: objectName,
            objectOwner: objectOwner,
            questions: questions,
            receivedAtMs: receivedAtMs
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

    func answerScriptPermission(_ prompt: ScriptPermissionPrompt, grant: Bool) {
        pendingScriptPermissions.removeAll { $0.id == prompt.id }
        let summary = grant ? "Granted" : "Denied"
        resolveNotificationByReference(prompt.referenceId, status: .resolved, summary: summary)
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
        notificationDoNotDisturb = enabled
        persistNotifications()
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

    @discardableResult
    func openWebLinkCaution(
        span: InlineChatLinkSpan,
        senderName: String?,
        body: String,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> NotificationRecord? {
        guard let record = InlineChatLinkParser.webCautionRecord(
            span: span,
            senderName: senderName,
            body: body,
            nextId: nextNotificationId(),
            nowMs: nowMs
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

    // MARK: - Logout Reset

    func resetForLogout() {
        hasActiveSession = false
        signedInAgentId = nil
        signedInDisplayName = nil
        expireAndResetNotificationsOnLogout()
        chatReadCursors.reset()
        chatUnreadCounts = ChatUnreadCounts485()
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
