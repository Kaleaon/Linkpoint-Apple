// Linkpoint for iOS — render-pipeline hygiene tests
// (mirror cycle 558). Pins Android PR #554 (merge
// 32e5b083) in iOS parameters.
// UNVERIFIED-ON-APPLE until Appetize runs them.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class RenderPipelineHygienePolicyTests: XCTestCase {
    private typealias P = RenderPipelineHygienePolicy

    func testColorCandidatesPreferHdrAndGateAlphaLess() {
        XCTAssertEqual(
            P.colorCandidates(hdrCapable: true, alphaRequired: false),
            [.rgba16Float, .rg11b10Float, .rgba8Unorm]
        )
        // Alpha-less packed format never offered when
        // the pass reads alpha (origin defect).
        XCTAssertEqual(
            P.colorCandidates(hdrCapable: true, alphaRequired: true),
            [.rgba16Float, .rgba8Unorm]
        )
        XCTAssertEqual(
            P.colorCandidates(hdrCapable: false, alphaRequired: false),
            [.rgba8Unorm]
        )
        XCTAssertTrue(P.ColorFormat.rgba16Float.isHdrFloat)
        XCTAssertFalse(P.ColorFormat.rg11b10Float.hasAlpha)
    }

    func testSelectColorFormatProbesInOrder() {
        XCTAssertEqual(
            P.selectColorFormat(hdrCapable: true, alphaRequired: true) { _ in true },
            .rgba16Float
        )
        XCTAssertEqual(
            P.selectColorFormat(hdrCapable: true, alphaRequired: false) {
                $0 != .rgba16Float
            },
            .rg11b10Float
        )
        XCTAssertEqual(
            P.selectColorFormat(hdrCapable: true, alphaRequired: true) {
                $0 == .rgba8Unorm
            },
            .rgba8Unorm
        )
        XCTAssertNil(
            P.selectColorFormat(hdrCapable: true, alphaRequired: false) { _ in false }
        )
    }

    func testDepthCandidatesKeep24BitFloor() {
        XCTAssertEqual(
            P.depthCandidates(supports32Float: true, supports24: true),
            [.depth32Float, .depth24UnormStencil8, .depth16Unorm]
        )
        XCTAssertEqual(
            P.depthCandidates(supports32Float: false, supports24: true),
            [.depth24UnormStencil8, .depth16Unorm]
        )
        XCTAssertEqual(
            P.depthCandidates(supports32Float: false, supports24: false),
            [.depth16Unorm]
        )
        XCTAssertEqual(
            P.selectDepthFormat(supports32Float: true, supports24: true) {
                $0.depthBits <= 24
            },
            .depth24UnormStencil8
        )
    }

    func testSkyColorSpaceSingleToneMap() {
        XCTAssertEqual(P.skyColorSpace(directToScreen: false), .linearRadiance)
        XCTAssertEqual(P.skyColorSpace(directToScreen: true), .toneMapped)
    }

    func testResolveSkyColorsSeparatesSunAndLightDiffuse() {
        // Night: lightDiffuse is cool moonlight, sunDiffuse warm.
        let resolved = P.resolveSkyColors(
            linearHorizon: [0.10, 0.12, 0.20],
            linearZenith: [0.02, 0.04, 0.10],
            toneMappedHorizon: [0.30, 0.34, 0.45],
            toneMappedZenith: [0.12, 0.18, 0.32],
            sunDiffuse: [1.0, 0.88, 0.65],
            lightDiffuse: [0.35, 0.45, 0.70],
            directToScreen: false
        )
        XCTAssertEqual(resolved?.horizon, [0.10, 0.12, 0.20])
        XCTAssertEqual(resolved?.sunColor, [1.0, 0.88, 0.65])
        XCTAssertEqual(resolved?.sceneLightColor, [0.35, 0.45, 0.70])
        let direct = P.resolveSkyColors(
            linearHorizon: [0.10, 0.12, 0.20],
            linearZenith: [0.02, 0.04, 0.10],
            toneMappedHorizon: [0.30, 0.34, 0.45],
            toneMappedZenith: [0.12, 0.18, 0.32],
            sunDiffuse: [1.0, 0.88, 0.65],
            lightDiffuse: [0.35, 0.45, 0.70],
            directToScreen: true
        )
        XCTAssertEqual(direct?.horizon, [0.30, 0.34, 0.45])
        XCTAssertNil(P.resolveSkyColors(
            linearHorizon: [.nan, 0, 0], linearZenith: [0, 0, 0],
            toneMappedHorizon: [0, 0, 0], toneMappedZenith: [0, 0, 0],
            sunDiffuse: [1, 1, 1], lightDiffuse: [1, 1, 1],
            directToScreen: false
        ))
    }

    func testHorizonMaskGatesDiscs() {
        XCTAssertEqual(P.horizonMask(directionZ: -0.5), 0)
        XCTAssertEqual(P.horizonMask(directionZ: 0), 0)
        XCTAssertEqual(P.horizonMask(directionZ: 0.02), 0.5, accuracy: 0.0001)
        XCTAssertEqual(P.horizonMask(directionZ: 0.04), 1)
        XCTAssertEqual(P.horizonMask(directionZ: 1), 1)
        XCTAssertEqual(P.horizonMask(directionZ: .nan), 0)
    }

    func testSkySourceValidatorStripsComments() {
        let good = """
        float horizonMask = smoothstep(0.0, 0.04, dir.z);
        color += sunTex.rgb * sunTex.a * sunMask * horizonMask;
        color += moonTex.rgb * fade * moonMask * horizonMask;
        """
        XCTAssertTrue(P.skySourceHasHorizonGate(good))
        // Comment-only gate must not pass (origin defect).
        let commentOnly = """
        // float horizonMask = smoothstep(0.0, 0.04, dir.z);
        color += sunTex.rgb * sunTex.a * sunMask;
        color += moonTex.rgb * fade * moonMask;
        """
        XCTAssertFalse(P.skySourceHasHorizonGate(commentOnly))
        let oneUngated = """
        float horizonMask = smoothstep(0.0, 0.04, dir.z);
        color += sunTex.rgb * sunTex.a * sunMask * horizonMask;
        color += moonTex.rgb * fade * moonMask;
        """
        XCTAssertFalse(P.skySourceHasHorizonGate(oneUngated))
    }

    func testClassifyPresent() {
        XCTAssertEqual(
            P.classifyPresent(succeeded: true, deviceLostError: true, ready: true),
            .ok
        )
        XCTAssertEqual(
            P.classifyPresent(succeeded: false, deviceLostError: true, ready: true),
            .deviceLost
        )
        XCTAssertEqual(
            P.classifyPresent(succeeded: false, deviceLostError: false, ready: true),
            .surfaceError
        )
        XCTAssertEqual(
            P.classifyPresent(succeeded: false, deviceLostError: true, ready: false),
            .notReady
        )
    }

    func testRecoveryPlanOrderAndGates() {
        XCTAssertEqual(
            P.recoveryPlan(status: .deviceLost, sceneActive: true,
                           alreadyRecovering: false, drawableStillValid: true),
            [.dropStaleHandlesWithoutDestroy, .resetUniformHandles,
             .destroyEngine, .recreateEngine, .reattachDrawable,
             .reinitialiseResources]
        )
        XCTAssertEqual(
            P.recoveryPlan(status: .deviceLost, sceneActive: true,
                           alreadyRecovering: false, drawableStillValid: false),
            [.dropStaleHandlesWithoutDestroy, .resetUniformHandles,
             .destroyEngine, .recreateEngine, .reinitialiseResources]
        )
        // iOS strict lifecycle: no GPU recovery backgrounded.
        XCTAssertEqual(
            P.recoveryPlan(status: .deviceLost, sceneActive: false,
                           alreadyRecovering: false, drawableStillValid: true),
            [.deferUntilSceneActive]
        )
        XCTAssertEqual(
            P.recoveryPlan(status: .deviceLost, sceneActive: true,
                           alreadyRecovering: true, drawableStillValid: true),
            [.alreadyRecovering]
        )
        XCTAssertEqual(
            P.recoveryPlan(status: .surfaceError, sceneActive: true,
                           alreadyRecovering: false, drawableStillValid: true),
            [.keepHandlesSkipFrame]
        )
        XCTAssertEqual(
            P.recoveryPlan(status: .ok, sceneActive: true,
                           alreadyRecovering: false, drawableStillValid: true),
            []
        )
    }

    func testPerViewCamera() {
        XCTAssertEqual(
            P.viewCamera(poseEye: [128, 128, 30], viewIndex: 1),
            P.ViewCamera(eye: [128, 128, 30], viewIndex: 1)
        )
        XCTAssertNil(P.viewCamera(poseEye: [.nan, 0, 0], viewIndex: 0))
        XCTAssertNil(P.viewCamera(poseEye: [0, 0], viewIndex: 0))
        XCTAssertNil(P.viewCamera(poseEye: [0, 0, 0], viewIndex: -1))
        XCTAssertEqual(P.cameraConsumers.count, 5)
    }

    private func face(fullbright: Bool = true,
                      isPbr: Bool = false,
                      hasEmissiveMap: Bool = false,
                      emissive: [Float] = [0, 0, 0],
                      baseKhr: Bool = false,
                      emissiveKhr: Bool = false,
                      rigged: Bool = false,
                      bones: Bool = false) -> P.FaceRouting {
        P.FaceRouting(fullbright: fullbright, isPbr: isPbr,
                      hasEmissiveMap: hasEmissiveMap, emissive: emissive,
                      hasBaseKhrTransform: baseKhr,
                      hasEmissiveKhrTransform: emissiveKhr,
                      isRigged: rigged, hasBoneMatrices: bones)
    }

    func testFullbrightRouting() {
        XCTAssertEqual(P.resolveProgram(face()), .primUnlit)
        XCTAssertEqual(P.resolveProgram(face(isPbr: true)), .primLit)
        XCTAssertEqual(P.resolveProgram(face(hasEmissiveMap: true)), .primLit)
        XCTAssertEqual(P.resolveProgram(face(emissive: [0, 0.1, 0])), .primLit)
        XCTAssertEqual(P.resolveProgram(face(baseKhr: true)), .primLit)
        XCTAssertEqual(P.resolveProgram(face(emissiveKhr: true)), .primLit)
        // NaN emissive fails safe to lit (origin defect).
        XCTAssertEqual(P.resolveProgram(face(emissive: [.nan, 0, 0])), .primLit)
        XCTAssertEqual(
            P.resolveProgram(face(isPbr: true, rigged: true, bones: true)),
            .riggedMesh
        )
        XCTAssertEqual(
            P.resolveProgram(face(rigged: true, bones: false)), .primUnlit
        )
        XCTAssertEqual(P.resolveProgram(face(fullbright: false)), .primLit)
    }

    func testComposeLitChannelEmissiveAfterMix() {
        // Fullbright: base + emissive, shaded ignored.
        XCTAssertEqual(
            P.composeLitChannel(shaded: 0.2, base: 0.8,
                                fullbright: 1, emissive: 0.3),
            1.1, accuracy: 0.0001
        )
        // Not fullbright: shaded + emissive exactly once.
        XCTAssertEqual(
            P.composeLitChannel(shaded: 0.2, base: 0.8,
                                fullbright: 0, emissive: 0.3),
            0.5, accuracy: 0.0001
        )
        XCTAssertEqual(
            P.composeLitChannel(shaded: 0.2, base: 0.8,
                                fullbright: .nan, emissive: .nan),
            0.2, accuracy: 0.0001
        )
    }

    func testStateHygienePlans() {
        XCTAssertEqual(
            P.passStateRestore,
            [.restoreBlendFuncSrcAlphaOneMinusSrcAlpha, .disableBlend,
             .enableCullFace, .restoreDepthWrite]
        )
        XCTAssertEqual(
            P.uploadPlan(uploadSucceeded: true),
            [.activateTextureUnit0, .bindTarget, .upload,
             .restorePriorBinding]
        )
        XCTAssertEqual(
            P.uploadPlan(uploadSucceeded: false),
            P.uploadPlan(uploadSucceeded: true)
        )
    }

    func testMetalWorldRendererHygieneHostFlow() {
        let color = P.selectColorFormat(
            hdrCapable: false,
            alphaRequired: true
        ) { $0 == .rgba8Unorm }
        XCTAssertEqual(color, .rgba8Unorm)
        let depth = P.selectDepthFormat(
            supports32Float: true,
            supports24: false
        ) { $0 == .depth32Float || $0 == .depth16Unorm }
        XCTAssertEqual(depth, .depth32Float)

        let present = P.classifyPresent(
            succeeded: false,
            deviceLostError: false,
            ready: true
        )
        XCTAssertEqual(present, .surfaceError)
        let plan = P.recoveryPlan(
            status: present,
            sceneActive: true,
            alreadyRecovering: false,
            drawableStillValid: false
        )
        XCTAssertEqual(plan, [.keepHandlesSkipFrame])

        let cam = P.viewCamera(poseEye: [128, 128, 25], viewIndex: 0)
        XCTAssertEqual(cam?.eye, [128, 128, 25])
        XCTAssertEqual(
            P.resolveProgram(P.FaceRouting(
                fullbright: true,
                isPbr: false,
                hasEmissiveMap: false,
                emissive: [0, 0, 0],
                hasBaseKhrTransform: false,
                hasEmissiveKhrTransform: false,
                isRigged: false,
                hasBoneMatrices: false
            )),
            .primUnlit
        )
    }
}
