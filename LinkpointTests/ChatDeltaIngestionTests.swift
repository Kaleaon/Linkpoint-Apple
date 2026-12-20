import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ChatDeltaIngestionTests: XCTestCase {
    private struct SyntheticChatRow: Equatable {
        let id: Int64
        let text: String
    }

    private func makeIsolatedDefaults(suite: String) -> UserDefaults {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    // MARK: - ChatDeltaIngestionState cursor & fallback tests

    func testAppendOnlyDeltaAndNoChangeDetection() {
        var state = ChatDeltaIngestionState()
        let groupA = UUID()
        let groups: Set<UUID> = [groupA]

        // 1. Initial emission is always a full snapshot.
        let initial = [
            SyntheticChatRow(id: 1, text: "hello"),
            SyntheticChatRow(id: 2, text: "world"),
        ]
        switch state.planIngestion(entries: initial, groupIds: groups, idOf: \.id) {
        case .snapshot(let rows):
            XCTAssertEqual(rows.map(\.id), [1, 2])
        case .delta, .noChange:
            XCTFail("Expected initial emission to produce .snapshot")
        }
        XCTAssertEqual(state.lastProcessedChatId, 2)

        // 2. Re-emitting identical snapshot is a .noChange no-op.
        switch state.planIngestion(entries: initial, groupIds: groups, idOf: \.id) {
        case .noChange:
            break
        case .delta, .snapshot:
            XCTFail("Expected unchanged emission to produce .noChange")
        }

        // 3. Appending new rows produces a .delta containing only the new tail.
        let appended = initial + [
            SyntheticChatRow(id: 3, text: "three"),
            SyntheticChatRow(id: 4, text: "four"),
        ]
        switch state.planIngestion(entries: appended, groupIds: groups, idOf: \.id) {
        case .delta(let slice):
            XCTAssertEqual(slice.map(\.id), [3, 4])
        case .snapshot, .noChange:
            XCTFail("Expected append-only emission to produce .delta")
        }
        XCTAssertEqual(state.lastProcessedChatId, 4)
        XCTAssertEqual(state.lastProcessedCount, 4)
    }

    func testSessionResetShrinkAndEvictionFallbackToSnapshot() {
        var state = ChatDeltaIngestionState()
        let groups: Set<UUID> = []

        let initial = (1 ... 5).map { SyntheticChatRow(id: Int64($0), text: "msg \($0)") }
        _ = state.planIngestion(entries: initial, groupIds: groups, idOf: \.id)
        XCTAssertEqual(state.lastProcessedChatId, 5)

        // Shrink / session reset to empty falls back to .snapshot.
        switch state.planIngestion(entries: [SyntheticChatRow](), groupIds: groups, idOf: \.id) {
        case .snapshot(let rows):
            XCTAssertTrue(rows.isEmpty)
        case .delta, .noChange:
            XCTFail("Expected empty reset to fall back to .snapshot")
        }
        XCTAssertNil(state.lastProcessedChatId)

        // Appending after empty snapshot produces .delta.
        let fresh = [SyntheticChatRow(id: 1, text: "new session")]
        switch state.planIngestion(entries: fresh, groupIds: groups, idOf: \.id) {
        case .delta(let slice):
            XCTAssertEqual(slice.map(\.id), [1])
        case .snapshot, .noChange:
            XCTFail("Expected first message after empty snapshot to produce .delta")
        }

        // Front eviction (same length or larger, but first ID changed) falls back to .snapshot.
        let evicted = [
            SyntheticChatRow(id: 2, text: "evicted-front"),
            SyntheticChatRow(id: 3, text: "newest"),
        ]
        switch state.planIngestion(entries: evicted, groupIds: groups, idOf: \.id) {
        case .snapshot(let rows):
            XCTAssertEqual(rows.map(\.id), [2, 3])
        case .delta, .noChange:
            XCTFail("Expected front eviction to fall back to .snapshot")
        }
        XCTAssertEqual(state.lastProcessedChatId, 3)

        // Explicit reset clears cursor completely.
        state.reset()
        XCTAssertFalse(state.hasIngestedInitialSnapshot)
        XCTAssertNil(state.lastProcessedChatId)
    }

    func testMidSessionGroupIdsChangeTriggersSnapshotReclassification() {
        var state = ChatDeltaIngestionState()
        let groupA = UUID()
        let groupB = UUID()

        let initial = [SyntheticChatRow(id: 10, text: "msg 10")]
        _ = state.planIngestion(entries: initial, groupIds: [groupA], idOf: \.id)

        // Resident joins groupB mid-session while new message arrives.
        let updated = initial + [SyntheticChatRow(id: 11, text: "msg 11")]
        switch state.planIngestion(entries: updated, groupIds: [groupA, groupB], idOf: \.id) {
        case .snapshot(let rows):
            XCTAssertEqual(rows.map(\.id), [10, 11])
        case .delta, .noChange:
            XCTFail("Expected groupIds change to force .snapshot reclassification")
        }
        XCTAssertEqual(state.lastProcessedGroupIds, [groupA, groupB])

        // Subsequent append with stable groupIds resumes .delta mode.
        let next = updated + [SyntheticChatRow(id: 12, text: "msg 12")]
        switch state.planIngestion(entries: next, groupIds: [groupA, groupB], idOf: \.id) {
        case .delta(let slice):
            XCTAssertEqual(slice.map(\.id), [12])
        case .snapshot, .noChange:
            XCTFail("Expected resumed incremental .delta after groupIds stabilized")
        }
    }

    // MARK: - SocialChatStore delta/snapshot, mute reconciliation, and O(1) mark-read parity

    @MainActor
    func testSocialChatStoreDeltaAndMarkReadParity() {
        let suite = "chat-delta-parity-\(UUID().uuidString)"
        let defaults = makeIsolatedDefaults(suite: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        let selfId = UUID()
        let aliceId = UUID()
        let bobId = UUID()
        let groupId = UUID()

        store.bindSession(
            gridKey: "agni",
            name: "Self Resident",
            agentId: selfId.uuidString,
            displayName: "Self Resident"
        )

        // Initial snapshot with local (incoming + system + outgoing), group, and IM.
        store.applyChatSnapshot(
            localEntries: [
                LocalChatEntry(id: 1, kind: .local, fromId: aliceId, fromName: "Alice", text: "Hi", outgoing: false, timestampMs: 100, history: false, isMention: false),
                LocalChatEntry(id: 2, kind: .system, fromId: nil, fromName: "Second Life", text: "Notice", outgoing: false, timestampMs: 101, history: false, isMention: false),
                LocalChatEntry(id: 3, kind: .local, fromId: selfId, fromName: "Self Resident", text: "Hey", outgoing: true, timestampMs: 102, history: false, isMention: false),
            ],
            groupEntries: [
                GroupChatEntry(id: 4, groupId: groupId, fromId: bobId, fromName: "Bob", text: "Group hello", outgoing: false, timestampMs: 103, offline: false, history: false, isMention: false),
            ],
            imEntries: [
                ImChatEntry(id: 5, partnerId: aliceId, fromId: aliceId, fromName: "Alice", text: "DM 1", outgoing: false, timestampMs: 104, offline: false, history: false, isMention: false),
            ]
        )

        XCTAssertEqual(store.localChatEntries.map(\.id), [1, 2, 3])
        XCTAssertEqual(store.groupChatEntries.map(\.id), [4])
        XCTAssertEqual(store.chatUnreadCounts.localCount, 1)
        XCTAssertEqual(store.chatUnreadCounts.groupCounts[groupId], 1)
        XCTAssertEqual(store.chatUnreadCounts.imCounts[aliceId], 1)
        XCTAssertEqual(store.mentionCandidateNames, ["Alice", "Bob"])

        // Mark local read in O(1) — clears localCount and advances cursor past id 3.
        store.markLocalChatRead()
        XCTAssertEqual(store.chatUnreadCounts.localCount, 0)
        XCTAssertEqual(store.chatUnreadCounts.groupCounts[groupId], 1)
        XCTAssertEqual(store.chatUnreadCounts.imCounts[aliceId], 1)

        // Mark group read in O(1) — omits zero-count channel from groupCounts.
        store.markGroupRead(groupId: groupId)
        XCTAssertNil(store.chatUnreadCounts.groupCounts[groupId])
        XCTAssertEqual(store.chatUnreadCounts.imCounts[aliceId], 1)

        // Mark IM read in O(1) — omits zero-count channel from imCounts.
        store.markImRead(sessionId: aliceId)
        XCTAssertNil(store.chatUnreadCounts.imCounts[aliceId])
        XCTAssertEqual(store.chatUnreadCounts.totalCount, 0)

        // Incremental delta arrives with new messages across all channels.
        store.applyChatDelta(
            localEntries: [
                LocalChatEntry(id: 6, kind: .local, fromId: bobId, fromName: "Bob", text: "Back again", outgoing: false, timestampMs: 200, history: false, isMention: false),
            ],
            groupEntries: [
                GroupChatEntry(id: 7, groupId: groupId, fromId: aliceId, fromName: "Alice", text: "Group update", outgoing: false, timestampMs: 201, offline: false, history: false, isMention: false),
            ],
            imEntries: [
                ImChatEntry(id: 8, partnerId: aliceId, fromId: aliceId, fromName: "Alice", text: "DM 2", outgoing: false, timestampMs: 202, offline: false, history: false, isMention: false),
            ]
        )

        XCTAssertEqual(store.localChatEntries.map(\.id), [1, 2, 3, 6])
        XCTAssertEqual(store.groupChatEntries.map(\.id), [4, 7])
        XCTAssertEqual(store.chatUnreadCounts.localCount, 1)
        XCTAssertEqual(store.chatUnreadCounts.groupCounts[groupId], 1)
        XCTAssertEqual(store.chatUnreadCounts.imCounts[aliceId], 1)
    }

    @MainActor
    func testMuteListReconciliationFiltersIncrementalEntriesAndUpdatesUnreadCounts() {
        let suite = "chat-delta-mute-\(UUID().uuidString)"
        let defaults = makeIsolatedDefaults(suite: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        let grieferId = UUID()
        let friendId = UUID()
        let groupId = UUID()

        store.bindSession(gridKey: "agni", name: "Viewer", agentId: UUID().uuidString, displayName: "Viewer")

        store.applyChatSnapshot(
            localEntries: [
                LocalChatEntry(id: 1, kind: .local, fromId: grieferId, fromName: "Griefer", text: "noise 1", outgoing: false, timestampMs: 10, history: false, isMention: false),
                LocalChatEntry(id: 2, kind: .local, fromId: friendId, fromName: "Friend", text: "hi", outgoing: false, timestampMs: 20, history: false, isMention: false),
            ],
            groupEntries: [
                GroupChatEntry(id: 3, groupId: groupId, fromId: grieferId, fromName: "Griefer", text: "group spam", outgoing: false, timestampMs: 30, offline: false, history: false, isMention: false),
            ]
        )
        XCTAssertEqual(store.chatUnreadCounts.localCount, 2)
        XCTAssertEqual(store.chatUnreadCounts.groupCounts[groupId], 1)

        // Grid mute list reconciles and retroactively filters muted sender.
        store.applyGridMuteEntries([
            MutedResidentRecord(id: grieferId, name: "Griefer", mutedAtMs: 1_000),
        ])
        XCTAssertEqual(store.localChatEntries.map(\.id), [2])
        XCTAssertTrue(store.groupChatEntries.isEmpty)
        XCTAssertEqual(store.chatUnreadCounts.localCount, 1)
        XCTAssertNil(store.chatUnreadCounts.groupCounts[groupId])
        XCTAssertEqual(store.mentionCandidateNames, ["Friend"])

        // Subsequent delta from muted sender is filtered before append.
        store.applyChatDelta(
            localEntries: [
                LocalChatEntry(id: 4, kind: .local, fromId: grieferId, fromName: "Griefer", text: "noise 2", outgoing: false, timestampMs: 40, history: false, isMention: false),
                LocalChatEntry(id: 5, kind: .local, fromId: friendId, fromName: "Friend", text: "still here", outgoing: false, timestampMs: 50, history: false, isMention: false),
            ],
            groupEntries: []
        )
        XCTAssertEqual(store.localChatEntries.map(\.id), [2, 5])
        XCTAssertEqual(store.chatUnreadCounts.localCount, 2)
    }

    // MARK: - Inline link cache & announcement slicing tests

    @MainActor
    func testInlineChatLinksCachedPerMessageIdAndClearedOnReset() {
        let suite = "chat-link-cache-\(UUID().uuidString)"
        let defaults = makeIsolatedDefaults(suite: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        store.bindSession(gridKey: "agni", name: "Viewer", agentId: UUID().uuidString, displayName: "Viewer")

        let entry = LocalChatEntry(
            id: 42,
            kind: .local,
            fromId: UUID(),
            fromName: "Alice",
            text: "Visit https://example.com or secondlife://Ahern/128/128/30",
            outgoing: false,
            timestampMs: 1_000,
            history: false,
            isMention: false
        )

        let first = store.parseInlineChatLinks(for: entry)
        XCTAssertEqual(first.count, 2)
        XCTAssertEqual(store.cachedInlineChatLinkCount, 1)

        let second = store.parseInlineChatLinks(for: entry)
        XCTAssertEqual(second, first)
        XCTAssertEqual(store.cachedInlineChatLinkCount, 1)

        // Logout reset clears the link cache.
        store.resetForLogout()
        XCTAssertEqual(store.cachedInlineChatLinkCount, 0)
    }

    func testChatAnnouncementSliceHelperExtractsOnlyNewTrailingEntries() {
        let lines = (1 ... 10).map { i in
            LocalChatEntry(
                id: Int64(i),
                kind: .local,
                fromId: UUID(),
                fromName: "Alice",
                text: "Line \(i)",
                outgoing: false,
                timestampMs: Int64(i * 100),
                history: false,
                isMention: false
            )
        }

        let coalescer = ChatAnnouncementCoalescer(throttleMs: 1_500)
        // Baseline on last entry.
        XCTAssertFalse(coalescer.ingest([lines.last!.accessibleEntry]))
        var lastIngestedId = lines.last!.id

        // No new lines yet.
        let emptySlice = ChatAnnouncementSliceHelper.newEntries(in: lines, after: lastIngestedId)
        XCTAssertTrue(emptySlice.isEmpty)

        // Two new lines arrive.
        let updated = lines + [
            LocalChatEntry(id: 11, kind: .local, fromId: UUID(), fromName: "Bob", text: "New 1", outgoing: false, timestampMs: 1_100, history: false, isMention: false),
            LocalChatEntry(id: 12, kind: .local, fromId: UUID(), fromName: "Carol", text: "New 2", outgoing: false, timestampMs: 1_200, history: false, isMention: false),
        ]
        let deltaSlice = ChatAnnouncementSliceHelper.newEntries(in: updated, after: lastIngestedId)
        XCTAssertEqual(deltaSlice.map(\.id), [11, 12])
        lastIngestedId = deltaSlice.last!.id

        XCTAssertTrue(coalescer.ingest(deltaSlice.map(\.accessibleEntry)))
        let announcement = coalescer.flush(nowMs: 2_000, force: true)
        XCTAssertEqual(announcement, "2 new messages. Latest from Carol: New 2")
    }

    // MARK: - Benchmark: 1,000 incremental appends stay linear (O(1) per message)

    @MainActor
    func testIncrementalAppendThousandMessagesScalesLinearly() {
        let suite = "chat-delta-bench-\(UUID().uuidString)"
        let defaults = makeIsolatedDefaults(suite: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        store.bindSession(gridKey: "agni", name: "Viewer", agentId: UUID().uuidString, displayName: "Viewer")

        var ingestionState = ChatDeltaIngestionState()
        let senderId = UUID()
        let groupIds: Set<UUID> = []

        var fullStream: [LocalChatEntry] = []
        fullStream.reserveCapacity(1_000)

        var totalProcessedElements = 0
        let firstHalfStart = Date().timeIntervalSinceReferenceDate
        for i in 1 ... 500 {
            let entry = LocalChatEntry(
                id: Int64(i),
                kind: .local,
                fromId: senderId,
                fromName: "Resident \(i % 10)",
                text: "Message \(i) https://example.com/\(i)",
                outgoing: false,
                timestampMs: Int64(i * 10),
                history: false,
                isMention: false
            )
            fullStream.append(entry)
            switch ingestionState.planIngestion(entries: fullStream, groupIds: groupIds, idOf: \.id) {
            case .snapshot(let all):
                totalProcessedElements += all.count
                store.applyChatSnapshot(localEntries: all, groupEntries: [])
            case .delta(let slice):
                totalProcessedElements += slice.count
                store.applyChatDelta(localEntries: Array(slice), groupEntries: [])
            case .noChange:
                break
            }
            _ = store.parseInlineChatLinks(for: entry)
        }
        let firstHalfElapsed = Date().timeIntervalSinceReferenceDate - firstHalfStart

        let secondHalfStart = Date().timeIntervalSinceReferenceDate
        for i in 501 ... 1_000 {
            let entry = LocalChatEntry(
                id: Int64(i),
                kind: .local,
                fromId: senderId,
                fromName: "Resident \(i % 10)",
                text: "Message \(i) https://example.com/\(i)",
                outgoing: false,
                timestampMs: Int64(i * 10),
                history: false,
                isMention: false
            )
            fullStream.append(entry)
            switch ingestionState.planIngestion(entries: fullStream, groupIds: groupIds, idOf: \.id) {
            case .snapshot(let all):
                totalProcessedElements += all.count
                store.applyChatSnapshot(localEntries: all, groupEntries: [])
            case .delta(let slice):
                totalProcessedElements += slice.count
                store.applyChatDelta(localEntries: Array(slice), groupEntries: [])
            case .noChange:
                break
            }
            _ = store.parseInlineChatLinks(for: entry)
        }
        let secondHalfElapsed = Date().timeIntervalSinceReferenceDate - secondHalfStart

        // Exactly 1,000 elements processed across 1,000 emissions (O(1) per message, not 500,500!).
        XCTAssertEqual(totalProcessedElements, 1_000)
        XCTAssertEqual(store.localChatEntries.count, 1_000)
        XCTAssertEqual(store.chatUnreadCounts.localCount, 1_000)
        XCTAssertEqual(store.cachedInlineChatLinkCount, 1_000)

        // Second 500 messages (at history depth 500..1000) should not grow quadratically vs first 500.
        // Allow generous CI jitter margin (8x) while catching any O(N^2) regression.
        let baseline = max(firstHalfElapsed, 0.005)
        XCTAssertLessThan(
            secondHalfElapsed,
            baseline * 8.0,
            "Second 500 messages (\(secondHalfElapsed)s) regressed vs first 500 (\(firstHalfElapsed)s)"
        )
    }
}
