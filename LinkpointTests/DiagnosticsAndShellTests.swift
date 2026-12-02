import Foundation
import XCTest
#if canImport(LinkpointCore)
@testable import LinkpointCore
#else
@testable import Linkpoint
#endif

final class DiagnosticsAndShellTests: XCTestCase {

    // MARK: - ReportRedactor (docs/BUG-REPORTING-IOS.md T9 vectors)

    func testReportRedactorScrubsCredentialsAndHeaders() {
        let dirty = """
        login password=superSecret123&session-id=abc-123
        secure-session-id = 99887766
        config api_key "k-1-secret"
        Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig
        Authorization: Basic dXNlcjpwYXNz
        GET https://grid.example/cap?session_id=deadbeef-0001 HTTP/1.1
        frame #1 token: tok_live_987654
        """
        let clean = ReportRedactor.redact(dirty)
        XCTAssertFalse(clean.contains("superSecret123"))
        XCTAssertFalse(clean.contains("abc-123"))
        XCTAssertFalse(clean.contains("99887766"))
        XCTAssertFalse(clean.contains("k-1-secret"))
        XCTAssertFalse(clean.contains("eyJhbGciOiJIUzI1NiJ9"))
        XCTAssertFalse(clean.contains("dXNlcjpwYXNz"))
        XCTAssertFalse(clean.contains("deadbeef-0001"))
        XCTAssertFalse(clean.contains("tok_live_987654"))
        XCTAssertTrue(clean.contains("REDACTED"))

        let redactedContext = ReportRedactor.redactMap([
            "grid": "agni",
            "avatar": "Test Resident",
            "sessionId": "sensitive-session-uuid",
            "note": "password=myPass123"
        ])
        XCTAssertEqual(redactedContext["grid"], "agni")
        XCTAssertEqual(redactedContext["avatar"], "Test Resident")
        XCTAssertEqual(redactedContext["sessionId"], "REDACTED")
        XCTAssertEqual(redactedContext["note"], "password=REDACTED")
    }

    // MARK: - DiagnosticsLogBuffer, AutoBugReporter & SHA-256 Fingerprints

    func testDiagnosticsLogBufferRingAndBugReportSchemaV1() throws {
        let buffer = DiagnosticsLogBuffer()
        for i in 1...350 {
            buffer.add("I/test: line \(i)")
        }
        XCTAssertEqual(buffer.size, 300)
        let tail = buffer.tail(200)
        XCTAssertEqual(tail.count, 200)
        XCTAssertEqual(tail.first, "I/test: line 151")
        XCTAssertEqual(tail.last, "I/test: line 350")

        let report = BugReport(
            id: "r-1",
            epochMs: 1_700_000_000_000,
            platform: "ios",
            appVersion: "2.0.0",
            kind: .manual,
            title: "Test report",
            detail: "Details",
            logTail: ["I/app: started"],
            context: ["grid": "agni"]
        )
        let encoded = try JSONEncoder().encode(report)
        let decoded = try JSONDecoder().decode(BugReport.self, from: encoded)
        XCTAssertEqual(decoded.schema, 1)
        XCTAssertEqual(decoded.id, "r-1")
        XCTAssertEqual(decoded.platform, "ios")
        XCTAssertEqual(decoded.kind, .manual)
    }

    func testAutoBugReporterEndpointValidationFingerprintsAndBreadcrumbs() {
        XCTAssertTrue(AutoBugReporter.isValidEndpoint("https://linkpoint-reports.vercel.app/report"))
        XCTAssertTrue(AutoBugReporter.isValidEndpoint("http://127.0.0.1:8787/report"))
        XCTAssertTrue(AutoBugReporter.isValidEndpoint("http://localhost:8787/report"))
        XCTAssertFalse(AutoBugReporter.isValidEndpoint("http://example.com/report"))
        XCTAssertFalse(AutoBugReporter.isValidEndpoint(""))

        // Verify SHA-256 first-12-bytes (24 hex chars) matches reference SHA-256("ERROR|NSError|Socket closed").
        let fp = AutoBugReporter.fingerprint(
            kind: .error,
            exceptionClass: "NSError",
            title: "Socket closed",
            detail: "Connection reset by peer"
        )
        XCTAssertEqual(fp.count, 24)
        XCTAssertEqual(fp, "b7364ed65e4af485fe1fe28e")

        let reporter = AutoBugReporter(reporter: .shared)
        for i in 1...65 {
            reporter.recordBreadcrumb(category: "test", message: "crumb \(i) token=secret\(i)")
        }
        let crumbs = reporter.breadcrumbs
        XCTAssertEqual(crumbs.count, 60)
        XCTAssertEqual(crumbs.first?.message, "crumb 6 token=REDACTED")
        XCTAssertEqual(crumbs.last?.message, "crumb 65 token=REDACTED")
    }

    // MARK: - TeleportSession & AccessibilityRemap

    func testTeleportSessionEpochGuardAndDisconnectedRetry() {
        let store = TeleportSessionStore()
        let first = store.startTeleportSession(destination: "Ahern (128, 128, 30)")
        XCTAssertEqual(first.attemptId, 1)
        XCTAssertEqual(first.phase, .initiating)

        let second = store.startTeleportSession(destination: "Welcome Hub (100, 200, 35)")
        XCTAssertEqual(second.attemptId, 2)

        // Stale failure from attempt 1 must not clobber attempt 2.
        store.failTeleportSession(reason: "Stale timeout", attemptId: first.attemptId)
        XCTAssertEqual(store.session?.phase, .initiating)
        XCTAssertEqual(store.session?.attemptId, second.attemptId)

        // Matching attempt failure transitions to .failed; disconnected retry fails synchronously.
        store.failTeleportSession(reason: "Region offline", attemptId: second.attemptId)
        XCTAssertEqual(store.session?.phase, .failed)

        var launched = false
        store.retryTeleport(isConnected: false) { _, _ in launched = true }
        XCTAssertFalse(launched)
        XCTAssertEqual(store.session?.phase, .failed)
    }

    func testAccessibilityRemapConflictDetection() {
        let forward = AccessibilityRemapAction.avatarActions[0]
        let backward = AccessibilityRemapAction.avatarActions[1]
        let table = AccessibilityRemapTable.default
            .withKey("KeyW", for: forward)
            .withKey("KeyW", for: backward)
        XCTAssertTrue(table.hasConflict)
        XCTAssertEqual(table.conflicts().first?.key, "KeyW")
    }

    // MARK: - Simulator App-Host Integration Tests (Xcode Linkpoint.app Host)

    #if !canImport(LinkpointCore) && canImport(UIKit)
    @MainActor
    func testAppBundleMetadataAndSessionBridgeInitialization() {
        let info = Bundle.main.infoDictionary ?? [:]
        XCTAssertEqual(info["CFBundleIdentifier"] as? String, "app.linkpoint.viewer")
        XCTAssertEqual(info["CFBundleExecutable"] as? String, "Linkpoint")
        XCTAssertEqual(info["CFBundleShortVersionString"] as? String, "2.0.0")
        XCTAssertNotNil(info["UILaunchScreen"])

        let bridge = SessionBridge()
        XCTAssertEqual(bridge.state, .idle)
        XCTAssertFalse(SessionBridge.grids.isEmpty)

        // External SLurl while idle populates pendingLoginDestination and startLocation.
        let handled = bridge.handleExternalSlurl("secondlife://Welcome%20Hub/100/200/35")
        XCTAssertTrue(handled)
        XCTAssertEqual(
            bridge.pendingLoginDestination,
            SlurlDestination(region: "Welcome Hub", x: 100, y: 200, z: 35, gridHost: nil)
        )
        XCTAssertEqual(bridge.startLocation, "uri:Welcome Hub&100&200&35")
        bridge.consumePendingLoginDestination()
        XCTAssertNil(bridge.pendingLoginDestination)

        // Non-SLurl links are ignored cleanly.
        XCTAssertFalse(bridge.handleExternalSlurl("https://example.com/not-a-slurl"))
    }
    #endif
}
