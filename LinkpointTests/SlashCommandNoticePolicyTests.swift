// Mirror cycle 802/803 (iOS): slash-command notice policy pins.
// UNVERIFIED-ON-APPLE (no Xcode in this sandbox).

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SlashCommandNoticePolicyTests: XCTestCase {
    typealias Kind = SlashCommandNoticePolicy.Kind

    func testNineDispatchedKindsOnly() {
        XCTAssertEqual(Kind.allCases.count, 9)
        XCTAssertEqual(
            Kind.allCases.filter(\.isError).count,
            1
        )
    }

    func testArgumentCounts() {
        XCTAssertEqual(Kind.teleportCoords.argumentCount, 3)
        XCTAssertEqual(Kind.following.argumentCount, 1)
        XCTAssertEqual(Kind.teleportHome.argumentCount, 0)
        XCTAssertEqual(Kind.homeSet.argumentCount, 0)
        XCTAssertEqual(Kind.autopilotStopped.argumentCount, 0)
    }

    func testEnglishFallbackOnRawKey() {
        let text = SlashCommandNoticePolicy.formatted(
            .teleportHome,
            resolve: { $0 }
        )
        XCTAssertEqual(text, "Teleporting home")
    }

    func testEnglishFallbackOnBlank() {
        let text = SlashCommandNoticePolicy.formatted(
            .following,
            arguments: ["Ada"],
            resolve: { _ in "  " }
        )
        XCTAssertEqual(text, "Following Ada")
    }

    func testPositionalSubstitution() {
        let text = SlashCommandNoticePolicy.formatted(
            .teleportCoords,
            arguments: ["128", "64", "30"],
            resolve: { $0 }
        )
        XCTAssertEqual(text, "Teleporting to 128, 64, 30")
    }

    func testMissingArgumentLeavesPlaceholder() {
        let text = SlashCommandNoticePolicy.formatted(
            .teleportTarget,
            resolve: { $0 }
        )
        XCTAssertEqual(text, "Teleporting to %1$@")
    }

    func testSurplusArgumentsIgnored() {
        let text = SlashCommandNoticePolicy.formatted(
            .autopilotStopped,
            arguments: ["extra"],
            resolve: { $0 }
        )
        XCTAssertEqual(text, "Auto-Pilot stopped")
    }

    func testResolvedCatalogWins() {
        let text = SlashCommandNoticePolicy.formatted(
            .lookingAt,
            arguments: ["Ada"],
            resolve: { _ in "Regard de %1$@" }
        )
        XCTAssertEqual(text, "Regard de Ada")
    }

    func testSurfacesShareText() {
        let notice = SlashCommandNoticePolicy.formatted(
            .homeSet,
            surface: .composerNotice,
            resolve: { $0 }
        )
        let spoken = SlashCommandNoticePolicy.formatted(
            .homeSet,
            surface: .voiceOverAnnouncement,
            resolve: { $0 }
        )
        XCTAssertEqual(notice, spoken)
    }

    func testOnlyErrorsAllowHaptic() {
        XCTAssertTrue(
            Kind.teleportRegionNotStarted.allowsHaptic
        )
        XCTAssertFalse(Kind.teleportHome.allowsHaptic)
        XCTAssertFalse(Kind.following.allowsHaptic)
    }

    func testStableIdsNeverLocalize() {
        XCTAssertEqual(
            Kind.teleportHome.stableId,
            "world_chat_status_teleport_home"
        )
        XCTAssertEqual(
            Kind.teleportHome.key,
            "shell.chat.slash_world_chat_status_teleport_home"
        )
    }

    func testTypedKeysMatchCatalogKeys() {
        for kind in Kind.allCases {
            XCTAssertEqual(
                kind.key,
                "shell.chat.slash_\(kind.rawValue)"
            )
            XCTAssertTrue(
                L10n.Shell.Chat.allKeys.contains(
                    L10nKey(rawValue: kind.key)
                )
            )
        }
    }

    // Mirror cycle 881: Auto-Pilot stop messages.
    func testStopMessageEnglishByteIdentical() {
        XCTAssertEqual(
            AutoPilotStopMessageLabels.autopilotStopped(
                template: "Auto-Pilot stopped"
            ),
            "Auto-Pilot stopped"
        )
        XCTAssertEqual(
            AutoPilotStopMessageLabels.stoppedFollowing(
                template: "Stopped following"
            ),
            "Stopped following"
        )
    }

    func testStopMessageDegradesOnRawKeyAndBlank() {
        XCTAssertEqual(
            AutoPilotStopMessageLabels.autopilotStopped(
                template: L10n.Shell.Chat
                    .slashAutopilotStopped.rawValue
            ),
            "Auto-Pilot stopped"
        )
        XCTAssertEqual(
            AutoPilotStopMessageLabels.stoppedFollowing(
                template: "  "
            ),
            "Stopped following"
        )
        XCTAssertEqual(
            AutoPilotStopMessageLabels.stoppedFollowing(
                template: "social_people_stopped_following"
            ),
            "Stopped following"
        )
    }

    func testStopMessageLocalizedTemplatePassesThrough() {
        XCTAssertEqual(
            AutoPilotStopMessageLabels.stoppedFollowing(
                template: "Folgen beendet"
            ),
            "Folgen beendet"
        )
        XCTAssertEqual(
            L10n.Shell.Radar.peopleStoppedFollowing.rawValue,
            "social_people_stopped_following"
        )
        XCTAssertTrue(
            L10n.Shell.Radar.allKeys.contains(
                L10n.Shell.Radar.peopleStoppedFollowing
            )
        )
    }
}
