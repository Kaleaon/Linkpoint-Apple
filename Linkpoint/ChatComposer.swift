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
// Classification only: this file defines `OmnifilterImportOutcome`,
// `ChatComposerRoute`, and `ChatComposer.classify`, delegating to
// `LocalChatPipeline.classify` for `SessionBridge.sendChatLine`.
// Active local chat UI lives in `ChatScreenView.swift` and
// `WorldChatBar.swift`.

import Foundation

/// The outcome of one `SessionBridge.importOmnifilterRuleSet` call.
enum OmnifilterImportOutcome {
    case imported
    case rejected(reason: String)
}

/// What the composer pipeline does with one submitted line — the
/// pure classification, testable without a session. The bridge
/// performs the side effects (macro run / core `sendChatLine`).
enum ChatComposerRoute: Equatable {
    /// Blank after trim (or bare /me) — nothing happens.
    case empty
    /// Bare speech/channel trigger — surface the localized
    /// usage message locally, never send (s1692).
    case usageError(message: String)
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
        gestureTriggers: [LocalChatGestureTrigger] = [],
        gesturesEnabled: Bool = true,
        locale: Locale? = nil
    ) -> ChatComposerRoute {
        switch LocalChatPipeline.classify(
            line: line,
            luaPrefix: luaPrefix,
            speechRange: speechRange,
            channel: channel,
            cmdLineEnabled: cmdLine.enabled,
            gestureTriggers: gestureTriggers,
            gesturesEnabled: gesturesEnabled,
            usageLabels: locale.map {
                SlashCommandUsageLabels.localized(in: $0)
            } ?? .english,
            lookupCommand: { cmdLine.commandForWord($0) }
        ) {
        case .empty:
            return .empty
        case .usageError(let message):
            return .usageError(message: message)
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
