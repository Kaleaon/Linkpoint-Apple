import Foundation
import XCTest
#if canImport(CoreTransferable)
    import CoreTransferable
#endif
#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 340 — Android a60b1d1c (v2.0.0.106): ChatLogStore
/// (chat-log filter + plain-text export).
///
/// Every vector below is cross-checked against an independent
/// Python re-implementation of the Kotlin codec (`ChatLogStore.kt`
/// blob 5e2ffc12…, `/tmp/c340-ios-chatlog-vectors.py` — run per
/// session, not committed): the Swift tests pin the same literals
/// the Python model produces from the Kotlin source, so a
/// divergence between the two stores shows up here, not on a
/// device. The file-store tests run over a temp root (the
/// DiskByteCache precedent), never Application Support.
final class ChatLogStoreTests: XCTestCase {
    // MARK: - sanitizeKey (Android sanitizeKey, verbatim)

    func testSanitizeKey() {
        XCTAssertEqual(ChatLogStore.sanitizeKey("First Last@agni"), "first_last_agni")
        XCTAssertEqual(ChatLogStore.sanitizeKey("Agni_Test User"), "agni_test_user")
        XCTAssertEqual(ChatLogStore.sanitizeKey("A/B"), "a_b")
        XCTAssertEqual(ChatLogStore.sanitizeKey("a..b"), "a..b")
        XCTAssertEqual(ChatLogStore.sanitizeKey("Ab-3_x.y"), "ab-3_x.y")
        XCTAssertEqual(ChatLogStore.sanitizeKey("!!!"), "___")
        XCTAssertEqual(ChatLogStore.sanitizeKey(""), "default")
        XCTAssertEqual(ChatLogStore.sanitizeKey("   "), "default")
        XCTAssertEqual(ChatLogStore.sanitizeKey("  spaced  "), "spaced")
        XCTAssertEqual(ChatLogStore.sanitizeKey("Jöhn Dœ"), "j_hn_d_")
        XCTAssertEqual(ChatLogStore.sanitizeKey("."), "default")
        XCTAssertEqual(ChatLogStore.sanitizeKey(".."), "default")
        XCTAssertEqual(ChatLogStore.sanitizeKey("..."), "default")
        XCTAssertEqual(ChatLogStore.sanitizeKey("  ..  "), "default")
        XCTAssertEqual(ChatLogStore.sanitizeKey("first.last"), "first.last")
        XCTAssertEqual(ChatLogStore.sanitizeKey("grid.osgrid.org"), "grid.osgrid.org")
    }

    func testTranscriptDirectoryEnforcesContainmentForDotOnlyAndTraversalKeys() throws {
        let (store, root) = try tempStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let basePrefix = root.standardizedFileURL.path + "/"

        for hostile in ["..", ".", "...", "  ..  ", "../../escape", "a/b\\c"] {
            let dir = store.transcriptDirectory(accountKey: hostile)
            XCTAssertTrue(
                dir.standardizedFileURL.path.hasPrefix(basePrefix),
                "Expected \(dir.standardizedFileURL.path) to stay strictly inside \(basePrefix)"
            )
            XCTAssertNotEqual(dir.lastPathComponent, "..")
            XCTAssertNotEqual(dir.lastPathComponent, ".")
        }
        XCTAssertEqual(store.transcriptDirectory(accountKey: "..").lastPathComponent, "default")
        XCTAssertEqual(store.transcriptDirectory(accountKey: ".").lastPathComponent, "default")
    }

    // MARK: - Codec round-trip (Android encodeRecord / decodeRecord)

    func testEncodeDecodeRoundTrip() {
        let record = ChatLogRecord(
            timestampMs: 1_700_000_000_000,
            channelKey: "im_abc-123",
            channelLabel: "IM · Alice Liddell",
            senderName: "Alice\\Bob",
            message: "tab\there\nnewline\\backslash\rcarriage",
            outgoing: false
        )
        let line = ChatLogStore.encodeRecord(record)
        // CR is stripped on encode; everything else round-trips.
        let decoded = ChatLogStore.decodeRecord(line)
        XCTAssertEqual(decoded?.timestampMs, 1_700_000_000_000)
        XCTAssertEqual(decoded?.channelKey, "im_abc-123")
        XCTAssertEqual(decoded?.channelLabel, "IM · Alice Liddell")
        XCTAssertEqual(decoded?.senderName, "Alice\\Bob")
        XCTAssertEqual(decoded?.message, "tab\there\nnewline\\backslashcarriage")
        XCTAssertEqual(decoded?.outgoing, false)
    }

    func testEncodeOutgoingFlagAndEmptyMessage() {
        let record = ChatLogRecord(
            timestampMs: 42, channelKey: "local", channelLabel: "Local Chat",
            senderName: "You", message: "", outgoing: true
        )
        XCTAssertEqual(
            ChatLogStore.encodeRecord(record),
            "42\tlocal\tLocal Chat\tYou\t1\t"
        )
        XCTAssertEqual(ChatLogStore.decodeRecord("42\tlocal\tLocal Chat\tYou\t1\t")?.message, "")
        // Any non-"1" fifth field decodes as incoming (Kotlin `== "1"`).
        XCTAssertEqual(ChatLogStore.decodeRecord("42\tlocal\tLocal Chat\tYou\t0\tHi")?.outgoing, false)
        XCTAssertEqual(ChatLogStore.decodeRecord("42\tlocal\tLocal Chat\tYou\tyes\tHi")?.outgoing, false)
    }

    func testDecodeRejectsMalformedLines() {
        XCTAssertNil(ChatLogStore.decodeRecord(""))
        XCTAssertNil(ChatLogStore.decodeRecord("   "))
        XCTAssertNil(ChatLogStore.decodeRecord("\t"))
        XCTAssertNil(ChatLogStore.decodeRecord("1\tlocal\tLocal Chat\tAlice\t0"))
        XCTAssertNil(ChatLogStore.decodeRecord("not-a-number\tlocal\tLocal Chat\tAlice\t0\tHi"))
        XCTAssertNil(ChatLogStore.decodeRecord("\tlocal\tLocal Chat\tAlice\t0\tHi"))
        XCTAssertNil(ChatLogStore.decodeRecord("12.5\tlocal\tLocal Chat\tAlice\t0\tHi"))
    }

    func testDecodeAcceptsLeadingPlusTimestampAndIgnoresExtraFields() {
        // Kotlin toLongOrNull accepts a leading "+"; Swift's
        // Int64(_:) does not — the store normalizes it.
        let plus = ChatLogStore.decodeRecord("+42\tlocal\tLocal Chat\tAlice\t0\tHi")
        XCTAssertEqual(plus?.timestampMs, 42)
        // Kotlin takes parts[5] and ignores the rest.
        let extra = ChatLogStore.decodeRecord("42\tlocal\tLocal Chat\tAlice\t0\tHi\textra\tfields")
        XCTAssertEqual(extra?.message, "Hi")
        XCTAssertEqual(extra?.timestampMs, 42)
    }

    func testUnescapeUnknownEscapeDropsBackslash() {
        // Android unesc: an unknown "\x" keeps "x" and drops the
        // backslash; a trailing lone backslash stays literal.
        let line = "42\tlocal\tLocal Chat\tAlice\t0\ta\\qb\\"
        XCTAssertEqual(ChatLogStore.decodeRecord(line)?.message, "aqb\\")
    }

    func testDecodeEscapedTabInMessageField() {
        // An escaped tab inside the message decodes to a real tab.
        let line = "42\tlocal\tLocal Chat\tAlice\t0\ta\\tb"
        XCTAssertEqual(ChatLogStore.decodeRecord(line)?.message, "a\tb")
    }

    // MARK: - channels() (Android channels, LinkedHashMap rule)

    func testChannelsOrderingAndLabelReplacement() {
        let records = [
            ChatLogRecord(timestampMs: 1, channelKey: "local", channelLabel: "Local Chat", senderName: "A", message: "m1", outgoing: false),
            ChatLogRecord(timestampMs: 2, channelKey: "im_x", channelLabel: "IM · Bob", senderName: "B", message: "m2", outgoing: false),
            ChatLogRecord(timestampMs: 3, channelKey: "group_g", channelLabel: "", senderName: "C", message: "m3", outgoing: false),
            ChatLogRecord(timestampMs: 4, channelKey: "local", channelLabel: "Local Chat", senderName: "A", message: "m4", outgoing: false),
            // A renamed group replaces the label but keeps its position.
            ChatLogRecord(timestampMs: 5, channelKey: "group_g", channelLabel: "Group · Renamed", senderName: "C", message: "m5", outgoing: false),
        ]
        let channels = ChatLogStore.channels(records: records)
        XCTAssertEqual(channels.map(\.key), ["all", "local", "im_x", "group_g"])
        XCTAssertEqual(channels.map(\.label), ["All", "Local Chat", "IM · Bob", "Group · Renamed"])
    }

    func testChannelsEmptyLogIsAllOnly() {
        let channels = ChatLogStore.channels(records: [])
        XCTAssertEqual(channels[0].key, "all")
        XCTAssertEqual(channels[0].label, "All")
    }

    // MARK: - filter() (Android filter)

    private var filterRecords: [ChatLogRecord] {
        [
            ChatLogRecord(timestampMs: 1, channelKey: "local", channelLabel: "Local Chat", senderName: "Alice", message: "Hello world", outgoing: false),
            ChatLogRecord(timestampMs: 2, channelKey: "im_bob", channelLabel: "IM · Bob", senderName: "Bob", message: "Secret plans", outgoing: false),
            ChatLogRecord(timestampMs: 3, channelKey: "local", channelLabel: "Local Chat", senderName: "Alice", message: "shouting", outgoing: true),
            ChatLogRecord(timestampMs: 4, channelKey: "group_g", channelLabel: "Group · Builders", senderName: "Carol", message: "Meeting at noon", outgoing: false),
        ]
    }

    func testFilterMatchesMessageSenderAndChannelLabelCaseInsensitively() {
        XCTAssertEqual(ChatLogStore.filter(records: filterRecords, query: "HELLO").count, 1)
        XCTAssertEqual(ChatLogStore.filter(records: filterRecords, query: "alice").count, 2)
        XCTAssertEqual(ChatLogStore.filter(records: filterRecords, query: "builders").count, 1)
        XCTAssertEqual(ChatLogStore.filter(records: filterRecords, query: "  SECRET  ").count, 1)
        XCTAssertEqual(ChatLogStore.filter(records: filterRecords, query: "zzz").count, 0)
    }

    func testFilterChannelGateAndEmptyQuery() {
        XCTAssertEqual(ChatLogStore.filter(records: filterRecords, query: "", channelKey: "local").count, 2)
        XCTAssertEqual(ChatLogStore.filter(records: filterRecords, query: "", channelKey: "all").count, 4)
        XCTAssertEqual(ChatLogStore.filter(records: filterRecords, query: "alice", channelKey: "im_bob").count, 0)
        XCTAssertEqual(ChatLogStore.filter(records: filterRecords, query: "bob", channelKey: "im_bob").count, 1)
    }

    // MARK: - formatPlainTextExport (Android formatPlainTextExport)

    func testFormatPlainTextExport() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let stamp = formatter.string(from: Date(timeIntervalSince1970: 1_700_000_000))
        let records = [
            ChatLogRecord(timestampMs: 1_700_000_000_000, channelKey: "local", channelLabel: "Local Chat", senderName: "Alice", message: "Hello", outgoing: false),
            ChatLogRecord(timestampMs: 1_700_000_000_000, channelKey: "local", channelLabel: "Local Chat", senderName: "", message: "Anon line", outgoing: false),
            ChatLogRecord(timestampMs: 1_700_000_000_000, channelKey: "im_bob", channelLabel: "IM · Bob", senderName: "Me", message: "Reply", outgoing: true),
        ]
        let expected = """
        # Linkpoint Chat Log — Alice Liddell (All Channels)
        # Entries: 3

        [\(stamp)] [Local Chat] Alice: Hello
        [\(stamp)] [Local Chat] Unknown: Anon line
        [\(stamp)] [IM · Bob] You: Reply

        """
        XCTAssertEqual(
            ChatLogStore.formatPlainTextExport(records: records, accountLabel: "Alice Liddell"),
            expected
        )
        let channelExport = ChatLogStore.formatPlainTextExport(
            records: [records[0]], accountLabel: "Alice Liddell", channelLabel: "Local Chat"
        )
        XCTAssertTrue(channelExport.hasPrefix(
            "# Linkpoint Chat Log — Alice Liddell (Local Chat)\n# Entries: 1\n\n"
        ))
    }

    func testFormatPlainTextExportEmpty() {
        XCTAssertEqual(
            ChatLogStore.formatPlainTextExport(records: [], accountLabel: "Nobody"),
            "# Linkpoint Chat Log — Nobody (All Channels)\n# Entries: 0\n\n"
        )
    }

    // MARK: - File store (temp root; never Application Support)

    private func tempStore() throws -> (ChatLogStore, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-chatlog-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return (ChatLogStore(rootDir: root), root)
    }

    func testStoreAppendLoadClearRoundTrip() throws {
        let (store, root) = try tempStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let key = "Agni_Test User"

        XCTAssertEqual(store.loadAll(accountKey: key), [])
        store.append(accountKey: key, record: ChatLogRecord(
            timestampMs: 100, channelKey: "local", channelLabel: "Local Chat",
            senderName: "Alice", message: "  padded  ", outgoing: false
        ))
        store.append(accountKey: key, record: ChatLogRecord(
            timestampMs: 200, channelKey: "im_bob", channelLabel: "IM · Bob",
            senderName: "Bob", message: "Reply", outgoing: true
        ))
        store.append(accountKey: key, record: ChatLogRecord(
            timestampMs: 300, channelKey: "local", channelLabel: "Local Chat",
            senderName: "Alice", message: "   ", outgoing: false
        ))

        // Blank messages never reach the file; the padded one is stored trimmed.
        let loaded = store.loadAll(accountKey: key)
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded[0].message, "padded")
        XCTAssertEqual(loaded[0].timestampMs, 100)
        XCTAssertEqual(loaded[1].outgoing, true)
        XCTAssertEqual(loaded[1].channelKey, "im_bob")

        // The file lives at <root>/<sanitized>/transcript.log.
        let url = store.transcriptURL(accountKey: key)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(url.lastPathComponent, "transcript.log")
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "agni_test_user")

        store.clear(accountKey: key)
        XCTAssertEqual(store.loadAll(accountKey: key), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        // Clearing a missing file is a no-op, not a crash.
        store.clear(accountKey: key)
    }

    func testStoreIsPerAccount() throws {
        let (store, root) = try tempStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let record = ChatLogRecord(
            timestampMs: 1, channelKey: "local", channelLabel: "Local Chat",
            senderName: "A", message: "hi", outgoing: false
        )
        store.append(accountKey: "Agni_Alice", record: record)
        XCTAssertEqual(store.loadAll(accountKey: "Agni_Bob"), [])
        XCTAssertEqual(store.loadAll(accountKey: "Agni_Alice").count, 1)
    }

    func testStoreRepeatedAppendsToExistingFilePreserveOrderAndUTF8() throws {
        let (store, root) = try tempStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let key = "Agni_Repeated"

        // First append creates transcript.log via the new-file branch.
        store.append(accountKey: key, record: ChatLogRecord(
            timestampMs: 100, channelKey: "local", channelLabel: "Local Chat",
            senderName: "Alice", message: "first line", outgoing: false
        ))
        // Subsequent appends exercise the existing-file FileHandle.write(contentsOf:) path.
        store.append(accountKey: key, record: ChatLogRecord(
            timestampMs: 200, channelKey: "local", channelLabel: "Local Chat",
            senderName: "Bob", message: "second line · café 👋", outgoing: true
        ))
        store.appendBatch(accountKey: key, records: [
            ChatLogRecord(
                timestampMs: 300, channelKey: "im_bob", channelLabel: "IM · Bob",
                senderName: "Alice", message: "third line", outgoing: false
            ),
            ChatLogRecord(
                timestampMs: 400, channelKey: "im_bob", channelLabel: "IM · Bob",
                senderName: "Bob", message: "fourth line 日本語", outgoing: true
            ),
        ])

        let loaded = store.loadAll(accountKey: key)
        XCTAssertEqual(loaded.map(\.timestampMs), [100, 200, 300, 400])
        XCTAssertEqual(
            loaded.map(\.message),
            ["first line", "second line · café 👋", "third line", "fourth line 日本語"]
        )
    }

    func testStoreAppendHandlesUnwritableTranscriptPathSilently() throws {
        let (store, root) = try tempStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let key = "Agni_Unwritable"
        let url = store.transcriptURL(accountKey: key)

        // Placing a directory at transcript.log makes the file path unwritable
        // regardless of process privileges.
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

        let record = ChatLogRecord(
            timestampMs: 500, channelKey: "local", channelLabel: "Local Chat",
            senderName: "Alice", message: "should fail silently", outgoing: false
        )
        store.append(accountKey: key, record: record)
        store.appendBatch(accountKey: key, records: [record])

        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
        XCTAssertEqual(store.loadAll(accountKey: key), [])
    }

    func testGlobalCapTrimsOldestInactiveAccountFirst() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-chatlog-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ChatLogStore(rootDir: root, maxGlobalLogBytes: 1_200)

        // Two inactive accounts, ~1,000 B each; Alice is older.
        func seed(_ key: String, modifiedAt: Date) throws {
            let url = store.transcriptURL(accountKey: key)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            var text = ""
            for i in 0 ..< 10 {
                text += "\(1_700_000_000_000 + i)\tlocal\tLocal Chat\tA\t0\t"
                    + "line \(i) \(String(repeating: "x", count: 60))\n"
            }
            try text.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes(
                [.modificationDate: modifiedAt], ofItemAtPath: url.path
            )
        }
        try seed("Agni_Alice", modifiedAt: Date(timeIntervalSince1970: 1_000))
        try seed("Agni_Bob", modifiedAt: Date(timeIntervalSince1970: 2_000))
        XCTAssertGreaterThan(store.totalBytesOnDisk(), 1_200)

        // Appending as Carol enforces the cap: Alice (oldest,
        // inactive) loses her oldest lines, Bob is untouched
        // once the overflow is covered, Carol is protected.
        store.append(accountKey: "Agni_Carol", record: ChatLogRecord(
            timestampMs: 1_700_000_001_000, channelKey: "local",
            channelLabel: "Local Chat", senderName: "Carol",
            message: "newest", outgoing: false
        ))
        XCTAssertLessThanOrEqual(store.totalBytesOnDisk(), 1_200)
        let alice = store.loadAll(accountKey: "Agni_Alice")
        XCTAssertLessThan(alice.count, 10)
        XCTAssertGreaterThanOrEqual(alice.count, 1)
        XCTAssertTrue(alice.last?.message.hasPrefix("line 9 ") == true)
        XCTAssertEqual(store.loadAll(accountKey: "Agni_Bob").count, 10)
        XCTAssertEqual(store.loadAll(accountKey: "Agni_Carol").count, 1)

        // Explicit reclaim honours the protected account and a
        // non-positive request is a no-op.
        XCTAssertEqual(store.reclaimBytes(bytesToFree: 0), ChatLogReclaimResult())
        let result = store.reclaimBytes(
            bytesToFree: 10_000, protectedAccountKey: "Agni_Carol"
        )
        XCTAssertGreaterThan(result.bytesFreed, 0)
        XCTAssertEqual(store.loadAll(accountKey: "Agni_Carol").count, 1)
        XCTAssertGreaterThanOrEqual(store.loadAll(accountKey: "Agni_Bob").count, 1)
    }

    func testStoreRetentionTrimsOversizedFileTo8000Lines() throws {
        let (store, root) = try tempStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let key = "Agni_Alice"
        let url = store.transcriptURL(accountKey: key)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        // 8,100 lines × ~540 B ≈ 4.3 MB — past the 4 MiB trigger.
        var text = ""
        text.reserveCapacity(4_500_000)
        for i in 0 ..< 8_100 {
            let filler = String(repeating: "x", count: 500)
            text += "1700000000\(String(format: "%03d", i % 1000))\tlocal\tLocal Chat\tAlice\t0\tline \(i) \(filler)\n"
        }
        try text.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertGreaterThan(
            (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0,
            4 * 1024 * 1024
        )

        store.append(accountKey: key, record: ChatLogRecord(
            timestampMs: 1_700_000_001_000, channelKey: "local", channelLabel: "Local Chat",
            senderName: "Alice", message: "newest", outgoing: false
        ))

        let loaded = store.loadAll(accountKey: key)
        XCTAssertEqual(loaded.count, 8_000)
        XCTAssertEqual(loaded.first?.message.hasPrefix("line 101 "), true)
        XCTAssertEqual(loaded.last?.message, "newest")
    }

    // MARK: - ChatLogPreferences (Android Prefs.chatLogsEnabled)

    func testChatLogPreferencesDefaultTrue() {
        let suiteName = "linkpoint-chatlog-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        XCTAssertTrue(ChatLogPreferences.isEnabled(defaults: defaults))
        ChatLogPreferences.setEnabled(false, defaults: defaults)
        XCTAssertFalse(ChatLogPreferences.isEnabled(defaults: defaults))
        ChatLogPreferences.setEnabled(true, defaults: defaults)
        XCTAssertTrue(ChatLogPreferences.isEnabled(defaults: defaults))
    }

    // MARK: - Async serial utility queue & main-thread offload

    private final class QueueOperationRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [(operation: String, isMainThread: Bool)] = []

        func record(operation: String, isMainThread: Bool) {
            lock.lock()
            entries.append((operation: operation, isMainThread: isMainThread))
            lock.unlock()
        }

        func snapshot() -> [(operation: String, isMainThread: Bool)] {
            lock.lock()
            defer { lock.unlock() }
            return entries
        }
    }

    private func writeOversizedTranscript(at url: URL, lineCount: Int = 8_100) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        var text = ""
        text.reserveCapacity(4_500_000)
        let filler = String(repeating: "x", count: 500)
        for i in 0 ..< lineCount {
            text += "1700000000\(String(format: "%03d", i % 1000))\tlocal\tLocal Chat\tAlice\t0\tline \(i) \(filler)\n"
        }
        try text.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertGreaterThan(
            (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0,
            4 * 1024 * 1024
        )
    }

    @MainActor
    func testAsyncOperationsRunOffMainThreadAndPreserveFIFOOrder() async throws {
        XCTAssertTrue(Thread.isMainThread)
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-chatlog-async-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let recorder = QueueOperationRecorder()
        let store = ChatLogStore(rootDir: root) { operation, isMainThread in
            recorder.record(operation: operation, isMainThread: isMainThread)
        }
        let key = "Agni_AsyncOrder"

        let r1 = ChatLogRecord(
            timestampMs: 100, channelKey: "local", channelLabel: "Local Chat",
            senderName: "Alice", message: "first", outgoing: false
        )
        let r2 = ChatLogRecord(
            timestampMs: 200, channelKey: "local", channelLabel: "Local Chat",
            senderName: "Bob", message: "second", outgoing: true
        )
        let r3 = ChatLogRecord(
            timestampMs: 300, channelKey: "im_bob", channelLabel: "IM · Bob",
            senderName: "Bob", message: "third", outgoing: false
        )
        let r4 = ChatLogRecord(
            timestampMs: 400, channelKey: "local", channelLabel: "Local Chat",
            senderName: "Alice", message: "fourth", outgoing: false
        )

        store.enqueueAppendBatch(accountKey: key, records: [r1])
        await store.appendBatchAsync(accountKey: key, records: [r2])
        let firstLoad = await store.loadAllAsync(accountKey: key)
        XCTAssertEqual(firstLoad.map(\.message), ["first", "second"])

        store.enqueueAppendBatch(accountKey: key, records: [r3])
        await store.clearAsync(accountKey: key)
        let afterClear = await store.loadAllAsync(accountKey: key)
        XCTAssertTrue(afterClear.isEmpty)

        store.enqueueAppendBatch(accountKey: key, records: [r4])
        let afterReappend = await store.loadAllAsync(accountKey: key)
        XCTAssertEqual(afterReappend.map(\.message), ["fourth"])

        let recorded = recorder.snapshot()
        XCTAssertEqual(
            recorded.map(\.operation),
            ["append", "append", "load", "append", "clear", "load", "append", "load"]
        )
        XCTAssertTrue(
            recorded.allSatisfy { !$0.isMainThread },
            "All async ChatLogStore operations must execute off the main thread"
        )
    }

    @MainActor
    func testSocialChatStoreOffloadsTrimLoadAndClearOffMainThread() async throws {
        XCTAssertTrue(Thread.isMainThread)
        let previousEnabled = ChatLogPreferences.isEnabled()
        ChatLogPreferences.setEnabled(true)
        defer { ChatLogPreferences.setEnabled(previousEnabled) }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-chatlog-social-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let recorder = QueueOperationRecorder()
        let logStore = ChatLogStore(rootDir: root) { operation, isMainThread in
            recorder.record(operation: operation, isMainThread: isMainThread)
        }
        let socialStore = SocialChatStore(chatLogStore: logStore)
        socialStore.bindSession(gridKey: "Agni", name: "Alice")

        let url = logStore.transcriptURL(accountKey: "Agni_Alice")
        try writeOversizedTranscript(at: url)

        let triggerRecord = ChatLogRecord(
            timestampMs: 1_700_000_002_000, channelKey: "local", channelLabel: "Local Chat",
            senderName: "Alice", message: "newest-async", outgoing: false
        )
        socialStore.applyGroupChatEntries([], logRecords: [triggerRecord])

        let loaded = await socialStore.loadChatLogs()
        XCTAssertEqual(loaded.count, 8_000)
        XCTAssertEqual(loaded.last?.message, "newest-async")

        await socialStore.clearChatLogs()
        let afterClear = await socialStore.loadChatLogs()
        XCTAssertTrue(afterClear.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))

        let recorded = recorder.snapshot()
        XCTAssertEqual(recorded.map(\.operation), ["append", "load", "clear", "load"])
        XCTAssertTrue(
            recorded.allSatisfy { !$0.isMainThread },
            "SocialChatStore chat log operations must execute off the main thread"
        )
    }

    @MainActor
    func testMainThreadBenchmark4MiBTrimAnd8000LineLoad() async throws {
        XCTAssertTrue(Thread.isMainThread)
        let previousEnabled = ChatLogPreferences.isEnabled()
        ChatLogPreferences.setEnabled(true)
        defer { ChatLogPreferences.setEnabled(previousEnabled) }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-chatlog-bench-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let recorder = QueueOperationRecorder()
        let logStore = ChatLogStore(rootDir: root) { operation, isMainThread in
            recorder.record(operation: operation, isMainThread: isMainThread)
        }
        let accountKey = "Agni_Benchmark"
        let url = logStore.transcriptURL(accountKey: accountKey)

        // Before: synchronous append+trim and full 8,000-line load on the main thread.
        try writeOversizedTranscript(at: url)
        let syncStart = ProcessInfo.processInfo.systemUptime
        logStore.appendBatch(accountKey: accountKey, records: [
            ChatLogRecord(
                timestampMs: 1_700_000_001_000, channelKey: "local", channelLabel: "Local Chat",
                senderName: "Alice", message: "sync-trim", outgoing: false
            ),
        ])
        let syncTrimMs = (ProcessInfo.processInfo.systemUptime - syncStart) * 1_000.0

        let syncLoadStart = ProcessInfo.processInfo.systemUptime
        let syncLoaded = logStore.loadAll(accountKey: accountKey)
        let syncLoadMs = (ProcessInfo.processInfo.systemUptime - syncLoadStart) * 1_000.0
        XCTAssertEqual(syncLoaded.count, 8_000)

        // After: offloaded enqueue on @MainActor + async background 8,000-line load.
        try writeOversizedTranscript(at: url)
        let socialStore = SocialChatStore(chatLogStore: logStore)
        socialStore.bindSession(gridKey: "Agni", name: "Benchmark")

        let asyncEnqueueStart = ProcessInfo.processInfo.systemUptime
        socialStore.applyGroupChatEntries([], logRecords: [
            ChatLogRecord(
                timestampMs: 1_700_000_002_000, channelKey: "local", channelLabel: "Local Chat",
                senderName: "Alice", message: "async-trim", outgoing: false
            ),
        ])
        let asyncEnqueueMs = (ProcessInfo.processInfo.systemUptime - asyncEnqueueStart) * 1_000.0

        let asyncLoaded = await socialStore.loadChatLogs()
        XCTAssertEqual(asyncLoaded.count, 8_000)
        XCTAssertEqual(asyncLoaded.last?.message, "async-trim")

        let asyncOps = recorder.snapshot().suffix(2)
        XCTAssertEqual(asyncOps.map(\.operation), ["append", "load"])
        XCTAssertTrue(asyncOps.allSatisfy { !$0.isMainThread })

        XCTAssertLessThan(
            asyncEnqueueMs,
            syncTrimMs,
            String(
                format: "Offloaded main-thread enqueue (%.3f ms) should be faster than synchronous 4 MiB trim (%.3f ms; sync load %.3f ms)",
                asyncEnqueueMs, syncTrimMs, syncLoadMs
            )
        )
        XCTAssertLessThan(
            asyncEnqueueMs,
            20.0,
            String(format: "Offloaded main-thread enqueue took %.3f ms (expected sub-millisecond)", asyncEnqueueMs)
        )
    }

    // MARK: - Lazy Transferable export, parity, and 8,000-record benchmarks

    #if canImport(CoreTransferable)
        func testChatLogExportTransferableMatchesFormatPlainTextExport() async throws {
            let records = [
                ChatLogRecord(
                    timestampMs: 1_700_000_000_000,
                    channelKey: "local",
                    channelLabel: "Local Chat",
                    senderName: "Alice",
                    message: "Hello world",
                    outgoing: false
                ),
                ChatLogRecord(
                    timestampMs: 1_700_000_005_000,
                    channelKey: "im_bob",
                    channelLabel: "IM · Bob",
                    senderName: "Me",
                    message: "Reply line",
                    outgoing: true
                ),
            ]
            let allTransferable = ChatLogExportTransferable(
                records: records,
                accountLabel: "Alice Liddell",
                channelLabel: "All Channels"
            )
            let expectedAll = ChatLogStore.formatPlainTextExport(
                records: records,
                accountLabel: "Alice Liddell",
                channelLabel: "All Channels"
            )
            XCTAssertEqual(allTransferable.exportPlainText(), expectedAll)

            #if canImport(UniformTypeIdentifiers)
                if #available(iOS 18.2, macOS 15.2, visionOS 2.2, *) {
                    let exportedData = try await allTransferable.exported(as: .plainText)
                    XCTAssertEqual(String(decoding: exportedData, as: UTF8.self), expectedAll)
                }
            #endif

            let channelTransferable = ChatLogExportTransferable(
                records: [records[0]],
                accountLabel: "Alice Liddell",
                channelLabel: "Local Chat"
            )
            XCTAssertEqual(
                channelTransferable.exportPlainText(),
                ChatLogStore.formatPlainTextExport(
                    records: [records[0]],
                    accountLabel: "Alice Liddell",
                    channelLabel: "Local Chat"
                )
            )

            let emptyTransferable = ChatLogExportTransferable(
                records: [],
                accountLabel: "Nobody",
                channelLabel: "All Channels"
            )
            XCTAssertEqual(
                emptyTransferable.exportPlainText(),
                ChatLogStore.formatPlainTextExport(
                    records: [],
                    accountLabel: "Nobody",
                    channelLabel: "All Channels"
                )
            )
        }
    #endif

    func testChannelsParityWithEmptyKeysBlankLabelsAndRenames() {
        let records = [
            ChatLogRecord(timestampMs: 1, channelKey: "", channelLabel: "Ignored", senderName: "A", message: "skip", outgoing: false),
            ChatLogRecord(timestampMs: 2, channelKey: "group_1", channelLabel: "", senderName: "A", message: "m1", outgoing: false),
            ChatLogRecord(timestampMs: 3, channelKey: "im_1", channelLabel: "IM · First", senderName: "B", message: "m2", outgoing: false),
            ChatLogRecord(timestampMs: 4, channelKey: "group_1", channelLabel: "Group · One", senderName: "A", message: "m3", outgoing: false),
            ChatLogRecord(timestampMs: 5, channelKey: "im_1", channelLabel: "IM · Updated", senderName: "B", message: "m4", outgoing: false),
            ChatLogRecord(timestampMs: 6, channelKey: "local", channelLabel: "Local Chat", senderName: "C", message: "m5", outgoing: false),
        ]
        let channels = ChatLogStore.channels(records: records)
        XCTAssertEqual(channels.map(\.key), ["all", "group_1", "im_1", "local"])
        XCTAssertEqual(channels.map(\.label), ["All", "Group · One", "IM · Updated", "Local Chat"])
    }

    func testFilterFastPathsAndChannelShortCircuit() {
        // Unfiltered fast path returns all records unchanged.
        XCTAssertEqual(
            ChatLogStore.filter(records: filterRecords, query: "", channelKey: ChatLogStore.channelAll),
            filterRecords
        )
        XCTAssertEqual(
            ChatLogStore.filter(records: filterRecords, query: "   ", channelKey: ChatLogStore.channelAll),
            filterRecords
        )
        // Channel-only fast path without text query.
        let localOnly = ChatLogStore.filter(records: filterRecords, query: "   ", channelKey: "local")
        XCTAssertEqual(localOnly.map(\.timestampMs), [1, 3])
        // Channel gate rejects records whose text matches in a different channel.
        XCTAssertEqual(
            ChatLogStore.filter(records: filterRecords, query: "Hello", channelKey: "group_g"),
            []
        )
    }

    func testFormatPlainTextExportIsThreadSafe() {
        let records = [
            ChatLogRecord(
                timestampMs: 1_700_000_000_000,
                channelKey: "local",
                channelLabel: "Local Chat",
                senderName: "Alice",
                message: "Concurrent line",
                outgoing: false
            ),
        ]
        let expected = ChatLogStore.formatPlainTextExport(records: records, accountLabel: "Alice Liddell")
        let iterations = 64
        let lock = NSLock()
        var results = Array(repeating: "", count: iterations)
        DispatchQueue.concurrentPerform(iterations: iterations) { idx in
            let output = ChatLogStore.formatPlainTextExport(records: records, accountLabel: "Alice Liddell")
            lock.lock()
            results[idx] = output
            lock.unlock()
        }
        for idx in 0 ..< iterations {
            XCTAssertEqual(results[idx], expected)
        }
    }

    private func makeLargeDataset(count: Int = 8_000) -> [ChatLogRecord] {
        var records: [ChatLogRecord] = []
        records.reserveCapacity(count)
        let channelCount = 25
        for idx in 0 ..< count {
            let channelIndex = idx % channelCount
            let key: String
            let label: String
            if channelIndex == 0 {
                key = ChatLogStore.channelLocal
                label = "Local Chat"
            } else if channelIndex <= 12 {
                key = "im_partner_\(channelIndex)"
                label = "IM · Resident \(channelIndex)"
            } else {
                key = "group_\(channelIndex)"
                label = "Group · Builders \(channelIndex)"
            }
            records.append(ChatLogRecord(
                timestampMs: 1_700_000_000_000 + Int64(idx) * 1_000,
                channelKey: key,
                channelLabel: label,
                senderName: idx.isMultiple(of: 5) ? "Alice Liddell" : "Resident \(idx % 40)",
                message: idx.isMultiple(of: 100)
                    ? "Special keyword meeting at noon #\(idx)"
                    : "Regular chat transcript message payload number \(idx)",
                outgoing: idx.isMultiple(of: 7)
            ))
        }
        return records
    }

    func testChannelsPerformance8000Records() {
        let records = makeLargeDataset(count: 8_000)
        var lastCount = 0
        measure {
            lastCount = ChatLogStore.channels(records: records).count
        }
        XCTAssertEqual(lastCount, 26)
    }

    func testFilterPerformance8000Records() {
        let records = makeLargeDataset(count: 8_000)
        var lastCount = 0
        measure {
            lastCount = ChatLogStore.filter(
                records: records,
                query: "KEYWORD",
                channelKey: ChatLogStore.channelAll
            ).count
        }
        XCTAssertEqual(lastCount, 80)
    }

    func testFormatPlainTextExportPerformance8000Records() {
        let records = makeLargeDataset(count: 8_000)
        var exported = ""
        measure {
            exported = ChatLogStore.formatPlainTextExport(
                records: records,
                accountLabel: "Alice Liddell",
                channelLabel: "All Channels"
            )
        }
        XCTAssertTrue(exported.hasPrefix("# Linkpoint Chat Log — Alice Liddell (All Channels)\n# Entries: 8000\n\n"))
    }
}
