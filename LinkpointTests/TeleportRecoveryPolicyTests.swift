// Mirror cycle 692 (iOS): XCTest for the teleport
// region-health pre-check + recovery-sheet policy (design
// 819fb6ad, Windows c691 T953-T958 in iOS parameters).
// UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class TeleportRecoveryPolicyTests: XCTestCase {
    private func held(
        online: Bool?,
        count: Int? = nil,
        capacity: Int? = nil,
        age: Double = 5
    ) -> HeldRegionHealthData {
        HeldRegionHealthData(
            simulatorOnline: online,
            agentCount: count,
            capacity: capacity,
            ageSeconds: age
        )
    }

    func testUnknownOrStaleHealthProceedsNeverBlocks() {
        XCTAssertEqual(
            TeleportRecoveryPolicy.precheck(
                clientOnline: true,
                destinationRegion: "Kenophobe",
                held: nil,
                maxAgeSeconds: 60
            ),
            .proceedUnknownHealth
        )
        XCTAssertEqual(
            TeleportRecoveryPolicy.precheck(
                clientOnline: true,
                destinationRegion: "Kenophobe",
                held: held(online: false, age: 3600),
                maxAgeSeconds: 60
            ),
            .proceedUnknownHealth
        )
        XCTAssertEqual(
            TeleportRecoveryPolicy.health(
                held: held(online: nil, count: 3),
                maxAgeSeconds: 60
            ),
            .unknown
        )
    }

    func testProvenOfflineAndFullBlockOnlineProceeds() {
        XCTAssertEqual(
            TeleportRecoveryPolicy.precheck(
                clientOnline: true,
                destinationRegion: "Kenophobe",
                held: held(online: false),
                maxAgeSeconds: 60
            ),
            .blocked(.regionOffline)
        )
        XCTAssertEqual(
            TeleportRecoveryPolicy.precheck(
                clientOnline: true,
                destinationRegion: "Kenophobe",
                held: held(online: true, count: 40, capacity: 40),
                maxAgeSeconds: 60
            ),
            .blocked(.regionFull)
        )
        XCTAssertEqual(
            TeleportRecoveryPolicy.precheck(
                clientOnline: true,
                destinationRegion: "Kenophobe",
                held: held(online: true, count: 3, capacity: 40),
                maxAgeSeconds: 60
            ),
            .proceed
        )
    }

    func testClientOfflineAndCoordinateOnlyJump() {
        XCTAssertEqual(
            TeleportRecoveryPolicy.precheck(
                clientOnline: false,
                destinationRegion: "Kenophobe",
                held: held(online: true),
                maxAgeSeconds: 60
            ),
            .blocked(.clientOffline)
        )
        XCTAssertEqual(
            TeleportRecoveryPolicy.precheck(
                clientOnline: true,
                destinationRegion: nil,
                held: nil,
                maxAgeSeconds: 60
            ),
            .proceedInSimulator
        )
        XCTAssertEqual(
            TeleportRecoveryPolicy.precheck(
                clientOnline: true,
                destinationRegion: "  ",
                held: held(online: false),
                maxAgeSeconds: 60
            ),
            .proceedInSimulator
        )
    }

    func testBadgeAndCodeKeysAndIcons() {
        XCTAssertEqual(
            TeleportRegionHealth.unknown.badgeLabelKey,
            "teleport.region.health.unknown"
        )
        XCTAssertEqual(
            TeleportRecoveryCode.regionFull.titleKey,
            "teleport.recovery.region_full.title"
        )
        XCTAssertEqual(
            TeleportRecoveryCode.transferTimeout.iconName,
            "wifi.slash"
        )
        XCTAssertEqual(
            TeleportRecoveryCode.regionFull.iconName,
            "person.2.fill"
        )
        XCTAssertEqual(
            TeleportRecoveryCode.regionOffline.iconName,
            "exclamationmark.triangle.fill"
        )
    }

    func testHistoryRowHealthAnnouncedExactlyOnce() {
        // Mirror cycle 713: the history-row badge is
        // accessibility-hidden, so a proven verdict rides
        // the row's single VoiceOver label exactly once;
        // unknown/blank adds nothing.
        let base = "Teleport to Kenophobe"
        XCTAssertEqual(
            TeleportRegionHealth.online
                .historyRowAccessibilityLabel(
                    base: base, healthLabel: "Online"
                ),
            "Teleport to Kenophobe, Online"
        )
        XCTAssertEqual(
            TeleportRegionHealth.offline
                .historyRowAccessibilityLabel(
                    base: base, healthLabel: "Offline"
                ),
            "Teleport to Kenophobe, Offline"
        )
        XCTAssertEqual(
            TeleportRegionHealth.full
                .historyRowAccessibilityLabel(
                    base: base, healthLabel: " Full "
                ),
            "Teleport to Kenophobe, Full"
        )
        XCTAssertEqual(
            TeleportRegionHealth.unknown
                .historyRowAccessibilityLabel(
                    base: base, healthLabel: "Unknown"
                ),
            base
        )
        XCTAssertEqual(
            TeleportRegionHealth.online
                .historyRowAccessibilityLabel(
                    base: base, healthLabel: "  "
                ),
            base
        )
    }

    func testRetryAttemptCountingAndNoStacking() {
        var controller = TeleportRecoveryController()
        controller.raise(TeleportRecoverySheet(
            code: .regionFull,
            region: "Kenophobe",
            coordsText: "<128, 128, 26>",
            attempt: 1,
            simulatorReason: nil
        ))
        XCTAssertNil(controller.sheet?.attemptLabel)
        XCTAssertEqual(
            controller.retry(),
            .redispatch(
                region: "Kenophobe",
                attempt: 2,
                rerunPrecheck: true
            )
        )
        XCTAssertEqual(controller.sheet?.attemptLabel, "ATTEMPT #2")
        XCTAssertEqual(controller.retry(), .none)
        controller.retryFailed(
            code: .transferTimeout,
            simulatorReason: "sim said no"
        )
        XCTAssertEqual(controller.sheet?.attempt, 2)
        XCTAssertEqual(controller.sheet?.code, .transferTimeout)
        XCTAssertEqual(controller.sheet?.simulatorReason, "sim said no")
        XCTAssertEqual(
            controller.sheet?.targetText,
            "Kenophobe <128, 128, 26>"
        )
    }

    func testHomeDismissSupersedeAndClientOffline() {
        var controller = TeleportRecoveryController()
        controller.raise(TeleportRecoverySheet(
            code: .regionOffline,
            region: "Kenophobe",
            coordsText: nil,
            attempt: 1,
            simulatorReason: nil
        ))
        XCTAssertEqual(controller.sheet?.targetText, "Kenophobe")
        XCTAssertFalse(controller.homeActionAvailable(homeRegion: nil))
        XCTAssertEqual(
            controller.teleportHome(homeRegion: nil),
            .none
        )
        XCTAssertNotNil(controller.sheet)
        XCTAssertEqual(
            controller.teleportHome(homeRegion: " Home "),
            .teleportHome(region: "Home")
        )
        XCTAssertNil(controller.sheet)

        controller.raise(TeleportRecoverySheet(
            code: .clientOffline,
            region: "Kenophobe",
            coordsText: nil,
            attempt: 1,
            simulatorReason: nil
        ))
        XCTAssertEqual(controller.retry(), .reconnect)
        XCTAssertFalse(
            controller.homeActionAvailable(homeRegion: "Home")
        )
        controller.dismiss()
        XCTAssertNil(controller.sheet)

        controller.raise(TeleportRecoverySheet(
            code: .regionFull,
            region: "Kenophobe",
            coordsText: nil,
            attempt: 3,
            simulatorReason: nil
        ))
        controller.supersedeAtDispatch()
        XCTAssertNil(controller.sheet)
        XCTAssertEqual(controller.retry(), .none)
    }
}
