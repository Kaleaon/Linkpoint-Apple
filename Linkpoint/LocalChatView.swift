// Linkpoint for iOS — live local chat transcript + composer.
//
// Renders live `ChatKind.local`, `ChatKind.objectIm`, and
// `ChatKind.system` rows from `SessionBridge.localChatEntries`
// above `ChatComposerView`, highlighting `@mentions` on non-system
// lines (`docs/CHAT-MODERNISATION-IOS.md` D139.7) and letting the
// resident tap a sender name or mention to open `ResidentProfileSheet`.
//
// Kept strictly separate from `ChatLogHistoryView` (the saved disk
// archive sheet). Follows iOS accessibility rules from
// `GroupChatView.swift`: 44–48 pt touch targets, Dynamic Type text
// rows without fixed heights, and reduced-motion scroll guards.

import SwiftUI

struct LocalChatView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    var onMessageSent: (() -> Void)? = nil

    private var entries: [LocalChatEntry] {
        socialChatStore.localChatEntries
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        if entries.isEmpty {
                            Text("Local chat messages from nearby residents, objects, and the simulator will appear here.")
                                .foregroundStyle(.secondary)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            ForEach(entries) { line in
                                LocalChatRowView(
                                    line: line,
                                    onOpenProfile: { openProfile(for: line) }
                                )
                                .id(line.id)
                                .padding(.horizontal, 12)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .accessibilityIdentifier("local_chat_transcript")
                .onAppear {
                    if let last = entries.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
                .onChange(of: entries.count) { _, _ in
                    guard let last = entries.last else { return }
                    if systemReduceMotion {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    } else {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }
            Divider()
            ChatComposerView(onMessageSent: onMessageSent)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .accessibilityIdentifier("local_chat_view")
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
    }

    private func openProfile(for line: LocalChatEntry) {
        guard line.kind != .system else { return }
        let resolvedId = line.fromId
            ?? (line.outgoing
                ? lifecycleStore.selfId
                : socialChatStore.resolveResidentId(
                    name: line.fromName,
                    selfId: lifecycleStore.selfId,
                    signedInDisplayName: lifecycleStore.signedInDisplayName
                ))
        guard let targetId = resolvedId else { return }
        let displayName = line.fromName.isEmpty ? "Resident" : line.fromName
        socialChatStore.openProfile(id: targetId, name: displayName)
    }
}

private struct LocalChatRowView: View {
    let line: LocalChatEntry
    let onOpenProfile: () -> Void

    private var timestamp: Date {
        Date(timeIntervalSince1970: TimeInterval(line.timestampMs) / 1000)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if line.kind == .system {
                HStack(spacing: 8) {
                    Text("System")
                        .linkpointFont(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                    Text(timestamp, format: .dateTime.hour().minute())
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(line.text)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            } else {
                HStack(spacing: 8) {
                    Button(action: onOpenProfile) {
                        Text(line.fromName.isEmpty ? "Resident" : line.fromName)
                            .fontWeight(.bold)
                            .foregroundStyle(line.outgoing || line.isMention ? Color.accentColor : Color.secondary)
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open profile for \(line.fromName.isEmpty ? "Resident" : line.fromName)")
                    if line.kind == .objectIm {
                        Text("Object")
                            .linkpointFont(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.18))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .accessibilityLabel("Object chat")
                    }
                    Text(timestamp, format: .dateTime.hour().minute())
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(line.text)
                    .fontWeight(line.isMention ? .bold : .regular)
                    .padding(6)
                    .background(line.isMention ? Color.accentColor.opacity(0.15) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                if line.isMention {
                    Button(action: onOpenProfile) {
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
        }
        .accessibilityElement(children: .contain)
    }
}
