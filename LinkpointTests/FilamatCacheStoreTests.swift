// Session 1496: bounded filamat cache store (Android
// MobileMaterialCompiler cache half, 5726655a).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class FilamatCacheStoreTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "filamat-cache-tests-\(UUID().uuidString)",
                isDirectory: true
            )
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeStore(
        maxBytes: Int64 = FilamatCacheStore.defaultMaxBytes
    ) -> FilamatCacheStore {
        FilamatCacheStore(directory: root, maxBytes: maxBytes)
    }

    private func write(
        _ name: String,
        bytes: Int,
        ageSeconds: TimeInterval
    ) throws {
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        let url = root.appendingPathComponent(name)
        try Data(count: bytes).write(to: url)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-ageSeconds)],
            ofItemAtPath: url.path
        )
    }

    private func exists(_ name: String) -> Bool {
        FileManager.default.fileExists(
            atPath: root.appendingPathComponent(name).path
        )
    }

    func testCapsMatchAndroidDeviceTier() {
        XCTAssertEqual(
            FilamatCacheStore.defaultMaxBytes,
            16 * 1024 * 1024
        )
        XCTAssertEqual(
            FilamatCacheStore.constrainedMaxBytes,
            6 * 1024 * 1024
        )
        XCTAssertEqual(
            DeviceTierStoreCaps.standard.filamatCacheMaxBytes,
            FilamatCacheStore.defaultMaxBytes
        )
        XCTAssertEqual(
            DeviceTierStoreCaps.constrained.filamatCacheMaxBytes,
            FilamatCacheStore.constrainedMaxBytes
        )
        XCTAssertEqual(
            DeviceTierStoreCaps.forTier(.highEnd)
                .filamatCacheMaxBytes,
            FilamatCacheStore.defaultMaxBytes
        )
    }

    func testAbsentDirectoryReportsZeroAndReclaimsNothing() {
        let store = makeStore()
        XCTAssertEqual(store.totalBytes(), 0)
        XCTAssertEqual(store.reclaimBytes(1024).bytesFreed, 0)
        XCTAssertEqual(store.enforceBudget(), 0)
        XCTAssertEqual(
            store.pruneStale(
                activeTargetTag: "metal",
                filamentVersion: "1.81.1"
            ),
            0
        )
        XCTAssertNil(store.data(fileName: "prim_metal_v1_a.filamat"))
    }

    func testUpdateCapClampsAndEnforcesOldestFirst() throws {
        try write("a_metal_v1_1.filamat", bytes: 600, ageSeconds: 300)
        try write("b_metal_v1_2.filamat", bytes: 600, ageSeconds: 200)
        try write("c_metal_v1_3.filamat", bytes: 600, ageSeconds: 100)
        let store = makeStore()
        XCTAssertEqual(store.totalBytes(), 1800)

        store.updateMaxCacheBytes(1024)
        XCTAssertEqual(store.maxCacheBytes, 1024)
        XCTAssertFalse(exists("a_metal_v1_1.filamat"))
        XCTAssertFalse(exists("b_metal_v1_2.filamat"))
        XCTAssertTrue(exists("c_metal_v1_3.filamat"))

        // Zero disables enforcement (Android early return),
        // it does not delete everything.
        store.updateMaxCacheBytes(-5)
        XCTAssertEqual(store.maxCacheBytes, 0)
        XCTAssertTrue(exists("c_metal_v1_3.filamat"))
    }

    func testStoreProtectsJustWrittenAndRejectsBadNames() throws {
        let store = makeStore(maxBytes: 700)
        try write("old_metal_v1_1.filamat", bytes: 600, ageSeconds: 100)
        let url = try store.store(
            Data(count: 600),
            fileName: "new_metal_v1_2.filamat"
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(exists("old_metal_v1_1.filamat"))
        XCTAssertEqual(
            store.data(fileName: "new_metal_v1_2.filamat")?.count,
            600
        )
        XCTAssertThrowsError(
            try store.store(Data(count: 1), fileName: "../evil.filamat")
        )
        XCTAssertThrowsError(
            try store.store(Data(count: 1), fileName: "not-a-cache.bin")
        )
        XCTAssertNil(store.data(fileName: "../evil.filamat"))
    }

    func testPruneStaleAndReclaimTmpFirst() throws {
        try write("leftover.filamat.abc.tmp", bytes: 300, ageSeconds: 50)
        try write("stale_opengl_v1_1.filamat", bytes: 400, ageSeconds: 400)
        try write("keep_metal_v1.81.1_2.filamat", bytes: 400, ageSeconds: 300)
        let store = makeStore()

        let pruned = store.pruneStale(
            activeTargetTag: "metal",
            filamentVersion: "1.81.1"
        )
        XCTAssertEqual(pruned, 2)
        XCTAssertTrue(exists("keep_metal_v1.81.1_2.filamat"))

        try write("x.filamat.def.tmp", bytes: 200, ageSeconds: 10)
        try write("older_metal_v1.81.1_3.filamat", bytes: 500, ageSeconds: 500)
        let result = store.reclaimBytes(200)
        XCTAssertEqual(result.filesRemoved, 1)
        XCTAssertEqual(result.bytesFreed, 200)
        XCTAssertFalse(exists("x.filamat.def.tmp"))
        XCTAssertTrue(exists("older_metal_v1.81.1_3.filamat"))
    }

    func testContributorAndFileName() throws {
        let store = makeStore()
        try write("a_metal_v1_1.filamat", bytes: 512, ageSeconds: 10)
        let contributor = store.externalStorageContributor()
        XCTAssertEqual(contributor.id, "filamat_cache")
        XCTAssertEqual(contributor.purgePriority, 2)
        XCTAssertEqual(contributor.bytesUsedProvider(), 512)
        XCTAssertEqual(contributor.reclaimer(512).bytesFreed, 512)
        XCTAssertEqual(contributor.bytesUsedProvider(), 0)

        XCTAssertEqual(
            FilamatCacheStore.cacheFileName(
                name: "prim lit",
                targetTag: "Metal",
                filamentVersion: "1.81.1",
                sourceHash: "AB12"
            ),
            "prim_lit_metal_v1.81.1_ab12.filamat"
        )
        XCTAssertTrue(
            FilamatCacheStore.isValidCacheFileName(
                "prim_metal_v1_ab.filamat"
            )
        )
        XCTAssertFalse(
            FilamatCacheStore.isValidCacheFileName(".hidden.filamat")
        )
    }
}
