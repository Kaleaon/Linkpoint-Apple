// RadarPolarScopeTests.swift — Pure-Swift XCTest suite for the self-centered
// square-root Polar Radar Scope model (`RadarPolarScopeModel`).

import CoreGraphics
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class RadarPolarScopeTests: XCTestCase {
    // MARK: - Distance Band Classification

    func testClassifyDistanceBandBoundaries() {
        XCTAssertEqual(classifyDistanceBand(0.0), .whisper)
        XCTAssertEqual(classifyDistanceBand(10.0), .whisper)
        XCTAssertEqual(classifyDistanceBand(10.01), .chat)
        XCTAssertEqual(classifyDistanceBand(20.0), .chat)
        XCTAssertEqual(classifyDistanceBand(20.01), .shout)
        XCTAssertEqual(classifyDistanceBand(100.0), .shout)
        XCTAssertEqual(classifyDistanceBand(100.01), .outOfRange)
        XCTAssertEqual(classifyDistanceBand(256.0), .outOfRange)
        XCTAssertEqual(classifyDistanceBand(Double.nan), .outOfRange)
        XCTAssertEqual(classifyDistanceBand(-1.0), .outOfRange)
    }

    // MARK: - Square-Root Polar Ring Separation

    func testSqrtPolarRingRadiiAreStrictlySeparated() {
        let scopeRadius: CGFloat = 140.0
        let rWhisper = polarRingRadius(distanceMetres: 10, scopeRadius: scopeRadius)
        let rChat = polarRingRadius(distanceMetres: 20, scopeRadius: scopeRadius)
        let rShout = polarRingRadius(distanceMetres: 100, scopeRadius: scopeRadius)
        let rEdge = polarRingRadius(distanceMetres: 256, scopeRadius: scopeRadius)

        XCTAssertGreaterThan(rWhisper, 0)
        XCTAssertLessThan(rWhisper, rChat)
        XCTAssertLessThan(rChat, rShout)
        XCTAssertLessThan(rShout, rEdge)
        XCTAssertEqual(Double(rEdge), Double(scopeRadius), accuracy: 0.001)

        // Exact sqrt ratios: sqrt(10/256), sqrt(20/256), sqrt(100/256)
        XCTAssertEqual(Double(rWhisper), Double(scopeRadius) * sqrt(10.0 / 256.0), accuracy: 0.01)
        XCTAssertEqual(Double(rChat), Double(scopeRadius) * sqrt(20.0 / 256.0), accuracy: 0.01)
        XCTAssertEqual(Double(rShout), Double(scopeRadius) * sqrt(100.0 / 256.0), accuracy: 0.01)
    }

    // MARK: - Self-Centering & Corner Residents

    func testCornerResidentsStayCenteredOnSelf() {
        let canvasW: Float = 300
        let canvasH: Float = 300

        let sw = polarCoordsToCanvasOffset(
            targetX: 2, targetY: 2,
            selfX: 2, selfY: 2,
            canvasWidth: canvasW, canvasHeight: canvasH
        )
        XCTAssertEqual(sw.x, 150, accuracy: 0.001)
        XCTAssertEqual(sw.y, 150, accuracy: 0.001)

        let ne = polarCoordsToCanvasOffset(
            targetX: 254, targetY: 254,
            selfX: 254, selfY: 254,
            canvasWidth: canvasW, canvasHeight: canvasH
        )
        XCTAssertEqual(ne.x, 150, accuracy: 0.001)
        XCTAssertEqual(ne.y, 150, accuracy: 0.001)
    }

    func testNorthUpAndEastRightOrientation() {
        let canvasW: Float = 300
        let canvasH: Float = 300

        // Target 20m North (+Y in region) -> smaller canvas Y (up).
        let north = polarCoordsToCanvasOffset(
            targetX: 128, targetY: 148,
            selfX: 128, selfY: 128,
            canvasWidth: canvasW, canvasHeight: canvasH
        )
        XCTAssertEqual(north.x, 150, accuracy: 0.01)
        XCTAssertLessThan(north.y, 150)

        // Target 20m East (+X in region) -> larger canvas X (right).
        let east = polarCoordsToCanvasOffset(
            targetX: 148, targetY: 128,
            selfX: 128, selfY: 128,
            canvasWidth: canvasW, canvasHeight: canvasH
        )
        XCTAssertGreaterThan(east.x, 150)
        XCTAssertEqual(east.y, 150, accuracy: 0.01)
    }

    func testPolarProjectionAndInverseRoundTrip() {
        let canvasW: Float = 320
        let canvasH: Float = 320
        let selfX: Float = 128
        let selfY: Float = 128

        let sampleTargets: [(Float, Float)] = [
            (128, 128),
            (136, 134),
            (108, 148),
            (190, 80),
            (40, 210),
        ]

        for (tx, ty) in sampleTargets {
            let canvas = polarCoordsToCanvasOffset(
                targetX: tx, targetY: ty,
                selfX: selfX, selfY: selfY,
                canvasWidth: canvasW, canvasHeight: canvasH
            )
            let recovered = polarCanvasOffsetToRegionCoords(
                tapX: canvas.x, tapY: canvas.y,
                selfX: selfX, selfY: selfY,
                canvasWidth: canvasW, canvasHeight: canvasH
            )
            XCTAssertEqual(recovered.x, tx, accuracy: 0.05)
            XCTAssertEqual(recovered.y, ty, accuracy: 0.05)
        }
    }

    func testInverseClampsToRegionBounds() {
        let recovered = polarCanvasOffsetToRegionCoords(
            tapX: 400, tapY: -200,
            selfX: 250, selfY: 250,
            canvasWidth: 300, canvasHeight: 300
        )
        XCTAssertGreaterThanOrEqual(recovered.x, 0)
        XCTAssertLessThanOrEqual(recovered.x, 256)
        XCTAssertGreaterThanOrEqual(recovered.y, 0)
        XCTAssertLessThanOrEqual(recovered.y, 256)
    }

    // MARK: - Polar Hit Testing (Avatars & Objects)

    func testHitTestPolarResidentAndObject() {
        let canvasW: Float = 300
        let canvasH: Float = 300
        let selfX: Float = 128
        let selfY: Float = 128

        let alice = RadarResident(
            id: UUID().uuidString,
            name: "Alice",
            kind: .friend,
            x: 143,
            y: 128,
            z: 25,
            distanceMetres: 15,
            bearingDegrees: 90,
            altitudeMark: .none
        )
        let chair = RadarPolarObject(
            localId: 42,
            fullId: UUID().uuidString,
            name: "Sky Chair",
            x: 128,
            y: 158,
            z: 25,
            distanceMetres: 30
        )

        let alicePt = polarCoordsToCanvasOffset(
            targetX: 143, targetY: 128,
            selfX: selfX, selfY: selfY,
            canvasWidth: canvasW, canvasHeight: canvasH
        )
        let chairPt = polarCoordsToCanvasOffset(
            targetX: 128, targetY: 158,
            selfX: selfX, selfY: selfY,
            canvasWidth: canvasW, canvasHeight: canvasH
        )

        let hitAvatar = RadarPolarScopeModel.hitTestPolarTarget(
            tapX: alicePt.x + 2,
            tapY: alicePt.y - 2,
            canvasWidth: canvasW,
            canvasHeight: canvasH,
            selfX: selfX,
            selfY: selfY,
            residents: [alice],
            objects: [chair]
        )
        XCTAssertEqual(hitAvatar, .avatar(alice))

        let hitObject = RadarPolarScopeModel.hitTestPolarTarget(
            tapX: chairPt.x - 1,
            tapY: chairPt.y + 1,
            canvasWidth: canvasW,
            canvasHeight: canvasH,
            selfX: selfX,
            selfY: selfY,
            residents: [alice],
            objects: [chair]
        )
        XCTAssertEqual(hitObject, .object(chair))

        // Tap far away misses both.
        let miss = RadarPolarScopeModel.hitTestPolarTarget(
            tapX: 0,
            tapY: 0,
            canvasWidth: canvasW,
            canvasHeight: canvasH,
            selfX: selfX,
            selfY: selfY,
            residents: [alice],
            objects: [chair]
        )
        XCTAssertNil(miss)
    }

    // MARK: - Nearest Target, Elevation Badges & Marker Shapes

    func testNearestTargetSummary() {
        let empty = RadarPolarScopeModel.nearestTargetSummary(residents: [])
        XCTAssertNil(empty.targetName)
        XCTAssertNil(empty.band)

        let far = RadarResident(
            id: UUID().uuidString,
            name: "Bob",
            kind: .other,
            x: 160,
            y: 128,
            z: 25,
            distanceMetres: 42.4,
            bearingDegrees: 90,
            altitudeMark: .none
        )
        let near = RadarResident(
            id: UUID().uuidString,
            name: "Alice",
            kind: .friend,
            x: 135,
            y: 128,
            z: 25,
            distanceMetres: 7.2,
            bearingDegrees: 90,
            altitudeMark: .none
        )
        let summary = RadarPolarScopeModel.nearestTargetSummary(residents: [far, near])

        XCTAssertEqual(summary.targetName, "Alice")
        XCTAssertEqual(summary.band, .whisper)
        XCTAssertTrue(summary.readoutText.contains("Alice"))
        XCTAssertTrue(summary.readoutText.contains("7 m"))
    }

    func testElevationBadgeFormatting() {
        XCTAssertEqual(RadarPolarScopeModel.formatElevationBadge(targetZ: 40, selfZ: 25), "+15")
        XCTAssertEqual(RadarPolarScopeModel.formatElevationBadge(targetZ: 17, selfZ: 25), "-8")
        XCTAssertNil(RadarPolarScopeModel.formatElevationBadge(targetZ: 25.3, selfZ: 25.0))
        XCTAssertNil(RadarPolarScopeModel.formatElevationBadge(targetZ: 40, selfZ: nil))
    }

    func testMarkerShapesAndModerationAvailability() {
        let friend = RadarResident(
            id: UUID().uuidString,
            name: "Friend",
            kind: .friend,
            x: 128,
            y: 128,
            z: 25,
            distanceMetres: 5,
            bearingDegrees: 0,
            altitudeMark: .none
        )
        let resident = RadarResident(
            id: UUID().uuidString,
            name: "Resident",
            kind: .other,
            x: 128,
            y: 128,
            z: 25,
            distanceMetres: 5,
            bearingDegrees: 0,
            altitudeMark: .none
        )

        XCTAssertEqual(RadarPolarScopeModel.markerShape(for: friend, isBlocked: false), .friendDiamond)
        XCTAssertEqual(RadarPolarScopeModel.markerShape(for: resident, isBlocked: false), .residentCircle)
        XCTAssertEqual(RadarPolarScopeModel.markerShape(for: friend, isBlocked: true), .blockedCrossedSquare)

        let offline = RadarModerationAvailability(isConnected: false, hasValidUUID: true, canModerateLand: false)
        XCTAssertFalse(offline.isEnabled(.muteOrUnblock))
        XCTAssertFalse(offline.isEnabled(.freeze))

        let basicOnline = RadarModerationAvailability(isConnected: true, hasValidUUID: true, canModerateLand: false)
        XCTAssertTrue(basicOnline.isEnabled(.muteOrUnblock))
        XCTAssertTrue(basicOnline.isEnabled(.derender))
        XCTAssertTrue(basicOnline.isEnabled(.report))
        XCTAssertFalse(basicOnline.isEnabled(.freeze))
        XCTAssertFalse(basicOnline.isEnabled(.eject))
        XCTAssertFalse(basicOnline.isEnabled(.ban))
        XCTAssertFalse(basicOnline.isEnabled(.returnObjects))

        let unbackedParcelMod = RadarModerationAvailability(isConnected: true, hasValidUUID: true, canModerateLand: true)
        XCTAssertTrue(unbackedParcelMod.hasUnsupportedLandModerationActions)
        XCTAssertTrue(unbackedParcelMod.isEnabled(.muteOrUnblock))
        XCTAssertTrue(unbackedParcelMod.isEnabled(.derender))
        XCTAssertTrue(unbackedParcelMod.isEnabled(.report))
        XCTAssertFalse(unbackedParcelMod.isEnabled(.freeze))
        XCTAssertFalse(unbackedParcelMod.isEnabled(.eject))
        XCTAssertFalse(unbackedParcelMod.isEnabled(.ban))
        XCTAssertFalse(unbackedParcelMod.isEnabled(.returnObjects))
        XCTAssertEqual(
            unbackedParcelMod.disabledReason(for: .freeze),
            RadarModerationAvailability.unsupportedLandModerationReason(for: .freeze)
        )
        XCTAssertEqual(
            unbackedParcelMod.disabledReason(for: .returnObjects),
            RadarModerationAvailability.unsupportedLandModerationReason(for: .returnObjects)
        )

        let backedWithoutPermission = RadarModerationAvailability(
            isConnected: true,
            hasValidUUID: true,
            canModerateLand: false,
            supportedLandModerationActions: [.freeze, .eject, .ban, .returnObjects]
        )
        XCTAssertFalse(backedWithoutPermission.hasUnsupportedLandModerationActions)
        XCTAssertFalse(backedWithoutPermission.isEnabled(.freeze))
        XCTAssertEqual(
            backedWithoutPermission.disabledReason(for: .freeze),
            "Requires parcel or estate moderation permissions."
        )

        let backedParcelMod = RadarModerationAvailability(
            isConnected: true,
            hasValidUUID: true,
            canModerateLand: true,
            supportedLandModerationActions: [.freeze, .eject, .ban, .returnObjects]
        )
        XCTAssertFalse(backedParcelMod.hasUnsupportedLandModerationActions)
        XCTAssertTrue(backedParcelMod.isEnabled(.freeze))
        XCTAssertTrue(backedParcelMod.isEnabled(.eject))
        XCTAssertTrue(backedParcelMod.isEnabled(.ban))
        XCTAssertTrue(backedParcelMod.isEnabled(.returnObjects))
    }
}
