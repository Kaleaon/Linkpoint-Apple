// AreaSearchRangeTests.swift — Pure-Swift XCTest suite for region-wide
// Area Search range filtering, coordinate formatting, subtitle formatting,
// and local teleport availability (`AreaSearchRangeModel`).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AreaSearchRangeTests: XCTestCase {
    // MARK: - Default Range & Skybox Inclusion

    func testDefaultRangeIsRegionInfinity() {
        XCTAssertEqual(AreaSearchRangeModel.defaultRangeFilter, .region)
        XCTAssertTrue(AreaSearchRangeFilter.region.maxDistanceMetres.isInfinite)
        XCTAssertEqual(AreaSearchRangeFilter.m256.maxDistanceMetres, 256.0, accuracy: 0.001)
        XCTAssertEqual(AreaSearchRangeFilter.m512.maxDistanceMetres, 512.0, accuracy: 0.001)
    }

    func testSkyboxAt4096MetersIncludedInRegionAndExcludedInNarrowRanges() {
        let groundPos = (x: 128.0, y: 128.0, z: 25.0)
        let skyboxDist = AreaSearchRangeModel.distanceMetres(
            from: groundPos,
            to: (x: 128.0, y: 128.0, z: 4096.0)
        )
        XCTAssertNotNil(skyboxDist)
        XCTAssertEqual(skyboxDist ?? 0, 4071.0, accuracy: 0.01)

        XCTAssertTrue(AreaSearchRangeModel.matchesRange(skyboxDist, filter: .region))
        XCTAssertFalse(AreaSearchRangeModel.matchesRange(skyboxDist, filter: .m256))
        XCTAssertFalse(AreaSearchRangeModel.matchesRange(skyboxDist, filter: .m512))
    }

    func testRangeFilterBoundaries() {
        XCTAssertTrue(AreaSearchRangeModel.matchesRange(nil, filter: .region))
        XCTAssertFalse(AreaSearchRangeModel.matchesRange(nil, filter: .m256))
        XCTAssertFalse(AreaSearchRangeModel.matchesRange(nil, filter: .m512))

        XCTAssertTrue(AreaSearchRangeModel.matchesRange(256.0, filter: .m256))
        XCTAssertFalse(AreaSearchRangeModel.matchesRange(256.01, filter: .m256))
        XCTAssertTrue(AreaSearchRangeModel.matchesRange(512.0, filter: .m512))
        XCTAssertFalse(AreaSearchRangeModel.matchesRange(512.01, filter: .m512))
    }

    // MARK: - Coordinate & Subtitle Formatting

    func testCoordinateFormattingRoundsToWholeMeters() {
        XCTAssertEqual(formatAreaSearchCoordinates(x: 128.4, y: 64.6, z: 4095.8), "(128, 65, 4096)")
        XCTAssertEqual(formatAreaSearchCoordinates(x: 0.0, y: 255.4, z: 21.5), "(0, 255, 22)")
        XCTAssertNil(AreaSearchRangeModel.formatAreaSearchCoordinates(x: 128.0, y: nil, z: 25.0))
    }

    func testDistanceAndCoordinatesFormatting() {
        XCTAssertEqual(
            AreaSearchRangeModel.formatDistanceAndCoordinates(
                distanceMetres: 42.6,
                x: 128.4,
                y: 64.6,
                z: 30.2
            ),
            "43 m · (128, 65, 30)"
        )
        XCTAssertEqual(
            AreaSearchRangeModel.formatDistanceAndCoordinates(
                distanceMetres: nil,
                x: 10.0,
                y: 20.0,
                z: 4000.0
            ),
            "(10, 20, 4000)"
        )
        XCTAssertNil(
            AreaSearchRangeModel.formatDistanceAndCoordinates(
                distanceMetres: nil,
                x: nil,
                y: nil,
                z: nil
            )
        )
    }

    func testSubtitleFormattingAcrossFilters() {
        XCTAssertEqual(
            AreaSearchRangeModel.formatAreaSearchSubtitle(matchCount: 0, rangeFilter: .region),
            "0 matches in region"
        )
        XCTAssertEqual(
            AreaSearchRangeModel.formatAreaSearchSubtitle(matchCount: 1, rangeFilter: .region),
            "1 match in region"
        )
        XCTAssertEqual(
            AreaSearchRangeModel.formatAreaSearchSubtitle(matchCount: 14, rangeFilter: .region),
            "14 matches in region"
        )
        XCTAssertEqual(
            AreaSearchRangeModel.formatAreaSearchSubtitle(matchCount: 5, rangeFilter: .m256),
            "5 matches within 256 m"
        )
        XCTAssertEqual(
            AreaSearchRangeModel.formatAreaSearchSubtitle(matchCount: 1, rangeFilter: .m512),
            "1 match within 512 m"
        )
    }

    // MARK: - One-Tap Teleport Availability & Local Avatar Detection

    func testTeleportAvailabilityGating() {
        let local = AreaSearchRangeModel.evaluateTeleportAvailability(
            isLocalAvatar: true,
            isConnected: true,
            isRlvaTeleportAllowed: true,
            hasCoordinates: true
        )
        XCTAssertEqual(local, .hiddenForLocalAvatar)
        XCTAssertFalse(local.isVisible)

        let disconnected = AreaSearchRangeModel.evaluateTeleportAvailability(
            isLocalAvatar: false,
            isConnected: false,
            isRlvaTeleportAllowed: true,
            hasCoordinates: true
        )
        XCTAssertTrue(disconnected.isVisible)
        XCTAssertFalse(disconnected.isAllowed)
        XCTAssertNotNil(disconnected.blockedReason)

        let rlvaBlocked = AreaSearchRangeModel.evaluateTeleportAvailability(
            isLocalAvatar: false,
            isConnected: true,
            isRlvaTeleportAllowed: false,
            hasCoordinates: true
        )
        XCTAssertTrue(rlvaBlocked.isVisible)
        XCTAssertFalse(rlvaBlocked.isAllowed)
        XCTAssertTrue(rlvaBlocked.blockedReason?.contains("RLVa") == true)

        let missingCoords = AreaSearchRangeModel.evaluateTeleportAvailability(
            isLocalAvatar: false,
            isConnected: true,
            isRlvaTeleportAllowed: true,
            hasCoordinates: false
        )
        XCTAssertFalse(missingCoords.isAllowed)
        XCTAssertNotNil(missingCoords.blockedReason)

        let allowed = AreaSearchRangeModel.evaluateTeleportAvailability(
            isLocalAvatar: false,
            isConnected: true,
            isRlvaTeleportAllowed: true,
            hasCoordinates: true
        )
        XCTAssertEqual(allowed, .allowed)
        XCTAssertTrue(allowed.isVisible)
        XCTAssertTrue(allowed.isAllowed)
        XCTAssertNil(allowed.blockedReason)
    }

    func testLocalAvatarDetection() {
        let selfId = UUID()
        let selfObj = TextModeObject(
            localId: 1,
            fullId: selfId.uuidString,
            isAvatar: true,
            isAnimeshRoot: false,
            name: "Me"
        )
        let otherAvatar = TextModeObject(
            localId: 2,
            fullId: UUID().uuidString,
            isAvatar: true,
            isAnimeshRoot: false,
            name: "Alice"
        )
        let nonAvatarWithSameId = TextModeObject(
            localId: 3,
            fullId: selfId.uuidString,
            isAvatar: false,
            isAnimeshRoot: false,
            name: "Attachment"
        )

        XCTAssertTrue(AreaSearchRangeModel.isLocalAvatar(object: selfObj, localAgentId: selfId))
        XCTAssertFalse(AreaSearchRangeModel.isLocalAvatar(object: otherAvatar, localAgentId: selfId))
        XCTAssertFalse(AreaSearchRangeModel.isLocalAvatar(object: nonAvatarWithSameId, localAgentId: selfId))
        XCTAssertFalse(AreaSearchRangeModel.isLocalAvatar(object: selfObj, localAgentId: nil))
    }

    func testFocusButtonLabelsAndStatusFormatting() {
        XCTAssertEqual(AreaSearchRangeModel.focusButtonLabel, "Focus")
        XCTAssertEqual(
            AreaSearchRangeModel.focusButtonAccessibilityLabel(for: "Vendor Booth"),
            "Focus camera on Vendor Booth"
        )
        XCTAssertEqual(
            AreaSearchRangeModel.focusStartedStatus(for: "Vendor Booth", coordinates: "(128, 64, 30)"),
            "Focusing camera on Vendor Booth at (128, 64, 30)."
        )
    }
}
