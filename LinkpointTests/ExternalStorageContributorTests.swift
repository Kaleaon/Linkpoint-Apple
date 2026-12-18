// Session 1495 (iOS): XCTest for AssetCacheManager
// external-storage contributor registration (Android
// 5726655a ViewerHost list). UNVERIFIED-ON-APPLE (no
// Xcode in the sandbox that wrote this).
import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ExternalStorageContributorTests: XCTestCase {
    private func makeManager(
        totalLimitBytes: Int64 = 64 * 1024 * 1024,
        contributors: [ExternalStorageContributor] = []
    ) throws -> (AssetCacheManager, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "external-contributors-\(UUID().uuidString)",
                isDirectory: true
            )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        let manager = AssetCacheManager(
            rootDir: root,
            totalLimitBytes: totalLimitBytes,
            externalContributors: contributors
        )
        return (manager, root)
    }

    func testContributorIdsMatchAndroid() {
        XCTAssertEqual(
            AssetCacheManager.contributorFilamatCache,
            "filamat_cache"
        )
        XCTAssertEqual(
            AssetCacheManager.contributorOutfitLookbook,
            "outfit_lookbook"
        )
        XCTAssertEqual(
            AssetCacheManager.contributorBugReports,
            "bug_reports"
        )
        XCTAssertEqual(
            AssetCacheManager.contributorChatLogs,
            "chat_logs"
        )
    }

    func testRegisterReplaceUnregisterAndOrder() throws {
        let (manager, root) = try makeManager()
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertEqual(manager.registeredExternalContributorIds, [])

        manager.registerExternalContributor(
            ExternalStorageContributor(
                id: AssetCacheManager.contributorChatLogs,
                purgePriority: 5,
                bytesUsedProvider: { 500 }
            )
        )
        manager.registerExternalContributor(
            ExternalStorageContributor(
                id: AssetCacheManager.contributorOutfitLookbook,
                purgePriority: 3,
                bytesUsedProvider: { 300 }
            )
        )
        // Re-registering an id replaces, never duplicates.
        manager.registerExternalContributor(
            ExternalStorageContributor(
                id: AssetCacheManager.contributorChatLogs,
                purgePriority: 5,
                bytesUsedProvider: { 700 }
            )
        )
        XCTAssertEqual(
            manager.registeredExternalContributorIds,
            [
                AssetCacheManager.contributorOutfitLookbook,
                AssetCacheManager.contributorChatLogs,
            ]
        )
        XCTAssertEqual(
            manager.externalContributorBytes()[
                AssetCacheManager.contributorChatLogs
            ],
            700
        )
        XCTAssertEqual(manager.externalContributorsTotalBytes(), 1_000)

        manager.unregisterExternalContributor(
            id: AssetCacheManager.contributorOutfitLookbook
        )
        XCTAssertEqual(
            manager.registeredExternalContributorIds,
            [AssetCacheManager.contributorChatLogs]
        )
    }

    func testBytesClampAndPerGridMerge() throws {
        let (manager, root) = try makeManager(contributors: [
            ExternalStorageContributor(
                id: "negative",
                purgePriority: 1,
                bytesUsedProvider: { -50 },
                perGridBytesProvider: { ["grid": -10] }
            ),
            ExternalStorageContributor(
                id: AssetCacheManager.contributorChatLogs,
                purgePriority: 5,
                bytesUsedProvider: { 100 },
                perGridBytesProvider: { ["agni": 40, "beta": 2] }
            ),
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        let bytes = manager.externalContributorBytes()
        XCTAssertEqual(bytes["negative"], 0)
        XCTAssertEqual(
            bytes[AssetCacheManager.contributorChatLogs],
            142
        )
        let overview = manager.overview()
        XCTAssertEqual(overview.externalContributorBytes, bytes)
        XCTAssertEqual(overview.externalContributorsTotalBytes, 142)
        // Contributor bytes stay beside, not inside, the
        // bucket total (Android shared-bytes reporting).
        XCTAssertEqual(
            overview.totalBytesUsed,
            overview.buckets.reduce(0) { $0 + $1.bytesUsed }
        )
    }

    func testReclaimPriorityOrderAndRemainingCap() throws {
        var asked: [(String, Int64)] = []
        func contributor(
            _ id: String,
            _ priority: Int,
            _ frees: Int64
        ) -> ExternalStorageContributor {
            ExternalStorageContributor(
                id: id,
                purgePriority: priority,
                bytesUsedProvider: { frees },
                reclaimer: { bytesToFree in
                    asked.append((id, bytesToFree))
                    return PurgeResult(
                        filesRemoved: 1,
                        bytesFreed: min(frees, bytesToFree)
                    )
                }
            )
        }
        let (manager, root) = try makeManager(contributors: [
            contributor(AssetCacheManager.contributorChatLogs, 5, 400),
            contributor(AssetCacheManager.contributorBugReports, 4, 400),
            contributor(
                AssetCacheManager.contributorOutfitLookbook, 3, 400
            ),
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        // Lookbook (3) first, then bug reports (4) asked
        // only for the remainder; chat logs (5) untouched.
        let result = manager.reclaimExternalStorageContributors(500)
        XCTAssertEqual(result.bytesFreed, 500)
        XCTAssertEqual(result.filesRemoved, 2)
        XCTAssertEqual(asked.map(\.0), [
            AssetCacheManager.contributorOutfitLookbook,
            AssetCacheManager.contributorBugReports,
        ])
        XCTAssertEqual(asked.map(\.1), [500, 100])

        asked = []
        XCTAssertEqual(
            manager.reclaimExternalStorageContributors(0).bytesFreed,
            0
        )
        XCTAssertTrue(asked.isEmpty)
    }

    func testEnforceGlobalBudgetCountsContributors() throws {
        var reclaimed: Int64 = 0
        let (manager, root) = try makeManager(
            totalLimitBytes: 1_000,
            contributors: [
                ExternalStorageContributor(
                    id: AssetCacheManager.contributorChatLogs,
                    purgePriority: 5,
                    bytesUsedProvider: { 1_500 },
                    reclaimer: { bytesToFree in
                        reclaimed = bytesToFree
                        return PurgeResult(
                            filesRemoved: 1,
                            bytesFreed: bytesToFree
                        )
                    }
                ),
            ]
        )
        defer { try? FileManager.default.removeItem(at: root) }

        // Buckets are empty; the contributor alone puts
        // the manager 500 bytes over the global limit.
        manager.enforceGlobalBudget()
        XCTAssertEqual(reclaimed, 500)
    }

    @MainActor
    func testOwnerFactoriesAndHostHold() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "external-contributor-owners-\(UUID().uuidString)",
                isDirectory: true
            )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName =
            "com.linkpoint.tests.contrib.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let chat = ChatLogStore(
            rootDir: root.appendingPathComponent("chat_logs")
        )
        chat.appendBatch(
            accountKey: "agni_alice",
            records: (0 ..< 10).map { index in
                ChatLogRecord(
                    timestampMs: Int64(index),
                    channelKey: "local",
                    channelLabel: "Local Chat",
                    senderName: "Alice",
                    message: String(repeating: "x", count: 200),
                    outgoing: false
                )
            }
        )
        let social = SocialChatStore(
            chatLogStore: chat,
            muteDefaults: defaults
        )
        let commerce = CommerceInventoryStore(
            outfitLookbookStore: OutfitLookbookStore(
                defaults: defaults,
                rootDirectory: root.appendingPathComponent("lookbook")
            )
        )
        let bugReporter = AutoBugReporter()

        let contributors = [
            commerce.outfitLookbookExternalStorageContributor(),
            bugReporter.bugReportsExternalStorageContributor(),
            social.chatLogExternalStorageContributor(),
        ]
        XCTAssertEqual(
            contributors.map(\.id),
            ["outfit_lookbook", "bug_reports", "chat_logs"]
        )
        XCTAssertEqual(contributors.map(\.purgePriority), [3, 4, 5])
        XCTAssertGreaterThan(contributors[2].bytesUsedProvider(), 0)
        XCTAssertEqual(contributors[0].bytesUsedProvider(), 0)

        // The rendering store holds registrations for the
        // next per-account manager; re-registering the
        // same owners (a repeated host onAppear) does
        // not duplicate them.
        let rendering = RenderingSettingsStore()
        rendering.registerExternalStorageContributors(contributors)
        rendering.registerExternalStorageContributors(contributors)
        XCTAssertEqual(
            rendering.registeredExternalContributorIds,
            ["outfit_lookbook", "bug_reports", "chat_logs"]
        )

        // A storeless social owner registers as zero.
        let storeless = SocialChatStore(
            chatLogStore: nil,
            muteDefaults: defaults
        )
        let zero = storeless.chatLogExternalStorageContributor()
        XCTAssertEqual(zero.bytesUsedProvider(), 0)
        XCTAssertEqual(zero.reclaimer(100).bytesFreed, 0)
    }
}
