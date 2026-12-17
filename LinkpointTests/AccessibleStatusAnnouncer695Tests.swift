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
}
