import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 343 — Android a60b1d1c (v2.0.0.106):
/// `PresenceStatus` / `PresenceConfig` /
/// `PresenceAutoReplyPolicy` (core/tools/PresenceAndAo.kt).
///
/// Every literal below is pinned against the Android source
/// read this session (PresenceAndLogsUi.kt + the
/// s743-blob-PresenceAndAo.kt snapshot): labels, default
/// messages, the 10-minute per-sender cooldown, the 256-sender
/// cap, and the suppression arms. The store tests run over an
/// isolated UserDefaults suite, never `.standard`.
final class PresenceTests: XCTestCase {
    // MARK: - PresenceStatus labels

    func testLabelsVerbatim() {
        XCTAssertEqual(PresenceStatus.online.label, "Online")
        XCTAssertEqual(PresenceStatus.away.label, "Away")
        XCTAssertEqual(PresenceStatus.busy.label, "Busy (Do Not Disturb)")
        XCTAssertEqual(PresenceStatus.online.shortLabel, "Online")
        XCTAssertEqual(PresenceStatus.away.shortLabel, "Away")
        XCTAssertEqual(PresenceStatus.busy.shortLabel, "Busy")
    }

    func testFromKeyCaseInsensitiveAndUnknownDefaultsOnline() {
        XCTAssertEqual(PresenceStatus.fromKey("away"), .away)
        XCTAssertEqual(PresenceStatus.fromKey("BUSY"), .busy)
        XCTAssertEqual(PresenceStatus.fromKey("  online "), .online)
        XCTAssertEqual(PresenceStatus.fromKey("nope"), .online)
        XCTAssertEqual(PresenceStatus.fromKey(nil), .online)
        XCTAssertEqual(PresenceStatus.fromKey(""), .online)
    }

    func testBuiltInAnimationUuids() {
        XCTAssertEqual(
            PresenceStatus.awayAnimId.uuidString.lowercased(),
            "fd037134-85d4-f241-72c6-4f42164fedee"
        )
        XCTAssertEqual(
            PresenceStatus.busyAnimId.uuidString.lowercased(),
            "efcf670c-2d18-8128-973a-034ebc806b67"
        )
    }

    // MARK: - PresenceConfig defaults + active reply

    func testDefaultsVerbatim() {
        let config = PresenceConfig()
        XCTAssertEqual(config.status, .online)
        XCTAssertEqual(
            config.awayMessage,
            "I am currently away from my device and will reply when I return."
        )
        XCTAssertEqual(
            config.busyMessage,
            "I am in Busy mode right now and cannot respond to messages."
        )
        XCTAssertTrue(config.busyAutoDeclineTp)
        XCTAssertTrue(config.busyAutoDeclineInventory)
        XCTAssertFalse(config.busyAutoDeclineFriend)
        XCTAssertFalse(config.busyAutoDeclineGroupInvite)
        XCTAssertEqual(config.autoAwayTimeoutSeconds, 300)
    }

    func testActiveAutoReplyTextNilWhenOnline() {
        XCTAssertNil(PresenceConfig().activeAutoReplyText())
    }

    func testActiveAutoReplyTextUsesCustomMessages() {
        var config = PresenceConfig(status: .away, awayMessage: "Out for lunch.")
        XCTAssertEqual(config.activeAutoReplyText(), "Out for lunch.")
        config = PresenceConfig(status: .busy, busyMessage: "In a meeting.")
        XCTAssertEqual(config.activeAutoReplyText(), "In a meeting.")
    }

    func testActiveAutoReplyTextBlankFallsBackToDefault() {
        let away = PresenceConfig(status: .away, awayMessage: "   ")
        XCTAssertEqual(away.activeAutoReplyText(), PresenceConfig.defaultAwayMessage)
        let busy = PresenceConfig(status: .busy, busyMessage: "")
        XCTAssertEqual(busy.activeAutoReplyText(), PresenceConfig.defaultBusyMessage)
    }

    // MARK: - PresenceStore

    func testStoreRoundTripIsolatedSuite() {
        let suiteName = "linkpoint.test.presence.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let config = PresenceConfig(
            status: .busy, awayMessage: "a", busyMessage: "b", busyAutoDeclineTp: false
        )
        PresenceStore.save(config, to: defaults)
        XCTAssertEqual(PresenceStore.load(from: defaults), config)
    }

    func testStoreCorruptBlobLoadsDefaults() {
        let suiteName = "linkpoint.test.presence.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("not json".utf8), forKey: PresenceStore.defaultsKey)
        XCTAssertEqual(PresenceStore.load(from: defaults), PresenceConfig())
    }

    func testStorePartialBlobUsesDefaultsForMissingKeys() {
        let suiteName = "linkpoint.test.presence.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        // Old blob with only a status — the messages + flag
        // fall back to the struct defaults (decodeIfPresent in
        // PresenceConfig's custom init(from:); synthesized Codable
        // would fail the whole blob on the missing keys).
        let partial = Data("{\"status\":\"AWAY\"}".utf8)
        defaults.set(partial, forKey: PresenceStore.defaultsKey)
        let loaded = PresenceStore.load(from: defaults)
        XCTAssertEqual(loaded.status, .away)
        XCTAssertEqual(loaded.awayMessage, PresenceConfig.defaultAwayMessage)
        XCTAssertEqual(loaded.busyMessage, PresenceConfig.defaultBusyMessage)
        XCTAssertTrue(loaded.busyAutoDeclineTp)
        XCTAssertTrue(loaded.busyAutoDeclineInventory)
        XCTAssertFalse(loaded.busyAutoDeclineFriend)
        XCTAssertFalse(loaded.busyAutoDeclineGroupInvite)
        XCTAssertEqual(loaded.autoAwayTimeoutSeconds, 300)
    }

    func testConfigCodableRoundTrip() throws {
        let config = PresenceConfig(
            status: .away,
            awayMessage: "x",
            busyMessage: "y",
            busyAutoDeclineTp: false,
            busyAutoDeclineInventory: false,
            busyAutoDeclineFriend: true,
            busyAutoDeclineGroupInvite: true,
            autoAwayTimeoutSeconds: 600
        )
        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(PresenceConfig.self, from: data), config)
    }

    // MARK: - PresenceAutoReplyPolicy

    private func awayConfig() -> PresenceConfig {
        PresenceConfig(status: .away, awayMessage: "Away right now.")
    }

    func testPolicyOnlineSendsNothing() {
        let policy = PresenceAutoReplyPolicy()
        XCTAssertNil(policy.evaluateReply(
            config: PresenceConfig(), senderId: UUID(), selfId: nil,
            fromGroup: false, isStandardAgentIm: true, nowMs: 1_000
        ))
    }

    func testPolicyFirstReplyThenCooldownThenAgain() {
        let policy = PresenceAutoReplyPolicy()
        let sender = UUID()
        let now: Int64 = 10_000
        XCTAssertEqual(policy.evaluateReply(
            config: awayConfig(), senderId: sender, selfId: nil,
            fromGroup: false, isStandardAgentIm: true, nowMs: now
        ),
        "Away right now.")
        // Inside the 10-minute window: suppressed.
        XCTAssertNil(policy.evaluateReply(
            config: awayConfig(), senderId: sender, selfId: nil,
            fromGroup: false, isStandardAgentIm: true,
            nowMs: now + 9 * 60 * 1_000
        ))
        // Exactly at the cooldown boundary: allowed again.
        XCTAssertEqual(policy.evaluateReply(
            config: awayConfig(), senderId: sender, selfId: nil,
            fromGroup: false, isStandardAgentIm: true,
            nowMs: now + 10 * 60 * 1_000
        ),
        "Away right now.")
    }

    func testPolicyCooldownIsPerSender() {
        let policy = PresenceAutoReplyPolicy()
        let first = UUID()
        let second = UUID()
        XCTAssertNotNil(policy.evaluateReply(
            config: awayConfig(), senderId: first, selfId: nil,
            fromGroup: false, isStandardAgentIm: true, nowMs: 5_000
        ))
        XCTAssertNotNil(policy.evaluateReply(
            config: awayConfig(), senderId: second, selfId: nil,
            fromGroup: false, isStandardAgentIm: true, nowMs: 5_001
        ))
    }

    func testPolicySuppressesSelfGroupAndNonStandard() {
        let policy = PresenceAutoReplyPolicy()
        let me = UUID()
        XCTAssertNil(policy.evaluateReply(
            config: awayConfig(), senderId: me, selfId: me,
            fromGroup: false, isStandardAgentIm: true, nowMs: 1_000
        ))
        XCTAssertNil(policy.evaluateReply(
            config: awayConfig(), senderId: UUID(), selfId: me,
            fromGroup: true, isStandardAgentIm: true, nowMs: 1_000
        ))
        XCTAssertNil(policy.evaluateReply(
            config: awayConfig(), senderId: UUID(), selfId: me,
            fromGroup: false, isStandardAgentIm: false, nowMs: 1_000
        ))
        XCTAssertNil(policy.evaluateReply(
            config: awayConfig(),
            senderId: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!,
            selfId: me, fromGroup: false, isStandardAgentIm: true, nowMs: 1_000
        ))
    }

    func testPolicyEvictsOldestSenderPastCap() {
        let policy = PresenceAutoReplyPolicy()
        // Fill the 256-sender table, then one more: the oldest
        // entry drops, so its sender may be replied to again
        // inside the cooldown.
        let first = UUID()
        XCTAssertNotNil(policy.evaluateReply(
            config: awayConfig(), senderId: first, selfId: nil,
            fromGroup: false, isStandardAgentIm: true, nowMs: 1_000
        ))
        for _ in 0 ..< 256 {
            _ = policy.evaluateReply(
                config: awayConfig(), senderId: UUID(), selfId: nil,
                fromGroup: false, isStandardAgentIm: true, nowMs: 1_001
            )
        }
        XCTAssertNotNil(policy.evaluateReply(
            config: awayConfig(), senderId: first, selfId: nil,
            fromGroup: false, isStandardAgentIm: true, nowMs: 1_002
        ))
    }

    func testPolicyClearHistoryReallows() {
        let policy = PresenceAutoReplyPolicy()
        let sender = UUID()
        XCTAssertNotNil(policy.evaluateReply(
            config: awayConfig(), senderId: sender, selfId: nil,
            fromGroup: false, isStandardAgentIm: true, nowMs: 1_000
        ))
        policy.clearHistory()
        XCTAssertNotNil(policy.evaluateReply(
            config: awayConfig(), senderId: sender, selfId: nil,
            fromGroup: false, isStandardAgentIm: true, nowMs: 1_001
        ))
    }

    // MARK: - Lossless PresenceStatus <-> MorePresenceStatus conversion

    func testPresenceStatusConvertsLosslesslyToMorePresenceStatus() {
        XCTAssertEqual(PresenceStatus.online.morePresenceStatus, .online)
        XCTAssertEqual(PresenceStatus.away.morePresenceStatus, .away)
        XCTAssertEqual(PresenceStatus.busy.morePresenceStatus, .busy)
        for status in PresenceStatus.allCases {
            let mapped = MorePresenceStatus(status)
            XCTAssertEqual(mapped, status.morePresenceStatus)
            XCTAssertEqual(PresenceStatus(mapped), status)
            XCTAssertEqual(mapped.presenceStatus, status)
        }
    }

    func testMorePresenceStatusConvertsLosslesslyToPresenceStatus() {
        XCTAssertEqual(MorePresenceStatus.online.presenceStatus, .online)
        XCTAssertEqual(MorePresenceStatus.away.presenceStatus, .away)
        XCTAssertEqual(MorePresenceStatus.busy.presenceStatus, .busy)
        for status in MorePresenceStatus.allCases {
            let mapped = PresenceStatus(status)
            XCTAssertEqual(mapped, status.presenceStatus)
            XCTAssertEqual(MorePresenceStatus(mapped), status)
            XCTAssertEqual(mapped.morePresenceStatus, status)
            XCTAssertEqual(mapped.label, status.label)
        }
    }

    func testMultiModeAutoResponseConfigDefaultsAndCodableRoundTrip() throws {
        let defaults = PresenceConfig()
        XCTAssertFalse(defaults.autoAwayOnBackground)
        XCTAssertFalse(defaults.onlineAutoResponseEnabled)
        XCTAssertFalse(defaults.nonFriendAutoResponseEnabled)
        XCTAssertFalse(defaults.mutedAutoResponseEnabled)
        XCTAssertNil(defaults.activeAutoReplyText())

        let enabledOnline = PresenceConfig(
            status: .online,
            autoAwayOnBackground: true,
            onlineAutoResponseEnabled: true,
            onlineAutoResponseMessage: "Online auto-reply.",
            nonFriendAutoResponseEnabled: true,
            nonFriendAutoResponseMessage: "Friends only.",
            mutedAutoResponseEnabled: true,
            mutedAutoResponseMessage: "Muted."
        )
        XCTAssertEqual(enabledOnline.activeAutoReplyText(), "Online auto-reply.")
        let data = try JSONEncoder().encode(enabledOnline)
        XCTAssertEqual(try JSONDecoder().decode(PresenceConfig.self, from: data), enabledOnline)
    }

    func testGroupSnoozeDefaultDurationAndPresets() {
        XCTAssertEqual(GroupSnooze.fifteenMinutesMs, 15 * 60 * 1_000)
        XCTAssertEqual(GroupSnooze.defaultDurationMs, GroupSnooze.fifteenMinutesMs)
        XCTAssertEqual(GroupSnooze.thirtyMinutesMs, 30 * 60 * 1_000)
        XCTAssertEqual(
            GroupSnooze.presetDurationsMs,
            [
                GroupSnooze.fifteenMinutesMs,
                GroupSnooze.thirtyMinutesMs,
                GroupSnooze.oneHourMs,
                GroupSnooze.eightHoursMs,
                GroupSnooze.indefinite,
            ]
        )
    }
}
