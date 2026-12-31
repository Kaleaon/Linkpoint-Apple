// Linkpoint for iOS — Groups tab: group chat sessions, group
// notices, and the pending-offers banner (Android PR #5 mirror,
// cycle 82).
//
// The trunk's `GroupsChat` (ChatScreen.kt) is a third chat tab
// (Local / Messages / Groups) with a group list → session view
// (transcript + composer + notices panel) and the trunk's
// `GroupsScreen` (InfoScreens.kt) hosts the notice cards; the
// trunk's `OffersBanner` sits above the tab content. iOS has no
// CHAT · 2010 screen yet (the local composer is a bar on the
// connected view), so the Groups piece lives as its own sheet
// from the connected view — the same sheet pattern as Text Mode,
// Minimap and Camera — and the banner sits above the local
// composer bar, exactly where the trunk puts it above its tabs.
//
// What this sheet does, in trunk order:
// - List: memberships first, then groups known only from an
//   active session / chat traffic / a notice (merge rule in
//   GroupChat.swift); each row shows the last message preview
//   ("from: text"), a "Live" badge while the session is open,
//   and a notice-count chip. Tapping a row opens the session
//   view and starts the session lazily on demand — sessions are
//   NEVER auto-joined at login (the trunk's guardrail, its
//   GroupAndOffersTest pins it).
// - Session view: back, group name, "Group session active" /
//   "Starting group session…", a Notices toggle with the count,
//   Leave while active; the notices panel (max 260 pt, like the
//   trunk's 260 dp) auto-opens when a notice carries an
//   unanswered attachment; the transcript auto-scrolls to the
//   newest line; the composer sends through the bridge and clears
//   only once the line is accepted.
// - Notice cards: subject + time, "Group · From sender", body,
//   attachment block with Save Attachment / Decline (or the
//   answered state), and .ics export — a filled "Add Event
//   (.ics)" button when the notice looks like an event, a plain
//   "Export .ics" otherwise. Export shares a temp .ics file
//   (ShareLink); nothing is written to the calendar unasked.
// - Session invitations (ChatterBox): Join / Dismiss rows above
//   the list. Declining has no wire form (the base says so) —
//   dismiss is local-only, and the row says so nowhere because
//   the action is the same either way; the parity spec records it.
//
// iOS parameters: 48 pt minimum touch targets on every button
// (the trunk's 48 dp); Dynamic Type honest (no fixed heights on
// text rows); reduced motion respected (no animated scroll when
// UIAccessibility.isReduceMotion); VoiceOver labels on the icon
// + badge rows. The transcript is a plain list — no bubble
// geometry is invented (the trunk renders plain rows too).
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. This file compiles under
// Xcode when the linkpoint-base XCFramework is linked — it has never
// been compiled here. Do not present a Linux-side check as an
// Apple build.

import SwiftUI

/// The Groups sheet: the list, then one open session. The bridge
/// owns the mirrors; this view only renders them and calls the
/// verbs. `groupTarget` (set from outside the sheet) opens that
/// group and clears, exactly like the trunk's LaunchedEffect on
/// `groupTarget`.
struct GroupChatView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.locale) private var locale
    @State private var openGroupId: UUID?
    @State private var openGroupName = ""

    var body: some View {
        Group {
            if let groupId = openGroupId {
                GroupSessionView(
                    groupId: groupId,
                    groupName: openGroupName,
                    onBack: { openGroupId = nil },
                    onSwitchGroup: { id, name in
                        openGroupId = id
                        openGroupName = name
                    }
                )
                .id(groupId)
            } else {
                GroupConversationListView(
                    onOpen: { id, name in
                        openGroupId = id
                        openGroupName = name
                    }
                )
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: L10n.Screen.groups,
            embeddedInNavigationStack: embeddedInNavigationStack
        )
        .onAppear {
            socialChatStore.refreshGroupChat()
            if let target = socialChatStore.groupTarget {
                openGroupId = target.id
                openGroupName = target.name
                socialChatStore.consumeGroupTarget()
            }
        }
        .onChange(of: socialChatStore.groupTarget) { _, target in
            if let target {
                openGroupId = target.id
                openGroupName = target.name
                socialChatStore.consumeGroupTarget()
            }
        }
        .onChange(of: openGroupId, initial: true) { oldGroupId, newGroupId in
            if let oldGroupId, oldGroupId != newGroupId {
                socialChatStore.noteGroupConversationVisible(oldGroupId, visible: false)
            }
            if let newGroupId {
                socialChatStore.noteGroupConversationVisible(newGroupId, visible: true)
            }
        }
        .onDisappear {
            if let openGroupId {
                socialChatStore.noteGroupConversationVisible(openGroupId, visible: false)
            }
        }
    }
}

/// The group list: invitations first, then the merged
/// conversations. Empty state mirrors the trunk's wording.
private struct GroupConversationListView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    let onOpen: (UUID, String) -> Void

    /// `@shownames=n` live value (session 1484); the app
    /// root provides the commerce store to this sheet.
    private var hideResidentNames: Bool {
        RlvaUiGateDecision.decide(
            store: commerceInventoryStore.rlvaRestrictions
        ).hideNames
    }

    private struct GroupInfoTarget: Identifiable {
        let id: UUID
        let name: String
    }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pendingDestructiveAction: PendingDestructiveAction?
    @State private var actionFeedback: AsyncActionFeedback = .idle
    @State private var groupInfoTarget: GroupInfoTarget?

    private func recordActionFeedback(ok: Bool, message: String) {
        let running = actionFeedback.transitioned(to: .running(label: nil)) ?? .running(label: nil)
        let terminal: AsyncActionFeedback = ok ? .success(message: message) : .error(message: message)
        actionFeedback = running.transitioned(to: terminal) ?? terminal
    }

    var body: some View {
        let conversations = socialChatStore.groupConversations
        List {
            if actionFeedback.isTerminalBanner,
               let resolvedMessage = resolvedFeedbackMessage571(actionFeedback) {
                let plan = asyncFeedbackPresentationPlan571(
                    feedback: actionFeedback,
                    hasRetryHandler: false,
                    hasDismissHandler: true,
                    sceneIsActive: scenePhase == .active,
                    reduceMotion: reduceMotion
                )
                Section {
                    // Session 2099: ThemedInline
                    // adoption, group-list feedback
                    // (next GroupChatView census site)
                    // via adoptionPlan (dynamic
                    // error assertive / status neutral
                    // polite, no bottom action;
                    // incumbent default .footnote kept
                    // explicit, host default is
                    // .subheadline); frame + identifier
                    // kept; other 6 sites untouched.
                    let feedbackPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: plan.kind == .error
                                ? .error : .status,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: resolvedMessage,
                        tone: feedbackPlan.tone,
                        announcementOverride:
                            feedbackPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .frame(minHeight: plan.minimumTouchTargetPoints)
                    .accessibilityIdentifier("group_list_feedback_banner")
                }
            }
            if !socialChatStore.groupChatInvites.isEmpty {
                Section {
                    ForEach(socialChatStore.groupChatInvites) { invite in
                        GroupChatInviteRowView(invite: invite, hideResidentNames: hideResidentNames)
                    }
                } header: {
                    Text(L10n.Shell.Groups.sessionInvitations.key)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            if conversations.isEmpty {
                Text(L10n.Shell.Groups.noGroupsYetJoinA.key)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(conversations) { conversation in
                    let groupDisplayName = conversation.name.isEmpty ? "this group" : conversation.name
                    GroupConversationRowView(
                        hideResidentNames: hideResidentNames,
                        conversation: conversation,
                        lastMessage: socialChatStore.lastGroupChatEntryByGroupId[conversation.id],
                        isActive: socialChatStore.activeGroupSessionIds.contains(conversation.id),
                        isActiveTag: conversation.id == socialChatStore.activeGroupId,
                        noticeCount: socialChatStore.groupNoticeCountsByGroupId[conversation.id] ?? 0,
                        unreadCount: socialChatStore.visibleGroupUnreadCount(groupId: conversation.id),
                        isSnoozed: socialChatStore.isGroupSnoozed(groupId: conversation.id),
                        onOpen: { onOpen(conversation.id, conversation.name) },
                        onOpenGroupInfo: {
                            groupInfoTarget = GroupInfoTarget(
                                id: conversation.id,
                                name: conversation.name
                            )
                        },
                        onActivateTag: conversation.isMember ? {
                            socialChatStore.activateGroupTag(
                                groupId: conversation.id,
                                name: conversation.name
                            ) { ok, message in
                                recordActionFeedback(ok: ok, message: message)
                            }
                        } : nil,
                        onLeaveGroup: conversation.isMember ? {
                            pendingDestructiveAction = PendingDestructiveAction(
                                title: "Leave \(groupDisplayName)?",
                                message: "Leaving permanently removes your membership in \(groupDisplayName). This does not just close a chat session.",
                                confirmLabel: "Leave Group",
                                confirmAccessibilityLabel: "Leave group \(groupDisplayName) permanently",
                                onConfirm: {
                                    socialChatStore.leaveGroup(groupId: conversation.id) { ok, message in
                                        recordActionFeedback(ok: ok, message: message)
                                    }
                                }
                            )
                        } : nil
                    )
                }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("group_conversations_list")
        .refreshable {
            socialChatStore.refreshGroupChat()
        }
        .sheet(item: $groupInfoTarget) { target in
            GroupInfoHubSheet(
                groupId: target.id,
                groupName: target.name,
                hideResidentNames: hideResidentNames
            )
        }
        .destructiveConfirmation($pendingDestructiveAction)
    }
}

/// One group row: name, preview, Active tag badge, Live badge, notice chip,
/// and member context menu / swipe actions for Activate Tag and Leave Group.
/// The trunk's leading icon is the Groups glyph; iOS uses the
/// SF Symbol person.3.fill — the same meaning, the platform's
/// own glyph, never a copied asset. A snoozed group shows
/// " [snoozed]" after its name (mirror cycle 139 — the pc's
/// row text, verbatim: `"${info.name}$snoozedTag — …"`).
private struct GroupConversationRowView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    var hideResidentNames: Bool = false
    let conversation: GroupConversationRow
    let lastMessage: GroupChatEntry?
    let isActive: Bool
    let isActiveTag: Bool
    let noticeCount: Int
    let unreadCount: Int
    let isSnoozed: Bool
    let onOpen: () -> Void
    let onOpenGroupInfo: (() -> Void)?
    let onActivateTag: (() -> Void)?
    let onLeaveGroup: (() -> Void)?

    private var rowPlan: GroupRowAccessibilityPolicy.Plan {
        GroupRowAccessibilityPolicy.plan(
            groupId: conversation.id.uuidString,
            groupName: conversation.name,
            isTagActive: isActiveTag)
    }

    private var displayTitle: String {
        let baseName = rowPlan.displayName
        if isSnoozed {
            return AppLocalization.string(
                .groupChatNameSnoozed,
                locale: locale,
                placeholders: ["name": baseName]
            )
        }
        return baseName
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: theme.spacing(.regular)) {
                Image(systemName: "person.3.fill")
                    .foregroundStyle((isActive || isActiveTag) ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                    Text(displayTitle)
                        .linkpointFont(.body)
                        .fontWeight(
                            rowPlan.nameWeight == .bold
                                ? .bold : .semibold)
                        .lineLimit(2)
                    Text(groupChatPreview(
                        lastMessage: lastMessage,
                        isActive: isActive,
                        hideResidentNames: hideResidentNames
                    ))
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                }
                Spacer()
                if isActiveTag {
                    Text(L10n.Shell.Groups.activeBadge.key)
                        .linkpointFont(.caption)
                        .fontWeight(.bold)
                        .foregroundStyle(theme.extra.ok.color)
                        .linkpointPadding(.horizontal, .compact)
                        .linkpointPadding(.vertical, .micro)
                        .background(theme.extra.ok.color.opacity(0.18))
                        .linkpointCornerClip(.small)
                        .accessibilityLabel(L10n.Shell.Groups.activeTagA11y.key)
                        .accessibilityIdentifier(
                            GroupRowAccessibilityPolicy.identifier(
                                prefix: "group_active_tag_badge",
                                groupId: conversation.id.uuidString)
                                ?? "")
                }
                if unreadCount > 0 {
                    Text("\(unreadCount)")
                        .linkpointFont(.caption2)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .linkpointPadding(.horizontal, .compact)
                        .linkpointPadding(.vertical, .micro)
                        .background(Color.accentColor)
                        .clipShape(Capsule())
                        .accessibilityLabel(L10n.Shell.Ui.unreadMessages.formatted(in: locale, ["v1": "\(unreadCount)"]))
                }
                if noticeCount > 0 {
                    Text(AppLocalization.plural(.groupChatNoticeCount, count: noticeCount, locale: locale))
                        .linkpointFont(.caption)
                        .linkpointPadding(.horizontal, .compact)
                        .linkpointPadding(.vertical, .micro)
                        .background(Color.secondary.opacity(0.2))
                        .linkpointCornerClip(.small)
                        .accessibilityLabel(
                            AppLocalization.plural(.groupChatNoticeCountA11y, count: noticeCount, locale: locale)
                        )
                }
                if isActive {
                    Text(L10n.Shell.Groups.live.key)
                        .linkpointFont(.caption)
                        .fontWeight(.bold)
                        .linkpointPadding(.horizontal, .compact)
                        .linkpointPadding(.vertical, .micro)
                        .background(Color.accentColor.opacity(0.2))
                        .linkpointCornerClip(.small)
                        .accessibilityLabel(AppLocalization.string(.groupChatLiveBadgeA11y, locale: locale))
                }
            }
            .contentShape(Rectangle())
            .frame(minHeight: CGFloat(rowPlan.minRowHeightPt))
        }
        .buttonStyle(.plain)
        // Empty, never a shared fallback: a blank or
        // nil-UUID group has no identity to tag, and
        // the old unknown fallback collided across all
        // of them (Android 71cc31be).
        .accessibilityIdentifier(rowPlan.rowIdentifier ?? "")
        .contextMenu {
            if let onOpenGroupInfo {
                Button {
                    onOpenGroupInfo()
                } label: {
                    Label(L10n.Shell.Groups.groupInfo.key, systemImage: "info.circle")
                }
            }
            if conversation.isMember {
                if let onActivateTag {
                    Button {
                        onActivateTag()
                    } label: {
                        Label(
                            isActiveTag ? L10n.Shell.Groups.activeTag.key : L10n.Shell.Groups.activateTag.key,
                            systemImage: isActiveTag ? "checkmark.seal.fill" : "tag.fill"
                        )
                    }
                    .disabled(isActiveTag)
                }
                if let onLeaveGroup {
                    Button(role: .destructive) {
                        onLeaveGroup()
                    } label: {
                        Label {
                            Text(L10n.Shell.Groups.leaveGroup.key)
                        } icon: {
                            DirectionalIcon(.signOut)
                        }
                    }
                }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if conversation.isMember {
                if let onLeaveGroup {
                    Button(role: .destructive) {
                        onLeaveGroup()
                    } label: {
                        Label {
                            Text(L10n.Shell.Groups.leaveGroup.key)
                        } icon: {
                            DirectionalIcon(.signOut)
                        }
                    }
                    .accessibilityLabel(L10n.Shell.Groups.leaveGroupA11y.formatted(in: locale, values: ["name": displayTitle]))
                }
                if let onActivateTag, !isActiveTag {
                    Button {
                        onActivateTag()
                    } label: {
                        Label(L10n.Shell.Groups.activateTag.key, systemImage: "tag.fill")
                    }
                    .tint(.accentColor)
                    .accessibilityLabel(L10n.Shell.Groups.activateTagA11y.formatted(in: locale, values: ["name": displayTitle]))
                }
            }
        }
    }
}

/// One unanswered ChatterBox invitation: Join sends the accept
/// through the ChatSessionRequest capability (the base's
/// `acceptGroupChatInvite`); Dismiss removes it locally —
/// the protocol has no decline form for a session invitation,
/// so dismiss sends nothing (the base's own comment).
private struct GroupChatInviteRowView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore
    let invite: GroupChatInviteRow
    var hideResidentNames: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
            Text(L10n.Shell.Groups.groupChatInvitation.key)
                .linkpointFont(.body)
                .fontWeight(.semibold)
            Text(hideResidentNames
                ? "From Resident"
                : (invite.fromName.isEmpty
                    ? "From an unknown resident"
                    : "From \(invite.fromName)"))
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
            if !invite.text.isEmpty {
                Text(invite.text)
                    .linkpointFont(.subheadline)
                    .lineLimit(3)
            }
            HStack(spacing: theme.spacing(.regular)) {
                Button(L10n.Shell.Groups.join.key) {
                    socialChatStore.acceptGroupChatInvite(invite)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(minHeight: 48)
                Button(L10n.Common.dismiss.key) {
                    socialChatStore.dismissGroupChatInvite(invite)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .frame(minHeight: 48)
            }
        }
        .linkpointPadding(.vertical, .compact)
    }
}

/// One open group or ad-hoc conference session: header (back / name / status /
/// Notices toggle / Leave), the notices panel, the transcript,
/// and the composer. Opening a group session starts it lazily
/// (the trunk's LaunchedEffect(gid)); leaving closes the view.
struct GroupSessionView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(ViewerUriRouter.self) private var viewerUriRouter
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(ChatIntelligenceController.self) private var chatIntelligence

    /// `@shownames=n` (session 1483): sender names in the
    /// group/conference transcript anonymise; the group
    /// name itself is not a resident name and stays.
    private var hideResidentNames: Bool {
        RlvaUiGateDecision.decide(
            store: commerceInventoryStore.rlvaRestrictions
        ).hideNames
    }

    let groupId: UUID
    let groupName: String
    let onBack: () -> Void
    /// Switch the open session to another group (G-698-1
    /// switcher strip); defaults to staying put.
    var onSwitchGroup: (UUID, String) -> Void = { _, _ in }
    /// True when rendering an ad-hoc ChatterBox conference IM session.
    var isConference: Bool = false

    @State private var showParticipants = false
    @State private var showNotices = false
    @State private var showNoticeComposer = false
    @State private var showGroupInfo = false
    @State private var text = ""
    @State private var pendingDestructiveAction: PendingDestructiveAction?
    @State private var actionFeedback: (message: String, isError: Bool)?
    @State private var searchState = TranscriptSearchState()
    @State private var searchMatches: [TranscriptSearchMatch] = []
    @State private var showingOlderLogs = false

    private var olderLogChannelKey: String {
        isConference
            ? TranscriptSearchEngine.imChannelKey(partnerId: groupId)
            : TranscriptSearchEngine.groupChannelKey(groupId: groupId)
    }

    private func recomputeSearchMatches() {
        guard searchState.hasActiveQuery else {
            searchMatches = []
            searchState.syncMatches([])
            return
        }
        let items = TranscriptSearchEngine.searchableItems(
            from: lines,
            fallbackSenderName: nil,
            hideResidentNames: hideResidentNames
        )
        let computed = TranscriptSearchEngine.computeTranscriptSearchMatches(
            items: items,
            query: searchState.query
        )
        searchMatches = computed
        searchState.syncMatches(computed)
    }

    private var membership: GroupMembership? {
        socialChatStore.groupMemberships.first { $0.id == groupId }
    }

    private var isMember: Bool {
        membership != nil
    }

    private var isActiveTag: Bool {
        socialChatStore.activeGroupId == groupId
    }

    private var isActive: Bool {
        socialChatStore.groupChatSessions.contains { $0.id == groupId }
    }

    private var resolvedName: String {
        if let memberName = membership?.name {
            return memberName
        }
        if let sessionName = socialChatStore.groupChatSessions.first(where: { $0.id == groupId })?.name,
           !sessionName.isEmpty {
            return sessionName
        }
        if !groupName.isEmpty {
            return groupName
        }
        return isConference ? "Conference" : "—"
    }

    private var sessionStatusText: String {
        if isConference {
            return isActive ? "Conference session active" : "Starting conference session…"
        }
        return groupSessionStatus(isActive: isActive)
    }

    private var lines: [GroupChatEntry] {
        socialChatStore.groupChatEntries.filter { $0.groupId == groupId }
    }

    private var groupThreadKey: String {
        ChatIntelligenceController.groupThreadKey(groupId)
    }

    private func digestMessages(for targetGroupId: UUID) -> [ChatDigestMessage] {
        socialChatStore.groupChatEntries
            .filter { $0.groupId == targetGroupId }
            .map { entry in
                ChatDigestMessage(
                    id: entry.id,
                    senderName: hideResidentNames && !entry.outgoing ? "Resident" : entry.fromName,
                    text: entry.text,
                    timestampMs: entry.timestampMs,
                    isOutgoing: entry.outgoing,
                    isSystem: false
                )
            }
    }

    private func isLatestSenderMuted(for targetGroupId: UUID) -> Bool {
        guard let latest = socialChatStore.groupChatEntries
            .last(where: { $0.groupId == targetGroupId && !$0.outgoing }),
            let senderId = latest.fromId else {
            return false
        }
        return socialChatStore.mutedResidentIds.contains(senderId)
    }

    private func captureUnreadAndRefreshReplies(for targetGroupId: UUID, title: String) {
        let key = ChatIntelligenceController.groupThreadKey(targetGroupId)
        let messages = digestMessages(for: targetGroupId)
        let unreadCount = max(
            socialChatStore.groupUnreadCounts[targetGroupId] ?? 0,
            socialChatStore.chatUnreadCounts.groupCounts[targetGroupId] ?? 0
        )
        _ = chatIntelligence.captureAndSummarizeUnread(
            threadKey: key,
            threadTitle: title,
            messages: messages,
            unreadCount: unreadCount
        )
        chatIntelligence.requestSmartReplies(
            threadKey: key,
            recentMessages: messages,
            isPeerMuted: isLatestSenderMuted(for: targetGroupId)
        )
    }

    /// Merged group set for the bounded switcher strip
    /// (G-698-1), identical merge to the list view.
    private var switcherGroups: [GroupConversationRow] {
        mergeGroupConversations(
            memberships: socialChatStore.groupMemberships,
            activeSessionIds: socialChatStore.groupChatSessions.map(\.id),
            chatSessionIds: socialChatStore.groupChatEntries.map(\.groupId),
            notices: socialChatStore.groupNotices
        )
    }

    private var sessionNotices: [GroupNoticeRow] {
        socialChatStore.groupNotices.filter { $0.groupId == groupId }
    }

    private var mergedSessionNotices: [GroupNoticeListItem] {
        socialChatStore.mergedNotices(for: groupId)
    }

    private var canSendNotice: Bool {
        socialChatStore.canPublishGroupNotice(groupId: groupId)
    }

    private var hasPendingNoticeAttachment: Bool {
        sessionNotices.contains { $0.hasAttachment && $0.attachmentState == .available }
    }

    private var resolvedParticipantRoster: (rows: [GroupSessionParticipantRow], source: GroupSessionRosterSource) {
        socialChatStore.resolvedSessionParticipants(
            for: groupId,
            isConference: isConference,
            voiceParticipants: voiceStore.voiceParticipants,
            selfDisplayName: lifecycleStore.signedInDisplayName
        )
    }

    private var canModerateSession: Bool {
        socialChatStore.canModerateSession(sessionId: groupId, isConference: isConference)
    }

    var body: some View {
        VStack(spacing: theme.spacing(.none)) {
            VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                HStack(spacing: theme.spacing(.cozy)) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.backward")
                            .frame(minWidth: 48, minHeight: 48)
                    }
                    .accessibilityLabel(L10n.Groups.backToGroups.key)
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        HStack(spacing: theme.spacing(.compact)) {
                            Text(resolvedName)
                                .linkpointFont(.headline)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .linkpointHeading(.h1)
                            if !isConference && isActiveTag {
                                Text(L10n.Shell.Groups.activeBadge.key)
                                    .linkpointFont(.caption2)
                                    .fontWeight(.bold)
                                    .foregroundStyle(theme.extra.ok.color)
                                    .linkpointPadding(.horizontal, .compact)
                                    .linkpointPadding(.vertical, .micro)
                                    .background(theme.extra.ok.color.opacity(0.18))
                                    .linkpointCornerClip(.small)
                                    .accessibilityLabel(L10n.Shell.Groups.activeTagA11y.key)
                            }
                        }
                        Text(sessionStatusText)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    TranscriptSearchHeaderButton(
                        isOpen: searchState.isOpen,
                        accessibilityIdentifierPrefix: isConference ? "conference_session" : "group_session"
                    ) {
                        searchState.toggle()
                        recomputeSearchMatches()
                    }
                }
                WrappingFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                    Button(action: {
                        showParticipants.toggle()
                        if showParticipants, !isConference {
                            socialChatStore.refreshGroupMembers(groupId: groupId)
                        }
                    }, label: {
                        let title = L10n.Chat.participantRoster.localized(in: locale)
                        let count = resolvedParticipantRoster.rows.count
                        Label("\(title) (\(count))", systemImage: "person.2")
                            .labelStyle(.titleAndIcon)
                    })
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .accessibilityLabel(L10n.Chat.participantRoster.key)
                    .accessibilityIdentifier("group_session_participants_toggle")
                    if !isConference {
                        Button(action: { showGroupInfo = true }, label: {
                            Label(L10n.Shell.Groups.groupInfo.key, systemImage: "info.circle")
                                .labelStyle(.titleAndIcon)
                        })
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(minHeight: 48)
                        .accessibilityLabel(
                            L10n.Shell.Groups.groupInfoA11y.formatted(in: locale, values: ["name": resolvedName])
                        )
                        .accessibilityIdentifier("group_session_info_button")
                        Button(action: {
                            showNotices.toggle()
                            if showNotices {
                                socialChatStore.refreshGroupNotices(groupId: groupId)
                            }
                        }, label: {
                            Label(L10n.Shell.Ui.notices.formatted(in: locale, ["v1": "\(mergedSessionNotices.count)"]), systemImage: "megaphone")
                                .labelStyle(.titleAndIcon)
                        })
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("group_session_notices_toggle")
                        if canSendNotice {
                            Button(action: { showNoticeComposer = true }, label: {
                                Label(L10n.Shell.Groups.composeNotice.key, systemImage: "square.and.pencil")
                                    .labelStyle(.titleAndIcon)
                            })
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .frame(minHeight: 48)
                            .accessibilityLabel(L10n.Shell.Groups.composeNoticeA11y.formatted(in: locale, values: ["name": resolvedName]))
                            .accessibilityHint(L10n.Shell.Groups.composeNoticeA11yHint.key)
                            .accessibilityIdentifier("group_session_compose_notice_button")
                        }
                    }
                    if !isConference && isMember {
                        Button {
                            socialChatStore.activateGroupTag(groupId: groupId, name: resolvedName) { ok, message in
                                actionFeedback = (message, !ok)
                            }
                        } label: {
                            Label(
                                isActiveTag ? L10n.Shell.Groups.activeTag.key : L10n.Shell.Groups.activateTag.key,
                                systemImage: isActiveTag ? "checkmark.seal.fill" : "tag.fill"
                            )
                            .labelStyle(.titleAndIcon)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(minHeight: 48)
                        .disabled(isActiveTag)
                        .accessibilityLabel(
                            isActiveTag
                                ? L10n.Shell.Groups.activeTagA11y.localized(in: locale)
                                : L10n.Shell.Groups.activateTagA11y.formatted(in: locale, values: ["name": resolvedName])
                        )
                        .accessibilityIdentifier("group_session_activate_tag_button")
                    }
                    // Mirror cycle 139 (chat modernisation): the
                    // per-group snooze control — a Menu, not a desktop
                    // JOptionPane dialog. A snoozed group offers only
                    // "Turn snooze off"; an unsnoozed group offers the
                    // three Catznip durations. The group's chat still
                    // renders here while snoozed; only the notification
                    // surfaces go quiet.
                    Menu {
                        if socialChatStore.isGroupSnoozed(groupId: groupId) {
                            Button(L10n.Shell.Groups.turnSnoozeOff.key) {
                                socialChatStore.unsnoozeGroup(groupId: groupId)
                            }
                        } else {
                            Button(L10n.Shell.Groups.snoozeFor15Minutes.key) {
                                socialChatStore.snoozeGroup(groupId: groupId, durationMs: GroupSnooze.fifteenMinutesMs)
                            }
                            Button(L10n.Shell.Groups.snoozeFor30Minutes.key) {
                                socialChatStore.snoozeGroup(groupId: groupId, durationMs: GroupSnooze.thirtyMinutesMs)
                            }
                            Button(L10n.Shell.Groups.snoozeFor1Hour.key) {
                                socialChatStore.snoozeGroup(groupId: groupId, durationMs: GroupSnooze.oneHourMs)
                            }
                            Button(L10n.Shell.Groups.snoozeFor8Hours.key) {
                                socialChatStore.snoozeGroup(groupId: groupId, durationMs: GroupSnooze.eightHoursMs)
                            }
                            Button(L10n.Shell.Groups.snoozeUntilITurnIt.key) {
                                socialChatStore.snoozeGroup(groupId: groupId, durationMs: GroupSnooze.indefinite)
                            }
                        }
                    } label: {
                        Label(socialChatStore.isGroupSnoozed(groupId: groupId) ? "Snoozed" : "Snooze", systemImage: "bell.slash")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("group_session_snooze_button")
                    #if canImport(Translation)
                        if #available(iOS 17.4, macOS 14.4, visionOS 2.0, *) {
                            Button {
                                socialChatStore.toggleTranslateIncomingChat()
                            } label: {
                                Label(
                                    L10n.Settings.translateChat.key,
                                    systemImage: socialChatStore.translateIncomingChat
                                        ? "character.bubble.fill"
                                        : "character.bubble"
                                )
                                .labelStyle(.titleAndIcon)
                                .fontWeight(socialChatStore.translateIncomingChat ? .semibold : .regular)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .tint(socialChatStore.translateIncomingChat ? Color.accentColor : nil)
                            .frame(minHeight: 48)
                            .accessibilityIdentifier("group_session_translate_toggle")
                            .accessibilityLabel(L10n.Settings.translateChat.key)
                            .accessibilityAddTraits(socialChatStore.translateIncomingChat ? .isSelected : [])
                        }
                    #endif
                    if isActive {
                        Button(
                            isConference ? L10n.Shell.Groups.leave.key : L10n.Shell.Groups.closeChat.key,
                            role: .destructive
                        ) {
                            let title = isConference
                                ? "Leave \(resolvedName)?"
                                : "Close \(resolvedName) chat?"
                            let message = isConference
                                ? "Leaving exits this conference IM session and returns to Messages."
                                : "Closing chat exits only this current chat session and keeps your membership in \(resolvedName)."
                            let confirmLabel = isConference ? "Leave" : "Close Chat"
                            let confirmA11y = isConference
                                ? "Leave chat \(resolvedName)"
                                : "Close group chat session for \(resolvedName)"
                            pendingDestructiveAction = PendingDestructiveAction(
                                title: title,
                                message: message,
                                confirmLabel: confirmLabel,
                                confirmAccessibilityLabel: confirmA11y,
                                onConfirm: {
                                    socialChatStore.leaveGroupChat(groupId: groupId)
                                    onBack()
                                }
                            )
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(minHeight: 48)
                        .accessibilityLabel(
                            isConference
                                ? "Leave chat \(resolvedName)"
                                : L10n.Shell.Groups.closeChatA11y.formatted(in: locale, values: ["name": resolvedName])
                        )
                        .accessibilityIdentifier("group_session_close_chat_button")
                    }
                    if isMember {
                        Menu {
                            if !isConference {
                                Button {
                                    showGroupInfo = true
                                } label: {
                                    Label(L10n.Shell.Groups.groupInfo.key, systemImage: "info.circle")
                                }
                            }
                            Button {
                                socialChatStore.activateGroupTag(groupId: groupId, name: resolvedName) { ok, message in
                                    actionFeedback = (message, !ok)
                                }
                            } label: {
                                Label(
                                    isActiveTag ? L10n.Shell.Groups.activeTag.key : L10n.Shell.Groups.activateTag.key,
                                    systemImage: isActiveTag ? "checkmark.seal.fill" : "tag.fill"
                                )
                            }
                            .disabled(isActiveTag)
                            if canSendNotice {
                                Button {
                                    showNoticeComposer = true
                                } label: {
                                    Label(L10n.Shell.Groups.composeNotice.key, systemImage: "square.and.pencil")
                                }
                            }
                            ChatIntelligenceThreadOptOutButton(threadKey: groupThreadKey)
                            Button(role: .destructive) {
                                pendingDestructiveAction = PendingDestructiveAction(
                                    title: "Leave \(resolvedName)?",
                                    message: "Leaving permanently removes your membership in \(resolvedName). This does not just close the chat session.",
                                    confirmLabel: "Leave Group",
                                    confirmAccessibilityLabel: "Leave group \(resolvedName) permanently",
                                    onConfirm: {
                                        socialChatStore.leaveGroup(groupId: groupId) { ok, message in
                                            if ok {
                                                onBack()
                                            } else {
                                                actionFeedback = (message, true)
                                            }
                                        }
                                    }
                                )
                            } label: {
                                Label {
                                    Text(L10n.Shell.Groups.leaveGroup.key)
                                } icon: {
                                    DirectionalIcon(.signOut)
                                }
                            }
                        } label: {
                            Label(L10n.Shell.Groups.groupActions.key, systemImage: "ellipsis.circle")
                                .labelStyle(.titleAndIcon)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(minHeight: 48)
                        .accessibilityLabel(L10n.Shell.Groups.groupActionsA11y.formatted(in: locale, values: ["name": resolvedName]))
                        .accessibilityIdentifier("group_session_actions_menu")
                    } else {
                        Menu {
                            ChatIntelligenceThreadOptOutButton(threadKey: groupThreadKey)
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .linkpointFont(.title3)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel(L10n.Shell.ChatAi.threadMenuA11y.key)
                        .accessibilityIdentifier("group_session_ai_menu")
                    }
                }
                if let actionFeedback {
                    // Session 2100: ThemedInline
                    // adoption, group-session action
                    // feedback (next GroupChatView
                    // census site) via adoptionPlan
                    // (dynamic error assertive /
                    // status neutral polite, no
                    // bottom action; incumbent
                    // default .footnote kept
                    // explicit, host default is
                    // .subheadline); identifier
                    // kept; other 5 sites untouched.
                    let sessionFeedbackPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: actionFeedback.isError
                                ? .error : .status,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: actionFeedback.message,
                        tone: sessionFeedbackPlan.tone,
                        announcementOverride:
                            sessionFeedbackPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier("group_session_feedback_banner")
                }
            }
            .linkpointPadding(.horizontal, .cozy)
            .linkpointPadding(.vertical, .compact)

            if !isConference && switcherGroups.count > 1 {
                Divider()

                BoundedFlowActionRow(
                    items: switcherGroups.map { group in
                        BoundedFlowActionItem(
                            id: group.id.uuidString,
                            title: group.name,
                            isSelected: group.id == groupId,
                            accessibilityIdentifier: GroupRowAccessibilityPolicy.identifier(
                                prefix: "group_thread_switcher",
                                groupId: group.id.uuidString) ?? ""
                        )
                    },
                    overflowKind: .groupThreads
                ) { item in
                    if let group = switcherGroups.first(
                        where: { $0.id.uuidString == item.id }
                    ) {
                        onSwitchGroup(group.id, group.name)
                    }
                }
                .accessibilityIdentifier("group_thread_switcher")
            }

            if showParticipants {
                GroupSessionParticipantListView(
                    sessionId: groupId,
                    isConference: isConference,
                    participants: resolvedParticipantRoster.rows,
                    rosterSource: resolvedParticipantRoster.source,
                    canModerate: canModerateSession,
                    hideResidentNames: hideResidentNames,
                    selfAgentId: lifecycleStore.selfId
                )
                .frame(maxHeight: 320)
                .accessibilityIdentifier("group_session_participant_list")
                Divider()
            }

            if showNotices {
                GroupSessionNoticeListView(
                    groupId: groupId,
                    membership: membership,
                    groupName: resolvedName,
                    items: mergedSessionNotices,
                    canSendNotice: canSendNotice,
                    onComposeNotice: { showNoticeComposer = true }
                )
                .frame(maxHeight: 320)
                .accessibilityIdentifier("group_session_notice_list")
                Divider()
            }

            InlineTranscriptSearchBar(
                isOpen: searchState.isOpen,
                query: searchState.query,
                activeMatchIndex: searchState.activeMatchIndex,
                totalMatches: searchMatches.count,
                accessibilityIdentifierPrefix: isConference ? "conference_session" : "group_session",
                onQueryChange: { newQuery in
                    searchState.updateQuery(newQuery)
                    recomputeSearchMatches()
                },
                onPrevious: {
                    searchState.previousMatch(totalMatches: searchMatches.count)
                },
                onNext: {
                    searchState.nextMatch(totalMatches: searchMatches.count)
                },
                onClose: {
                    searchState.close()
                    searchMatches = []
                },
                onSearchOlderLogs: {
                    showingOlderLogs = true
                }
            )

            if let digestState = chatIntelligence.digestStates[groupThreadKey] {
                ChatCatchUpDigestCard(
                    state: digestState,
                    onToggleExpanded: {
                        chatIntelligence.toggleDigestExpanded(threadKey: groupThreadKey)
                    },
                    onDismiss: {
                        chatIntelligence.dismissDigest(threadKey: groupThreadKey)
                    },
                    onOpenSlurl: { slurl in
                        if let url = URL(string: slurl) {
                            _ = lifecycleStore.handleExternalSlurl(url)
                        }
                    },
                    accessibilityPrefix: "group_chat_digest_card"
                )
            }

            ChatTranscriptView(
                lines: lines,
                emptyMessage: "Group session joined. Messages sent while you are connected appear here.",
                onOpenProfile: { line in
                    let targetId = line.fromId
                        ?? (line.outgoing
                            ? lifecycleStore.selfId
                            : socialChatStore.resolveResidentId(
                                name: line.fromName,
                                selfId: lifecycleStore.selfId,
                                signedInDisplayName: lifecycleStore.signedInDisplayName
                            ))
                    guard let targetId else { return }
                    let displayName = hideResidentNames && !line.outgoing
                        ? "Resident"
                        : (line.fromName.isEmpty ? "Resident" : line.fromName)
                    socialChatStore.openProfile(id: targetId, name: displayName)
                },
                inlineLinkWiring: ChatInlineLinkWiring(
                    viewerUriRouter: viewerUriRouter,
                    socialChatStore: socialChatStore,
                    teleportStore: teleportStore,
                    lifecycleStore: lifecycleStore,
                    hideResidentNames: hideResidentNames
                ),
                announcerIdentity: ConversationAnnouncerIdentity(
                    kind: .group, conversationId: groupId
                ),
                hideResidentNames: hideResidentNames,
                keywordMatcher: KeywordAlertMatcher.compile(
                    config: voiceStore.keywordAlertConfig,
                    avatarName: lifecycleStore.signedInDisplayName
                ),
                keywordScope: .groupChat,
                keywordHighlightStyle: voiceStore.keywordAlertConfig.highlightStyle,
                searchQuery: searchState.query,
                isSearchOpen: searchState.isOpen,
                activeSearchMatch: searchState.activeMatch(in: searchMatches),
                searchNavigationRevision: searchState.navigationRevision,
                translateIncoming: socialChatStore.translateIncomingChat,
                translationAccessibilityIdentifierPrefix: "group_chat"
            )
            if !isLatestSenderMuted(for: groupId),
               let suggestions = chatIntelligence.smartReplies[groupThreadKey],
               !suggestions.isEmpty {
                SmartReplyChipStrip(suggestions: suggestions) { reply in
                    _ = socialChatStore.sendGroupChat(groupId: groupId, text: reply)
                }
            }
            ChatMessageComposerView(
                hint: "Message \(resolvedName)",
                mentionCandidatesProvider: MentionCompletion.candidatesProvider(
                    socialChatStore: socialChatStore,
                    lifecycleStore: lifecycleStore,
                    hideResidentNames: hideResidentNames
                ),
                onSend: { line in socialChatStore.sendGroupChat(groupId: groupId, text: line) }
            )
        }
        .accessibilityIdentifier("group_session_view")
        .onAppear {
            captureUnreadAndRefreshReplies(for: groupId, title: resolvedName)
            socialChatStore.markGroupRead(groupId: groupId)
            if !isConference {
                socialChatStore.openGroupChat(groupId: groupId)
            }
        }
        .onChange(of: groupId) { oldGroupId, newGroupId in
            chatIntelligence.cancelThreadJobs(
                threadKey: ChatIntelligenceController.groupThreadKey(oldGroupId)
            )
            captureUnreadAndRefreshReplies(for: newGroupId, title: resolvedName)
            socialChatStore.markGroupRead(groupId: newGroupId)
        }
        .onChange(of: lines.count) { _, _ in
            chatIntelligence.requestSmartReplies(
                threadKey: groupThreadKey,
                recentMessages: digestMessages(for: groupId),
                isPeerMuted: isLatestSenderMuted(for: groupId)
            )
        }
        .onDisappear {
            chatIntelligence.cancelThreadJobs(threadKey: groupThreadKey)
        }
        .onChange(of: hasPendingNoticeAttachment) { _, pending in
            if pending { showNotices = true }
        }
        .onChange(of: groupId) { _, _ in
            searchState.close()
            searchMatches = []
        }
        .onChange(of: lines.count) { _, _ in
            if searchState.isOpen {
                recomputeSearchMatches()
            }
        }
        .onChange(of: hideResidentNames) { _, _ in
            if searchState.isOpen {
                recomputeSearchMatches()
            }
        }
        .onKeyPress(.escape) {
            guard searchState.isOpen else { return .ignored }
            searchState.close()
            searchMatches = []
            return .handled
        }
        .sheet(isPresented: $showingOlderLogs) {
            ChatLogHistoryView(
                initialChannelKey: olderLogChannelKey,
                initialQuery: searchState.trimmedQuery
            )
            .environment(socialChatStore)
        }
        .sheet(isPresented: $showGroupInfo) {
            GroupInfoHubSheet(
                groupId: groupId,
                groupName: resolvedName,
                hideResidentNames: hideResidentNames
            )
        }
        .sheet(isPresented: $showNoticeComposer) {
            GroupNoticeComposerSheetView(
                initialGroupId: groupId,
                lockedGroupName: resolvedName,
                onSent: { message in
                    showNotices = true
                    actionFeedback = (message, false)
                }
            )
        }
        .destructiveConfirmation($pendingDestructiveAction)
    }
}

/// Collapsible participant roster panel inside `GroupSessionView` for both
/// group chats and ad-hoc conference IMs. Renders active participants with
/// separate personal mute buttons (D-VMM-5), hides all moderator controls for
/// non-moderators (D-VMM-3), reports every moderation result in an inline
/// status banner (D-VMM-7), and anonymizes remote names under RLVa
/// `@shownames=n`.
private struct GroupSessionParticipantListView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore

    let sessionId: UUID
    let isConference: Bool
    let participants: [GroupSessionParticipantRow]
    let rosterSource: GroupSessionRosterSource
    let canModerate: Bool
    let hideResidentNames: Bool
    let selfAgentId: UUID?

    @State private var pendingEjectIds: Set<UUID> = []
    @State private var confirmEjectTarget:
        GroupSessionParticipantRow?
    @State private var ejectStatus:
        GroupNoticeStatusFeedback?

    private var moderationStatus: GroupNoticeStatusFeedback? {
        socialChatStore.moderationStatusBySession[sessionId]
    }

    private var isModerationPending: Bool {
        socialChatStore.pendingModerationSessions.contains(sessionId)
    }

    private var sessionWideActions: [GroupChatModerationAction] {
        GroupChatModerationRules.sessionWideActions(canModerate: canModerate)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            HStack(spacing: theme.spacing(.cozy)) {
                let headerTitle = L10n.Chat.participantRoster.localized(in: locale)
                Text("\(headerTitle) (\(participants.count))")
                    .linkpointFont(.subheadline, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if !sessionWideActions.isEmpty {
                    Menu {
                        ForEach(sessionWideActions, id: \.self) { action in
                            Button {
                                Task {
                                    await socialChatStore.moderateSession(
                                        sessionId: sessionId,
                                        isConference: isConference,
                                        action: action
                                    )
                                }
                            } label: {
                                Label(action.menuTitle, systemImage: action.systemImage)
                            }
                        }
                    } label: {
                        Label(L10n.Shell.Voice.moderationOptions.key, systemImage: "shield.lefthalf.filled")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .disabled(isModerationPending)
                    .accessibilityIdentifier("group_session_moderation_all_menu")
                }
            }
            .linkpointPadding(.horizontal, .regular)
            .linkpointPadding(.top, .cozy)

            if let sourceNote = rosterSource.statusNote {
                Text(sourceNote)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .linkpointPadding(.horizontal, .regular)
                    .accessibilityIdentifier("group_session_participants_source_note")
            }

            if let moderationStatus {
                // Mirror cycle 1169: ThemedInline
                // adoption, group-session
                // moderation status (next
                // GroupChatView census site) via
                // adoptionPlan (dynamic error
                // assertive / status neutral
                // polite, no bottom action;
                // incumbent default .footnote
                // kept explicit, host default is
                // .subheadline); padding and
                // identifier kept; other 4 sites
                // untouched.
                let moderationPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: moderationStatus.isError
                            ? .error : .status,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: moderationStatus.message,
                    tone: moderationPlan.tone,
                    announcementOverride:
                        moderationPlan
                        .announcementOverride,
                    font: .footnote
                )
                .linkpointPadding(.horizontal, .regular)
                .accessibilityIdentifier("group_session_moderation_status_banner")
            }

            if let ejectStatus {
                // Session 2101: ThemedInline
                // adoption, group roster eject
                // status (next GroupChatView
                // census site) via adoptionPlan
                // (dynamic error assertive /
                // status neutral polite, no
                // bottom action; incumbent
                // default .footnote kept
                // explicit, host default is
                // .subheadline); padding and
                // identifier kept; other 3
                // sites untouched.
                let ejectPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: ejectStatus.isError
                            ? .error : .status,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: ejectStatus.message,
                    tone: ejectPlan.tone,
                    announcementOverride:
                        ejectPlan
                        .announcementOverride,
                    font: .footnote
                )
                .linkpointPadding(.horizontal, .regular)
                .accessibilityIdentifier("group_roster_eject_status_banner")
            }

            if participants.isEmpty {
                Text(L10n.Shell.Voice.noOneIsInVoice.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .linkpointPadding(.comfortable)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("group_session_participants_empty")
            } else {
                ScrollView {
                    LazyVStack(spacing: theme.spacing(.compact)) {
                        ForEach(participants) { row in
                            GroupSessionParticipantRowView(
                                sessionId: sessionId,
                                isConference: isConference,
                                row: row,
                                canModerate: canModerate,
                                hideResidentNames: hideResidentNames,
                                isSelf: selfAgentId == row.id,
                                isModerationPending: isModerationPending,
                                canEjectMembers: socialChatStore
                                    .canEjectFromGroup(
                                        groupId: sessionId
                                    ),
                                isEjectPending: pendingEjectIds
                                    .contains(row.id),
                                onRequestEject: {
                                    confirmEjectTarget = row
                                }
                            )
                        }
                    }
                    .linkpointPadding(.horizontal, .regular)
                    .linkpointPadding(.bottom, .cozy)
                }
            }
        }
        .background(theme.scheme.surfaceContainerLow.color)
        .confirmationDialog(
            L10n.Shell.Groups.ejectMember
                .localized(in: locale),
            isPresented: Binding(
                get: { confirmEjectTarget != nil },
                set: { if !$0 { confirmEjectTarget = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = confirmEjectTarget {
                Button(
                    L10n.Shell.Groups.ejectMember
                        .localized(in: locale),
                    role: .destructive
                ) {
                    confirmEjectTarget = nil
                    ejectStatus = nil
                    pendingEjectIds.insert(target.id)
                    socialChatStore.ejectGroupMembers(
                        groupId: sessionId,
                        memberIds: [target.id]
                    ) { outcome in
                        pendingEjectIds.remove(target.id)
                        ejectStatus =
                            GroupNoticeStatusFeedback(
                                message: outcome.message,
                                isError: !outcome.isSuccess
                            )
                    }
                }
                .accessibilityIdentifier(
                    "group_roster_eject_confirm"
                )
            }
            Button(
                L10n.Common.cancel.localized(in: locale),
                role: .cancel
            ) {
                confirmEjectTarget = nil
            }
            .accessibilityIdentifier(
                "group_roster_eject_cancel"
            )
        } message: {
            if let target = confirmEjectTarget {
                Text(
                    target.resolvedDisplayName(
                        hideResidentNames: hideResidentNames,
                        isSelf: false
                    )
                )
            }
        }
    }
}

/// One row inside `GroupSessionParticipantListView` with separate personal
/// mute controls (D-VMM-5) and moderator-only actions (D-VMM-3).
private struct GroupSessionParticipantRowView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(SocialChatStore.self) private var socialChatStore

    let sessionId: UUID
    let isConference: Bool
    let row: GroupSessionParticipantRow
    let canModerate: Bool
    let hideResidentNames: Bool
    let isSelf: Bool
    let isModerationPending: Bool
    let canEjectMembers: Bool
    let isEjectPending: Bool
    let onRequestEject: () -> Void

    private var canShowEject: Bool {
        GroupRosterEjectPolicy.canShowEject(
            isConference: isConference,
            isSelf: isSelf,
            canEjectMembers: canEjectMembers,
            isPending: isEjectPending
        )
    }

    private var displayedName: String {
        row.resolvedDisplayName(hideResidentNames: hideResidentNames, isSelf: isSelf)
    }

    private var isPersonallyMuted: Bool {
        socialChatStore.isResidentMuted(id: row.id)
    }

    private var perParticipantActions: [GroupChatModerationAction] {
        GroupChatModerationRules.perParticipantActions(canModerate: canModerate)
    }

    private var statusSummary: String? {
        var tags: [String] = []
        if row.isModerator { tags.append("Moderator") }
        if row.isSpeaking { tags.append("Speaking") }
        if row.isTextMuted { tags.append("Text muted") }
        if row.isVoiceMuted { tags.append("Voice muted") }
        return tags.isEmpty ? nil : tags.joined(separator: " • ")
    }

    var body: some View {
        HStack(spacing: theme.spacing(.cozy)) {
            VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                Text(displayedName)
                    .linkpointFont(.body, weight: row.isSpeaking ? .semibold : .regular)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let statusSummary {
                    Text(statusSummary)
                        .linkpointFont(.caption)
                        .foregroundStyle(
                            row.isTextMuted || row.isVoiceMuted
                                ? theme.extra.warn.color
                                : row.isSpeaking ? theme.extra.ok.color : .secondary
                        )
                }
            }
            Spacer(minLength: 0)

            if !isSelf {
                Button(isPersonallyMuted ? L10n.Shell.Voice.unmuteForMe.key : L10n.Shell.Voice.muteForMeOnly.key) {
                    if isPersonallyMuted {
                        _ = socialChatStore.unmuteResident(agentId: row.id, name: displayedName)
                    } else {
                        _ = socialChatStore.muteResident(agentId: row.id, name: displayedName)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .frame(minHeight: 48)
                .accessibilityIdentifier(
                    GroupRowAccessibilityPolicy.identifier(
                        prefix: "group_session_participant_personal_mute",
                        groupId: row.id.uuidString) ?? "")
            }

            if !perParticipantActions.isEmpty || canShowEject {
                Menu {
                    ForEach(perParticipantActions, id: \.self) { action in
                        Button {
                            Task {
                                await socialChatStore.moderateSession(
                                    sessionId: sessionId,
                                    isConference: isConference,
                                    action: action,
                                    targetAgentId: row.id,
                                    targetDisplayName: displayedName
                                )
                            }
                        } label: {
                            Label(action.menuTitle, systemImage: action.systemImage)
                        }
                    }
                    if canShowEject {
                        Button(role: .destructive) {
                            onRequestEject()
                        } label: {
                            Label(
                                L10n.Shell.Groups.ejectMember.key,
                                systemImage: "person.badge.minus"
                            )
                        }
                        .accessibilityIdentifier(
                            GroupRowAccessibilityPolicy.identifier(
                                prefix: "group_roster_eject",
                                groupId: row.id.uuidString) ?? "")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(minWidth: 48, minHeight: 48)
                }
                .disabled(isModerationPending)
                .accessibilityLabel(L10n.Shell.Voice.moderationOptions.key)
                .accessibilityIdentifier(
                    GroupRowAccessibilityPolicy.identifier(
                        prefix: "group_session_participant_mod_menu",
                        groupId: row.id.uuidString) ?? "")
            }
        }
        .linkpointPadding(.horizontal, .regular)
        .linkpointPadding(.vertical, .compact)
        .background(theme.scheme.surface.color)
        .linkpointCornerClip(.small)
        .contextMenu {
            if !perParticipantActions.isEmpty {
                Menu(L10n.Shell.Voice.moderationOptions.key) {
                    ForEach(perParticipantActions, id: \.self) { action in
                        Button {
                            Task {
                                await socialChatStore.moderateSession(
                                    sessionId: sessionId,
                                    isConference: isConference,
                                    action: action,
                                    targetAgentId: row.id,
                                    targetDisplayName: displayedName
                                )
                            }
                        } label: {
                            Label(action.menuTitle, systemImage: action.systemImage)
                        }
                    }
                }
            }
            if canShowEject {
                Button(role: .destructive) {
                    onRequestEject()
                } label: {
                    Label(
                        L10n.Shell.Groups.ejectMember.key,
                        systemImage: "person.badge.minus"
                    )
                }
            }
        }
    }
}

/// The notices panel inside a session: per-group receive-notices toggle,
/// refresh control, optional compose button for authorized officers, inline
/// status feedback, tappable historical summary rows, and full notice cards
/// deduplicated by notice UUID.
private struct GroupSessionNoticeListView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore
    let groupId: UUID
    let membership: GroupMembership?
    let groupName: String
    let items: [GroupNoticeListItem]
    let canSendNotice: Bool
    let onComposeNotice: () -> Void

    private var isLoadingList: Bool {
        socialChatStore.loadingNoticeListGroupIds.contains(groupId)
    }

    private var statusFeedback: GroupNoticeStatusFeedback? {
        socialChatStore.noticeStatusByGroup[groupId]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            if let membership, socialChatStore.supportsSetGroupAcceptNotices {
                AccessibleSwitchRow(
                    title: L10n.Shell.Groups.receiveNotices.localized(in: locale),
                    isOn: Binding(
                        get: { membership.acceptNotices },
                        set: { enabled in
                            _ = socialChatStore.setGroupAcceptNotices(
                                groupId: groupId,
                                acceptNotices: enabled
                            )
                        }
                    ),
                    summary: L10n.Shell.Groups.receiveNoticesSummary.localized(in: locale),
                    accessibilityIdentifier: "group_session_receive_notices_toggle"
                )
                .linkpointPadding(.horizontal, .regular)
                .linkpointPadding(.top, .cozy)
            }

            HStack(spacing: theme.spacing(.cozy)) {
                if socialChatStore.supportsRequestGroupNotices {
                    Button {
                        socialChatStore.refreshGroupNotices(groupId: groupId)
                    } label: {
                        Label(L10n.Shell.Groups.refreshNotices.key, systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .disabled(isLoadingList)
                    .accessibilityHint(L10n.Shell.Groups.refreshNoticesA11yHint.key)
                    .accessibilityIdentifier("group_session_notices_refresh_button")
                }

                if canSendNotice {
                    Button {
                        onComposeNotice()
                    } label: {
                        Label(L10n.Shell.Groups.newNotice.key, systemImage: "square.and.pencil")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .accessibilityLabel(L10n.Shell.Groups.composeNoticeA11y.formatted(in: locale, values: ["name": groupName]))
                    .accessibilityIdentifier("group_session_notices_compose_button")
                }

                Spacer(minLength: 0)
            }
            .linkpointPadding(.horizontal, .regular)
            .padding(.top, membership != nil && socialChatStore.supportsSetGroupAcceptNotices ? 0 : 8)

            if isLoadingList {
                AccessibleLoadingRow(
                    L10n.Shell.Groups.loadingNotices.localized(in: locale),
                    font: .footnote
                )
                .linkpointPadding(.horizontal, .regular)
                .accessibilityIdentifier("group_session_notices_loading")
            }

            if let statusFeedback {
                // Mirror cycle 1170 (iOS):
                // ThemedInline adoption, group
                // session notices status (next
                // GroupChatView census site)
                // via adoptionPlan (dynamic
                // error assertive / status
                // neutral polite, no bottom
                // action; incumbent default
                // .footnote kept explicit, host
                // default is .subheadline);
                // padding and identifier kept;
                // loading/readonly siblings and
                // other 2 sites untouched.
                let noticesPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: statusFeedback.isError
                            ? .error : .status,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: statusFeedback.message,
                    tone: noticesPlan.tone,
                    announcementOverride:
                        noticesPlan
                        .announcementOverride,
                    font: .footnote
                )
                .linkpointPadding(.horizontal, .regular)
                .accessibilityIdentifier("group_session_notices_status")
            }

            if !canSendNotice {
                Text(L10n.Shell.Groups.noticesReadOnlyHint.key)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .linkpointPadding(.horizontal, .regular)
                    .accessibilityIdentifier("group_session_notices_readonly_hint")
            }

            if items.isEmpty && !isLoadingList {
                Text(AppLocalization.string("group.notices.empty_session", locale: locale, placeholders: ["name": groupName]))
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .linkpointPadding(.comfortable)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if !items.isEmpty {
                ScrollView {
                    LazyVStack(spacing: theme.spacing(.cozy)) {
                        ForEach(items) { item in
                            switch item {
                            case .full(let notice):
                                GroupNoticeCardView(notice: notice, showGroupName: false)
                            case .summary(let summary):
                                GroupNoticeSummaryRowView(
                                    summary: summary,
                                    showGroupName: false,
                                    minTouchHeight: 48,
                                    isLoading: socialChatStore.loadingNoticeDetailIds.contains(summary.id)
                                ) {
                                    socialChatStore.requestGroupNoticeDetail(
                                        noticeId: summary.id,
                                        groupId: groupId
                                    )
                                }
                            }
                        }
                    }
                    .linkpointPadding(.regular)
                }
            }
        }
        .background(Color.secondary.opacity(0.08))
    }
}

/// Tappable historical group notice summary row showing attachment indicator,
/// subject, sender, date, and per-row detail-fetch loading state.
struct GroupNoticeSummaryRowView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    let summary: GroupNoticeSummaryRow

    /// `@shownames=n` (session 1484), read live so every
    /// host (session panel, docked notices) gates alike.
    private var hideResidentNames: Bool {
        RlvaUiGateDecision.decide(
            store: commerceInventoryStore.rlvaRestrictions
        ).hideNames
    }

    var showGroupName: Bool = true
    var minTouchHeight: CGFloat = 48
    let isLoading: Bool
    let onTap: () -> Void

    private var displaySubject: String {
        summary.subject.isEmpty
            ? L10n.Shell.Docked.groupNotice.localized(in: locale)
            : summary.subject
    }

    private var metaLine: String {
        var parts = ""
        if showGroupName {
            parts += (summary.groupName.isEmpty ? "—" : summary.groupName) + " · "
        }
        parts += "From " + shownamesDisplaySender(
            summary.fromName,
            hideResidentNames: hideResidentNames,
            emptyFallback: "—"
        )
        return parts
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                HStack(alignment: .firstTextBaseline, spacing: theme.spacing(.compact)) {
                    if summary.hasAttachment {
                        Image(systemName: "paperclip")
                            .linkpointFont(.caption)
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                    }
                    Text(displaySubject)
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Text(Date(timeIntervalSince1970: TimeInterval(summary.timestampMs) / 1000), format: .dateTime)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: theme.spacing(.cozy)) {
                    Text(metaLine)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    if summary.hasAttachment, let assetType = summary.attachmentAssetType {
                        Text(AssetTypeLabels.localized(in: locale).label(for: assetType))
                            .linkpointFont(.caption2)
                            .linkpointPadding(.horizontal, .compact)
                            .linkpointPadding(.vertical, .micro)
                            .background(Color.secondary.opacity(0.18))
                            .linkpointCornerClip(.small)
                    }
                }

                if isLoading {
                    AccessibleLoadingRow(
                        L10n.Shell.Groups.loadingNoticeDetail.localized(in: locale),
                        font: .caption
                    )
                } else {
                    Text(L10n.Shell.Groups.tapToLoadNotice.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .linkpointPadding(.regular)
            .frame(maxWidth: .infinity, minHeight: minTouchHeight, alignment: .leading)
            .background(Color.secondary.opacity(0.12))
            .linkpointCornerClip(.medium)
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
        .accessibilityIdentifier(
            GroupRowAccessibilityPolicy.identifier(
            prefix: "group_notice_summary",
            groupId: summary.id.uuidString) ?? "")
    }
}

// MARK: - Group notice composer sheet

/// Role- and capability-gated SwiftUI composer sheet for officers with
/// `GP_NOTICES_SEND` to publish a text or copy+transfer inventory-attached
/// group notice (dialog 32).
struct GroupNoticeComposerSheetView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let initialGroupId: UUID?
    var lockedGroupName: String?
    var onSent: ((String) -> Void)?

    @State private var selectedGroupId: UUID?
    @State private var subject = ""
    @State private var messageBody = ""
    @State private var selectedAttachment: InventoryItemInfo?
    @State private var showAttachmentPicker = false
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var didSend = false

    private var authorizedGroups: [GroupMembership] {
        socialChatStore.authorizedNoticeGroups
    }

    private var activeGroupId: UUID? {
        selectedGroupId ?? initialGroupId ?? authorizedGroups.first?.id
    }

    private var activeGroupName: String {
        if let lockedGroupName, !lockedGroupName.isEmpty {
            return lockedGroupName
        }
        if let activeGroupId,
           let match = socialChatStore.groupMemberships.first(where: { $0.id == activeGroupId }) {
            return match.name
        }
        return "—"
    }

    private var subjectByteCount: Int {
        GroupNoticeComposerValidation.subjectUtf8ByteCount(subject)
    }

    private var bodyByteCount: Int {
        GroupNoticeComposerValidation.bodyUtf8ByteCount(messageBody)
    }

    private var validationResult: GroupNoticeComposerValidation.ValidationResult {
        GroupNoticeComposerValidation.validate(subject: subject, body: messageBody)
    }

    private var isValidDraft: Bool {
        guard let activeGroupId else { return false }
        if case .valid = validationResult {
            return lifecycleStore.hasLiveSession
                && socialChatStore.canPublishGroupNotice(groupId: activeGroupId)
        }
        return false
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing(.relaxed)) {
                if !lifecycleStore.hasLiveSession {
                    // Mirror cycle 1168: ThemedInline
                    // adoption, notice-composer offline
                    // error (first GroupChatView census
                    // site) via adoptionPlan (.error,
                    // assertive, no announcement
                    // override, no bottom action);
                    // incumbent default .footnote kept
                    // explicit (host default is
                    // .subheadline); identifier kept;
                    // other 7 sites untouched.
                    let offlinePlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: "Not connected. "
                            + "Reconnect to send a "
                            + "group notice.",
                        tone: offlinePlan.tone,
                        announcementOverride:
                            offlinePlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier("group_notice_composer_offline_banner")
                }

                if lockedGroupName == nil && authorizedGroups.count > 1 {
                    VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                        Text(L10n.Shell.Groups.noticeGroupPicker.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        Picker(
                            L10n.Shell.Groups.noticeGroupPicker.localized(in: locale),
                            selection: Binding(
                                get: { activeGroupId ?? authorizedGroups[0].id },
                                set: { selectedGroupId = $0 }
                            )
                        ) {
                            ForEach(authorizedGroups) { group in
                                Text(group.name).tag(group.id)
                            }
                        }
                        .pickerStyle(.menu)
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("group_notice_composer_group_picker")
                    }
                } else {
                    Text(activeGroupName)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                        .accessibilityIdentifier("group_notice_composer_group_name")
                }

                VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                    // Bevel per-field adoption
                    // (session 2196): the
                    // group-notice composer
                    // subject well takes the
                    // s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true -- this
                    // field has no disabled
                    // gate; only the send
                    // button gates on draft
                    // validity), host on the
                    // field control, caption
                    // label outside the
                    // overlay, per field not
                    // to the composer section.
                    // The s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is
                    // decorative and
                    // hit-test-transparent,
                    // label, prompt, binding,
                    // identifier, minHeight
                    // and rounded-border style
                    // untouched.
                    AccessibleLabeledTextField(
                        L10n.Shell.Groups.noticeSubjectLabel.key,
                        text: $subject,
                        prompt: L10n.Shell.Groups.noticeSubjectPlaceholder.key,
                        accessibilityIdentifier: "group_notice_subject_field",
                        minHeight: 48,
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .textFieldStyle(.roundedBorder)
                    HStack {
                        Spacer()
                        Text("\(subjectByteCount)/\(GroupNoticeComposerValidation.maxSubjectUtf8Bytes)")
                            .linkpointFont(.caption2)
                            .foregroundStyle(
                                subjectByteCount > GroupNoticeComposerValidation.maxSubjectUtf8Bytes
                                    ? theme.scheme.error.color
                                    : Color.secondary
                            )
                    }
                }

                VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                    // Bevel per-field adoption
                    // (session 2197): the
                    // group-notice composer
                    // message well takes the
                    // s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true -- this
                    // field has no disabled
                    // gate; only the send
                    // button gates on draft
                    // validity), host on the
                    // field control, caption
                    // label outside the
                    // overlay, per field not
                    // to the composer section.
                    // The s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is
                    // decorative and
                    // hit-test-transparent,
                    // label, prompt, binding,
                    // axis, identifier,
                    // minHeight, line limit
                    // and rounded-border style
                    // untouched.
                    AccessibleLabeledTextField(
                        L10n.Shell.Groups.noticeMessageLabel.key,
                        text: $messageBody,
                        prompt: L10n.Shell.Groups.noticeMessagePlaceholder.key,
                        axis: .vertical,
                        accessibilityIdentifier: "group_notice_message_field",
                        minHeight: 96,
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .lineLimit(4 ... 8)
                    .textFieldStyle(.roundedBorder)
                    HStack {
                        Spacer()
                        Text("\(bodyByteCount)/\(GroupNoticeComposerValidation.maxBodyUtf8Bytes)")
                            .linkpointFont(.caption2)
                            .foregroundStyle(
                                bodyByteCount > GroupNoticeComposerValidation.maxBodyUtf8Bytes
                                    ? theme.scheme.error.color
                                    : Color.secondary
                            )
                    }
                }

                attachmentSection

                if let statusMessage {
                    // Session 2102 (iOS):
                    // ThemedInline adoption, group
                    // notice composer status
                    // (next GroupChatView census
                    // site) via adoptionPlan
                    // (dynamic error assertive /
                    // status neutral polite, no
                    // bottom action; incumbent
                    // default .footnote kept
                    // explicit, host default is
                    // .subheadline); conditional
                    // identifier kept; send
                    // button sibling and other
                    // site untouched.
                    let noticePlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: statusIsError
                                ? .error : .status,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: statusMessage,
                        tone: noticePlan.tone,
                        announcementOverride:
                            noticePlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier(statusIsError ? "group_notice_error_banner" : "group_notice_status_banner")
                }

                Button(action: submitNotice) {
                    Label(L10n.Shell.Groups.sendNotice.key, systemImage: "paperplane.fill")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!isValidDraft || didSend)
                .accessibilityLabel(L10n.Shell.Groups.sendNoticeA11y.formatted(in: locale, values: ["name": activeGroupName]))
                .accessibilityIdentifier("group_notice_send_button")
            }
            .linkpointPadding(.relaxed)
        }
        .linkpointFormSurface()
        .linkpointSheetChrome(
            title: L10n.Shell.Groups.noticeComposerTitle,
            dismissLabel: L10n.Common.cancel,
            dismissPlacement: .cancellationAction
        )
        .accessibilityIdentifier("group_notice_composer_sheet")
        .onAppear {
            if selectedGroupId == nil {
                selectedGroupId = initialGroupId ?? authorizedGroups.first?.id
            }
        }
        .sheet(isPresented: $showAttachmentPicker) {
            InventoryAssetPickerSheetView(
                filterMode: .noticeAttachment,
                title: L10n.Shell.Groups.attachInventoryItem.localized(in: locale),
                onSelectItem: { item in
                    selectedAttachment = item
                    statusMessage = nil
                    statusIsError = false
                },
                onDismiss: {
                    showAttachmentPicker = false
                }
            )
            .environment(commerceInventoryStore)
        }
    }

    private var attachmentSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            Text(L10n.Shell.Groups.noticeAttachmentSection.key)
                .linkpointFont(.subheadline)
                .fontWeight(.semibold)
                .linkpointHeading(.h2)

            if let item = selectedAttachment {
                HStack(spacing: theme.spacing(.regular)) {
                    Image(systemName: "paperclip")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(item.name)
                            .linkpointFont(.body)
                            .lineLimit(2)
                        Text(assetTypeLabel(for: item.assetType))
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button {
                        selectedAttachment = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(minWidth: 48, minHeight: 48)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Shell.Groups.clearAttachment.key)
                    .accessibilityHint(L10n.Shell.Groups.clearAttachmentHint.key)
                    .accessibilityIdentifier("group_notice_clear_attachment_button")
                }
                .linkpointPadding(.horizontal, .regular)
                .linkpointPadding(.vertical, .cozy)
                .background(Color.secondary.opacity(0.12), in: theme.roundedRectangle(.small))
                .accessibilityIdentifier("group_notice_selected_attachment")
            } else {
                Button {
                    showAttachmentPicker = true
                } label: {
                    Label(L10n.Shell.Groups.attachInventoryItem.key, systemImage: "paperclip")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityLabel(L10n.Shell.Groups.attachInventoryItem.key)
                .accessibilityHint(L10n.Shell.Groups.attachInventoryItemHint.key)
                .accessibilityIdentifier("group_notice_attach_item_button")
            }
        }
    }

    private func submitNotice() {
        guard let targetGroupId = activeGroupId else {
            statusIsError = true
            statusMessage = "Select a group before sending."
            return
        }
        let outcome = socialChatStore.publishGroupNotice(
            groupId: targetGroupId,
            subject: subject,
            body: messageBody,
            attachmentItemId: selectedAttachment?.id
        )
        switch outcome {
        case .sent:
            didSend = true
            statusIsError = false
            let sentText = L10n.Shell.Groups.noticeSentStatus.localized(in: locale)
            statusMessage = sentText
            onSent?(sentText)
            // Mirror c767 guard: dismiss only on a successful
            // send; every other outcome keeps the draft open.
            if GroupNoticeSendGuardPolicy.shouldDismiss(
                sendSucceeded: outcome == .sent
            ) {
                dismiss()
            }
        case .invalidInput(let reason):
            statusIsError = true
            statusMessage = reason
        case .unauthorized:
            statusIsError = true
            statusMessage = L10n.Shell.Groups.noticeUnauthorizedError.localized(in: locale)
        case .unsupported:
            statusIsError = true
            statusMessage = L10n.Shell.Groups.noticeUnsupportedError.localized(in: locale)
        case .failed(let reason):
            statusIsError = true
            statusMessage = reason
        }
    }
}

// MARK: - Group notice card

/// One received group notice (dialog 32), verbatim from the
/// trunk's `GroupNoticeCard`: subject + time, "Group · From
/// sender", body, the attachment block (Save Attachment /
/// Decline while available, the answered state after), and the
/// .ics export row — filled "Add Event (.ics)" when the notice
/// looks like an event, plain "Export .ics" otherwise. Export
/// shares a temp .ics file through ShareLink; the file is written
/// fresh on every tap, never cached as a calendar event.
struct GroupNoticeCardView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(EventReminderStore.self) private var eventReminderStore
    @Environment(EventReminderNotificationCoordinator.self) private var reminderNotifications
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(ViewerUriRouter.self) private var viewerUriRouter
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    /// `@shownames=n` (session 1484), read live so every
    /// host (session panel, docked notices) gates alike.
    private var hideResidentNames: Bool {
        RlvaUiGateDecision.decide(
            store: commerceInventoryStore.rlvaRestrictions
        ).hideNames
    }

    let notice: GroupNoticeRow
    var showGroupName: Bool = true

    @State private var calendarSavePayload: EventCalendarPayload?
    @State private var showReminderLeadTimeDialog = false
    @State private var statusFeedback: EventReminderScheduleFeedback?

    private var isEventLike: Bool {
        GroupIcs.looksLikeEventNotice(subject: notice.subject, body: notice.body)
    }

    private var reminderId: String {
        ScheduledEventReminder.groupNoticeId(for: notice.id)
    }

    private var displaySubject: String {
        notice.subject.isEmpty ? "Group Notice" : notice.subject
    }

    private var metaLine: String {
        var parts = ""
        if showGroupName {
            parts += (notice.groupName.isEmpty ? "—" : notice.groupName) + " · "
        }
        parts += "From " + shownamesDisplaySender(
            notice.fromName,
            hideResidentNames: hideResidentNames,
            emptyFallback: "—"
        )
        return parts
    }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            HStack(alignment: .firstTextBaseline) {
                Text(displaySubject)
                    .linkpointFont(.subheadline)
                    .fontWeight(.bold)
                    .linkpointHeading(.h3)
                Spacer()
                Text(Date(timeIntervalSince1970: TimeInterval(notice.timestampMs) / 1000), format: .dateTime)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(metaLine)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            if !notice.body.isEmpty {
                Text(notice.body)
                    .linkpointFont(.body)
                let noticeLinks = InlineChatLinkParser.parse(notice.body)
                if !noticeLinks.isEmpty {
                    SharedLinkListView(
                        links: noticeLinks,
                        labelProvider: { span in
                            viewerUriRouter.cachedEntityLabel(
                                for: span,
                                socialChatStore: socialChatStore,
                                teleportStore: teleportStore
                            )
                        },
                        onTapLink: { span in
                            viewerUriRouter.openInlineLink(
                                span,
                                senderName: hideResidentNames || notice.fromName.isEmpty
                                    ? nil : notice.fromName,
                                body: notice.body,
                                socialChatStore: socialChatStore,
                                teleportStore: teleportStore,
                                lifecycleStore: lifecycleStore
                            )
                        }
                    )
                }
            }
            if notice.hasAttachment {
                GroupNoticeAttachmentView(notice: notice)
            }
            if isEventLike {
                let hasReminder = eventReminderStore.hasReminder(forId: reminderId)
                HStack(spacing: theme.spacing(.cozy)) {
                    Button {
                        calendarSavePayload = EventCalendarPayload.fromGroupNotice(notice)
                    } label: {
                        Label(L10n.Shell.Calendar.saveToCalendar.key, systemImage: "calendar.badge.plus")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier(
                        GroupRowAccessibilityPolicy.identifier(
                        prefix: "notice_save_calendar",
                        groupId: notice.id.uuidString) ?? "")
                    .accessibilityLabel(
                        L10n.Shell.Calendar.saveToCalendarA11y.formatted(
                            in: locale,
                            values: ["name": displaySubject]
                        )
                    )

                    Button {
                        showReminderLeadTimeDialog = true
                    } label: {
                        Label(
                            hasReminder ? L10n.Shell.Calendar.reminderSet.key : L10n.Shell.Calendar.remindMe.key,
                            systemImage: hasReminder ? "bell.badge.fill" : "bell.badge"
                        )
                        .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityIdentifier(
                        GroupRowAccessibilityPolicy.identifier(
                        prefix: "notice_remind_me",
                        groupId: notice.id.uuidString) ?? "")
                    .accessibilityLabel(
                        (hasReminder ? L10n.Shell.Calendar.reminderSetA11y : L10n.Shell.Calendar.remindMeA11y)
                            .formatted(in: locale, values: ["name": displaySubject])
                    )
                }

                if let statusFeedback {
                    // Session 2103 (iOS):
                    // ThemedInline adoption,
                    // group notice detail status
                    // feedback (last GroupChatView
                    // census site) via
                    // adoptionPlan (dynamic
                    // bannerRole: status neutral
                    // polite, warning assertive
                    // override, error assertive,
                    // no bottom action;
                    // incumbent .footnote kept
                    // explicit, host default is
                    // .subheadline); no
                    // identifier existed, none
                    // invented; remind-me and
                    // notifications-denied
                    // siblings untouched.
                    let noticeDetailPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: statusFeedback.tone
                                .bannerRole,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: statusFeedback.message,
                        tone: noticeDetailPlan.tone,
                        announcementOverride:
                            noticeDetailPlan
                            .announcementOverride,
                        font: .footnote
                    )
                }

                if reminderNotifications.authorizationState == .denied {
                    EventReminderNotificationsDeniedBanner(
                        accessibilityIdentifier: GroupRowAccessibilityPolicy.identifier(
                            prefix: "notice_notifications_denied",
                            groupId: notice.id.uuidString) ?? "",
                        settingsButtonIdentifier: GroupRowAccessibilityPolicy.identifier(
                            prefix: "notice_notifications_settings",
                            groupId: notice.id.uuidString) ?? ""
                    )
                }
            }
            HStack {
                Spacer()
                let transferable = GroupNoticeIcsTransferable(notice: notice)
                if transferable.canExport {
                    let previewTitle = displaySubject
                    ShareLink(
                        item: transferable,
                        preview: SharePreview(previewTitle, image: Image(systemName: "calendar"))
                    ) {
                        Label(
                            isEventLike ? L10n.Shell.Groups.addEventIcs.key : L10n.Shell.Groups.exportIcs.key,
                            systemImage: "calendar"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier(
                        GroupRowAccessibilityPolicy.identifier(
                        prefix: "notice_export_ics",
                        groupId: notice.id.uuidString) ?? "")
                }
            }
        }
        .linkpointPadding(.comfortable)
        .background(Color.secondary.opacity(0.12))
        .linkpointCornerClip(.medium)
        .accessibilityIdentifier(
            GroupRowAccessibilityPolicy.identifier(
            prefix: "group_notice_card",
            groupId: notice.id.uuidString) ?? "")
        .sheet(item: $calendarSavePayload) { payload in
            NativeCalendarSaveSheet(payload: payload) { result in
                if result == .saved {
                    statusFeedback = EventReminderScheduleFeedback(
                        message: L10n.Shell.Calendar.calendarSaved.localized(in: locale),
                        tone: .status
                    )
                }
            }
        }
        .task {
            if isEventLike {
                _ = await reminderNotifications.refreshAuthorizationStatus()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard isEventLike, newPhase == .active else { return }
            Task {
                _ = await reminderNotifications.refreshAuthorizationStatus()
            }
        }
        .confirmationDialog(
            L10n.Shell.Calendar.chooseLeadTime.localized(in: locale),
            isPresented: $showReminderLeadTimeDialog,
            titleVisibility: .visible
        ) {
            ForEach(EventReminderLeadTime.allCases) { leadTime in
                Button(leadTime.labelKey.localized(in: locale)) {
                    let reminder = ScheduledEventReminder.fromGroupNotice(
                        notice,
                        leadTime: leadTime
                    )
                    Task {
                        let result = await reminderNotifications.scheduleReminder(
                            reminder,
                            in: eventReminderStore,
                            locale: locale
                        )
                        statusFeedback = result.feedback(locale: locale)
                    }
                }
            }
            if eventReminderStore.hasReminder(forId: reminderId) {
                Button(L10n.Shell.Calendar.cancelReminder.localized(in: locale), role: .destructive) {
                    eventReminderStore.cancel(id: reminderId)
                }
            }
        }
    }
}

/// The attachment block of a notice card: the item name + type,
/// then Save Attachment / Decline while the attachment is
/// available, or the answered state ("Saved to Inventory" /
/// "Declined") after. The answer goes through the base's
/// `respondToGroupNoticeAttachment` (dialog 33 / 34); the state
/// shown is the shell-local one (the base keeps none).
private struct GroupNoticeAttachmentView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore
    let notice: GroupNoticeRow

    private var localizedAttachmentTypeLabel: String? {
        guard notice.hasAttachment else { return nil }
        return AssetTypeLabels.localized(in: locale).label(
            for: notice.attachmentAssetType ?? -1
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
            HStack(spacing: theme.spacing(.cozy)) {
                Image(systemName: "paperclip")
                    .accessibilityHidden(true)
                Text(L10n.Shell.Ui.label2.formatted(in: locale, ["v1": "\(notice.attachmentName ?? localizedAttachmentTypeLabel ?? "Attachment")", "v2": "\(localizedAttachmentTypeLabel ?? "Item")"]))
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                switch notice.attachmentState {
                case .accepted:
                    Text(L10n.Shell.Groups.savedToInventory.key)
                        .linkpointFont(.caption)
                        .fontWeight(.bold)
                        .foregroundStyle(Color.accentColor)
                case .declined:
                    Text(L10n.Shell.Groups.declined.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                case .available:
                    EmptyView()
                }
            }
            if notice.attachmentState == .available {
                HStack(spacing: theme.spacing(.cozy)) {
                    Button(L10n.Shell.Groups.saveAttachment.key) {
                        socialChatStore.answerGroupNoticeAttachment(notice: notice, accept: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier(
                        GroupRowAccessibilityPolicy.identifier(
                        prefix: "notice_accept_attachment",
                        groupId: notice.id.uuidString) ?? "")
                    Button(L10n.Common.decline.key) {
                        socialChatStore.answerGroupNoticeAttachment(notice: notice, accept: false)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier(
                        GroupRowAccessibilityPolicy.identifier(
                        prefix: "notice_decline_attachment",
                        groupId: notice.id.uuidString) ?? "")
                }
            }
        }
        .linkpointPadding(.regular)
        .background(Color.secondary.opacity(0.15))
        .linkpointCornerClip(.small)
    }
}

private extension GroupNoticeRow {
    /// The attachment's type word (nil when there is no
    /// attachment) — the trunk's `attachmentTypeLabel`.
    var attachmentTypeLabel: String? {
        guard hasAttachment else { return nil }
        return assetTypeLabel(for: attachmentAssetType ?? -1)
    }
}

// MARK: - Pending offers banner

/// The interactive pending-offers banner, verbatim from the
/// trunk's `OffersBanner` (InfoScreens.kt): the first waiting
/// offer, its badge title, its per-kind body, the fee badge on a
/// paid invitation, "1 of N" when more wait, and Accept /
/// Decline. There is NO Block button on iOS (O82-2): the base
/// has no mute-entity verb, so declining is the only honest
/// action the banner can offer; the trunk's Block (decline +
/// mute) is a base follow-up, not a button that does half its job.
/// ScriptDialog offers never reach this banner — their sheet
/// already presents them; ScriptPermissions / LoadUrl offers
/// have no banner UI yet (O82-3) and are filtered out by the
/// bridge, never rendered as another kind.
struct PendingOffersBannerView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.hudMeasuredTopSlots) private var hudMeasuredTopSlots
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    /// `@shownames=n` (session 1484): offer senders
    /// anonymise in the banner body and its VoiceOver
    /// announcement; a scripted-object inventory sender
    /// keeps its object name, as in local chat.
    private var hideResidentNames: Bool {
        RlvaUiGateDecision.decide(
            store: commerceInventoryStore.rlvaRestrictions
        ).hideNames
    }

    /// c1133: banner sender through the s2045 policy --
    /// localized anonymous-resident label under
    /// `@shownames=n` (was hardcoded "Resident"), dash
    /// for a blank sender (was "Unknown"); a scripted-
    /// object (task) inventory sender keeps its name.
    private func displaySender(_ name: String, fromTask: Bool = false) -> String {
        RlvaOfferNameRedactionPolicy.offerDisplaySender(
            fromName: name,
            isTaskInventoryOffer: fromTask,
            hideNames: hideResidentNames,
            anonymousResidentLabel: AppLocalization.string(
                RlvaOfferNameRedactionPolicy.anonymousResidentKey,
                locale: locale
            )
        )
    }

    /// `@tplure=n` (session 1518): a blocked lure stays
    /// visible with its reason and Accept disabled;
    /// Decline stays available. A per-sender exception
    /// re-enables Accept. Teleport requests are not
    /// lures and are never gated here.
    private func lureBlockedNotice(
        for offer: PendingOfferRow
    ) -> String? {
        guard case .lure(_, let fromId, _, _) = offer else {
            return nil
        }
        return RlvaUiGateDecision.teleportLureBlockedNotice(
            store: commerceInventoryStore.rlvaRestrictions,
            senderId: fromId,
            locale: locale
        )
    }

    /// Measured top-center banner slot width (G-528-1, mirror
    /// cycle 661): the dispatcher solves it from the viewport
    /// width and safe areas (460 pt cap, 12 pt side margins), so
    /// on tablet widths the banner stops stretching edge to
    /// edge. Hosts that publish no slot geometry (chat sheet,
    /// app root) keep the full-width banner.
    private var bannerSlotMaxWidth: CGFloat {
        guard let bounds = hudMeasuredTopSlots?.bannerBounds else {
            return .infinity
        }
        let width = bounds.right - bounds.left
        return width.isFinite && width > 0 ? CGFloat(width) : .infinity
    }

    var body: some View {
        if GroupSnoozeNotificationFilter.shouldShowOfferBanner(doNotDisturb: socialChatStore.notificationDoNotDisturb),
           let first = socialChatStore.pendingOffers.first {
            VStack(alignment: .leading, spacing: theme.spacing(.cozy)) {
                HStack(spacing: theme.spacing(.cozy)) {
                    if first.assetTypeChip != nil {
                        Image(systemName: "shippingbox")
                            .accessibilityHidden(true)
                    } else if case .groupInvite = first {
                        Image(systemName: "person.3.fill")
                            .accessibilityHidden(true)
                    }
                    Text(first.badgeTitle)
                        .linkpointFont(.subheadline)
                        .fontWeight(.bold)
                        .linkpointHeading(.h2)
                    if let chip = first.assetTypeChip {
                        Text(chip)
                            .linkpointFont(.caption)
                            .linkpointPadding(.horizontal, .compact)
                            .linkpointPadding(.vertical, .micro)
                            .background(Color.secondary.opacity(0.2))
                            .linkpointCornerClip(.small)
                    }
                    Spacer()
                    if socialChatStore.pendingOffers.count > 1 {
                        Text(AppLocalization.string("offers.banner.one_of_count", locale: locale, placeholders: ["count": "\(socialChatStore.pendingOffers.count)"]))
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                PendingOfferBodyView(offer: first, hideResidentNames: hideResidentNames)
                if let notice = lureBlockedNotice(for: first) {
                    Text(notice)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("offer_lure_blocked_notice")
                }
                HStack(spacing: theme.spacing(.regular)) {
                    Button(first.acceptLabel) {
                        socialChatStore.requestAcceptPendingOffer(first)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .disabled(lureBlockedNotice(for: first) != nil)
                    .accessibilityIdentifier("offer_accept_button")
                    Button(L10n.Common.decline.key) {
                        socialChatStore.declinePendingOffer(first)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("offer_decline_button")
                }
            }
            .linkpointPadding(.horizontal, .relaxed)
            .linkpointPadding(.vertical, .regular)
            .background(Color.accentColor.opacity(0.15))
            .frame(maxWidth: bannerSlotMaxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityIdentifier("pending_offers_banner")
            .linkpointPoliteStatus(offerAnnouncement(for: first))
        }
    }

    private func offerAnnouncement(for offer: PendingOfferRow) -> String {
        switch offer {
        case .inventory(_, _, let fromName, let text, let assetType, _, let fromTask):
            let sender = displaySender(fromName, fromTask: fromTask)
            let item = text.isEmpty ? assetTypeLabel(for: assetType) : text
            return "\(offer.badgeTitle) from \(sender): \(item)"
        case .groupInvite(_, let groupId, let fromName, let text, _, _, _, _):
            let groupName = socialChatStore.resolveGroupName(for: groupId, inviteText: text)
            let sender = displaySender(fromName)
            return "\(offer.badgeTitle) to \(groupName) from \(sender)"
        case .lure(_, _, let fromName, let text):
            let sender = displaySender(fromName)
            return text.isEmpty
                ? "\(offer.badgeTitle) from \(sender)"
                : "\(offer.badgeTitle) from \(sender): \(text)"
        case .teleportRequest(_, _, let fromName, let text):
            let sender = displaySender(fromName)
            return text.isEmpty
                ? "\(offer.badgeTitle) from \(sender)"
                : "\(offer.badgeTitle) from \(sender): \(text)"
        case .friend(_, _, let fromName, let text):
            let sender = displaySender(fromName)
            return text.isEmpty
                ? "\(offer.badgeTitle) from \(sender)"
                : "\(offer.badgeTitle) from \(sender): \(text)"
        }
    }
}

/// The banner's per-kind body, verbatim from the trunk:
/// inventory offers name the sender + the item + the footnote;
/// invitations name the group + the inviter + the fee badge +
/// the message; lures and friend requests are one line.
private struct PendingOfferBodyView: View {
    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore
    let offer: PendingOfferRow
    var hideResidentNames: Bool = false

    /// c1133: body sender through the same s2045 policy
    /// as the banner, so banner, body, VoiceOver and the
    /// drawer card (c1132) all show one anonymous label.
    private func displaySender(_ name: String, fromTask: Bool = false) -> String {
        RlvaOfferNameRedactionPolicy.offerDisplaySender(
            fromName: name,
            isTaskInventoryOffer: fromTask,
            hideNames: hideResidentNames,
            anonymousResidentLabel: AppLocalization.string(
                RlvaOfferNameRedactionPolicy.anonymousResidentKey,
                locale: locale
            )
        )
    }

    var body: some View {
        switch offer {
        case .inventory(_, _, let fromName, let text, let assetType, _, let fromTask):
            Text(AppLocalization.string("offers.from_sender", locale: locale, placeholders: ["name": displaySender(fromName, fromTask: fromTask) + (fromTask ? " (scripted object)" : "")]))
                .linkpointFont(.subheadline)
            Text(text.isEmpty ? AssetTypeLabels.localized(in: locale).label(for: assetType) : text)
                .linkpointFont(.subheadline)
                .fontWeight(.semibold)
            if let footnote = offer.inventoryFootnote {
                Text(footnote)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        case .groupInvite(_, let groupId, let fromName, let text, _, _, _, _):
            Text(socialChatStore.resolveGroupName(for: groupId, inviteText: text))
                .linkpointFont(.headline)
                .fontWeight(.bold)
                .linkpointHeading(.h3)
            Text(AppLocalization.string("offers.invited_by", locale: locale, placeholders: ["name": displaySender(fromName)]))
                .linkpointFont(.body)
            if let fee = offer.feeBadgeText {
                Text(fee)
                    .linkpointFont(.subheadline)
                    .fontWeight(.bold)
                    .linkpointPadding(.horizontal, .regular)
                    .linkpointPadding(.vertical, .compact)
                    .background(Color.secondary.opacity(0.2))
                    .linkpointCornerClip(.small)
                    .accessibilityIdentifier("group_invite_fee_badge")
            }
            if !text.isEmpty {
                Text(text)
                    .linkpointFont(.subheadline)
                    .lineLimit(3)
            }
        case .lure(_, _, let fromName, let text):
            Text(AppLocalization.string("offers.teleport_offer_from", locale: locale, placeholders: ["name": displaySender(fromName), "suffix": text.isEmpty ? "" : " — \(text)"]))
                .linkpointFont(.body)
        case .teleportRequest(_, _, let fromName, let text):
            Text(AppLocalization.string("offers.teleport_request_from", locale: locale, placeholders: ["name": displaySender(fromName), "suffix": text.isEmpty ? "" : " — \(text)"]))
                .linkpointFont(.body)
        case .friend(_, _, let fromName, let text):
            Text(AppLocalization.string("offers.friend_request_from", locale: locale, placeholders: ["name": displaySender(fromName), "suffix": text.isEmpty ? "" : " — \(text)"]))
                .linkpointFont(.body)
        }
    }
}
