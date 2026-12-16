// Mirror cycle 674 (iOS): EditHistoryStack behaviour tests.
// Android origin b02a3d89 (PR #1037) 50-step studio undo/redo.
// UNVERIFIED-ON-APPLE, Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class EditHistoryStackTests: XCTestCase {
    func testEmptyStackHasNoCurrentOrSteps() {
        var stack = EditHistoryStack<Int>()
        XCTAssertTrue(stack.isEmpty)
        XCTAssertNil(stack.current)
        XCTAssertFalse(stack.canUndo)
        XCTAssertFalse(stack.canRedo)
        XCTAssertEqual(stack.undoCount, 0)
        XCTAssertEqual(stack.redoCount, 0)
        XCTAssertNil(stack.undo())
        XCTAssertNil(stack.redo())
        XCTAssertEqual(stack.maxCapacity, 50)
    }

    func testPushUndoRedoWalk() {
        var stack = EditHistoryStack<String>()
        stack.push("a")
        stack.push("b")
        stack.push("c")
        XCTAssertEqual(stack.current, "c")
        XCTAssertEqual(stack.undoCount, 2)
        XCTAssertEqual(stack.undo(), "b")
        XCTAssertEqual(stack.undo(), "a")
        XCTAssertFalse(stack.canUndo)
        XCTAssertNil(stack.undo())
        XCTAssertEqual(stack.redoCount, 2)
        XCTAssertEqual(stack.redo(), "b")
        XCTAssertEqual(stack.current, "b")
        XCTAssertTrue(stack.canRedo)
    }

    func testConsecutiveDuplicatesAreIgnored() {
        var stack = EditHistoryStack<Int>()
        stack.push(1)
        stack.push(1)
        stack.push(2)
        stack.push(2)
        XCTAssertEqual(stack.undoCount, 1)
        XCTAssertEqual(stack.undo(), 1)
        // Re-pushing the restored value is still a duplicate.
        stack.push(1)
        XCTAssertEqual(stack.redoCount, 1)
    }

    func testPushAfterUndoTruncatesRedoBranch() {
        var stack = EditHistoryStack<Int>()
        stack.push(1)
        stack.push(2)
        stack.push(3)
        XCTAssertEqual(stack.undo(), 2)
        stack.push(9)
        XCTAssertEqual(stack.current, 9)
        XCTAssertFalse(stack.canRedo)
        XCTAssertEqual(stack.redoCount, 0)
        XCTAssertEqual(stack.undo(), 2)
        XCTAssertEqual(stack.undo(), 1)
    }

    func testCapacityEvictsOldestKeepingBaselineWindow() {
        var stack = EditHistoryStack<Int>(maxCapacity: 3)
        for value in 0 ... 5 {
            stack.push(value)
        }
        // 3 undoable transitions over 4 stored snapshots: 2,3,4,5.
        XCTAssertEqual(stack.current, 5)
        XCTAssertEqual(stack.undoCount, 3)
        XCTAssertEqual(stack.undo(), 4)
        XCTAssertEqual(stack.undo(), 3)
        XCTAssertEqual(stack.undo(), 2)
        XCTAssertFalse(stack.canUndo)
        XCTAssertNil(stack.undo())
    }

    func testDefaultCapacityHoldsFiftySteps() {
        var stack = EditHistoryStack<Int>()
        for value in 0 ... 60 {
            stack.push(value)
        }
        XCTAssertEqual(stack.undoCount, 50)
        XCTAssertEqual(stack.current, 60)
        for _ in 0 ..< 50 {
            XCTAssertNotNil(stack.undo())
        }
        XCTAssertEqual(stack.current, 10)
        XCTAssertFalse(stack.canUndo)
    }

    func testRecordTransitionSeedsBaselineOnce() {
        var stack = EditHistoryStack<Int>()
        stack.recordTransition(before: 10, after: 20)
        XCTAssertEqual(stack.current, 20)
        XCTAssertEqual(stack.undo(), 10)
        XCTAssertEqual(stack.redo(), 20)
        // Non-empty: only `after` is pushed, `before` is not
        // re-seeded even when it diverges from current.
        stack.recordTransition(before: 99, after: 30)
        XCTAssertEqual(stack.current, 30)
        XCTAssertEqual(stack.undo(), 20)
    }

    func testRecordTransitionNoOpRecordsNothing() {
        var stack = EditHistoryStack<Int>()
        stack.recordTransition(before: 7, after: 7)
        XCTAssertTrue(stack.isEmpty)
        stack.push(7)
        stack.recordTransition(before: 7, after: 7)
        XCTAssertEqual(stack.undoCount, 0)
    }

    func testClearResetsEverything() {
        var stack = EditHistoryStack<Int>()
        stack.push(1)
        stack.push(2)
        _ = stack.undo()
        stack.clear()
        XCTAssertTrue(stack.isEmpty)
        XCTAssertNil(stack.current)
        XCTAssertFalse(stack.canUndo)
        XCTAssertFalse(stack.canRedo)
        stack.recordTransition(before: 5, after: 6)
        XCTAssertEqual(stack.undo(), 5)
    }
}
