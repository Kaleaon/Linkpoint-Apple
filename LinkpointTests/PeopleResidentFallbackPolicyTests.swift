import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 776 (iOS), staged c766: Android c719f72a vectors.
final class PeopleResidentFallbackPolicyTests: XCTestCase {
    private func name(_ value: String?, hide: Bool = false) -> String {
        PeopleResidentFallbackPolicy.displayName(
            value, hideNames: hide,
            residentFallback: "Resident", aResidentFallback: "A resident"
        )
    }

    func testPresentNameWins() {
        XCTAssertEqual(name("Kal"), "Kal")
        XCTAssertEqual(name("  Kal  "), "Kal")
    }

    func testEmptyAndBlankFallBack() {
        XCTAssertEqual(name(nil), "Resident")
        XCTAssertEqual(name(""), "Resident")
        XCTAssertEqual(name("   "), "Resident")
    }

    func testHiddenNamesNeverLeak() {
        XCTAssertEqual(name("Kal", hide: true), "A resident")
        XCTAssertEqual(name(nil, hide: true), "A resident")
        XCTAssertEqual(name("", hide: true), "A resident")
    }
}
