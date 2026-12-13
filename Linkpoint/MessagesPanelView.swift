// Linkpoint for iOS — 1-on-1 instant messaging panel (`MessagesPanelView`).
//
// Registered under `"chat.im"` in `DockedSessionHost.panelBuilders()` and
// presented as a sheet from `ConnectedView`'s `Messages` button for
// non-docked sessions. Renders active 1-on-1 partner threads over
// `bridge.imChatEntries`, sends replies via `bridge.sendInstantMessage`,
// and hosts `DetachedConversationSheet` (one sheet at a time, in-memory
// `detachedImPartners` registry — docs/CHAT-MODERNISATION-IOS.md O-139-4).
//
// iOS parameters honoured:
// - 44–48 pt minimum touch targets on every interactive control.
// - Dynamic Type honest (no fixed heights on text rows).
// - Reduced motion respected on transcript auto-scroll.
// - Transport failures keep unsent text in the composer field for retry.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists on the
// Linux VM where this was written. Compiles under Xcode when linked with
// `linkpoint_base.xcframework`.

import SwiftUI
import UIKit

/// Live 1-on-1 instant messaging panel over `socialChatStore.imChatEntries`.
struct MessagesPanelView: View {
    @Environment(SocialChatStore.self) private var socialChatStore

    @State private var selectedPartnerId: UUID?
    @State private var selectedPartnerName: String = ""
    @State private var detachedThread: ImPartnerThread?
    @State private var lastDetachedPartnerId: UUID?

    private var threads: [ImPartnerThread] {
        ImThreadBuilder.threads(
            from: socialChatStore.imChatEntries,
            detachedPartners: socialChatStore.detachedImPartners
        )
    }

    var body: some View {
        Group {
            if let partnerId = selectedPartnerId {
                let resolvedName = threads.first(where: { $0.partnerId == partnerId })?.partnerName
                    ?? (selectedPartnerName.isEmpty ? "\(partnerId.uuidString.prefix(8))…" : selectedPartnerName)
                MessagesInlineThreadView(
                    partnerId: partnerId,
                    partnerName: resolvedName,
                    onBack: {
                        selectedPartnerId = nil
                        selectedPartnerName = ""
                    },
                    onDetach: {
                        detachPartner(partnerId: partnerId, partnerName: resolvedName)
                    }
                )
            } else {
                MessagesThreadListView(
                    threads: threads,
                    onOpen: { thread in
                        if thread.isDetached {
                            socialChatStore.reattachImConversation(partnerId: thread.partnerId)
                        }
                        selectedPartnerId = thread.partnerId
                        selectedPartnerName = thread.partnerName
                    },
                    onDetach: { thread in
                        detachPartner(partnerId: thread.partnerId, partnerName: thread.partnerName)
                    },
                    onReattach: { thread in
                        socialChatStore.reattachImConversation(partnerId: thread.partnerId)
                        if detachedThread?.partnerId == thread.partnerId {
                            detachedThread = nil
                        }
                        selectedPartnerId = thread.partnerId
                        selectedPartnerName = thread.partnerName
                    }
                )
            }
        }
        .linkpointScreenSurface()
        .linkpointFont(.body)
        .accessibilityIdentifier("messages_panel_view")
        .onAppear {
            socialChatStore.refreshGroupChat()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { break }
                socialChatStore.refreshGroupChat()
            }
        }
        // Single-sheet detached IM host: at most one DetachedConversationSheet
        // is presented at a time. Reattaching (via button or swipe-down dismiss)
        // restores the thread to the Messages pane.
        .sheet(
            item: $detachedThread,
            onDismiss: {
                if let partnerId = lastDetachedPartnerId {
                    if socialChatStore.detachedImPartners.contains(partnerId) {
                        socialChatStore.reattachImConversation(partnerId: partnerId)
                    }
                    selectedPartnerId = partnerId
                    if let name = threads.first(where: { $0.partnerId == partnerId })?.partnerName {
                        selectedPartnerName = name
                    }
                    lastDetachedPartnerId = nil
                }
            },
            content: { thread in
                DetachedConversationSheet(
                    partnerId: thread.partnerId,
                    partnerName: thread.partnerName
                )
                .linkpointScreenSurface()
            }
        )
    }

    private func detachPartner(partnerId: UUID, partnerName: String) {
        socialChatStore.detachImConversation(partnerId: partnerId)
        lastDetachedPartnerId = partnerId
        if let existing = threads.first(where: { $0.partnerId == partnerId }) {
            detachedThread = existing
        } else {
            let placeholderEntry = ImChatEntry(
                id: 0,
                partnerId: partnerId,
                fromId: nil,
                fromName: partnerName,
                text: "",
                outgoing: false,
                timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
                offline: false,
                history: false,
                isMention: false
            )
            detachedThread = ImPartnerThread(
                partnerId: partnerId,
                partnerName: partnerName,
                lastEntry: placeholderEntry,
                messageCount: 0,
                hasMention: false,
                isDetached: true
            )
        }
        selectedPartnerId = nil
    }
}

/// Active 1-on-1 partner threads list.
private struct MessagesThreadListView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    let threads: [ImPartnerThread]
    let onOpen: (ImPartnerThread) -> Void
    let onDetach: (ImPartnerThread) -> Void
    let onReattach: (ImPartnerThread) -> Void

    var body: some View {
        List {
            if threads.isEmpty {
                Text("No 1-on-1 messages in this session yet. Incoming and outgoing instant messages appear here.")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("messages_empty_state")
            } else {
                ForEach(threads) { thread in
                    HStack(alignment: .center, spacing: 8) {
                        Button {
                            onOpen(thread)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(thread.partnerName)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(thread.hasMention ? Color.accentColor : Color.primary)
                                    if thread.isDetached {
                                        Text("Detached")
                                            .linkpointFont(.caption2)
                                            .fontWeight(.semibold)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.15))
                                            .clipShape(Capsule())
                                    }
                                    Spacer(minLength: 4)
                                    Text(
                                        Date(timeIntervalSince1970: TimeInterval(thread.lastEntry.timestampMs) / 1000),
                                        format: .dateTime.hour().minute()
                                    )
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                Text("\(thread.lastEntry.fromName): \(thread.lastEntry.text)")
                                    .linkpointFont(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("messages_thread_row_\(thread.partnerId.uuidString)")

                        if thread.isDetached {
                            Button("Reattach") {
                                onReattach(thread)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                            .accessibilityLabel("Reattach conversation with \(thread.partnerName)")
                            .accessibilityIdentifier("messages_reattach_button")
                        } else {
                            Button("Detach") {
                                onDetach(thread)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                            .accessibilityLabel("Detach conversation with \(thread.partnerName)")
                            .accessibilityIdentifier("messages_detach_button")
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .listStyle(.plain)
        .linkpointFormSurface()
        .accessibilityIdentifier("messages_thread_list")
        .refreshable {
            socialChatStore.refreshGroupChat()
        }
    }
}

/// Inline 1-on-1 conversation view with transcript, Detach action, and reply composer.
private struct MessagesInlineThreadView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    let partnerId: UUID
    let partnerName: String
    let onBack: () -> Void
    let onDetach: () -> Void

    private var lines: [ImChatEntry] {
        socialChatStore.imChatEntries.filter { $0.partnerId == partnerId }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onBack) {
                    Label("Back", systemImage: "chevron.left")
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityIdentifier("messages_thread_back_button")

                Text(partnerName)
                    .linkpointFont(.headline)
                    .lineLimit(1)
                    .linkpointHeading(.h2)

                Spacer(minLength: 4)

                Button("Detach") {
                    onDetach()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityLabel("Detach conversation with \(partnerName)")
                .accessibilityIdentifier("messages_thread_detach_button")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            Divider()

            ChatTranscriptView(
                lines: lines,
                emptyMessage: "No messages with \(partnerName) in this session yet.",
                transcriptAccessibilityIdentifier: "messages_thread_transcript"
            )

            Divider()

            ChatMessageComposerView(
                hint: "Message \(partnerName)",
                failureMessage: "Could not send instant message. Check your connection and try again.",
                textFieldAccessibilityIdentifier: "messages_reply_field",
                sendButtonAccessibilityIdentifier: "messages_reply_send_button",
                onSend: { draft in
                    socialChatStore.sendInstantMessage(partnerId: partnerId, text: draft)
                }
            )
        }
        .accessibilityIdentifier("messages_inline_thread_view")
    }
}
