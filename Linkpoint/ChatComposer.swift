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

/// The outcome of one `SessionBridge.sendChatLine` call — what the
/// composer bar reports and whether the typed text clears.
enum ChatComposerOutcome {
    /// The line went on the wire as chat — clear the field.
    case sent
    /// A CmdLine word consumed the line; the report is a local
    /// system line in chat — clear the field.
    case consumed
    /// A `/lua` macro line ran — clear the field.
    case macro
    /// No live session (or a transport error) — the text stays for
    /// retry.
    case notConnected
    /// Blank after trim — nothing happened.
    case empty
}

/// The outcome of one `SessionBridge.importOmnifilterRuleSet` call.
enum OmnifilterImportOutcome {
    case imported
    case rejected(reason: String)
}

/// What the composer pipeline does with one submitted line — the
/// pure classification, testable without a session. The bridge
/// performs the side effects (macro run / core `sendChatLine`).
enum ChatComposerRoute: Equatable {
    /// Blank after trim — nothing happens.
    case empty
    /// A `/lua` macro line — runs through `runMacroCommand`, never chat.
    case macro
    /// A CmdLine candidate — the first word is a configured command
    /// word; the core decides consumption (the shell never consumes
    /// a line on its own word-table read).
    case cmdLineCandidate(command: CmdLineCommandValue)
    /// Ordinary chat — sent as Say on channel 0.
    case chat
}

enum ChatComposer {
    /// Classify one composer line. `luaPrefix` is the configured
    /// `/lua` prefix (default `/lua`); `cmdLine` is the account's
    /// CmdLine preferences (disabled → no step 5, every line goes
    /// to chat — the `/lua` check still runs, U-59 is independent
    /// of the toggle).
    static func classify(
        line: String, luaPrefix: String, cmdLine: CmdLinePreferences
    ) -> ChatComposerRoute {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return .empty }
        if trimmed.hasPrefix(luaPrefix) { return .macro }
        guard cmdLine.enabled else { return .chat }
        let word = CmdLineParsing.firstWord(trimmed)
        if let command = cmdLine.commandForWord(word) {
            return .cmdLineCandidate(command: command)
        }
        return .chat
    }
}

/// The chat composer bar: a single-line field + Send button. The
/// bridge owns the send (`SessionBridge.sendChatLine`); this view
/// owns only the text and the submit gesture. Presented inline in
/// `ConnectedView` until the iOS shell grows a CHAT · 2010 screen —
/// the same placeholder pattern as the other sheets.
struct ChatComposerView: View {
    @EnvironmentObject private var bridge: SessionBridge
    @EnvironmentObject private var navigation: NavigationCoordinator
    @State private var text = ""
    @State private var lastOutcome: String?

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
    var onMessageSent: (() -> Void)? = nil

    /// The Presence settings sheet (mirror cycle 343, Android
    /// a60b1d1c `ChatScreen` → `PresenceSettingsDialog`): opened
    /// from the presence chip above the composer.
    @State private var showingPresenceSettings = false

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
            prefix: prefix, names: bridge.mentionCandidateNames,
            excluding: bridge.signedInDisplayName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Mirror cycle 343: Android's ChatScreen header row
            // (PresenceStatusChip + "Logs" chip). The Logs half
            // is NOT re-added here — cycle 340's "Chat logs"
            // button in ConnectedView is its iOS form. The
            // presence chip is the new half: one tap opens the
            // Presence & Auto-Response settings.
            PresenceStatusChip { showingPresenceSettings = true }
            HStack(spacing: 8) {
                TextField("Say something…", text: $text, onCommit: submit)
                    .textFieldStyle(.roundedBorder)
                    .focused($fieldFocused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.sentences)
                    .accessibilityLabel("Chat message")
                    .accessibilityHint("Type a message, a /lua macro line, or a chat command such as gtp or calc.")
                Button("Send") { submit() }
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel("Send chat message")
            }
            if !mentionCandidates.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(mentionCandidates, id: \.self) { name in
                            Button("@\(name)") {
                                text = MentionCompletion.completed(text: text, fullName: name)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityLabel("Mention \(name)")
                        }
                    }
                }
            }
            if let lastOutcome {
                Text(lastOutcome)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                // The honest line while the composer has sent nothing
                // yet: commands are listed, not hidden, and the
                // `/lua` precedence is stated where the user types.
                Text("Chat commands: gtp, gth, flr, tph, mapto, dd, key2name, offertp, calc, cpcampos, pstcampos, rolld, bw, cao, clrchat, tp2cam, tp2, /touch, /siton, /standup. Lines starting with /lua run as macros, never as chat.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .sheet(isPresented: $showingPresenceSettings) {
                PresenceSettingsView(config: bridge.presenceConfig)
                    .environmentObject(bridge)
            }
        }
    }

    private func submit() {
        let line = text
        switch navigation.handleChatLine(line) {
        case .empty:
            return
        case .handled(let notice):
            text = ""
            fieldFocused = false
            onMessageSent?()
            lastOutcome = notice ?? "Command ran."
            return
        case .notice(let message):
            text = ""
            fieldFocused = false
            onMessageSent?()
            lastOutcome = message
            return
        case .forwardToMacro, .sendChat:
            break
        }
        bridge.sendChatLine(line) { outcome in
            switch outcome {
            case .sent:
                text = ""
                fieldFocused = false
                onMessageSent?()
                lastOutcome = nil
            case .consumed:
                text = ""
                fieldFocused = false
                onMessageSent?()
                lastOutcome = "Command ran — the result is in chat."
            case .macro:
                text = ""
                fieldFocused = false
                onMessageSent?()
                lastOutcome = "Macro ran — see the Automation console for the result."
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
