import CoreGraphics
import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests for `RadarScreenModel`: dot projection, tap hit-testing,
/// distance-sorted resident list, action sheet routing (including
/// explicit disabled reasons), and VoiceOver spatial summary generation.
final class RadarScreenTests: XCTestCase {
    // MARK: - Helpers

    private func makeMarker(
        id: String = UUID().uuidString,
        name: String? = "Alice Resident",
        kind: MinimapMarkerKind = .other,
        x: Double = 128,
        y: Double = 128,
        z: Double = 25,
        distance: Double? = 15,
        bearing: Double? = 0,
        altitudeMark: MinimapAltitudeMark = .none
    ) -> MinimapMarker {
        MinimapMarker(
            id: id,
            name: name,
            kind: kind,
            x: x,
            y: y,
            z: z,
            distanceMetres: distance,
            bearingDegrees: bearing,
            altitudeMark: altitudeMark,
            isLeader: false,
            pingType: nil
        )
    }

    private func makeSnapshot(
        regionName: String? = "Ahern",
        selfPosition: (x: Double, y: Double, z: Double)? = (128, 128, 25),
        markers: [MinimapMarker]
    ) -> MinimapSnapshot {
        MinimapSnapshot(
            regionName: regionName,
            regionHandle: 0,
            selfPosition: selfPosition,
            markers: markers,
            waypoint: nil,
            isVectorGrid: false
        )
    }

    // MARK: - Dot projection (via RadarMapGeometry.regionCoordsToCanvasOffset)

    func testProjectedDotsMatchRadarMapGeometryNorthUp() {
        let north = RadarResident(marker: makeMarker(name: "North", x: 128, y: 256, distance: 128))
        let south = RadarResident(marker: makeMarker(name: "South", x: 128, y: 0, distance: 128))
        let east = RadarResident(marker: makeMarker(name: "East", x: 256, y: 128, distance: 128))
        let west = RadarResident(marker: makeMarker(name: "West", x: 0, y: 128, distance: 128))

        let dots = RadarScreenModel.projectedDots(
            from: [north, south, east, west],
            canvasWidth: 256,
            canvasHeight: 256
        )
        XCTAssertEqual(dots.count, 4)

        // North (+Y = 256) sits at top of canvas (canvasY = 0)
        XCTAssertEqual(dots[0].canvasX, 128, accuracy: 0.01)
        XCTAssertEqual(dots[0].canvasY, 0, accuracy: 0.01)
        // South (Y = 0) sits at bottom of canvas (canvasY = 256)
        XCTAssertEqual(dots[1].canvasX, 128, accuracy: 0.01)
        XCTAssertEqual(dots[1].canvasY, 256, accuracy: 0.01)
        // East (+X = 256) sits at right edge
        XCTAssertEqual(dots[2].canvasX, 256, accuracy: 0.01)
        XCTAssertEqual(dots[2].canvasY, 128, accuracy: 0.01)
        // West (X = 0) sits at left edge
        XCTAssertEqual(dots[3].canvasX, 0, accuracy: 0.01)
        XCTAssertEqual(dots[3].canvasY, 128, accuracy: 0.01)
    }

    func testSelfCanvasUnitPointAndPixelPointMatchRadarMapGeometry() {
        let snapshot = makeSnapshot(selfPosition: (64, 192, 30), markers: [])
        let unit = RadarScreenModel.selfCanvasUnitPoint(from: snapshot)
        XCTAssertEqual(unit.x, 0.25, accuracy: 0.001)
        XCTAssertEqual(unit.y, 0.25, accuracy: 0.001)

        let pixel = RadarScreenModel.selfCanvasPoint(from: snapshot, canvasWidth: 200, canvasHeight: 200)
        XCTAssertNotNil(pixel)
        XCTAssertEqual(pixel?.x ?? -1, 50, accuracy: 0.01)
        XCTAssertEqual(pixel?.y ?? -1, 50, accuracy: 0.01)

        // Nil snapshot falls back to centre (0.5, 0.5)
        let fallback = RadarScreenModel.selfCanvasUnitPoint(from: nil)
        XCTAssertEqual(fallback, CGPoint(x: 0.5, y: 0.5))
        XCTAssertNil(RadarScreenModel.selfCanvasPoint(from: nil, canvasWidth: 200, canvasHeight: 200))
    }

    // MARK: - Tap hit-testing (via RadarMapGeometry.hitTestAvatarOnCanvas)

    func testHitTestSelectsResidentWithinHitRadiusAndMissesOutside() {
        let alice = RadarResident(marker: makeMarker(name: "Alice", x: 64, y: 192, distance: 10))
        let bob = RadarResident(marker: makeMarker(name: "Bob", x: 192, y: 64, distance: 20))
        let residents = [alice, bob]

        // Canvas 256x256: Alice is at (64, 64), Bob is at (192, 192)
        let hitAlice = RadarScreenModel.hitTestResident(
            tapX: 70, tapY: 60,
            canvasWidth: 256, canvasHeight: 256,
            residents: residents,
            hitRadiusPx: 22
        )
        XCTAssertEqual(hitAlice?.id, alice.id)

        let hitBob = RadarScreenModel.hitTestResident(
            tapX: 190, tapY: 195,
            canvasWidth: 256, canvasHeight: 256,
            residents: residents,
            hitRadiusPx: 22
        )
        XCTAssertEqual(hitBob?.id, bob.id)

        // Centre (128, 128) is far outside hitRadiusPx of both dots
        let miss = RadarScreenModel.hitTestResident(
            tapX: 128, tapY: 128,
            canvasWidth: 256, canvasHeight: 256,
            residents: residents,
            hitRadiusPx: 22
        )
        XCTAssertNil(miss)
    }

    func testHitTestPrefersCloserDotAndBreaksTiesToLaterResident() {
        let first = RadarResident(marker: makeMarker(name: "First", x: 128, y: 128, distance: 5))
        let second = RadarResident(marker: makeMarker(name: "Second", x: 128, y: 128, distance: 5))
        let hit = RadarScreenModel.hitTestResident(
            tapX: 128, tapY: 128,
            canvasWidth: 256, canvasHeight: 256,
            residents: [first, second],
            hitRadiusPx: 22
        )
        // RadarMapGeometry.hitTestAvatarOnCanvas breaks ties to the later avatar (dist <= bestDist)
        XCTAssertEqual(hit?.id, second.id)
    }

    // MARK: - Distance-sorted resident list & row formatting

    func testResidentsFiltersNonAvatarsAndSortsByDistanceAscending() {
        let far = makeMarker(name: "Far Friend", kind: .friend, distance: 80, altitudeMark: .above)
        let near = makeMarker(name: "Near Stranger", kind: .other, distance: 12, altitudeMark: .below)
        let unknown = makeMarker(name: "Unknown Dist", kind: .other, distance: nil)
        let ping = makeMarker(id: "ping-1", name: "Ping", kind: .pingPin, distance: 1)
        let waypoint = makeMarker(id: "waypoint", name: "Waypoint", kind: .waypointFlag, distance: 2)
        let selfMarker = makeMarker(id: "self", name: "You", kind: .selfMarker, distance: 0)

        let snapshot = makeSnapshot(markers: [far, ping, unknown, waypoint, near, selfMarker])
        let residents = RadarScreenModel.residents(from: snapshot)

        XCTAssertEqual(residents.map(\.displayName), ["Near Stranger", "Far Friend", "Unknown Dist"])
        XCTAssertFalse(residents[0].isFriend)
        XCTAssertEqual(residents[0].altitudeGlyph, "v")
        XCTAssertEqual(residents[0].distanceText, "12 m")
        XCTAssertTrue(residents[1].isFriend)
        XCTAssertEqual(residents[1].altitudeGlyph, "^")
        XCTAssertEqual(residents[2].distanceText, "—")
    }

    func testResidentRowAccessibilityLabelIncludesFriendDistanceBearingAltitude() {
        let resident = RadarResident(marker: makeMarker(
            name: "Pal Friendly",
            kind: .friend,
            distance: 18.4,
            bearing: 90,
            altitudeMark: .above
        ))
        XCTAssertEqual(resident.accessibilityLabel, "Pal Friendly, Friend, 18 meters, E, above")
    }

    // MARK: - Action sheet routing

    func testActionRoutingIMAndPay() {
        let partnerId = UUID()
        let resident = RadarResident(marker: makeMarker(
            id: partnerId.uuidString,
            name: "Pal Friendly",
            kind: .friend,
            x: 140, y: 128, z: 25,
            distance: 12
        ))
        let availability = RadarActionAvailability(
            isConnected: true,
            hasSelfPosition: true,
            hasValidUUID: true,
            directTeleportSupported: true,
            profileLookupSupported: false,
            avatarMuteSupported: false,
            isFollowingTarget: false
        )

        var sentIM: (UUID, String)?
        var openedPayment: PaymentTarget?
        let handlers = RadarActionHandlers(
            sendInstantMessage: { id, text in
                sentIM = (id, text)
                return true
            },
            openPaymentModal: { target in
                openedPayment = target
            }
        )

        // Blank IM fails cleanly
        let blankResult = RadarScreenModel.routeAction(
            .instantMessage,
            for: resident,
            availability: availability,
            messageText: "   ",
            handlers: handlers
        )
        XCTAssertEqual(blankResult, .failed(reason: "Enter a message before sending."))
        XCTAssertNil(sentIM)

        // Non-blank IM invokes sendInstantMessage
        let imResult = RadarScreenModel.routeAction(
            .instantMessage,
            for: resident,
            availability: availability,
            messageText: "Hello there!",
            handlers: handlers
        )
        XCTAssertEqual(imResult, .sentInstantMessage(partnerId: partnerId, text: "Hello there!"))
        XCTAssertEqual(sentIM?.0, partnerId)
        XCTAssertEqual(sentIM?.1, "Hello there!")

        // Pay invokes openPaymentModal with PaymentTarget.resident
        let payResult = RadarScreenModel.routeAction(
            .pay,
            for: resident,
            availability: availability,
            handlers: handlers
        )
        let expectedTarget = PaymentTarget.resident(id: partnerId, name: "Pal Friendly")
        XCTAssertEqual(payResult, .openedPayment(expectedTarget))
        XCTAssertEqual(openedPayment, expectedTarget)
    }

    func testActionRoutingIMBlockedNoticeWording() {
        // Session 1478: a refused radar IM under `@sendim=n`
        // reports the restriction notice; with no notice
        // (per-target exception / ordinary failure) the
        // generic wording stands.
        let partnerId = UUID()
        let resident = RadarResident(marker: makeMarker(
            id: partnerId.uuidString,
            name: "Pal Friendly",
            kind: .friend,
            x: 140, y: 128, z: 25,
            distance: 12
        ))
        let availability = RadarActionAvailability(
            isConnected: true,
            hasSelfPosition: true,
            hasValidUUID: true,
            directTeleportSupported: true,
            profileLookupSupported: false,
            avatarMuteSupported: false,
            isFollowingTarget: false
        )
        let notice = "Sending IMs is blocked by an RLVa "
            + "restriction (@sendim)."
        let blocked = RadarScreenModel.routeAction(
            .instantMessage,
            for: resident,
            availability: availability,
            messageText: "Hello there!",
            handlers: RadarActionHandlers(
                sendInstantMessage: { _, _ in false },
                imSendBlockedNotice: { id in
                    id == partnerId ? notice : nil
                }
            )
        )
        XCTAssertEqual(blocked, .failed(reason: notice))
        let ordinary = RadarScreenModel.routeAction(
            .instantMessage,
            for: resident,
            availability: availability,
            messageText: "Hello there!",
            handlers: RadarActionHandlers(
                sendInstantMessage: { _, _ in false }
            )
        )
        XCTAssertEqual(
            ordinary,
            .failed(reason: "Could not send instant message.")
        )
    }

    func testActionRoutingTeleportComputesCoordinatesViaRadarMapGeometry() {
        let resident = RadarResident(marker: makeMarker(
            name: "Target",
            x: 150, y: 128, z: 30,
            distance: 22
        ))
        let myPos = (x: 128.0, y: 128.0, z: 25.0)
        let availability = RadarActionAvailability(
            isConnected: true,
            hasSelfPosition: true,
            hasValidUUID: true,
            directTeleportSupported: true,
            profileLookupSupported: false,
            avatarMuteSupported: false,
            isFollowingTarget: false
        )

        var receivedCoords: RadarCoords?
        let handlers = RadarActionHandlers(
            teleportToAvatar: { _, coords in
                receivedCoords = coords
                return "Ahern (149, 128, 30)"
            }
        )

        let result = RadarScreenModel.routeAction(
            .teleportToAvatar,
            for: resident,
            availability: availability,
            myPosition: myPos,
            handlers: handlers
        )

        let expected = RadarMapGeometry.teleportToAvatarDestination(
            target: (150, 128, 30),
            myPosition: (128, 128, 25),
            targetIsCoarse: true
        )
        XCTAssertEqual(receivedCoords?.x ?? 0, expected.x, accuracy: 0.001)
        XCTAssertEqual(receivedCoords?.y ?? 0, expected.y, accuracy: 0.001)
        XCTAssertEqual(receivedCoords?.z ?? 0, expected.z, accuracy: 0.001)
        XCTAssertEqual(
            result,
            .startedTeleport(
                destination: "Ahern (149, 128, 30)",
                coords: RadarCoords(x: expected.x, y: expected.y, z: expected.z)
            )
        )
    }

    func testActionRoutingFollowAndStopFollow() {
        let targetId = UUID()
        let resident = RadarResident(marker: makeMarker(
            id: targetId.uuidString,
            name: "Runner",
            x: 140, y: 140, z: 25
        ))

        var engine = AutoPilotEngine()
        var stopCalled = false
        let handlers = RadarActionHandlers(
            followAvatar: { id, name, pos in
                engine.startFollowing(
                    targetId: id,
                    targetName: name,
                    targetPosition: pos,
                    from: (128, 128, 25)
                )
            },
            stopFollowing: {
                stopCalled = true
                engine.stop()
            }
        )

        let startAvailability = RadarActionAvailability(
            isConnected: true,
            hasSelfPosition: true,
            hasValidUUID: true,
            directTeleportSupported: true,
            profileLookupSupported: false,
            avatarMuteSupported: false,
            isFollowingTarget: false
        )
        let startResult = RadarScreenModel.routeAction(
            .follow,
            for: resident,
            availability: startAvailability,
            handlers: handlers
        )
        XCTAssertEqual(startResult, .startedFollow(targetId: targetId, targetName: "Runner"))
        if case .following(let id, let name, _) = engine.state {
            XCTAssertEqual(id, targetId)
            XCTAssertEqual(name, "Runner")
        } else {
            XCTFail("Expected AutoPilotEngine to be following target")
        }

        let stopAvailability = RadarActionAvailability(
            isConnected: true,
            hasSelfPosition: true,
            hasValidUUID: true,
            directTeleportSupported: true,
            profileLookupSupported: false,
            avatarMuteSupported: false,
            isFollowingTarget: true
        )
        let stopResult = RadarScreenModel.routeAction(
            .follow,
            for: resident,
            availability: stopAvailability,
            handlers: handlers
        )
        XCTAssertEqual(stopResult, .stoppedFollow)
        XCTAssertTrue(stopCalled)
        XCTAssertEqual(engine.state, .idle)
    }

    func testUnavailableBaseExportsReturnExplicitDisabledReasons() {
        let resident = RadarResident(marker: makeMarker(name: "Resident"))
        let availability = RadarActionAvailability(
            isConnected: true,
            hasSelfPosition: true,
            hasValidUUID: true,
            directTeleportSupported: false,
            profileLookupSupported: false,
            avatarMuteSupported: false,
            isFollowingTarget: false
        )
        let handlers = RadarActionHandlers()

        let profileResult = RadarScreenModel.routeAction(
            .profile, for: resident, availability: availability, handlers: handlers
        )
        XCTAssertEqual(profileResult, .disabled(reason: RadarActionAvailability.profileMissingExportReason))

        let muteResult = RadarScreenModel.routeAction(
            .mute, for: resident, availability: availability, handlers: handlers
        )
        XCTAssertEqual(muteResult, .disabled(reason: RadarActionAvailability.muteMissingExportReason))

        let tpResult = RadarScreenModel.routeAction(
            .teleportToAvatar, for: resident, availability: availability, myPosition: (128, 128, 25), handlers: handlers
        )
        XCTAssertEqual(tpResult, .disabled(reason: RadarActionAvailability.directTeleportMissingExportReason))
    }

    // MARK: - VoiceOver spatial summary

    func testVoiceOverSpatialSummaryEmptyDisconnectedAndNearby() {
        XCTAssertEqual(
            RadarScreenModel.spatialSummary(from: nil),
            "Region radar: not connected"
        )

        let emptySnapshot = makeSnapshot(markers: [
            makeMarker(id: "waypoint", name: "Flag", kind: .waypointFlag, distance: 5),
        ])
        XCTAssertEqual(
            RadarScreenModel.spatialSummary(from: emptySnapshot),
            "Region radar: 0 other avatars nearby"
        )

        let oneNorth = makeSnapshot(
            selfPosition: (128, 128, 25),
            markers: [
                makeMarker(name: "NorthPal", kind: .friend, x: 128, y: 148, z: 25, distance: 20),
            ]
        )
        XCTAssertEqual(
            RadarScreenModel.spatialSummary(from: oneNorth),
            "Region radar: 1 avatar nearby, nearest 20 meters North"
        )

        let multiple = makeSnapshot(
            selfPosition: (128, 128, 25),
            markers: [
                makeMarker(name: "Far", kind: .other, x: 128, y: 200, z: 25, distance: 72),
                makeMarker(name: "NearEast", kind: .friend, x: 138, y: 128, z: 25, distance: 10),
                makeMarker(id: "ping-1", name: "Ping", kind: .pingPin, x: 129, y: 128, z: 25, distance: 1),
            ]
        )
        XCTAssertEqual(
            RadarScreenModel.spatialSummary(from: multiple),
            "Region radar: 2 avatars nearby, nearest 10 meters East"
        )

        // Unknown self position must never invent a compass bearing
        let unknownSelf = makeSnapshot(
            selfPosition: nil,
            markers: [
                makeMarker(name: "Someone", kind: .other, x: 140, y: 140, z: 25, distance: 14),
            ]
        )
        XCTAssertEqual(
            RadarScreenModel.spatialSummary(from: unknownSelf),
            "Region radar: 1 avatar nearby, nearest 14 meters"
        )
    }

    func testRadarUnknownDistanceNeverOnChip() {
        // Genuine 0 stays 0, rounding matches, unknown is nil
        // (renders "—" / omitted), huge saturates instead of
        // trapping in Int(rounded()). Android b03adaae.
        XCTAssertEqual(
            RadarDistanceRounding.displayRoundedMeters(distanceMeters: 0), 0
        )
        XCTAssertEqual(
            RadarDistanceRounding.displayRoundedMeters(distanceMeters: 14.4), 14
        )
        XCTAssertEqual(
            RadarDistanceRounding.displayRoundedMeters(distanceMeters: 14.5), 15
        )
        XCTAssertNil(RadarDistanceRounding.displayRoundedMeters(distanceMeters: -5))
        XCTAssertNil(RadarDistanceRounding.displayRoundedMeters(distanceMeters: .nan))
        XCTAssertNil(
            RadarDistanceRounding.displayRoundedMeters(distanceMeters: .infinity)
        )
        XCTAssertEqual(
            RadarDistanceRounding.displayRoundedMeters(distanceMeters: 1e30),
            Int.max
        )
        XCTAssertNil(RadarDistanceRounding.saturatingRoundedMeters(.nan))
        XCTAssertEqual(
            RadarDistanceRounding.saturatingRoundedMeters(-1e30), Int.min
        )
        XCTAssertEqual(MinimapDistanceLabel.text(metres: -5), "\u{2014}")
        XCTAssertEqual(MinimapDistanceLabel.text(metres: .nan), "\u{2014}")
        XCTAssertEqual(
            MinimapDistanceLabel.text(metres: 1e30), "\(Int.max) m"
        )
    }

    func testReminderToneBannerRoleMapping() {
        // Session 1547: bannerRole moved to the SwiftPM-included
        // AccessibleControls.swift; GridSearchView reads it.
        XCTAssertEqual(EventReminderFeedbackTone.status.bannerRole, .status)
        XCTAssertEqual(EventReminderFeedbackTone.warning.bannerRole, .warning)
        XCTAssertEqual(EventReminderFeedbackTone.error.bannerRole, .error)
    }

    func testExtremeDistancesAndCoordinatesDoNotTrap() {
        let huge = RadarResident(marker: makeMarker(distance: 1e30))
        XCTAssertEqual(huge.distanceText, "\(Int.max) m")
        XCTAssertTrue(huge.accessibilityLabel.contains("\(Int.max) meters"))
        let genuine = RadarResident(marker: makeMarker(distance: 18.4))
        XCTAssertEqual(genuine.distanceText, "18 m")

        let extreme = RadarResident(marker: makeMarker(x: 1e30, y: .nan, z: -.infinity))
        XCTAssertNil(RadarScreenModel.hitTestResident(
            tapX: 10, tapY: 10, canvasWidth: 256, canvasHeight: 256,
            residents: [extreme]
        ))

        let unknownDistance = makeSnapshot(markers: [
            makeMarker(x: .nan, distance: nil),
        ])
        XCTAssertEqual(
            RadarScreenModel.spatialSummary(from: unknownDistance),
            "Region radar: 1 avatar nearby"
        )
        let noBearing = makeSnapshot(markers: [
            makeMarker(x: .nan, distance: 14),
        ])
        XCTAssertEqual(
            RadarScreenModel.spatialSummary(from: noBearing),
            "Region radar: 1 avatar nearby, nearest 14 meters"
        )
        let farSummary = makeSnapshot(markers: [
            makeMarker(x: 1e30, y: 128, distance: 1e30),
        ])
        XCTAssertEqual(
            RadarScreenModel.spatialSummary(from: farSummary),
            "Region radar: 1 avatar nearby, nearest \(Int.max) meters East"
        )
    }

    // Session 1973 (iOS): a nil-UUID radar resident
    // carries no agent identity -- uuid is nil, so
    // hasValidUUID/action guards do not address
    // actions to the nil agent (c1078 contact gate).
    func testNilIdRadarResidentHasNoUUID1973() {
        func resident(_ id: String) -> RadarResident {
            RadarResident(
                id: id, name: "Nil", kind: .other,
                x: 0, y: 0, z: 0, distanceMetres: 1,
                bearingDegrees: 0, altitudeMark: .none)
        }
        XCTAssertNil(resident(
            "00000000-0000-0000-0000-000000000000").uuid)
        XCTAssertNil(resident(
            "00000000-0000-0000-0000-000000000000"
                .uppercased()).uuid)
        XCTAssertNil(resident("legacy-key").uuid)
        XCTAssertNotNil(resident(
            "00000000-0000-0000-0000-000000000001").uuid)
        XCTAssertNotNil(resident(
            "123E4567-E89B-12D3-A456-426614174000").uuid)
    }

    // Mirror cycle 1082 (Android 90887b1a): nil-id
    // radar residents are dropped, not merely
    // action-guarded (s1973) -- they must not be
    // counted, keyed, plotted or selected, and
    // duplicate nil entries must not collide.
    // Partial-zero ids are real and kept.
    func testNilRadarResidentsDropped1082() {
        let nilId = "00000000-0000-0000-0000-000000000000"
        let partialId = "00000000-0000-0000-0000-000000000001"
        let realId = "123E4567-E89B-12D3-A456-426614174000"
        let snapshot = makeSnapshot(markers: [
            makeMarker(id: nilId, name: "Nil", distance: 1),
            makeMarker(
                id: nilId.uppercased(), name: "Nil Two",
                distance: 2),
            makeMarker(id: partialId, name: "Partial", distance: 5),
            makeMarker(id: realId, name: "Real", distance: 9),
        ])
        XCTAssertEqual(
            RadarScreenModel.residents(from: snapshot).map(\.id),
            [partialId, realId])
        XCTAssertEqual(
            RadarScreenModel.spatialSummary(from: makeSnapshot(
                markers: [
                    makeMarker(id: nilId, name: "Nil", distance: 1),
                    makeMarker(
                        id: partialId, name: "Partial", distance: 5),
                ])),
            "Region radar: 1 avatar nearby, nearest 5 meters"
                + " at current position")
        let nilResident = RadarResident(
            marker: makeMarker(id: nilId, name: "Nil", distance: 1))
        let partialResident = RadarResident(
            marker: makeMarker(
                id: partialId, name: "Partial", distance: 5))
        XCTAssertEqual(
            RadarScreenModel.projectedDots(
                from: [nilResident, partialResident],
                canvasWidth: 256, canvasHeight: 256).map(\.id),
            [partialId])
        XCTAssertNil(RadarScreenModel.hitTestResident(
            tapX: 128, tapY: 128,
            canvasWidth: 256, canvasHeight: 256,
            residents: [nilResident]))
        XCTAssertEqual(
            RadarScreenModel.hitTestResident(
                tapX: 128, tapY: 128,
                canvasWidth: 256, canvasHeight: 256,
                residents: [nilResident, partialResident])?.id,
            partialId)
    }

    // MARK: - Filter, sort, RLVa gating, and status metadata

    func testFilterAndSortResidentsSupportsSearchFilterChipsAndSortModes() {
        let alice = RadarResident(
            marker: makeMarker(id: "id-a", name: "Alice", kind: .other, z: 25, distance: 12)
        )
        let bob = RadarResident(
            marker: makeMarker(id: "id-b", name: "Bob", kind: .friend, z: 28, distance: 45)
        )
        let cara = RadarResident(
            marker: makeMarker(id: "id-c", name: "Cara", kind: .other, z: 50, distance: 8)
        )
        let residents = [bob, alice, cara]

        let chatOnly = RadarScreenModel.filterAndSortResidents(
            residents,
            filter: .chatRange,
            sort: .distance,
            selfZ: 25
        )
        XCTAssertEqual(chatOnly.map(\.id), ["id-c", "id-a"])

        let friendsOnly = RadarScreenModel.filterAndSortResidents(
            residents,
            filter: .friends,
            sort: .distance,
            selfZ: 25
        )
        XCTAssertEqual(friendsOnly.map(\.id), ["id-b"])

        let sameAlt = RadarScreenModel.filterAndSortResidents(
            residents,
            filter: .sameAltitude,
            sort: .distance,
            selfZ: 25
        )
        XCTAssertEqual(sameAlt.map(\.id), ["id-a", "id-b"])

        let byName = RadarScreenModel.filterAndSortResidents(
            residents,
            sort: .name,
            selfZ: 25
        )
        XCTAssertEqual(byName.map(\.id), ["id-a", "id-b", "id-c"])

        let byAltitude = RadarScreenModel.filterAndSortResidents(
            residents,
            sort: .altitude,
            selfZ: 25
        )
        XCTAssertEqual(byAltitude.map(\.id), ["id-a", "id-b", "id-c"])

        let friendsFirst = RadarScreenModel.filterAndSortResidents(
            residents,
            sort: .friendsFirst,
            selfZ: 25
        )
        XCTAssertEqual(friendsFirst.map(\.id), ["id-b", "id-c", "id-a"])

        let searched = RadarScreenModel.filterAndSortResidents(
            residents,
            query: "  ali ",
            selfZ: 25
        )
        XCTAssertEqual(searched.map(\.id), ["id-a"])
    }

    func testFilterAndSortResidentsEnforcesRlvaShowNamesAndShowLocGates() {
        let zoe = RadarResident(
            marker: makeMarker(id: "id-1", name: "Zoe", kind: .other, z: 25, distance: 10)
        )
        let ada = RadarResident(
            marker: makeMarker(id: "id-2", name: "Ada", kind: .other, z: 80, distance: 10)
        )

        // @shownames=n clears search query, falls back .name sort to .distance, and breaks ties by id (not name).
        XCTAssertEqual(RadarScreenModel.effectiveAvatarSearchQuery("Ada", hideNames: true), "")
        XCTAssertEqual(
            RadarScreenModel.effectiveAvatarSort(.name, hideNames: true, hideLocation: false),
            .distance
        )
        let gatedByNames = RadarScreenModel.filterAndSortResidents(
            [ada, zoe],
            query: "Ada",
            filter: .all,
            sort: .name,
            selfZ: 25,
            hideNames: true,
            hideLocation: false
        )
        XCTAssertEqual(gatedByNames.map(\.id), ["id-1", "id-2"])

        // @showloc=n falls back .sameAltitude filter to .all and .altitude sort to .distance.
        XCTAssertEqual(
            RadarScreenModel.effectiveAvatarFilter(.sameAltitude, hideLocation: true),
            .all
        )
        XCTAssertEqual(
            RadarScreenModel.effectiveAvatarSort(.altitude, hideNames: false, hideLocation: true),
            .distance
        )
        let farSameAlt = RadarResident(
            marker: makeMarker(id: "id-far", name: "Far", kind: .other, z: 25, distance: 40)
        )
        let nearHighAlt = RadarResident(
            marker: makeMarker(id: "id-near", name: "Near", kind: .other, z: 90, distance: 5)
        )
        let gatedByLoc = RadarScreenModel.filterAndSortResidents(
            [farSameAlt, nearHighAlt],
            filter: .sameAltitude,
            sort: .altitude,
            selfZ: 25,
            hideNames: false,
            hideLocation: true
        )
        XCTAssertEqual(gatedByLoc.map(\.id), ["id-near", "id-far"])
    }

    func testRadarResidentStatusMetadataAndSeenDurationFormatting() {
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        let resident = RadarResident(
            marker: makeMarker(id: "id-status", name: "Nyx", distance: 12),
            firstSeenAt: baseDate,
            isTyping: true,
            isSitting: true
        )
        XCTAssertTrue(resident.isTyping)
        XCTAssertTrue(resident.isSitting)
        XCTAssertTrue(resident.accessibilityLabel.contains("typing"))
        XCTAssertTrue(resident.accessibilityLabel.contains("sitting"))
        XCTAssertEqual(
            resident.seenDurationText(referenceDate: baseDate.addingTimeInterval(45)),
            "45s"
        )
        XCTAssertEqual(
            resident.seenDurationText(referenceDate: baseDate.addingTimeInterval(180)),
            "3m"
        )
        XCTAssertEqual(
            resident.seenDurationText(referenceDate: baseDate.addingTimeInterval(4800)),
            "1h 20m"
        )
    }
}
