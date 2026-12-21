import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class DelayedStubChatIntelligenceEngine: ChatIntelligenceEngine, @unchecked Sendable {
    let delayNanoseconds: UInt64
    let digestTier: ChatDigestTier
    let customBullets: [String]?
    let customReplies: [String]?

    init(
        delayNanoseconds: UInt64 = 0,
        digestTier: ChatDigestTier = .extractiveFallback,
        customBullets: [String]? = nil,
        customReplies: [String]? = nil
    ) {
        self.delayNanoseconds = delayNanoseconds
        self.digestTier = digestTier
        self.customBullets = customBullets
        self.customReplies = customReplies
    }

    func checkSummarizerCapability() async -> ChatAiCapabilityStatus {
        digestTier == .appleIntelligence ? .available : .unavailable
    }

    func buildDigest(_ request: ChatDigestRequest) async -> ChatDigestResult {
        if delayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: delayNanoseconds)
        }
        let base = ExtractiveChatDigestEngine.buildDigest(request)
        if let customBullets {
            return ChatDigestResult(
                threadKey: base.threadKey,
                bullets: customBullets,
                mentions: base.mentions,
                slurls: base.slurls,
                speakerCount: base.speakerCount,
                messageCount: base.messageCount,
                tier: digestTier,
                compactSummaryLine: base.compactSummaryLine
            )
        }
        return base
    }

    func suggestReplies(
        recentMessages: [ChatDigestMessage],
        selfDisplayName: String?,
        maxSuggestions: Int
    ) async -> SmartReplyResult {
        if delayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: delayNanoseconds)
        }
        if let customReplies {
            return SmartReplyResult(
                suggestions: Array(customReplies.prefix(maxSuggestions)),
                usedTier1: digestTier == .appleIntelligence,
                timedOut: false
            )
        }
        let ranked = SecondLifeSmartReplyRanker.rank(
            recentMessages: recentMessages,
            tier1Suggestions: [],
            selfDisplayName: selfDisplayName,
            maxSuggestions: maxSuggestions
        )
        return SmartReplyResult(suggestions: ranked, usedTier1: false, timedOut: false)
    }
}

final class ChatIntelligenceTests: XCTestCase, @unchecked Sendable {
    private func makeSuiteDefaults(_ name: String = UUID().uuidString) -> UserDefaults {
        let suite = "app.linkpoint.tests.chatIntelligence.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func makeMessage(
        id: Int64,
        sender: String = "Alice",
        text: String,
        timestampMs: Int64 = 1_000,
        isOutgoing: Bool = false,
        isSystem: Bool = false
    ) -> ChatDigestMessage {
        ChatDigestMessage(
            id: id,
            senderName: sender,
            text: text,
            timestampMs: timestampMs + id,
            isOutgoing: isOutgoing,
            isSystem: isSystem
        )
    }

    // MARK: - UnreadSliceCapture

    func testUnreadSliceCaptureRequiresThresholdFiveByDefault() {
        let msgs = (1 ... 4).map { makeMessage(id: Int64($0), text: "Line \($0)") }
        let below = UnreadSliceCapture.captureUnreadSlice(
            threadKey: "im_test",
            messages: msgs,
            unreadCount: 4
        )
        XCTAssertNil(below)

        let msgs5 = (1 ... 5).map { makeMessage(id: Int64($0), text: "Line \($0)") }
        let atThreshold = UnreadSliceCapture.captureUnreadSlice(
            threadKey: "im_test",
            messages: msgs5,
            unreadCount: 5
        )
        XCTAssertEqual(atThreshold?.unreadCount, 5)
        XCTAssertEqual(atThreshold?.messages.count, 5)
    }

    func testUnreadSliceCaptureCapsAt80MessagesAndFiltersSystemAndOutgoing() {
        var msgs: [ChatDigestMessage] = []
        for idx in 1 ... 100 {
            msgs.append(makeMessage(id: Int64(idx), text: "Incoming \(idx)"))
        }
        msgs.append(makeMessage(id: 101, text: "Outgoing reply", isOutgoing: true))
        msgs.append(makeMessage(id: 102, text: "System notice", isSystem: true))

        let snapshot = UnreadSliceCapture.captureUnreadSlice(
            threadKey: "group_busy",
            messages: msgs,
            unreadCount: 95
        )
        XCTAssertNotNil(snapshot)
        XCTAssertEqual(snapshot?.messages.count, UnreadSliceCapture.maxCapturedMessages)
        XCTAssertEqual(snapshot?.messages.first?.id, 21)
        XCTAssertEqual(snapshot?.messages.last?.id, 100)
    }

    func testUnreadSliceCaptureRespectsOptOutAndThresholdBounds() {
        let msgs = (1 ... 10).map { makeMessage(id: Int64($0), text: "Hello \($0)") }
        XCTAssertNil(
            UnreadSliceCapture.captureUnreadSlice(
                threadKey: "im_optout",
                messages: msgs,
                unreadCount: 10,
                isOptedOut: true
            )
        )
        XCTAssertEqual(UnreadSliceCapture.clampedThreshold(0), UnreadSliceCapture.minUnreadThreshold)
        XCTAssertEqual(UnreadSliceCapture.clampedThreshold(999), UnreadSliceCapture.maxUnreadThreshold)
    }

    // MARK: - ExtractiveChatDigestEngine

    func testExtractiveDigestPrioritizesMentionsSlurlsTeleportsAndQuestions() {
        let msgs = [
            makeMessage(id: 1, sender: "Bob", text: "Just testing the lights"),
            makeMessage(id: 2, sender: "Cara", text: "Can anyone bring extra chairs?"),
            makeMessage(id: 3, sender: "Dan", text: "Join us at secondlife://SandBox%20Alpha/128/128/25 for the build!"),
            makeMessage(id: 4, sender: "Eve", text: "Hey Starlight, are you coming to the stage?"),
            makeMessage(id: 5, sender: "Frank", text: "Music starts in 5 minutes."),
        ]

        let result = ExtractiveChatDigestEngine.buildDigest(
            ChatDigestRequest(
                threadKey: "group_event",
                threadTitle: "Builders",
                messages: msgs,
                selfDisplayName: "Starlight Resident",
                maxBullets: 3
            )
        )

        XCTAssertEqual(result.tier, .extractiveFallback)
        XCTAssertEqual(result.bullets.count, 3)
        XCTAssertEqual(result.speakerCount, 5)
        XCTAssertEqual(result.messageCount, 5)
        XCTAssertEqual(result.slurls, ["secondlife://SandBox%20Alpha/128/128/25"])
        XCTAssertEqual(result.mentions.count, 1)
        XCTAssertTrue(result.bullets[0].hasPrefix("Mention from Eve:"))
        XCTAssertTrue(result.bullets[1].hasPrefix("Location/TP from Dan (SandBox Alpha):"))
        XCTAssertTrue(result.bullets[2].hasPrefix("Question from Cara:"))
        XCTAssertFalse(result.compactSummaryLine.isEmpty)
    }

    func testParseBulletsDeduplicatesAndStripsMarkers() {
        let raw = """
        - First bullet
        • Second bullet
        3) Third bullet
        - first bullet
        4. Fourth bullet
        """
        let parsed = ExtractiveChatDigestEngine.parseBullets(raw, maxBullets: 3)
        XCTAssertEqual(parsed, ["First bullet", "Second bullet", "Third bullet"])
    }

    // MARK: - SecondLifeSmartReplyRanker

    func testSmartReplyRankerHandlesSecondLifeContextsAndSuppression() {
        let tpMsg = [makeMessage(id: 1, text: "Sending tp to secondlife://Ahern/128/128/25")]
        let tpReplies = SecondLifeSmartReplyRanker.rank(
            recentMessages: tpMsg,
            tier1Suggestions: ["Okay sure"]
        )
        XCTAssertEqual(tpReplies.count, 3)
        XCTAssertEqual(tpReplies[0], "On my way!")

        let greetingMsg = [makeMessage(id: 2, text: "Heya! Good to see you")]
        let greetingWithTier1 = SecondLifeSmartReplyRanker.rank(
            recentMessages: greetingMsg,
            tier1Suggestions: ["Hey! Great to see you too"]
        )
        XCTAssertEqual(greetingWithTier1.first, "Hey! Great to see you too")

        let muted = SecondLifeSmartReplyRanker.rank(
            recentMessages: tpMsg,
            tier1Suggestions: [],
            isPeerMuted: true
        )
        XCTAssertTrue(muted.isEmpty)

        let optedOut = SecondLifeSmartReplyRanker.rank(
            recentMessages: tpMsg,
            tier1Suggestions: [],
            isOptedOut: true
        )
        XCTAssertTrue(optedOut.isEmpty)

        let outgoingLatest = [makeMessage(id: 3, text: "On my way!", isOutgoing: true)]
        XCTAssertTrue(
            SecondLifeSmartReplyRanker.rank(recentMessages: outgoingLatest, tier1Suggestions: []).isEmpty
        )
    }

    // MARK: - ChatIntelligenceController

    @MainActor
    func testControllerEvictsOldestThreadPast24ThreadLruCap() async {
        let defaults = makeSuiteDefaults("lru")
        let controller = ChatIntelligenceController(
            engine: DeterministicChatIntelligenceEngine(),
            defaults: defaults,
            maxTrackedThreads: 24
        )
        let burst = (1 ... 5).map { makeMessage(id: Int64($0), text: "Message \($0)?") }

        for idx in 1 ... 25 {
            let started = controller.captureAndSummarizeUnread(
                threadKey: "im_\(idx)",
                threadTitle: "Peer \(idx)",
                messages: burst,
                unreadCount: 5
            )
            XCTAssertTrue(started)
        }

        try? await Task.sleep(nanoseconds: 150_000_000)

        XCTAssertLessThanOrEqual(controller.digestStates.count, 24)
        XCTAssertNil(controller.digestStates["im_1"])
        XCTAssertNotNil(controller.digestStates["im_25"])
    }

    @MainActor
    func testControllerCancelsStaleJobsOnThreadSwitchAndSessionReset() async {
        let defaults = makeSuiteDefaults("cancel")
        let slowEngine = DelayedStubChatIntelligenceEngine(
            delayNanoseconds: 120_000_000,
            customBullets: ["Should not appear"]
        )
        let controller = ChatIntelligenceController(
            engine: slowEngine,
            defaults: defaults
        )
        let burst = (1 ... 6).map { makeMessage(id: Int64($0), text: "Line \($0)") }

        XCTAssertTrue(
            controller.captureAndSummarizeUnread(
                threadKey: "im_a",
                threadTitle: "Alice",
                messages: burst,
                unreadCount: 6
            )
        )
        controller.cancelThreadJobs(threadKey: "im_a", clearState: true)

        XCTAssertTrue(
            controller.captureAndSummarizeUnread(
                threadKey: "im_b",
                threadTitle: "Bob",
                messages: burst,
                unreadCount: 6
            )
        )
        let epochBefore = controller.sessionEpoch
        controller.resetSessionState()
        XCTAssertEqual(controller.sessionEpoch, epochBefore + 1)

        try? await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertNil(controller.digestStates["im_a"])
        XCTAssertNil(controller.digestStates["im_b"])
    }

    func testControllerHonorsMutedPeerAndPerThreadOptOutAndPersistsPreferences() async {
        await MainActor.run {
            let suiteName = "prefs_\(UUID().uuidString)"
            let defaults = makeSuiteDefaults(suiteName)
            let controller = ChatIntelligenceController(
                engine: DeterministicChatIntelligenceEngine(),
                defaults: defaults
            )
            let incoming = [makeMessage(id: 1, text: "Want a TP to the club?")]

            // Muted peer suppresses smart replies
            controller.requestSmartReplies(threadKey: "im_muted", recentMessages: incoming, isPeerMuted: true)
            XCTAssertNil(controller.smartReplies["im_muted"])
            XCTAssertTrue(
                controller.buildNotificationSmartReplies(
                    threadKey: "im_muted",
                    recentMessages: incoming,
                    isPeerMuted: true
                ).isEmpty
            )

            // Per-thread opt-out suppresses digests and smart replies
            controller.setThreadOptOut(threadKey: "im_private", optedOut: true)
            XCTAssertTrue(controller.isThreadOptedOut("im_private"))
            XCTAssertFalse(
                controller.captureAndSummarizeUnread(
                    threadKey: "im_private",
                    threadTitle: "Private",
                    messages: (1 ... 6).map { makeMessage(id: Int64($0), text: "Msg \($0)") },
                    unreadCount: 6
                )
            )

            // Persist threshold and toggles
            controller.setUnreadThreshold(12)
            controller.setDigestsEnabled(false)
            controller.setSmartRepliesEnabled(false)
            controller.setTier1EnhancementEnabled(false)

            let reloaded = ChatIntelligencePreferences.load(from: defaults)
            XCTAssertEqual(reloaded.unreadThreshold, 12)
            XCTAssertFalse(reloaded.digestsEnabled)
            XCTAssertFalse(reloaded.smartRepliesEnabled)
            XCTAssertFalse(reloaded.tier1EnhancementEnabled)
            XCTAssertTrue(reloaded.optedOutThreadKeys.contains("im_private"))
        }
    }

    @MainActor
    func testRetainedThreadSummarizesAtThresholdFive() async {
        let defaults = makeSuiteDefaults("retained")
        let controller = ChatIntelligenceController(
            engine: DeterministicChatIntelligenceEngine(),
            defaults: defaults
        )
        let four = (1 ... 4).map { makeMessage(id: Int64($0), text: "Line \($0)") }
        XCTAssertFalse(controller.summarizeRetainedThread(threadTitle: "Retained", messages: four))

        let five = (1 ... 5).map { makeMessage(id: Int64($0), text: "Where are you \($0)?") }
        XCTAssertTrue(controller.summarizeRetainedThread(threadTitle: "Retained", messages: five))
        try? await Task.sleep(nanoseconds: 100_000_000)

        if case .ready(let digest, let unreadCount, let expanded)? =
            controller.digestStates[ChatIntelligenceController.retainedThreadKey] {
            XCTAssertEqual(unreadCount, 5)
            XCTAssertTrue(expanded)
            XCTAssertFalse(digest.bullets.isEmpty)
        } else {
            XCTFail("Expected retained thread digest to be ready")
        }
    }

    // MARK: - ChatDirectReplyPolicy Quick Replies

    func testDirectReplyQuickReplyRoundTripAndDispatcherRespectsSendImBlock() {
        let peerId = UUID()
        let target = ChatDirectReplyTarget.privateIm(peerId: peerId, sessionId: nil, peerName: "Alice")
        var userInfo = ChatDirectReplyPolicy.extras(
            target: target,
            notificationId: 2101,
            channelId: ChatDirectReplyPolicy.channelPrivateIm,
            groupKey: ChatDirectReplyPolicy.defaultGroupKey
        )
        let replies = ["On my way!", "Send TP please", "Be there in a min", "Ignored fourth"]
        userInfo[ChatDirectReplyPolicy.extraQuickReplies] = ChatDirectReplyPolicy.encodeQuickReplies(replies)

        let decoded = ChatDirectReplyPolicy.decodeQuickReplies(userInfo[ChatDirectReplyPolicy.extraQuickReplies])
        XCTAssertEqual(decoded, ["On my way!", "Send TP please", "Be there in a min"])

        let actionId = ChatDirectReplyPolicy.quickReplyActionIdentifier(index: 1)
        let request = ChatDirectReplyPolicy.parseQuickReply(userInfo: userInfo, actionIdentifier: actionId)
        XCTAssertEqual(request?.replyText, "Send TP please")

        var blockedNoticeReceived: String?
        let dispatcher = ChatDirectReplyDispatcher(
            isConnected: { true },
            resolvePeerIdForSession: { _ in nil },
            sendPrivateIm: { _, _, _ in XCTFail("Should not send when @sendim=n blocks") },
            sendGroupChat: { _, _ in },
            onReplySent: { _ in XCTFail("Should not succeed when blocked") },
            onReplyDisconnected: { _ in XCTFail("Should not report disconnected when blocked") },
            onReplyUnresolved: { _ in XCTFail("Should not report unresolved") },
            imSendBlockedNotice: { _ in "Blocked by RLVa @sendim=n" },
            onReplyBlocked: { _, notice in blockedNoticeReceived = notice }
        )
        let outcome = dispatcher.dispatch(request)
        if case .blocked(_, let notice) = outcome {
            XCTAssertEqual(notice, "Blocked by RLVa @sendim=n")
        } else {
            XCTFail("Expected .blocked outcome")
        }
        XCTAssertEqual(blockedNoticeReceived, "Blocked by RLVa @sendim=n")
    }
}


final class ChatQuestionPunctuationTests: XCTestCase {
    func testQuestionMarkVariants() {
        // Android aeaafdbe: ASCII, full-width (U+FF1F),
        // and Arabic (U+061F) question marks all count,
        // including after trailing whitespace trimming.
        XCTAssertTrue(ExtractiveChatDigestEngine
            .isQuestion("Are you there?"))
        XCTAssertTrue(ExtractiveChatDigestEngine
            .isQuestion("\u{4F60}\u{597D}\u{5417}\u{FF1F}"))
        XCTAssertTrue(ExtractiveChatDigestEngine
            .isQuestion("\u{0647}\u{0644} \u{0623}\u{0646}\u{062A} \u{0647}\u{0646}\u{0627}\u{061F}  "))
        XCTAssertFalse(ExtractiveChatDigestEngine
            .isQuestion("See you at the landing point."))
        XCTAssertFalse(ExtractiveChatDigestEngine
            .isQuestion("   "))
    }
}
