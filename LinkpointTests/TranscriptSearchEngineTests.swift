// TranscriptSearchEngineTests.swift — pure-Swift unit tests for inline
// transcript search matching, wrapping navigation state, AttributedString
// highlight composition, RLVa @shownames=n anonymization, channel keys,
// and IM inbox filter predicates.

import Foundation
import SwiftUI
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class TranscriptSearchEngineTests: XCTestCase {
    func testFindCaseInsensitiveRangesLiteralAndNonOverlapping() {
        XCTAssertEqual(
            TranscriptSearchEngine.findCaseInsensitiveRanges(
                in: "Hello hello HELLO",
                query: "hello"
            ),
            [0 ..< 5, 6 ..< 11, 12 ..< 17]
        )

        // Non-overlapping matches: "aaaa" with "aa" -> [0..<2, 2..<4]
        XCTAssertEqual(
            TranscriptSearchEngine.findCaseInsensitiveRanges(
                in: "aaaa",
                query: "aa"
            ),
            [0 ..< 2, 2 ..< 4]
        )

        // Regex metacharacters are matched strictly as literals.
        XCTAssertEqual(
            TranscriptSearchEngine.findCaseInsensitiveRanges(
                in: "Use [a-z]+.*(foo) literally",
                query: "[a-z]+.*(FOO)"
            ),
            [4 ..< 17]
        )

        // Empty or whitespace-only queries produce no ranges.
        XCTAssertTrue(
            TranscriptSearchEngine.findCaseInsensitiveRanges(
                in: "Hello world",
                query: "   \n\t "
            ).isEmpty
        )
    }

    func testComputeTranscriptSearchMatchesOrdersSenderBeforeBody() {
        let items = [
            SearchableTranscriptItem(
                messageIndex: 0,
                messageId: 101,
                senderHeader: "Luna Park",
                displayBody: "Meeting at Luna plaza and luna cafe"
            ),
            SearchableTranscriptItem(
                messageIndex: 1,
                messageId: 102,
                senderHeader: "Kai",
                displayBody: "No match here"
            ),
            SearchableTranscriptItem(
                messageIndex: 2,
                messageId: 103,
                senderHeader: "Nova",
                displayBody: "See you near LUNA"
            ),
        ]

        let matches = TranscriptSearchEngine.computeTranscriptSearchMatches(
            items: items,
            query: "  luna  "
        )
        XCTAssertEqual(matches.count, 4)

        XCTAssertEqual(matches[0].messageId, 101)
        XCTAssertEqual(matches[0].field, .sender)
        XCTAssertEqual(matches[0].occurrenceIndex, 0)
        XCTAssertEqual(matches[0].utf16Range, 0 ..< 4)

        XCTAssertEqual(matches[1].messageId, 101)
        XCTAssertEqual(matches[1].field, .body)
        XCTAssertEqual(matches[1].occurrenceIndex, 0)
        XCTAssertEqual(matches[1].utf16Range, 11 ..< 15)

        XCTAssertEqual(matches[2].messageId, 101)
        XCTAssertEqual(matches[2].field, .body)
        XCTAssertEqual(matches[2].occurrenceIndex, 1)
        XCTAssertEqual(matches[2].utf16Range, 26 ..< 30)

        XCTAssertEqual(matches[3].messageId, 103)
        XCTAssertEqual(matches[3].field, .body)
        XCTAssertEqual(matches[3].occurrenceIndex, 0)
        XCTAssertEqual(matches[3].utf16Range, 13 ..< 17)
    }

    func testTranscriptSearchStateLifecycleAndWrappingNavigation() {
        let items = [
            SearchableTranscriptItem(messageIndex: 0, messageId: 1, senderHeader: "Alice", displayBody: "hello one"),
            SearchableTranscriptItem(messageIndex: 1, messageId: 2, senderHeader: "Bob", displayBody: "hello two"),
            SearchableTranscriptItem(messageIndex: 2, messageId: 3, senderHeader: "Cara", displayBody: "hello three"),
        ]
        let matches = TranscriptSearchEngine.computeTranscriptSearchMatches(items: items, query: "hello")
        XCTAssertEqual(matches.count, 3)

        var state = TranscriptSearchState()
        XCTAssertFalse(state.isOpen)
        XCTAssertEqual(state.formattedCounter(totalMatches: matches.count), "0 / 0")

        state.open()
        XCTAssertTrue(state.isOpen)
        state.updateQuery("hello")
        state.syncMatches(matches)

        // Syncing a new query jumps to the newest match (index 2 -> "3 / 3").
        XCTAssertEqual(state.activeMatchIndex, 2)
        XCTAssertEqual(state.formattedCounter(totalMatches: matches.count), "3 / 3")
        let revAfterSync = state.navigationRevision
        XCTAssertEqual(revAfterSync, 1)

        // Next wraps from last match (2) to first match (0 -> "1 / 3").
        state.nextMatch(totalMatches: matches.count)
        XCTAssertEqual(state.activeMatchIndex, 0)
        XCTAssertEqual(state.formattedCounter(totalMatches: matches.count), "1 / 3")
        XCTAssertEqual(state.navigationRevision, 2)

        // Previous wraps from first match (0) to last match (2 -> "3 / 3").
        state.previousMatch(totalMatches: matches.count)
        XCTAssertEqual(state.activeMatchIndex, 2)
        XCTAssertEqual(state.formattedCounter(totalMatches: matches.count), "3 / 3")
        XCTAssertEqual(state.navigationRevision, 3)

        // Previous steps backward from 2 to 1 ("2 / 3").
        state.previousMatch(totalMatches: matches.count)
        XCTAssertEqual(state.activeMatchIndex, 1)
        XCTAssertEqual(state.formattedCounter(totalMatches: matches.count), "2 / 3")

        // Close resets open state, query, and active match index.
        state.close()
        XCTAssertFalse(state.isOpen)
        XCTAssertEqual(state.query, "")
        XCTAssertEqual(state.activeMatchIndex, -1)
        XCTAssertEqual(state.formattedCounter(totalMatches: matches.count), "0 / 0")
    }

    func testFormatMatchCounterBounds() {
        XCTAssertEqual(TranscriptSearchEngine.formatMatchCounter(activeIndex: -1, totalMatches: 0), "0 / 0")
        XCTAssertEqual(TranscriptSearchEngine.formatMatchCounter(activeIndex: 0, totalMatches: 0), "0 / 0")
        XCTAssertEqual(TranscriptSearchEngine.formatMatchCounter(activeIndex: 5, totalMatches: 3), "0 / 0")
        XCTAssertEqual(TranscriptSearchEngine.formatMatchCounter(activeIndex: 0, totalMatches: 1), "1 / 1")
        XCTAssertEqual(TranscriptSearchEngine.formatMatchCounter(activeIndex: 1, totalMatches: 5), "2 / 5")
    }

    func testAttributedStringHighlightPreservesLinksAndDistinguishesActiveMatch() throws {
        let rawText = "Visit secondlife://Ahern/128/128/24 and say Ahern again"
        var attributed = AttributedString(rawText)
        let linkURL = try XCTUnwrap(URL(string: "linkpoint-inline-link://0"))
        if let linkRange = attributed.range(of: "secondlife://Ahern/128/128/24") {
            attributed[linkRange].link = linkURL
        }

        let colors = TranscriptSearchHighlightColors(
            activeBackground: .accentColor,
            activeForeground: .primary,
            inactiveBackground: .secondary.opacity(0.25),
            inactiveForeground: .primary
        )

        let result = TranscriptSearchEngine.highlighted(
            attributed,
            rawText: rawText,
            query: "ahern",
            activeOccurrenceIndex: 1,
            colors: colors
        )

        XCTAssertEqual(String(result.characters), rawText)

        // Link attribute remains intact after layering search highlights.
        let linkRuns = result.runs.filter { $0.link == linkURL }
        XCTAssertFalse(linkRuns.isEmpty)

        // Second occurrence ("Ahern") carries active strong emphasis; first carries soft highlight only.
        let activeRuns = result.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
        XCTAssertEqual(activeRuns.count, 1)
        if let activeRun = activeRuns.first {
            XCTAssertEqual(String(result[activeRun.range].characters), "Ahern")
            XCTAssertEqual(activeRun.backgroundColor, colors.activeBackground)
        }

        let inactiveRuns = result.runs.filter { $0.backgroundColor == colors.inactiveBackground }
        XCTAssertEqual(inactiveRuns.count, 1)
        if let inactiveRun = inactiveRuns.first {
            XCTAssertEqual(String(result[inactiveRun.range].characters), "Ahern")
        }
    }

    func testRlvaHideResidentNamesPreventsSearchingHiddenNamesInTranscripts() {
        let partnerId = UUID()
        let lines = [
            ImChatEntry(
                id: 1,
                partnerId: partnerId,
                fromId: partnerId,
                fromName: "Secret Resident",
                text: "Meet at the sandbox",
                outgoing: false,
                timestampMs: 1_000,
                offline: false,
                history: false,
                isMention: false
            ),
            ImChatEntry(
                id: 2,
                partnerId: partnerId,
                fromId: nil,
                fromName: "Self Avatar",
                text: "On my way",
                outgoing: true,
                timestampMs: 2_000,
                offline: false,
                history: false,
                isMention: false
            ),
        ]

        let hiddenItems = TranscriptSearchEngine.searchableItems(
            from: lines,
            fallbackSenderName: "Secret Resident",
            hideResidentNames: true
        )
        XCTAssertEqual(hiddenItems[0].senderHeader, "Resident")
        XCTAssertEqual(hiddenItems[1].senderHeader, "Self Avatar")

        // Searching for the hidden real name returns zero matches.
        XCTAssertTrue(
            TranscriptSearchEngine.computeTranscriptSearchMatches(
                items: hiddenItems,
                query: "Secret"
            ).isEmpty
        )
        // Searching for the anonymized label or message body still works.
        XCTAssertEqual(
            TranscriptSearchEngine.computeTranscriptSearchMatches(
                items: hiddenItems,
                query: "Resident"
            ).count,
            1
        )
        XCTAssertEqual(
            TranscriptSearchEngine.computeTranscriptSearchMatches(
                items: hiddenItems,
                query: "sandbox"
            ).count,
            1
        )
    }

    func testImInboxFilterPredicatesAndRlvaAnonymization() {
        // 1:1 IM thread matching by partner name and preview.
        XCTAssertTrue(
            TranscriptSearchEngine.matchesImInboxQuery(
                query: "",
                partnerName: "Ada Lovelace",
                preview: "See you soon"
            )
        )
        XCTAssertTrue(
            TranscriptSearchEngine.matchesImInboxQuery(
                query: "lovelace",
                partnerName: "Ada Lovelace",
                preview: "See you soon"
            )
        )
        XCTAssertTrue(
            TranscriptSearchEngine.matchesImInboxQuery(
                query: "soon",
                partnerName: "Ada Lovelace",
                preview: "See you soon"
            )
        )
        XCTAssertFalse(
            TranscriptSearchEngine.matchesImInboxQuery(
                query: "lovelace",
                partnerName: "Ada Lovelace",
                preview: "See you soon",
                hideResidentNames: true
            )
        )
        XCTAssertTrue(
            TranscriptSearchEngine.matchesImInboxQuery(
                query: "soon",
                partnerName: "Ada Lovelace",
                preview: "See you soon",
                hideResidentNames: true
            )
        )

        // Conference session matching by title, sender, or preview.
        XCTAssertTrue(
            TranscriptSearchEngine.matchesConferenceInboxQuery(
                query: "builders",
                title: "Builders Meetup",
                latestSenderName: "Grace",
                latestMessageText: "Starting now"
            )
        )
        XCTAssertFalse(
            TranscriptSearchEngine.matchesConferenceInboxQuery(
                query: "grace",
                title: "Builders Meetup",
                latestSenderName: "Grace",
                latestMessageText: "Starting now",
                hideResidentNames: true
            )
        )
        XCTAssertTrue(
            TranscriptSearchEngine.matchesConferenceInboxQuery(
                query: "starting",
                title: "Builders Meetup",
                latestSenderName: "Grace",
                latestMessageText: "Starting now",
                hideResidentNames: true
            )
        )

        // Pending conference invitation matching by inviter or body text.
        XCTAssertTrue(
            TranscriptSearchEngine.matchesConferenceInviteInboxQuery(
                query: "alan",
                fromName: "Alan Turing",
                text: "Join design sync"
            )
        )
        XCTAssertFalse(
            TranscriptSearchEngine.matchesConferenceInviteInboxQuery(
                query: "alan",
                fromName: "Alan Turing",
                text: "Join design sync",
                hideResidentNames: true
            )
        )
        XCTAssertTrue(
            TranscriptSearchEngine.matchesConferenceInviteInboxQuery(
                query: "design",
                fromName: "Alan Turing",
                text: "Join design sync",
                hideResidentNames: true
            )
        )
    }

    func testChannelKeyFormatting() throws {
        let uuid = try XCTUnwrap(UUID(uuidString: "12345678-9ABC-DEF0-1234-56789ABCDEF0"))
        XCTAssertEqual(TranscriptSearchEngine.localChatChannelKey, "local")
        XCTAssertEqual(
            TranscriptSearchEngine.imChannelKey(partnerId: uuid),
            "im_12345678-9abc-def0-1234-56789abcdef0"
        )
        XCTAssertEqual(
            TranscriptSearchEngine.groupChannelKey(groupId: uuid),
            "group_12345678-9abc-def0-1234-56789abcdef0"
        )
    }
}
