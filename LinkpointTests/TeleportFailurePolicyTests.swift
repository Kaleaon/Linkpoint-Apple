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

    func testAll14TeleportErrorKeysExistInAll11Locales() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogURL = repoRoot
            .appendingPathComponent("Linkpoint")
            .appendingPathComponent("Localizable.xcstrings")
        let data = try Data(contentsOf: catalogURL)
        let root = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let strings = try XCTUnwrap(root["strings"] as? [String: [String: Any]])
        let expectedLocales = LocalePackCatalogPolicy.all.map(\.bundleLocalization)
        XCTAssertEqual(expectedLocales.count, 11)

        for code in TeleportFailurePolicy.allReasonCodes {
            let key = "session.teleport.error.\(code)"
            let entry = try XCTUnwrap(strings[key], "Missing catalog key \(key)")
            let locs = try XCTUnwrap(entry["localizations"] as? [String: [String: Any]])
            for locale in expectedLocales {
                let loc = try XCTUnwrap(locs[locale], "Missing \(locale) for \(key)")
                let unit = try XCTUnwrap(loc["stringUnit"] as? [String: Any])
                XCTAssertEqual(unit["state"] as? String, "translated", "\(key) [\(locale)]")
                let value = (unit["value"] as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                XCTAssertFalse(value.isEmpty, "Empty \(key) [\(locale)]")
            }
        }
    }

    func testStoreResolvesLocalizedTeleportErrorForAll14Codes() {
        for code in TeleportFailurePolicy.allReasonCodes {
            let store = TeleportSessionStore()
            store.localeProvider = { Locale(identifier: "ar") }
            var resolvedKeys: [String] = []
            store.stringResolver = { key, fallback, locale in
                resolvedKeys.append("\(locale.identifier):\(key)")
                if key == "session.teleport.error.\(code)" {
                    return "AR:\(code)"
                }
                return fallback
            }
            let started = store.startTeleportSession(destination: "Ahern")
            store.failTeleportSession(reason: code, attemptId: started.attemptId)
            XCTAssertEqual(store.session?.reasonCode, code)
            XCTAssertEqual(store.session?.error, "AR:\(code)")
            XCTAssertTrue(
                resolvedKeys.contains("ar:session.teleport.error.\(code)"),
                "Expected localized lookup for \(code), saw \(resolvedKeys)"
            )
        }
    }

    func testBlockedTportAliasesClassifyAsBlocked() {
        for raw in ["blocked_tport", "teleport_blocked",
                    "blocked_teleport", "BLOCKED-TPORT"] {
            let classified = TeleportFailurePolicy
                .classifyFailure(raw)
            XCTAssertEqual(classified.reasonCode,
                           TeleportFailurePolicy.codeBlocked)
            XCTAssertTrue(classified.expectedUserError)
            XCTAssertFalse(classified.autoReportEligible)
            XCTAssertFalse(
                classified.message.contains("blocked_tport")
            )
            XCTAssertEqual(
                classified.localizationKey,
                "session.teleport.error.blocked_tport"
            )
        }
    }

    func testUnknownTportTokenIsExpectedGenericRefusal() {
        let classified = TeleportFailurePolicy
            .classifyFailure("some_future_tport")
        XCTAssertEqual(classified.reasonCode,
                       "some_future_tport")
        XCTAssertTrue(classified.expectedUserError)
        XCTAssertFalse(classified.autoReportEligible)
        XCTAssertFalse(
            classified.message.contains("some_future_tport")
        )
        // Canonical table still wins over the generic branch.
        XCTAssertEqual(
            TeleportFailurePolicy
                .classifyFailure("invalid_tport").reasonCode,
            TeleportFailurePolicy.codeInvalidTeleport
        )
        // Non-tport unknown prose stays unexpected.
        let unknown = TeleportFailurePolicy.classifyFailure(
            "Unexpected internal sim failure 0x42"
        )
        XCTAssertNil(unknown.reasonCode)
        XCTAssertFalse(unknown.expectedUserError)
    }
}
