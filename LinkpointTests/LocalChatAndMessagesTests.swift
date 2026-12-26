import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LocalChatAndMessagesTests: XCTestCase {
    private let sampleCmdLineWords: [String: String] = [
        "gtp": "TELEPORT_POSITION",
        "calc": "CALC",
        "/touch": "TOUCH",
        "/siton": "SIT_ON",
        "/standup": "STAND_UP",
    ]

    private func classify(
        _ line: String,
        luaPrefix: String = "/lua",
        speechRange: LocalChatSpeechRange = .say,
        channel: Int = 0,
        cmdLineEnabled: Bool = true
    ) -> LocalChatPipelineRoute<String> {
        LocalChatPipeline.classify(
            line: line,
            luaPrefix: luaPrefix,
            speechRange: speechRange,
            channel: channel,
            cmdLineEnabled: cmdLineEnabled,
            lookupCommand: { sampleCmdLineWords[$0.lowercased()] }
        )
    }

    // MARK: - Pipeline Precedence & Triggers

    func testEmptyAndWhitespaceLinesReturnEmpty() {
        XCTAssertEqual(classify(""), .empty)
        XCTAssertEqual(classify("   \t\n  "), .empty)
    }

    func testLuaMacroTakesPrecedenceOverChannelAndCmdLine() {
        XCTAssertEqual(classify("/lua print(1)"), .macro)
        XCTAssertEqual(classify("  /lua say('hi')"), .macro)
        // Even on a non-zero channel or with Whisper/Shout selected, /lua wins first.
        XCTAssertEqual(classify("/lua run()", speechRange: .shout, channel: 42), .macro)
        XCTAssertEqual(classify("/lua run()", cmdLineEnabled: false), .macro)
    }

    func testSpeechRangeAndExplicitChannelSelection() {
        XCTAssertEqual(
            classify("hello world", speechRange: .whisper, channel: 0),
            .chat(text: "hello world", chatType: 0, channel: 0)
        )
        XCTAssertEqual(
            classify("hello world", speechRange: .say, channel: 0),
            .chat(text: "hello world", chatType: 1, channel: 0)
        )
        XCTAssertEqual(
            classify("hello world", speechRange: .shout, channel: 0),
            .chat(text: "hello world", chatType: 2, channel: 0)
        )
        XCTAssertEqual(
            classify("hello hud", speechRange: .say, channel: 7),
            .chat(text: "hello hud", chatType: 1, channel: 7)
        )
    }

    func testChatTypeAndChannelTriggers() {
        // /me preserves `/me ...` wire format and respects selected range & channel.
        XCTAssertEqual(
            classify("/me waves", speechRange: .say, channel: 0),
            .chat(text: "/me waves", chatType: 1, channel: 0)
        )
        XCTAssertEqual(
            classify("/ME's lantern glows", speechRange: .whisper, channel: 0),
            .chat(text: "/ME's lantern glows", chatType: 0, channel: 0)
        )
        XCTAssertEqual(classify("/me"), .empty)
        XCTAssertEqual(classify("/me   "), .empty)

        // /whisper, /say, and /shout set wire chatType 0, 1, and 2 and strip the trigger token.
        XCTAssertEqual(
            classify("/whisper secret", speechRange: .shout, channel: 0),
            .chat(text: "secret", chatType: 0, channel: 0)
        )
        XCTAssertEqual(
            classify("/say Hello world", speechRange: .whisper, channel: 0),
            .chat(text: "Hello world", chatType: 1, channel: 0)
        )
        XCTAssertEqual(
            classify("/SAY Normal range", speechRange: .shout, channel: 7),
            .chat(text: "Normal range", chatType: 1, channel: 7)
        )
        XCTAssertEqual(
            classify("/SHOUT over here!", speechRange: .whisper, channel: 0),
            .chat(text: "over here!", chatType: 2, channel: 0)
        )
        XCTAssertEqual(
            classify("/whisper"),
            .usageError(message: "Usage: /whisper <message>")
        )
        XCTAssertEqual(
            classify("/say"),
            .usageError(message: "Usage: /say <message>")
        )
        XCTAssertEqual(
            classify("/say   "),
            .usageError(message: "Usage: /say <message>")
        )
        XCTAssertEqual(
            classify("/shout   "),
            .usageError(message: "Usage: /shout <message>")
        )

        // /<channel> sets explicit channel and strips the channel token.
        XCTAssertEqual(
            classify("/1 open door", speechRange: .say, channel: 0),
            .chat(text: "open door", chatType: 1, channel: 1)
        )
        XCTAssertEqual(
            classify("/-99 dance", speechRange: .whisper, channel: 0),
            .chat(text: "dance", chatType: 0, channel: -99)
        )
        // Bare /<channel> must not fall back to channel 0;
        // it surfaces the usage message instead (s1692).
        XCTAssertEqual(
            classify("/1"),
            .usageError(message: "Enter a message after /1")
        )
        XCTAssertEqual(
            classify("/1   "),
            .usageError(message: "Enter a message after /1")
        )
    }

    func testCmdLineRunsOnlyOnChannelZeroAfterTriggers() {
        // Channel 0 matches CmdLine words, including slash-prefixed words like /touch.
        XCTAssertEqual(
            classify("gtp 128 128 30", speechRange: .say, channel: 0),
            .cmdLineCandidate(command: "TELEPORT_POSITION", text: "gtp 128 128 30", chatType: 1, channel: 0)
        )
        XCTAssertEqual(
            classify("/touch 00000000-0000-0000-0000-000000000000", speechRange: .say, channel: 0),
            .cmdLineCandidate(
                command: "TOUCH",
                text: "/touch 00000000-0000-0000-0000-000000000000",
                chatType: 1,
                channel: 0
            )
        )

        // Non-zero selected channel skips CmdLine.
        XCTAssertEqual(
            classify("gtp 128 128 30", speechRange: .say, channel: 1),
            .chat(text: "gtp 128 128 30", chatType: 1, channel: 1)
        )

        // /<channel> trigger skips CmdLine.
        XCTAssertEqual(
            classify("/1 gtp 128 128 30", speechRange: .say, channel: 0),
            .chat(text: "gtp 128 128 30", chatType: 1, channel: 1)
        )

        // Disabled CmdLine sends as chat.
        XCTAssertEqual(
            classify("calc 2+2", cmdLineEnabled: false),
            .chat(text: "calc 2+2", chatType: 1, channel: 0)
        )
    }

    // MARK: - VoiceOver Coalescer Projection

    func testLocalChatEntryCoalescerSuppressesScrollbackAndAnnouncesNew() {
        let coalescer = ChatAnnouncementCoalescer(throttleMs: 1_500)
        let historyLine = LocalChatEntry(
            id: 1,
            kind: .local,
            fromId: UUID(),
            fromName: "Alice",
            text: "Old scrollback",
            outgoing: false,
            timestampMs: 1_000,
            history: true,
            isMention: false
        )
        // First ingest establishes high-water mark (suppresses scrollback).
        XCTAssertFalse(coalescer.ingest([historyLine.accessibleEntry]))
        XCTAssertNil(coalescer.flush(nowMs: 2_000))

        let liveLine = LocalChatEntry(
            id: 2,
            kind: .local,
            fromId: UUID(),
            fromName: "Bob",
            text: "Hello there",
            outgoing: false,
            timestampMs: 2_500,
            history: false,
            isMention: false
        )
        XCTAssertTrue(coalescer.ingest([historyLine.accessibleEntry, liveLine.accessibleEntry]))
        let spoken = coalescer.flush(nowMs: 3_000)
        XCTAssertNotNil(spoken)
        XCTAssertTrue(spoken?.contains("Bob") == true)
        XCTAssertTrue(spoken?.contains("Hello there") == true)
    }

    // MARK: - 1-on-1 IM Thread Grouping

    func testImThreadBuilderGroupsSortsAndTracksDetachedState() {
        let aliceId = UUID()
        let bobId = UUID()
        let entries: [ImChatEntry] = [
            ImChatEntry(
                id: 1,
                partnerId: aliceId,
                fromId: aliceId,
                fromName: "Alice Resident",
                text: "Hey!",
                outgoing: false,
                timestampMs: 1_000,
                offline: false,
                history: false,
                isMention: false
            ),
            ImChatEntry(
                id: 2,
                partnerId: bobId,
                fromId: bobId,
                fromName: "Bob Resident",
                text: "@You ping",
                outgoing: false,
                timestampMs: 2_000,
                offline: false,
                history: false,
                isMention: true
            ),
            ImChatEntry(
                id: 3,
                partnerId: aliceId,
                fromId: nil,
                fromName: "Me",
                text: "On my way",
                outgoing: true,
                timestampMs: 3_000,
                offline: false,
                history: false,
                isMention: false
            ),
        ]

        let threads = ImThreadBuilder.threads(
            from: entries,
            detachedPartners: [bobId]
        )
        XCTAssertEqual(threads.count, 2)
        // Alice has the newest message (timestamp 3000) so she sorts first,
        // and her display name comes from her incoming line (not outgoing "Me").
        XCTAssertEqual(threads[0].partnerId, aliceId)
        XCTAssertEqual(threads[0].partnerName, "Alice Resident")
        XCTAssertEqual(threads[0].messageCount, 2)
        XCTAssertFalse(threads[0].isDetached)
        XCTAssertFalse(threads[0].hasMention)

        XCTAssertEqual(threads[1].partnerId, bobId)
        XCTAssertEqual(threads[1].partnerName, "Bob Resident")
        XCTAssertEqual(threads[1].messageCount, 1)
        XCTAssertTrue(threads[1].isDetached)
        XCTAssertTrue(threads[1].hasMention)
    }

    // MARK: - Shared Chat Transcript & Composer

    func testChatTranscriptLineConformanceForImAndGroupEntries() {
        let partnerId = UUID()
        let groupId = UUID()
        let senderId = UUID()

        let imEntry = ImChatEntry(
            id: 101,
            partnerId: partnerId,
            fromId: senderId,
            fromName: "Alice Resident",
            text: "Hey @You",
            outgoing: false,
            timestampMs: 1_700_000_000_000,
            offline: false,
            history: false,
            isMention: true
        )
        let groupEntry = GroupChatEntry(
            id: 202,
            groupId: groupId,
            fromId: nil,
            fromName: "Me",
            text: "Hello group",
            outgoing: true,
            timestampMs: 1_700_000_005_000,
            offline: false,
            history: false,
            isMention: false
        )

        func project<Line: ChatTranscriptLine>(_ line: Line) -> (Int64, String, String, Bool, Int64, Bool) {
            (line.id, line.fromName, line.text, line.outgoing, line.timestampMs, line.isMention)
        }

        let imProjected = project(imEntry)
        XCTAssertEqual(imProjected.0, 101)
        XCTAssertEqual(imProjected.1, "Alice Resident")
        XCTAssertEqual(imProjected.2, "Hey @You")
        XCTAssertFalse(imProjected.3)
        XCTAssertEqual(imProjected.4, 1_700_000_000_000)
        XCTAssertTrue(imProjected.5)

        let groupProjected = project(groupEntry)
        XCTAssertEqual(groupProjected.0, 202)
        XCTAssertEqual(groupProjected.1, "Me")
        XCTAssertEqual(groupProjected.2, "Hello group")
        XCTAssertTrue(groupProjected.3)
        XCTAssertEqual(groupProjected.4, 1_700_000_005_000)
        XCTAssertFalse(groupProjected.5)
    }

    func testChatMessageComposerCanSendRejectsWhitespaceOnlyDrafts() {
        XCTAssertFalse(ChatMessageComposerView.canSend(""))
        XCTAssertFalse(ChatMessageComposerView.canSend("   "))
        XCTAssertFalse(ChatMessageComposerView.canSend("\t\n  \r\n"))
        XCTAssertTrue(ChatMessageComposerView.canSend("hi"))
        XCTAssertTrue(ChatMessageComposerView.canSend("  hi  "))
    }

    func testComposerFailureMessagePrefersBlockedNotice() {
        // Session 1477: a `@sendim=n` refusal must not read
        // as a connection failure; without a restriction the
        // caller's fallback wording is unchanged.
        let notice = "Sending IMs is blocked by an RLVa restriction (@sendim)."
        XCTAssertEqual(
            ChatMessageComposerView.resolvedFailureMessage(
                blockedNotice: notice,
                fallback: "Could not send message."
            ),
            notice
        )
        XCTAssertEqual(
            ChatMessageComposerView.resolvedFailureMessage(
                blockedNotice: nil,
                fallback: "Could not send message."
            ),
            "Could not send message."
        )
    }

    // MARK: - Step-4 Gesture Expansion

    func testGestureTriggerExpandsAtStepFourAndReturnsItemId() {
        let waveId = UUID()
        let triggers = [
            LocalChatGestureTrigger(itemId: waveId, trigger: "/wave", replaceWith: "waves hello!"),
        ]
        let route = LocalChatPipeline.classify(
            line: "/WAVE everyone",
            luaPrefix: "/lua",
            speechRange: .say,
            channel: 0,
            cmdLineEnabled: true,
            gestureTriggers: triggers,
            lookupCommand: { sampleCmdLineWords[$0.lowercased()] }
        )
        XCTAssertEqual(
            route,
            .chat(text: "waves hello! everyone", chatType: 1, channel: 0, matchedGestureItemId: waveId)
        )
    }

    func testGestureExpansionFeedsExpandedTextIntoStepFiveCmdLine() {
        let tpGestureId = UUID()
        let triggers = [
            LocalChatGestureTrigger(itemId: tpGestureId, trigger: "gohome", replaceWith: "gtp 128 128 30"),
        ]
        let route = LocalChatPipeline.classify(
            line: "gohome",
            luaPrefix: "/lua",
            speechRange: .say,
            channel: 0,
            cmdLineEnabled: true,
            gestureTriggers: triggers,
            lookupCommand: { sampleCmdLineWords[$0.lowercased()] }
        )
        XCTAssertEqual(
            route,
            .cmdLineCandidate(
                command: "TELEPORT_POSITION",
                text: "gtp 128 128 30",
                chatType: 1,
                channel: 0,
                matchedGestureItemId: tpGestureId
            )
        )

        // Non-zero channel expands gesture text but never triggers CmdLine.
        let nonZeroRoute = LocalChatPipeline.classify(
            line: "gohome",
            luaPrefix: "/lua",
            speechRange: .say,
            channel: 5,
            cmdLineEnabled: true,
            gestureTriggers: triggers,
            lookupCommand: { sampleCmdLineWords[$0.lowercased()] }
        )
        XCTAssertEqual(
            nonZeroRoute,
            .chat(text: "gtp 128 128 30", chatType: 1, channel: 5, matchedGestureItemId: tpGestureId)
        )
    }

    func testGestureTriggerNeverOverridesLuaPrefix() {
        let luaGestureId = UUID()
        let triggers = [
            LocalChatGestureTrigger(itemId: luaGestureId, trigger: "/lua", replaceWith: "should not run"),
        ]
        let route = LocalChatPipeline.classify(
            line: "/lua print('hello')",
            luaPrefix: "/lua",
            speechRange: .say,
            channel: 0,
            cmdLineEnabled: true,
            gestureTriggers: triggers,
            lookupCommand: { sampleCmdLineWords[$0.lowercased()] }
        )
        XCTAssertEqual(route, .macro)
    }

    // MARK: - Conference IM Selection & SocialChatStore Persistence

    func testConferenceImSelectionPolicyEnforcesBoundsAndDeduplicates() {
        let selfId = UUID()
        let first = UUID()
        XCTAssertFalse(ConferenceImSelectionPolicy.canStart(participantIds: [first], excluding: selfId))
        XCTAssertFalse(ConferenceImSelectionPolicy.canStart(participantIds: [first, first, selfId], excluding: selfId))

        let many = (0 ..< 25).map { _ in UUID() }
        let normalized = ConferenceImSelectionPolicy.normalizedParticipants(many, excluding: selfId)
        XCTAssertEqual(normalized.count, ConferenceImBounds.maxParticipants)
        XCTAssertTrue(ConferenceImSelectionPolicy.canStart(participantIds: many, excluding: selfId))
        XCTAssertEqual(ConferenceImSelectionPolicy.defaultTitle(forNames: ["Alice", "Bob"]), "Alice, Bob")
        XCTAssertEqual(ConferenceImSelectionPolicy.defaultTitle(forNames: ["Alice", "Bob", "Carol", "Dan"]), "Alice, Bob +2")
    }

    @MainActor
    func testSocialChatStorePersistsTranslateChatAndStartsConference() {
        let suiteName = "linkpoint.tests.chat.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        XCTAssertFalse(store.translateIncomingChat)
        store.setTranslateIncomingChat(true)
        XCTAssertTrue(store.translateIncomingChat)

        let reloaded = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        XCTAssertTrue(reloaded.translateIncomingChat)

        let expectedSessionId = UUID()
        var capturedParticipants: [UUID] = []
        store.onStartConferenceIm = { ids, _ in
            capturedParticipants = ids
            return expectedSessionId
        }
        let friendA = UUID()
        let friendB = UUID()
        XCTAssertNil(store.startConferenceIm(participantIds: [friendA]))
        let created = store.startConferenceIm(participantIds: [friendA, friendB])
        XCTAssertEqual(created, expectedSessionId)
        XCTAssertEqual(capturedParticipants, [friendA, friendB])
        XCTAssertEqual(store.conferenceTarget?.id, expectedSessionId)
        XCTAssertTrue(store.conferenceSessions.contains { $0.id == expectedSessionId })
    }

    @MainActor
    func testSocialChatStoreToggleTranslateIncomingChatPersists() {
        let suiteName = "linkpoint.tests.chat.translate.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        XCTAssertFalse(store.translateIncomingChat)

        store.toggleTranslateIncomingChat()
        XCTAssertTrue(store.translateIncomingChat)
        XCTAssertTrue(SocialChatStore(chatLogStore: nil, muteDefaults: defaults).translateIncomingChat)

        store.toggleTranslateIncomingChat()
        XCTAssertFalse(store.translateIncomingChat)
        XCTAssertFalse(SocialChatStore(chatLogStore: nil, muteDefaults: defaults).translateIncomingChat)
    }

    @MainActor
    func testChatTranscriptViewTranslationGatingAndIdentifiers() {
        XCTAssertTrue(
            ChatTranscriptView<ImChatEntry>.shouldRenderTranslation(
                translateIncoming: true,
                outgoing: false,
                text: "Bonjour tout le monde"
            )
        )
        XCTAssertFalse(
            ChatTranscriptView<ImChatEntry>.shouldRenderTranslation(
                translateIncoming: false,
                outgoing: false,
                text: "Bonjour tout le monde"
            )
        )
        XCTAssertFalse(
            ChatTranscriptView<ImChatEntry>.shouldRenderTranslation(
                translateIncoming: true,
                outgoing: true,
                text: "Bonjour tout le monde"
            )
        )
        XCTAssertFalse(
            ChatTranscriptView<ImChatEntry>.shouldRenderTranslation(
                translateIncoming: true,
                outgoing: false,
                text: ""
            )
        )
        XCTAssertFalse(
            ChatTranscriptView<GroupChatEntry>.shouldRenderTranslation(
                translateIncoming: true,
                outgoing: false,
                text: "   \n\t "
            )
        )

        XCTAssertEqual(
            ChatTranscriptView<ImChatEntry>.translationAccessibilityIdentifier(
                prefix: "im_chat",
                suffix: "inline_translation"
            ),
            "im_chat_inline_translation"
        )
        XCTAssertEqual(
            ChatTranscriptView<GroupChatEntry>.translationAccessibilityIdentifier(
                prefix: "group_chat",
                suffix: "translate_sheet_button"
            ),
            "group_chat_translate_sheet_button"
        )
        XCTAssertEqual(
            ChatTranscriptView<ImChatEntry>.translationAccessibilityIdentifier(
                prefix: nil,
                suffix: "inline_translation"
            ),
            "chat_inline_translation"
        )
        XCTAssertEqual(
            ChatTranscriptView<ImChatEntry>.translationAccessibilityIdentifier(
                prefix: "",
                suffix: "translate_sheet_button"
            ),
            "chat_translate_sheet_button"
        )

        let imTranscript = ChatTranscriptView<ImChatEntry>(
            lines: [],
            emptyMessage: "No messages yet",
            translateIncoming: true,
            translationAccessibilityIdentifierPrefix: "im_chat"
        )
        XCTAssertTrue(imTranscript.translateIncoming)
        XCTAssertEqual(imTranscript.translationAccessibilityIdentifierPrefix, "im_chat")

        let groupTranscript = ChatTranscriptView<GroupChatEntry>(
            lines: [],
            emptyMessage: "No group messages yet"
        )
        XCTAssertFalse(groupTranscript.translateIncoming)
        XCTAssertNil(groupTranscript.translationAccessibilityIdentifierPrefix)
    }

    // MARK: - Shared Local Chat Input History

    func testLocalChatInputHistoryRecordsFiltersDuplicatesAndEvictsOldestAtFifty() {
        var history = LocalChatInputHistory()
        XCTAssertTrue(history.isEmpty)
        XCTAssertEqual(history.recentLines, [])
        XCTAssertNil(history.stepUp(currentDraft: "draft"))
        XCTAssertNil(history.stepDown())

        history.record("")
        history.record("   \t\n  ")
        XCTAssertTrue(history.isEmpty)

        history.record("hello")
        history.record("hello")
        history.record("  hello  ")
        XCTAssertEqual(history.entries, ["hello"])

        // Non-consecutive duplicates are preserved.
        history.record("/1 dance")
        history.record("hello")
        XCTAssertEqual(history.entries, ["hello", "/1 dance", "hello"])
        XCTAssertEqual(history.recentLines, ["hello", "/1 dance", "hello"])

        // Exceed 50-line default capacity and verify FIFO eviction.
        history.clear()
        for index in 1 ... 55 {
            history.record("line \(index)")
        }
        XCTAssertEqual(history.count, 50)
        XCTAssertEqual(history.entries.first, "line 6")
        XCTAssertEqual(history.entries.last, "line 55")
        XCTAssertEqual(history.recentLines.first, "line 55")
        XCTAssertEqual(history.recentLines.last, "line 6")
    }

    func testLocalChatInputHistoryStepUpDownStashesAndRestoresDraft() {
        var history = LocalChatInputHistory()
        history.record("first")
        history.record("second")
        history.record("third")

        XCTAssertTrue(history.canStepUp)
        XCTAssertFalse(history.canStepDown)
        XCTAssertFalse(history.isNavigating)

        XCTAssertEqual(history.stepUp(currentDraft: "in progress"), "third")
        XCTAssertTrue(history.isNavigating)
        XCTAssertTrue(history.canStepDown)
        XCTAssertEqual(history.stepUp(currentDraft: "ignored while navigating"), "second")
        XCTAssertEqual(history.stepUp(currentDraft: "ignored"), "first")
        XCTAssertFalse(history.canStepUp)
        XCTAssertNil(history.stepUp(currentDraft: "ignored"))

        XCTAssertEqual(history.stepDown(), "second")
        XCTAssertEqual(history.stepDown(), "third")
        XCTAssertEqual(history.stepDown(), "in progress")
        XCTAssertFalse(history.isNavigating)
        XCTAssertFalse(history.canStepDown)
        XCTAssertNil(history.stepDown())
    }

    func testLocalChatInputHistoryManualEditResetsNavigationCursor() {
        var history = LocalChatInputHistory()
        history.record("alpha")
        history.record("beta")

        XCTAssertEqual(history.stepUp(currentDraft: "original"), "beta")
        XCTAssertEqual(history.stepUp(currentDraft: "ignored"), "alpha")
        XCTAssertTrue(history.isNavigating)

        history.noteManualEdit()
        XCTAssertFalse(history.isNavigating)
        XCTAssertFalse(history.canStepDown)

        // Next Up press starts from the newest entry and stashes the edited text.
        XCTAssertEqual(history.stepUp(currentDraft: "alpha edited"), "beta")
        XCTAssertEqual(history.stepDown(), "alpha edited")
    }

    @MainActor
    func testSocialChatStoreClearsSharedLocalChatInputHistoryOnLogout() {
        let suiteName = "linkpoint.tests.chat.history.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        store.localChatInputHistory.record("hello from world bar")
        store.localChatInputHistory.record("/1 dance")
        XCTAssertEqual(store.localChatInputHistory.recentLines, ["/1 dance", "hello from world bar"])

        store.resetForLogout()
        XCTAssertTrue(store.localChatInputHistory.isEmpty)
        XCTAssertEqual(store.localChatInputHistory.recentLines, [])
        XCTAssertNil(store.localChatInputHistory.stepUp(currentDraft: "after logout"))
    }
}

final class WorldChatChannelLabelPolicyTests: XCTestCase {
    func testActiveChannel() {
        XCTAssertEqual(
            WorldChatChannelLabelPolicy.activeChannel(
                raw: "/1 dance"
            ), 1
        )
        XCTAssertEqual(
            WorldChatChannelLabelPolicy.activeChannel(
                raw: "  /-42 reset"
            ), -42
        )
        XCTAssertEqual(
            WorldChatChannelLabelPolicy.activeChannel(
                raw: "hello"
            ), 0
        )
        XCTAssertEqual(
            WorldChatChannelLabelPolicy.activeChannel(
                raw: "/shout hi"
            ), 0
        )
        XCTAssertEqual(
            WorldChatChannelLabelPolicy.activeChannel(
                raw: "/"
            ), 0
        )
    }

    func testChannelLabelAndDescriptionEnglish() {
        let labels = WorldChatChannelLabels.english
        XCTAssertEqual(
            WorldChatChannelLabelPolicy.channelLabel(
                raw: "/7 hi", labels: labels
            ), "Ch 7"
        )
        XCTAssertEqual(
            WorldChatChannelLabelPolicy.channelLabel(
                raw: "hi", labels: labels
            ), "Ch 0"
        )
        XCTAssertEqual(
            WorldChatChannelLabelPolicy.inputDescription(
                raw: "/7 hi", range: .say, labels: labels
            ),
            "Local chat message on channel 7 (Say)"
        )
        XCTAssertEqual(
            WorldChatChannelLabelPolicy.inputDescription(
                raw: "/shout hi", range: .say, labels: labels
            ),
            "Local chat message on channel 0 (Shout)"
        )
        XCTAssertEqual(
            WorldChatChannelLabelPolicy.inputDescription(
                raw: "/7 hi", range: .whisper, labels: labels
            ),
            "Local chat message on channel 7 (Whisper)"
        )
    }

    func testResolveDegradesPerField() {
        let labels = WorldChatChannelLabels.resolve {
            switch $0.rawValue {
            case "world_chat_channel_label":
                return "Kanal %1$lld"
            default:
                return "broken %3$@"
            }
        }
        XCTAssertEqual(labels.channelTemplate, "Kanal %1$lld")
        XCTAssertEqual(
            labels.inputDescriptionTemplate,
            WorldChatChannelLabels.english
                .inputDescriptionTemplate
        )
        let rawKey = WorldChatChannelLabels.resolve {
            $0.rawValue
        }
        XCTAssertEqual(
            rawKey.channelTemplate,
            WorldChatChannelLabels.english.channelTemplate
        )
    }
}

final class SlashCommandUsageLabelsTests: XCTestCase {
    func testEnglishDispatch() {
        let labels = SlashCommandUsageLabels.english
        XCTAssertEqual(
            labels.errorMessage(
                token: "gth", prefix: "/", trimmed: "/gth"
            ),
            "Usage: /gth <altitude>"
        )
        XCTAssertEqual(
            labels.errorMessage(
                token: "gtp", prefix: "", trimmed: "gtp 1"
            ),
            "Usage: gtp <x> <y> [z]"
        )
        XCTAssertEqual(
            labels.errorMessage(
                token: "teleport", prefix: "/",
                trimmed: "/teleport"
            ),
            "Usage: /tp x y [z] or /tp Region/x/y/z"
        )
        XCTAssertEqual(
            labels.errorMessage(
                token: "shout", prefix: "/", trimmed: "/shout"
            ),
            "Usage: /shout <message>"
        )
        XCTAssertEqual(
            labels.errorMessage(
                token: "7", prefix: "/", trimmed: "/7"
            ),
            "Enter a message after /7"
        )
        XCTAssertEqual(
            labels.errorMessage(
                token: "bogus", prefix: "/",
                trimmed: "/bogus x"
            ),
            "Invalid slash command: /bogus x"
        )
        XCTAssertEqual(
            labels.errorMessage(
                token: "calc", prefix: "/", trimmed: "/calc 1+",
                calcDetail: "bad token"
            ),
            "Invalid expression: bad token"
        )
        XCTAssertEqual(
            labels.errorMessage(
                token: "calc", prefix: "/", trimmed: "/calc"
            ),
            "Usage: /calc <expression>"
        )
    }

    func testResolveDegradesPerField() {
        let labels = SlashCommandUsageLabels.resolve {
            switch $0.rawValue {
            case "world_chat_error_usage_gth":
                return "Verwendung: %1$@gth <Hoehe>"
            case "world_chat_error_usage_tp":
                return "broken %1$@"
            default:
                return $0.rawValue
            }
        }
        XCTAssertEqual(
            labels.usageGth, "Verwendung: %1$@gth <Hoehe>"
        )
        XCTAssertEqual(
            labels.usageTp,
            SlashCommandUsageLabels.english.usageTp
        )
        XCTAssertEqual(
            labels.usageFlr,
            SlashCommandUsageLabels.english.usageFlr
        )
    }
}

final class GesturesEnabledChatTriggerTests: XCTestCase {
    private func route(
        _ line: String, enabled: Bool
    ) -> LocalChatPipelineRoute<String> {
        let triggers = [LocalChatGestureTrigger(
            itemId: UUID(), trigger: "/wave",
            replaceWith: "waves hello!"
        )]
        return LocalChatPipeline.classify(
            line: line, luaPrefix: "/lua",
            speechRange: .say, channel: 0,
            cmdLineEnabled: true,
            gestureTriggers: triggers,
            gesturesEnabled: enabled,
            lookupCommand: { _ in nil }
        )
    }

    func testDisabledGesturesDoNotExpandTrigger() {
        XCTAssertEqual(
            route("/wave everyone", enabled: false),
            .chat(text: "/wave everyone", chatType: 1,
                  channel: 0, matchedGestureItemId: nil)
        )
    }

    func testEnabledGesturesStillExpandTrigger() {
        guard case .chat(let text, _, _, let matched) =
            route("/wave everyone", enabled: true)
        else { return XCTFail("expected chat route") }
        XCTAssertEqual(text, "waves hello! everyone")
        XCTAssertNotNil(matched)
    }

    func testDisabledGesturesKeepChatTypeTrigger() {
        XCTAssertEqual(
            route("/shout /wave", enabled: false),
            .chat(text: "/wave", chatType: 2,
                  channel: 0, matchedGestureItemId: nil)
        )
    }
}

final class SlashBareTriggerUsagePolicyTests: XCTestCase {
    private func message(_ line: String) -> String? {
        SlashBareTriggerUsagePolicy.message(
            forTrimmedLine: line,
            labels: .english
        )
    }

    func testBareSpeechTriggersRenderUsage() {
        XCTAssertEqual(message("/shout"), "Usage: /shout <message>")
        XCTAssertEqual(
            message("/whisper"), "Usage: /whisper <message>"
        )
        XCTAssertEqual(message("/say"), "Usage: /say <message>")
        XCTAssertEqual(
            message("/SHOUT"), "Usage: /shout <message>"
        )
        XCTAssertEqual(
            message("/shout   "), "Usage: /shout <message>"
        )
    }

    func testBareChannelRendersUsage() {
        XCTAssertEqual(
            message("/7"), "Enter a message after /7"
        )
        XCTAssertEqual(
            message("/-3"), "Enter a message after /-3"
        )
        XCTAssertEqual(
            message("/0"), "Enter a message after /0"
        )
    }

    func testNonBareLinesStaySilent() {
        XCTAssertNil(message(""))
        XCTAssertNil(message("hello"))
        XCTAssertNil(message("/me"))
        XCTAssertNil(message("/shout hello"))
        XCTAssertNil(message("/7 hello"))
        XCTAssertNil(message("/touch"))
        XCTAssertNil(message("/"))
        XCTAssertNil(message("/7x"))
    }
}

final class ChatChromeOverflowPolicyTests: XCTestCase {
    func testLocalWithTranslationHasLogsAndTranslate() {
        XCTAssertEqual(
            ChatChromeOverflowPolicy.overflowItems(
                segment: .local, translationAvailable: true
            ),
            [.logs, .translate]
        )
    }

    func testLocalWithoutTranslationHasLogsOnly() {
        XCTAssertEqual(
            ChatChromeOverflowPolicy.overflowItems(
                segment: .local, translationAvailable: false
            ),
            [.logs]
        )
    }

    func testMessagesAndGroupsHaveLogsOnly() {
        for segment in [ChatScreenSegment.messages, .groups] {
            XCTAssertEqual(
                ChatChromeOverflowPolicy.overflowItems(
                    segment: segment,
                    translationAvailable: true
                ),
                [.logs]
            )
        }
    }
}

final class CalcExpressionErrorKindTests: XCTestCase {
    func testEnglishCalcDetailsByteIdentical() {
        let labels = SlashCommandUsageLabels.english
        XCTAssertEqual(
            labels.calcDetail(kind: .divisionByZero),
            "Division by zero"
        )
        XCTAssertEqual(
            labels.calcDetail(kind: .expectedNumber),
            "Expected a number"
        )
        XCTAssertEqual(
            labels.calcDetail(
                kind: .expressionTooDeeplyNested
            ),
            "Expression is too deeply nested"
        )
        XCTAssertEqual(
            labels.calcDetail(kind: .invalidNumber),
            "Invalid number"
        )
        XCTAssertEqual(
            labels.calcDetail(
                kind: .missingClosingParenthesis
            ),
            "Missing closing parenthesis"
        )
        XCTAssertEqual(
            labels.calcDetail(kind: .resultNotFinite),
            "Result is not finite"
        )
        XCTAssertEqual(
            labels.calcDetail(
                kind: .unexpectedCharacter, character: "&"
            ),
            "Unexpected character '&'"
        )
        XCTAssertEqual(
            labels.calcDetail(kind: .unexpectedEnd),
            "Unexpected end of expression"
        )
        XCTAssertEqual(
            CalcExpressionErrorKind.allCases.count, 8
        )
    }

    func testCalcErrorMessageWrapsLocalizedDetail() {
        let labels = SlashCommandUsageLabels.resolve {
            switch $0.rawValue {
            case "world_chat_error_invalid_expression":
                return "Ungueltiger Ausdruck: %1$@"
            case "world_chat_error_calc_division_by_zero":
                return "Division durch null"
            case "world_chat_error_calc_unexpected_character":
                return "Unerwartetes Zeichen '%1$@'"
            default:
                return $0.rawValue
            }
        }
        XCTAssertEqual(
            labels.calcErrorMessage(kind: .divisionByZero),
            "Ungueltiger Ausdruck: Division durch null"
        )
        XCTAssertEqual(
            labels.calcDetail(
                kind: .unexpectedCharacter, character: "#"
            ),
            "Unerwartetes Zeichen '#'"
        )
        XCTAssertEqual(
            labels.calcDetail(kind: .invalidNumber),
            "Invalid number"
        )
    }

    func testCalcTypedKeysRegistered() {
        XCTAssertEqual(
            L10n.World.chatErrorCalcDivisionByZero.rawValue,
            "world_chat_error_calc_division_by_zero"
        )
        XCTAssertTrue(L10n.World.allKeys.contains(
            L10n.World.chatErrorCalcUnexpectedEnd
        ))
    }
}

final class ChatTypingToggleLabelsTests: XCTestCase {
    func testEnglishTitlesAndDefaults() {
        let e = ChatTypingToggleLabels.english
        XCTAssertEqual(e.playAnimationTitle,
                       "Play typing animation")
        XCTAssertEqual(e.sendLocalTitle,
                       "Send local chat typing status")
        XCTAssertEqual(e.sendImTitle,
                       "Send IM typing notifications")
        XCTAssertTrue(
            ChatTypingToggleLabels.defaultPlayAnimation
        )
        XCTAssertTrue(
            ChatTypingToggleLabels.defaultSendLocal
        )
        XCTAssertTrue(ChatTypingToggleLabels.defaultSendIm)
    }

    func testSummarySelection() {
        let e = ChatTypingToggleLabels.english
        XCTAssertEqual(e.playAnimationSummary(on: true),
                       e.playAnimationSummaryOn)
        XCTAssertEqual(e.playAnimationSummary(on: false),
                       e.playAnimationSummaryOff)
        XCTAssertNotEqual(e.sendLocalSummary(on: true),
                          e.sendLocalSummary(on: false))
        XCTAssertNotEqual(e.sendImSummary(on: true),
                          e.sendImSummary(on: false))
    }

    func testResolveUsesLocalizedValues() {
        let labels = ChatTypingToggleLabels.resolve {
            $0 == L10n.Settings
                .chatPlayTypingAnimationTitle
                ? "Tipp-Animation abspielen" : "x"
        }
        XCTAssertEqual(labels.playAnimationTitle,
                       "Tipp-Animation abspielen")
        XCTAssertEqual(labels.sendLocalTitle, "x")
    }

    func testResolveDegradesPerFieldToEnglish() {
        for bad in ["", "  ",
                    "settings.chat_play_typing_animation_title",
                    "settings_chat_play_typing_animation_title",
                    "Play %1$@ animation",
                    "Play {name} animation",
                    "Play animation\u{0007}"] {
            let labels = ChatTypingToggleLabels
                .resolve { _ in bad }
            XCTAssertEqual(
                labels.playAnimationTitle,
                ChatTypingToggleLabels.english
                    .playAnimationTitle
            )
        }
    }
}

final class ChatTypingPreferencePolicyTests: XCTestCase {
    func testDefaultsAllOnAndKeysVerbatim() {
        let prefs = ChatTypingPreferences()
        XCTAssertTrue(prefs.playAnimation)
        XCTAssertTrue(prefs.sendLocal)
        XCTAssertTrue(prefs.sendIm)
        XCTAssertEqual(
            ChatTypingPreferences.Key.playAnimation,
            "play_typing_animation"
        )
        XCTAssertEqual(
            ChatTypingPreferences.Key.sendLocal,
            "send_local_typing_indicators"
        )
        XCTAssertEqual(
            ChatTypingPreferences.Key.sendIm,
            "send_im_typing_indicators"
        )
    }

    func testStoredRoundTripAndMissingKeysDefaultOn() {
        let stored = ChatTypingPreferences(
            stored: ["send_im_typing_indicators": false]
        )
        XCTAssertTrue(stored.playAnimation)
        XCTAssertTrue(stored.sendLocal)
        XCTAssertFalse(stored.sendIm)
        XCTAssertEqual(
            ChatTypingPreferences(stored: stored.storedValues),
            stored
        )
        XCTAssertEqual(
            ChatTypingPreferences(stored: ["unrelated": false]),
            ChatTypingPreferences()
        )
    }

    func testStartGatedPerChannelStopNeverGated() {
        var prefs = ChatTypingPreferences()
        prefs.sendLocal = false
        XCTAssertFalse(ChatTypingPreferencePolicy.shouldSendTyping(
            channel: .localChat, isTyping: true, preferences: prefs
        ))
        XCTAssertTrue(ChatTypingPreferencePolicy.shouldSendTyping(
            channel: .localChat, isTyping: false, preferences: prefs
        ))
        XCTAssertTrue(ChatTypingPreferencePolicy.shouldSendTyping(
            channel: .instantMessage, isTyping: true, preferences: prefs
        ))
        prefs.sendIm = false
        XCTAssertFalse(ChatTypingPreferencePolicy.shouldSendTyping(
            channel: .instantMessage, isTyping: true, preferences: prefs
        ))
        XCTAssertTrue(ChatTypingPreferencePolicy.shouldSendTyping(
            channel: .instantMessage, isTyping: false, preferences: prefs
        ))
    }

    func testAnimationGatedByToggleAndLocalTyping() {
        var prefs = ChatTypingPreferences()
        XCTAssertTrue(ChatTypingPreferencePolicy.shouldPlayAnimation(
            isTypingLocally: true, preferences: prefs
        ))
        XCTAssertFalse(ChatTypingPreferencePolicy.shouldPlayAnimation(
            isTypingLocally: false, preferences: prefs
        ))
        prefs.playAnimation = false
        XCTAssertFalse(ChatTypingPreferencePolicy.shouldPlayAnimation(
            isTypingLocally: true, preferences: prefs
        ))
    }

    func testDisableMidTypingOwesStopsEnableOwesNothing() {
        let on = ChatTypingPreferences()
        var off = on
        off.sendLocal = false
        off.sendIm = false
        off.playAnimation = false
        XCTAssertEqual(
            ChatTypingPreferencePolicy.transitionActions(
                from: on, to: off,
                activeChannels: [.localChat, .instantMessage],
                animationPlaying: true
            ),
            [.sendStop(.localChat), .sendStop(.instantMessage),
             .stopAnimation]
        )
        XCTAssertEqual(
            ChatTypingPreferencePolicy.transitionActions(
                from: on, to: off,
                activeChannels: [], animationPlaying: false
            ),
            []
        )
        XCTAssertEqual(
            ChatTypingPreferencePolicy.transitionActions(
                from: off, to: on,
                activeChannels: [.localChat], animationPlaying: true
            ),
            []
        )
        XCTAssertEqual(
            ChatTypingPreferencePolicy.transitionActions(
                from: on, to: on,
                activeChannels: [.localChat], animationPlaying: true
            ),
            []
        )
    }
}

final class LocalTypingProducerPolicyTests: XCTestCase {
    private let anim = UUID(
        uuidString: "11111111-2222-3333-4444-555555555555"
    )!

    private func typing(
        _ state: inout LocalTypingProducerState,
        _ on: Bool,
        prefs: ChatTypingPreferences = ChatTypingPreferences(),
        connected: Bool = true,
        canSendChat: Bool = true
    ) -> [LocalTypingProducerAction] {
        state.setTyping(
            on, preferences: prefs, connected: connected,
            canSendChat: canSendChat, animationId: anim
        )
    }

    func testStartFiresBothGatesOnceAndDedupes() {
        var state = LocalTypingProducerState()
        XCTAssertEqual(
            typing(&state, true),
            [.sendLocalStart, .startAnimation(anim)]
        )
        XCTAssertEqual(typing(&state, true), [])
        XCTAssertTrue(state.isActive)
    }

    func testGatesAreIndependent() {
        var noLocal = LocalTypingProducerState()
        var prefs = ChatTypingPreferences()
        prefs.sendLocal = false
        XCTAssertEqual(
            typing(&noLocal, true, prefs: prefs),
            [.startAnimation(anim)]
        )
        var noAnim = LocalTypingProducerState()
        prefs = ChatTypingPreferences()
        prefs.playAnimation = false
        XCTAssertEqual(
            typing(&noAnim, true, prefs: prefs),
            [.sendLocalStart]
        )
    }

    func testStopOnlyForStartedState() {
        var state = LocalTypingProducerState()
        XCTAssertEqual(typing(&state, false), [])
        _ = typing(&state, true)
        XCTAssertEqual(
            typing(&state, false),
            [.sendLocalStop, .stopAnimation(anim)]
        )
        XCTAssertEqual(typing(&state, false), [])
        XCTAssertFalse(state.isActive)
    }

    func testOfflineStartNotMarkedSentAndRetries() {
        var state = LocalTypingProducerState()
        XCTAssertEqual(
            typing(&state, true, connected: false), []
        )
        XCTAssertFalse(state.localIndicatorSent)
        XCTAssertEqual(
            typing(&state, true),
            [.sendLocalStart, .startAnimation(anim)]
        )
    }

    func testBlockedStopStaysOwedAndFlushes() {
        var state = LocalTypingProducerState()
        _ = typing(&state, true)
        XCTAssertEqual(
            typing(&state, false, canSendChat: false),
            [.stopAnimation(anim)]
        )
        XCTAssertTrue(state.localStopOwed)
        XCTAssertEqual(
            typing(&state, true),
            [.sendLocalStop, .sendLocalStart,
             .startAnimation(anim)]
        )
        XCTAssertFalse(state.localStopOwed)
    }

    func testDisableMidTypingOwesMatchingStopsOnly() {
        var state = LocalTypingProducerState()
        _ = typing(&state, true)
        var off = ChatTypingPreferences()
        off.sendLocal = false
        XCTAssertEqual(
            state.preferencesChanged(
                from: ChatTypingPreferences(), to: off,
                connected: true, canSendChat: true
            ),
            [.sendLocalStop]
        )
        XCTAssertEqual(state.activeAnimationId, anim)
        var bothOff = off
        bothOff.playAnimation = false
        XCTAssertEqual(
            state.preferencesChanged(
                from: off, to: bothOff,
                connected: true, canSendChat: true
            ),
            [.stopAnimation(anim)]
        )
    }

    func testDisconnectDropsStateWithoutActions() {
        var state = LocalTypingProducerState()
        _ = typing(&state, true)
        _ = typing(&state, false, canSendChat: false)
        state.disconnect()
        XCTAssertFalse(state.isActive)
        XCTAssertFalse(state.localStopOwed)
        XCTAssertEqual(typing(&state, false), [])
    }
}

final class LocalTypingProducerCallerTests: XCTestCase {
    @MainActor
    func testComposerEdgesDispatchStartAndStopOnce() {
        let suiteName = "linkpoint.tests.typing.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = SocialChatStore(
            chatLogStore: nil, muteDefaults: defaults
        )
        var local: [Bool] = []
        var anim: [(UUID, Bool)] = []
        store.onSendLocalTyping = { local.append($0) }
        store.onTypingAnimation = { anim.append(($0, $1)) }
        store.localTypingGateProvider = {
            (connected: true, canSendChat: true)
        }
        store.setLocalChatTyping(true)
        store.setLocalChatTyping(true)
        XCTAssertEqual(local, [true])
        XCTAssertEqual(anim.count, 1)
        XCTAssertEqual(
            anim.first?.0, LocalTypingWire.defaultAnimationId
        )
        XCTAssertEqual(anim.first?.1, true)
        store.setLocalChatTyping(false)
        store.setLocalChatTyping(false)
        XCTAssertEqual(local, [true, false])
        XCTAssertEqual(anim.count, 2)
        XCTAssertEqual(anim.last?.1, false)
    }

    @MainActor
    func testOfflineStartRetriesAndDisableMidTypingStops() {
        let suiteName = "linkpoint.tests.typing.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = SocialChatStore(
            chatLogStore: nil, muteDefaults: defaults
        )
        var local: [Bool] = []
        var anim: [Bool] = []
        var connected = false
        store.onSendLocalTyping = { local.append($0) }
        store.onTypingAnimation = { anim.append($1) }
        store.localTypingGateProvider = {
            (connected: connected, canSendChat: true)
        }
        store.setLocalChatTyping(true)
        XCTAssertTrue(local.isEmpty)
        XCTAssertTrue(anim.isEmpty)
        connected = true
        store.setLocalChatTyping(true)
        XCTAssertEqual(local, [true])
        XCTAssertEqual(anim, [true])
        var prefs = store.chatTypingPreferences
        prefs.sendLocal = false
        prefs.playAnimation = false
        store.setChatTypingPreferences(prefs)
        XCTAssertEqual(local, [true, false])
        XCTAssertEqual(anim, [true, false])
        store.setLocalChatTyping(false)
        XCTAssertEqual(local.count, 2)
        XCTAssertEqual(anim.count, 2)
    }

    func testWireConstantsMatchAndroid() {
        XCTAssertEqual(LocalTypingWire.startChatType, 4)
        XCTAssertEqual(LocalTypingWire.stopChatType, 5)
        XCTAssertEqual(
            LocalTypingWire.defaultAnimationId.uuidString
                .lowercased(),
            "c541c47f-e0c0-058b-ad1a-d6ae3a4584d9"
        )
    }
}

// s2020: ChatOutboundPipeline OOC-per-packet port
// (Android 3050e14e + b3c9f077, test numbers verbatim).
final class ChatOutboundPipelineTests: XCTestCase {
    func testEveryLongOocPacketIndependentlyBracketed() {
        let payload = Array(
            repeating: "café\u{6F22}\u{5B57}\u{1F389}",
            count: 24
        ).joined(separator: " ")
        for style in OocBracketStyle.allCases {
            let options = ChatOutboundOptions(
                maxUtf8Bytes: 48,
                wrapOutgoingOoc: true,
                oocBracketStyle: style)
            let packets = ChatOutboundPipeline
                .prepareOutbound(payload, options: options)
            XCTAssertGreaterThan(packets.count, 1)
            XCTAssertTrue(packets.allSatisfy {
                ChatOutboundPipeline
                    .isWrappedInOocBrackets($0)
            })
            XCTAssertTrue(packets.allSatisfy {
                $0.hasPrefix(style.open)
                    && $0.hasSuffix(style.close)
            })
            XCTAssertTrue(packets.allSatisfy {
                $0.utf8.count <= 48
            })
            XCTAssertEqual(
                payload,
                packets.map {
                    String($0.dropFirst(2).dropLast(2))
                        .trimmingCharacters(
                            in: .whitespacesAndNewlines)
                }.joined(separator: " "))
            let wrapped =
                "\(style.open) \(payload) \(style.close)"
            var manual = options
            manual.wrapOutgoingOoc = false
            XCTAssertEqual(
                packets,
                ChatOutboundPipeline.prepareOutbound(
                    wrapped, options: manual))
            XCTAssertEqual(
                ChatOutboundPipeline.splitAtUtf8Limit(
                    wrapped, maxUtf8Bytes: 48),
                ChatOutboundPipeline.prepareOutbound(
                    wrapped, channel: 9, options: options))
        }
    }

    func testImpossibleOocLimitFailsClosed() {
        for limit in 4...7 {
            let options = ChatOutboundOptions(
                maxUtf8Bytes: limit, wrapOutgoingOoc: true)
            XCTAssertTrue(ChatOutboundPipeline
                .prepareOutbound(
                    "private OOC", options: options).isEmpty)
            var manual = options
            manual.wrapOutgoingOoc = false
            XCTAssertTrue(ChatOutboundPipeline
                .prepareOutbound(
                    "(( manually wrapped ))",
                    options: manual).isEmpty)
            XCTAssertEqual(
                ChatOutboundPipeline.splitAtUtf8Limit(
                    "(( script payload ))",
                    maxUtf8Bytes: limit),
                ChatOutboundPipeline.prepareOutbound(
                    "(( script payload ))",
                    channel: 9, options: options))
        }
    }

    func testSplitBasics2020() {
        XCTAssertEqual(
            ChatOutboundPipeline.splitForTransmission(""),
            [])
        XCTAssertEqual(
            ChatOutboundPipeline.splitForTransmission(
                "(( short ))"),
            ["(( short ))"])
        var noSplit = ChatOutboundOptions(
            maxUtf8Bytes: 4)
        noSplit.autoSplitLongMessages = false
        XCTAssertEqual(
            ChatOutboundPipeline.splitForTransmission(
                "(( a longer ooc line ))",
                options: noSplit),
            ["(( a longer ooc line ))"])
        XCTAssertEqual(
            ChatOutboundPipeline.applyExplicitOocWrap(
                "/me waves"),
            "/me waves")
        XCTAssertEqual(
            ChatOutboundPipeline.applyExplicitOocWrap(
                "hello", style: .doubleBracket),
            "[[ hello ]]")
    }

    func testTranscriptLayoutChrome1114() {
        // Android b9c158fd vectors verbatim.
        XCTAssertEqual(
            TranscriptLayoutPolicy.layoutItemCount(
                messageCount: 5, extraLayoutItems: 0), 5)
        XCTAssertEqual(
            TranscriptLayoutPolicy.layoutItemCount(
                messageCount: 5, extraLayoutItems: 1), 6)
        XCTAssertEqual(
            TranscriptLayoutPolicy.layoutItemCount(
                messageCount: 5, extraLayoutItems: 2), 7)
        // lastHandledItemCount 6 with header+footer chrome.
        XCTAssertEqual(
            TranscriptLayoutPolicy.layoutItemCount(
                messageCount: 6, extraLayoutItems: 2), 8)
        XCTAssertEqual(
            TranscriptLayoutPolicy.extraLayoutItems(
                hasHeader: true, hasFooter: true), 2)
        XCTAssertEqual(
            TranscriptLayoutPolicy.extraLayoutItems(
                hasHeader: true, hasFooter: false), 1)
        XCTAssertEqual(
            TranscriptLayoutPolicy.extraLayoutItems(
                hasHeader: false, hasFooter: false), 0)
        // Search target shifts by leading chrome only.
        XCTAssertEqual(
            TranscriptLayoutPolicy.layoutIndex(
                messageIndex: 0, leadingLayoutItems: 1), 1)
        XCTAssertEqual(
            TranscriptLayoutPolicy.layoutIndex(
                messageIndex: 4, leadingLayoutItems: 1), 5)
        XCTAssertEqual(
            TranscriptLayoutPolicy.layoutIndex(
                messageIndex: 4, leadingLayoutItems: 0), 4)
        // Jump-to-bottom lands on the footer row when present.
        XCTAssertEqual(
            TranscriptLayoutPolicy.lastLayoutIndex(
                messageCount: 5, extraLayoutItems: 2), 6)
        XCTAssertEqual(
            TranscriptLayoutPolicy.lastLayoutIndex(
                messageCount: 5, extraLayoutItems: 0), 4)
        XCTAssertNil(
            TranscriptLayoutPolicy.lastLayoutIndex(
                messageCount: 0, extraLayoutItems: 2))
        // Negative inputs clamp like Android coerceAtLeast(0).
        XCTAssertEqual(
            TranscriptLayoutPolicy.layoutItemCount(
                messageCount: -3, extraLayoutItems: -1), 0)
        XCTAssertEqual(
            TranscriptLayoutPolicy.layoutIndex(
                messageIndex: 2, leadingLayoutItems: -1), 2)
    }
}
