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
    @Environment(\.linkpointReduceMotion) private var linkpointReduceMotion
    var onMessageSent: (() -> Void)?

    @State private var coalescer = ChatAnnouncementCoalescer()
    @State private var announceTask: Task<Void, Never>?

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
                                    links: socialChatStore.parseInlineChatLinks(in: line.text),
                                    onOpenProfile: { openProfile(for: line) },
                                    onTapLink: { span in handleInlineLink(span, for: line) }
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
                    socialChatStore.markLocalChatRead()
                    if let last = entries.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
                .onChange(of: entries.count) { _, _ in
                    socialChatStore.markLocalChatRead()
                    guard let last = entries.last else { return }
                    AccessibilityMotion.withMotionSafeAnimation(
                        inApp: linkpointReduceMotion,
                        system: systemReduceMotion
                    ) {
                        proxy.scrollTo(last.id, anchor: .bottom)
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
            socialChatStore.markLocalChatRead()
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

    private func handleInlineLink(_ span: InlineChatLinkSpan, for line: LocalChatEntry) {
        guard let route = socialChatStore.tapRouteForInlineLink(span) else { return }
        switch route {
        case .slurlConfirmation(let url):
            _ = lifecycleStore.handleExternalSlurl(url)
        case .webCaution:
            _ = socialChatStore.openWebLinkCaution(
                span: span,
                senderName: line.fromName.isEmpty ? nil : line.fromName,
                body: line.text
            )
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
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointHighContrast) private var highContrast
    let line: LocalChatEntry
    let links: [InlineChatLinkSpan]
    let onOpenProfile: () -> Void
    let onTapLink: (InlineChatLinkSpan) -> Void

    private var timestamp: Date {
        Date(timeIntervalSince1970: TimeInterval(line.timestampMs) / 1000)
    }

    private var effectiveHighContrast: Bool {
        highContrast || theme.highContrast
    }

    private var senderColor: Color {
        let cue: AccessibilityCue
        let fallback: LinkpointRGB
        if line.kind == .objectIm {
            cue = .chatObject
            fallback = theme.scheme.tertiary
        } else if line.outgoing {
            cue = .chatSelf
            fallback = theme.scheme.primary
        } else {
            cue = .chatOther
            fallback = line.isMention ? theme.scheme.primary : theme.scheme.onSurfaceVariant
        }
        return AccessibilityCueColors.resolvedColor(
            for: cue,
            preset: colourblindPreset,
            fallback: fallback,
            against: theme.scheme.surface,
            highContrast: effectiveHighContrast
        )
    }

    private var objectBadgeColor: Color {
        AccessibilityCueColors.resolvedColor(
            for: .chatObject,
            preset: colourblindPreset,
            fallback: theme.scheme.tertiary,
            against: theme.scheme.surface,
            highContrast: effectiveHighContrast
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if line.kind == .system {
                HStack(spacing: 8) {
                    Text("System")
                        .linkpointFont(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    Text(timestamp, format: .dateTime.hour().minute())
                        .linkpointFont(.caption)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                }
                Text(line.text)
                    .linkpointFont(.subheadline)
                    .italic()
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .padding(.vertical, 2)
            } else {
                HStack(spacing: 8) {
                    Button(action: onOpenProfile) {
                        Text(line.fromName.isEmpty ? "Resident" : line.fromName)
                            .fontWeight(.bold)
                            .foregroundStyle(senderColor)
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open profile for \(line.fromName.isEmpty ? "Resident" : line.fromName)")
                    if line.kind == .objectIm {
                        Text("Object")
                            .linkpointFont(.caption2)
                            .foregroundStyle(objectBadgeColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(objectBadgeColor.opacity(0.18))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .accessibilityLabel("Object chat")
                    }
                    Text(timestamp, format: .dateTime.hour().minute())
                        .linkpointFont(.caption)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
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
                if !links.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(links, id: \.utf16Start) { span in
                            Button {
                                onTapLink(span)
                            } label: {
                                Label(
                                    span.rawText,
                                    systemImage: span.kind == .slurl ? "location.fill" : "safari"
                                )
                                .linkpointFont(.footnote)
                                .underline()
                                .frame(minHeight: CGFloat(InlineChatLinkParser.minimumTapTargetPoints), alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}
