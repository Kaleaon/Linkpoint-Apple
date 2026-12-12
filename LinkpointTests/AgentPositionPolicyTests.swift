// XCTest goldens for AgentPositionPolicy.swift (mirror cycle
// 465, Android PR #119 feature c3e6f7b5). Android sources:
// ViewerSession.agentPosition StateFlow, RegionInfo without
// position, SessionRobustnessTest walking test (step emits,
// sub-0.01m jitter suppressed, region emits 0 while walking,
// teardown resets). UNVERIFIED-ON-APPLE: no Xcode on the
// Linux VM; goldens cross-checked by python vectors.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AgentPositionPolicyTests: XCTestCase {
    typealias P = AgentPositionPolicy

    func testNilResetConnectTeardown() {
        var ch = P.Channel()
        XCTAssertNil(ch.position)
        ch.update(source: .agentMovementComplete,
                  wire: [10, 20, 30], regionHandle: 7)
        XCTAssertEqual(ch.position, P.Vec3(10, 20, 30))
        ch.teardown()
        XCTAssertNil(ch.position)
        ch.update(source: .teleportLocal, wire: [100, 90, 40])
        ch.connect()
        XCTAssertNil(ch.position)
        XCTAssertNil(ch.region)
    }

    func testWalkingEmitsPositionNotRegion() {
        var ch = P.Channel()
        ch.regionHandshake(P.RegionMetadata(
            name: "Testville", access: nil, handle: 7,
            waterHeight: nil, hasTerrain: false
        ))
        ch.update(source: .agentMovementComplete,
                  wire: [10, 20, 30], regionHandle: 7)
        let step = ch.update(
            source: .followOwnAvatar, wire: [120, 80, 25]
        )
        XCTAssertTrue(step.positionChanged)
        XCTAssertFalse(step.regionChanged)
        XCTAssertEqual(ch.position, P.Vec3(120, 80, 25))
        // Sub-threshold jitter (< 0.01 m per axis) suppressed.
        let jitter = ch.update(
            source: .followOwnAvatar,
            wire: [120.004, 80.004, 25.004]
        )
        XCTAssertEqual(jitter, P.Emission.none)
        XCTAssertEqual(ch.position, P.Vec3(120, 80, 25))
        let step2 = ch.update(
            source: .followOwnAvatar, wire: [121.5, 80, 25]
        )
        XCTAssertTrue(step2.positionChanged)
        XCTAssertFalse(step2.regionChanged)
        XCTAssertEqual(ch.region?.name, "Testville")
    }

    func testUpdateSourcesAndShortWireGuard() {
        var ch = P.Channel()
        XCTAssertEqual(
            ch.update(source: .enterSimulator, wire: [1, 2]),
            P.Emission.none
        )
        XCTAssertNil(ch.position)
        ch.update(source: .enterSimulator, wire: [200, 55, 33])
        XCTAssertEqual(ch.position, P.Vec3(200, 55, 33))
        let tp = ch.update(
            source: .teleportLocal, wire: [100, 90, 40]
        )
        XCTAssertTrue(tp.positionChanged)
        XCTAssertFalse(tp.regionChanged)
        XCTAssertEqual(ch.position, P.Vec3(100, 90, 40))
    }

    func testSeatedParentedAndCadence() {
        XCTAssertFalse(P.followEmits(
            current: P.Vec3(0, 0, 0), next: P.Vec3(5, 0, 0),
            seated: true, parented: false
        ))
        XCTAssertFalse(P.followEmits(
            current: P.Vec3(0, 0, 0), next: P.Vec3(5, 0, 0),
            seated: false, parented: true
        ))
        XCTAssertTrue(P.followEmits(
            current: nil, next: P.Vec3(5, 0, 0),
            seated: false, parented: false
        ))
        XCTAssertEqual(P.followCadenceMs, 100)
        XCTAssertTrue(P.followDue(lastFollowMs: nil, nowMs: 0))
        XCTAssertFalse(P.followDue(lastFollowMs: 1000, nowMs: 1099))
        XCTAssertTrue(P.followDue(lastFollowMs: 1000, nowMs: 1100))
    }

    func testReaderFallbacks() {
        let ch = P.Channel()
        XCTAssertEqual(ch.positionOrDefault(), P.Vec3(128, 128, 30))
        XCTAssertEqual(
            ch.positionOrDefault(zDefault: P.terraformDefaultZMetres),
            P.Vec3(128, 128, 25)
        )
        XCTAssertEqual(P.defaultPosition, P.Vec3(128, 128, 30))
    }

    func testScopedSubscription() {
        XCTAssertTrue(P.shouldSubscribe(
            reader: .minimapAutopilot,
            surfaceVisible: true, appForeground: true
        ))
        XCTAssertTrue(P.shouldSubscribe(
            reader: .radarScopedPeople,
            surfaceVisible: true, appForeground: true
        ))
        XCTAssertFalse(P.shouldSubscribe(
            reader: .minimapAutopilot,
            surfaceVisible: false, appForeground: true
        ))
        XCTAssertFalse(P.shouldSubscribe(
            reader: .minimapAutopilot,
            surfaceVisible: true, appForeground: false
        ))
        XCTAssertFalse(P.shouldSubscribe(
            reader: .info,
            surfaceVisible: true, appForeground: true
        ))
        XCTAssertEqual(P.liveSubscribers.count, 2)
        XCTAssertEqual(P.onDemandReaders.count, 8)
    }
}
