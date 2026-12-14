// Linkpoint for iOS — Filament handle lifecycle tests
// (mirror cycle 557). Pins Android PR #549 (merge
// 0a17ce48) in iOS parameters.
// UNVERIFIED-ON-APPLE until Appetize runs them.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class FilamentHandleLifecyclePolicyTests: XCTestCase {
    private typealias P = FilamentHandleLifecyclePolicy

    func testAttachGateFollowsBackdropOverride() {
        XCTAssertTrue(P.shouldAttachToScene(overridesWorldSky: false))
        XCTAssertFalse(P.shouldAttachToScene(overridesWorldSky: true))
    }

    func testSkyboxTransitionDestroysOldOnlyAfterRepoint() {
        XCTAssertEqual(
            P.skyboxTransition(buildSucceeded: true, overridesWorldSky: false),
            [.buildNewSkybox, .swapManagerReference,
             .repointSceneToNewSkybox, .destroyOldSkybox]
        )
        XCTAssertEqual(
            P.skyboxTransition(buildSucceeded: true, overridesWorldSky: true),
            [.buildNewSkybox, .swapManagerReference,
             .leaveSceneUntouched, .destroyOldSkybox]
        )
    }

    func testSkyboxBuildFailureKeepsOld() {
        XCTAssertEqual(
            P.skyboxTransition(buildSucceeded: false, overridesWorldSky: false),
            [.buildNewSkybox, .keepOldSkybox]
        )
        XCTAssertEqual(
            P.skyboxTransition(buildSucceeded: false, overridesWorldSky: true),
            [.buildNewSkybox, .keepOldSkybox]
        )
    }

    func testBackdropRemovalAndTeardownOrder() {
        XCTAssertEqual(P.backdropRemovalSteps(),
                       [.restoreSceneToActiveSkybox, .destroyBackdropSkybox])
        XCTAssertEqual(P.teardownSteps(),
                       [.nullSceneSkybox, .destroyBackdropSkybox, .destroyOldSkybox])
        XCTAssertTrue(P.shouldSetFlatSkyColour(cubemapInstalled: false))
        XCTAssertFalse(P.shouldSetFlatSkyColour(cubemapInstalled: true))
    }

    func testRefractionDetachOnlyOwnTarget() {
        XCTAssertEqual(
            P.refractionDestroySteps(boundTargetIsPassTarget: true, passTargetExists: true),
            [.detachRenderTargetFromView, .destroyRenderTarget,
             .destroyColourTexture, .destroyDepthTexture, .clearStoredReferences]
        )
        // View rebound elsewhere: never steal its binding.
        XCTAssertEqual(
            P.refractionDestroySteps(boundTargetIsPassTarget: false, passTargetExists: true),
            [.destroyRenderTarget, .destroyColourTexture,
             .destroyDepthTexture, .clearStoredReferences]
        )
        XCTAssertEqual(
            P.refractionDestroySteps(boundTargetIsPassTarget: true, passTargetExists: false),
            [.clearStoredReferences]
        )
    }

    func testGeometrySwapSuccessOrder() {
        let plan = P.geometrySwapPlan(instanceValid: true,
                                      allocationSucceeded: true, bindSucceeded: true)
        XCTAssertTrue(plan.allocateNewBuffers)
        XCTAssertTrue(plan.bindNewGeometry)
        XCTAssertTrue(plan.swapStoredReferences)
        XCTAssertTrue(plan.destroyOldBuffers)
        XCTAssertFalse(plan.destroyNewBuffers)
        XCTAssertTrue(plan.advancePositions)
        XCTAssertTrue(plan.succeeded)
    }

    func testGeometrySwapFailuresKeepOldBoundAndRetryable() {
        for plan in [P.geometrySwapPlan(instanceValid: true,
                                        allocationSucceeded: false, bindSucceeded: false),
                     P.geometrySwapPlan(instanceValid: true,
                                        allocationSucceeded: true, bindSucceeded: false)] {
            XCTAssertTrue(plan.destroyNewBuffers)
            XCTAssertFalse(plan.destroyOldBuffers)
            XCTAssertFalse(plan.swapStoredReferences)
            XCTAssertFalse(plan.advancePositions)
            XCTAssertTrue(plan.oldGeometryStaysBound)
            XCTAssertFalse(plan.succeeded)
        }
    }

    func testGeometrySwapDeadInstanceAllocatesNothing() {
        let plan = P.geometrySwapPlan(instanceValid: false,
                                      allocationSucceeded: true, bindSucceeded: true)
        XCTAssertFalse(plan.allocateNewBuffers)
        XCTAssertFalse(plan.destroyOldBuffers)
        XCTAssertFalse(plan.destroyNewBuffers)
        XCTAssertFalse(plan.advancePositions)
        XCTAssertTrue(plan.oldGeometryStaysBound)
        XCTAssertFalse(plan.succeeded)
    }

    func testBufferBuildCleanupReverseOrder() {
        XCTAssertEqual(P.bufferBuildCleanup(vertexBuilt: true, indexBuilt: true,
                                            succeeded: false),
                       ["destroyIndexBuffer", "destroyVertexBuffer"])
        XCTAssertEqual(P.bufferBuildCleanup(vertexBuilt: true, indexBuilt: false,
                                            succeeded: false),
                       ["destroyVertexBuffer"])
        XCTAssertEqual(P.bufferBuildCleanup(vertexBuilt: true, indexBuilt: true,
                                            succeeded: true),
                       [])
    }

    func testResizePreservesCustomFov() {
        let r = P.resizeProjection(currentFovDegrees: 42,
                                   lastAppliedFovDegrees: 42,
                                   drawableWidth: 2532, drawableHeight: 1170)
        XCTAssertEqual(r.fovDegrees, 42, accuracy: 1e-9)
        XCTAssertEqual(r.aspect, 2532.0 / 1170.0, accuracy: 1e-9)
        XCTAssertEqual(r.drawableWidth, 2532)
        XCTAssertEqual(r.drawableHeight, 1170)
    }

    func testResizeRejectsInvalidFovAndZeroSize() {
        let nan = P.resizeProjection(currentFovDegrees: .nan,
                                     lastAppliedFovDegrees: 75,
                                     drawableWidth: 0, drawableHeight: 0)
        XCTAssertEqual(nan.fovDegrees, 75, accuracy: 1e-9)
        XCTAssertEqual(nan.drawableWidth, 1)
        XCTAssertEqual(nan.drawableHeight, 1)
        XCTAssertEqual(nan.aspect, 1, accuracy: 1e-9)

        let fallback = P.resizeProjection(currentFovDegrees: 180,
                                          lastAppliedFovDegrees: nil,
                                          drawableWidth: 100, drawableHeight: 10000)
        XCTAssertEqual(fallback.fovDegrees, P.fallbackFovDegrees, accuracy: 1e-9)
        XCTAssertEqual(fallback.aspect, 0.1, accuracy: 1e-9)
    }

    func testLastAppliedSyncsOnlyAfterSuccessfulApply() {
        XCTAssertEqual(P.lastAppliedFovAfterResize(appliedFovDegrees: 42,
                                                   applySucceeded: true,
                                                   previousLastAppliedFovDegrees: 60),
                       42)
        XCTAssertEqual(P.lastAppliedFovAfterResize(appliedFovDegrees: 42,
                                                   applySucceeded: false,
                                                   previousLastAppliedFovDegrees: 60),
                       60)
        XCTAssertNil(P.lastAppliedFovAfterResize(appliedFovDegrees: 42,
                                                 applySucceeded: false,
                                                 previousLastAppliedFovDegrees: nil))
    }
}
