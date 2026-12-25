// XCTest goldens for SearchActionsPolicy.swift (mirror cycle
// 464, Android PR #118 feature 2c0aea4c). Android sources:
// ViewerSession.teleportToParcel, ViewerHost host-scope
// launches, GridSearchScreen group modal, ProfileIntegration-
// Test tags, SplashGestureSearchParcelTest wire goldens
// (parcel/event coords via cycle-433 directoryCoords).
// UNVERIFIED-ON-APPLE: no Xcode on the Linux VM; goldens
// cross-checked by the cycle-464 python vectors.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SearchActionsPolicyTests: XCTestCase {
    typealias P = SearchActionsPolicy

    private func profile(
        name: String = "Builders", memberCount: Int = 42,
        roleCount: Int = 3, open: Bool = true, fee: Int = 100,
        charter: String = "Build kindly.", title: String = "Builder",
        founder: UUID? = UUID()
    ) -> P.GroupModalProfile {
        P.GroupModalProfile(
            name: name, memberCount: memberCount,
            roleCount: roleCount, openEnrollment: open,
            membershipFee: fee, charter: charter,
            memberTitle: title, insigniaId: UUID(),
            founderId: founder
        )
    }

    func testTeleportToParcelRlvaGateFirst() {
        let info = P.ParcelTeleportInfo(
            name: "Builders Plaza", simName: "BuildersRegion",
            localX: 128, localY: 64, localZ: 24, regionHandle: 7
        )
        XCTAssertEqual(
            P.teleportToParcelDecision(
                canTeleportLocation: false, info: info
            ),
            .restrictedByRlva(
                notice: "Teleporting by location is restricted by RLVa"
            )
        )
        // Gate precedes the unavailable-parcel notice.
        XCTAssertEqual(
            P.teleportToParcelDecision(
                canTeleportLocation: false, info: nil
            ),
            .restrictedByRlva(notice: P.rlvaTeleportNotice)
        )
        XCTAssertEqual(
            P.teleportToParcelDecision(
                canTeleportLocation: true, info: nil
            ),
            .parcelUnavailable(
                notice: "Parcel details unavailable for teleport"
            )
        )
        XCTAssertEqual(P.parcelInfoTimeoutSeconds, 8)
    }

    func testTeleportToParcelRoutingAndLabel() {
        let byHandle = P.ParcelTeleportInfo(
            name: "Builders Plaza", simName: "BuildersRegion",
            localX: 128.9, localY: 64.2, localZ: 24,
            regionHandle: 7
        )
        XCTAssertEqual(
            P.teleportToParcelDecision(
                canTeleportLocation: true, info: byHandle
            ),
            .byHandle(handle: 7, x: 128.9, y: 64.2, z: 24,
                      label: "Builders Plaza (128, 64, 24)")
        )
        let blankName = P.ParcelTeleportInfo(
            name: "  ", simName: "BuildersRegion",
            localX: 1, localY: 2, localZ: 3, regionHandle: 0
        )
        XCTAssertEqual(
            P.teleportToParcelDecision(
                canTeleportLocation: true, info: blankName
            ),
            .bySimName(name: "BuildersRegion", x: 1, y: 2, z: 3)
        )
        let nowhere = P.ParcelTeleportInfo(
            name: "Lost", simName: "",
            localX: 1, localY: 2, localZ: 3, regionHandle: 0
        )
        XCTAssertEqual(
            P.teleportToParcelDecision(
                canTeleportLocation: true, info: nowhere
            ),
            .destinationUnavailable(
                notice: "Destination coordinates unavailable for Lost"
            )
        )
    }

    func testDialogTeleportHostScopeRouting() {
        XCTAssertEqual(P.teleportLaunchScope,
                       .hostScopeSurvivesDialogClose)
        XCTAssertEqual(P.defaultDestinationLabel, "Map Destination")
        // SplashGestureSearchParcelTest parcel golden: globals
        // 256128/256064 flags 0x01 -> local 128/64, Moderate.
        let parcel = MapSearchTeleportPolicy.directoryCoords(
            globalX: 256_128, globalY: 256_064, globalZ: 24,
            flags: 0x01
        )
        XCTAssertEqual(parcel.localX, 128, accuracy: 0.01)
        XCTAssertEqual(parcel.localY, 64, accuracy: 0.01)
        XCTAssertEqual(parcel.maturityLabel, "Moderate")
        XCTAssertNotEqual(parcel.regionHandle, 0)
        if case .hostByRegionHandle(let h, _, _, _, let label) =
            P.dialogTeleportRoute(name: "Builders Plaza",
                                  simName: "BuildersRegion",
                                  coords: parcel) {
            XCTAssertEqual(h, parcel.regionHandle)
            XCTAssertEqual(label, "Builders Plaza (128, 64, 24)")
        } else { XCTFail("expected host handle route") }
        // Event golden: globals 256140/256090 -> local 140/90.
        let event = MapSearchTeleportPolicy.directoryCoords(
            globalX: 256_140, globalY: 256_090, globalZ: 26,
            flags: 0
        )
        XCTAssertEqual(event.localX, 140, accuracy: 0.01)
        XCTAssertEqual(event.localY, 90, accuracy: 0.01)
        let zero = MapSearchTeleportPolicy.DirectoryCoords(
            gridX: 0, gridY: 0, localX: 1, localY: 2, localZ: 3,
            regionHandle: 0, maturityLabel: "General"
        )
        XCTAssertEqual(
            P.dialogTeleportRoute(name: "X", simName: "Sim",
                                  coords: zero),
            .hostBySimName(name: "Sim", x: 1, y: 2, z: 3)
        )
        XCTAssertEqual(
            P.dialogTeleportRoute(name: "X", simName: "",
                                  coords: zero),
            .none
        )
    }

    func testGroupModalCopy() {
        let p = profile()
        XCTAssertEqual(P.groupTitle(p), "Builders")
        XCTAssertEqual(P.groupTitle(profile(name: " ")), "Group")
        XCTAssertEqual(P.groupSubtitle(p),
                       "42 members · Open enrollment · Fee: L$100")
        XCTAssertEqual(
            P.groupSubtitle(profile(open: false, fee: 0)),
            "42 members · Invite only · Free"
        )
        XCTAssertEqual(P.insigniaContentDescription(p),
                       "Builders insignia")
        XCTAssertEqual(P.memberTitleLine(p),
                       "Member title: Builder")
        XCTAssertEqual(P.memberTitleLine(profile(title: "")),
                       "Member title: —")
        XCTAssertEqual(P.rolesLine(p),
                       "3 roles · Open enrollment")
        XCTAssertEqual(P.charterHeading, "CHARTER")
        XCTAssertEqual(P.charterText(p), "Build kindly.")
        XCTAssertEqual(P.charterText(profile(charter: "")),
                       "No group charter provided.")
        XCTAssertEqual(P.joinLabel(p), "Join Group (L$100)")
        XCTAssertEqual(P.joinLabel(profile(fee: 0)), "Join Group")
        XCTAssertEqual(P.confirmJoinLabel(p),
                       "Confirm Join (L$100)")
    }

    func testFeeBannerAndFounderGates() {
        let p = profile()
        XCTAssertTrue(P.feeBannerVisible(p, isMember: false))
        XCTAssertFalse(P.feeBannerVisible(p, isMember: true))
        XCTAssertFalse(P.feeBannerVisible(
            profile(open: false), isMember: false
        ))
        XCTAssertFalse(P.feeBannerVisible(
            profile(fee: 0), isMember: false
        ))
        XCTAssertEqual(
            P.feeBannerText(p, needsFeeConfirmation: false),
            "Joining this group charges a L$100 enrollment fee."
        )
        XCTAssertEqual(
            P.feeBannerText(p, needsFeeConfirmation: true),
            "Confirm joining Builders for L$100. "
                + "Tap Confirm Join to proceed."
        )
        XCTAssertEqual(P.feeBannerTint(needsFeeConfirmation: true),
                       .tertiary)
        XCTAssertEqual(P.feeBannerTint(needsFeeConfirmation: false),
                       .primary)
        XCTAssertTrue(P.founderButtonVisible(
            p, needsFeeConfirmation: false
        ))
        XCTAssertFalse(P.founderButtonVisible(
            p, needsFeeConfirmation: true
        ))
        XCTAssertFalse(P.founderButtonVisible(
            profile(founder: nil), needsFeeConfirmation: false
        ))
        XCTAssertEqual(P.founderDisplayName(knownName: nil),
                       "Founder")
        XCTAssertEqual(P.founderDisplayName(knownName: "Ada"),
                       "Ada")
    }

    func testLayoutAndTags() {
        XCTAssertEqual(P.actionMinHeightPt, 48)
        XCTAssertEqual(P.forbiddenActionMinHeightPt, 40)
        XCTAssertEqual(P.groupModalScrollMaxHeightPt, 360)
        XCTAssertEqual(P.insigniaSizePt, 56)
        XCTAssertEqual(P.feeBannerIconSizePt, 18)
        XCTAssertEqual(P.groupDialogTag, "grid_search_group_dialog")
        XCTAssertEqual(P.groupFounderProfileTag,
                       "grid_search_group_founder_profile")
        XCTAssertEqual(P.groupJoinTag, "grid_search_group_join")
        XCTAssertEqual(P.groupJoinConfirmTag,
                       "grid_search_group_join_confirm")
        XCTAssertEqual(P.groupInviteOnlyTag,
                       "grid_search_group_invite_only")
        XCTAssertEqual(P.placeTeleportTag,
                       "grid_search_place_teleport")
        XCTAssertEqual(P.eventTeleportTag,
                       "grid_search_event_teleport")
        XCTAssertEqual(P.groupProfileAlias, "awaitGroupProfile")
    }
}

// Session 1917: relative event-day stepping
// (Android 4cd2af93 Previous/Next day labels).
final class GridSearchEventDayStep1917Tests: XCTestCase {
    func testEventDayStepLabels1917() {
        typealias Policy = GridSearchEventDayStepPolicy
        XCTAssertEqual(Policy.previousDayTitle, "Previous day")
        XCTAssertEqual(Policy.nextDayTitle, "Next day")
        XCTAssertEqual(Policy.todayTitle, "Today")
        // Absolute filter titles stay Yesterday/Tomorrow.
        XCTAssertEqual(
            GridSearchEventDayFilter.yesterday.title,
            "Yesterday"
        )
        XCTAssertEqual(
            GridSearchEventDayFilter.tomorrow.title,
            "Tomorrow"
        )
    }

    func testEventDayStepSelection1917() {
        typealias Policy = GridSearchEventDayStepPolicy
        for offset in [-365, -1, 0, 1, 365] {
            XCTAssertFalse(
                Policy.isPreviousSelected(
                    currentOffset: offset
                )
            )
            XCTAssertFalse(
                Policy.isNextSelected(
                    currentOffset: offset
                )
            )
        }
        XCTAssertTrue(
            Policy.isTodaySelected(currentOffset: 0)
        )
        XCTAssertFalse(
            Policy.isTodaySelected(currentOffset: -1)
        )
        XCTAssertFalse(
            Policy.isTodaySelected(currentOffset: 1)
        )
    }

    func testEventDayStepClampAndEnable1917() {
        typealias Policy = GridSearchEventDayStepPolicy
        XCTAssertEqual(Policy.minimumOffset, -365)
        XCTAssertEqual(Policy.maximumOffset, 365)
        XCTAssertEqual(
            Policy.steppedOffset(
                currentOffset: 0, deltaDays: -1
            ),
            -1
        )
        XCTAssertEqual(
            Policy.steppedOffset(
                currentOffset: 0, deltaDays: 1
            ),
            1
        )
        XCTAssertEqual(
            Policy.steppedOffset(
                currentOffset: -365, deltaDays: -1
            ),
            -365
        )
        XCTAssertEqual(
            Policy.steppedOffset(
                currentOffset: 365, deltaDays: 1
            ),
            365
        )
        XCTAssertEqual(
            Policy.steppedOffset(
                currentOffset: 364, deltaDays: 30
            ),
            365
        )
        XCTAssertTrue(
            Policy.canStepPrevious(
                currentOffset: -364, canStepDays: true
            )
        )
        XCTAssertFalse(
            Policy.canStepPrevious(
                currentOffset: -365, canStepDays: true
            )
        )
        XCTAssertFalse(
            Policy.canStepPrevious(
                currentOffset: 0, canStepDays: false
            )
        )
        XCTAssertTrue(
            Policy.canStepNext(
                currentOffset: 364, canStepDays: true
            )
        )
        XCTAssertFalse(
            Policy.canStepNext(
                currentOffset: 365, canStepDays: true
            )
        )
        XCTAssertFalse(
            Policy.canStepNext(
                currentOffset: 0, canStepDays: false
            )
        )
    }
}
