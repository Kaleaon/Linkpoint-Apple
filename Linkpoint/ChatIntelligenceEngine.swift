// Linkpoint for Apple — Pure-Swift two-tier on-device chat catch-up digest and
// contextual smart-reply engine (`LinkpointCore`).
//
// Strictly on-device: never sends chat transcripts, digests, or smart-reply
// requests over the network and never mutates persisted transcripts in
// `ChatLogStore`.

import Foundation
#if canImport(NaturalLanguage)
    import NaturalLanguage
#endif

/// Pure-Swift representation of a chat turn used for on-device summarization
/// and smart-reply ranking. Never mutates persisted transcript entries.
public struct ChatDigestMessage: Equatable, Hashable, Sendable {
    public let id: Int64
    public let senderName: String
    public let text: String
    public let timestampMs: Int64
    public let isOutgoing: Bool
    public let isSystem: Bool

    public init(
        id: Int64,
        senderName: String,
        text: String,
        timestampMs: Int64,
        isOutgoing: Bool = false,
        isSystem: Bool = false
    ) {
        self.id = id
        self.senderName = senderName
        self.text = text
        self.timestampMs = timestampMs
        self.isOutgoing = isOutgoing
        self.isSystem = isSystem
    }
}

/// Runtime tier that produced a `ChatDigestResult`.
public enum ChatDigestTier: String, Equatable, Hashable, Sendable {
    /// Tier 1: On-device Apple Intelligence via `FoundationModels`.
    case appleIntelligence
    /// Tier 2: Deterministic extractive summarizer available on all iOS 17+ / macOS 14+ / visionOS 2.0+ devices.
    case extractiveFallback
}

/// Capability status of the Tier 1 on-device Apple Intelligence model.
public enum ChatAiCapabilityStatus: String, Equatable, Hashable, Sendable {
    case available
    case modelNotReady
    case unavailable
    case disabledBySetting
}

/// Input request for generating an on-device catch-up digest.
public struct ChatDigestRequest: Equatable, Sendable {
    public static let defaultMaxBullets = 3

    public let threadKey: String
    public let threadTitle: String
    public let messages: [ChatDigestMessage]
    public let selfDisplayName: String?
    public let maxBullets: Int

    public init(
        threadKey: String,
        threadTitle: String,
        messages: [ChatDigestMessage],
        selfDisplayName: String? = nil,
        maxBullets: Int = defaultMaxBullets
    ) {
        self.threadKey = threadKey
        self.threadTitle = threadTitle
        self.messages = messages
        self.selfDisplayName = selfDisplayName
        self.maxBullets = maxBullets
    }
}

/// Result of generating a catch-up digest for an unread burst or retained
/// post-disconnect thread.
public struct ChatDigestResult: Equatable, Sendable {
    public let threadKey: String
    public let bullets: [String]
    public let mentions: [String]
    public let slurls: [String]
    public let speakerCount: Int
    public let messageCount: Int
    public let tier: ChatDigestTier
    public let compactSummaryLine: String

    public init(
        threadKey: String,
        bullets: [String],
        mentions: [String],
        slurls: [String],
        speakerCount: Int,
        messageCount: Int,
        tier: ChatDigestTier,
        compactSummaryLine: String
    ) {
        self.threadKey = threadKey
        self.bullets = bullets
        self.mentions = mentions
        self.slurls = slurls
        self.speakerCount = speakerCount
        self.messageCount = messageCount
        self.tier = tier
        self.compactSummaryLine = compactSummaryLine
    }
}

/// Origin of a contextual smart-reply candidate.
public enum SmartReplySource: String, Equatable, Hashable, Sendable {
    case appleIntelligence
    case secondLifeContext
}

/// Ranked contextual smart-reply candidate.
public struct SmartReplyCandidate: Equatable, Sendable {
    public let text: String
    public let score: Int
    public let source: SmartReplySource

    public init(text: String, score: Int, source: SmartReplySource) {
        self.text = text
        self.score = score
        self.source = source
    }
}

/// Outcome of smart-reply generation for a thread.
public struct SmartReplyResult: Equatable, Sendable {
    public let suggestions: [String]
    public let usedTier1: Bool
    public let timedOut: Bool

    public init(suggestions: [String], usedTier1: Bool, timedOut: Bool = false) {
        self.suggestions = suggestions
        self.usedTier1 = usedTier1
        self.timedOut = timedOut
    }
}

/// Snapshot of an unread message burst captured right before the UI clears the
/// unread counter.
public struct UnreadDigestSnapshot: Equatable, Sendable {
    public let threadKey: String
    public let unreadCount: Int
    public let messages: [ChatDigestMessage]

    public init(threadKey: String, unreadCount: Int, messages: [ChatDigestMessage]) {
        self.threadKey = threadKey
        self.unreadCount = unreadCount
        self.messages = messages
    }
}

/// Pure-Swift contract for the two-tier on-device chat intelligence runtime.
public protocol ChatIntelligenceEngine: Sendable {
    /// Probes whether Tier 1 on-device Apple Intelligence summarization is available.
    func checkSummarizerCapability() async -> ChatAiCapabilityStatus

    /// Generates an on-device catch-up digest for `request`, falling back cleanly to Tier 2.
    func buildDigest(_ request: ChatDigestRequest) async -> ChatDigestResult

    /// Generates up to `maxSuggestions` contextual smart-reply chips strictly on-device.
    func suggestReplies(
        recentMessages: [ChatDigestMessage],
        selfDisplayName: String?,
        maxSuggestions: Int
    ) async -> SmartReplyResult

    /// Clears any transient in-memory caches without touching persisted transcripts.
    func clearCache()
}

public extension ChatIntelligenceEngine {
    func clearCache() {}
}

public enum ChatIntelligenceDefaults {
    public static let defaultMaxSuggestions = 3
    public static let smartReplyTimeoutMs: UInt64 = 250
}

/// Pure-Swift Tier 2 engine that runs on every iOS 17+, macOS 14+, visionOS 2.0+,
/// and Linux `swift test` environment without requiring Apple Intelligence hardware.
public struct DeterministicChatIntelligenceEngine: ChatIntelligenceEngine {
    public init() {}

    public func checkSummarizerCapability() async -> ChatAiCapabilityStatus {
        .unavailable
    }

    public func buildDigest(_ request: ChatDigestRequest) async -> ChatDigestResult {
        ExtractiveChatDigestEngine.buildDigest(request)
    }

    public func suggestReplies(
        recentMessages: [ChatDigestMessage],
        selfDisplayName: String?,
        maxSuggestions: Int = ChatIntelligenceDefaults.defaultMaxSuggestions
    ) async -> SmartReplyResult {
        let ranked = SecondLifeSmartReplyRanker.rank(
            recentMessages: recentMessages,
            tier1Suggestions: [],
            selfDisplayName: selfDisplayName,
            maxSuggestions: maxSuggestions
        )
        return SmartReplyResult(
            suggestions: ranked,
            usedTier1: false,
            timedOut: false
        )
    }
}

/// Captures the unread tail of an IM or group transcript right before
/// `noteImConversationVisible` / `markImRead` / `markGroupRead` clears unread state.
public enum UnreadSliceCapture {
    public static let defaultUnreadThreshold = 5
    public static let minUnreadThreshold = 2
    public static let maxUnreadThreshold = 50
    public static let maxCapturedMessages = 80

    public static func clampedThreshold(_ threshold: Int) -> Int {
        min(max(threshold, minUnreadThreshold), maxUnreadThreshold)
    }

    public static func captureUnreadSlice(
        threadKey: String,
        messages: [ChatDigestMessage],
        unreadCount: Int,
        threshold: Int = defaultUnreadThreshold,
        isOptedOut: BooleanLiteralType = false
    ) -> UnreadDigestSnapshot? {
        guard !isOptedOut else { return nil }
        let effectiveThreshold = clampedThreshold(threshold)
        guard unreadCount >= effectiveThreshold else { return nil }
        let incoming = messages.filter {
            !$0.isSystem && !$0.isOutgoing
                && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !incoming.isEmpty else { return nil }
        let sliceSize = min(unreadCount, maxCapturedMessages)
        let captured = Array(incoming.suffix(sliceSize))
        guard !captured.isEmpty else { return nil }
        return UnreadDigestSnapshot(
            threadKey: threadKey,
            unreadCount: unreadCount,
            messages: captured
        )
    }
}

/// Tier 2 deterministic extractive summarizer that prioritizes direct mentions,
/// SLURLs / teleport invites, open questions, and recent distinct speaker turns.
public enum ExtractiveChatDigestEngine {
    private static let maxSnippetChars = 96
    private static let maxCompactLineChars = 140

    private static let slurlPattern =
        #"(?i)\b(?:secondlife|sl|hop)://[^\s<>"]+|https?://maps\.secondlife\.com/secondlife/[^\s<>"]+"#
    private static let atMentionPattern = #"@([A-Za-z0-9_.-]{2,32})"#
    private static let slurlRegex = try? NSRegularExpression(pattern: slurlPattern)
    private static let atMentionRegex = try? NSRegularExpression(pattern: atMentionPattern)
    private static let numberedBulletRegex = try? NSRegularExpression(pattern: #"^\d+[.)]\s*"#)
    private static let whitespaceRegex = try? NSRegularExpression(pattern: #"\s+"#)

    private static let teleportKeywords: [String] = [
        "teleport",
        "tp me",
        "tp to",
        "send tp",
        "sending tp",
        "lure",
        "landmark",
        "join us at",
        "come to",
    ]

    private static let questionOpeners: [String] = [
        "who ",
        "what ",
        "where ",
        "when ",
        "why ",
        "how ",
        "can ",
        "could ",
        "would ",
        "will ",
        "are ",
        "is ",
        "do ",
        "does ",
        "did ",
        "anyone ",
        "anybody ",
    ]

    public static func extractSlurls(_ messages: [ChatDigestMessage]) -> [String] {
        guard let regex = slurlRegex else { return [] }
        var seen = Set<String>()
        var found: [String] = []
        let trimChars = CharacterSet(charactersIn: ".,;)]!?")
        for msg in messages where !msg.isSystem {
            let nsText = msg.text as NSString
            let range = NSRange(location: 0, length: nsText.length)
            for match in regex.matches(in: msg.text, range: range) {
                let raw = nsText.substring(with: match.range)
                let cleaned = raw.trimmingCharacters(in: trimChars)
                if !cleaned.isEmpty, seen.insert(cleaned).inserted {
                    found.append(cleaned)
                }
            }
        }
        return found
    }

    public static func isDirectMention(_ text: String, selfDisplayName: String?) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let lower = trimmed.lowercased()
        if let selfName = selfDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !selfName.isEmpty {
            let normalizedSelf = selfName.lowercased()
            let firstToken = normalizedSelf
                .split(separator: " ", maxSplits: 1).first.map(String.init)?
                .split(separator: ".", maxSplits: 1).first.map(String.init) ?? ""
            if normalizedSelf.count >= 2, containsWord(lower, word: normalizedSelf) {
                return true
            }
            if firstToken.count >= 3, containsWord(lower, word: firstToken) {
                return true
            }
        }
        guard let regex = atMentionRegex else { return false }
        let nsText = trimmed as NSString
        return regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: nsText.length)) != nil
    }

    public static func isQuestion(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        // Android aeaafdbe: ASCII, full-width
        // (U+FF1F), and Arabic (U+061F) marks.
        if trimmed.hasSuffix("?")
            || trimmed.hasSuffix("\u{FF1F}")
            || trimmed.hasSuffix("\u{061F}") {
            return true
        }
        let lower = trimmed.lowercased()
        return questionOpeners.contains { lower.hasPrefix($0) }
    }

    public static func isTeleportInvite(_ text: String) -> Bool {
        let lower = text.lowercased()
        if let regex = slurlRegex {
            let nsText = text as NSString
            if regex.firstMatch(in: text, range: NSRange(location: 0, length: nsText.length)) != nil {
                return true
            }
        }
        return teleportKeywords.contains { lower.contains($0) }
    }

    /// Detects the dominant BCP-47 language code using `NaturalLanguage` when
    /// available on Apple platforms, returning `nil` on non-Apple platforms.
    public static func detectDominantLanguage(in messages: [ChatDigestMessage]) -> String? {
        #if canImport(NaturalLanguage)
            let sample = messages
                .filter { !$0.isSystem }
                .suffix(8)
                .map(\.text)
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !sample.isEmpty else { return nil }
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(sample)
            return recognizer.dominantLanguage?.rawValue
        #else
            return nil
        #endif
    }

    /// Splits text into clean sentences using `NLTagger` on Apple platforms and
    /// punctuation-based splitting on Linux.
    public static func tokenizeSentences(_ text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        #if canImport(NaturalLanguage)
            let tagger = NLTagger(tagSchemes: [.tokenType])
            tagger.string = trimmed
            var sentences: [String] = []
            tagger.enumerateTags(
                in: trimmed.startIndex ..< trimmed.endIndex,
                unit: .sentence,
                scheme: .tokenType,
                options: [.omitWhitespace]
            ) { _, range in
                let piece = trimmed[range].trimmingCharacters(in: .whitespacesAndNewlines)
                if !piece.isEmpty {
                    sentences.append(piece)
                }
                return true
            }
            return sentences.isEmpty ? [trimmed] : sentences
        #else
            return [trimmed]
        #endif
    }

    public static func buildDigest(_ request: ChatDigestRequest) -> ChatDigestResult {
        let cleanMessages = request.messages.filter {
            !$0.isSystem && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let maxBullets = min(max(request.maxBullets, 1), 5)
        guard !cleanMessages.isEmpty else {
            return ChatDigestResult(
                threadKey: request.threadKey,
                bullets: [],
                mentions: [],
                slurls: [],
                speakerCount: 0,
                messageCount: 0,
                tier: .extractiveFallback,
                compactSummaryLine: ""
            )
        }

        var speakerSet = Set<String>()
        var speakers: [String] = []
        for msg in cleanMessages {
            let name = normalizedSender(msg.senderName)
            if speakerSet.insert(name).inserted {
                speakers.append(name)
            }
        }

        let slurls = extractSlurls(cleanMessages)
        let mentionMsgs = cleanMessages.filter {
            !$0.isOutgoing && isDirectMention($0.text, selfDisplayName: request.selfDisplayName)
        }
        let teleportMsgs = cleanMessages.filter { !$0.isOutgoing && isTeleportInvite($0.text) }
        let questionMsgs = cleanMessages.filter { !$0.isOutgoing && isQuestion($0.text) }

        var bullets: [String] = []
        var usedMessageIds = Set<Int64>()

        func addBullet(messageId: Int64?, text: String) {
            guard bullets.count < maxBullets else { return }
            let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalized.isEmpty else { return }
            if bullets.contains(where: { $0.caseInsensitiveCompare(normalized) == .orderedSame }) {
                return
            }
            bullets.append(normalized)
            if let messageId {
                usedMessageIds.insert(messageId)
            }
        }

        // Priority 1: Direct mention of the resident
        if let msg = mentionMsgs.last {
            let sender = normalizedSender(msg.senderName)
            addBullet(messageId: msg.id, text: "Mention from \(sender): \(abbreviate(msg.text))")
        }

        // Priority 2: Teleport invite or SLURL shared
        if let msg = teleportMsgs.last(where: { !usedMessageIds.contains($0.id) }) {
            let sender = normalizedSender(msg.senderName)
            if let regionHint = slurls.last.flatMap(extractRegionHint) {
                addBullet(
                    messageId: msg.id,
                    text: "Location/TP from \(sender) (\(regionHint)): \(abbreviate(msg.text))"
                )
            } else {
                addBullet(
                    messageId: msg.id,
                    text: "TP/Location from \(sender): \(abbreviate(msg.text))"
                )
            }
        }

        // Priority 3: Open question
        if let msg = questionMsgs.last(where: { !usedMessageIds.contains($0.id) }) {
            let sender = normalizedSender(msg.senderName)
            addBullet(messageId: msg.id, text: "Question from \(sender): \(abbreviate(msg.text))")
        }

        // Fill remaining slots with distinct recent substantive speaker turns
        let remaining = cleanMessages
            .reversed()
            .filter { !usedMessageIds.contains($0.id) }
            .sorted { scoreTurn($0) > scoreTurn($1) }

        var seenSpeakers = Set<String>()
        for msg in remaining {
            guard bullets.count < maxBullets else { break }
            let sender = normalizedSender(msg.senderName)
            if seenSpeakers.insert(sender.lowercased()).inserted || speakers.count == 1 {
                addBullet(messageId: msg.id, text: "\(sender): \(abbreviate(msg.text))")
            }
        }

        if bullets.count < maxBullets {
            for msg in cleanMessages.reversed() {
                guard bullets.count < maxBullets else { break }
                if usedMessageIds.contains(msg.id) { continue }
                let sender = normalizedSender(msg.senderName)
                addBullet(messageId: msg.id, text: "\(sender): \(abbreviate(msg.text))")
            }
        }

        let mentionSnippets = mentionMsgs.suffix(3).map {
            "\(normalizedSender($0.senderName)): \(abbreviate($0.text, maxChars: 64))"
        }

        let compactLine = formatNotificationCatchUpLine(
            messages: cleanMessages,
            totalUnreadCount: cleanMessages.count,
            selfDisplayName: request.selfDisplayName
        )

        return ChatDigestResult(
            threadKey: request.threadKey,
            bullets: bullets,
            mentions: mentionSnippets,
            slurls: slurls,
            speakerCount: speakers.count,
            messageCount: cleanMessages.count,
            tier: .extractiveFallback,
            compactSummaryLine: compactLine
        )
    }

    /// Produces a single compact catch-up line for notification bursts.
    public static func formatNotificationCatchUpLine(
        messages: [ChatDigestMessage],
        totalUnreadCount: Int,
        selfDisplayName: String? = nil
    ) -> String {
        let clean = messages.filter {
            !$0.isSystem && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !clean.isEmpty else { return "" }

        var speakerSet = Set<String>()
        var speakers: [String] = []
        for msg in clean {
            let name = normalizedSender(msg.senderName)
            if speakerSet.insert(name).inserted {
                speakers.append(name)
            }
        }

        let slurlCount = extractSlurls(clean).count
        let mentionCount = clean.filter {
            !$0.isOutgoing && isDirectMention($0.text, selfDisplayName: selfDisplayName)
        }.count
        let questionCount = clean.filter { !$0.isOutgoing && isQuestion($0.text) }.count

        let count = max(totalUnreadCount, clean.count)
        let speakerLabel = speakers.count == 1 ? speakers[0] : "\(speakers.count) speakers"
        var parts = ["\(count) unread (\(speakerLabel))"]
        if mentionCount > 0 {
            parts.append(mentionCount == 1 ? "1 mention" : "\(mentionCount) mentions")
        }
        if slurlCount > 0 {
            parts.append(slurlCount == 1 ? "1 SLURL" : "\(slurlCount) SLURLs")
        }
        if questionCount > 0 {
            parts.append(questionCount == 1 ? "1 question" : "\(questionCount) questions")
        }

        let header = parts.joined(separator: " · ")
        let highlight = clean.last { !$0.isOutgoing && isDirectMention($0.text, selfDisplayName: selfDisplayName) }
            ?? clean.last { !$0.isOutgoing && isTeleportInvite($0.text) }
            ?? clean.last { !$0.isOutgoing && isQuestion($0.text) }
            ?? clean.first { !$0.isOutgoing }
            ?? clean.last!
        let combined = "\(header) — \(abbreviate(highlight.text, maxChars: 64))"
        return abbreviate(combined, maxChars: maxCompactLineChars)
    }

    /// Parses raw model bullet output into up to `maxBullets` deduplicated strings.
    public static func parseBullets(
        _ rawSummary: String,
        maxBullets: Int = ChatDigestRequest.defaultMaxBullets
    ) -> [String] {
        let limit = min(max(maxBullets, 1), 5)
        var seen = Set<String>()
        var results: [String] = []
        for rawLine in rawSummary.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            for prefix in ["•", "-", "*"] where line.hasPrefix(prefix) {
                line = String(line.dropFirst(prefix.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let regex = numberedBulletRegex {
                let nsLine = line as NSString
                let range = NSRange(location: 0, length: nsLine.length)
                line = regex.stringByReplacingMatches(in: line, range: range, withTemplate: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard !line.isEmpty else { continue }
            if seen.insert(line.lowercased()).inserted {
                results.append(line)
                if results.count >= limit { break }
            }
        }
        return results
    }

    private static func normalizedSender(_ senderName: String) -> String {
        let trimmed = senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Resident" : trimmed
    }

    private static func scoreTurn(_ msg: ChatDigestMessage) -> Int {
        var score = 0
        let len = msg.text.trimmingCharacters(in: .whitespacesAndNewlines).count
        if (16 ... 180).contains(len) { score += 2 }
        if len > 40 { score += 1 }
        if isQuestion(msg.text) { score += 3 }
        if isTeleportInvite(msg.text) { score += 4 }
        if !msg.isOutgoing { score += 1 }
        return score
    }

    private static func extractRegionHint(_ slurl: String) -> String? {
        let lower = slurl.lowercased()
        let marker: String
        if let range = lower.range(of: "secondlife://") {
            marker = String(slurl[range.upperBound...])
        } else if let range = lower.range(of: "sl://") {
            marker = String(slurl[range.upperBound...])
        } else if let range = lower.range(of: "/secondlife/") {
            marker = String(slurl[range.upperBound...])
        } else {
            return nil
        }
        let rawRegion = marker
            .split(separator: "/", maxSplits: 1).first.map(String.init)?
            .replacingOccurrences(of: "%20", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !rawRegion.isEmpty else { return nil }
        return String(rawRegion.prefix(32))
    }

    private static func containsWord(_ haystackLower: String, word needleLower: String) -> Bool {
        var searchStart = haystackLower.startIndex
        while let range = haystackLower.range(of: needleLower, range: searchStart ..< haystackLower.endIndex) {
            let beforeOk: Bool
            if range.lowerBound == haystackLower.startIndex {
                beforeOk = true
            } else {
                let prev = haystackLower[haystackLower.index(before: range.lowerBound)]
                beforeOk = !prev.isLetter && !prev.isNumber
            }
            let afterOk: Bool
            if range.upperBound == haystackLower.endIndex {
                afterOk = true
            } else {
                let next = haystackLower[range.upperBound]
                afterOk = !next.isLetter && !next.isNumber
            }
            if beforeOk && afterOk { return true }
            searchStart = range.upperBound
        }
        return false
    }

    private static func abbreviate(_ text: String, maxChars: Int = maxSnippetChars) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let collapsed: String
        if let regex = whitespaceRegex {
            let nsText = trimmed as NSString
            collapsed = regex.stringByReplacingMatches(
                in: trimmed,
                range: NSRange(location: 0, length: nsText.length),
                withTemplate: " "
            )
        } else {
            collapsed = trimmed
        }
        if collapsed.count <= maxChars { return collapsed }
        let prefix = String(collapsed.prefix(maxChars - 1))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return prefix + "…"
    }
}

/// Second Life context-aware smart-reply ranker that merges Tier 1 Apple
/// Intelligence suggestions with Second Life domain replies (teleport invites,
/// greetings, questions, thanks, BRB/AFK, where-are-you, ready/OMW).
public enum SecondLifeSmartReplyRanker {
    public static let maxSuggestions = 3
    private static let maxChipLength = 48

    private static let greetingRegex = try? NSRegularExpression(
        pattern: #"(?i)^(?:hi|hey|hello|heya|hiya|howdy|yo|sup|good\s+(?:morning|afternoon|evening)|welcome|wb)\b"#
    )
    private static let thanksRegex = try? NSRegularExpression(
        pattern: #"(?i)\b(?:thanks|thank\s+you|thx|ty|tyvm|appreciate\s+it)\b"#
    )
    private static let afkRegex = try? NSRegularExpression(
        pattern: #"(?i)\b(?:brb|afk|be\s+right\s+back|one\s+sec|sec|back\s+in\s+a\s+min)\b"#
    )
    private static let whereRegex = try? NSRegularExpression(
        pattern: #"(?i)\b(?:where\s+are\s+you|wya|what\s+sim|which\s+region|where\s+at)\b"#
    )
    private static let readyRegex = try? NSRegularExpression(
        pattern: #"(?i)\b(?:ready|omw|on\s+my\s+way|coming|heading\s+over|see\s+you)\b"#
    )

    public static func rank(
        recentMessages: [ChatDigestMessage],
        tier1Suggestions: [String],
        selfDisplayName: String? = nil,
        maxSuggestions: Int = maxSuggestions,
        isPeerMuted: Bool = false,
        isOptedOut: Bool = false
    ) -> [String] {
        guard !isPeerMuted, !isOptedOut else { return [] }
        let limit = min(max(maxSuggestions, 1), Self.maxSuggestions)
        let nonSystem = recentMessages.filter {
            !$0.isSystem && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard let latest = nonSystem.last, !latest.isOutgoing else { return [] }

        var candidates: [SmartReplyCandidate] = []
        let contextReplies = contextualSuggestions(for: latest.text, selfDisplayName: selfDisplayName)
        for (index, reply) in contextReplies.enumerated() {
            candidates.append(
                SmartReplyCandidate(
                    text: reply,
                    score: 100 - (index * 10),
                    source: .secondLifeContext
                )
            )
        }

        let isTeleport = ExtractiveChatDigestEngine.isTeleportInvite(latest.text)
        let cleanedTier1 = tier1Suggestions
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.count <= maxChipLength }
        for (index, reply) in cleanedTier1.enumerated() {
            // Keep Second Life teleport replies ranked above generic Tier 1 replies
            // when the incoming message is an explicit teleport invite or SLURL.
            let baseScore = isTeleport ? (85 - (index * 5)) : (110 - (index * 5))
            candidates.append(
                SmartReplyCandidate(
                    text: reply,
                    score: baseScore,
                    source: .appleIntelligence
                )
            )
        }

        var seen = Set<String>()
        var result: [String] = []
        for candidate in candidates.sorted(by: { $0.score > $1.score }) {
            let key = candidate.text.lowercased()
            if seen.insert(key).inserted {
                result.append(candidate.text)
                if result.count >= limit { break }
            }
        }
        return result
    }

    private static func matches(_ regex: NSRegularExpression?, in text: String) -> Bool {
        guard let regex else { return false }
        let nsText = text as NSString
        return regex.firstMatch(in: text, range: NSRange(location: 0, length: nsText.length)) != nil
    }

    private static func contextualSuggestions(
        for text: String,
        selfDisplayName: String?
    ) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if ExtractiveChatDigestEngine.isTeleportInvite(trimmed) {
            return ["On my way!", "Send TP please", "Be there in a min"]
        }
        if matches(whereRegex, in: trimmed) {
            return ["Sending TP now", "On my way!", "Just landed"]
        }
        if matches(greetingRegex, in: trimmed) {
            return ["Hey! How's it going?", "Hi there!", "Hey! Good to see you"]
        }
        if matches(thanksRegex, in: trimmed) {
            return ["You're welcome!", "Anytime!", "Happy to help"]
        }
        if matches(afkRegex, in: trimmed) {
            return ["No rush!", "Sounds good, see you soon", "Okay, take your time"]
        }
        if matches(readyRegex, in: trimmed) {
            return ["Ready!", "See you soon!", "Sounds good"]
        }
        if ExtractiveChatDigestEngine.isQuestion(trimmed) {
            if ExtractiveChatDigestEngine.isDirectMention(trimmed, selfDisplayName: selfDisplayName) {
                return ["Yes, I'm here!", "One sec, checking", "Sounds good!"]
            }
            return ["Sounds good!", "Let me check", "Not right now, sorry"]
        }
        return ["Sounds good!", "Got it, thanks!", "On my way"]
    }
}
