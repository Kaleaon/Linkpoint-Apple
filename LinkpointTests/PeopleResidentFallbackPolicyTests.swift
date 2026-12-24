import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 776 (iOS), staged c766: Android c719f72a vectors.
final class PeopleResidentFallbackPolicyTests: XCTestCase {
    private func name(_ value: String?, hide: Bool = false) -> String {
        PeopleResidentFallbackPolicy.displayName(
            value, hideNames: hide,
            residentFallback: "Resident", aResidentFallback: "A resident"
        )
    }

    func testPresentNameWins() {
        XCTAssertEqual(name("Kal"), "Kal")
        XCTAssertEqual(name("  Kal  "), "Kal")
    }

    func testEmptyAndBlankFallBack() {
        XCTAssertEqual(name(nil), "Resident")
        XCTAssertEqual(name(""), "Resident")
        XCTAssertEqual(name("   "), "Resident")
    }

    func testHiddenNamesNeverLeak() {
        XCTAssertEqual(name("Kal", hide: true), "A resident")
        XCTAssertEqual(name(nil, hide: true), "A resident")
        XCTAssertEqual(name("", hide: true), "A resident")
    }
}

/// Session 1676: Android 9926675d people presence/follow.
final class PeoplePresenceAndFollowLabelsTests: XCTestCase {
    func testEnglishPresenceStatusAndFollow() {
        let labels = PeoplePresenceAndFollowLabels.english
        XCTAssertEqual(labels.presenceLabel(online: true), "Online")
        XCTAssertEqual(labels.presenceLabel(online: false), "Offline")
        XCTAssertEqual(labels.presenceLabel(online: nil),
                       "Status unknown")
        XCTAssertEqual(labels.statusLabel(online: true, blocked: true),
                       "Online · Blocked")
        XCTAssertEqual(labels.statusLabel(online: nil, blocked: false),
                       "Status unknown")
        XCTAssertEqual(labels.followLabel(isFollowing: false), "Follow")
        XCTAssertEqual(labels.followLabel(isFollowing: true), "Stop")
    }

    func testLocalizedResolveTrimsAndKeepsValues() {
        let values = [
            "shell.people.presence_online": "  Verbunden ",
            "shell.people.presence_offline": "Getrennt",
            "shell.people.status_unknown": "Status unbekannt",
            "shell.people.badge_blocked": "Blockiert",
            "shell.people.follow": "Folgen",
            "shell.people.stop": "Stoppen",
        ]
        let labels = PeoplePresenceAndFollowLabels.resolve {
            values[$0.rawValue] ?? $0.rawValue
        }
        XCTAssertEqual(labels.online, "Verbunden")
        XCTAssertEqual(labels.statusLabel(online: nil, blocked: true),
                       "Status unbekannt · Blockiert")
        XCTAssertEqual(labels.followLabel(isFollowing: false), "Folgen")
    }

    func testDegradationPerFieldToEnglish() {
        let labels = PeoplePresenceAndFollowLabels.resolve { key in
            switch key.rawValue {
            case "shell.people.presence_online": return "   "
            case "shell.people.presence_offline":
                return "shell.people.presence_offline"
            case "shell.people.status_unknown":
                return "social_people_status_unknown"
            case "shell.people.badge_blocked": return "Blocked %1$@"
            case "shell.people.follow": return "Fol\u{0007}gen"
            default: return "Stoppen"
            }
        }
        XCTAssertEqual(labels.online, "Online")
        XCTAssertEqual(labels.offline, "Offline")
        XCTAssertEqual(labels.statusUnknown, "Status unknown")
        XCTAssertEqual(labels.blocked, "Blocked")
        XCTAssertEqual(labels.follow, "Follow")
        XCTAssertEqual(labels.stop, "Stoppen")
    }

    func testPeopleKeysRegistered() {
        let raw = Set(L10n.Shell.People.allKeys.map(\.rawValue))
        XCTAssertTrue(raw.isSuperset(of: [
            "shell.people.presence_online",
            "shell.people.presence_offline",
            "shell.people.status_unknown",
            "shell.people.badge_blocked",
            "shell.people.follow",
            "shell.people.stop",
        ]))
    }
}

/// Mirror cycle 1026 (Android 3d384622): null-UUID
/// display name is never seeded, stored, or served.
final class Mirror1026DisplayNameNullIdTests: XCTestCase {
    private let nullId = DisplayNameCacheNullIdPolicy.nullId
    private let realId = UUID(uuidString:
        "00000000-0000-0000-0000-000000000309")!

    func testNullIdNeverServedOrStored() {
        XCTAssertFalse(DisplayNameCacheNullIdPolicy
            .mayServe(agentId: nullId))
        XCTAssertFalse(DisplayNameCacheNullIdPolicy
            .mayStore(agentId: nullId))
        XCTAssertTrue(DisplayNameCacheNullIdPolicy
            .mayServe(agentId: realId))
        XCTAssertTrue(DisplayNameCacheNullIdPolicy
            .mayStore(agentId: realId))
    }

    func testSeedOutcomesAndBatchSkip() {
        XCTAssertEqual(DisplayNameCacheNullIdPolicy
            .seedOutcome(agentId: nullId),
            .buildOnlyReturnValue)
        XCTAssertEqual(DisplayNameCacheNullIdPolicy
            .seedOutcome(agentId: realId), .store)
        let batch = DisplayNameCacheNullIdPolicy
            .batchSeedEntries(from: [
                (agentId: nullId, value: "Ghost Resident"),
                (agentId: realId, value: "Real Resident"),
            ])
        XCTAssertEqual(batch, [realId: "Real Resident"])
    }

    func testSnapshotAndPayloadDropNullId() {
        let poisoned: [UUID: String] = [
            nullId: "Ghost", realId: "Real",
        ]
        XCTAssertEqual(DisplayNameCacheNullIdPolicy
            .storedEntries(from: poisoned),
            [realId: "Real"])
        XCTAssertTrue(DisplayNameCacheNullIdPolicy
            .storedEntries(from: [nullId: "Ghost"])
            .isEmpty)
    }
}
