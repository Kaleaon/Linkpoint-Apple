// Mirror cycle 612 (iOS): XCTest mirror of Android PR #851
// teleport classification / auto-report / dismiss-guard /
// AgentUpdate-ordering tests. UNVERIFIED-ON-APPLE (no Xcode).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class TeleportFailurePolicyTests: XCTestCase {
    func testInvalidTportAndNewCanonicalCodesAreExpected() {
        let cases: [(String, String)] = [
            ("invalid_tport", TeleportFailurePolicy.codeInvalidTeleport),
            ("INVALID-TELEPORT", TeleportFailurePolicy.codeInvalidTeleport),
            ("no_response", TeleportFailurePolicy.codeNoResponse),
            ("couldnt_start_teleport", TeleportFailurePolicy.codeCouldntStart),
            ("too_many_requests", TeleportFailurePolicy.codeTooManyRequests),
            ("no_home", TeleportFailurePolicy.codeNoHome),
        ]
        for (token, code) in cases {
            let classified = TeleportFailurePolicy.classifyFailure(token)
            XCTAssertEqual(classified.reasonCode, code, token)
            XCTAssertTrue(classified.expectedUserError, token)
            XCTAssertFalse(classified.autoReportEligible, token)
            XCTAssertFalse(classified.message.contains(token), token)
            XCTAssertEqual(classified.localizationKey,
                           "session.teleport.error." + code)
        }
    }

    func testAllCanonicalCodesClassifyToThemselves() {
        for code in TeleportFailurePolicy.allReasonCodes {
            let classified = TeleportFailurePolicy.classifyFailure(code)
            XCTAssertEqual(classified.reasonCode, code)
            XCTAssertTrue(classified.expectedUserError, code)
        }
        XCTAssertEqual(TeleportFailurePolicy.allReasonCodes.count, 13)
    }

    func testEmptyUnknownAndProse() {
        let empty = TeleportFailurePolicy.classifyFailure("  ")
        XCTAssertEqual(empty.message, "Unable to complete teleport.")
        XCTAssertNil(empty.reasonCode)
        XCTAssertFalse(empty.expectedUserError)
        XCTAssertTrue(empty.autoReportEligible)
        let unknown = TeleportFailurePolicy.classifyFailure(
            "Unexpected internal sim failure 0x42"
        )
        XCTAssertNil(unknown.reasonCode)
        XCTAssertFalse(unknown.expectedUserError)
        let prose = TeleportFailurePolicy.classifyFailure(
            "The destination region is full tonight"
        )
        XCTAssertNil(prose.reasonCode)
        XCTAssertTrue(prose.expectedUserError)
        XCTAssertFalse(prose.autoReportEligible)
    }

    func testCoreStatusPrefixStillClassifies() {
        let classified = TeleportFailurePolicy.classifyFailure(
            "Teleport failed: invalid_tport"
        )
        XCTAssertEqual(classified.reasonCode,
                       TeleportFailurePolicy.codeInvalidTeleport)
        XCTAssertFalse(classified.message.contains("invalid_tport"))
    }

    func testStoreFailureCarriesCodeAndFriendlyText() {
        let store = TeleportSessionStore()
        let started = store.startTeleportSession(destination: "Kenophobe")
        store.failTeleportSession(reason: "invalid_tport",
                                  attemptId: started.attemptId)
        XCTAssertEqual(store.session?.phase, .failed)
        XCTAssertEqual(store.session?.reasonCode, "invalid_tport")
        XCTAssertEqual(store.session?.expectedUserError, true)
        XCTAssertFalse(
            store.session?.statusText.contains("invalid_tport") ?? true
        )
        XCTAssertFalse(
            store.session?.error?.contains("invalid_tport") ?? true
        )
    }

    func testStoreCoreFailedSyncClassifies() {
        let store = TeleportSessionStore()
        var core = TeleportSessionState(destination: "Kenophobe")
        core.phase = .failed
        core.statusText = "Teleport failed: no_home"
        core.error = "no_home"
        _ = store.syncFromCore(core)
        XCTAssertEqual(store.session?.reasonCode, "no_home")
        XCTAssertEqual(store.session?.expectedUserError, true)
        XCTAssertEqual(store.session?.error,
                       "You do not have a home location set.")
    }

    func testCompletedDismissGuard() {
        XCTAssertTrue(TeleportFailurePolicy.shouldClearCompleted(
            currentAttemptId: 7, completedAttemptId: 7
        ))
        XCTAssertFalse(TeleportFailurePolicy.shouldClearCompleted(
            currentAttemptId: 8, completedAttemptId: 7
        ))
        XCTAssertFalse(TeleportFailurePolicy.shouldClearCompleted(
            currentAttemptId: nil, completedAttemptId: 7
        ))
        let store = TeleportSessionStore()
        let first = store.startTeleportSession(destination: "A")
        store.completeTeleportSession(regionName: "A")
        let second = store.startTeleportSession(destination: "B")
        store.clearCompletedSession(completedAttemptId: first.attemptId)
        XCTAssertEqual(store.session?.attemptId, second.attemptId)
        store.clearCompletedSession(completedAttemptId: second.attemptId)
        XCTAssertNil(store.session)
    }

    func testAgentUpdateEntryOrdering() {
        XCTAssertTrue(AgentUpdateEntryOrdering.isValid(
            AgentUpdateEntryOrdering.canonicalFreshWithChildren
        ))
        XCTAssertTrue(AgentUpdateEntryOrdering.isValid([
            .snapshotAndEncodeInitialUpdate, .completeAgentMovement,
            .sendInitialUpdate, .recordSent,
        ]))
        XCTAssertFalse(AgentUpdateEntryOrdering.isValid([
            .useCircuitCode, .completeAgentMovement,
            .snapshotAndEncodeInitialUpdate, .sendInitialUpdate,
            .recordSent,
        ]))
        XCTAssertFalse(AgentUpdateEntryOrdering.isValid([
            .snapshotAndEncodeInitialUpdate, .completeAgentMovement,
            .recordSent, .sendInitialUpdate,
        ]))
    }
}
