// Linkpoint for Apple — Optional Tier 1 Apple-native chat intelligence adapter.
//
// Uses `#if canImport(FoundationModels)` with runtime `@available` gating for
// Apple Intelligence devices, plus `NaturalLanguage` (`NLTagger` and
// `NLLanguageRecognizer`) on iOS 17+, macOS 14+, and visionOS 2.0+.
// Falls back cleanly to `DeterministicChatIntelligenceEngine` (Tier 2) on
// unsupported hardware, older OS/SDK versions, timeouts, or when Tier 1 is
// disabled by user preference. Strictly on-device; zero network calls.

import Foundation
#if canImport(NaturalLanguage)
    import NaturalLanguage
#endif
#if canImport(FoundationModels)
    import FoundationModels
#endif

/// Two-tier Apple-native implementation of `ChatIntelligenceEngine`.
public final class AppleChatIntelligenceEngine: ChatIntelligenceEngine {
    private let fallback: DeterministicChatIntelligenceEngine
    private let tier1EnabledProvider: @Sendable () -> Bool

    public init(
        fallback: DeterministicChatIntelligenceEngine = DeterministicChatIntelligenceEngine(),
        tier1EnabledProvider: @escaping @Sendable () -> Bool = { true }
    ) {
        self.fallback = fallback
        self.tier1EnabledProvider = tier1EnabledProvider
    }

    public func checkSummarizerCapability() async -> ChatAiCapabilityStatus {
        guard tier1EnabledProvider() else {
            return .disabledBySetting
        }
        #if canImport(FoundationModels)
            if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
                switch SystemLanguageModel.default.availability {
                case .available:
                    return .available
                case .unavailable(let reason):
                    switch reason {
                    case .modelNotReady:
                        return .modelNotReady
                    default:
                        return .unavailable
                    }
                @unknown default:
                    return .unavailable
                }
            }
        #endif
        return .unavailable
    }

    public func buildDigest(_ request: ChatDigestRequest) async -> ChatDigestResult {
        let tier2 = await fallback.buildDigest(request)
        guard tier1EnabledProvider(), !tier2.bullets.isEmpty else {
            return tier2
        }
        #if canImport(FoundationModels)
            if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *),
               case .available = SystemLanguageModel.default.availability {
                if let tier1Bullets = await generateFoundationModelBullets(for: request),
                   !tier1Bullets.isEmpty {
                    return ChatDigestResult(
                        threadKey: tier2.threadKey,
                        bullets: tier1Bullets,
                        mentions: tier2.mentions,
                        slurls: tier2.slurls,
                        speakerCount: tier2.speakerCount,
                        messageCount: tier2.messageCount,
                        tier: .appleIntelligence,
                        compactSummaryLine: tier2.compactSummaryLine
                    )
                }
            }
        #endif
        return tier2
    }

    public func suggestReplies(
        recentMessages: [ChatDigestMessage],
        selfDisplayName: String?,
        maxSuggestions: Int = ChatIntelligenceDefaults.defaultMaxSuggestions
    ) async -> SmartReplyResult {
        guard tier1EnabledProvider() else {
            return await fallback.suggestReplies(
                recentMessages: recentMessages,
                selfDisplayName: selfDisplayName,
                maxSuggestions: maxSuggestions
            )
        }

        #if canImport(FoundationModels)
            if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *),
               case .available = SystemLanguageModel.default.availability {
                let tier1Outcome = await generateFoundationModelRepliesWithBudget(
                    recentMessages: recentMessages,
                    selfDisplayName: selfDisplayName,
                    maxSuggestions: maxSuggestions,
                    timeoutMs: ChatIntelligenceDefaults.smartReplyTimeoutMs
                )
                let ranked = SecondLifeSmartReplyRanker.rank(
                    recentMessages: recentMessages,
                    tier1Suggestions: tier1Outcome.suggestions,
                    selfDisplayName: selfDisplayName,
                    maxSuggestions: maxSuggestions
                )
                return SmartReplyResult(
                    suggestions: ranked,
                    usedTier1: !tier1Outcome.suggestions.isEmpty,
                    timedOut: tier1Outcome.timedOut
                )
            }
        #endif

        return await fallback.suggestReplies(
            recentMessages: recentMessages,
            selfDisplayName: selfDisplayName,
            maxSuggestions: maxSuggestions
        )
    }

    public func clearCache() {
        fallback.clearCache()
    }

    #if canImport(FoundationModels)
        @available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
        private func generateFoundationModelBullets(for request: ChatDigestRequest) async -> [String]? {
            let clean = request.messages.filter {
                !$0.isSystem && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            guard !clean.isEmpty else { return nil }
            let transcript = clean.suffix(UnreadSliceCapture.maxCapturedMessages).map { msg -> String in
                let sender = msg.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
                return "\(sender.isEmpty ? "Resident" : sender): \(msg.text)"
            }.joined(separator: "\n")

            let languageHint = ExtractiveChatDigestEngine.detectDominantLanguage(in: clean)
            let languageClause = languageHint.map { " Respond in language code '\($0)'." } ?? ""
            let selfClause = request.selfDisplayName.map { " The reader's display name is \($0)." } ?? ""
            let prompt = """
            Summarize these Second Life chat messages into at most \(request.maxBullets) concise bullet points.
            Prioritize direct mentions, teleport invites, SLURLs, and open questions.\(selfClause)\(languageClause)
            Return one bullet per line starting with "- ".

            \(transcript)
            """
            do {
                let session = LanguageModelSession()
                let response = try await session.respond(to: prompt)
                let parsed = ExtractiveChatDigestEngine.parseBullets(
                    response.content,
                    maxBullets: request.maxBullets
                )
                return parsed.isEmpty ? nil : parsed
            } catch {
                return nil
            }
        }

        @available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
        private func generateFoundationModelRepliesWithBudget(
            recentMessages: [ChatDigestMessage],
            selfDisplayName: String?,
            maxSuggestions: Int,
            timeoutMs: UInt64
        ) async -> (suggestions: [String], timedOut: Bool) {
            let nonSystem = recentMessages.filter {
                !$0.isSystem && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            guard let latest = nonSystem.last, !latest.isOutgoing else {
                return ([], false)
            }
            let context = nonSystem.suffix(6).map { msg -> String in
                let sender = msg.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
                return "\(sender.isEmpty ? "Resident" : sender): \(msg.text)"
            }.joined(separator: "\n")
            let selfClause = selfDisplayName.map { " You are replying as \($0)." } ?? ""
            let prompt = """
            Suggest up to \(maxSuggestions) short, natural Second Life chat replies (each under 40 characters).\(selfClause)
            Return one reply per line with no numbering or quotes.

            \(context)
            """

            return await withTaskGroup(of: (suggestions: [String], timedOut: Bool).self) { group in
                group.addTask {
                    do {
                        let session = LanguageModelSession()
                        let response = try await session.respond(to: prompt)
                        let parsed = ExtractiveChatDigestEngine.parseBullets(
                            response.content,
                            maxBullets: maxSuggestions
                        )
                        return (parsed, false)
                    } catch {
                        return ([], false)
                    }
                }
                group.addTask {
                    try? await Task.sleep(nanoseconds: timeoutMs * 1_000_000)
                    return ([], true)
                }
                let first = await group.next() ?? ([], true)
                group.cancelAll()
                return first
            }
        }
    #endif
}
