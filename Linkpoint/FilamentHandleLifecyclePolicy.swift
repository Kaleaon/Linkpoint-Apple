// Linkpoint for iOS — Filament native-handle lifecycle +
// camera-FOV-on-resize policy (mirror cycle 557).
//
// Translation of Android PR #549 (merge 0a17ce48, head
// 82901461, 7 files +374/-62) "Fix Filament handle
// lifecycles and camera FOV reset on surface resize".
// Android facts pinned:
// 1. Skybox ownership centralised in ReflectionsManager
//    (`activeSkybox` single source of truth; the stale
//    WorldRenderer.skybox field removed). `update` /
//    `pollAndInstall` / `uninstall` gained
//    `attachToScene: Boolean = true`; WorldRenderer passes
//    `!appliedStudioBackdrop.overridesWorldSky` so 1 Hz
//    environment syncs and dynamicSkyIbl toggles never
//    overwrite an active Studio Backdrop. Flat-sky colour
//    goes through `reflections.activeSkybox?.setColor`.
//    Backdrop removal restores `scene.skybox =
//    reflections.activeSkybox` BEFORE destroying the
//    backdrop skybox; teardown nulls `scene.skybox`
//    before destroying it.
// 2. RefractionPass.destroyTarget sets
//    `view.renderTarget = null` before destroying the
//    render target and its colour/depth textures (covers
//    both resize and destroy).
// 3. WaterPrimRenderer geometry replacement allocates and
//    uploads the new buffers, rebinds them via
//    RenderableManager.setGeometryAt, swaps the stored
//    references, and only then destroys the old buffers
//    (syncWall + rebuildGeometry). Allocation/rebind
//    failure destroys the NEW buffers and rethrows,
//    leaving the old geometry bound; buildBuffers cleans
//    up a partially built vertex/index pair the same way.
// 4. WorldRenderer.surfaceChanged re-applies the CURRENT
//    fovDegrees (was hardcoded 60.0) and syncs
//    lastAppliedFov so doFrame agrees with the active
//    projection.
//
// iOS parameters (translation, never Android/macOS copy):
// Filament on Metal (iosArm64 / iosSimulatorArm64
// XCFramework) behind the ObjC++ bridge; handles are
// LPFilament* wrapper objects, identity-compared. Single
// window, touch shell: drawable size is bounds x
// UIScreen scale (safe areas do not shrink the drawable;
// the world view is full-bleed under the notch). Strict
// lifecycle: every ordering below runs on the render
// thread while foreground-active; backgrounding retires
// the swapchain (SwapChainLifecyclePolicy, credited) and
// never destroys scene handles. No iOS Studio Backdrop
// exists yet — the attach gate is pinned here so the
// backdrop, when it lands, cannot reintroduce the
// overwrite; ReflectionsManager already owns the skybox
// (credited, D93.2) and this cycle defers its old-skybox
// destruction until after the scene repoint.
// FilamentRendererSafetyPolicy (cycle 441, credited) owns
// material/texture handle safety; this policy owns only
// the PR #549 orderings. WaterPrimRenderer on iOS emits
// draw commands and owns no GPU buffers, so the geometry
// swap is a contract for the view layer that does.
//
// Defects in the origin NOT copied:
// - syncWall/rebuildGeometry with a dead renderable
//   instance (inst == 0): Android still swaps references
//   and advances `positions`, so the stale geometry is
//   never retried when the instance returns. Here a dead
//   instance keeps the old buffers AND the old positions
//   (retryable), and allocates nothing.
// - RefractionPass detaches view.renderTarget
//   unconditionally: if the view had been rebound to a
//   different target, Android steals that binding. Here
//   detach fires only for the pass's own target.
// - attachToScene defaults to true, so any future caller
//   that forgets the backdrop flag silently overwrites
//   it. Here the gate is a required decision value with
//   no default.
// - surfaceChanged trusts fovDegrees and width blindly
//   (aspect 0 on a zero-width surface, NaN FOV passes
//   through). Here both are validated, and lastApplied
//   syncs only after a successful apply.
// - A failed setGeometryAt rethrows into the frame loop
//   every frame (positions never advance, allocation
//   churn). Here the plan reports failure as a value;
//   the caller decides retry cadence.
//
// UNVERIFIED-ON-APPLE (no Xcode here; Appetize owed).

import Foundation

enum FilamentHandleLifecyclePolicy {
    // MARK: - Skybox ownership / attach gate

    /// Whether a world-skybox transition may write
    /// `scene.skybox`. False while a Studio Backdrop
    /// overrides the world sky: the manager still swaps
    /// its owned skybox (so removal restores the CURRENT
    /// one), it just must not touch the scene.
    static func shouldAttachToScene(overridesWorldSky: Bool) -> Bool {
        !overridesWorldSky
    }

    enum SkyboxStep: Equatable {
        case buildNewSkybox
        case swapManagerReference
        case repointSceneToNewSkybox
        case leaveSceneUntouched
        case destroyOldSkybox
        case keepOldSkybox
        case restoreSceneToActiveSkybox
        case nullSceneSkybox
        case destroyBackdropSkybox
    }

    /// Ordered steps for a cubemap install / flat-colour
    /// uninstall transition. The old skybox is destroyed
    /// only after the scene no longer points at it: either
    /// repointed to the new skybox (attach) or known to
    /// point at the backdrop (no attach). A failed build
    /// keeps the old skybox and consumes nothing, so the
    /// next sync retries.
    static func skyboxTransition(buildSucceeded: Bool,
                                 overridesWorldSky: Bool) -> [SkyboxStep] {
        guard buildSucceeded else { return [.buildNewSkybox, .keepOldSkybox] }
        if shouldAttachToScene(overridesWorldSky: overridesWorldSky) {
            return [.buildNewSkybox, .swapManagerReference,
                    .repointSceneToNewSkybox, .destroyOldSkybox]
        }
        return [.buildNewSkybox, .swapManagerReference,
                .leaveSceneUntouched, .destroyOldSkybox]
    }

    /// Backdrop removal: restore the scene to the
    /// manager's active skybox before destroying the
    /// backdrop's. Teardown: null the scene first.
    static func backdropRemovalSteps() -> [SkyboxStep] {
        [.restoreSceneToActiveSkybox, .destroyBackdropSkybox]
    }

    static func teardownSteps() -> [SkyboxStep] {
        [.nullSceneSkybox, .destroyBackdropSkybox, .destroyOldSkybox]
    }

    /// Flat-sky colour updates go to the active skybox
    /// only while no cubemap is installed (setColor on a
    /// cubemap skybox is meaningless).
    static func shouldSetFlatSkyColour(cubemapInstalled: Bool) -> Bool {
        !cubemapInstalled
    }

    // MARK: - Refraction render-target detach

    /// Detach `view.renderTarget` before destroying the
    /// target — but only when the bound target IS this
    /// pass's target. A view rebound elsewhere keeps its
    /// binding.
    static func shouldDetachRenderTarget(boundTargetIsPassTarget: Bool,
                                         passTargetExists: Bool) -> Bool {
        passTargetExists && boundTargetIsPassTarget
    }

    enum RefractionStep: Equatable {
        case detachRenderTargetFromView
        case destroyRenderTarget
        case destroyColourTexture
        case destroyDepthTexture
        case clearStoredReferences
    }

    static func refractionDestroySteps(boundTargetIsPassTarget: Bool,
                                       passTargetExists: Bool) -> [RefractionStep] {
        guard passTargetExists else { return [.clearStoredReferences] }
        var steps: [RefractionStep] = []
        if shouldDetachRenderTarget(boundTargetIsPassTarget: boundTargetIsPassTarget,
                                    passTargetExists: passTargetExists) {
            steps.append(.detachRenderTargetFromView)
        }
        steps += [.destroyRenderTarget, .destroyColourTexture,
                  .destroyDepthTexture, .clearStoredReferences]
        return steps
    }

    // MARK: - Water geometry buffer swap

    struct GeometrySwapPlan: Equatable {
        var allocateNewBuffers: Bool
        var bindNewGeometry: Bool
        var swapStoredReferences: Bool
        var destroyOldBuffers: Bool
        var destroyNewBuffers: Bool
        var advancePositions: Bool
        var oldGeometryStaysBound: Bool
        var succeeded: Bool
    }

    /// Allocate -> upload -> bind -> swap refs -> destroy
    /// old. Any failure destroys only the new buffers and
    /// leaves the old geometry bound with positions NOT
    /// advanced, so the sync retries instead of drawing
    /// stale geometry forever. A dead renderable instance
    /// allocates nothing and likewise stays retryable.
    static func geometrySwapPlan(instanceValid: Bool,
                                 allocationSucceeded: Bool,
                                 bindSucceeded: Bool) -> GeometrySwapPlan {
        guard instanceValid else {
            return GeometrySwapPlan(allocateNewBuffers: false, bindNewGeometry: false,
                                    swapStoredReferences: false, destroyOldBuffers: false,
                                    destroyNewBuffers: false, advancePositions: false,
                                    oldGeometryStaysBound: true, succeeded: false)
        }
        guard allocationSucceeded else {
            return GeometrySwapPlan(allocateNewBuffers: true, bindNewGeometry: false,
                                    swapStoredReferences: false, destroyOldBuffers: false,
                                    destroyNewBuffers: true, advancePositions: false,
                                    oldGeometryStaysBound: true, succeeded: false)
        }
        guard bindSucceeded else {
            return GeometrySwapPlan(allocateNewBuffers: true, bindNewGeometry: true,
                                    swapStoredReferences: false, destroyOldBuffers: false,
                                    destroyNewBuffers: true, advancePositions: false,
                                    oldGeometryStaysBound: true, succeeded: false)
        }
        return GeometrySwapPlan(allocateNewBuffers: true, bindNewGeometry: true,
                                swapStoredReferences: true, destroyOldBuffers: true,
                                destroyNewBuffers: false, advancePositions: true,
                                oldGeometryStaysBound: false, succeeded: true)
    }

    /// Partial-pair cleanup for buffer construction: on
    /// failure destroy whichever of the pair was built
    /// (index first, then vertex — reverse build order);
    /// on success destroy neither.
    static func bufferBuildCleanup(vertexBuilt: Bool,
                                   indexBuilt: Bool,
                                   succeeded: Bool) -> [String] {
        guard !succeeded else { return [] }
        var steps: [String] = []
        if indexBuilt { steps.append("destroyIndexBuffer") }
        if vertexBuilt { steps.append("destroyVertexBuffer") }
        return steps
    }

    // MARK: - Camera FOV across drawable resize

    /// Fallback only when no valid current/last FOV
    /// exists; a resize must never reset a valid custom
    /// FOV to this.
    static let fallbackFovDegrees: Double = 60

    struct ResizeProjection: Equatable {
        var fovDegrees: Double
        var aspect: Double
        var drawableWidth: Int
        var drawableHeight: Int
    }

    /// Resolve the projection for a drawable resize
    /// (rotation, split-view, Stage Manager resize on
    /// iPad): preserve the current FOV, derive aspect
    /// from drawable pixels (bounds x scale, each at
    /// least 1), and reject non-finite/out-of-range FOV
    /// in favour of the last applied value, then the
    /// fallback. Valid FOV range is the open interval
    /// (0, 180) degrees vertical.
    static func resizeProjection(currentFovDegrees: Double,
                                 lastAppliedFovDegrees: Double?,
                                 drawableWidth: Int,
                                 drawableHeight: Int) -> ResizeProjection {
        let w = max(drawableWidth, 1)
        let h = max(drawableHeight, 1)
        func valid(_ fov: Double?) -> Double? {
            guard let fov, fov.isFinite, fov > 0, fov < 180 else { return nil }
            return fov
        }
        let fov = valid(currentFovDegrees)
            ?? valid(lastAppliedFovDegrees)
            ?? fallbackFovDegrees
        let aspect = max(Double(w) / Double(h), 0.1)
        return ResizeProjection(fovDegrees: fov, aspect: aspect,
                                drawableWidth: w, drawableHeight: h)
    }

    /// lastAppliedFov syncs to the applied value only
    /// after setProjection succeeds; a failed apply keeps
    /// the previous bookkeeping so the frame loop retries
    /// instead of believing a projection that never landed.
    static func lastAppliedFovAfterResize(appliedFovDegrees: Double,
                                          applySucceeded: Bool,
                                          previousLastAppliedFovDegrees: Double?) -> Double? {
        applySucceeded ? appliedFovDegrees : previousLastAppliedFovDegrees
    }
}
