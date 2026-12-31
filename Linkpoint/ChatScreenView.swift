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
    /// `@shownames=n` / `@shownametags=n` (session 1482):
    /// anonymise other residents in nearby chat. Threaded as
    /// a value from the dispatcher (which owns the restriction
    /// store) so hosts without that environment stay safe.
    var hideResidentNames: Bool = false
    @Environment(SocialChatStore.self) private var socialChatStore
    @State private var selectedSegment: ChatScreenSegment = .local
    @State private var showingPresenceSettings = false
    @State private var showingChatLogs = false
    @State private var chatLogInitialChannel: String?
    @State private var chatLogInitialQuery: String?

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
                LocalChatPaneView(
                    hideResidentNames: hideResidentNames,
                    onSearchOlderLogs: { query in
                        chatLogInitialChannel = TranscriptSearchEngine.localChatChannelKey
                        chatLogInitialQuery = query
                        showingChatLogs = true
                    }
                )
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
            PresenceSettingsView(
                config: socialChatStore.presenceConfig,
                chatTypingPreferences: socialChatStore.chatTypingPreferences
            )
            .environment(socialChatStore)
        }
        .sheet(isPresented: $showingChatLogs) {
            ChatLogHistoryView(
                initialChannelKey: chatLogInitialChannel,
                initialQuery: chatLogInitialQuery
            )
            .environment(socialChatStore)
        }
    }

    private var translationAvailable: Bool {
        #if canImport(Translation)
            if #available(iOS 17.4, macOS 14.4, visionOS 2.0, *) {
                return true
            }
        #endif
        return false
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            PresenceStatusChip { showingPresenceSettings = true }
            Spacer()
            // Declutter slice 3 (#2444): logs + local
            // translate collapse into one overflow menu;
            // presence + notifications stay visible.
            Menu {
                ForEach(
                    ChatChromeOverflowPolicy.overflowItems(
                        segment: selectedSegment,
                        translationAvailable: translationAvailable
                    ),
                    id: \.self
                ) { item in
                    switch item {
                    case .logs:
                        Button {
                            chatLogInitialChannel = nil
                            chatLogInitialQuery = nil
                            showingChatLogs = true
                        } label: {
                            Label(
                                L10n.Shell.Chat.logsButton.key,
                                systemImage: "doc.text.magnifyingglass"
                            )
                        }
                        .accessibilityIdentifier(
                            "chat_screen_logs_button"
                        )
                        .accessibilityLabel(
                            L10n.Shell.Chat.logsA11y.key
                        )
                    case .translate:
                        Button {
                            socialChatStore
                                .toggleTranslateIncomingChat()
                        } label: {
                            Label(
                                L10n.Settings.translateChat.key,
                                systemImage: socialChatStore
                                    .translateIncomingChat
                                    ? "checkmark"
                                    : "character.bubble"
                            )
                        }
                        .accessibilityIdentifier(
                            "local_chat_translate_toggle"
                        )
                        .accessibilityLabel(
                            L10n.Settings.translateChat.key
                        )
                        .accessibilityAddTraits(
                            socialChatStore
                                .translateIncomingChat
                                ? .isSelected : []
                        )
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .linkpointFont(.subheadline)
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 48)
            .accessibilityIdentifier(
                "chat_screen_chrome_overflow"
            )
            .accessibilityLabel(
                L10n.Shell.Ui.moreActions.key
            )

            NotificationBellButton()
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }
}

// MARK: - Local chat transcript + enhanced composer

private struct LocalChatPaneView: View {
    var hideResidentNames: Bool = false
    var onSearchOlderLogs: ((String) -> Void)?
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(ContactSetsStore.self) private var contactSetsStore
    @Environment(ChatAutoReplaceStore.self) private var injectedAutoReplaceStore: ChatAutoReplaceStore?
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @State private var draft = ""
    @State private var recalledText: String?
    @State private var chatMode: LocalChatMode = .say
    @State private var channel: Int32 = 0
    @State private var customChannelText = "0"
    @State private var showingChannelPopover = false
    @State private var lastOutcome: String?
    @State private var autoReplaceController = ChatAutoReplaceController()
    @State private var searchState = TranscriptSearchState()
    @State private var searchMatches: [TranscriptSearchMatch] = []
    @FocusState private var composerFocused: Bool

    private func searchableSenderName(for line: LocalChatEntry) -> String {
        guard line.kind != .system else { return "" }
        let fallback = L10n.Shell.Chat.residentFallback.localized(in: locale)
        let baseName = RlvaUiGateDecision.chatSenderDisplayName(
            line.fromName,
            outgoing: line.outgoing,
            isObject: line.kind == .objectIm,
            hideNames: hideResidentNames,
            fallback: fallback
        )
        guard line.kind == .local, !line.outgoing, !hideResidentNames, let fromId = line.fromId else {
            return baseName
        }
        return contactSetsStore.displayName(
            for: fromId,
            gridName: baseName,
            hideResidentNames: hideResidentNames,
            fallback: fallback
        )
    }

    private func recomputeSearchMatches() {
        guard searchState.hasActiveQuery else {
            searchMatches = []
            searchState.syncMatches([])
            return
        }
        let items = socialChatStore.localChatEntries.enumerated().map { index, line in
            SearchableTranscriptItem(
                messageIndex: index,
                messageId: line.id,
                senderHeader: searchableSenderName(for: line),
                displayBody: line.kind == .system ? line.text : line.displayText
            )
        }
        let computed = TranscriptSearchEngine.computeTranscriptSearchMatches(
            items: items,
            query: searchState.query
        )
        searchMatches = computed
        searchState.syncMatches(computed)
    }

    private var autoReplaceStore: ChatAutoReplaceStore {
        injectedAutoReplaceStore ?? .shared
    }

    private var mentionCandidates: [String] {
        // @shownames=n: completion would list the very names
        // the lock hides (session 1482).
        MentionCompletion.candidates(
            in: draft,
            socialChatStore: socialChatStore,
            lifecycleStore: lifecycleStore,
            hideResidentNames: hideResidentNames
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(L10n.Shell.Chat.nearbyChat.key)
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                Spacer()
                TranscriptSearchHeaderButton(
                    isOpen: searchState.isOpen,
                    accessibilityIdentifierPrefix: "local_chat"
                ) {
                    searchState.toggle()
                    recomputeSearchMatches()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 2)

            InlineTranscriptSearchBar(
                isOpen: searchState.isOpen,
                query: searchState.query,
                activeMatchIndex: searchState.activeMatchIndex,
                totalMatches: searchMatches.count,
                accessibilityIdentifierPrefix: "local_chat",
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
                onSearchOlderLogs: onSearchOlderLogs.map { handoff in
                    { handoff(searchState.trimmedQuery) }
                }
            )

            PendingOffersBannerView()
            LocalChatTranscriptView(
                lines: socialChatStore.localChatEntries,
                hideResidentNames: hideResidentNames,
                searchQuery: searchState.query,
                isSearchOpen: searchState.isOpen,
                activeSearchMatch: searchState.activeMatch(in: searchMatches),
                searchNavigationRevision: searchState.navigationRevision
            )
            Divider()
            composerArea
        }
        .onChange(of: socialChatStore.localChatEntries.count) { _, _ in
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
                    .popoverCloseAudio(
                        isPresented: showingChannelPopover
                    )

                    Button {
                        draft = LocalChatInputParser.applyEmotePrefix(to: draft)
                        autoReplaceController.syncExternalText(draft)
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

                    if !socialChatStore.localChatInputHistory.isEmpty {
                        Menu {
                            ForEach(
                                Array(socialChatStore.localChatInputHistory.recentLines.enumerated()),
                                id: \.offset
                            ) { _, line in
                                Button {
                                    applyRecentLine(line)
                                } label: {
                                    Text(verbatim: line)
                                }
                            }
                        } label: {
                            Label(L10n.Shell.Chat.recentLines.key, systemImage: "clock.arrow.circlepath")
                                .linkpointFont(.subheadline)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("local_chat_recent_lines_menu")
                        .accessibilityLabel(L10n.Shell.Chat.recentLinesA11y.key)
                    }
                }
                .padding(.horizontal, 12)
            }

            if let edit = autoReplaceController.pendingUndo {
                ChatAutoReplaceUndoBanner(edit: edit) {
                    if let restored = autoReplaceController.undo() {
                        draft = restored
                    }
                }
                .padding(.horizontal, 12)
            }

            if socialChatStore.localChatInputHistory.canStepUp || socialChatStore.localChatInputHistory.canStepDown {
                HStack(spacing: 8) {
                    if socialChatStore.localChatInputHistory.isNavigating {
                        Text(verbatim: L10n.Shell.Chat.historyRecalling.localized(in: locale))
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        recallPrevious()
                    } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(!socialChatStore.localChatInputHistory.canStepUp)
                    .accessibilityIdentifier("local_chat_history_recall_prev")
                    .accessibilityLabel(L10n.Shell.Chat.historyPreviousA11y.key)
                    Button {
                        recallNext()
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(!socialChatStore.localChatInputHistory.canStepDown)
                    .accessibilityIdentifier("local_chat_history_recall_next")
                    .accessibilityLabel(L10n.Shell.Chat.historyNextA11y.key)
                }
                .padding(.horizontal, 12)
            }
            HStack(spacing: 8) {
                TextField(placeholderText, text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .focusEffectDisabled()
                    .focused($composerFocused)
                    .linkpointFocusRing(isFocused: composerFocused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.sentences)
                    .submitLabel(.send)
                    .onSubmit { submit() }
                    .onKeyPress(.upArrow) { historyKey(previous: true) }
                    .onKeyPress(.downArrow) { historyKey(previous: false) }
                    .onChange(of: draft) { oldValue, newValue in
                        let effectiveText: String
                        if let replaced = autoReplaceController.handleTextChange(
                            from: oldValue,
                            to: newValue,
                            store: autoReplaceStore,
                            isLocalChat: true,
                            commandLineEnabled: channel == 0 && socialChatStore.cmdLinePreferences.enabled,
                            isViewerCommandInput: { isViewerCommandInput($0) }
                        ) {
                            draft = replaced
                            effectiveText = replaced
                        } else {
                            effectiveText = newValue
                        }
                        cancelHistoryRecallIfEdited(effectiveText)
                        socialChatStore.setLocalChatTyping(
                            channel == 0
                                && !effectiveText
                                .trimmingCharacters(
                                    in: .whitespacesAndNewlines
                                )
                                .isEmpty
                        )
                    }
                    .onChange(of: composerFocused) {
                        _, focused in
                        if !focused {
                            socialChatStore
                                .setLocalChatTyping(false)
                        }
                    }
                    .accessibilityIdentifier("local_chat_input_field")
                    .accessibilityLabel(L10n.Shell.Chat.localMessageA11y.key)
                    .accessibilityHint(L10n.Shell.Chat.localMessageHint.key)
                    // Bevel per-field
                    // adoption (c1267): the
                    // local chat input field
                    // takes the s2066
                    // text-field bevel host
                    // (sunken, rimless),
                    // applied on the field
                    // control. Third
                    // plain-TextField census
                    // gap after the labeled
                    // census completed at
                    // 144 opt-in call sites
                    // (c1266 abuse
                    // coordinate, s2243 radar
                    // IM first). No disabled
                    // gate on this field, so
                    // enabled is true. The
                    // s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil
                    // on shipped packs,
                    // G-544-1); the overlay
                    // is decorative and
                    // hit-test-transparent,
                    // label, binding, style,
                    // focus, submit, history
                    // keys, change handlers
                    // and accessibility
                    // untouched.
                    .textFieldWellBevelHost(
                        enabled: true,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)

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
        .chatReadingMeasure()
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

    private func isViewerCommandInput(_ raw: String) -> Bool {
        let first = ChatAutoReplaceEngine.firstWord(raw)
        guard !first.isEmpty else { return false }
        return socialChatStore.cmdLinePreferences.commandForWord(first) != nil
    }

    // Session 1621: sent-message history recall (c798 buffer,
    // Android ChatComposerAssistUi strip). Touch chips above
    // the keyboard inside the safe area; hardware Up/Down in
    // the single-line field; manual edit cancels recall so a
    // later Next never overwrites the resident's edit.
    private func applyRecentLine(_ line: String) {
        socialChatStore.localChatInputHistory.noteManualEdit()
        recalledText = nil
        autoReplaceController.syncExternalText(line)
        draft = line
        composerFocused = true
    }

    private func recallPrevious() {
        guard let recalled = socialChatStore.localChatInputHistory.stepUp(currentDraft: draft) else { return }
        recalledText = recalled
        autoReplaceController.syncExternalText(recalled)
        draft = recalled
    }

    private func recallNext() {
        guard let recalled = socialChatStore.localChatInputHistory.stepDown() else { return }
        recalledText = socialChatStore.localChatInputHistory.isNavigating ? recalled : nil
        autoReplaceController.syncExternalText(recalled)
        draft = recalled
    }

    private func historyKey(previous: Bool) -> KeyPress.Result {
        let allowed = ChatInputHistoryBuffer.shouldHandleHistoryKey(
            text: draft,
            isControlPressed: false
        )
        guard allowed else { return .ignored }
        if previous {
            guard socialChatStore.localChatInputHistory.canStepUp else { return .ignored }
            recallPrevious()
        } else {
            guard socialChatStore.localChatInputHistory.canStepDown else { return .ignored }
            recallNext()
        }
        return .handled
    }

    private func cancelHistoryRecallIfEdited(_ effective: String) {
        guard socialChatStore.localChatInputHistory.isNavigating,
              let recalledText,
              effective != recalledText
        else { return }
        socialChatStore.localChatInputHistory.noteManualEdit()
        self.recalledText = nil
    }

    private func submit() {
        let line = autoReplaceController.expandForSend(
            draft,
            store: autoReplaceStore,
            isLocalChat: true,
            commandLineEnabled: channel == 0 && socialChatStore.cmdLinePreferences.enabled,
            isViewerCommandInput: { isViewerCommandInput($0) }
        )
        socialChatStore.sendChatLine(line, mode: chatMode, channel: channel) { outcome in
            switch outcome {
            case .sent, .consumed, .macro, .navigationHandled, .navigationNotice:
                socialChatStore.localChatInputHistory.record(line)
                recalledText = nil
            case .notConnected, .empty:
                break
            }
            switch outcome {
            case .sent:
                draft = ""
                autoReplaceController.resetTransientState()
                composerFocused = false
                lastOutcome = nil
            case .consumed:
                draft = ""
                autoReplaceController.resetTransientState()
                composerFocused = false
                lastOutcome = L10n.Shell.Chat.outcomeCommandRan.localized(in: locale)
            case .macro:
                draft = ""
                autoReplaceController.resetTransientState()
                composerFocused = false
                lastOutcome = L10n.Shell.Chat.outcomeMacroRan.localized(in: locale)
            case .navigationHandled(let notice):
                draft = ""
                autoReplaceController.resetTransientState()
                composerFocused = false
                lastOutcome = notice ?? L10n.Shell.Chat.outcomeCommandRan.localized(in: locale)
            case .navigationNotice(let message):
                draft = ""
                autoReplaceController.resetTransientState()
                composerFocused = false
                lastOutcome = message
            case .notConnected:
                lastOutcome = L10n.Shell.Chat.outcomeNotConnected.localized(in: locale)
            case .empty:
                break
            }
        }
    }
}

private struct ChannelSelectorSheet: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Binding var channel: Int32
    @Binding var customChannelText: String
    let onDismiss: () -> Void

    private let quickChannels: [Int32] = [0, 1, 2, 9, 99]

    private var channelValidation: ChatInputValidationPolicy.ChannelValidation {
        ChatInputValidationPolicy.validateChannel(customChannelText)
    }

    private var parsedCustomChannel: Int32? {
        if case .valid(let parsed) = channelValidation {
            return parsed
        }
        return nil
    }

    private var validationMessage: String? {
        let bounds = [
            "min": "\(Int32.min)",
            "max": "\(Int32.max)",
        ]
        switch channelValidation {
        case .valid:
            return nil
        case .empty:
            return L10n.Shell.Chat.channelValidationEmpty.formatted(in: locale, bounds)
        case .invalidFormat:
            return L10n.Shell.Chat.channelValidationInvalid.formatted(in: locale, bounds)
        case .outOfRange:
            return L10n.Shell.Chat.channelValidationOutOfRange.formatted(in: locale, bounds)
        }
    }

    var body: some View {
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
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("local_chat_custom_channel_field")
                    // Bevel per-field
                    // adoption (s2244): the
                    // local chat custom
                    // channel field takes
                    // the s2066 text-field
                    // bevel host (sunken,
                    // rimless), applied on
                    // the field control.
                    // Fourth plain-TextField
                    // census gap after the
                    // labeled census
                    // completed at 144
                    // opt-in call sites
                    // (c1266 abuse
                    // coordinate, s2243
                    // radar IM, c1267 local
                    // chat input first).
                    // No disabled gate on
                    // this field (the apply
                    // button's own gate is
                    // separate), so enabled
                    // is true; theme env
                    // already present in
                    // ChannelSelectorSheet.
                    // The s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil
                    // on shipped packs,
                    // G-544-1); the overlay
                    // is decorative and
                    // hit-test-transparent,
                    // label, binding,
                    // keyboard, frame,
                    // validation, apply
                    // button and
                    // accessibility
                    // untouched.
                    .textFieldWellBevelHost(
                        enabled: true,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
                if let validationMessage {
                    Text(validationMessage)
                        .linkpointFont(.caption)
                        .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                        .accessibilityIdentifier("local_chat_channel_validation_error")
                }
                Button(L10n.Shell.Chat.applyChannel.key) {
                    if let parsed = parsedCustomChannel {
                        channel = parsed
                        onDismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 48)
                .disabled(parsedCustomChannel == nil)
                .accessibilityIdentifier("local_chat_apply_channel_button")
            }
        }
        .linkpointFormSurface()
        .linkpointSheetChrome(
            title: L10n.Shell.Chat.chatChannelTitle,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction,
            onDismiss: onDismiss
        )
        .presentationDetents([.medium])
    }
}

// MARK: - Live local chat transcript

private struct LocalChatTranscriptView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(ViewerUriRouter.self) private var viewerUriRouter
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.linkpointReduceMotion) private var linkpointReduceMotion
    let lines: [LocalChatEntry]
    var hideResidentNames: Bool = false
    var searchQuery: String = ""
    var isSearchOpen: Bool = false
    var activeSearchMatch: TranscriptSearchMatch?
    var searchNavigationRevision: Int = 0

    private var activeSearchQuery: String {
        isSearchOpen ? searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    /// Chat-failure notices routed inline (G-689-1): rendered
    /// after the live lines, persisted until dismissed.
    private var inlineNotices: [ViewerNoticeItem] {
        LocalizedMessageTranscriptRouting.inlineTranscriptItems(
            lifecycleStore.viewerNotices
        )
    }

    @State private var coalescer = ChatAnnouncementCoalescer()
    @State private var announceTask: Task<Void, Never>?
    @State private var announcerLifecycle = ConversationAnnouncerLifecycle()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if lines.isEmpty && inlineNotices.isEmpty {
                        Text(L10n.Shell.Chat.nearbyEmptyState.key)
                            .foregroundStyle(.secondary)
                            .padding(14)
                    }
                    let linkWiring = ChatInlineLinkWiring(
                        viewerUriRouter: viewerUriRouter,
                        socialChatStore: socialChatStore,
                        teleportStore: teleportStore,
                        lifecycleStore: lifecycleStore,
                        hideResidentNames: hideResidentNames
                    )
                    ForEach(lines) { line in
                        LocalChatRowView(
                            line: line,
                            hideResidentNames: hideResidentNames,
                            keywordMatcher: KeywordAlertMatcher.compile(
                                config: voiceStore
                                    .keywordAlertConfig,
                                avatarName: lifecycleStore
                                    .signedInDisplayName
                            ),
                            keywordHighlightStyle: voiceStore.keywordAlertConfig
                                .highlightStyle,
                            searchQuery: activeSearchQuery,
                            activeSearchMatch: activeSearchMatch,
                            links: socialChatStore.parseInlineChatLinks(in: line.displayText),
                            linkLabelProvider: linkWiring.linkLabelProvider,
                            isLinkLoadingProvider: linkWiring.isLinkLoadingProvider,
                            onTapLink: { span in
                                linkWiring.openLink(
                                    span,
                                    fromName: line.fromName,
                                    outgoing: line.outgoing,
                                    isObject: line.kind == .objectIm,
                                    body: line.text
                                )
                            }
                        )
                        .id(line.id)
                        .padding(.horizontal, 12)
                    }
                    ForEach(inlineNotices) { notice in
                        InlineTranscriptNoticeRow(
                            notice: notice,
                            onDismiss: {
                                lifecycleStore.dismissViewerNotice(
                                    id: notice.id
                                )
                            }
                        )
                        .padding(.horizontal, 12)
                    }
                }
                .padding(.vertical, 8)
            }
            .chatReadingMeasure()
            .accessibilityIdentifier("local_chat_transcript")
            .onAppear {
                socialChatStore.markLocalChatRead()
                // G-695-1: bind the announcer lifecycle to the
                // visible local transcript. Start/replace drops
                // any stale burst and re-baselines scrollback
                // silently; keep preserves the pending burst.
                let identity = ConversationAnnouncerIdentity(
                    kind: .local, conversationId: nil
                )
                switch announcerLifecycle.select(identity) {
                case .start, .replace:
                    coalescer.reset()
                case .keep, .stop:
                    break
                }
                _ = coalescer.ingest(lines.map { announcedEntry(for: $0) })
                if !isSearchOpen, let last = lines.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onDisappear {
                announceTask?.cancel()
                announceTask = nil
                // No announcer outlives the visible transcript:
                // the pending burst is dropped, never announced
                // into the next segment.
                if case .stop = announcerLifecycle.sessionEnded() {
                    coalescer.reset()
                }
            }
            .onChange(of: lines.last?.id) { _, _ in
                socialChatStore.markLocalChatRead()
                ingestAndScheduleAnnouncement()
            }
            .onChange(of: lines.count) { _, _ in
                socialChatStore.markLocalChatRead()
                ingestAndScheduleAnnouncement()
                guard !isSearchOpen, let last = lines.last else { return }
                AccessibilityMotion.withMotionSafeAnimation(
                    inApp: linkpointReduceMotion,
                    system: systemReduceMotion
                ) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onChange(of: isSearchOpen) { wasOpen, nowOpen in
                guard wasOpen, !nowOpen, let last = lines.last else { return }
                AccessibilityMotion.withMotionSafeAnimation(
                    inApp: linkpointReduceMotion,
                    system: systemReduceMotion
                ) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onChange(of: searchNavigationRevision) { _, _ in
                guard isSearchOpen, let match = activeSearchMatch else { return }
                AccessibilityMotion.withMotionSafeAnimation(
                    inApp: linkpointReduceMotion,
                    system: systemReduceMotion
                ) {
                    proxy.scrollTo(match.messageId, anchor: .center)
                }
            }
        }
    }

    /// VoiceOver announcements read the sender name, so they
    /// get the same @shownames anonymisation as the rows
    /// (session 1482); ids and text are untouched.
    private func announcedEntry(for line: LocalChatEntry) -> AccessibleChatEntry {
        LocalChatEntry(
            id: line.id,
            kind: line.kind,
            fromId: line.fromId,
            fromName: RlvaUiGateDecision.chatSenderDisplayName(
                line.fromName,
                outgoing: line.outgoing,
                isObject: line.kind == .objectIm,
                hideNames: hideResidentNames,
                fallback: "Resident"
            ),
            text: line.text,
            outgoing: line.outgoing,
            timestampMs: line.timestampMs,
            history: line.history,
            isMention: line.isMention,
            chatType: line.chatType,
            ownerId: line.ownerId
        ).accessibleEntry
    }

    @MainActor
    private func ingestAndScheduleAnnouncement() {
        coalescer.ingestAndSchedulePoliteAnnouncement(
            lines.map { announcedEntry(for: $0) },
            announceTask: &announceTask
        )
    }
}

/// One inline-transcript notice row (mirror cycle 711,
/// G-689-1): a chat session/invite failure persisted in the
/// transcript instead of a banner. Read-only text with a
/// 44 pt dismiss; no composer, no retry — reconnecting or
/// re-inviting happens through the normal chat controls.
private struct InlineTranscriptNoticeRow: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    let notice: ViewerNoticeItem
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.bubble")
                .foregroundStyle(theme.statusChromeColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
                .accessibilityHidden(true)
            Text(notice.message)
                .linkpointFont(14)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(LocalizedStringKey("common.dismiss")) {
                onDismiss()
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
            .accessibilityLabel(Text(LocalizedStringKey("notices.dismiss")))
            .accessibilityIdentifier(
                "inline_transcript_dismiss_\(notice.id.uuidString)"
            )
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(
            "inline_transcript_notice_\(notice.id.uuidString)"
        )
    }
}

private struct LocalChatRowView: View {
    @Environment(\.locale) private var locale
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(ContactSetsStore.self) private var contactSetsStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointHighContrast) private var highContrast
    let line: LocalChatEntry
    var hideResidentNames: Bool = false
    /// Keyword alerts (session 1515): matcher and
    /// style threaded as values by the transcript
    /// host that owns `VoiceStore`, like the IM/group
    /// transcript. Nil matcher renders as before.
    var keywordMatcher: KeywordAlertMatcher?
    var keywordHighlightStyle: KeywordHighlightStyle = .amber
    var searchQuery: String = ""
    var activeSearchMatch: TranscriptSearchMatch?
    let links: [InlineChatLinkSpan]
    var linkLabelProvider: ((InlineChatLinkSpan) -> String?)?
    var isLinkLoadingProvider: ((InlineChatLinkSpan) -> Bool)?
    let onTapLink: (InlineChatLinkSpan) -> Void

    private var senderDisplayName: String {
        let baseName = RlvaUiGateDecision.chatSenderDisplayName(
            line.fromName,
            outgoing: line.outgoing,
            isObject: line.kind == .objectIm,
            hideNames: hideResidentNames,
            fallback: L10n.Shell.Chat.residentFallback.localized(in: locale)
        )
        guard line.kind == .local, !line.outgoing, !hideResidentNames, let fromId = line.fromId else {
            return baseName
        }
        return contactSetsStore.displayName(
            for: fromId,
            gridName: baseName,
            hideResidentNames: hideResidentNames,
            fallback: L10n.Shell.Chat.residentFallback.localized(in: locale)
        )
    }

    /// Matched spans in the rendered text (session
    /// 1515); `displayText` is what the row shows
    /// and link-parses, so offsets line up with it.
    /// Object IM and system lines never match.
    private var keywordSpans: [KeywordMatchSpan] {
        KeywordChatHighlightPolicy.localChatSpans(
            matcher: keywordMatcher,
            text: line.displayText,
            outgoing: line.outgoing,
            isLocalKind: line.kind == .local
        )
    }

    private var keywordMatched: Bool {
        !keywordSpans.isEmpty
    }

    private var keywordHighlightColor: Color {
        KeywordChatHighlightRendering.color(
            for: keywordHighlightStyle
        )
    }

    private var effectiveHighContrast: Bool {
        highContrast || theme.highContrast
    }

    private var senderColor: Color {
        if line.kind == .local, !line.outgoing, !hideResidentNames, let fromId = line.fromId {
            let isBlocked = socialChatStore.isResidentMuted(fromId, name: line.fromName)
            if !isBlocked,
               let resolvedSetColor = contactSetsStore.resolvedColorRGB(
                   for: fromId,
                   against: theme.scheme.surface,
                   colourblindPreset: colourblindPreset,
                   highContrast: effectiveHighContrast
               ) {
                return resolvedSetColor.color
            }
        }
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

    private var searchHighlightColors: TranscriptSearchHighlightColors {
        TranscriptSearchEngine.highlightColors(for: theme.scheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if line.kind == .system {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(
                        TranscriptSearchEngine.highlightedPlainText(
                            line.text,
                            query: searchQuery,
                            activeOccurrenceIndex: TranscriptSearchEngine.activeOccurrenceIndex(
                                activeMatch: activeSearchMatch,
                                messageId: line.id,
                                field: .body
                            ),
                            colors: searchHighlightColors
                        )
                    )
                    .linkpointFont(.footnote)
                    .italic()
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    Spacer(minLength: 4)
                    timestampView
                }
            } else {
                HStack(spacing: 8) {
                    Button {
                        openProfile(for: line)
                    } label: {
                        Text(
                            TranscriptSearchEngine.highlightedPlainText(
                                senderDisplayName,
                                query: searchQuery,
                                activeOccurrenceIndex: TranscriptSearchEngine.activeOccurrenceIndex(
                                    activeMatch: activeSearchMatch,
                                    messageId: line.id,
                                    field: .sender
                                ),
                                colors: searchHighlightColors
                            )
                        )
                        .fontWeight(.bold)
                        .foregroundStyle(senderColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Shell.Chat.openProfileForNameA11y.formatted(in: locale, values: ["name": senderDisplayName]))

                    if line.kind == .objectIm {
                        Text(L10n.Shell.Chat.objectBadge.key)
                            .linkpointFont(.caption2)
                            .foregroundStyle(objectBadgeColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(objectBadgeColor.opacity(0.18))
                            .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                    }
                    if keywordMatched {
                        KeywordAlertBadgeView(
                            style: keywordHighlightStyle,
                            identifier: "chat_keyword_alert_badge_\(line.id)"
                        )
                    }
                    timestampView
                }

                Text(
                    TranscriptSearchEngine.highlighted(
                        KeywordChatHighlightRendering.highlighted(
                            ChatInlineLinkFormatting
                                .attributedMessage(
                                    line.displayText,
                                    spans: links,
                                    resolveLabel: { span in
                                        SharedLinkListView
                                            .displayLabel(
                                                for: span,
                                                resolvedName: linkLabelProvider?(
                                                    span
                                                ),
                                                isLoading: isLinkLoadingProvider?(
                                                    span
                                                ) ?? false
                                            )
                                    }
                                ),
                            spans: keywordSpans,
                            rawText: line.displayText,
                            color: keywordHighlightColor
                        ),
                        rawText: line.displayText,
                        query: searchQuery,
                        activeOccurrenceIndex: TranscriptSearchEngine.activeOccurrenceIndex(
                            activeMatch: activeSearchMatch,
                            messageId: line.id,
                            field: .body
                        ),
                        colors: searchHighlightColors
                    )
                )
                .fontWeight(line.isMention ? .bold : .regular)
                .italic(line.isEmote)
                .padding(line.isMention || keywordMatched ? 6 : 0)
                .background(
                    line.isMention
                        ? Color.accentColor.opacity(0.15)
                        : keywordMatched
                        ? keywordHighlightColor
                        .opacity(0.12)
                        : Color.clear
                )
                .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                .environment(\.openURL, OpenURLAction { url in
                    guard let index = InlineChatLinkParser.spanIndex(forInternalLinkURL: url),
                          links.indices.contains(index)
                    else {
                        return .handled
                    }
                    onTapLink(links[index])
                    return .handled
                })

                #if canImport(Translation)
                    if !line.outgoing, socialChatStore.translateIncomingChat, !line.displayText.isEmpty {
                        if #available(iOS 18.0, macOS 15.0, visionOS 2.0, *) {
                            InlineChatTranslationView(
                                sourceText: line.displayText,
                                targetLanguage: locale.language,
                                accessibilityIdentifier: "local_chat_inline_translation"
                            )
                        } else if #available(iOS 17.4, macOS 14.4, visionOS 2.0, *) {
                            SheetChatTranslationButton(
                                sourceText: line.displayText,
                                accessibilityIdentifier: "local_chat_translate_sheet_button"
                            )
                        }
                    }
                #endif

                if line.isMention {
                    Button {
                        openProfile(for: line)
                    } label: {
                        Text(L10n.Shell.Chat.mentionedYou.formatted(in: locale, values: ["name": senderDisplayName]))
                            .linkpointFont(.caption)
                            .fontWeight(.bold)
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Shell.Chat.mentionedYouA11y.formatted(in: locale, values: ["name": senderDisplayName]))
                }

                if !links.isEmpty {
                    SharedLinkListView(
                        links: links,
                        labelProvider: linkLabelProvider,
                        isLoadingProvider: isLinkLoadingProvider,
                        onTapLink: onTapLink
                    )
                }
            }
        }
        .accessibilityElement(children: .contain)
        .onAppear {
            if !links.isEmpty {
                socialChatStore.prepareViewerUriLookups(for: links)
            }
        }
    }

    private func openProfile(for line: LocalChatEntry) {
        guard line.kind != .system else { return }
        // Profile sheet title is gated too; id resolution
        // below still uses the real name internally.
        let displayName = RlvaUiGateDecision.chatSenderDisplayName(
            line.fromName,
            outgoing: line.outgoing,
            isObject: line.kind == .objectIm,
            hideNames: hideResidentNames,
            fallback: "Resident"
        )
        if line.outgoing {
            if let fromId = line.fromId {
                socialChatStore.openProfile(id: fromId, name: displayName)
            } else {
                socialChatStore.openMyProfile(
                    id: lifecycleStore.selfId,
                    name: lifecycleStore.signedInDisplayName ?? displayName
                )
            }
            return
        }
        let resolvedId = line.fromId
            ?? socialChatStore.resolveResidentId(
                name: line.fromName,
                selfId: lifecycleStore.selfId,
                signedInDisplayName: lifecycleStore.signedInDisplayName
            )
        guard let targetId = resolvedId else { return }
        socialChatStore.openProfile(id: targetId, name: displayName)
    }

    private var timestampView: some View {
        Text(Date(timeIntervalSince1970: TimeInterval(line.timestampMs) / 1000), format: .dateTime.hour().minute())
            .linkpointFont(.caption)
            .foregroundStyle(.secondary)
    }
}

/// Declutter slice 3 (#2444, Android 2f648f67): the
/// chat header keeps presence + notifications visible;
/// logs and the local auto-translate toggle collapse
/// into one overflow menu instead of permanent chips
/// stacking chrome above the transcript. Translate is
/// local-segment only (Android local subview; iOS it
/// lived in the local mode row) and only where the
/// Translation framework is available.
enum ChatChromeOverflowItem: Equatable {
    case logs
    case translate
}

enum ChatChromeOverflowPolicy {
    static func overflowItems(
        segment: ChatScreenSegment,
        translationAvailable: Bool
    ) -> [ChatChromeOverflowItem] {
        var items: [ChatChromeOverflowItem] = [.logs]
        if segment == .local && translationAvailable {
            items.append(.translate)
        }
        return items
    }
}
