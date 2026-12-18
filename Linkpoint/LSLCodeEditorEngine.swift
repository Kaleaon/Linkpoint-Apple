// LSLCodeEditorEngine.swift — Pure-Swift LSL lexical tokenizer,
// UTF-16 line/column mapper, and Find & Replace engine for the
// native LSL code editor (`LinkpointCore`, Linux & Apple testable).

import Foundation

/// A UTF-16 code-unit range matching `NSRange` / `UITextView.selectedRange`
/// semantics without requiring UIKit or Objective-C runtime types.
struct LSLUTF16Range: Equatable, Hashable, Sendable {
    var location: Int
    var length: Int

    var upperBound: Int {
        location + length
    }

    var nsRange: NSRange {
        NSRange(location: location, length: length)
    }

    init(location: Int, length: Int) {
        self.location = max(0, location)
        self.length = max(0, length)
    }
}

/// 1-based cursor line and column coordinates for editor status readouts
/// and simulator compiler error navigation.
struct LSLCursorPosition: Equatable, Hashable, Sendable {
    var line: Int
    var column: Int

    init(line: Int, column: Int) {
        self.line = max(1, line)
        self.column = max(1, column)
    }
}

/// Lexical token categories for LSL syntax highlighting.
enum LSLTokenKind: String, CaseIterable, Equatable, Hashable, Sendable {
    case keyword
    case type
    case event
    case builtinFunction
    case constant
    case string
    case comment
    case number
}

/// One syntax-highlighted token span in UTF-16 coordinates.
struct LSLSyntaxToken: Equatable, Hashable, Sendable {
    var kind: LSLTokenKind
    var range: LSLUTF16Range
}

/// Pure-Swift single-pass LSL lexical tokenizer operating directly on UTF-16
/// code units so emitted token ranges map 1:1 to `NSTextStorage` / `NSRange`.
enum LSLSyntaxTokenizer {
    static let keywords: Set<String> = [
        "default",
        "do",
        "else",
        "for",
        "if",
        "jump",
        "print",
        "return",
        "state",
        "while",
    ]

    static let types: Set<String> = [
        "float",
        "integer",
        "key",
        "list",
        "quaternion",
        "rotation",
        "string",
        "vector",
    ]

    static let events: Set<String> = [
        "at_rot_target",
        "at_target",
        "attach",
        "changed",
        "collision",
        "collision_end",
        "collision_start",
        "control",
        "dataserver",
        "email",
        "experience_permissions",
        "experience_permissions_denied",
        "final_damage",
        "game_control",
        "http_request",
        "http_response",
        "land_collision",
        "land_collision_end",
        "land_collision_start",
        "link_message",
        "linkset_data",
        "listen",
        "money",
        "moving_end",
        "moving_start",
        "no_sensor",
        "not_at_rot_target",
        "not_at_target",
        "object_rez",
        "on_damage",
        "on_death",
        "on_rez",
        "path_update",
        "remote_data",
        "run_time_permissions",
        "sensor",
        "state_entry",
        "state_exit",
        "timer",
        "touch",
        "touch_end",
        "touch_start",
        "transaction_result",
    ]

    static let knownConstants: Set<String> = [
        "ACTIVE",
        "AGENT",
        "ALL_SIDES",
        "DEBUG_CHANNEL",
        "DEG_TO_RAD",
        "EOF",
        "FALSE",
        "NULL_KEY",
        "PASSIVE",
        "PI",
        "PI_BY_TWO",
        "PUBLIC_CHANNEL",
        "RAD_TO_DEG",
        "SCRIPTED",
        "SQRT2",
        "TRUE",
        "TWO_PI",
        "ZERO_ROTATION",
        "ZERO_VECTOR",
    ]

    /// Tokenizes `source` into ordered, non-overlapping `LSLSyntaxToken` spans.
    static func tokenize(_ source: String) -> [LSLSyntaxToken] {
        let units = Array(source.utf16)
        let count = units.count
        var tokens: [LSLSyntaxToken] = []
        var i = 0

        while i < count {
            let ch = units[i]

            // Line comment: // ...
            if ch == 0x2F, i + 1 < count, units[i + 1] == 0x2F {
                let start = i
                i += 2
                while i < count, units[i] != 0x0A, units[i] != 0x0D {
                    i += 1
                }
                tokens.append(LSLSyntaxToken(
                    kind: .comment,
                    range: LSLUTF16Range(location: start, length: i - start)
                ))
                continue
            }

            // Block comment: /* ... */
            if ch == 0x2F, i + 1 < count, units[i + 1] == 0x2A {
                let start = i
                i += 2
                while i < count {
                    if units[i] == 0x2A, i + 1 < count, units[i + 1] == 0x2F {
                        i += 2
                        break
                    }
                    i += 1
                }
                tokens.append(LSLSyntaxToken(
                    kind: .comment,
                    range: LSLUTF16Range(location: start, length: i - start)
                ))
                continue
            }

            // String literal: "..."
            if ch == 0x22 {
                let start = i
                i += 1
                while i < count {
                    let current = units[i]
                    if current == 0x5C {
                        // Skip escaped code unit if present
                        i += (i + 1 < count) ? 2 : 1
                        continue
                    }
                    if current == 0x22 {
                        i += 1
                        break
                    }
                    if current == 0x0A || current == 0x0D {
                        break
                    }
                    i += 1
                }
                tokens.append(LSLSyntaxToken(
                    kind: .string,
                    range: LSLUTF16Range(location: start, length: i - start)
                ))
                continue
            }

            // Number literal: hex (0x...), integer, or float (3.14, .5, 1e-3)
            if isASCIIDigit(ch) || (ch == 0x2E && i + 1 < count && isASCIIDigit(units[i + 1])) {
                let start = i
                if ch == 0x30, i + 1 < count, units[i + 1] == 0x78 || units[i + 1] == 0x58 {
                    i += 2
                    while i < count, isASCIIHexDigit(units[i]) {
                        i += 1
                    }
                } else {
                    var seenDot = (ch == 0x2E)
                    i += 1
                    while i < count {
                        let current = units[i]
                        if isASCIIDigit(current) {
                            i += 1
                        } else if current == 0x2E, !seenDot {
                            seenDot = true
                            i += 1
                        } else {
                            break
                        }
                    }
                    if i < count, units[i] == 0x65 || units[i] == 0x45 {
                        var expIndex = i + 1
                        if expIndex < count, units[expIndex] == 0x2B || units[expIndex] == 0x2D {
                            expIndex += 1
                        }
                        if expIndex < count, isASCIIDigit(units[expIndex]) {
                            i = expIndex + 1
                            while i < count, isASCIIDigit(units[i]) {
                                i += 1
                            }
                        }
                    }
                }
                tokens.append(LSLSyntaxToken(
                    kind: .number,
                    range: LSLUTF16Range(location: start, length: i - start)
                ))
                continue
            }

            // Identifier: keyword, type, event, ll* built-in, or constant
            if isIdentifierStart(ch) {
                let start = i
                i += 1
                while i < count, isIdentifierPart(units[i]) {
                    i += 1
                }
                let word = String(decoding: units[start ..< i], as: UTF16.self)
                if let kind = classifyIdentifier(word) {
                    tokens.append(LSLSyntaxToken(
                        kind: kind,
                        range: LSLUTF16Range(location: start, length: i - start)
                    ))
                }
                continue
            }

            i += 1
        }

        return tokens
    }

    static func classifyIdentifier(_ word: String) -> LSLTokenKind? {
        if keywords.contains(word) {
            return .keyword
        }
        if types.contains(word) {
            return .type
        }
        if events.contains(word) {
            return .event
        }
        if isBuiltinLLFunction(word) {
            return .builtinFunction
        }
        if isConstantIdentifier(word) {
            return .constant
        }
        return nil
    }

    private static func isBuiltinLLFunction(_ word: String) -> Bool {
        let bytes = Array(word.utf8)
        guard bytes.count >= 3 else { return false }
        // Built-in LSL functions begin with "ll" followed by an uppercase ASCII letter.
        return bytes[0] == 0x6C && bytes[1] == 0x6C && bytes[2] >= 0x41 && bytes[2] <= 0x5A
    }

    private static func isConstantIdentifier(_ word: String) -> Bool {
        if knownConstants.contains(word) {
            return true
        }
        let bytes = Array(word.utf8)
        guard bytes.count >= 2 else { return false }
        guard bytes[0] >= 0x41 && bytes[0] <= 0x5A else { return false }
        var hasLetter = false
        for byte in bytes {
            let isUpper = byte >= 0x41 && byte <= 0x5A
            let isDigit = byte >= 0x30 && byte <= 0x39
            let isUnderscore = byte == 0x5F
            if isUpper {
                hasLetter = true
            } else if !isDigit && !isUnderscore {
                return false
            }
        }
        return hasLetter
    }

    private static func isASCIIDigit(_ unit: UInt16) -> Bool {
        unit >= 0x30 && unit <= 0x39
    }

    private static func isASCIIHexDigit(_ unit: UInt16) -> Bool {
        isASCIIDigit(unit)
            || (unit >= 0x41 && unit <= 0x46)
            || (unit >= 0x61 && unit <= 0x66)
    }

    private static func isIdentifierStart(_ unit: UInt16) -> Bool {
        (unit >= 0x41 && unit <= 0x5A)
            || (unit >= 0x61 && unit <= 0x7A)
            || unit == 0x5F
    }

    private static func isIdentifierPart(_ unit: UInt16) -> Bool {
        isIdentifierStart(unit) || isASCIIDigit(unit)
    }
}

/// Pure-Swift converter between UTF-16 code-unit offsets and 1-based
/// `(line, column)` coordinates.
enum LSLTextPositionMapper {
    /// Returns the total number of logical lines in `text` (at least 1).
    static func lineCount(in text: String) -> Int {
        var lines = 1
        for unit in text.utf16 where unit == 0x0A {
            lines += 1
        }
        return lines
    }

    /// Converts a UTF-16 code-unit offset to 1-based `(line, column)`.
    static func lineAndColumn(atUTF16Offset offset: Int, in text: String) -> LSLCursorPosition {
        let units = Array(text.utf16)
        let clampedOffset = min(max(0, offset), units.count)
        var line = 1
        var lineStart = 0
        var i = 0
        while i < clampedOffset {
            if units[i] == 0x0A {
                line += 1
                lineStart = i + 1
            }
            i += 1
        }
        let column = (clampedOffset - lineStart) + 1
        return LSLCursorPosition(line: line, column: column)
    }

    /// Converts 1-based `(line, column)` to a clamped UTF-16 code-unit offset.
    static func utf16Offset(forLine line: Int, column: Int, in text: String) -> Int {
        let range = lineUTF16Range(forLine: line, in: text)
        let clampedColumnOffset = min(max(0, column - 1), range.length)
        return range.location + clampedColumnOffset
    }

    /// Returns the UTF-16 range of 1-based `line` (excluding trailing `\r`/`\n`).
    /// Out-of-bounds line numbers are clamped to `1 ... lineCount(in: text)`.
    static func lineUTF16Range(forLine line: Int, in text: String) -> LSLUTF16Range {
        let units = Array(text.utf16)
        let count = units.count
        let targetLine = max(1, line)

        var currentLine = 1
        var lineStart = 0
        var i = 0

        while i < count {
            if units[i] == 0x0A {
                if currentLine == targetLine {
                    var lineEnd = i
                    if lineEnd > lineStart, units[lineEnd - 1] == 0x0D {
                        lineEnd -= 1
                    }
                    return LSLUTF16Range(location: lineStart, length: lineEnd - lineStart)
                }
                currentLine += 1
                lineStart = i + 1
            }
            i += 1
        }

        var lineEnd = count
        if lineEnd > lineStart, units[lineEnd - 1] == 0x0D {
            lineEnd -= 1
        }
        return LSLUTF16Range(location: lineStart, length: lineEnd - lineStart)
    }
}

/// Pure-Swift Find & Replace engine operating in UTF-16 coordinates.
enum LSLSearchEngine {
    /// Finds all non-overlapping occurrences of `query` in `text`.
    static func findMatches(
        in text: String,
        query: String,
        caseSensitive: Bool
    ) -> [LSLUTF16Range] {
        guard !query.isEmpty, !text.isEmpty else { return [] }
        let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
        var matches: [LSLUTF16Range] = []
        var searchStart = text.startIndex

        while searchStart < text.endIndex,
              let range = text.range(of: query, options: options, range: searchStart ..< text.endIndex) {
            let location = text.utf16.distance(from: text.startIndex, to: range.lowerBound)
            let length = text.utf16.distance(from: range.lowerBound, to: range.upperBound)
            if length > 0 {
                matches.append(LSLUTF16Range(location: location, length: length))
            }
            searchStart = range.upperBound
        }

        return matches
    }

    /// Steps forward to the next match index with wrap-around.
    static func nextMatchIndex(current: Int?, matchCount: Int) -> Int? {
        guard matchCount > 0 else { return nil }
        guard let current, current >= 0, current < matchCount else {
            return 0
        }
        return (current + 1) % matchCount
    }

    /// Steps backward to the previous match index with wrap-around.
    static func previousMatchIndex(current: Int?, matchCount: Int) -> Int? {
        guard matchCount > 0 else { return nil }
        guard let current, current >= 0, current < matchCount else {
            return matchCount - 1
        }
        return (current - 1 + matchCount) % matchCount
    }

    /// Formats a compact match counter readout such as `"2/5"` or `"0/0"`.
    static func matchSummary(currentIndex: Int?, totalCount: Int) -> String {
        guard totalCount > 0 else { return "0/0" }
        let displayIndex: Int
        if let currentIndex, currentIndex >= 0, currentIndex < totalCount {
            displayIndex = currentIndex + 1
        } else {
            displayIndex = 0
        }
        return "\(displayIndex)/\(totalCount)"
    }

    /// Replaces a single UTF-16 match range and returns the updated source plus
    /// the UTF-16 cursor offset immediately after the inserted replacement.
    static func replacingMatch(
        in text: String,
        at range: LSLUTF16Range,
        with replacement: String
    ) -> (text: String, newCursorUTF16Offset: Int) {
        let utf16 = text.utf16
        let totalLength = utf16.count
        guard range.location >= 0, range.upperBound <= totalLength else {
            return (text, min(max(0, range.location), totalLength))
        }
        let startIndex = utf16.index(utf16.startIndex, offsetBy: range.location)
        let endIndex = utf16.index(startIndex, offsetBy: range.length)
        var updated = text
        updated.replaceSubrange(startIndex ..< endIndex, with: replacement)
        return (updated, range.location + replacement.utf16.count)
    }

    /// Replaces every non-overlapping match of `query` with `replacement`.
    static func replacingAllMatches(
        in text: String,
        query: String,
        replacement: String,
        caseSensitive: Bool
    ) -> (text: String, replacedCount: Int) {
        let matches = findMatches(in: text, query: query, caseSensitive: caseSensitive)
        guard !matches.isEmpty else { return (text, 0) }
        var updated = text
        for match in matches.reversed() {
            updated = replacingMatch(in: updated, at: match, with: replacement).text
        }
        return (updated, matches.count)
    }
}
