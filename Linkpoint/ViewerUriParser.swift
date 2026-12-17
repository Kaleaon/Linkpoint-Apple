// ViewerUriParser.swift — pure-Foundation parser for Second Life Viewer URIs
// (`secondlife:///app/` and `sl:///app/`).
//
// Keeps `SlurlParser.parseUrl` strictly dedicated to location SLURLs
// (`teleport/`, `worldmap/`, region coordinates) while parsing supported
// Viewer URI Name Space actions (`agent/`, `group/`, `chat/`).
// Out-of-scope namespaces (`parcel`, `classified`, `inventory`, `objectim`,
// etc.) return `nil` so callers leave them as plain text.

import Foundation

/// Supported `/app/agent/<uuid>/<action>` verbs.
enum ViewerUriAgentAction: String, Equatable, Hashable, Sendable {
    case about
    case inspect
    case mention
    case completename
    case displayname
    case username

    /// True for inline name substitution actions (`completename`,
    /// `displayname`, `username`).
    var isInlineNameSubstitution: Bool {
        switch self {
        case .completename, .displayname, .username:
            return true
        case .about, .inspect, .mention:
            return false
        }
    }
}

/// Supported `/app/group/<uuid>/<action>` verbs.
enum ViewerUriGroupAction: String, Equatable, Hashable, Sendable {
    case about
    case inspect
}

/// A parsed Second Life Viewer URI from `secondlife:///app/` or `sl:///app/`.
enum ViewerUri: Equatable, Hashable, Sendable {
    case agent(id: UUID, action: ViewerUriAgentAction)
    case group(id: UUID, action: ViewerUriGroupAction)
    case chat(channel: Int, message: String)
}

/// Pure-Foundation parser for supported Second Life Viewer URIs.
enum ViewerUriParser {
    /// Parses `secondlife:///app/...` and `sl:///app/...` URIs for the
    /// supported `agent`, `group`, and `chat` namespaces.
    ///
    /// Returns `nil` for location SLURLs (`teleport`, `worldmap`), malformed
    /// UUIDs, empty or invalidly percent-encoded chat payloads, and
    /// unsupported namespaces (`parcel`, `classified`, `inventory`,
    /// `objectim`, etc.).
    static func parse(_ rawUrl: String) -> ViewerUri? {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lower = trimmed.lowercased()
        let body: Substring
        if lower.hasPrefix("secondlife://") {
            body = trimmed.dropFirst("secondlife://".count)
        } else if lower.hasPrefix("sl://") {
            body = trimmed.dropFirst("sl://".count)
        } else {
            return nil
        }

        let normalized = body.drop(while: { $0 == "/" })
        guard normalized.lowercased().hasPrefix("app/") else { return nil }
        let afterApp = normalized.dropFirst("app/".count)
        guard !afterApp.isEmpty else { return nil }

        let lowerAfterApp = afterApp.lowercased()
        if lowerAfterApp.hasPrefix("agent/") {
            return parseAgent(String(afterApp.dropFirst("agent/".count)))
        }
        if lowerAfterApp.hasPrefix("group/") {
            return parseGroup(String(afterApp.dropFirst("group/".count)))
        }
        if lowerAfterApp.hasPrefix("chat/") {
            return parseChat(String(afterApp.dropFirst("chat/".count)))
        }
        return nil
    }

    private static func parseAgent(_ remainder: String) -> ViewerUri? {
        let clean = stripQueryAndFragment(remainder)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let segments = clean.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard segments.count == 2,
              let id = parseUuid(segments[0]),
              let action = ViewerUriAgentAction(rawValue: segments[1].lowercased())
        else {
            return nil
        }
        return .agent(id: id, action: action)
    }

    private static func parseGroup(_ remainder: String) -> ViewerUri? {
        let clean = stripQueryAndFragment(remainder)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let segments = clean.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard segments.count == 2,
              let id = parseUuid(segments[0]),
              let action = ViewerUriGroupAction(rawValue: segments[1].lowercased())
        else {
            return nil
        }
        return .group(id: id, action: action)
    }

    private static func parseChat(_ remainder: String) -> ViewerUri? {
        guard let slashIndex = remainder.firstIndex(of: "/"),
              slashIndex != remainder.startIndex
        else {
            return nil
        }
        let channelPart = String(remainder[..<slashIndex])
        guard let channel = Int32(channelPart) else {
            return nil
        }
        let rawPayload = String(remainder[remainder.index(after: slashIndex)...])
        guard !rawPayload.isEmpty,
              let decoded = decodePercentUtf8(rawPayload),
              !decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }
        return .chat(channel: Int(channel), message: decoded)
    }

    private static func parseUuid(_ raw: String) -> UUID? {
        guard raw.count == 36 else { return nil }
        return UUID(uuidString: raw)
    }

    private static func stripQueryAndFragment(_ input: String) -> String {
        if let idx = input.firstIndex(where: { $0 == "?" || $0 == "#" }) {
            return String(input[..<idx])
        }
        return input
    }

    /// Strict RFC 3986 UTF-8 percent-decoder matching `SlurlParser` semantics:
    /// rejects dangling `%`, non-hex pairs, and invalid UTF-8 byte sequences.
    private static func decodePercentUtf8(_ input: String) -> String? {
        let utf8 = Array(input.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(utf8.count)
        var index = 0
        while index < utf8.count {
            let byte = utf8[index]
            if byte == 0x25 { // '%'
                guard index + 2 < utf8.count,
                      let high = hexNibble(utf8[index + 1]),
                      let low = hexNibble(utf8[index + 2])
                else {
                    return nil
                }
                out.append((high << 4) | low)
                index += 3
            } else {
                out.append(byte)
                index += 1
            }
        }
        return String(bytes: out, encoding: .utf8)
    }

    private static func hexNibble(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30 ... 0x39: return byte - 0x30 // '0'...'9'
        case 0x41 ... 0x46: return byte - 0x41 + 10 // 'A'...'F'
        case 0x61 ... 0x66: return byte - 0x61 + 10 // 'a'...'f'
        default: return nil
        }
    }
}
