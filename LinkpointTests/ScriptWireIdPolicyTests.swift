import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 590 (iOS): wire-ID vectors for the
// Android PR #800 correction. message_template.msg:
// ScriptAnswerYes Low 132 NotTrusted Unencoded,
// ScriptControlChange Low 189 Trusted Unencoded,
// RevokePermissions Low 193. UNVERIFIED-ON-APPLE.

final class ScriptWireIdPolicyTests: XCTestCase {
    private typealias P = ScriptWireIdPolicy

    func testAnswerYesIsLow132() {
        XCTAssertEqual(P.scriptAnswerYes.lowNumber, 132)
        XCTAssertEqual(P.scriptAnswerYes.wireId, 0xFFFF_0084)
        XCTAssertEqual(P.scriptAnswerYes.wireBytes, [0xFF, 0xFF, 0x00, 0x84])
        XCTAssertTrue(P.scriptAnswerYes.viewerOutbound)
    }

    func testControlChangeIsLow189() {
        XCTAssertEqual(P.scriptControlChange.lowNumber, 189)
        XCTAssertEqual(P.scriptControlChange.wireId, 0xFFFF_00BD)
        XCTAssertEqual(P.scriptControlChange.wireBytes, [0xFF, 0xFF, 0x00, 0xBD])
        XCTAssertFalse(P.scriptControlChange.viewerOutbound)
    }

    func testNeighboursArePinned() {
        XCTAssertEqual(P.scriptQuestion.lowNumber, 188)
        XCTAssertEqual(P.forceScriptControlRelease.lowNumber, 192)
        XCTAssertEqual(P.revokePermissions.lowNumber, 193)
        XCTAssertEqual(P.revokePermissions.wireId, 0xFFFF_00C1)
    }

    func testLegacyWrongIdsRejectedInContext() {
        // Old Android values: answer at Low 189,
        // control change at Low 193.
        XCTAssertFalse(P.isValidAnswerWireId(0xFFFF_00BD))
        XCTAssertFalse(P.isValidControlChangeWireId(0xFFFF_00C1))
        XCTAssertTrue(P.isValidAnswerWireId(0xFFFF_0084))
        XCTAssertTrue(P.isValidControlChangeWireId(0xFFFF_00BD))
    }

    func testClassifyRoundTripsTable() {
        for message in P.table {
            XCTAssertEqual(P.classify(wireId: message.wireId), message)
            XCTAssertEqual(P.wireId(lowNumber: message.lowNumber), message.wireId)
        }
        XCTAssertNil(P.classify(wireId: 0xFFFF_0000))
        XCTAssertNil(P.wireId(lowNumber: 0))
    }

    func testTableHasNoDuplicateWireIds() {
        XCTAssertEqual(Set(P.table.map(\.wireId)).count, P.table.count)
        XCTAssertEqual(Set(P.table.map(\.name)).count, P.table.count)
    }

    func testAnswerBodyLayout() {
        XCTAssertEqual(P.answerBodyByteCount, 68)
        XCTAssertEqual(P.answerQuestionsOffset, 64)
        XCTAssertEqual(P.answerBodyByteCount - P.answerQuestionsOffset, 4)
    }

    func testControlChangeBodyLayout() {
        XCTAssertEqual(P.controlEntryByteCount, 6)
        XCTAssertEqual(P.controlChangeBodyByteCount(entryCount: 0), 1)
        XCTAssertEqual(P.controlChangeBodyByteCount(entryCount: 1), 7)
        XCTAssertEqual(P.controlChangeBodyByteCount(entryCount: 3), 19)
        XCTAssertNil(P.controlChangeBodyByteCount(entryCount: -1))
    }

    func testPromptHeldWhileSceneInactive() {
        XCTAssertEqual(P.promptRoute(sceneActive: true), .presentSheet)
        XCTAssertEqual(P.promptRoute(sceneActive: false), .holdUntilSceneActive)
        XCTAssertEqual(P.answerRoute(sceneActive: false), .holdUntilSceneActive)
    }

    func testAnswerSendsLow132WhenActive() {
        XCTAssertEqual(P.answerRoute(sceneActive: true), .send(wireId: 0xFFFF_0084))
    }

    func testTouchRoutingByCaptureAndPassThrough() {
        XCTAssertEqual(P.touchRoute(captured: false, passToAgent: false),
                       .localLocomotion)
        XCTAssertEqual(P.touchRoute(captured: false, passToAgent: true),
                       .localLocomotion)
        XCTAssertEqual(P.touchRoute(captured: true, passToAgent: false),
                       .suppressedByScriptCapture)
        XCTAssertEqual(P.touchRoute(captured: true, passToAgent: true),
                       .passThroughAlongsideCapture)
    }

    func testTouchTargetFloor() {
        XCTAssertEqual(P.minimumTouchTarget, 44)
    }
}
