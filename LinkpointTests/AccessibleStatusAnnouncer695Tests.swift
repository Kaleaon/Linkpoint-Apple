import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 695: pc PR #33 accessible status wrappers +
/// IM/group chat announcers, iOS translation.
final class AccessibleStatusAnnouncer695Tests: XCTestCase {
    func testInitialTextNeverAnnouncedAndPoliteDedupes() {
        var tracker = AccessibleStatusAnnouncementTracker(
            initialText: "Initial placeholder"
        )
        XCTAssertNil(tracker.update("Initial placeholder"))
        XCTAssertNil(tracker.update("  "))
        XCTAssertEqual(tracker.update("Connected.")?.text, "Connected.")
        XCTAssertNil(tracker.update("Connected."))
        XCTAssertNil(tracker.update(""))
        // Blank reset: recurrence speaks again.
        XCTAssertEqual(tracker.update("Connected.")?.text, "Connected.")
    }

    func testAssertiveReannouncesIdenticalError() {
        var tracker = AccessibleStatusAnnouncementTracker()
        let first = tracker.update("Disconnected.", priority: .assertive)
        let second = tracker.update("Disconnected.", priority: .assertive)
        XCTAssertEqual(first?.text, "Disconnected.")
        XCTAssertEqual(second?.text, "Disconnected.")
        XCTAssertEqual(second?.queueBehindSpeech, false)
        // Polite repeat of the assertive text is suppressed.
        XCTAssertNil(tracker.update("Disconnected."))
    }

    func testPoliteQueuesBehindSpeechAndTrims() {
        var tracker = AccessibleStatusAnnouncementTracker(
            initialText: "   "
        )
        let payload = tracker.update("  Enter an amount.  ")
        XCTAssertEqual(payload?.text, "Enter an amount.")
        XCTAssertEqual(payload?.queueBehindSpeech, true)
        tracker.reset()
        XCTAssertEqual(tracker.update("Enter an amount.")?.text,
                       "Enter an amount.")
    }

    func testConversationLifecycleSwitchAndStop() {
        let partner = UUID()
        let group = UUID()
        let im = ConversationAnnouncerIdentity(
            kind: .im, conversationId: partner
        )
        let grp = ConversationAnnouncerIdentity(
            kind: .group, conversationId: group
        )
        var lifecycle = ConversationAnnouncerLifecycle()
        XCTAssertEqual(lifecycle.select(nil), .keep)
        XCTAssertEqual(lifecycle.select(im), .start(im))
        XCTAssertEqual(lifecycle.select(im), .keep)
        XCTAssertEqual(lifecycle.select(grp),
                       .replace(from: im, to: grp))
        XCTAssertEqual(lifecycle.active, grp)
        XCTAssertEqual(lifecycle.sessionEnded(), .stop(grp))
        XCTAssertNil(lifecycle.active)
        XCTAssertEqual(lifecycle.sessionEnded(), .keep)
    }

    func testLocalAndImSameIdAreDifferentAnnouncers() {
        let id = UUID()
        let local = ConversationAnnouncerIdentity(
            kind: .local, conversationId: nil
        )
        let im = ConversationAnnouncerIdentity(
            kind: .im, conversationId: id
        )
        var lifecycle = ConversationAnnouncerLifecycle()
        XCTAssertEqual(lifecycle.select(local), .start(local))
        XCTAssertEqual(lifecycle.select(im),
                       .replace(from: local, to: im))
        XCTAssertEqual(lifecycle.select(nil), .stop(im))
    }

    func testCoalescerResetDropsPendingAndRebaselines() {
        func entry(_ id: Int64, _ text: String) -> AccessibleChatEntry {
            AccessibleChatEntry(
                id: id, kind: .local, fromName: "Resident",
                fromId: nil, text: text, outgoing: false, chatType: 1
            )
        }
        let coalescer = ChatAnnouncementCoalescer(throttleMs: 1500)
        XCTAssertFalse(coalescer.ingest([entry(1, "scrollback")]))
        XCTAssertTrue(coalescer.ingest(
            [entry(1, "scrollback"), entry(2, "hello")]
        ))
        XCTAssertTrue(coalescer.hasPending)
        coalescer.reset()
        XCTAssertFalse(coalescer.hasPending)
        XCTAssertNil(coalescer.flush(nowMs: 100000, force: true))
        // Re-baseline: existing lines stay silent after reset.
        XCTAssertFalse(coalescer.ingest(
            [entry(1, "scrollback"), entry(2, "hello")]
        ))
        XCTAssertTrue(coalescer.ingest(
            [entry(2, "hello"), entry(3, "again")]
        ))
    }

    func testLocalHostLifecycleStartStopStart() {
        let local = ConversationAnnouncerIdentity(
            kind: .local, conversationId: nil
        )
        var lifecycle = ConversationAnnouncerLifecycle()
        XCTAssertEqual(lifecycle.select(local), .start(local))
        XCTAssertEqual(lifecycle.select(local), .keep)
        XCTAssertEqual(lifecycle.sessionEnded(), .stop(local))
        XCTAssertEqual(lifecycle.select(local), .start(local))
    }

    func testImAndGroupLinesProjectToImAnnouncements() {
        let sender = UUID()
        let im = ImChatEntry(
            id: 1,
            partnerId: UUID(),
            fromId: sender,
            fromName: "Ada",
            text: "hi",
            outgoing: false,
            timestampMs: 0,
            offline: false,
            history: false,
            isMention: false
        ).accessibleEntry
        XCTAssertEqual(im.fromId, sender)
        XCTAssertEqual(im.chatType, 0)
        XCTAssertFalse(im.outgoing)
        XCTAssertEqual(
            AccessibleControlsDefaults
                .formatCoalescedChatAnnouncement(entries: [im]),
            "Incoming message from Ada: hi"
        )
        let group = GroupChatEntry(
            id: 2,
            groupId: UUID(),
            fromId: sender,
            fromName: "Ada",
            text: "yo",
            outgoing: false,
            timestampMs: 0,
            offline: false,
            history: false,
            isMention: false
        ).accessibleEntry
        XCTAssertEqual(group.fromId, sender)
        XCTAssertEqual(
            AccessibleControlsDefaults
                .formatCoalescedChatAnnouncement(entries: [group]),
            "Incoming message from Ada: yo"
        )
    }

    func testShownamesDisplaySender1484() {
        // Lock off: real name, empty keeps the fallback.
        XCTAssertEqual(shownamesDisplaySender(
            "Ada Resident", hideResidentNames: false,
            emptyFallback: "—"
        ), "Ada Resident")
        XCTAssertEqual(shownamesDisplaySender(
            "", hideResidentNames: false,
            emptyFallback: "Unknown"
        ), "Unknown")
        // Lock on: anonymised, empty or not; the fallback
        // is never consulted while held.
        XCTAssertEqual(shownamesDisplaySender(
            "Ada Resident", hideResidentNames: true,
            emptyFallback: "—"
        ), "Resident")
        XCTAssertEqual(shownamesDisplaySender(
            "", hideResidentNames: true,
            emptyFallback: "Unknown"
        ), "Resident")
    }

    func testTranscriptSenderNameGate1483() {
        typealias Transcript = ChatTranscriptView<ImChatEntry>
        // Lock off: real name, empty keeps fallback.
        XCTAssertEqual(Transcript.displaySenderName(
            fromName: "Ada Resident", outgoing: false,
            fallback: "Partner", hideResidentNames: false
        ),
        "Ada Resident")
        XCTAssertEqual(Transcript.displaySenderName(
            fromName: "", outgoing: false,
            fallback: "Partner", hideResidentNames: false
        ),
        "Partner")
        // Lock on: incoming anonymised and the real-name
        // fallback is never consulted; outgoing keeps name.
        XCTAssertEqual(Transcript.displaySenderName(
            fromName: "Ada Resident", outgoing: false,
            fallback: "Ada Resident", hideResidentNames: true
        ),
        "Resident")
        XCTAssertEqual(Transcript.displaySenderName(
            fromName: "", outgoing: false,
            fallback: "Ada Resident", hideResidentNames: true
        ),
        "Resident")
        XCTAssertEqual(Transcript.displaySenderName(
            fromName: "Me Myself", outgoing: true,
            fallback: "Partner", hideResidentNames: true
        ),
        "Me Myself")
    }

    func testImGroupIdentitySwitchReplacesAnnouncer() {
        let im = ConversationAnnouncerIdentity(
            kind: .im, conversationId: UUID()
        )
        let group = ConversationAnnouncerIdentity(
            kind: .group, conversationId: UUID()
        )
        var lifecycle = ConversationAnnouncerLifecycle()
        XCTAssertEqual(lifecycle.select(im), .start(im))
        XCTAssertEqual(
            lifecycle.select(group), .replace(from: im, to: group)
        )
        XCTAssertEqual(lifecycle.select(group), .keep)
        XCTAssertEqual(lifecycle.sessionEnded(), .stop(group))
    }

    @MainActor
    func testIngestAndSchedulePoliteAnnouncementImmediateAndCoalesced() async {
        func entry(_ id: Int64, _ text: String) -> AccessibleChatEntry {
            AccessibleChatEntry(
                id: id, kind: .im, fromName: "Ada",
                fromId: nil, text: text, outgoing: false, chatType: 1
            )
        }

        let coalescer = ChatAnnouncementCoalescer(throttleMs: 30)
        var announceTask: Task<Void, Never>?
        var announced: [String] = []
        var nowMs: Int64 = 1_000

        // First call baselines scrollback silently.
        coalescer.ingestAndSchedulePoliteAnnouncement(
            [entry(1, "scrollback")],
            announceTask: &announceTask,
            nowProvider: { nowMs },
            announce: { announced.append($0) }
        )
        XCTAssertTrue(announced.isEmpty)
        XCTAssertNil(announceTask)

        // First new message announces immediately.
        coalescer.ingestAndSchedulePoliteAnnouncement(
            [entry(1, "scrollback"), entry(2, "hello")],
            announceTask: &announceTask,
            nowProvider: { nowMs },
            announce: { announced.append($0) }
        )
        XCTAssertEqual(announced.count, 1)
        XCTAssertTrue(announced[0].contains("hello"))
        XCTAssertNil(announceTask)

        // Second message inside throttle window schedules a single delayed flush.
        nowMs = 1_005
        coalescer.ingestAndSchedulePoliteAnnouncement(
            [entry(1, "scrollback"), entry(2, "hello"), entry(3, "burst")],
            announceTask: &announceTask,
            nowProvider: { nowMs },
            announce: { announced.append($0) }
        )
        XCTAssertEqual(announced.count, 1)
        XCTAssertNotNil(announceTask)

        await announceTask?.value
        XCTAssertEqual(announced.count, 2)
        XCTAssertTrue(announced[1].contains("burst"))
    }
}
