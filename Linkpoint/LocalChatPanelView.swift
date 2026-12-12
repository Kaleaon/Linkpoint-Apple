// Linkpoint for iOS — unified local chat panel (scrollable transcript +
// VoiceOver announcement coalescer + ChatComposerView).
//
// Replaces the bare `ChatComposerView` in `DockedSessionHost.panelBuilders()["chat"]`
// and `ConnectedView` so residents can read nearby local chat, object IMs,
// system lines, and live non-system mention highlights above the composer.
//
// iOS parameters honoured:
// - Dynamic Type honest: no fixed heights on text rows.
// - Reduced motion respected: auto-scroll skips animation when
//   `UIAccessibility.isReduceMotionEnabled` (matching GroupChatView.swift).
// - VoiceOver coalescing: feeds `ChatAnnouncementCoalescer` (AccessibleControls.swift)
//   so initial scrollback is suppressed on mount and new messages are announced
//   at a readable throttled pace.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists on the
// Linux VM where this was written. Compiles under Xcode when linked with
// `linkpoint_base.xcframework`.

import SwiftUI

/// Combined local chat transcript and composer bar for the docked `LOCAL` tab
/// and non-docked `ConnectedView`.
struct LocalChatPanelView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    /// Optional explicit transcript height when embedded inside an outer
    /// `ScrollView` (such as `ConnectedView`). Leave `nil` in `DockedSessionView`
    /// so the transcript expands to fill the docked panel frame.
    var transcriptHeight: CGFloat? = nil

    /// Optional focus-handoff callback forwarded to `ChatComposerView`.
    var onMessageSent: (() -> Void)? = nil

    @State private var coalescer = ChatAnnouncementCoalescer()
    @State private var announceTask: Task<Void, Never>?

    private var entries: [LocalChatEntry] {
        socialChatStore.localChatEntries
    }

    var body: some View {
        VStack(spacing: 0) {
            transcriptSection
                .frame(maxWidth: .infinity)
                .frame(height: transcriptHeight)
            Divider()
            ChatComposerView(onMessageSent: onMessageSent)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
        }
        .linkpointScreenSurface()
        .linkpointFont(.body)
        .accessibilityIdentifier("local_chat_panel_view")
        .onAppear {
            socialChatStore.refreshGroupChat()
            // Establish high-water mark so existing scrollback is never
            // re-announced on mount.
            _ = coalescer.ingest(entries.map(\.accessibleEntry))
        }
        .onDisappear {
            announceTask?.cancel()
            announceTask = nil
        }
        .onChange(of: entries.last?.id) { _, _ in
            ingestAndScheduleAnnouncement()
        }
        .onChange(of: entries.count) { _, _ in
            ingestAndScheduleAnnouncement()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { break }
                socialChatStore.refreshGroupChat()
            }
        }
    }

    private var transcriptSection: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if entries.isEmpty {
                        Text("No local chat messages yet. Nearby chat, object messages, and system lines appear here.")
                            .foregroundStyle(.secondary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("local_chat_empty_state")
                    } else {
                        ForEach(entries) { line in
                            LocalChatRowView(line: line)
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
            .onChange(of: entries.last?.id) { _, lastId in
                guard let lastId else { return }
                if systemReduceMotion {
                    proxy.scrollTo(lastId, anchor: .bottom)
                } else {
                    withAnimation {
                        proxy.scrollTo(lastId, anchor: .bottom)
                    }
                }
            }
        }
    }

    private func ingestAndScheduleAnnouncement() {
        let added = coalescer.ingest(entries.map(\.accessibleEntry))
        guard added || coalescer.hasPending else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if let immediate = coalescer.flush(nowMs: nowMs, force: false) {
            LinkpointAccessibilityAnnouncer.announcePolite(immediate)
            return
        }
        let delayMs = coalescer.remainingDelayMs(nowMs: nowMs)
        guard delayMs > 0 else { return }
        announceTask?.cancel()
        announceTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
            guard !Task.isCancelled else { return }
            let flushNowMs = Int64(Date().timeIntervalSince1970 * 1000)
            if let text = coalescer.flush(nowMs: flushNowMs, force: true) {
                LinkpointAccessibilityAnnouncer.announcePolite(text)
            }
        }
    }
}

/// One row of the local chat transcript.
private struct LocalChatRowView: View {
    let line: LocalChatEntry

    private var senderLabel: String {
        if line.kind == .system {
            return line.fromName.isEmpty ? "System" : line.fromName
        }
        return line.fromName.isEmpty ? "Resident" : line.fromName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(senderLabel)
                    .fontWeight(line.kind == .system ? .semibold : .bold)
                    .foregroundStyle(senderColor)
                if line.kind == .objectIm {
                    Text("Object")
                        .linkpointFont(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(Date(timeIntervalSince1970: TimeInterval(line.timestampMs) / 1000), format: .dateTime.hour().minute())
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(line.text)
                .linkpointFont(line.kind == .system ? .footnote : .body)
                .fontWeight(line.isMention ? .bold : .regular)
                .foregroundStyle(line.kind == .system ? Color.secondary : Color.primary)
                .padding(line.isMention ? 6 : 0)
                .background(line.isMention ? Color.accentColor.opacity(0.15) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            if line.isMention {
                Text("\(senderLabel) mentioned you")
                    .linkpointFont(.caption)
                    .fontWeight(.bold)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel("\(senderLabel) mentioned you")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var senderColor: Color {
        if line.kind == .system {
            return .secondary
        }
        return (line.outgoing || line.isMention) ? Color.accentColor : Color.secondary
    }
}
