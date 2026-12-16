// Mirror cycle 599 — canonical catalog order guardrail.
// Pure sequence tests plus a raw-order read of
// Localizable.xcstrings (JSONSerialization would lose
// key order, so the raw text is scanned for top-level
// entry keys at their fixed four-space indent).

#if canImport(LinkpointCore)
    @testable import LinkpointCore
    @testable import LinkpointTestContracts
#else
    @testable import Linkpoint
#endif
import XCTest

final class CanonicalCatalogOrderPolicyTests: XCTestCase {
    func testSortedKeysAreCanonical() {
        XCTAssertTrue(CanonicalCatalogOrderPolicy.isCanonical(
            ["camera.preset", "chat_action_back_cd", "common.done", "world.toggle_run"]
        ))
        XCTAssertTrue(CanonicalCatalogOrderPolicy.isCanonical([]))
        XCTAssertTrue(CanonicalCatalogOrderPolicy.isCanonical(["only"]))
    }

    func testInversionIsReportedWithIndex() {
        let violations = CanonicalCatalogOrderPolicy.violations(
            in: ["world.toggle_run", "shell.language.share_explainer"]
        )
        XCTAssertEqual(violations.count, 1)
        XCTAssertEqual(violations[0].kind, .outOfOrder)
        XCTAssertEqual(violations[0].index, 1)
        XCTAssertEqual(violations[0].previous, "world.toggle_run")
    }

    func testDuplicatesFailEvenWhenAdjacentSorted() {
        // Origin defect not copied: Android --check let
        // equal neighbours pass.
        let violations = CanonicalCatalogOrderPolicy.violations(
            in: ["a.key", "a.key", "b.key"]
        )
        XCTAssertEqual(violations.map(\.kind), [.duplicate])
        XCTAssertFalse(CanonicalCatalogOrderPolicy.isCanonical(["a.key", "a.key"]))
    }

    func testNonAdjacentDuplicateFails() {
        let violations = CanonicalCatalogOrderPolicy.violations(
            in: ["b.key", "a.key", "b.key"]
        )
        XCTAssertEqual(violations.map(\.kind), [.outOfOrder, .duplicate])
    }

    func testEmptyKeyFails() {
        XCTAssertEqual(
            CanonicalCatalogOrderPolicy.violations(in: ["a.key", ""]).map(\.kind),
            [.emptyKey]
        )
    }

    func testCodepointOrderIsCaseAndPunctuationExact() {
        XCTAssertTrue(CanonicalCatalogOrderPolicy.precedes("Zebra", "apple"))
        XCTAssertTrue(CanonicalCatalogOrderPolicy.precedes("shell.login", "shell_login"))
        XCTAssertFalse(CanonicalCatalogOrderPolicy.precedes("a.key", "a.key"))
    }

    func testCanonicalOrderIsIdempotentAndCanonical() {
        let messy = ["world.toggle_run", "common.done", "common.done", "", "camera.preset"]
        let fixed = CanonicalCatalogOrderPolicy.canonicalOrder(messy)
        XCTAssertEqual(fixed, ["camera.preset", "common.done", "world.toggle_run"])
        XCTAssertTrue(CanonicalCatalogOrderPolicy.isCanonical(fixed))
        XCTAssertEqual(CanonicalCatalogOrderPolicy.canonicalOrder(fixed), fixed)
    }

    func testLocaleOrder() {
        XCTAssertTrue(CanonicalCatalogOrderPolicy.isCanonicalLocaleOrder(["en", "fr", "ja"]))
        XCTAssertFalse(CanonicalCatalogOrderPolicy.isCanonicalLocaleOrder(["fr", "en", "ja"]))
    }

    func testShippedCatalogKeysAreCanonicallyOrdered() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let raw = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/Localizable.xcstrings"),
            encoding: .utf8
        )
        var keys: [String] = []
        for line in raw.split(separator: "\n") {
            // Top-level entries sit at four-space indent:
            //     "some.key": {
            guard line.hasPrefix("    \"") else { continue }
            let rest = line.dropFirst(5)
            guard let close = rest.firstIndex(of: "\""),
                  rest[rest.index(after: close)...].hasPrefix(": {") else { continue }
            keys.append(String(rest[..<close]))
        }
        XCTAssertGreaterThanOrEqual(keys.count, 1999)
        XCTAssertEqual(Set(keys).count, keys.count, "duplicate catalog keys")
        let violations = CanonicalCatalogOrderPolicy.violations(in: keys)
        XCTAssertTrue(violations.isEmpty,
                      "catalog out of canonical order: \(violations.prefix(3))")
    }
}
