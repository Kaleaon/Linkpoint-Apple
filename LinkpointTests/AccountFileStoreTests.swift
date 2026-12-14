import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AccountFileStoreTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("AccountFileStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        tempRoot = nil
        try super.tearDownWithError()
    }

    // MARK: - Sanitization policies

    func testPreserveUnderscoreRunsSanitizationPolicy() {
        XCTAssertEqual(
            AccountFileStore.sanitize("a  b", policy: .preserveUnderscoreRuns),
            "a__b"
        )
        XCTAssertEqual(
            AccountFileStore.sanitize("a___b", policy: .preserveUnderscoreRuns),
            "a___b"
        )
        XCTAssertEqual(
            AccountFileStore.sanitize("a/b\\c", policy: .preserveUnderscoreRuns),
            "a_b_c"
        )
        XCTAssertEqual(
            AccountFileStore.sanitize("Ab-3_x.y", policy: .preserveUnderscoreRuns),
            "Ab-3_x.y"
        )
        XCTAssertEqual(
            AccountFileStore.sanitize("  lead", policy: .preserveUnderscoreRuns),
            "__lead"
        )
    }

    func testCollapseUnderscoreRunsSanitizationPolicy() {
        XCTAssertEqual(
            AccountFileStore.sanitize("a  b", policy: .collapseUnderscoreRuns),
            "a_b"
        )
        XCTAssertEqual(
            AccountFileStore.sanitize("a___b", policy: .collapseUnderscoreRuns),
            "a_b"
        )
        XCTAssertEqual(
            AccountFileStore.sanitize("a/b\\c", policy: .collapseUnderscoreRuns),
            "a_b_c"
        )
        XCTAssertEqual(
            AccountFileStore.sanitize("a  b  c", policy: .collapseUnderscoreRuns),
            "a_b_c"
        )
        XCTAssertEqual(
            AccountFileStore.sanitize("Ab-3_x.y", policy: .collapseUnderscoreRuns),
            "Ab-3_x.y"
        )
        XCTAssertEqual(
            AccountFileStore.sanitize("  lead", policy: .collapseUnderscoreRuns),
            "_lead"
        )
    }

    func testPathTraversalPrevention() {
        let preserved = AccountFileStore.sanitize("../../x", policy: .preserveUnderscoreRuns)
        XCTAssertEqual(preserved, ".._.._x")
        XCTAssertFalse(preserved.contains("/"))
        XCTAssertFalse(preserved.contains("\\"))

        let collapsed = AccountFileStore.sanitize("../../x", policy: .collapseUnderscoreRuns)
        XCTAssertEqual(collapsed, ".._.._x")
        XCTAssertFalse(collapsed.contains("/"))
        XCTAssertFalse(collapsed.contains("\\"))

        let store = AccountFileStore(
            category: "camera",
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: tempRoot
        )
        let dir = store.directory(gridKey: "../../escape", name: "..\\..\\avatar")
        XCTAssertNotNil(dir)
        if let dir {
            let expectedCategoryDir = tempRoot
                .appendingPathComponent("linkpoint", isDirectory: true)
                .appendingPathComponent("camera", isDirectory: true)
                .standardizedFileURL.path
            XCTAssertTrue(dir.standardizedFileURL.path.hasPrefix(expectedCategoryDir + "/"))
            XCTAssertEqual(dir.lastPathComponent, ".._.._escape_.._.._avatar")
        }
    }

    func testDotOnlySegmentRejectionAndContainment() {
        for dotOnly in [".", "..", "...", ""] {
            XCTAssertEqual(
                AccountFileStore.sanitize(dotOnly, policy: .preserveUnderscoreRuns),
                "default"
            )
            XCTAssertEqual(
                AccountFileStore.sanitize(dotOnly, policy: .collapseUnderscoreRuns),
                "default"
            )
        }

        // Valid names containing dots remain unchanged.
        for valid in ["first.last", "grid.osgrid.org", "a..b"] {
            XCTAssertEqual(
                AccountFileStore.sanitize(valid, policy: .preserveUnderscoreRuns),
                valid
            )
            XCTAssertEqual(
                AccountFileStore.sanitize(valid, policy: .collapseUnderscoreRuns),
                valid
            )
        }

        let store = AccountFileStore(
            category: "client-ao",
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: tempRoot
        )
        let baseDir = tempRoot
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("client-ao", isDirectory: true)
        let basePrefix = baseDir.standardizedFileURL.path + "/"

        for dotOnly in [".", "..", "..."] {
            let singleDir = store.directory(account: dotOnly)
            XCTAssertNotNil(singleDir)
            if let singleDir {
                XCTAssertTrue(singleDir.standardizedFileURL.path.hasPrefix(basePrefix))
                XCTAssertEqual(singleDir.lastPathComponent, "default")
            }

            let pairDir = store.directory(gridKey: dotOnly, name: dotOnly)
            XCTAssertNotNil(pairDir)
            if let pairDir {
                XCTAssertTrue(pairDir.standardizedFileURL.path.hasPrefix(basePrefix))
                XCTAssertEqual(pairDir.lastPathComponent, "default_default")
            }
        }

        // Direct containment helper rejects parent, current, equal, and sibling-prefix URLs.
        XCTAssertTrue(
            AccountFileStore.isContained(
                baseDir.appendingPathComponent("first.last", isDirectory: true),
                within: baseDir
            )
        )
        XCTAssertFalse(
            AccountFileStore.isContained(
                baseDir.appendingPathComponent("..", isDirectory: true),
                within: baseDir
            )
        )
        XCTAssertFalse(
            AccountFileStore.isContained(
                baseDir.appendingPathComponent(".", isDirectory: true),
                within: baseDir
            )
        )
        XCTAssertFalse(AccountFileStore.isContained(baseDir, within: baseDir))
        let sibling = tempRoot
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("client-ao-evil", isDirectory: true)
        XCTAssertFalse(AccountFileStore.isContained(sibling, within: baseDir))
    }

    // MARK: - Store policy delegation

    func testStoreSanitizersMatchDeclaredPolicies() {
        // Legacy stores preserve consecutive underscores.
        XCTAssertEqual(AccessibilitySettingsStore.sanitize("First  Last"), "First__Last")
        XCTAssertEqual(GroupSnoozeStore.sanitize("First  Last"), "First__Last")
        XCTAssertEqual(CameraPresetStore.sanitize("First  Last"), "First__Last")
        XCTAssertEqual(LanguagePreferenceStore.sanitize("First  Last"), "First__Last")
        XCTAssertEqual(AppearanceStore.sanitize("First  Last"), "First__Last")
        XCTAssertEqual(VoiceProcessingSettingsStore.sanitize("First  Last"), "First__Last")
        XCTAssertEqual(AccessibilityRemapStore.sanitize("First  Last"), "First__Last")
        XCTAssertEqual(DirectorStore.sanitize("First  Last"), "First__Last")
        XCTAssertEqual(MotionInterpolationStore.sanitize("First  Last"), "First__Last")
        XCTAssertEqual(RecordingConsentStore.sanitize("First  Last"), "First__Last")
        XCTAssertEqual(WaypointStore.sanitize("First  Last"), "First__Last")
        XCTAssertEqual(ClientAoFile.sanitizeAccount("First  Last"), "First__Last")

        // MacroScriptStore and DiagnosticsStore collapse consecutive underscores.
        XCTAssertEqual(MacroScriptStore.sanitize("First  Last"), "First_Last")
        XCTAssertEqual(
            DiagnosticsStore.fileURL(id: "crash  report")?.lastPathComponent,
            "crash_report.json"
        )
    }

    // MARK: - Directory resolution & file operations

    func testDirectoryAndFileURLStructure() {
        let store = AccountFileStore(
            category: "camera",
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: tempRoot
        )
        let dir = store.directory(gridKey: "agni", name: "Test  Resident")
        let expectedDir = tempRoot
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("camera", isDirectory: true)
            .appendingPathComponent("agni_Test__Resident", isDirectory: true)
        XCTAssertEqual(dir, expectedDir)

        let url = store.fileURL(
            fileName: "camera-presets.txt",
            gridKey: "agni",
            name: "Test  Resident"
        )
        XCTAssertEqual(
            url,
            expectedDir.appendingPathComponent("camera-presets.txt", isDirectory: false)
        )
    }

    func testUTF8SaveLoadExistsAndOverwrite() {
        let store = AccountFileStore(
            category: "language",
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: tempRoot
        )
        let grid = "agni"
        let name = "Alice Resident"
        let file = "language-preference.txt"

        XCTAssertFalse(store.exists(fileName: file, gridKey: grid, name: name))
        XCTAssertNil(store.loadString(fileName: file, gridKey: grid, name: name))

        XCTAssertTrue(store.saveString("locale=en-US\n", fileName: file, gridKey: grid, name: name))
        XCTAssertTrue(store.exists(fileName: file, gridKey: grid, name: name))
        XCTAssertEqual(
            store.loadString(fileName: file, gridKey: grid, name: name),
            "locale=en-US\n"
        )

        XCTAssertTrue(store.saveString("locale=ja-JP\n", fileName: file, gridKey: grid, name: name))
        XCTAssertEqual(
            store.loadString(fileName: file, gridKey: grid, name: name),
            "locale=ja-JP\n"
        )
    }

    func testBinarySaveLoadAndInvalidUTF8ReturnsNilForLoadString() {
        let store = AccountFileStore(
            category: "input",
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: tempRoot
        )
        let grid = "agni"
        let name = "Bob Resident"
        let file = "payload.bin"
        let payload = Data([0xFF, 0xFE, 0x00, 0x42])

        XCTAssertNil(store.loadData(fileName: file, gridKey: grid, name: name))
        XCTAssertTrue(store.saveData(payload, fileName: file, gridKey: grid, name: name))
        XCTAssertTrue(store.exists(fileName: file, gridKey: grid, name: name))
        XCTAssertEqual(store.loadData(fileName: file, gridKey: grid, name: name), payload)
        // Non-UTF-8 bytes must be treated as absent by loadString.
        XCTAssertNil(store.loadString(fileName: file, gridKey: grid, name: name))
    }

    func testListFileNamesAndRemove() {
        let store = AccountFileStore(
            category: "director",
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: tempRoot
        )
        let grid = "agni"
        let name = "Carol Resident"

        // Listing a missing directory returns empty and does not create it.
        XCTAssertEqual(store.listFileNames(gridKey: grid, name: name), [])
        if let dir = store.directory(gridKey: grid, name: name) {
            XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
        }

        // Removing a missing file fails by default, succeeds when missingSucceeds is true.
        XCTAssertFalse(
            store.remove(fileName: "missing.director.json", gridKey: grid, name: name)
        )
        XCTAssertTrue(
            store.remove(
                fileName: "missing.director.json",
                gridKey: grid,
                name: name,
                missingSucceeds: true
            )
        )

        XCTAssertTrue(
            store.saveString("{}", fileName: "beta.director.json", gridKey: grid, name: name)
        )
        XCTAssertTrue(
            store.saveString("{}", fileName: "alpha.director.json", gridKey: grid, name: name)
        )
        XCTAssertEqual(
            store.listFileNames(gridKey: grid, name: name).sorted(),
            ["alpha.director.json", "beta.director.json"]
        )

        XCTAssertTrue(
            store.remove(fileName: "alpha.director.json", gridKey: grid, name: name)
        )
        XCTAssertFalse(
            store.exists(fileName: "alpha.director.json", gridKey: grid, name: name)
        )
        XCTAssertEqual(
            store.listFileNames(gridKey: grid, name: name),
            ["beta.director.json"]
        )
    }

    func testSingleSegmentAccountAndThrowingWrite() throws {
        let store = AccountFileStore(
            category: "client-ao",
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: tempRoot
        )
        let dir = store.directory(account: "../../Test  Resident")
        let expectedDir = tempRoot
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("client-ao", isDirectory: true)
            .appendingPathComponent(".._.._Test__Resident", isDirectory: true)
        XCTAssertEqual(dir, expectedDir)

        let url = store.fileURL(fileName: "ao_profile.txt", account: "../../Test  Resident")
        XCTAssertEqual(url, expectedDir.appendingPathComponent("ao_profile.txt", isDirectory: false))

        XCTAssertNil(store.loadString(fileName: "ao_profile.txt", account: "Test  Resident"))
        try store.saveStringThrowing("v=1\nenabled=true\n", fileName: "ao_profile.txt", account: "Test  Resident")
        XCTAssertEqual(
            store.loadString(fileName: "ao_profile.txt", account: "Test  Resident"),
            "v=1\nenabled=true\n"
        )

        // Writing under a non-directory root throws a real filesystem error.
        let blockingFile = tempRoot.appendingPathComponent("not-a-directory", isDirectory: false)
        try Data("block".utf8).write(to: blockingFile)
        let failingStore = AccountFileStore(
            category: "client-ao",
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: blockingFile
        )
        XCTAssertThrowsError(
            try failingStore.saveStringThrowing("v=1\n", fileName: "ao_profile.txt", account: "Test Resident")
        )
    }

    func testEnsureDirectoryToleratesCaseDifferingExistingDirectory() throws {
        // Legacy uppercase layout already on disk; the canonical
        // lowercase save must land beside it, not throw EEXIST
        // at the `linkpoint` component (Appetize 49083437416).
        let legacy = tempRoot
            .appendingPathComponent("Linkpoint", isDirectory: true)
            .appendingPathComponent("ClientAo", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        let store = AccountFileStore(category: "client-ao", rootDirectory: tempRoot)
        try store.saveStringThrowing(
            "v=1\n", fileName: "ao_profile.txt", account: "Legacy Resident"
        )
        XCTAssertEqual(
            store.loadString(fileName: "ao_profile.txt", account: "Legacy Resident"),
            "v=1\n"
        )
        // The save migrates the legacy folders to the canonical
        // spelling, so the canonical path itself resolves.
        let canonical = tempRoot
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("client-ao", isDirectory: true)
            .appendingPathComponent("Legacy_Resident", isDirectory: true)
            .appendingPathComponent("ao_profile.txt", isDirectory: false)
        XCTAssertTrue(FileManager.default.fileExists(atPath: canonical.path))
    }
}
