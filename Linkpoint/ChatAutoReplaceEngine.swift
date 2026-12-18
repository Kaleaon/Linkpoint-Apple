// ChatAutoReplaceEngine.swift — Pure-Swift Firestorm-compatible chat auto-replace
// engine (`LLAutoReplace` / `LLAutoReplaceSettings`) for `LinkpointCore`.
//
// Supports priority-ordered list resolution, FIRE-36304 punctuation-aware
// matching, slash-command prefix handling, viewer command-line exclusion,
// send-time final-word expansion, and undone-token suppression.

import Foundation

/// A named priority-ordered list of auto-replace keyword-to-replacement mappings.
///
/// Compatible with Firestorm / Official Second Life Viewer `autoreplace.xml` lists.
struct AutoReplaceList: Equatable, Hashable, Codable, Sendable, Identifiable {
    let name: String
    var entries: [String: String]

    var id: String { name }

    init(name: String, entries: [String: String] = [:]) {
        self.name = name
        self.entries = entries
    }
}

/// A resolved keyword replacement match from the highest-priority matching `AutoReplaceList`.
struct AutoReplaceMatch: Equatable, Sendable {
    let keyword: String
    let replacement: String
    let listName: String
}

/// Result of a live word-boundary replacement in a chat input field, including the
/// original text and cursor position needed for one-tap Undo.
struct AutoReplaceEdit: Equatable, Sendable {
    let text: String
    let cursorPosition: Int
    let replacementStart: Int
    let replacementEnd: Int
    let originalKeyword: String
    let replacementText: String
    let listName: String
    let originalText: String
    let originalCursorPosition: Int
}

/// Tracks a single undone token so neither subsequent typing nor send-time expansion
/// re-expands the exact token the resident explicitly reverted.
struct AutoReplaceSuppression: Equatable, Sendable {
    let startIndex: Int
    let keyword: String

    func matches(in text: String, tokenStart: Int, token: String) -> Bool {
        guard tokenStart == startIndex,
              token == keyword,
              startIndex >= 0
        else {
            return false
        }
        let chars = Array(text)
        let keywordChars = Array(keyword)
        guard startIndex + keywordChars.count <= chars.count else {
            return false
        }
        for offset in 0 ..< keywordChars.count where chars[startIndex + offset] != keywordChars[offset] {
            return false
        }
        return true
    }

    func stillPresent(in text: String) -> Bool {
        guard startIndex >= 0 else { return false }
        let chars = Array(text)
        let keywordChars = Array(keyword)
        guard startIndex + keywordChars.count <= chars.count else {
            return false
        }
        for offset in 0 ..< keywordChars.count where chars[startIndex + offset] != keywordChars[offset] {
            return false
        }
        return true
    }
}

/// Bundled default auto-replace lists modeled on Firestorm's `app_settings/autoreplace.xml`.
enum DefaultAutoReplaceLists {
    static let abbreviationsListName = "Abbreviations"
    static let spellingCorrectionsListName = "Spelling Corrections"

    static func defaults() -> [AutoReplaceList] {
        [
            AutoReplaceList(
                name: abbreviationsListName,
                entries: [
                    "brb": "be right back",
                    "afk": "away from keyboard",
                    "wb": "welcome back",
                    "ty": "thank you",
                    "yw": "you're welcome",
                    "np": "no problem",
                    "imho": "in my humble opinion",
                    "imo": "in my opinion",
                    "btw": "by the way",
                    "fyi": "for your information",
                    "idk": "I don't know",
                    "omw": "on my way",
                    "gtg": "got to go",
                    "ttyl": "talk to you later",
                    "irl": "in real life",
                    "sl": "Second Life",
                    "tp": "teleport",
                    "lm": "landmark",
                ]
            ),
            AutoReplaceList(
                name: spellingCorrectionsListName,
                entries: [
                    "teh": "the",
                    "hte": "the",
                    "adn": "and",
                    "taht": "that",
                    "waht": "what",
                    "wiht": "with",
                    "becuase": "because",
                    "recieve": "receive",
                    "seperate": "separate",
                    "definately": "definitely",
                    "occured": "occurred",
                    "untill": "until",
                ]
            ),
        ]
    }
}

/// Firestorm-compatible chat auto-replace engine (`LLAutoReplace` / `LLAutoReplaceSettings`).
enum ChatAutoReplaceEngine {
    /// Default Firestorm / `CmdLinePreferences` chat-bar command words.
    static let defaultViewerCommandWords: Set<String> = [
        "gtp", "gth", "flr", "tph", "mapto", "dd", "key2name", "offertp",
        "calc", "cpcampos", "pstcampos", "rolld", "bw", "cao", "clrchat",
        "tp2cam", "tp2", "/touch", "/siton", "/standup",
    ]

    private static let trailingBoundaryPunctuation: Set<Character> = [
        ".", ",", "!", "?", ";", ":", ")", "]", "}", "\"", "'", "»", "\u{201D}", "\u{2019}",
    ]

    private static let leadingWrapperPunctuation: Set<Character> = [
        "(", "[", "{", "\"", "'", "«", "\u{201C}", "\u{2018}",
    ]

    private static let chatPrefixSlashCommands: Set<String> = [
        "say", "shout", "whisper", "me",
    ]

    private struct ResolvedCandidate {
        let start: Int
        let end: Int
        let match: AutoReplaceMatch
    }

    /// Resolves `word` across `lists` in priority order (index 0 first).
    /// Exact case-sensitive match mirrors Firestorm's `LLAutoReplaceSettings::replaceWord`.
    static func replaceWord(
        _ word: String,
        in lists: [AutoReplaceList]
    ) -> AutoReplaceMatch? {
        guard !word.isEmpty, !lists.isEmpty else { return nil }
        for list in lists {
            if let replacement = list.entries[word] {
                return AutoReplaceMatch(
                    keyword: word,
                    replacement: replacement,
                    listName: list.name
                )
            }
        }
        return nil
    }

    /// Returns `true` when `ch` is a whitespace or punctuation boundary that can trigger expansion.
    static func isBoundaryChar(_ ch: Character) -> Bool {
        ch.isWhitespace || trailingBoundaryPunctuation.contains(ch)
    }

    /// Returns the first whitespace-delimited token of `text`, or an empty string if blank.
    static func firstWord(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
    }

    /// Returns `true` when the first whitespace-delimited token of `text` matches a configured
    /// viewer command-line word (such as `gtp`, `gth`, `dd`, `cao`, `calc`).
    static func isViewerCommandLineInput(
        _ text: String,
        commandWords: Set<String> = defaultViewerCommandWords
    ) -> Bool {
        let first = firstWord(text)
        guard !first.isEmpty else { return false }
        return commandWords.contains(first)
    }

    /// Infers the character cursor position after an insertion from `previousText` to `currentText`.
    static func inferredInsertionCursorPosition(
        previousText: String,
        currentText: String
    ) -> Int {
        let prev = Array(previousText)
        let curr = Array(currentText)
        guard curr.count > prev.count else {
            return curr.count
        }
        var suffixLen = 0
        while suffixLen < prev.count,
              prev[prev.count - 1 - suffixLen] == curr[curr.count - 1 - suffixLen] {
            suffixLen += 1
        }
        return curr.count - suffixLen
    }

    /// Attempts a live word-boundary replacement right before `cursorPosition` in `currentText`.
    static func tryLiveReplace(
        previousText: String,
        currentText: String,
        cursorPosition: Int,
        lists: [AutoReplaceList],
        isLocalChat: Bool = false,
        commandLineEnabled: Bool = true,
        isViewerCommandInput: (String) -> Bool = { _ in false },
        suppressed: AutoReplaceSuppression? = nil
    ) -> AutoReplaceEdit? {
        guard !lists.isEmpty else { return nil }
        let prevChars = Array(previousText)
        let currChars = Array(currentText)
        guard currChars.count > prevChars.count else { return nil }

        let safeCursor = min(max(0, cursorPosition), currChars.count)
        guard safeCursor > 0 else { return nil }

        let triggerChar = currChars[safeCursor - 1]
        guard isBoundaryChar(triggerChar) else { return nil }

        if shouldSkipWholeInput(
            currentText,
            isLocalChat: isLocalChat,
            commandLineEnabled: commandLineEnabled,
            isViewerCommandInput: isViewerCommandInput
        ) {
            return nil
        }

        let tokenEndExclusive = triggerChar.isWhitespace ? safeCursor - 1 : safeCursor
        let tokenStart = findWhitespaceTokenStart(in: currChars, endExclusive: tokenEndExclusive)
        guard tokenStart < tokenEndExclusive else { return nil }

        if isExcludedSlashCommandToken(
            in: currChars,
            tokenStart: tokenStart,
            tokenEndExclusive: tokenEndExclusive
        ) {
            return nil
        }

        guard let resolved = resolveCandidateToken(
            text: currentText,
            chars: currChars,
            tokenStart: tokenStart,
            tokenEndExclusive: tokenEndExclusive,
            triggeredByPunctuation: !triggerChar.isWhitespace,
            lists: lists,
            suppressed: suppressed
        ) else {
            return nil
        }

        let replacementChars = Array(resolved.match.replacement)
        var replacedChars: [Character] = []
        replacedChars.reserveCapacity(currChars.count - (resolved.end - resolved.start) + replacementChars.count)
        replacedChars.append(contentsOf: currChars[0 ..< resolved.start])
        replacedChars.append(contentsOf: replacementChars)
        replacedChars.append(contentsOf: currChars[resolved.end ..< currChars.count])

        let replacedText = String(replacedChars)
        let lengthDelta = replacementChars.count - (resolved.end - resolved.start)
        let newCursor = min(max(0, safeCursor + lengthDelta), replacedChars.count)

        return AutoReplaceEdit(
            text: replacedText,
            cursorPosition: newCursor,
            replacementStart: resolved.start,
            replacementEnd: resolved.start + replacementChars.count,
            originalKeyword: resolved.match.keyword,
            replacementText: resolved.match.replacement,
            listName: resolved.match.listName,
            originalText: currentText,
            originalCursorPosition: safeCursor
        )
    }

    /// Expands the final token in `text` at send time (when the resident taps Send
    /// without typing a trailing space or punctuation).
    static func expandFinalWordOnSend(
        text: String,
        lists: [AutoReplaceList],
        isLocalChat: Bool = false,
        commandLineEnabled: Bool = true,
        isViewerCommandInput: (String) -> Bool = { _ in false },
        suppressed: AutoReplaceSuppression? = nil
    ) -> String {
        guard !lists.isEmpty,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return text
        }
        if shouldSkipWholeInput(
            text,
            isLocalChat: isLocalChat,
            commandLineEnabled: commandLineEnabled,
            isViewerCommandInput: isViewerCommandInput
        ) {
            return text
        }

        let chars = Array(text)
        var tokenEndExclusive = chars.count
        while tokenEndExclusive > 0, chars[tokenEndExclusive - 1].isWhitespace {
            tokenEndExclusive -= 1
        }
        guard tokenEndExclusive > 0 else { return text }

        let tokenStart = findWhitespaceTokenStart(in: chars, endExclusive: tokenEndExclusive)
        guard tokenStart < tokenEndExclusive else { return text }
        if isExcludedSlashCommandToken(
            in: chars,
            tokenStart: tokenStart,
            tokenEndExclusive: tokenEndExclusive
        ) {
            return text
        }

        let lastChar = chars[tokenEndExclusive - 1]
        guard let resolved = resolveCandidateToken(
            text: text,
            chars: chars,
            tokenStart: tokenStart,
            tokenEndExclusive: tokenEndExclusive,
            triggeredByPunctuation: trailingBoundaryPunctuation.contains(lastChar),
            lists: lists,
            suppressed: suppressed
        ) else {
            return text
        }

        var resultChars: [Character] = []
        resultChars.reserveCapacity(chars.count - (resolved.end - resolved.start) + resolved.match.replacement.count)
        resultChars.append(contentsOf: chars[0 ..< resolved.start])
        resultChars.append(contentsOf: resolved.match.replacement)
        resultChars.append(contentsOf: chars[resolved.end ..< chars.count])
        return String(resultChars)
    }

    // MARK: - Private resolution helpers

    private static func resolveCandidateToken(
        text: String,
        chars: [Character],
        tokenStart: Int,
        tokenEndExclusive: Int,
        triggeredByPunctuation: Bool,
        lists: [AutoReplaceList],
        suppressed: AutoReplaceSuppression?
    ) -> ResolvedCandidate? {
        func trySpan(start: Int, end: Int) -> ResolvedCandidate? {
            guard start < end else { return nil }
            let candidate = String(chars[start ..< end])
            if let suppressed, suppressed.matches(in: text, tokenStart: start, token: candidate) {
                return nil
            }
            guard let match = replaceWord(candidate, in: lists) else { return nil }
            return ResolvedCandidate(start: start, end: end, match: match)
        }

        // 1. Exact full token (supports keywords containing punctuation per FIRE-36304).
        if let exact = trySpan(start: tokenStart, end: tokenEndExclusive) {
            return exact
        }

        // 2. Strip leading wrapper punctuation on the full token (e.g. `(":) ` or `("etc. `).
        let strippedLeadingStart = stripLeadingWrappers(in: chars, start: tokenStart, end: tokenEndExclusive)
        if strippedLeadingStart > tokenStart,
           let stripped = trySpan(start: strippedLeadingStart, end: tokenEndExclusive) {
            return stripped
        }

        // 3. When trailing punctuation is present, strip trailing boundary punctuation and retry.
        if triggeredByPunctuation {
            var trimmedEnd = tokenEndExclusive
            while trimmedEnd > tokenStart, trailingBoundaryPunctuation.contains(chars[trimmedEnd - 1]) {
                trimmedEnd -= 1
            }
            if trimmedEnd < tokenEndExclusive, trimmedEnd > tokenStart {
                if let trimmed = trySpan(start: tokenStart, end: trimmedEnd) {
                    return trimmed
                }
                let innerStart = stripLeadingWrappers(in: chars, start: tokenStart, end: trimmedEnd)
                if innerStart > tokenStart,
                   let inner = trySpan(start: innerStart, end: trimmedEnd) {
                    return inner
                }
            }
        }

        return nil
    }

    private static func stripLeadingWrappers(in chars: [Character], start: Int, end: Int) -> Int {
        var idx = start
        while idx < end, leadingWrapperPunctuation.contains(chars[idx]) {
            idx += 1
        }
        return idx
    }

    private static func findWhitespaceTokenStart(in chars: [Character], endExclusive: Int) -> Int {
        var idx = endExclusive
        while idx > 0, !chars[idx - 1].isWhitespace {
            idx -= 1
        }
        return idx
    }

    private static func shouldSkipWholeInput(
        _ text: String,
        isLocalChat: Bool,
        commandLineEnabled: Bool,
        isViewerCommandInput: (String) -> Bool
    ) -> Bool {
        let trimmed = text.drop(while: { $0.isWhitespace })
        guard !trimmed.isEmpty else { return false }

        if trimmed.first == "/" {
            guard let spaceIdx = trimmed.firstIndex(where: { $0.isWhitespace }) else {
                // Still typing the leading slash command token itself.
                return true
            }
            let afterSlash = trimmed.index(after: trimmed.startIndex)
            let cmdToken = String(trimmed[afterSlash ..< spaceIdx])
            if cmdToken.isEmpty { return false }
            if isChatMessageSlashPrefix(cmdToken) {
                return false
            }
            // For local chat, any other slash command (e.g. /tp, /gth, /dd) is a viewer command.
            return isLocalChat
        }

        if isLocalChat, commandLineEnabled, isViewerCommandInput(text) {
            return true
        }
        return false
    }

    private static func isChatMessageSlashPrefix(_ cmdToken: String) -> Bool {
        if Int(cmdToken) != nil { return true }
        return chatPrefixSlashCommands.contains(cmdToken.lowercased())
    }

    private static func isExcludedSlashCommandToken(
        in chars: [Character],
        tokenStart: Int,
        tokenEndExclusive: Int
    ) -> Bool {
        var firstNonSpace = 0
        while firstNonSpace < chars.count, chars[firstNonSpace].isWhitespace {
            firstNonSpace += 1
        }
        guard firstNonSpace < chars.count, chars[firstNonSpace] == "/" else { return false }
        var firstTokenEnd = firstNonSpace
        while firstTokenEnd < chars.count, !chars[firstTokenEnd].isWhitespace {
            firstTokenEnd += 1
        }
        return tokenStart <= firstTokenEnd && tokenEndExclusive <= firstTokenEnd
    }
}
