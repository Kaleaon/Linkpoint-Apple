// XCTest mirror, cycle 450 STAGED. Apple proof pending (no Xcode).
import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BuildManifestIntegrityPolicyTests: XCTestCase {
    private static let appSourcesPhaseID = "A1B2C3D4E5F60032"
    private static let testSourcesPhaseID = "A1B2C3D4E5F6020D"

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

    func testRepositoryProjectManifestAudit() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let pbxprojURL = repoRoot
            .appendingPathComponent("Linkpoint", isDirectory: true)
            .appendingPathComponent("Linkpoint.xcodeproj", isDirectory: true)
            .appendingPathComponent("project.pbxproj")
        let linkpointDir = repoRoot.appendingPathComponent("Linkpoint", isDirectory: true)
        let testsDir = repoRoot.appendingPathComponent("LinkpointTests", isDirectory: true)
        // Test-contract policies live outside LinkpointTests/ but compile
        // into the test target's Sources phase via ../LinkpointTestContracts
        // file references; the audit must scan them as test disk sources.
        let testContractsDir = repoRoot.appendingPathComponent(
            "LinkpointTestContracts", isDirectory: true
        )

        let fm = FileManager.default
        guard fm.isReadableFile(atPath: pbxprojURL.path),
              fm.fileExists(atPath: linkpointDir.path),
              fm.fileExists(atPath: testsDir.path),
              fm.fileExists(atPath: testContractsDir.path) else {
            throw XCTSkip("Repository manifest not accessible at \(pbxprojURL.path)")
        }

        let pbx = try String(contentsOf: pbxprojURL, encoding: .utf8)

        let definedIDs = try captureMatches(
            in: pbx,
            pattern: #"^\t\t([0-9A-F]{16,24})\b[^=]*=\s*\{"#,
            options: [.anchorsMatchLines]
        ).map { $0[0] }

        let referencedIDs = Set(
            try captureMatches(
                in: pbx,
                pattern: #"\b([0-9A-F]{16}|[0-9A-F]{24})\b"#
            ).map { $0[0] }
        )

        var buildFiles: [String: String] = [:]
        for groups in try captureMatches(
            in: pbx,
            pattern: #"^\t\t([0-9A-F]{16,24})\s*/\*[^*]*\*/\s*=\s*\{isa\s*=\s*PBXBuildFile;\s*fileRef\s*=\s*([0-9A-F]{16,24})\b"#,
            options: [.anchorsMatchLines]
        ) {
            buildFiles[groups[0]] = groups[1]
        }

        var fileRefs: [String: String] = [:]
        for groups in try captureMatches(
            in: pbx,
            pattern: #"^\t\t([0-9A-F]{16,24})\s*/\*[^*]*\*/\s*=\s*\{isa\s*=\s*PBXFileReference;.*?path\s*=\s*([^;]+);"#,
            options: [.anchorsMatchLines]
        ) {
            let cleaned = groups[1]
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            fileRefs[groups[0]] = URL(fileURLWithPath: cleaned).lastPathComponent
        }

        let projectSwiftBasenames = Set(fileRefs.values.filter { $0.hasSuffix(".swift") })
        let appDiskSwift = try scanSwiftBasenames(in: linkpointDir, excludingDirectoryNamed: "Frameworks")
        let testDiskSwift = try scanSwiftBasenames(in: testsDir, excludingDirectoryNamed: nil)
            .union(scanSwiftBasenames(in: testContractsDir, excludingDirectoryNamed: nil))
        let diskSwiftBasenames = appDiskSwift.union(testDiskSwift)

        let audit = BuildManifestIntegrityPolicy.audit(
            definedIDs: definedIDs,
            referencedIDs: referencedIDs,
            diskSwiftBasenames: diskSwiftBasenames,
            projectSwiftBasenames: projectSwiftBasenames
        )
        XCTAssertEqual(audit.duplicateObjectIDs, [], "Duplicate PBX object IDs found")
        XCTAssertEqual(audit.danglingReferences, [], "Dangling PBX object ID references found")
        XCTAssertEqual(audit.sourcesMissingFromProject, [], "Disk Swift files missing from project.pbxproj")
        XCTAssertEqual(audit.referencedSourcesMissingOnDisk, [], "project.pbxproj Swift references missing on disk")
        XCTAssertTrue(audit.isClean, "Build manifest audit should be clean")

        let appPhaseSwift = try swiftBasenamesInSourcesPhase(
            phaseID: Self.appSourcesPhaseID,
            pbx: pbx,
            buildFiles: buildFiles,
            fileRefs: fileRefs
        )
        let testPhaseSwift = try swiftBasenamesInSourcesPhase(
            phaseID: Self.testSourcesPhaseID,
            pbx: pbx,
            buildFiles: buildFiles,
            fileRefs: fileRefs
        )

        XCTAssertEqual(
            appDiskSwift.subtracting(appPhaseSwift).sorted(),
            [],
            "Linkpoint/ Swift files missing from app Sources phase \(Self.appSourcesPhaseID)"
        )
        XCTAssertEqual(
            appPhaseSwift.subtracting(appDiskSwift).sorted(),
            [],
            "Unexpected Swift files in app Sources phase \(Self.appSourcesPhaseID)"
        )
        XCTAssertEqual(
            testDiskSwift.subtracting(testPhaseSwift).sorted(),
            [],
            "LinkpointTests/ Swift files missing from test Sources phase \(Self.testSourcesPhaseID)"
        )
        XCTAssertEqual(
            testPhaseSwift.subtracting(testDiskSwift).sorted(),
            [],
            "Unexpected Swift files in test Sources phase \(Self.testSourcesPhaseID)"
        )
        XCTAssertTrue(appPhaseSwift.contains("AppearanceWire148Policy.swift"))
        XCTAssertTrue(testPhaseSwift.contains("AppearanceWire148PolicyTests.swift"))
    }

    private func captureMatches(
        in text: String,
        pattern: String,
        options: NSRegularExpression.Options = []
    ) throws -> [[String]] {
        let regex = try NSRegularExpression(pattern: pattern, options: options)
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        return regex.matches(in: text, options: [], range: range).map { match in
            (1 ..< match.numberOfRanges).map { idx in
                let groupRange = match.range(at: idx)
                return groupRange.location == NSNotFound ? "" : nsText.substring(with: groupRange)
            }
        }
    }

    private func scanSwiftBasenames(
        in directory: URL,
        excludingDirectoryNamed excludedDir: String?
    ) throws -> Set<String> {
        var results = Set<String>()
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return results
        }
        for case let fileURL as URL in enumerator {
            if let excludedDir, fileURL.lastPathComponent == excludedDir {
                enumerator.skipDescendants()
                continue
            }
            if fileURL.pathExtension == "swift" {
                results.insert(fileURL.lastPathComponent)
            }
        }
        return results
    }

    private func swiftBasenamesInSourcesPhase(
        phaseID: String,
        pbx: String,
        buildFiles: [String: String],
        fileRefs: [String: String]
    ) throws -> Set<String> {
        let phasePattern = "\(phaseID)\\s*/\\*[^*]*\\*/\\s*=\\s*\\{\\s*isa\\s*=\\s*PBXSourcesBuildPhase;.*?files\\s*=\\s*\\((.*?)\\);"
        let phaseMatches = try captureMatches(
            in: pbx,
            pattern: phasePattern,
            options: [.dotMatchesLineSeparators]
        )
        let filesBlock = try XCTUnwrap(
            phaseMatches.first?.first,
            "Missing PBXSourcesBuildPhase block for \(phaseID)"
        )
        let buildFileIDs = try captureMatches(
            in: filesBlock,
            pattern: #"\b([0-9A-F]{16}|[0-9A-F]{24})\b"#
        ).map { $0[0] }

        var names = Set<String>()
        for bfID in buildFileIDs {
            if let fileRefID = buildFiles[bfID],
               let name = fileRefs[fileRefID],
               name.hasSuffix(".swift") {
                names.insert(name)
            }
        }
        return names
    }
}
