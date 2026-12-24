// Session 1493 (iOS): XCTest for DeviceTier classification,
// store caps, and propagation to the three bounded stores
// (Android 5726655a). UNVERIFIED-ON-APPLE (no Xcode here).
import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class DeviceTierPolicyTests: XCTestCase {
    private let gib: UInt64 = 1024 * 1024 * 1024
    private let mib: Int64 = 1024 * 1024

    func testClassificationRamBoundaries() {
        // Unknown memory is standard, never constrained
        // (Android positive-only guards).
        XCTAssertEqual(
            DeviceTierPolicy.classify(
                DeviceTierInputs(physicalMemoryBytes: 0)
            ),
            .standard
        )
        XCTAssertEqual(
            DeviceTierPolicy.classify(
                DeviceTierInputs(physicalMemoryBytes: 3 * gib)
            ),
            .constrained
        )
        // Boundary inclusive both ways, Android thresholds.
        XCTAssertEqual(
            DeviceTierPolicy.classify(
                DeviceTierInputs(physicalMemoryBytes: 4 * gib)
            ),
            .constrained
        )
        XCTAssertEqual(
            DeviceTierPolicy.classify(
                DeviceTierInputs(physicalMemoryBytes: 4 * gib + 1)
            ),
            .standard
        )
        XCTAssertEqual(
            DeviceTierPolicy.classify(
                DeviceTierInputs(physicalMemoryBytes: 6 * gib)
            ),
            .standard
        )
        XCTAssertEqual(
            DeviceTierPolicy.classify(
                DeviceTierInputs(physicalMemoryBytes: 8 * gib - 1)
            ),
            .standard
        )
        XCTAssertEqual(
            DeviceTierPolicy.classify(
                DeviceTierInputs(physicalMemoryBytes: 8 * gib)
            ),
            .highEnd
        )
    }

    func testPowerSignalsNeverChangeTierOrCaps() {
        // Thermal / Low Power are runtime power pressure;
        // lowering disk caps deletes data, so they must not
        // reclassify a standard device as constrained.
        let hot = DeviceTierInputs(
            physicalMemoryBytes: 6 * gib,
            isLowPowerModeEnabled: true,
            thermalSeverity: 3
        )
        XCTAssertTrue(hot.isPowerConstrained)
        XCTAssertEqual(DeviceTierPolicy.classify(hot), .standard)
        XCTAssertEqual(DeviceTierPolicy.caps(for: hot), .standard)
        let calm = DeviceTierInputs(physicalMemoryBytes: 6 * gib)
        XCTAssertFalse(calm.isPowerConstrained)
        XCTAssertTrue(
            DeviceTierInputs(
                physicalMemoryBytes: 6 * gib,
                thermalSeverity: 2
            ).isPowerConstrained
        )
        XCTAssertFalse(
            DeviceTierInputs(
                physicalMemoryBytes: 6 * gib,
                thermalSeverity: 1
            ).isPowerConstrained
        )
    }

    func testCapsMatchAndroidDefaults() {
        let constrained = DeviceTierStoreCaps.forTier(.constrained)
        XCTAssertEqual(constrained.chatLogMaxBytes, 1 * mib)
        XCTAssertEqual(constrained.chatLogGlobalMaxBytes, 4 * mib)
        XCTAssertEqual(constrained.outfitLookbookMaxBytes, 4 * mib)
        XCTAssertEqual(constrained.outfitLookbookMaxFilesPerAccount, 64)
        XCTAssertEqual(constrained.bugReportsMaxBytes, 4 * mib)
        // Standard and high-end share the default caps.
        for tier in [DeviceTier.standard, .highEnd] {
            let caps = DeviceTierStoreCaps.forTier(tier)
            XCTAssertEqual(caps.chatLogMaxBytes, 4 * mib)
            XCTAssertEqual(caps.chatLogGlobalMaxBytes, 16 * mib)
            XCTAssertEqual(caps.outfitLookbookMaxBytes, 16 * mib)
            XCTAssertEqual(caps.outfitLookbookMaxFilesPerAccount, 128)
            XCTAssertEqual(caps.bugReportsMaxBytes, 20 * mib)
            XCTAssertGreaterThan(
                caps.chatLogGlobalMaxBytes,
                constrained.chatLogGlobalMaxBytes
            )
        }
        // Store-side constants agree with the policy caps.
        XCTAssertEqual(
            ChatLogStore.constrainedMaxLogBytes,
            constrained.chatLogMaxBytes
        )
        XCTAssertEqual(
            ChatLogStore.constrainedMaxGlobalLogBytes,
            constrained.chatLogGlobalMaxBytes
        )
        XCTAssertEqual(
            OutfitLookbookStore.constrainedMaxTotalBytes,
            constrained.outfitLookbookMaxBytes
        )
        XCTAssertEqual(
            OutfitLookbookStore.constrainedMaxFilesPerAccount,
            constrained.outfitLookbookMaxFilesPerAccount
        )
        XCTAssertEqual(
            AutoBugReporter.constrainedMaxReportsDirBytes,
            constrained.bugReportsMaxBytes
        )
    }

    @MainActor
    func testApplyPropagatesCapsToAllThreeStores() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "device-tier-tests-\(UUID().uuidString)",
                isDirectory: true
            )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "com.linkpoint.tests.tier.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let chat = ChatLogStore(
            rootDir: root.appendingPathComponent("chat_logs")
        )
        let lookbook = OutfitLookbookStore(
            defaults: defaults,
            rootDirectory: root.appendingPathComponent("lookbook")
        )
        let bugReporter = AutoBugReporter()
        // The bug-reports cap is process-global state
        // (DiagnosticsStore); always restore the default.
        defer {
            bugReporter.updateMaxReportsDirBytes(
                AutoBugReporter.defaultMaxReportsDirBytes
            )
        }

        XCTAssertEqual(chat.maxLogBytes, 4 * mib)
        XCTAssertEqual(chat.maxGlobalLogBytes, 16 * mib)
        XCTAssertEqual(lookbook.maxTotalBytes, 16 * mib)
        XCTAssertEqual(lookbook.maxFilesPerAccount, 128)

        let tier = DeviceTierPolicy.applyCurrentDeviceTier(
            chatLogStore: chat,
            outfitLookbookStore: lookbook,
            bugReporter: bugReporter,
            inputs: DeviceTierInputs(physicalMemoryBytes: 3 * gib)
        )
        XCTAssertEqual(tier, .constrained)
        XCTAssertEqual(chat.maxLogBytes, 1 * mib)
        XCTAssertEqual(chat.maxGlobalLogBytes, 4 * mib)
        XCTAssertEqual(lookbook.maxTotalBytes, 4 * mib)
        XCTAssertEqual(lookbook.maxFilesPerAccount, 64)
        XCTAssertEqual(bugReporter.maxReportsDirBytes, 4 * mib)

        // A struct copy shares the caps: updating through
        // one copy is visible through the other.
        let chatCopy = chat
        DeviceTierPolicy.apply(
            .standard,
            chatLogStore: chatCopy,
            outfitLookbookStore: lookbook,
            bugReporter: bugReporter
        )
        XCTAssertEqual(chat.maxLogBytes, 4 * mib)
        XCTAssertEqual(chat.maxGlobalLogBytes, 16 * mib)
        XCTAssertEqual(lookbook.maxTotalBytes, 16 * mib)
        XCTAssertEqual(lookbook.maxFilesPerAccount, 128)
        XCTAssertEqual(bugReporter.maxReportsDirBytes, 20 * mib)

        // Nil stores are skipped, not a crash.
        DeviceTierPolicy.apply(
            .constrained,
            chatLogStore: nil,
            outfitLookbookStore: nil,
            bugReporter: nil
        )
    }

    @MainActor
    func testLaunchWiringAppliesCapsThroughOwners() throws {
        // Session 1494: the host hands the policy the store
        // owners, not the stores. SocialChatStore keeps its
        // chat-log store private; CommerceInventoryStore
        // takes an injected lookbook on a temporary root so
        // enforcement never touches the app container.
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "device-tier-owners-\(UUID().uuidString)",
                isDirectory: true
            )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let suiteName = "com.linkpoint.tests.tier.owners.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let social = SocialChatStore(
            chatLogStore: ChatLogStore(
                rootDir: root.appendingPathComponent("chat_logs")
            ),
            muteDefaults: defaults
        )
        let commerce = CommerceInventoryStore(
            outfitLookbookStore: OutfitLookbookStore(
                defaults: defaults,
                rootDirectory: root.appendingPathComponent("lookbook")
            )
        )
        let bugReporter = AutoBugReporter()
        defer {
            bugReporter.updateMaxReportsDirBytes(
                AutoBugReporter.defaultMaxReportsDirBytes
            )
        }

        XCTAssertEqual(social.chatLogCaps?.maxBytes, 4 * mib)
        XCTAssertEqual(social.chatLogCaps?.maxGlobalBytes, 16 * mib)
        XCTAssertEqual(commerce.outfitLookbookStore.maxTotalBytes, 16 * mib)
        XCTAssertEqual(commerce.outfitLookbookStore.maxFilesPerAccount, 128)

        let tier = DeviceTierPolicy.applyCurrentDeviceTier(
            socialChatStore: social,
            commerceInventoryStore: commerce,
            bugReporter: bugReporter,
            inputs: DeviceTierInputs(physicalMemoryBytes: 3 * gib)
        )
        XCTAssertEqual(tier, .constrained)
        XCTAssertEqual(social.chatLogCaps?.maxBytes, 1 * mib)
        XCTAssertEqual(social.chatLogCaps?.maxGlobalBytes, 4 * mib)
        XCTAssertEqual(commerce.outfitLookbookStore.maxTotalBytes, 4 * mib)
        XCTAssertEqual(commerce.outfitLookbookStore.maxFilesPerAccount, 64)
        XCTAssertEqual(bugReporter.maxReportsDirBytes, 4 * mib)

        // Re-applying the same tier (a repeated host
        // onAppear) leaves every cap exactly where it was.
        DeviceTierPolicy.applyCurrentDeviceTier(
            socialChatStore: social,
            commerceInventoryStore: commerce,
            bugReporter: bugReporter,
            inputs: DeviceTierInputs(physicalMemoryBytes: 3 * gib)
        )
        XCTAssertEqual(social.chatLogCaps?.maxBytes, 1 * mib)
        XCTAssertEqual(commerce.outfitLookbookStore.maxTotalBytes, 4 * mib)
        XCTAssertEqual(bugReporter.maxReportsDirBytes, 4 * mib)

        // Nil owners are skipped, not a crash; a social
        // owner without a chat-log store reports no caps.
        DeviceTierPolicy.applyCurrentDeviceTier(
            socialChatStore: nil,
            commerceInventoryStore: nil,
            bugReporter: nil,
            inputs: DeviceTierInputs(physicalMemoryBytes: 3 * gib)
        )
        let storeless = SocialChatStore(
            chatLogStore: nil,
            muteDefaults: defaults
        )
        XCTAssertNil(storeless.chatLogCaps)
        storeless.applyDeviceTierCaps(.constrained)
        XCTAssertNil(storeless.chatLogCaps)
    }

    func testChatCapLowerEnforcesAndClamps() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "device-tier-chat-\(UUID().uuidString)",
                isDirectory: true
            )
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let chat = ChatLogStore(rootDir: root)
        // Two accounts, each with several sizeable lines.
        for account in ["agni_alice", "agni_bob"] {
            let records = (0 ..< 20).map { index in
                ChatLogRecord(
                    timestampMs: Int64(index),
                    channelKey: "local",
                    channelLabel: "Local Chat",
                    senderName: "Alice",
                    message: String(repeating: "x", count: 200),
                    outgoing: false
                )
            }
            chat.appendBatch(accountKey: account, records: records)
        }
        let before = chat.totalBytesOnDisk()
        XCTAssertGreaterThan(before, 4_000)

        // Lowering the global cap reclaims oldest lines
        // across accounts, keeping at least one line each.
        chat.updateMaxLogBytes(4 * mib, maxGlobalLogBytes: 1_000)
        XCTAssertEqual(chat.maxGlobalLogBytes, 1_000)
        XCTAssertLessThan(chat.totalBytesOnDisk(), before)
        XCTAssertFalse(chat.loadAll(accountKey: "agni_alice").isEmpty)
        XCTAssertFalse(chat.loadAll(accountKey: "agni_bob").isEmpty)

        // Negative caps clamp to zero (disabled), and
        // raising never resurrects trimmed lines.
        let trimmed = chat.totalBytesOnDisk()
        chat.updateMaxLogBytes(-5, maxGlobalLogBytes: -5)
        XCTAssertEqual(chat.maxLogBytes, 0)
        XCTAssertEqual(chat.maxGlobalLogBytes, 0)
        chat.updateMaxLogBytes(4 * mib, maxGlobalLogBytes: 16 * mib)
        XCTAssertEqual(chat.totalBytesOnDisk(), trimmed)
    }

    // Session 1909: tier-scaled upload ingestion caps
    // (Android 3fd3e5a3 DeviceTierTest +
    // AssetUploadIngestionTest vectors).
    func testUploadIngestionCapsScaleByTier() {
        let mib64: Int64 = 1024 * 1024
        let standard = DeviceTierUploadCaps.forTier(.standard)
        XCTAssertEqual(standard.meshMaxBytes, 50 * mib64)
        XCTAssertEqual(standard.imageMaxBytes, 20 * mib64)
        XCTAssertEqual(standard.animationMaxBytes, 10 * mib64)
        XCTAssertEqual(standard.soundMaxBytes, 20 * mib64)
        XCTAssertEqual(standard.materialMaxBytes, 2 * mib64)
        XCTAssertEqual(standard.textMaxBytes, 2 * mib64)
        XCTAssertEqual(
            DeviceTierUploadCaps.forTier(.highEnd), standard)
        for kind in UploadAssetKind.allCases {
            let constrained = AssetUploadLogic
                .maxIngestionBytes(kind: kind, tier: .constrained)
            let standardCap = AssetUploadLogic
                .maxIngestionBytes(kind: kind, tier: .standard)
            let highEnd = AssetUploadLogic
                .maxIngestionBytes(kind: kind, tier: .highEnd)
            XCTAssertTrue(
                constrained > 0 && constrained < standardCap,
                "\(kind)")
            XCTAssertEqual(standardCap, highEnd, "\(kind)")
            XCTAssertEqual(
                standardCap,
                AssetUploadLogic.maxIngestionBytes(kind: kind),
                "\(kind)")
        }
        XCTAssertEqual(
            AssetUploadLogic.maxAnyIngestionBytes(
                tier: .constrained),
            16 * mib64)
        XCTAssertEqual(
            AssetUploadLogic.maxAnyIngestionBytes(
                tier: .standard),
            50 * mib64)
        XCTAssertEqual(
            AssetUploadLogic.maxAnyIngestionBytes(), 50 * mib64)
    }
}
