// Linkpoint for iOS — 1:1 Direct / Instant Messages view (`chat.im` host).
//
// Unifies the modular social view (#87) and Layer A social suite (#91):
// groups `SocialChatStore.imChatEntries` by partner via `ImThreadGrouper`,
// sends replies via `SocialChatStore.sendInstantMessage`, displays live
// typing indicators (`NotificationCenterPolicy.typingIndicatorLabel`),
// supports tap-to-open-profile on partner headers and mentions, and
// presents `DetachedConversationSheet` when a thread is detached.

import SwiftUI

struct MessagesView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore

    /// `@shownames=n` live value (session 1483); the app
    /// root provides the commerce store to every embedding
    /// of this view, as the thread detail already requires.
    private var hideResidentNames: Bool {
        RlvaUiGateDecision.decide(
            store: commerceInventoryStore.rlvaRestrictions
        ).hideNames
    }

    @Environment(\.locale) private var locale

    /// `@recvim=n` live notice (session 1491): incoming
    /// 1:1 IMs are suppressed at first sight (session
    /// 1475), so the list says why nothing arrives
    /// instead of staying silent. Global form (no
    /// sender): a per-sender exception still receives,
    /// and the thread banner is the per-partner form.
    private var receiveImBlockedNotice: String? {
        RlvaUiGateDecision.receiveImBlockedNotice(
            store: commerceInventoryStore.rlvaRestrictions,
            senderId: nil,
            locale: locale
        )
    }

    @State private var openPartnerId: UUID?
    @State private var openPartnerName = ""
    @State private var openConferenceId: UUID?
    @State private var openConferenceName = ""
    @State private var showingNewConferenceSheet = false
    @State private var detachedSheetTarget: ResidentProfileTarget?

    private var activeImTarget: ImTarget? {
        if let pending = socialChatStore.imTarget {
            return pending
        }
        if let pending = socialChatStore.imTargetPartner {
            return ImTarget(partnerId: pending.id, partnerName: pending.name)
        }
        if let openPartnerId {
            return ImTarget(partnerId: openPartnerId, partnerName: openPartnerName)
        }
        return nil
    }

    private var threads: [ImConversationSummary] {
        ImThreadGrouper.group(
            entries: socialChatStore.imChatEntries,
            friends: socialChatStore.friendsList,
            nearby: socialChatStore.nearbyResidents,
            imTarget: activeImTarget
        )
    }

    var body: some View {
        Group {
            messagesContent
                .linkpointSheetChrome(
                    verbatimTitle: AppLocalization.string(.chatMessagesTitle, locale: locale),
                    embeddedInNavigationStack: embeddedInNavigationStack,
                    showsDismissButton: false
                )
        }
        .accessibilityIdentifier("messages_view")
        .onAppear {
            socialChatStore.refreshGroupChat()
            consumePendingImTarget()
            consumePendingConferenceTarget()
        }
        .onChange(of: socialChatStore.imTarget) { _, _ in
            consumePendingImTarget()
        }
        .onChange(of: socialChatStore.imTargetPartner?.id) { _, _ in
            consumePendingImTarget()
        }
        .onChange(of: socialChatStore.conferenceTarget) { _, _ in
            consumePendingConferenceTarget()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                socialChatStore.refreshGroupChat()
            }
        }
        .sheet(isPresented: $showingNewConferenceSheet) {
            NewConferenceSheet(
                friends: socialChatStore.friendsList,
                nearbyResidents: socialChatStore.nearbyResidents,
                selfId: lifecycleStore.selfId,
                onStart: { participantIds, title in
                    if let sessionId = socialChatStore.startConferenceIm(
                        participantIds: participantIds,
                        title: title
                    ) {
                        let resolvedName = socialChatStore.conferenceTarget?.name ?? "Conference"
                        openPartnerId = nil
                        openConferenceId = sessionId
                        openConferenceName = resolvedName
                        socialChatStore.consumeConferenceTarget()
                        showingNewConferenceSheet = false
                    }
                }
            )
            .linkpointScreenSurface()
            .linkpointFont(.body)
        }
        .sheet(
            item: $detachedSheetTarget,
            onDismiss: {
                if let partnerId = openPartnerId, socialChatStore.detachedImPartners.contains(partnerId) {
                    socialChatStore.reattachImConversation(partnerId: partnerId)
                }
            },
            content: { target in
                DetachedConversationSheet(
                    partnerId: target.id,
                    partnerName: target.name,
                    onOpenProfile: { id, name in
                        detachedSheetTarget = nil
                        socialChatStore.reattachImConversation(partnerId: target.id)
                        socialChatStore.openProfile(id: id, name: name)
                    }
                )
                .linkpointScreenSurface()
                .linkpointFont(.body)
                .onDisappear {
                    if socialChatStore.detachedImPartners.contains(target.id) {
                        socialChatStore.reattachImConversation(partnerId: target.id)
                    }
                }
            }
        )
    }

    @ViewBuilder
    private var messagesContent: some View {
        if let conferenceId = openConferenceId {
            GroupSessionView(
                groupId: conferenceId,
                groupName: hideResidentNames
                    ? "Conference" : openConferenceName,
                onBack: { openConferenceId = nil },
                isConference: true
            )
            .id(conferenceId)
        } else if let partnerId = openPartnerId {
            let resolvedName = threads.first(where: { $0.id == partnerId })?.partnerName
                ?? (openPartnerName.isEmpty ? partnerId.uuidString : openPartnerName)
            ImThreadDetailView(
                partnerId: partnerId,
                partnerName: resolvedName,
                isDetached: socialChatStore.detachedImPartners.contains(partnerId),
                onBack: { openPartnerId = nil },
                onDetach: {
                    socialChatStore.detachImConversation(partnerId: partnerId)
                    detachedSheetTarget = ResidentProfileTarget(id: partnerId, name: resolvedName)
                },
                onOpenProfile: { id, name in
                    socialChatStore.openProfile(id: id, name: name)
                },
                switcherThreads: threads,
                onSwitchThread: { thread in
                    if socialChatStore.detachedImPartners.contains(thread.id) {
                        detachedSheetTarget = ResidentProfileTarget(
                            id: thread.id, name: thread.partnerName
                        )
                    } else {
                        openPartnerId = thread.id
                        openPartnerName = thread.partnerName
                    }
                }
            )
        } else {
            ImConversationListView(
                hideResidentNames: hideResidentNames,
                receiveImBlockedNotice: receiveImBlockedNotice,
                threads: threads,
                detachedPartners: socialChatStore.detachedImPartners,
                conferenceSessions: socialChatStore.conferenceSessions,
                conferenceInvites: socialChatStore.conferenceInvites,
                onStartConference: { showingNewConferenceSheet = true },
                onOpenConference: { session in
                    openPartnerId = nil
                    openConferenceId = session.id
                    openConferenceName = session.name ?? "Conference"
                },
                onJoinConferenceInvite: { invite in
                    socialChatStore.acceptGroupChatInvite(invite)
                    openPartnerId = nil
                    openConferenceId = invite.sessionId
                    openConferenceName = invite.fromName.isEmpty ? "Conference" : invite.fromName
                },
                onDismissConferenceInvite: { invite in
                    socialChatStore.dismissGroupChatInvite(invite)
                },
                onOpen: { thread in
                    if socialChatStore.detachedImPartners.contains(thread.id) {
                        detachedSheetTarget = ResidentProfileTarget(id: thread.id, name: thread.partnerName)
                    } else {
                        openConferenceId = nil
                        openPartnerId = thread.id
                        openPartnerName = thread.partnerName
                    }
                },
                onOpenProfile: { thread in
                    socialChatStore.openProfile(id: thread.id, name: thread.partnerName)
                }
            )
        }
    }

    private func consumePendingImTarget() {
        if let target = socialChatStore.imTarget {
            openConferenceId = nil
            openPartnerId = target.partnerId
            openPartnerName = target.partnerName
            socialChatStore.consumeImTarget()
        } else if let target = socialChatStore.imTargetPartner {
            openConferenceId = nil
            openPartnerId = target.id
            openPartnerName = target.name
            socialChatStore.consumeImTarget()
        }
    }

    private func consumePendingConferenceTarget() {
        if let target = socialChatStore.conferenceTarget {
            openPartnerId = nil
            openConferenceId = target.id
            openConferenceName = target.name
            socialChatStore.consumeConferenceTarget()
        }
    }
}

private struct ImConversationListView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.locale) private var locale
    var hideResidentNames: Bool = false
    /// `@recvim=n` banner text (session 1491), nil
    /// when receiving is allowed.
    var receiveImBlockedNotice: String?
    let threads: [ImConversationSummary]
    let detachedPartners: Set<UUID>
    let conferenceSessions: [GroupChatSessionRow]
    let conferenceInvites: [GroupChatInviteRow]
    let onStartConference: () -> Void
    let onOpenConference: (GroupChatSessionRow) -> Void
    let onJoinConferenceInvite: (GroupChatInviteRow) -> Void
    let onDismissConferenceInvite: (GroupChatInviteRow) -> Void
    let onOpen: (ImConversationSummary) -> Void
    let onOpenProfile: (ImConversationSummary) -> Void

    private var newConferenceLabel: String { "New Conference" }
    private var conferenceInvitesHeader: String { "Conference Invitations" }
    private var conferencesHeader: String { "Conferences" }
    private var conferenceSessionSubtitle: String { "Conference IM" }

    @State private var filterQuery = ""

    private var trimmedFilterQuery: String {
        filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredConferenceInvites: [GroupChatInviteRow] {
        guard !trimmedFilterQuery.isEmpty else { return conferenceInvites }
        return conferenceInvites.filter { invite in
            TranscriptSearchEngine.matchesConferenceInviteInboxQuery(
                query: trimmedFilterQuery,
                fromName: invite.fromName,
                text: invite.text,
                fallbackSubtitle: conferenceSessionSubtitle,
                hideResidentNames: hideResidentNames
            )
        }
    }

    private var filteredConferenceSessions: [GroupChatSessionRow] {
        guard !trimmedFilterQuery.isEmpty else { return conferenceSessions }
        return conferenceSessions.filter { session in
            let lastEntry = socialChatStore.groupChatEntries.last { $0.groupId == session.id }
            return TranscriptSearchEngine.matchesConferenceInboxQuery(
                query: trimmedFilterQuery,
                title: session.name,
                latestSenderName: lastEntry?.fromName,
                latestMessageText: lastEntry?.text,
                fallbackSubtitle: conferenceSessionSubtitle,
                hideResidentNames: hideResidentNames
            )
        }
    }

    private var filteredThreads: [ImConversationSummary] {
        guard !trimmedFilterQuery.isEmpty else { return threads }
        return threads.filter { thread in
            TranscriptSearchEngine.matchesImInboxQuery(
                query: trimmedFilterQuery,
                partnerName: thread.partnerName,
                preview: thread.lastEntry?.text ?? "",
                hideResidentNames: hideResidentNames
            )
        }
    }

    private var isEmptyFilterResult: Bool {
        !trimmedFilterQuery.isEmpty
            && filteredThreads.isEmpty
            && filteredConferenceSessions.isEmpty
            && filteredConferenceInvites.isEmpty
    }

    /// Resident name as shown in the list under
    /// `@shownames=n` (session 1483).
    private func displayName(_ name: String) -> String {
        hideResidentNames ? "Resident" : name
    }

    var body: some View {
        VStack(spacing: 0) {
            ImInboxFilterBar(query: $filterQuery)

            List {
                if let receiveImBlockedNotice {
                    Section {
                        HStack(spacing: 8) {
                            Image(systemName: "lock.fill")
                                .foregroundStyle(Color.accentColor)
                                .accessibilityHidden(true)
                            Text(verbatim: receiveImBlockedNotice)
                                .linkpointFont(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("messages_recvim_blocked_banner")
                    }
                }

                Section {
                    Button(action: onStartConference) {
                        Label(newConferenceLabel, systemImage: "person.3.sequence.fill")
                            .linkpointFont(.body)
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("messages_new_conference_button")
                }

                if isEmptyFilterResult {
                    Section {
                        ImInboxEmptyFilterState(query: filterQuery) {
                            filterQuery = ""
                        }
                    }
                } else {
                    if !filteredConferenceInvites.isEmpty {
                        Section {
                            ForEach(filteredConferenceInvites) { invite in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(verbatim: invite.fromName.isEmpty ? conferenceSessionSubtitle : displayName(invite.fromName))
                                        .linkpointFont(.body)
                                        .fontWeight(.semibold)
                                    if !invite.text.isEmpty {
                                        Text(verbatim: invite.text)
                                            .linkpointFont(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(3)
                                    }
                                    HStack(spacing: 10) {
                                        Button(L10n.Shell.Groups.join.key) {
                                            onJoinConferenceInvite(invite)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.large)
                                        .frame(minHeight: 48)
                                        .accessibilityIdentifier("conference_invite_join_\(invite.sessionId.uuidString)")

                                        Button(L10n.Common.dismiss.key) {
                                            onDismissConferenceInvite(invite)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.large)
                                        .frame(minHeight: 48)
                                        .accessibilityIdentifier("conference_invite_dismiss_\(invite.sessionId.uuidString)")
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        } header: {
                            Text(verbatim: conferenceInvitesHeader)
                                .accessibilityAddTraits(.isHeader)
                        }
                    }

                    if !filteredConferenceSessions.isEmpty {
                        Section {
                            ForEach(filteredConferenceSessions) { session in
                                let lastEntry = socialChatStore.groupChatEntries.last { $0.groupId == session.id }
                                Button {
                                    onOpenConference(session)
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "person.3.fill")
                                            .foregroundStyle(Color.accentColor)
                                            .accessibilityHidden(true)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(verbatim: hideResidentNames || session.name?.isEmpty != false ? conferenceSessionSubtitle : (session.name ?? ""))
                                                .linkpointFont(.body)
                                                .fontWeight(.semibold)
                                                .lineLimit(1)
                                            Text(verbatim: lastEntry.map { "\(displayName($0.fromName)): \($0.text)" } ?? conferenceSessionSubtitle)
                                                .linkpointFont(.subheadline)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                        }
                                        Spacer()
                                        Text(L10n.Shell.Groups.live.key)
                                            .linkpointFont(.caption)
                                            .fontWeight(.bold)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.2))
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                    }
                                    .contentShape(Rectangle())
                                    .frame(minHeight: 48)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("conference_thread_row_\(session.id.uuidString)")
                            }
                        } header: {
                            Text(verbatim: conferencesHeader)
                                .accessibilityAddTraits(.isHeader)
                        }
                    }

                    if filteredThreads.isEmpty && filteredConferenceSessions.isEmpty {
                        Text(AppLocalization.string(.chatMessagesEmptyList, locale: locale))
                            .foregroundStyle(.secondary)
                    } else if !filteredThreads.isEmpty {
                        ForEach(filteredThreads) { thread in
                            let isDetached = detachedPartners.contains(thread.id)
                            let hasMention = socialChatStore.imChatEntries.contains {
                                $0.partnerId == thread.id && !$0.outgoing && $0.isMention
                            }
                            HStack(spacing: 12) {
                                Button {
                                    onOpen(thread)
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "bubble.left.and.bubble.right.fill")
                                            .foregroundStyle(isDetached ? Color.accentColor : Color.secondary)
                                            .accessibilityHidden(true)
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(displayName(thread.partnerName))
                                                    .fontWeight(.semibold)
                                                    .lineLimit(1)
                                                if hasMention {
                                                    Text("@")
                                                        .linkpointFont(.caption2)
                                                        .fontWeight(.bold)
                                                        .foregroundStyle(Color.accentColor)
                                                        .accessibilityLabel(
                                                            AppLocalization.string(.chatMentionBadgeA11y, locale: locale)
                                                        )
                                                }
                                            }
                                            if let typing = socialChatStore.typingIndicatorText(for: thread.id, partnerName: displayName(thread.partnerName)) {
                                                Text(typing)
                                                    .linkpointFont(.subheadline)
                                                    .italic()
                                                    .foregroundStyle(Color.accentColor)
                                                    .lineLimit(1)
                                            } else if let last = thread.lastEntry {
                                                let senderLabel = last.outgoing
                                                    ? AppLocalization.string(.chatMessagesYouPrefix, locale: locale)
                                                    : displayName(last.fromName)
                                                Text(
                                                    AppLocalization.string(
                                                        .chatMessagesPreviewRow,
                                                        locale: locale,
                                                        placeholders: [
                                                            "name": senderLabel,
                                                            "message": last.text,
                                                        ]
                                                    )
                                                )
                                                .linkpointFont(.subheadline)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                            } else {
                                                Text(AppLocalization.string(.chatMessagesTapToSend, locale: locale))
                                                    .linkpointFont(.subheadline)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        if isDetached {
                                            Text(AppLocalization.string(.chatMessagesDetached, locale: locale))
                                                .linkpointFont(.caption)
                                                .fontWeight(.semibold)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.accentColor.opacity(0.2))
                                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                        }
                                    }
                                    .contentShape(Rectangle())
                                    .frame(minHeight: 48)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("im_thread_row_\(thread.id.uuidString)")

                                Button {
                                    onOpenProfile(thread)
                                } label: {
                                    Image(systemName: "person.crop.circle")
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(
                                    AppLocalization.string(
                                        .chatSenderOpenProfileA11y,
                                        locale: locale,
                                        placeholders: ["name": displayName(thread.partnerName)]
                                    )
                                )
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .linkpointFormSurface()
            .accessibilityIdentifier("im_conversations_list")
            .refreshable {
                socialChatStore.refreshGroupChat()
            }
        }
    }
}

private struct ImThreadDetailView: View {
    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(ViewerUriRouter.self) private var viewerUriRouter
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(VoiceStore.self) private var voiceStore
    let partnerId: UUID
    let partnerName: String
    let isDetached: Bool
    let onBack: () -> Void
    let onDetach: () -> Void
    let onOpenProfile: (UUID, String) -> Void
    /// All open IM threads for the bounded switcher strip
    /// (G-698-1); the strip hides itself for a lone thread.
    var switcherThreads: [ImConversationSummary] = []
    var onSwitchThread: (ImConversationSummary) -> Void = { _ in }
    /// G-702-1 chat drop host state: targeted highlight,
    /// the pending share awaiting confirmation, and the
    /// last give failure. Pending never outlives this
    /// thread (cleared on switch/disappear).
    @State private var dropTargeted = false
    @State private var pendingShare: CockpitDragDropPolicy.Payload?
    @State private var shareError: String?
    @State private var isSharing = false
    @State private var searchState = TranscriptSearchState()
    @State private var searchMatches: [TranscriptSearchMatch] = []
    @State private var showingOlderLogs = false

    private var lines: [ImChatEntry] {
        socialChatStore.imChatEntries.filter { $0.partnerId == partnerId }
    }

    private func recomputeSearchMatches() {
        guard searchState.hasActiveQuery else {
            searchMatches = []
            searchState.syncMatches([])
            return
        }
        let items = TranscriptSearchEngine.searchableItems(
            from: lines,
            fallbackSenderName: displayPartnerName,
            hideResidentNames: hideResidentNames
        )
        let computed = TranscriptSearchEngine.computeTranscriptSearchMatches(
            items: items,
            query: searchState.query
        )
        searchMatches = computed
        searchState.syncMatches(computed)
    }

    /// `@shownames=n` (session 1483): partner/sender names
    /// anonymise everywhere in the thread; ids and profile
    /// resolution keep the real name internally.
    private var hideResidentNames: Bool {
        RlvaUiGateDecision.decide(
            store: commerceInventoryStore.rlvaRestrictions
        ).hideNames
    }

    private var displayPartnerName: String {
        hideResidentNames ? "Resident" : partnerName
    }

    /// `@recvim=n` per-partner notice (session 1491):
    /// nil for a per-sender exception partner, so the
    /// banner never claims a block that does not apply
    /// to this thread.
    private var receiveImBlockedNotice: String? {
        RlvaUiGateDecision.receiveImBlockedNotice(
            store: commerceInventoryStore.rlvaRestrictions,
            senderId: partnerId,
            locale: locale
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onBack) {
                    Image(systemName: "chevron.backward")
                        .frame(minWidth: 48, minHeight: 48)
                }
                .accessibilityLabel(AppLocalization.string(.chatMessagesBackA11y, locale: locale))

                Button {
                    onOpenProfile(partnerId, partnerName)
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(displayPartnerName)
                            .linkpointFont(.headline)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(
                            AppLocalization.string(
                                isDetached ? .chatMessagesDetachedInSheet : .chatMessagesTapNameForProfile,
                                locale: locale
                            )
                        )
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("im_header_profile_button")
                .accessibilityLabel(
                    AppLocalization.string(
                        .chatSenderOpenProfileA11y,
                        locale: locale,
                        placeholders: ["name": displayPartnerName]
                    )
                )

                Spacer()

                TranscriptSearchHeaderButton(
                    isOpen: searchState.isOpen,
                    accessibilityIdentifierPrefix: "im_thread"
                ) {
                    searchState.toggle()
                    recomputeSearchMatches()
                }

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
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 48, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .tint(socialChatStore.translateIncomingChat ? Color.accentColor : nil)
                        .accessibilityIdentifier("im_thread_translate_toggle")
                        .accessibilityLabel(L10n.Settings.translateChat.key)
                        .accessibilityAddTraits(socialChatStore.translateIncomingChat ? .isSelected : [])
                    }
                #endif

                Button(action: onDetach) {
                    Label {
                        Text(AppLocalization.string(.chatMessagesDetach, locale: locale))
                    } icon: {
                        DirectionalIcon(.signOut)
                    }
                    .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .frame(minHeight: 48)
                .accessibilityIdentifier("im_thread_detach_button")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            if switcherThreads.count > 1 {
                Divider()

                BoundedFlowActionRow(
                    items: switcherThreads.map { thread in
                        BoundedFlowActionItem(
                            id: thread.id.uuidString,
                            title: hideResidentNames
                                ? "Resident" : thread.partnerName,
                            isSelected: thread.id == partnerId,
                            accessibilityIdentifier: "im_thread_switcher_\(thread.id.uuidString)"
                        )
                    },
                    overflowKind: .imThreads
                ) { item in
                    if let thread = switcherThreads.first(
                        where: { $0.id.uuidString == item.id }
                    ) {
                        onSwitchThread(thread)
                    }
                }
                .accessibilityIdentifier("im_thread_switcher")
            }

            Divider()

            InlineTranscriptSearchBar(
                isOpen: searchState.isOpen,
                query: searchState.query,
                activeMatchIndex: searchState.activeMatchIndex,
                totalMatches: searchMatches.count,
                accessibilityIdentifierPrefix: "im_thread",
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

            ChatTranscriptView(
                lines: lines,
                emptyMessage: AppLocalization.string(
                    .chatMessagesEmptyThread,
                    locale: locale,
                    placeholders: ["name": displayPartnerName]
                ),
                fallbackSenderName: displayPartnerName,
                onOpenProfile: { line in openSenderProfile(for: line) },
                inlineLinkWiring: ChatInlineLinkWiring(
                    viewerUriRouter: viewerUriRouter,
                    socialChatStore: socialChatStore,
                    teleportStore: teleportStore,
                    lifecycleStore: lifecycleStore,
                    hideResidentNames: hideResidentNames,
                    fallbackSenderName: partnerName
                ),
                announcerIdentity: ConversationAnnouncerIdentity(
                    kind: .im, conversationId: partnerId
                ),
                hideResidentNames: hideResidentNames,
                keywordMatcher: KeywordAlertMatcher.compile(
                    config: voiceStore.keywordAlertConfig,
                    avatarName: lifecycleStore.signedInDisplayName
                ),
                keywordScope: .privateIm,
                keywordHighlightStyle:
                voiceStore.keywordAlertConfig.highlightStyle,
                searchQuery: searchState.query,
                isSearchOpen: searchState.isOpen,
                activeSearchMatch: searchState.activeMatch(in: searchMatches),
                searchNavigationRevision: searchState.navigationRevision,
                translateIncoming: socialChatStore.translateIncomingChat,
                translationAccessibilityIdentifierPrefix: "im_chat"
            )

            if let typingText = socialChatStore.typingIndicatorText(for: partnerId, partnerName: displayPartnerName) {
                ChatTypingIndicatorRow(
                    text: typingText,
                    accessibilityIdentifier: "im_typing_indicator"
                )
            }

            if let receiveImBlockedNotice {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .linkpointFont(.caption)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text(verbatim: receiveImBlockedNotice)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .accessibilityIdentifier("im_recvim_blocked_banner")
            }

            Divider()

            ChatMessageComposerView(
                hint: AppLocalization.string(
                    .chatMessagesComposerPlaceholder,
                    locale: locale,
                    placeholders: ["name": displayPartnerName]
                ),
                blockedNotice: RlvaUiGateDecision
                    .sendImBlockedNotice(
                        store: commerceInventoryStore.rlvaRestrictions,
                        targetId: partnerId,
                        locale: locale
                    ),
                mentionCandidatesProvider: MentionCompletion.candidatesProvider(
                    socialChatStore: socialChatStore,
                    lifecycleStore: lifecycleStore,
                    hideResidentNames: hideResidentNames
                ),
                textFieldAccessibilityIdentifier: "im_composer_field",
                sendButtonAccessibilityIdentifier: "im_composer_send_button",
                onTypingStateChanged: { isTyping in
                    socialChatStore.sendImTyping(partnerId: partnerId, typing: isTyping)
                },
                onSend: { socialChatStore.sendInstantMessage(partnerId: partnerId, text: $0) }
            )
        }
        .cockpitWorldDropHost(
            isTargeted: $dropTargeted
        ) { payloads in
            handleChatDrop(payloads)
        }
        .onAppear {
            socialChatStore.noteImConversationVisible(partnerId, visible: true)
        }
        .onChange(of: partnerId) { oldPartnerId, newPartnerId in
            socialChatStore.noteImConversationVisible(oldPartnerId, visible: false)
            socialChatStore.sendImTyping(partnerId: oldPartnerId, typing: false)
            socialChatStore.noteImConversationVisible(newPartnerId, visible: true)
            pendingShare = nil
            shareError = nil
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
                initialChannelKey: TranscriptSearchEngine.imChannelKey(partnerId: partnerId),
                initialQuery: searchState.trimmedQuery
            )
            .environment(socialChatStore)
        }
        .onDisappear {
            socialChatStore.noteImConversationVisible(partnerId, visible: false)
            socialChatStore.sendImTyping(partnerId: partnerId, typing: false)
            pendingShare = nil
            dropTargeted = false
        }
        .alert(
            L10n.Shell.InventoryExt.giveToResidentTitle.key,
            isPresented: Binding(
                get: { pendingShare != nil || shareError != nil },
                set: { presented in
                    if !presented {
                        pendingShare = nil
                        shareError = nil
                    }
                }
            )
        ) {
            if pendingShare != nil {
                Button {
                    confirmPendingShare()
                } label: {
                    Text(
                        L10n.Shell.InventoryExt.giveToRecipientAction
                            .formatted(
                                in: locale,
                                ["name": partnerName]
                            )
                    )
                }
                .disabled(isSharing)
                Button(L10n.Common.cancel.key, role: .cancel) {
                    pendingShare = nil
                }
            } else {
                Button(L10n.Common.close.key, role: .cancel) {
                    shareError = nil
                }
            }
        } message: {
            if let pendingShare {
                Text(
                    L10n.Shell.InventoryExt.giveReadyToOffer
                        .formatted(
                            in: locale,
                            ["item": pendingShare.name]
                        )
                )
            } else if let shareError {
                Text(verbatim: shareError)
            }
        }
        .accessibilityIdentifier("im_thread_detail_view")
    }

    /// Route a chat drop through the cycle-702 policy.
    /// Only confirm-share lands here: landmark insertion
    /// stays queued until the payload carries a landmark
    /// target (never invent an SLURL), and no-copy or
    /// non-transferable items are rejected by policy.
    private func handleChatDrop(
        _ payloads: [CockpitDragDropPolicy.Payload]
    ) -> Bool {
        guard let payload = payloads.first,
              commerceInventoryStore.supportsGiveInventoryItem,
              droppedItem(for: payload) != nil
        else { return false }
        let action = CockpitDragDropPolicy.chatDropAction(
            payload: payload,
            restrictions: CockpitDragDropPolicy.restrictions(
                fromRlvaStore: commerceInventoryStore.rlvaRestrictions
            ),
            hasActiveThread: true
        )
        guard action == .confirmShare else { return false }
        pendingShare = payload
        return true
    }

    private func droppedItem(
        for payload: CockpitDragDropPolicy.Payload
    ) -> InventoryItemInfo? {
        commerceInventoryStore.inventorySnapshot.items.values
            .flatMap { $0 }
            .first { $0.id.uuidString == payload.itemId }
    }

    /// Confirm runs the existing give verb, which
    /// re-checks every permission guard at send time;
    /// the drop-time payload never bypasses it.
    private func confirmPendingShare() {
        guard let payload = pendingShare,
              let item = droppedItem(for: payload),
              !isSharing
        else {
            pendingShare = nil
            return
        }
        pendingShare = nil
        // RLVa can restrict sharing between drop and
        // confirm; the confirm re-checks live state and
        // never sends under a restriction that arrived
        // while the alert was up.
        let liveRestrictions = CockpitDragDropPolicy
            .restrictions(
                fromRlvaStore: commerceInventoryStore
                    .rlvaRestrictions
            )
        if let blockedReason = CockpitDragDropPolicy
            .confirmShareBlockedReason(
                restrictions: liveRestrictions
            ) {
            shareError = blockedReason
            return
        }
        isSharing = true
        Task {
            do {
                try await commerceInventoryStore.giveInventoryItem(
                    item: item,
                    recipientId: partnerId
                )
                isSharing = false
            } catch {
                isSharing = false
                shareError = error.localizedDescription
            }
        }
    }

    private func openSenderProfile(for line: ImChatEntry) {
        let resolvedId = line.fromId ?? (line.outgoing ? lifecycleStore.selfId : partnerId)
        guard let targetId = resolvedId else { return }
        let name = hideResidentNames && !line.outgoing
            ? "Resident"
            : (line.fromName.isEmpty ? partnerName : line.fromName)
        onOpenProfile(targetId, name)
    }
}

private struct ConferenceParticipantCandidate: Identifiable, Equatable {
    let id: UUID
    let displayName: String
    let isFriend: Bool
    let isOnline: Bool
}

private struct NewConferenceSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(ContactSetsStore.self) private var contactSetsStore
    let friends: [FriendRow]
    let nearbyResidents: [NearbyResidentRow]
    let selfId: UUID?
    let onStart: ([UUID], String?) -> Void

    @State private var selectedIds: [UUID] = []
    @State private var selectedSetId: UUID?
    @State private var truncationNotice: String?
    @State private var localContactsStore = LocalContactsStore()

    private var effectiveHighContrast: Bool {
        highContrast || theme.highContrast
    }

    private var canStart: Bool {
        ConferenceImSelectionPolicy.canStart(participantIds: selectedIds, excluding: selfId)
    }

    private var atCap: Bool {
        selectedIds.count >= ConferenceImBounds.maxParticipants
    }

    private var sheetTitle: String { "New Conference" }
    private var selectionSummary: String {
        "Select \(ConferenceImBounds.minParticipants)–\(ConferenceImBounds.maxParticipants) residents (\(selectedIds.count)/\(ConferenceImBounds.maxParticipants))"
    }

    private var emptyParticipantsMessage: String { "Add friends or Contact Set members to start a conference IM." }
    private var startLabel: String { "Start Conference" }

    private var candidates: [ConferenceParticipantCandidate] {
        var seen: Set<UUID> = []
        var list: [ConferenceParticipantCandidate] = []

        func appendCandidate(id: UUID, gridName: String, isFriend: Bool, isOnline: Bool) {
            if let selfId, id == selfId { return }
            guard seen.insert(id).inserted else { return }
            let resolved = contactSetsStore.displayName(for: id, gridName: gridName)
            list.append(
                ConferenceParticipantCandidate(
                    id: id,
                    displayName: resolved,
                    isFriend: isFriend,
                    isOnline: isOnline
                )
            )
        }

        for friend in FriendsDirectory.sortFriends(friends) {
            appendCandidate(id: friend.id, gridName: friend.name, isFriend: true, isOnline: friend.online)
        }
        for contact in localContactsStore.contacts {
            if let uuid = contact.parsedResidentUUID {
                appendCandidate(id: uuid, gridName: contact.name, isFriend: false, isOnline: false)
            }
        }
        for nearby in FriendsDirectory.sortNearby(nearbyResidents) {
            appendCandidate(id: nearby.id, gridName: nearby.name, isFriend: nearby.isFriend, isOnline: true)
        }
        for id in selectedIds {
            appendCandidate(id: id, gridName: id.uuidString.lowercased(), isFriend: false, isOnline: false)
        }
        for set in contactSetsStore.sets {
            for id in set.memberIds {
                appendCandidate(id: id, gridName: id.uuidString.lowercased(), isFriend: false, isOnline: false)
            }
        }
        return list
    }

    var body: some View {
        List {
            if !contactSetsStore.sets.isEmpty {
                Section(L10n.Shell.Contacts.quickSelectContactSet.key) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(contactSetsStore.sets) { set in
                                let isChosen = selectedSetId == set.id
                                let swatch = ContactSetsPolicy.resolvedColorRGB(
                                    rawHex: set.colorHex,
                                    against: theme.scheme.surface,
                                    colourblindPreset: colourblindPreset,
                                    highContrast: effectiveHighContrast
                                ).color
                                let fg = ContactSetsPolicy.resolvedBadgeForegroundRGB(
                                    rawHex: set.colorHex,
                                    onSurface: theme.scheme.surface,
                                    tintAlpha: isChosen ? 0.24 : 0.14,
                                    colourblindPreset: colourblindPreset,
                                    highContrast: effectiveHighContrast
                                ).color
                                Button {
                                    applyContactSet(set)
                                } label: {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(swatch)
                                            .frame(width: 8, height: 8)
                                            .accessibilityHidden(true)
                                        Text(verbatim: "\(set.name) (\(set.memberIds.count))")
                                            .linkpointFont(.caption)
                                            .fontWeight(isChosen ? .bold : .medium)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(swatch.opacity(isChosen ? 0.24 : 0.14), in: Capsule())
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(isChosen ? swatch : swatch.opacity(0.4), lineWidth: isChosen ? 2 : 1)
                                    )
                                    .foregroundStyle(fg)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(isChosen ? .isSelected : [])
                                .accessibilityIdentifier("conference_set_chip_\(set.id.uuidString)")
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            Section {
                Text(verbatim: selectionSummary)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("new_conference_selection_summary")
                if let notice = truncationNotice {
                    Text(verbatim: notice)
                        .linkpointFont(.footnote)
                        .foregroundStyle(theme.scheme.error.color)
                        .accessibilityIdentifier("new_conference_truncation_notice")
                }
            }

            if candidates.isEmpty {
                Text(verbatim: emptyParticipantsMessage)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
            } else {
                Section {
                    ForEach(candidates) { participant in
                        let isSelected = selectedIds.contains(participant.id)
                        let isDisabled = !isSelected && atCap
                        Button {
                            toggleSelection(participant.id)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: participant.displayName)
                                        .linkpointFont(.body)
                                        .foregroundStyle(isDisabled ? .secondary : .primary)
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        if participant.isOnline {
                                            Text(L10n.Shell.Ui.online.key)
                                                .linkpointFont(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        if !participant.isFriend {
                                            Text(verbatim: "Non-friend")
                                                .linkpointFont(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    ContactSetBadgesRow(sets: contactSetsStore.sets(for: participant.id))
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                            .frame(minHeight: 48)
                        }
                        .buttonStyle(.plain)
                        .disabled(isDisabled)
                        .accessibilityIdentifier("conference_friend_row_\(participant.id.uuidString)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .linkpointFormSurface()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) { dismiss() }
                    .frame(minHeight: 48)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(startLabel) {
                    let chosenSetName = selectedSetId.flatMap { contactSetsStore.set(id: $0)?.name }
                    onStart(selectedIds, chosenSetName)
                }
                .disabled(!canStart)
                .frame(minHeight: 48)
                .accessibilityIdentifier("new_conference_start_button")
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: sheetTitle,
            showsDismissButton: false
        )
    }

    private func applyContactSet(_ set: ContactSet) {
        let selection = ContactSetsPolicy.conferenceSelection(forSet: set, excluding: selfId)
        selectedSetId = set.id
        selectedIds = selection.participantIds
        if selection.wasTruncated {
            truncationNotice = "Selected the first \(ConferenceImBounds.maxParticipants) of \(selection.totalEligibleCount) members in \"\(set.name)\" (conference limit is \(ConferenceImBounds.maxParticipants))."
        } else {
            truncationNotice = nil
        }
    }

    private func toggleSelection(_ id: UUID) {
        selectedSetId = nil
        truncationNotice = nil
        if let index = selectedIds.firstIndex(of: id) {
            selectedIds.remove(at: index)
        } else if selectedIds.count < ConferenceImBounds.maxParticipants {
            selectedIds.append(id)
        }
    }
}
