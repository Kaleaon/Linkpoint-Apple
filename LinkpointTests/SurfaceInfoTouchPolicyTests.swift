import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 592 (iOS): SurfaceInfo wire order,
// UV/ST semantics, and touch frame vectors for
// Android PR #815. UNVERIFIED-ON-APPLE.

final class SurfaceInfoTouchPolicyTests: XCTestCase {
    private typealias P = SurfaceInfoTouchPolicy

    private func sampleSurface() -> P.Surface {
        P.Surface(
            faceIndex: -2,
            position: P.Vec3(x: 4, y: 5, z: 6),
            uv: P.Vec3(x: 1, y: 2, z: 0),
            st: P.Vec3(x: 0.25, y: 0.75, z: 0),
            normal: P.Vec3(x: 0, y: 0, z: 1),
            binormal: P.Vec3(x: 0, y: 1, z: 0)
        )
    }

    func testWireOrderAndOffsets() throws {
        let bytes = try XCTUnwrap(P.encode(sampleSurface()))
        XCTAssertEqual(bytes.count, 65)
        XCTAssertEqual(P.surfaceInfoBlockBytes, 64)
        XCTAssertEqual(bytes[0], 1)
        // UV first (1.0f LE), then ST, then FaceIndex.
        XCTAssertEqual(
            Array(bytes[P.uvOffset ..< P.uvOffset + 4]),
            [0x00, 0x00, 0x80, 0x3F]
        )
        XCTAssertEqual(
            Array(bytes[P.faceIndexOffset ..< P.faceIndexOffset + 4]),
            [0xFE, 0xFF, 0xFF, 0xFF]
        )
        let decoded = try XCTUnwrap(P.decode(bytes))
        XCTAssertEqual(decoded, sampleSurface())
    }

    func testDecodeFailsClosed() throws {
        let bytes = try XCTUnwrap(P.encode(sampleSurface()))
        XCTAssertNil(P.decode(Array(bytes.dropLast())))
        XCTAssertNil(P.decode(bytes + [0]))
        var badCount = bytes
        badCount[0] = 2
        XCTAssertNil(P.decode(badCount))
        var nanUV = bytes
        nanUV[P.uvOffset + 3] = 0x7F
        nanUV[P.uvOffset + 2] = 0xC0
        XCTAssertNil(P.decode(nanUV))
    }

    func testEncodeRejectsNonFinite() {
        var surface = sampleSurface()
        surface.normal = P.Vec3(x: .nan, y: 0, z: 0)
        XCTAssertNil(P.encode(surface))
        surface = sampleSurface()
        surface.uv = P.Vec3(x: .infinity, y: 0, z: 0)
        XCTAssertNil(P.encode(surface))
    }

    func testUvStTextureEntryTransform() throws {
        let te = P.TextureEntryTransform(
            repeatU: 2, repeatV: 3, offsetU: 0.1,
            offsetV: 0.2, rotation: 0
        )
        let pair = try XCTUnwrap(
            P.uvSt(rawS: 1, rawT: 0.5, textureEntry: te)
        )
        XCTAssertEqual(pair.st, P.Vec3(x: 1, y: 0.5, z: 0))
        XCTAssertEqual(pair.uv.x, 1.6, accuracy: 1e-9)
        XCTAssertEqual(pair.uv.y, 0.7, accuracy: 1e-9)
        XCTAssertEqual(pair.uv.z, 0)
    }

    func testUvStRotationAndNoTransform() throws {
        let te = P.TextureEntryTransform(
            repeatU: 1, repeatV: 1, offsetU: 0,
            offsetV: 0, rotation: Double.pi / 2
        )
        let pair = try XCTUnwrap(
            P.uvSt(rawS: 1, rawT: 0.5, textureEntry: te)
        )
        XCTAssertEqual(pair.uv.x, 0.5, accuracy: 1e-9)
        XCTAssertEqual(pair.uv.y, 1.0, accuracy: 1e-9)
        let raw = try XCTUnwrap(
            P.uvSt(rawS: 0.3, rawT: 0.4, textureEntry: nil)
        )
        XCTAssertEqual(raw.uv, raw.st)
        XCTAssertNil(P.uvSt(rawS: .nan, rawT: 0.5, textureEntry: nil))
    }

    func testDefaultSurfaceCentreAndAvatar() throws {
        let te = P.TextureEntryTransform(
            repeatU: 4, repeatV: 4, offsetU: 0.25,
            offsetV: 0, rotation: 0
        )
        let prim = try XCTUnwrap(P.defaultSurface(
            faceIndex: 3, position: .zero,
            textureEntry: te, isAvatar: false
        ))
        XCTAssertEqual(prim.st, P.Vec3(x: 0.5, y: 0.5, z: 0))
        XCTAssertEqual(prim.uv.x, 0.75, accuracy: 1e-9)
        XCTAssertEqual(prim.normal, .zero)
        XCTAssertEqual(prim.binormal, .zero)
        let avatar = try XCTUnwrap(P.defaultSurface(
            faceIndex: 0, position: .zero,
            textureEntry: te, isAvatar: true
        ))
        XCTAssertEqual(avatar.uv, avatar.st)
    }

    func testTriangleFrameGeometricAndUvGradient() {
        let frame = P.triangleFrame(
            positions: [
                P.Vec3(x: 0, y: 0, z: 0),
                P.Vec3(x: 1, y: 0, z: 0),
                P.Vec3(x: 0, y: 1, z: 0),
            ],
            vertexNormals: nil,
            uvs: [
                P.UVCoord(u: 0, v: 0),
                P.UVCoord(u: 1, v: 0),
                P.UVCoord(u: 0, v: 1),
            ],
            barycentric: (1.0 / 3, 1.0 / 3, 1.0 / 3),
            scale: P.Vec3(x: 1, y: 1, z: 1)
        )
        XCTAssertEqual(frame.normal, P.Vec3(x: 0, y: 0, z: 1))
        XCTAssertEqual(frame.binormal, P.Vec3(x: 0, y: 1, z: 0))
        XCTAssertEqual(frame.normalSource, .geometric)
        XCTAssertEqual(frame.binormalSource, .uvGradient)
    }

    func testTriangleFrameVertexNormalInverseScale() {
        let n = P.Vec3(x: 1, y: 0, z: 1)
        let frame = P.triangleFrame(
            positions: [
                P.Vec3(x: 0, y: 0, z: 0),
                P.Vec3(x: 1, y: 0, z: 0),
                P.Vec3(x: 0, y: 1, z: 0),
            ],
            vertexNormals: [n, n, n],
            uvs: nil,
            barycentric: (0.5, 0.25, 0.25),
            scale: P.Vec3(x: 2, y: 1, z: 1)
        )
        XCTAssertEqual(frame.normalSource, .vertexInterpolated)
        XCTAssertEqual(frame.normal.x, 0.4472136, accuracy: 1e-6)
        XCTAssertEqual(frame.normal.z, 0.8944272, accuracy: 1e-6)
        XCTAssertEqual(frame.normal.length, 1, accuracy: 1e-9)
        XCTAssertEqual(frame.binormalSource, .tangentFallback)
        XCTAssertEqual(
            frame.binormal.dot(frame.normal), 0, accuracy: 1e-9
        )
    }

    func testTriangleFrameDegenerateFailsClosed() {
        let degenerate = P.triangleFrame(
            positions: [.zero, .zero, .zero],
            vertexNormals: nil, uvs: nil,
            barycentric: (1, 0, 0),
            scale: P.Vec3(x: 1, y: 1, z: 1)
        )
        XCTAssertEqual(degenerate, .zero)
        let zeroScale = P.triangleFrame(
            positions: [
                .zero, P.Vec3(x: 1, y: 0, z: 0),
                P.Vec3(x: 0, y: 1, z: 0),
            ],
            vertexNormals: nil, uvs: nil,
            barycentric: (1, 0, 0),
            scale: P.Vec3(x: 0, y: 1, z: 1)
        )
        XCTAssertEqual(zeroScale, .zero)
        let wrongArity = P.triangleFrame(
            positions: [.zero],
            vertexNormals: nil, uvs: nil,
            barycentric: (1, 0, 0),
            scale: P.Vec3(x: 1, y: 1, z: 1)
        )
        XCTAssertEqual(wrongArity, .zero)
    }

    func testSlabFrameTable() throws {
        let z = try XCTUnwrap(P.slabFrame(axis: 2, sign: -1))
        XCTAssertEqual(z.normal, P.Vec3(x: 0, y: 0, z: -1))
        XCTAssertEqual(z.binormal, P.Vec3(x: 0, y: 1, z: 0))
        let x = try XCTUnwrap(P.slabFrame(axis: 0, sign: 1))
        XCTAssertEqual(x.normal, P.Vec3(x: 1, y: 0, z: 0))
        XCTAssertEqual(x.binormal, P.Vec3(x: 0, y: 0, z: 1))
        let y = try XCTUnwrap(P.slabFrame(axis: 1, sign: 1))
        XCTAssertEqual(y.normal, P.Vec3(x: 0, y: 1, z: 0))
        XCTAssertEqual(y.binormal, P.Vec3(x: 0, y: 0, z: 1))
        XCTAssertNil(P.slabFrame(axis: 3, sign: 1))
        XCTAssertNil(P.slabFrame(axis: 0, sign: 0))
    }

    func testPhaseMessageIds() {
        XCTAssertEqual(P.TouchPhase.grab.messageLowId, 117)
        XCTAssertEqual(P.TouchPhase.update.messageLowId, 118)
        XCTAssertEqual(P.TouchPhase.degrab.messageLowId, 119)
        XCTAssertEqual(P.minimumTouchTarget, 44)
    }

    func testSceneLifecycleDecisions() {
        XCTAssertEqual(
            P.sendDecision(
                phase: .grab, scene: .active, grabInFlight: false
            ),
            .sendNow
        )
        XCTAssertEqual(
            P.sendDecision(
                phase: .grab, scene: .background,
                grabInFlight: false
            ),
            .drop
        )
        XCTAssertEqual(
            P.sendDecision(
                phase: .update, scene: .inactive,
                grabInFlight: true
            ),
            .drop
        )
        XCTAssertEqual(
            P.sendDecision(
                phase: .degrab, scene: .background,
                grabInFlight: true
            ),
            .deferDegrabUntilActive
        )
        XCTAssertEqual(
            P.sendDecision(
                phase: .degrab, scene: .background,
                grabInFlight: false
            ),
            .drop
        )
    }
}

final class QuickTouchRlvaFeedbackPolicyTests: XCTestCase {
    func testUnknownMaxNeverFabricatesZero() {
        for bad in [nil, Double.nan, Double.infinity, -1.0] as [Double?] {
            let out = QuickTouchRlvaFeedbackPolicy.touchOutcome(
                label: "Chair", faceIndex: 0, rlvaEnabled: true,
                blockedByRlva: true, maxDistanceMeters: bad, touched: false
            )
            XCTAssertEqual(out.feedback, .touchBlockedRlvaSimple)
            XCTAssertFalse(out.performHaptic)
        }
    }

    func testKnownMaxShown() {
        let out = QuickTouchRlvaFeedbackPolicy.touchOutcome(
            label: "Chair", faceIndex: 0, rlvaEnabled: true,
            blockedByRlva: true, maxDistanceMeters: 1.5, touched: false
        )
        XCTAssertEqual(out.feedback, .touchBlockedRlvaMax(meters: 1.5))
    }

    func testRlvaOffFailureNotBlamedOnRlva() {
        let out = QuickTouchRlvaFeedbackPolicy.touchOutcome(
            label: "Chair", faceIndex: 2, rlvaEnabled: false,
            blockedByRlva: false, maxDistanceMeters: nil, touched: false
        )
        XCTAssertEqual(out.feedback, .unableToTouch(label: "Chair"))
        XCTAssertFalse(out.performHaptic)
    }

    func testTouchSuccessHaptic() {
        let out = QuickTouchRlvaFeedbackPolicy.touchOutcome(
            label: "Chair", faceIndex: 2, rlvaEnabled: false,
            blockedByRlva: false, maxDistanceMeters: nil, touched: true
        )
        XCTAssertEqual(out.feedback, .touchedFace(label: "Chair", faceIndex: 2))
        XCTAssertTrue(out.performHaptic)
    }

    func testSitDistanceBlockedValidAndInvalidMax() {
        let valid = QuickTouchRlvaFeedbackPolicy.sitOutcome(
            label: "Chair", rlvaEnabled: true, canSit: true, isSeated: false,
            canUnsit: true, blockedByDistance: true,
            blockedBySitRestriction: false, maxDistanceMeters: 2.0, sat: false
        )
        XCTAssertEqual(valid.feedback, .sitBlockedRlvaMax(meters: 2.0))
        let invalid = QuickTouchRlvaFeedbackPolicy.sitOutcome(
            label: "Chair", rlvaEnabled: true, canSit: true, isSeated: false,
            canUnsit: true, blockedByDistance: true,
            blockedBySitRestriction: false, maxDistanceMeters: nil, sat: false
        )
        XCTAssertEqual(invalid.feedback, .sitBlockedRlva)
    }

    func testSitGatesPrecedeReach() {
        let noSit = QuickTouchRlvaFeedbackPolicy.sitOutcome(
            label: "Chair", rlvaEnabled: true, canSit: false, isSeated: false,
            canUnsit: true, blockedByDistance: true,
            blockedBySitRestriction: false, maxDistanceMeters: 2.0, sat: false
        )
        XCTAssertEqual(noSit.feedback, .sitBlockedRlva)
        let noStand = QuickTouchRlvaFeedbackPolicy.sitOutcome(
            label: "Chair", rlvaEnabled: true, canSit: true, isSeated: true,
            canUnsit: false, blockedByDistance: false,
            blockedBySitRestriction: false, maxDistanceMeters: nil, sat: false
        )
        XCTAssertEqual(noStand.feedback, .standBlockedRlva)
    }

    func testSitRlvaOffAndSuccess() {
        let off = QuickTouchRlvaFeedbackPolicy.sitOutcome(
            label: "Chair", rlvaEnabled: false, canSit: true, isSeated: false,
            canUnsit: true, blockedByDistance: true,
            blockedBySitRestriction: true, maxDistanceMeters: 2.0, sat: false
        )
        XCTAssertEqual(off.feedback, .unableToSitOn(label: "Chair"))
        let sat = QuickTouchRlvaFeedbackPolicy.sitOutcome(
            label: "Chair", rlvaEnabled: true, canSit: true, isSeated: false,
            canUnsit: true, blockedByDistance: false,
            blockedBySitRestriction: false, maxDistanceMeters: nil, sat: true
        )
        XCTAssertEqual(sat.feedback, .sittingOn(label: "Chair"))
        XCTAssertTrue(sat.performHaptic)
    }

    func testCatalogKeys() {
        XCTAssertEqual(
            QuickTouchRlvaFeedbackPolicy.catalogKey(for: .unableToTouch(label: "x")),
            "world_screen_banner_unable_to_touch"
        )
        XCTAssertEqual(
            QuickTouchRlvaFeedbackPolicy.catalogKey(for: .touchBlockedRlvaSimple),
            "world_screen_banner_touch_blocked_rlva_simple"
        )
    }
}

final class QuickTouchDispatchPolicyTests: XCTestCase {
    func testConnectedAllowedDispatchesThenHaptic() {
        XCTAssertEqual(
            QuickTouchDispatchPolicy.decide(
                connected: true, verdict: .allowed
            ),
            .dispatchThenSuccessHaptic
        )
    }

    func testConnectedBlockedPresentsWithoutDispatch() {
        XCTAssertEqual(
            QuickTouchDispatchPolicy.decide(
                connected: true,
                verdict: .blocked(
                    messageKey: "world_screen_banner_unable_to_touch"
                )
            ),
            .presentBlocked(
                messageKey: "world_screen_banner_unable_to_touch"
            )
        )
    }

    func testDisconnectedIsSilentEitherVerdict() {
        XCTAssertEqual(
            QuickTouchDispatchPolicy.decide(
                connected: false, verdict: .allowed
            ),
            .silentNoOp
        )
        XCTAssertEqual(
            QuickTouchDispatchPolicy.decide(
                connected: false,
                verdict: .blocked(
                    messageKey: "world_screen_banner_touch_blocked_rlva_simple"
                )
            ),
            .silentNoOp
        )
    }
}

final class RlvaRestrictionSourcePolicyTests: XCTestCase {
    private func resolve(_ enabled: Bool?, _ maxReach: Double?,
                         _ age: Double?, _ bound: Double = 30)
        -> RlvaRestrictionVerdict {
        RlvaRestrictionSourcePolicy.resolve(
            enabled: enabled, maxReachMeters: maxReach,
            snapshotAgeSeconds: age, maxAgeSeconds: bound
        )
    }

    func testAbsentSourceIsUnknownNeverDisabled() {
        XCTAssertEqual(resolve(nil, nil, 0), .unknown)
        XCTAssertEqual(resolve(nil, 5, 0), .unknown)
    }

    func testUnknownCaptureTimeIsUnknown() {
        XCTAssertEqual(resolve(true, 5, nil), .unknown)
        XCTAssertEqual(resolve(false, nil, nil), .unknown)
    }

    func testStaleSnapshotIsUnknown() {
        XCTAssertEqual(resolve(true, 5, 30.001), .unknown)
        XCTAssertEqual(resolve(false, nil, 3600), .unknown)
    }

    func testAgeExactlyAtBoundIsFresh() {
        XCTAssertEqual(resolve(true, 5, 30),
                       .enabled(maxReachMeters: 5))
    }

    func testMalformedAgeOrBoundIsUnknown() {
        XCTAssertEqual(resolve(true, 5, -1), .unknown)
        XCTAssertEqual(resolve(true, 5, .nan), .unknown)
        XCTAssertEqual(resolve(true, 5, .infinity), .unknown)
        XCTAssertEqual(resolve(true, 5, 0, 0), .unknown)
        XCTAssertEqual(resolve(true, 5, 0, .nan), .unknown)
    }

    func testDisabledDropsStaleMaxReach() {
        XCTAssertEqual(resolve(false, 5, 0), .disabled)
        XCTAssertEqual(resolve(false, 0, 0), .disabled)
    }

    func testEnabledKeepsDisplayableMaxReach() {
        XCTAssertEqual(resolve(true, 0, 0),
                       .enabled(maxReachMeters: 0))
        XCTAssertEqual(resolve(true, 2.5, 1),
                       .enabled(maxReachMeters: 2.5))
    }

    func testEnabledWithUndisplayableMaxReachIsNilNotZero() {
        XCTAssertEqual(resolve(true, nil, 0),
                       .enabled(maxReachMeters: nil))
        XCTAssertEqual(resolve(true, .nan, 0),
                       .enabled(maxReachMeters: nil))
        XCTAssertEqual(resolve(true, .infinity, 0),
                       .enabled(maxReachMeters: nil))
        XCTAssertEqual(resolve(true, -1, 0),
                       .enabled(maxReachMeters: nil))
    }
}
