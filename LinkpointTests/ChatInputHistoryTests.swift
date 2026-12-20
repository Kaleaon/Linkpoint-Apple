// Mirror cycle 798 (iOS): behaviour tests for the sent-message
// history recall buffer, mirroring Android 31748b7a
// ChatComposerAssistTest history cases. UNVERIFIED-ON-APPLE.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ChatInputHistoryTests: XCTestCase {
    func testRecordsBoundedLinesAndSkipsConsecutiveDuplicates() {
        var buffer = ChatInputHistoryBuffer(maxEntries: 3)
        buffer.record("one")
        buffer.record("one")
        buffer.record("   ")
        buffer.record("two")
        buffer.record("three")
        buffer.record("four")
        XCTAssertEqual(buffer.entries, ["two", "three", "four"])
        XCTAssertEqual(buffer.size, 3)
        XCTAssertFalse(buffer.isRecalling)
    }

    func testCyclesPreviousAndNextAndRestoresActiveDraft() {
        var buffer = ChatInputHistoryBuffer()
        buffer.record("first")
        buffer.record("second")
        XCTAssertTrue(buffer.canRecallPrevious)
        XCTAssertFalse(buffer.canRecallNext)
        XCTAssertEqual(
            buffer.recallPrevious(currentDraft: "draft in progress"),
            "second"
        )
        XCTAssertTrue(buffer.isRecalling)
        XCTAssertEqual(
            buffer.recallPrevious(currentDraft: "ignored"), "first"
        )
        XCTAssertFalse(buffer.canRecallPrevious)
        XCTAssertNil(buffer.recallPrevious(currentDraft: "ignored"))
        XCTAssertEqual(buffer.recallNext(), "second")
        XCTAssertEqual(buffer.recallNext(), "draft in progress")
        XCTAssertFalse(buffer.isRecalling)
        XCTAssertNil(buffer.recallNext())
    }

    func testCancelRecallResetsNavigationOnManualEdit() {
        var buffer = ChatInputHistoryBuffer()
        buffer.record("hello")
        XCTAssertEqual(buffer.recallPrevious(currentDraft: "d"), "hello")
        buffer.cancelRecall()
        XCTAssertFalse(buffer.isRecalling)
        XCTAssertEqual(buffer.recallPrevious(currentDraft: "d2"), "hello")
        XCTAssertEqual(buffer.recallNext(), "d2")
    }

    func testRecordExitsRecallAndClearEmpties() {
        var buffer = ChatInputHistoryBuffer()
        buffer.record("a")
        _ = buffer.recallPrevious(currentDraft: "x")
        buffer.record("b")
        XCTAssertFalse(buffer.isRecalling)
        XCTAssertEqual(buffer.entries, ["a", "b"])
        buffer.clear()
        XCTAssertTrue(buffer.entries.isEmpty)
        XCTAssertNil(buffer.recallPrevious(currentDraft: "x"))
    }

    func testAppendLinePureHelperEnforcesCapAndDeduplicates() {
        XCTAssertEqual(
            ChatInputHistoryBuffer.appendLine([], "  "), []
        )
        XCTAssertEqual(
            ChatInputHistoryBuffer.appendLine(["a"], "a"), ["a"]
        )
        XCTAssertEqual(
            ChatInputHistoryBuffer.appendLine(
                ["a", "b"], "c", maxEntries: 2
            ),
            ["b", "c"]
        )
        XCTAssertEqual(
            ChatInputHistoryBuffer.appendLine(["a"], "b"),
            ["a", "b"]
        )
    }

    func testShouldHandleHistoryKeySingleLineAndControlMultiline() {
        XCTAssertTrue(ChatInputHistoryBuffer.shouldHandleHistoryKey(
            text: "one line", isControlPressed: false
        ))
        XCTAssertFalse(ChatInputHistoryBuffer.shouldHandleHistoryKey(
            text: "two\nlines", isControlPressed: false
        ))
        XCTAssertTrue(ChatInputHistoryBuffer.shouldHandleHistoryKey(
            text: "two\nlines", isControlPressed: true
        ))
    }
}
