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
    private(set) var profileTarget: ResidentProfileTarget?
    private(set) var detachedImPartners: Set<UUID> = []
    private(set) var mentionCandidateNames: [String] = []

    // MARK: - Wave 2: Persistent Notification Center, Chat Link/Unread, & Search Actions

    /// `linkpoint-base` does not yet export live `LoadURL` / `ScriptQuestion`
    /// notification wire codecs (U-67). Local persistence and drawer state
    /// remain live while wire replies stay explicitly capability-gated.
    let supportsLiveNotificationProtocols = false
    /// `linkpoint-base` does not yet export `teleportToParcel` / `ParcelInfoRequest`
    /// directory search verbs (U-67).
    let supportsDirectoryParcelTeleport = false

    private(set) var notifications: [NotificationRecord] = []
    private(set) var notificationsDoNotDisturb: Bool = false
    private(set) var unreadNotificationCount: Int = 0
    private(set) var typingPeerIds: Set<String> = []
    private(set) var chatUnreadCounts: ChatUnreadCounts485 = ChatUnreadCounts485()

    @ObservationIgnored private var notificationAccountKey: String?
    @ObservationIgnored private var notificationDefaults: UserDefaults = .standard
    @ObservationIgnored private var notificationNextId: Int64 = 1
    @ObservationIgnored private var chatReadCursors = ChatReadCursorState()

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

    func bindSession(gridKey: String, name: String) {
        hasActiveSession = true
        let accountId = "\(gridKey)_\(name)"
        notificationAccountKey = accountId
        restorePersistedNotifications(for: accountId)
        chatReadCursors.reset()
        chatUnreadCounts = ChatUnreadCounts485()
        typingPeerIds = []
        groupSnoozeAccount = (gridKey: gridKey, name: name)
#if canImport(UIKit)
        groupSnoozes = GroupSnooze.pruneExpired(
            GroupSnooze.parse(GroupSnoozeStore.load(gridKey: gridKey, name: name)),
            nowMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
#endif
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
        if !logRecords.isEmpty {
            recordChatLogEntries(logRecords)
        }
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
        var livePartners = Set(rows.map(\.partnerId))
        if let targetId = imTarget?.partnerId {
            livePartners.insert(targetId)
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
        var names = Set<String>()
        for n in nearbyAvatarNames where !n.isEmpty { names.insert(n) }
        for n in friendNames where !n.isEmpty { names.insert(n) }
        for entry in groupChatEntries where !entry.fromName.isEmpty { names.insert(entry.fromName) }
        for entry in localChatEntries where entry.kind != .system && !entry.fromName.isEmpty {
            names.insert(entry.fromName)
        }
        mentionCandidateNames = names.sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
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
        profileTarget = nil
        detachedImPartners = []
        nearbyAvatarNames = []
        friendNames = []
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
    }

    func declinePendingOffer(_ offer: PendingOfferRow) {
        onDeclinePendingOffer?(offer)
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
    }

    /// Clear `imTarget` once `MessagesView` has opened the thread.
    func consumeImTarget() {
        imTarget = nil
    }

    /// Present `ResidentProfileSheet` for the given resident.
    func openProfile(id: UUID, name: String) {
        profileTarget = ResidentProfileTarget(id: id, name: name)
    }

    /// Present `ResidentProfileSheet` for the currently signed-in resident.
    func openMyProfile(id: UUID?, name: String?) {
        guard let id else { return }
        profileTarget = ResidentProfileTarget(
            id: id,
            name: (name?.isEmpty == false ? name : nil) ?? "Resident"
        )
    }

    /// Dismiss `ResidentProfileSheet`.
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
        return handler(dialog, text)
    }

    func dismissScriptDialog(_ dialog: ScriptDialog) {
        onDismissScriptDialog?(dialog)
        scriptDialogs.removeAll { $0.id == dialog.id }
    }
#endif

    // MARK: - Wave 2: Persistent Notification Center (NotificationCenterPolicy)

    var notificationBadgeLabel: String? {
        NotificationCenterPolicy.badgeLabel(unread: unreadNotificationCount)
    }

    func configureNotificationPersistence(defaults: UserDefaults, accountKey: String) {
        notificationDefaults = defaults
        notificationAccountKey = accountKey
        restorePersistedNotifications(for: accountKey)
    }

    private func restorePersistedNotifications(for accountKey: String) {
        let key = NotificationCenterPolicy.storageKey(agentId: accountKey)
        if let raw = notificationDefaults.string(forKey: key),
           let decoded = NotificationCenterPolicy.decode(raw) {
            notifications = NotificationCenterPolicy.expireSessionBound(
                decoded.items,
                summary: "Previous session"
            )
            notificationsDoNotDisturb = decoded.doNotDisturb
            unreadNotificationCount = NotificationCenterPolicy.unreadCount(notifications)
            persistNotifications()
        } else {
            notifications = []
            notificationsDoNotDisturb = false
            unreadNotificationCount = 0
        }
    }

    private func persistNotifications() {
        guard let accountKey = notificationAccountKey else { return }
        let key = NotificationCenterPolicy.storageKey(agentId: accountKey)
        let state = PersistedNotifications(items: notifications, doNotDisturb: notificationsDoNotDisturb)
        if let encoded = NotificationCenterPolicy.encode(state) {
            notificationDefaults.set(encoded, forKey: key)
        }
    }

    func recordNotification(_ record: NotificationRecord) {
        notifications = NotificationCenterPolicy.add(record, to: notifications)
        unreadNotificationCount = NotificationCenterPolicy.unreadCount(notifications)
        persistNotifications()
    }

    func markNotificationRead(id: String) {
        notifications = NotificationCenterPolicy.markRead(id: id, in: notifications)
        unreadNotificationCount = NotificationCenterPolicy.unreadCount(notifications)
        persistNotifications()
    }

    func markAllNotificationsRead() {
        notifications = NotificationCenterPolicy.markAllRead(notifications)
        unreadNotificationCount = NotificationCenterPolicy.unreadCount(notifications)
        persistNotifications()
    }

    func dismissNotification(id: String) {
        notifications = NotificationCenterPolicy.dismiss(id: id, in: notifications)
        unreadNotificationCount = NotificationCenterPolicy.unreadCount(notifications)
        persistNotifications()
    }

    func clearReadNotifications() {
        notifications = NotificationCenterPolicy.clearRead(notifications)
        unreadNotificationCount = NotificationCenterPolicy.unreadCount(notifications)
        persistNotifications()
    }

    func setNotificationsDoNotDisturb(_ enabled: Bool) {
        notificationsDoNotDisturb = enabled
        persistNotifications()
    }

    func filteredNotifications(tab: NotificationCenterPolicy.FilterTab) -> [NotificationRecord] {
        NotificationCenterPolicy.filtered(notifications, tab: tab)
    }

    func validateNotificationUrl(_ raw: String?) -> NotificationCenterPolicy.LoadURLValidation {
        NotificationCenterPolicy.validateLoadURL(raw)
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
        let nextId = notificationNextId
        notificationNextId += 1
        guard let record = InlineChatLinkParser.webCautionRecord(
            span: span,
            senderName: senderName,
            body: body,
            nextId: nextId,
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

    func markGroupRead(groupId: UUID) {
        chatReadCursors.markGroupRead(groupId: groupId, entries: allChatUnreadEntries())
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
        if notificationAccountKey != nil {
            notifications = NotificationCenterPolicy.expireSessionBound(
                notifications,
                summary: "Logged out"
            )
            persistNotifications()
        }
        notificationAccountKey = nil
        notifications = []
        notificationsDoNotDisturb = false
        unreadNotificationCount = 0
        typingPeerIds = []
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
