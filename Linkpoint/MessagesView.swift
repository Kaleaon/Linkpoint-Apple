// Linkpoint for iOS — 1-to-1 Direct Messages view (`chat.im` host,
// Requirement 3 & O-139-4).
//
// Lists active 1-to-1 IM threads from `SessionBridge.imChatEntries`,
// sends messages via `SessionBridge.sendInstantMessage`, displays live
// typing indicators (`NotificationCenterPolicy.typingIndicatorLabel`),
// wires tap-to-open-profile on partner headers and mentions, and
// presents `DetachedConversationSheet` when a thread is detached.

import SwiftUI
import UIKit

private struct DetachedSheetTarget: Identifiable {
    let id: UUID
    let name: String
}

struct MessagesView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @State private var openPartnerId: UUID?
    @State private var openPartnerName: String = ""
    @State private var detachedSheetTarget: DetachedSheetTarget?

    private var knownNames: [UUID: String] {
        var map: [UUID: String] = [:]
        for f in socialChatStore.friendsList where !f.name.isEmpty {
            map[f.id] = f.name
        }
        for n in socialChatStore.nearbyAvatars where !n.name.isEmpty {
            if map[n.id] == nil { map[n.id] = n.name }
        }
        return map
    }

    private var threads: [ImThreadSummary] {
        let descriptors = socialChatStore.imChatEntries.map { entry in
            ImMessageDescriptor(
                id: entry.id,
                partnerId: entry.partnerId,
                fromName: entry.fromName,
                text: entry.text,
                outgoing: entry.outgoing,
                timestampMs: entry.timestampMs,
                isMention: entry.isMention
            )
        }
        return ImThreadBuilder.buildThreads(
            messages: descriptors,
            knownNames: knownNames,
            detachedPartners: socialChatStore.detachedImPartners
        )
    }

    var body: some View {
        Group {
            if let partnerId = openPartnerId {
                ImConversationDetailView(
                    partnerId: partnerId,
                    partnerName: resolvedPartnerName(for: partnerId, fallback: openPartnerName),
                    onBack: { openPartnerId = nil },
                    onDetach: {
                        let name = resolvedPartnerName(for: partnerId, fallback: openPartnerName)
                        socialChatStore.detachImConversation(partnerId: partnerId)
                        detachedSheetTarget = DetachedSheetTarget(id: partnerId, name: name)
                    }
                )
            } else {
                threadListView
            }
        }
        .accessibilityIdentifier("messages_view")
        .onAppear {
            socialChatStore.refreshGroupChat()
            consumeTargetIfPresent()
        }
        .onChange(of: socialChatStore.imTargetPartner?.id) { _, _ in
            consumeTargetIfPresent()
        }
        .sheet(item: $detachedSheetTarget, onDismiss: {
            if let target = detachedSheetTarget {
                socialChatStore.reattachImConversation(partnerId: target.id)
            }
        }) { target in
            DetachedConversationSheet(partnerId: target.id, partnerName: target.name)
                .environment(socialChatStore)
        }
    }

    private var threadListView: some View {
        List {
            if threads.isEmpty {
                Text("No direct messages in this session yet. Open People to start a message with a friend or nearby resident.")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(threads) { thread in
                    Button {
                        if thread.isDetached {
                            detachedSheetTarget = DetachedSheetTarget(id: thread.id, name: thread.partnerName)
                        } else {
                            openPartnerId = thread.id
                            openPartnerName = thread.partnerName
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.crop.circle.fill")
                                .linkpointFont(.title2)
                                .foregroundStyle(Color.accentColor)
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(thread.partnerName)
                                        .fontWeight(.semibold)
                                        .lineLimit(1)
                                    if thread.isDetached {
                                        Text("Detached")
                                            .linkpointFont(.caption2)
                                            .fontWeight(.bold)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.18))
                                            .clipShape(RoundedRectangle(cornerRadius: 5))
                                    }
                                    if thread.hasUnreadMention {
                                        Text("@")
                                            .linkpointFont(.caption2)
                                            .fontWeight(.bold)
                                            .foregroundStyle(Color.accentColor)
                                            .accessibilityLabel("Mentioned you")
                                    }
                                }
                                if let typing = socialChatStore.typingIndicatorText(for: thread.id, partnerName: thread.partnerName) {
                                    Text(typing)
                                        .linkpointFont(.subheadline)
                                        .italic()
                                        .foregroundStyle(Color.accentColor)
                                        .lineLimit(1)
                                } else {
                                    Text(thread.lastMessageText)
                                        .linkpointFont(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                            }
                            Spacer()
                            Text(Date(timeIntervalSince1970: TimeInterval(thread.lastTimestampMs) / 1000),
                                 format: .dateTime.hour().minute())
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .frame(minHeight: 48)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("im_thread_row_\(thread.id.uuidString)")
                }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("im_threads_list")
        .refreshable {
            socialChatStore.refreshGroupChat()
        }
    }

    private func resolvedPartnerName(for partnerId: UUID, fallback: String) -> String {
        if let known = knownNames[partnerId], !known.isEmpty { return known }
        if !fallback.isEmpty { return fallback }
        if let incoming = socialChatStore.imChatEntries.last(where: { $0.partnerId == partnerId && !$0.outgoing && !$0.fromName.isEmpty }) {
            return incoming.fromName
        }
        return "Resident"
    }

    private func consumeTargetIfPresent() {
        guard let target = socialChatStore.imTargetPartner else { return }
        openPartnerId = target.id
        openPartnerName = target.name
        socialChatStore.consumeImTarget()
    }
}

private struct ImConversationDetailView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    let partnerId: UUID
    let partnerName: String
    let onBack: () -> Void
    let onDetach: () -> Void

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
                .accessibilityLabel("Back to messages")

                Button {
                    socialChatStore.openResidentProfile(id: partnerId, fallbackName: partnerName)
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(partnerName)
                            .linkpointFont(.headline)
                            .lineLimit(1)
                        Text("Tap to view profile")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 48, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("im_header_profile_button")
                .accessibilityLabel("Open profile for \(partnerName)")

                Spacer()

                Button(action: onDetach) {
                    Label("Detach", systemImage: "rectangle.portrait.and.arrow.right")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 48)
                .accessibilityIdentifier("im_detach_button")
                .accessibilityLabel("Detach conversation into sheet")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        if lines.isEmpty {
                            Text("No messages with \(partnerName) in this session yet.")
                                .foregroundStyle(.secondary)
                                .padding(12)
                        } else {
                            ForEach(lines) { line in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 8) {
                                        Button {
                                            socialChatStore.openResidentProfile(
                                                named: line.fromName,
                                                knownId: line.fromId ?? (line.outgoing ? nil : partnerId)
                                            )
                                        } label: {
                                            Text(line.fromName)
                                                .fontWeight(.bold)
                                                .foregroundStyle(line.outgoing || line.isMention ? Color.accentColor : Color.secondary)
                                        }
                                        .buttonStyle(.plain)
                                        Text(Date(timeIntervalSince1970: TimeInterval(line.timestampMs) / 1000),
                                             format: .dateTime.hour().minute())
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
                                            socialChatStore.openResidentProfile(named: line.fromName, knownId: line.fromId ?? partnerId)
                                        } label: {
                                            Text("\(line.fromName) mentioned you")
                                                .linkpointFont(.caption)
                                                .fontWeight(.bold)
                                                .foregroundStyle(Color.accentColor)
                                        }
                                        .buttonStyle(.plain)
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
                    if let last = lines.last {
                        if UIAccessibility.isReduceMotionEnabled {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        } else {
                            withAnimation {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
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
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                }
                HStack(spacing: 8) {
                    TextField("Message \(partnerName)", text: $text)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.send)
                        .onSubmit { send() }
                        .accessibilityIdentifier("im_composer_field")
                    Button("Send") { send() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .frame(minWidth: 64, minHeight: 48)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("im_send_button")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .accessibilityIdentifier("im_conversation_detail_view")
    }

    private func send() {
        if socialChatStore.sendInstantMessage(partnerId: partnerId, text: text) {
            text = ""
        }
    }
}
