// XCTest mirror, cycle 450 STAGED. Apple proof pending (no Xcode).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BuildManifestIntegrityPolicyTests: XCTestCase {
    func testDuplicateIDDetected() { // mac ...12E analogue
        let a = BuildManifestIntegrityPolicy.audit(
            definedIDs: ["A1B2C3D4E5F6012E", "A1B2C3D4E5F6012E"],
            referencedIDs: ["A1B2C3D4E5F6012E"],
            diskSwiftBasenames: [], projectSwiftBasenames: []
        )
        XCTAssertEqual(a.duplicateObjectIDs, ["A1B2C3D4E5F6012E"])
        XCTAssertFalse(a.isClean)
    }

    func testDanglingReferenceDetected() {
        let a = BuildManifestIntegrityPolicy.audit(
            definedIDs: ["A1B2C3D4E5F60001"],
            referencedIDs: ["A1B2C3D4E5F60001", "A1B2C3D4E5F60999"],
            diskSwiftBasenames: [], projectSwiftBasenames: []
        )
        XCTAssertEqual(a.danglingReferences, ["A1B2C3D4E5F60999"])
    }

    func testCycle450Finding() {
        let a = BuildManifestIntegrityPolicy.audit(
            definedIDs: [], referencedIDs: [],
            diskSwiftBasenames: ["PhotoTools.swift", "Poser.swift",
                                 "Package.swift", "Theme.swift"],
            projectSwiftBasenames: ["Theme.swift"]
        )
        XCTAssertEqual(a.sourcesMissingFromProject,
                       ["PhotoTools.swift", "Poser.swift"])
    }

    func testCleanAndIDShape() {
        XCTAssertTrue(BuildManifestIntegrityPolicy.isWellFormedID("A1B2C3D4E5F602B4"))
        XCTAssertFalse(BuildManifestIntegrityPolicy.isWellFormedID("A1B2C3D4E5F602b4"))
        XCTAssertEqual(BuildManifestIntegrityPolicy.nextFreeSuffix(
            definedIDs: ["A1B2C3D4E5F602B3"]
        ), 0x2B4)
    }
}
