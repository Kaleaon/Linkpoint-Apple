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
                try? await Task.sleep(nanoseconds: 1_000_000_000)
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
                        socialChatStore.openResidentProfile(id: id, fallbackName: name)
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
                    socialChatStore.openResidentProfile(id: id, fallbackName: name)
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
                    socialChatStore.openResidentProfile(id: thread.id, fallbackName: thread.partnerName)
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
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.locale) private var locale
    let partnerId: UUID
    let partnerName: String
    let isDetached: Bool
    let onBack: () -> Void
    let onDetach: () -> Void
    let onOpenProfile: (UUID, String) -> Void

    @State private var text = ""

    private var lines: [ImChatEntry] {
        socialChatStore.imChatEntries.filter { $0.partnerId == partnerId }
    }

    private var mentionCandidates: [String] {
        guard let prefix = MentionCompletion.trailingMentionPrefix(in: text) else {
            return []
        }
        return MentionCompletion.candidates(
            prefix: prefix,
            names: socialChatStore.mentionCandidateNames,
            excluding: lifecycleStore.signedInDisplayName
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

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        if lines.isEmpty {
                            Text(
                                AppLocalization.string(
                                    .chatMessagesEmptyThread,
                                    locale: locale,
                                    placeholders: ["name": partnerName]
                                )
                            )
                            .foregroundStyle(.secondary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            ForEach(lines) { line in
                                let senderName = line.fromName.isEmpty ? partnerName : line.fromName
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 8) {
                                        Button {
                                            openSenderProfile(for: line)
                                        } label: {
                                            Text(senderName)
                                                .fontWeight(.bold)
                                                .foregroundStyle(line.outgoing || line.isMention ? Color.accentColor : Color.secondary)
                                                .frame(minHeight: 44, alignment: .leading)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(
                                            AppLocalization.string(
                                                .chatSenderOpenProfileA11y,
                                                locale: locale,
                                                placeholders: ["name": senderName]
                                            )
                                        )
                                        Text(Date(timeIntervalSince1970: TimeInterval(line.timestampMs) / 1000), format: .dateTime.hour().minute())
                                            .linkpointFont(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(line.text)
                                        .fontWeight(line.isMention ? .bold : .regular)
                                        .padding(6)
                                        .background(line.isMention ? Color.accentColor.opacity(0.15) : Color.clear)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                    if line.isMention {
                                        Button {
                                            openSenderProfile(for: line)
                                        } label: {
                                            Text(
                                                AppLocalization.string(
                                                    .chatMentionBanner,
                                                    locale: locale,
                                                    placeholders: ["name": line.fromName]
                                                )
                                            )
                                            .linkpointFont(.caption)
                                            .fontWeight(.bold)
                                            .foregroundStyle(Color.accentColor)
                                            .frame(minHeight: 44, alignment: .leading)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(
                                            AppLocalization.string(
                                                .chatMentionBannerA11y,
                                                locale: locale,
                                                placeholders: ["name": line.fromName]
                                            )
                                        )
                                    }
                                }
                                .id(line.id)
                                .padding(.horizontal, 12)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .onAppear {
                    if let last = lines.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
                .onChange(of: lines.count) { _, _ in
                    guard let last = lines.last else { return }
                    if systemReduceMotion {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    } else {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }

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

            VStack(spacing: 4) {
                if !mentionCandidates.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(mentionCandidates, id: \.self) { name in
                                Button("@\(name)") {
                                    text = MentionCompletion.completed(text: text, fullName: name)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .frame(minHeight: 44)
                                .accessibilityLabel(
                                    AppLocalization.string(
                                        .chatMentionInsertA11y,
                                        locale: locale,
                                        placeholders: ["name": name]
                                    )
                                )
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                }
                HStack(spacing: 8) {
                    TextField(
                        AppLocalization.string(
                            .chatMessagesComposerPlaceholder,
                            locale: locale,
                            placeholders: ["name": partnerName]
                        ),
                        text: $text
                    )
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.send)
                    .onSubmit { send() }
                    .accessibilityIdentifier("im_composer_field")
                    Button(AppLocalization.string(.commonSend, locale: locale)) { send() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .frame(minHeight: 48)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("im_composer_send_button")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .accessibilityIdentifier("im_thread_detail_view")
    }

    private func openSenderProfile(for line: ImChatEntry) {
        let resolvedId = line.fromId ?? (line.outgoing ? lifecycleStore.selfId : partnerId)
        guard let targetId = resolvedId else { return }
        let name = line.fromName.isEmpty ? partnerName : line.fromName
        onOpenProfile(targetId, name)
    }

    private func send() {
        if socialChatStore.sendInstantMessage(partnerId: partnerId, text: text) {
            text = ""
        }
    }
}
