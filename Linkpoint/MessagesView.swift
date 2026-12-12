// Linkpoint for iOS — 1:1 Instant Messages view.
//
// Groups `SessionBridge.imChatEntries` by partner via
// `ImThreadGrouper`, renders inline 1:1 threads sending through
// `SessionBridge.sendInstantMessage`, and hosts
// `DetachedConversationSheet` via `SessionBridge.detachedImPartners`.

import SwiftUI
import UIKit

struct MessagesView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SessionBridge.self) private var bridge

    @State private var openPartnerId: UUID?
    @State private var openPartnerName = ""
    @State private var detachedSheetTarget: ResidentProfileTarget?

    private var activeImTarget: ImTarget? {
        if let pending = bridge.imTarget {
            return pending
        }
        if let openPartnerId {
            return ImTarget(partnerId: openPartnerId, partnerName: openPartnerName)
        }
        return nil
    }

    private var threads: [ImConversationSummary] {
        ImThreadGrouper.group(
            entries: bridge.imChatEntries,
            friends: bridge.friendsList,
            nearby: bridge.nearbyResidents,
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
                        .navigationTitle("Messages")
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
        .accessibilityIdentifier("messages_view")
        .onAppear {
            bridge.refreshGroupChat()
            consumePendingImTarget()
        }
        .onChange(of: bridge.imTarget) { _, _ in
            consumePendingImTarget()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { break }
                bridge.refreshGroupChat()
            }
        }
        .sheet(item: $detachedSheetTarget, onDismiss: {
            if let partnerId = openPartnerId, bridge.detachedImPartners.contains(partnerId) {
                bridge.reattachImConversation(partnerId: partnerId)
            }
        }) { target in
            DetachedConversationSheet(
                partnerId: target.id,
                partnerName: target.name,
                onOpenProfile: { id, name in
                    detachedSheetTarget = nil
                    bridge.reattachImConversation(partnerId: target.id)
                    bridge.openProfile(id: id, name: name)
                }
            )
            .environment(bridge)
            .onDisappear {
                if bridge.detachedImPartners.contains(target.id) {
                    bridge.reattachImConversation(partnerId: target.id)
                }
            }
        }
    }

    @ViewBuilder
    private var messagesContent: some View {
        if let partnerId = openPartnerId {
            let resolvedName = threads.first(where: { $0.id == partnerId })?.partnerName
                ?? (openPartnerName.isEmpty ? partnerId.uuidString : openPartnerName)
            ImThreadDetailView(
                partnerId: partnerId,
                partnerName: resolvedName,
                isDetached: bridge.detachedImPartners.contains(partnerId),
                onBack: { openPartnerId = nil },
                onDetach: {
                    bridge.detachImConversation(partnerId: partnerId)
                    detachedSheetTarget = ResidentProfileTarget(id: partnerId, name: resolvedName)
                },
                onOpenProfile: { id, name in
                    bridge.openProfile(id: id, name: name)
                }
            )
        } else {
            ImConversationListView(
                threads: threads,
                detachedPartners: bridge.detachedImPartners,
                onOpen: { thread in
                    if bridge.detachedImPartners.contains(thread.id) {
                        detachedSheetTarget = ResidentProfileTarget(id: thread.id, name: thread.partnerName)
                    } else {
                        openPartnerId = thread.id
                        openPartnerName = thread.partnerName
                    }
                },
                onOpenProfile: { thread in
                    bridge.openProfile(id: thread.id, name: thread.partnerName)
                }
            )
        }
    }

    private func consumePendingImTarget() {
        guard let target = bridge.imTarget else { return }
        openPartnerId = target.partnerId
        openPartnerName = target.partnerName
        bridge.consumeImTarget()
    }
}

private struct ImConversationListView: View {
    @Environment(SessionBridge.self) private var bridge
    let threads: [ImConversationSummary]
    let detachedPartners: Set<UUID>
    let onOpen: (ImConversationSummary) -> Void
    let onOpenProfile: (ImConversationSummary) -> Void

    var body: some View {
        List {
            if threads.isEmpty {
                Text("No instant messages yet. Pick a resident in Friends to start a 1:1 conversation.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(threads) { thread in
                    let isDetached = detachedPartners.contains(thread.id)
                    HStack(spacing: 12) {
                        Button {
                            onOpen(thread)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "bubble.left.and.bubble.right.fill")
                                    .foregroundStyle(isDetached ? Color.accentColor : Color.secondary)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(thread.partnerName)
                                        .fontWeight(.semibold)
                                        .lineLimit(1)
                                    if let last = thread.lastEntry {
                                        Text("\(last.outgoing ? "You" : last.fromName): \(last.text)")
                                            .linkpointFont(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                    } else {
                                        Text("Tap to send a message")
                                            .linkpointFont(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if isDetached {
                                    Text("Detached")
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
                        .accessibilityLabel("Open profile for \(thread.partnerName)")
                    }
                }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("im_conversations_list")
        .refreshable {
            bridge.refreshGroupChat()
        }
    }
}

private struct ImThreadDetailView: View {
    @Environment(SessionBridge.self) private var bridge
    let partnerId: UUID
    let partnerName: String
    let isDetached: Bool
    let onBack: () -> Void
    let onDetach: () -> Void
    let onOpenProfile: (UUID, String) -> Void

    @State private var text = ""

    private var lines: [ImChatEntry] {
        bridge.imChatEntries.filter { $0.partnerId == partnerId }
    }

    private var mentionCandidates: [String] {
        guard let prefix = MentionCompletion.trailingMentionPrefix(in: text) else {
            return []
        }
        return MentionCompletion.candidates(
            prefix: prefix,
            names: bridge.mentionCandidateNames,
            excluding: bridge.signedInDisplayName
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
                    onOpenProfile(partnerId, partnerName)
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(partnerName)
                            .linkpointFont(.headline)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(isDetached ? "Detached in sheet" : "Tap name for profile")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open profile for \(partnerName)")

                Spacer()

                Button(action: onDetach) {
                    Label("Detach", systemImage: "rectangle.portrait.and.arrow.right")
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
                            Text("No messages with \(partnerName) in this session yet.")
                                .foregroundStyle(.secondary)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            ForEach(lines) { line in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 8) {
                                        Button {
                                            openSenderProfile(for: line)
                                        } label: {
                                            Text(line.fromName.isEmpty ? partnerName : line.fromName)
                                                .fontWeight(.bold)
                                                .foregroundStyle(line.outgoing || line.isMention ? Color.accentColor : Color.secondary)
                                                .frame(minHeight: 44, alignment: .leading)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Open profile for \(line.fromName.isEmpty ? partnerName : line.fromName)")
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
                                            Text("\(line.fromName) mentioned you")
                                                .linkpointFont(.caption)
                                                .fontWeight(.bold)
                                                .foregroundStyle(Color.accentColor)
                                                .frame(minHeight: 44, alignment: .leading)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("\(line.fromName) mentioned you. Tap to open profile.")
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
                    if UIAccessibility.isReduceMotionEnabled {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    } else {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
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
                                .accessibilityLabel("Mention \(name)")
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
        let resolvedId = line.fromId ?? (line.outgoing ? bridge.selfId : partnerId)
        guard let targetId = resolvedId else { return }
        let name = line.fromName.isEmpty ? partnerName : line.fromName
        onOpenProfile(targetId, name)
    }

    private func send() {
        if bridge.sendInstantMessage(partnerId: partnerId, text: text) {
            text = ""
        }
    }
}
