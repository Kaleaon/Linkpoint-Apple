// ChatInputValidationPolicy.swift — Pure-Swift validation for custom local
// chat channels and group-name resolution helpers for pending group invites.
// Compiled into `LinkpointCore` for macOS/Linux unit tests with no UIKit
// dependency.

import Foundation

/// Pure-Swift validator for custom local chat channel input.
enum ChatInputValidationPolicy {
    enum ChannelValidation: Equatable, Sendable {
        case valid(Int32)
        case empty
        case invalidFormat
        case outOfRange
    }

    /// Validates raw user input against Second Life's signed 32-bit local chat
    /// channel range (`Int32.min ... Int32.max`).
    static func validateChannel(_ rawText: String) -> ChannelValidation {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .empty
        }
        if let value = Int32(trimmed) {
            return .valid(value)
        }
        var digits = trimmed[...]
        if digits.first == "-" || digits.first == "+" {
            digits = digits.dropFirst()
        }
        if !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }) {
            return .outOfRange
        }
        return .invalidFormat
    }

    /// Returns the parsed `Int32` channel when valid, or `nil` otherwise.
    static func parsedChannel(_ rawText: String) -> Int32? {
        if case .valid(let channel) = validateChannel(rawText) {
            return channel
        }
        return nil
    }

    /// Returns a plain-language validation message for invalid input, or `nil`
    /// when the channel input is valid.
    static func validationMessage(for rawText: String) -> String? {
        validationMessage(for: validateChannel(rawText))
    }

    /// Returns a plain-language validation message for a `ChannelValidation`
    /// result, or `nil` for `.valid`.
    static func validationMessage(for result: ChannelValidation) -> String? {
        switch result {
        case .valid:
            return nil
        case .empty:
            return "Enter a channel number between \(Int32.min) and \(Int32.max)."
        case .invalidFormat:
            return "Enter a whole number between \(Int32.min) and \(Int32.max)."
        case .outOfRange:
            return "Channel must be between \(Int32.min) and \(Int32.max)."
        }
    }
}

/// Pure-Swift helpers for sanitizing and extracting group names from
/// memberships, notices, cache hooks, and Second Life group invite messages.
enum GroupInviteNameResolver {
    /// Human-readable fallback when an unjoined group's name cannot be resolved.
    static let fallbackGroupName = "Invited group"

    /// Trims whitespace and rejects empty strings or dash placeholders (`—`, `-`).
    static func sanitizedGroupName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "—", trimmed != "-" else {
            return nil
        }
        return trimmed
    }

    /// Attempts to extract a group name from common Second Life group
    /// invitation message templates (e.g. `You have been invited to join 'Group Name'.`).
    static func parseGroupName(fromInviteText inviteText: String?) -> String? {
        guard let inviteText else { return nil }
        let trimmed = inviteText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Quoted group name after "join" or "group:" (single or double quotes).
        let quotedPatterns = [
            #"(?i)\bjoin\s+['"]([^'"\r\n]{1,120})['"]"#,
            #"(?i)\bgroup\s*:\s*['"]([^'"\r\n]{1,120})['"]"#,
        ]
        for pattern in quotedPatterns {
            if let candidate = firstCapturedGroup(matching: pattern, in: trimmed),
               let clean = sanitizedGroupName(candidate) {
                return clean
            }
        }

        // 2. Unquoted "invited to join <Group Name>" or "Group: <Group Name>".
        let unquotedPatterns = [
            #"(?i)\binvited\s+to\s+join\s+([^.!?\r\n(]{1,120})"#,
            #"(?i)\bgroup\s*:\s*([^.!?\r\n(]{1,120})"#,
        ]
        for pattern in unquotedPatterns {
            if let candidate = firstCapturedGroup(matching: pattern, in: trimmed) {
                let stripped = candidate
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
                if let clean = sanitizedGroupName(stripped) {
                    return clean
                }
            }
        }

        return nil
    }

    private static func firstCapturedGroup(matching pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex ..< text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges > 1,
              let captureRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[captureRange])
    }
}
