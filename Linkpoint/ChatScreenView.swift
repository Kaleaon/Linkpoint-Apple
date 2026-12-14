// Linkpoint for iOS — full Chat screen with Local, Messages, and Groups
// segments, live local chat transcript, channel selector, Whisper/Say/Shout
// modes, `/me` trigger, and mention highlighting (Requirements 1 & 2).
//
// iOS parameters honoured:
// - 48 pt minimum touch targets on interactive controls.
// - Dynamic Type honest (no fixed row heights).
// - Reduced-motion scroll behaviour (`AccessibilityMotion` combining
//   `accessibilityReduceMotion` and `linkpointReduceMotion`).
// - Safe-area aware; no desktop window or hover assumptions.
// - `/lua` macros and consumed CmdLine commands never go to public chat.
// - Group chat sessions are NEVER auto-joined at login.

import SwiftUI

enum ChatScreenSegment: String, CaseIterable, Identifiable {
    case local = "Local"
    case messages = "Messages"
    case groups = "Groups"

    var id: String { rawValue }

    var labelKey: L10nKey {
        switch self {
        case .local: return L10n.Shell.Chat.segmentLocal
        case .messages: return L10n.Shell.Chat.segmentMessages
        case .groups: return L10n.Shell.Chat.segmentGroups
        }
    }
}

struct ChatScreenView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @State private var selectedSegment: ChatScreenSegment = .local
    @State private var showingPresenceSettings = false
    @State private var showingChatLogs = false

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Picker(L10n.Shell.Chat.sectionPicker.key, selection: $selectedSegment) {
                ForEach(ChatScreenSegment.allCases) { segment in
                    Text(segment.labelKey.key).tag(segment)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .accessibilityIdentifier("chat_screen_segment_picker")

            Divider()

            switch selectedSegment {
            case .local:
                LocalChatPaneView()
            case .messages:
                MessagesView()
            case .groups:
                GroupChatView()
            }
        }
        .accessibilityIdentifier("chat_screen_view")
        .onAppear {
            socialChatStore.refreshGroupChat()
        }
        .onChange(of: socialChatStore.imTargetPartner?.id) { _, targetId in
            if targetId != nil {
                selectedSegment = .messages
            }
        }
        .onChange(of: socialChatStore.groupTarget) { _, target in
            if target != nil {
                selectedSegment = .groups
            }
        }
        .sheet(isPresented: $showingPresenceSettings) {
            PresenceSettingsView(config: socialChatStore.presenceConfig)
                .environment(socialChatStore)
        }
        .sheet(isPresented: $showingChatLogs) {
            ChatLogHistoryView()
                .environment(socialChatStore)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            PresenceStatusChip { showingPresenceSettings = true }
            Spacer()
            Button {
                showingChatLogs = true
            } label: {
                Label(L10n.Shell.Chat.logsButton.key, systemImage: "doc.text.magnifyingglass")
                    .linkpointFont(.subheadline)
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 48)
            .accessibilityIdentifier("chat_screen_logs_button")
            .accessibilityLabel(L10n.Shell.Chat.logsA11y.key)

            NotificationBellButton()
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }
}

// MARK: - Local chat transcript + enhanced composer

private struct LocalChatPaneView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.locale) private var locale
    @State private var draft = ""
    @State private var chatMode: LocalChatMode = .say
    @State private var channel: Int32 = 0
    @State private var customChannelText = "0"
    @State private var showingChannelPopover = false
    @State private var lastOutcome: String?
    @FocusState private var composerFocused: Bool

    private var mentionCandidates: [String] {
        guard let prefix = MentionCompletion.trailingMentionPrefix(in: draft) else {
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
            PendingOffersBannerView()
            LocalChatTranscriptView(lines: socialChatStore.localChatEntries)
            Divider()
            composerArea
        }
    }

    private var composerArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !mentionCandidates.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(mentionCandidates, id: \.self) { name in
                            Button("@\(name)") {
                                draft = MentionCompletion.completed(text: draft, fullName: name)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .frame(minHeight: 44)
                            .accessibilityLabel(L10n.Shell.Chat.mentionNameA11y.formatted(in: locale, values: ["name": name]))
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }

            // Mode (Whisper / Say / Shout), Channel selector, and `/me` trigger.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(LocalChatMode.allCases) { mode in
                            Button {
                                chatMode = mode
                            } label: {
                                Label("\(mode.label) (\(mode.rangeDescription))",
                                      systemImage: chatMode == mode ? "checkmark" : "speaker.wave.2")
                            }
                        }
                    } label: {
                        Label(chatMode.label, systemImage: "waveform")
                            .linkpointFont(.subheadline)
                            .fontWeight(.medium)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("local_chat_mode_menu")
                    .accessibilityLabel(L10n.Shell.Chat.modeRangeA11y.formatted(in: locale, values: [
                        "label": chatMode.label,
                        "range": chatMode.rangeDescription,
                    ]))

                    Button {
                        customChannelText = String(channel)
                        showingChannelPopover = true
                    } label: {
                        Label(
                            L10n.Shell.Chat.channelShort.formatted(in: locale, values: ["channel": "\(channel)"]),
                            systemImage: "number"
                        )
                        .linkpointFont(.subheadline)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("local_chat_channel_button")
                    .accessibilityLabel(L10n.Shell.Chat.channelA11y.formatted(in: locale, values: ["channel": "\(channel)"]))
                    .popover(isPresented: $showingChannelPopover) {
                        ChannelSelectorSheet(
                            channel: $channel,
                            customChannelText: $customChannelText,
                            onDismiss: { showingChannelPopover = false }
                        )
                    }

                    Button {
                        draft = LocalChatInputParser.applyEmotePrefix(to: draft)
                        composerFocused = true
                    } label: {
                        Text(verbatim: "/me")
                            .linkpointFont(.subheadline)
                            .fontWeight(.semibold)
                    }
                    .buttonStyle(.bordered)
                    .frame(minWidth: 48, minHeight: 48)
                    .accessibilityIdentifier("local_chat_emote_button")
                    .accessibilityLabel(L10n.Shell.Chat.emotePrefixA11y.key)
                }
                .padding(.horizontal, 12)
            }

            HStack(spacing: 8) {
                TextField(placeholderText, text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .focused($composerFocused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.sentences)
                    .submitLabel(.send)
                    .onSubmit { submit() }
                    .accessibilityIdentifier("local_chat_input_field")
                    .accessibilityLabel(L10n.Shell.Chat.localMessageA11y.key)
                    .accessibilityHint(L10n.Shell.Chat.localMessageHint.key)

                Button(L10n.Common.send.key) { submit() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minWidth: 64, minHeight: 48)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("local_chat_send_button")
                    .accessibilityLabel(L10n.Shell.Chat.sendLocalMessageA11y.key)
            }
            .padding(.horizontal, 12)

            if let lastOutcome {
                Text(lastOutcome)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
            }
        }
        .padding(.vertical, 8)
    }

    private var placeholderText: String {
        if channel != 0 {
            return L10n.Shell.Chat.placeholderOnChannel.formatted(in: locale, values: [
                "mode": chatMode.label,
                "channel": "\(channel)",
            ])
        }
        return L10n.Shell.Chat.placeholderNearby.formatted(in: locale, values: ["mode": chatMode.label])
    }

    private func submit() {
        let line = draft
        socialChatStore.sendChatLine(line, mode: chatMode, channel: channel) { outcome in
            switch outcome {
            case .sent:
                draft = ""
                composerFocused = false
                lastOutcome = nil
            case .consumed:
                draft = ""
                composerFocused = false
                lastOutcome = L10n.Shell.Chat.outcomeCommandRan.localized(in: locale)
            case .macro:
                draft = ""
                composerFocused = false
                lastOutcome = L10n.Shell.Chat.outcomeMacroRan.localized(in: locale)
            case .notConnected:
                lastOutcome = L10n.Shell.Chat.outcomeNotConnected.localized(in: locale)
            case .empty:
                break
            }
        }
    }
}

private struct ChannelSelectorSheet: View {
    @Binding var channel: Int32
    @Binding var customChannelText: String
    let onDismiss: () -> Void

    private let quickChannels: [Int32] = [0, 1, 2, 9, 99]

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.Shell.Chat.quickChannels.key) {
                    HStack(spacing: 8) {
                        ForEach(quickChannels, id: \.self) { ch in
                            Button("\(ch)") {
                                channel = ch
                                customChannelText = String(ch)
                                onDismiss()
                            }
                            .buttonStyle(.bordered)
                            .frame(minWidth: 48, minHeight: 48)
                        }
                    }
                }
                Section(L10n.Shell.Chat.customChannel.key) {
                    TextField(L10n.Shell.Chat.channelNumberPlaceholder.key, text: $customChannelText)
                        .keyboardType(.numbersAndPunctuation)
                        .accessibilityIdentifier("local_chat_custom_channel_field")
                    Button(L10n.Shell.Chat.applyChannel.key) {
                        if let parsed = Int32(customChannelText.trimmingCharacters(in: .whitespaces)) {
                            channel = parsed
                            onDismiss()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 48)
                }
            }
            .navigationTitle(L10n.Shell.Chat.chatChannelTitle.key)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.close.key) { onDismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Live local chat transcript

private struct LocalChatTranscriptView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.linkpointReduceMotion) private var linkpointReduceMotion
    let lines: [LocalChatEntry]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if lines.isEmpty {
                        Text(L10n.Shell.Chat.nearbyEmptyState.key)
                            .foregroundStyle(.secondary)
                            .padding(14)
                    } else {
                        ForEach(lines) { line in
                            LocalChatRowView(line: line)
                                .id(line.id)
                                .padding(.horizontal, 12)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            .accessibilityIdentifier("local_chat_transcript")
            .onAppear {
                if let last = lines.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onChange(of: lines.count) { _, _ in
                guard let last = lines.last else { return }
                AccessibilityMotion.withMotionSafeAnimation(
                    inApp: linkpointReduceMotion,
                    system: systemReduceMotion
                ) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }
}

private struct LocalChatRowView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.locale) private var locale
    let line: LocalChatEntry

    private var senderDisplayName: String {
        line.fromName.isEmpty ? L10n.Shell.Chat.residentFallback.localized(in: locale) : line.fromName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if line.kind == .system {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(line.text)
                        .linkpointFont(.footnote)
                        .italic()
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    timestampView
                }
            } else {
                HStack(spacing: 8) {
                    Button {
                        socialChatStore.openResidentProfile(named: line.fromName, knownId: line.fromId)
                    } label: {
                        Text(senderDisplayName)
                            .fontWeight(.bold)
                            .foregroundStyle(line.outgoing || line.isMention ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Shell.Chat.openProfileForNameA11y.formatted(in: locale, values: ["name": senderDisplayName]))

                    if line.kind == .objectIm {
                        Text(L10n.Shell.Chat.objectBadge.key)
                            .linkpointFont(.caption2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.18))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    timestampView
                }

                Text(line.displayText)
                    .fontWeight(line.isMention ? .bold : .regular)
                    .italic(line.isEmote)
                    .padding(line.isMention ? 6 : 0)
                    .background(line.isMention ? Color.accentColor.opacity(0.15) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                if line.isMention {
                    Button {
                        socialChatStore.openResidentProfile(named: line.fromName, knownId: line.fromId)
                    } label: {
                        Text(L10n.Shell.Chat.mentionedYou.formatted(in: locale, values: ["name": line.fromName]))
                            .linkpointFont(.caption)
                            .fontWeight(.bold)
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Shell.Chat.mentionedYouA11y.formatted(in: locale, values: ["name": line.fromName]))
                }
            }
        }
    }

    private var timestampView: some View {
        Text(Date(timeIntervalSince1970: TimeInterval(line.timestampMs) / 1000), format: .dateTime.hour().minute())
            .linkpointFont(.caption)
            .foregroundStyle(.secondary)
    }
}
