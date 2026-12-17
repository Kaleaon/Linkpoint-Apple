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
    @Environment(\.locale) private var locale

    @State private var openPartnerId: UUID?
    @State private var openPartnerName = ""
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
            if embeddedInNavigationStack {
                messagesContent
            } else {
                NavigationStack {
                    messagesContent
                        .navigationTitle(AppLocalization.string(.chatMessagesTitle, locale: locale))
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
        .accessibilityIdentifier("messages_view")
        .onAppear {
            socialChatStore.refreshGroupChat()
            consumePendingImTarget()
        }
        .onChange(of: socialChatStore.imTarget) { _, _ in
            consumePendingImTarget()
        }
        .onChange(of: socialChatStore.imTargetPartner?.id) { _, _ in
            consumePendingImTarget()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                socialChatStore.refreshGroupChat()
            }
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
        if let partnerId = openPartnerId {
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
                threads: threads,
                detachedPartners: socialChatStore.detachedImPartners,
                onOpen: { thread in
                    if socialChatStore.detachedImPartners.contains(thread.id) {
                        detachedSheetTarget = ResidentProfileTarget(id: thread.id, name: thread.partnerName)
                    } else {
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
            openPartnerId = target.partnerId
            openPartnerName = target.partnerName
            socialChatStore.consumeImTarget()
        } else if let target = socialChatStore.imTargetPartner {
            openPartnerId = target.id
            openPartnerName = target.name
            socialChatStore.consumeImTarget()
        }
    }
}

private struct ImConversationListView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.locale) private var locale
    let threads: [ImConversationSummary]
    let detachedPartners: Set<UUID>
    let onOpen: (ImConversationSummary) -> Void
    let onOpenProfile: (ImConversationSummary) -> Void

    var body: some View {
        List {
            if threads.isEmpty {
                Text(AppLocalization.string(.chatMessagesEmptyList, locale: locale))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(threads) { thread in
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
                                        Text(thread.partnerName)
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
                                    if let typing = socialChatStore.typingIndicatorText(for: thread.id, partnerName: thread.partnerName) {
                                        Text(typing)
                                            .linkpointFont(.subheadline)
                                            .italic()
                                            .foregroundStyle(Color.accentColor)
                                            .lineLimit(1)
                                    } else if let last = thread.lastEntry {
                                        let senderLabel = last.outgoing
                                            ? AppLocalization.string(.chatMessagesYouPrefix, locale: locale)
                                            : last.fromName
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
                                placeholders: ["name": thread.partnerName]
                            )
                        )
                    }
                }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("im_conversations_list")
        .refreshable {
            socialChatStore.refreshGroupChat()
        }
    }
}

private struct ImThreadDetailView: View {
    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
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
    @State private var scriptChatAlertSourceId = UUID()

    private var lines: [ImChatEntry] {
        socialChatStore.imChatEntries.filter { $0.partnerId == partnerId }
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
                        Text(partnerName)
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
                        placeholders: ["name": partnerName]
                    )
                )

                Spacer()

                Button(action: onDetach) {
                    Label(
                        AppLocalization.string(.chatMessagesDetach, locale: locale),
                        systemImage: "rectangle.portrait.and.arrow.right"
                    )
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
                            title: thread.partnerName,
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

            ChatTranscriptView(
                lines: lines,
                emptyMessage: AppLocalization.string(
                    .chatMessagesEmptyThread,
                    locale: locale,
                    placeholders: ["name": partnerName]
                ),
                fallbackSenderName: partnerName,
                onOpenProfile: { line in openSenderProfile(for: line) },
                resolveLinkLabel: { span in
                    socialChatStore.displayLabel(for: span)
                },
                onPrepareLinks: { spans in
                    socialChatStore.prepareViewerUriLookups(for: spans)
                },
                onTapLink: { line, span in
                    _ = socialChatStore.handleInlineChatLink(
                        span,
                        senderName: line.fromName.isEmpty ? partnerName : line.fromName,
                        body: line.text,
                        scriptChatSourceId: scriptChatAlertSourceId
                    ) { url in
                        _ = lifecycleStore.handleExternalSlurl(url)
                    }
                },
                announcerIdentity: ConversationAnnouncerIdentity(
                    kind: .im, conversationId: partnerId
                )
            )
            .scriptChatConfirmationAlert(
                socialChatStore: socialChatStore,
                sourceId: scriptChatAlertSourceId
            )

            if let typingText = socialChatStore.typingIndicatorText(for: partnerId, partnerName: partnerName) {
                HStack(spacing: 6) {
                    Image(systemName: "ellipsis.bubble")
                        .linkpointFont(.caption)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text(typingText)
                        .linkpointFont(.caption)
                        .italic()
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .accessibilityIdentifier("im_typing_indicator")
            }

            Divider()

            ChatMessageComposerView(
                hint: AppLocalization.string(
                    .chatMessagesComposerPlaceholder,
                    locale: locale,
                    placeholders: ["name": partnerName]
                ),
                mentionCandidatesProvider: { draft in
                    guard let prefix = MentionCompletion.trailingMentionPrefix(in: draft) else {
                        return []
                    }
                    return MentionCompletion.candidates(
                        prefix: prefix,
                        names: socialChatStore.mentionCandidateNames,
                        excluding: lifecycleStore.signedInDisplayName
                    )
                },
                textFieldAccessibilityIdentifier: "im_composer_field",
                sendButtonAccessibilityIdentifier: "im_composer_send_button",
                onSend: { socialChatStore.sendInstantMessage(partnerId: partnerId, text: $0) }
            )
        }
        .cockpitInventoryDropDestination(
            isTargeted: $dropTargeted
        ) { payloads in
            handleChatDrop(payloads)
        }
        .cockpitDropZoneOverlay(isTargeted: dropTargeted)
        .onChange(of: partnerId) { _, _ in
            pendingShare = nil
            shareError = nil
        }
        .onDisappear {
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
        let name = line.fromName.isEmpty ? partnerName : line.fromName
        onOpenProfile(targetId, name)
    }
}
