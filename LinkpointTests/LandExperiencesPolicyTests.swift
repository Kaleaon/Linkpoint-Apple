import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LandExperiencesPolicyTests: XCTestCase {
    func testParcelFlagsMatchLlparcel() {
        XCTAssertEqual(
            LandExperiencesPolicy.parcelFlag(for: .allowed),
            8
        )
        XCTAssertEqual(
            LandExperiencesPolicy.parcelFlag(for: .blocked),
            16
        )
        XCTAssertNil(LandExperiencesPolicy.parcelFlag(for: .key))
    }

    func testListKindsPerScope() {
        XCTAssertEqual(
            LandExperiencesPolicy.listKinds(for: .parcel),
            [.allowed, .blocked]
        )
        XCTAssertEqual(
            LandExperiencesPolicy.listKinds(for: .estate),
            [.key, .allowed, .blocked]
        )
    }

    func testDedupePreservesOrder() {
        let a = UUID()
        let b = UUID()
        XCTAssertEqual(
            LandExperiencesPolicy.deduped([a, b, a]),
            [a, b]
        )
    }

    func testPresentationStates() {
        var state = LandExperiencesPolicy.State()
        XCTAssertEqual(
            LandExperiencesPolicy.presentation(
                state: state,
                canModify: true
            ),
            .unsupported
        )
        state.capabilitiesAvailable = true
        state.loading = true
        XCTAssertEqual(
            LandExperiencesPolicy.presentation(
                state: state,
                canModify: true
            ),
            .loading
        )
        state.loaded = true
        XCTAssertEqual(
            LandExperiencesPolicy.presentation(
                state: state,
                canModify: false
            ),
            .lists(readOnly: true)
        )
    }

    func testValidateAdd() {
        let existing = UUID()
        XCTAssertEqual(
            LandExperiencesPolicy.validateAdd(
                input: "not-a-uuid",
                existing: []
            ),
            .invalidUuid
        )
        XCTAssertEqual(
            LandExperiencesPolicy.validateAdd(
                input: existing.uuidString,
                existing: [existing]
            ),
            .alreadyInList
        )
        let fresh = UUID()
        XCTAssertEqual(
            LandExperiencesPolicy.validateAdd(
                input: " \(fresh.uuidString) ",
                existing: [existing]
            ),
            .valid(fresh)
        )
    }

    func testApplyingAddRemove() {
        let a = UUID()
        let b = UUID()
        XCTAssertEqual(
            LandExperiencesPolicy.applyingAdd(b, to: [a]),
            [a, b]
        )
        XCTAssertEqual(
            LandExperiencesPolicy.applyingAdd(a, to: [a]),
            [a]
        )
        XCTAssertEqual(
            LandExperiencesPolicy.applyingRemove(a, from: [a, b]),
            [b]
        )
    }

    func testLabelKeysAndChipTitle() {
        XCTAssertEqual(
            LandExperiencesPolicy.chipKey(for: .key),
            "parcel.experiences.chip_key"
        )
        XCTAssertEqual(
            LandExperiencesPolicy.helperKey(
                scope: .estate,
                kind: .blocked
            ),
            "parcel.experiences.estate_helper_blocked"
        )
        let title = LandExperiencesPolicy.chipTitle(
            kind: .allowed,
            count: 3
        ) { _ in "Allowed ({count})" }
        XCTAssertEqual(title, "Allowed (3)")
        let degraded = LandExperiencesPolicy.resolve(
            key: LandExperiencesPolicy.tabKey
        ) { $0 }
        XCTAssertEqual(degraded, "Experiences")
    }
}
