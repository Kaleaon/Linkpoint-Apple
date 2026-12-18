// Linkpoint for iOS — chat composer pipeline (U-65, design §14).
//
// The local composer's dispatch order (WinUI spec §6.1 — the
// Firestorm order, with the Linkpoint `/lua` check first). The iOS
// shell has no chat composer yet — this is its first one, a
// single-line bar with a Send button, touch-first, safe-area aware,
// Dynamic Type honest — and the pipeline it runs:
//
// 1. Trim. Empty after trim → nothing happens (existing `sendChat`
//    behaviour, `ViewerSession.kt:2896–2900`).
// 2. `/lua` prefix (U-59). A line starting with the configured prefix
//    (default `/lua`, from `MacroPreferences.commandPrefix`) is a
//    macro line, never chat, never a CmdLine word — it runs through
//    `runMacroCommand(text, MacroSource.CHAT_LINE)` and never goes on
//    the wire.
// 3. Chat-type triggers (`/me`, `/shout`, `/1` gestures). Triggers
//    run BEFORE CmdLine (the survey: `cmd_line_chat` runs after
//    gesture expansion, trim, and chat-type triggers). The trigger set
//    is still gapped on iOS — the pipeline reserves the step and does
//    not reorder around its absence (G-U65-13); until the triggers
//    land, a `/me` line is sent as chat verbatim, never consumed.
// 4. Gesture expansion (when it exists). CmdLine sees the expanded
//    line. No gesture expansion exists in the composer today (U-60 is
//    playback, not expansion) — the pipeline reserves the step.
// 5. CmdLine word match. The first word (up to the first space) is
//    looked up in the command-word table. A match consumes the line
//    (Firestorm: returns false = consumed, line never sent). The
//    result reports as a local chat line (§6.3). A word that is not
//    in the table falls through to chat (D-U65-4). The dispatch itself
//    runs in the core (`ViewerSession.sendChatLine` /
//    `runChatCommand`) — the shell classifies only far enough to
//    route `/lua` first, then hands the line to the core.
// 6. Send as chat. `sendChat(text)` — Say on channel 0.
//
// The composer is channel-0 only: commands only intercept channel-0
// lines (D65.15) — a command typed on another channel is sent as
// chat — and this composer has no channel selector (the
// whisper/shout/channel selector is out, recorded gap). The core's
// `sendChatLine` enforces the channel rule; the shell never
// re-checks it.
//
// iOS parameters: the bar is a SwiftUI `TextField` + Send button
// (no WinUI `TextBox` + SAY button copy — the WinUI form is
// translated, never copied); the keyboard's return key submits; the
// field clears only after the line is accepted (macro / consumed /
// sent — a transport failure leaves the text in place for retry).

import SwiftUI

/// The outcome of one `SessionBridge.importOmnifilterRuleSet` call.
enum OmnifilterImportOutcome {
    case imported
    case rejected(reason: String)
}

/// What the composer pipeline does with one submitted line — the
/// pure classification, testable without a session. The bridge
/// performs the side effects (macro run / core `sendChatLine`).
enum ChatComposerRoute: Equatable {
    /// Blank after trim (or bare trigger with no body) — nothing happens.
    case empty
    /// A `/lua` macro line — runs through `runMacroCommand`, never chat.
    case macro
    /// A CmdLine candidate on channel 0 — the first word is a configured
    /// command word; the core decides consumption (the shell never consumes
    /// a line on its own word-table read).
    case cmdLineCandidate(
        command: CmdLineCommandValue,
        text: String,
        chatType: Int,
        channel: Int,
        matchedGestureItemId: UUID? = nil
    )
    /// Ordinary or triggered chat — sent with resolved text, chatType, and channel.
    case chat(
        text: String,
        chatType: Int,
        channel: Int,
        matchedGestureItemId: UUID? = nil
    )
}

enum ChatComposer {
    /// Classify one composer line in strict pipeline order:
    /// 1. Trim
    /// 2. `/lua` prefix (always first, independent of channel/range)
    /// 3. Chat-type & channel triggers (`/me`, `/whisper`, `/say`, `/shout`, `/<channel>`)
    /// 4. Gesture expansion (active gesture triggers expand before CmdLine)
    /// 5. CmdLine word match (ONLY on channel 0 when no step-3 trigger matched)
    /// 6. Ordinary chat with resolved text, `chatType`, `channel`, and optional gesture ID
    static func classify(
        line: String,
        luaPrefix: String,
        cmdLine: CmdLinePreferences,
        speechRange: LocalChatSpeechRange = .say,
        channel: Int = 0,
        gestureTriggers: [LocalChatGestureTrigger] = []
    ) -> ChatComposerRoute {
        switch LocalChatPipeline.classify(
            line: line,
            luaPrefix: luaPrefix,
            speechRange: speechRange,
            channel: channel,
            cmdLineEnabled: cmdLine.enabled,
            gestureTriggers: gestureTriggers,
            lookupCommand: { cmdLine.commandForWord($0) }
        ) {
        case .empty:
            return .empty
        case .macro:
            return .macro
        case .cmdLineCandidate(let command, let text, let chatType, let resolvedChannel, let matchedGestureItemId):
            return .cmdLineCandidate(
                command: command,
                text: text,
                chatType: chatType,
                channel: resolvedChannel,
                matchedGestureItemId: matchedGestureItemId
            )
        case .chat(let text, let chatType, let resolvedChannel, let matchedGestureItemId):
            return .chat(
                text: text,
                chatType: chatType,
                channel: resolvedChannel,
                matchedGestureItemId: matchedGestureItemId
            )
        }
    }
}

/// The chat composer bar: speech-range picker (Whisper / Say / Shout),
/// explicit channel selector, single-line field, mention-completion chips,
/// and Send button. The bridge owns the send (`SessionBridge.sendChatLine`);
/// this view owns only the input state and submit gesture.
struct ChatComposerView: View {
    @Environment(\.locale) private var locale
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @State private var text = ""
    @Environment(ChatAutoReplaceStore.self) private var injectedAutoReplaceStore: ChatAutoReplaceStore?
    @State private var speechRange: LocalChatSpeechRange = .say
    @State private var channelInput = "0"
    @State private var lastOutcome: String?
    @State private var autoReplaceController = ChatAutoReplaceController()

    private var autoReplaceStore: ChatAutoReplaceStore {
        injectedAutoReplaceStore ?? .shared
    }

    /// Chat-bar focus state (W9, mirror cycle 347): the field
    /// gives up focus when a line is sent, so the viewport
    /// can take it back (Android `WorldChatBar.onMessageSent`
    /// + `requestViewportFocus`).
    @FocusState private var fieldFocused: Bool

    /// Called when a line is sent (W9, mirror cycle 347,
    /// Android `WorldChatBar.onMessageSent`): the world view
    /// wires this to `requestViewportFocus(clearTextInput:
    /// false)` (cycle-346 `WorldInputFocus`), so sending a
    /// message hands focus back to the viewport. Fires on
    /// `.sent`, `.consumed`, and `.macro` — the three outcomes
    /// that clear the field — never on `.notConnected` or
    /// `.empty`. Nil until the world view wires it.
    var onMessageSent: (() -> Void)?

    /// The Presence settings sheet (mirror cycle 343, Android
    /// a60b1d1c `ChatScreen` → `PresenceSettingsDialog`): opened
    /// from the presence chip above the composer.
    @State private var showingPresenceSettings = false

    private var selectedChannel: Int {
        Int(channelInput.trimmingCharacters(in: .whitespaces)) ?? 0
    }

    // Mirror cycle 139 (chat modernisation): when the text ends
    // in an "@<partial>" token, a chip row offers the matching
    // names; tapping one completes the mention. The pool is the
    // bridge's seen-names list (nearby, friends, group senders)
    // until the nearby feed has its own published list (O-139-2).
    private var mentionCandidates: [String] {
        guard let prefix = MentionCompletion.trailingMentionPrefix(in: text) else {
            return []
        }
        return MentionCompletion.candidates(
            prefix: prefix, names: socialChatStore.mentionCandidateNames,
            excluding: lifecycleStore.signedInDisplayName
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Mirror cycle 343: Android's ChatScreen header row
            // (PresenceStatusChip + "Logs" chip). The Logs half
            // is NOT re-added here — cycle 340's "Chat logs"
            // button in ConnectedView is its iOS form. The
            // presence chip is the new half: one tap opens the
            // Presence & Auto-Response settings.
            HStack(spacing: 8) {
                PresenceStatusChip { showingPresenceSettings = true }
                Spacer(minLength: 4)
                channelSelector
            }

            Picker(L10n.Shell.Ui.speechRange.key, selection: $speechRange) {
                ForEach(LocalChatSpeechRange.allCases) { range in
                    Text(range.label).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .accessibilityLabel(L10n.Shell.Ui.speechRange.key)
            .accessibilityIdentifier("local_chat_speech_range_picker")

            if let edit = autoReplaceController.pendingUndo {
                ChatAutoReplaceUndoBanner(edit: edit) {
                    if let restored = autoReplaceController.undo() {
                        text = restored
                    }
                }
            }

            HStack(spacing: 8) {
                TextField(speechRange.placeholder, text: $text, onCommit: submit)
                    .textFieldStyle(.roundedBorder)
                    .focusEffectDisabled()
                    .focused($fieldFocused)
                    .linkpointFocusRing(isFocused: fieldFocused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.sentences)
                    .frame(minHeight: 44)
                    .onChange(of: text) { oldValue, newValue in
                        if let replaced = autoReplaceController.handleTextChange(
                            from: oldValue,
                            to: newValue,
                            store: autoReplaceStore,
                            isLocalChat: true,
                            commandLineEnabled: selectedChannel == 0 && socialChatStore.cmdLinePreferences.enabled,
                            isViewerCommandInput: { isViewerCommandInput($0) }
                        ) {
                            text = replaced
                        }
                    }
                    .accessibilityLabel(L10n.Chat.messagePlaceholder.key)
                    .accessibilityHint(L10n.Shell.Ui.typeAMessageMeWhisperShout.key)
                    .accessibilityIdentifier("local_chat_input_field")
                Button(L10n.Common.send.key) { submit() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minHeight: 44)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel(L10n.Shell.Ui.sendChatMessage.key)
                    .accessibilityIdentifier("local_chat_send_button")
            }
            if !mentionCandidates.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(mentionCandidates, id: \.self) { name in
                            Button("@\(name)") {
                                text = MentionCompletion.completed(text: text, fullName: name)
                                autoReplaceController.syncExternalText(text)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                            .accessibilityLabel(L10n.Shell.Ui.mention.formatted(in: locale, ["v1": "\(name)"]))
                        }
                    }
                }
            }
            if let lastOutcome {
                Text(lastOutcome)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            } else {
                // The honest line while the composer has sent nothing
                // yet: commands are listed, not hidden, and the
                // `/lua` precedence is stated where the user types.
                Text(LocalizedStringKey("chat.composer.commands_help"))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .linkpointCardSurface()
        .linkpointFont(.body)
        .sheet(isPresented: $showingPresenceSettings) {
            PresenceSettingsView(config: socialChatStore.presenceConfig)
                .linkpointScreenSurface()
        }
    }

    private var channelSelector: some View {
        HStack(spacing: 6) {
            Text(LocalizedStringKey("chat.channel_short"))
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            TextField("0", text: $channelInput)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .frame(minWidth: 56, maxWidth: 84, minHeight: 44)
                .accessibilityLabel(L10n.Shell.Ui.chatChannel.key)
                .accessibilityHint(L10n.Shell.Ui.channel0IsPublicLocalChat.key)
                .accessibilityIdentifier("local_chat_channel_field")
            if selectedChannel != 0 {
                Button("0") {
                    channelInput = "0"
                }
                .buttonStyle(.bordered)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel(L10n.Shell.Ui.resetChatChannelTo0.key)
                .accessibilityIdentifier("local_chat_channel_reset_button")
            }
        }
    }

    private func isViewerCommandInput(_ raw: String) -> Bool {
        let first = CmdLineParsing.firstWord(raw)
        guard !first.isEmpty else { return false }
        return socialChatStore.cmdLinePreferences.commandForWord(first) != nil
    }

    private func submit() {
        let line = autoReplaceController.expandForSend(
            text,
            store: autoReplaceStore,
            isLocalChat: true,
            commandLineEnabled: selectedChannel == 0 && socialChatStore.cmdLinePreferences.enabled,
            isViewerCommandInput: { isViewerCommandInput($0) }
        )
        let range = speechRange
        let channel = selectedChannel
        socialChatStore.sendChatLine(line, speechRange: range, channel: channel) { outcome in
            switch outcome {
            case .sent:
                text = ""
                autoReplaceController.resetTransientState()
                fieldFocused = false
                onMessageSent?()
                lastOutcome = nil
            case .consumed:
                text = ""
                autoReplaceController.resetTransientState()
                fieldFocused = false
                onMessageSent?()
                lastOutcome = "Command ran — the result is in chat."
            case .macro:
                text = ""
                autoReplaceController.resetTransientState()
                fieldFocused = false
                onMessageSent?()
                lastOutcome = "Macro ran — see the Automation console for the result."
            case .navigationHandled(let notice):
                text = ""
                autoReplaceController.resetTransientState()
                fieldFocused = false
                onMessageSent?()
                lastOutcome = notice ?? "Command ran."
            case .navigationNotice(let message):
                text = ""
                autoReplaceController.resetTransientState()
                fieldFocused = false
                onMessageSent?()
                lastOutcome = message
            case .notConnected:
                // The text stays: a transport failure leaves the
                // line in place for retry.
                lastOutcome = "Not connected to Second Life."
            case .empty:
                break
            }
        }
    }
}
