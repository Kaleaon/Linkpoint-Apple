// Linkpoint for iOS — Pure-Swift Filament Metal World Render Pipeline Coordinator.
//
// Connects SceneStore, BackgroundFramePrepWorker, SharedSceneCuller,
// SharedRenderResourcePool, SharedTextureStreamer, GpuTextureStore,
// MeshLod, and SceneDiagnostics.buildSnapshot in a pure-Swift, unit-testable
// coordinator prepared for Phase 2 FilamentWorldRenderEngine integration.

import Foundation
import simd

/// Pure-Swift LOD histogram counts produced per frame (maps directly to
/// `LodHistogram` in `LodDebugOverlay.swift`).
struct FilamentLodCounts: Equatable {
    let lowest: Int
    let low: Int
    let medium: Int
    let highLod: Int
}

/// Output of one pipeline frame step.
struct FilamentWorldPipelineStepOutput {
    let culling: SceneCullingResult
    let usedBackgroundPrep: Bool
    let lodCounts: FilamentLodCounts
    let diagnostics: SceneDiagnosticsSnapshot
    let texturesUploadedThisFrame: Int
}

/// Pure-Swift render pipeline coordinator for the native Metal world view.
final class FilamentWorldPipeline {
    let sceneStore: SceneStore
    let framePrepWorker: BackgroundFramePrepWorker
    let resourcePool: SharedRenderResourcePool
    let textureStreamer: SharedTextureStreamer
    let gpuTextures: GpuTextureStore

    private var activeBackend: RenderBackend
    private var paused: Bool = false
    private var requiresSyncCullOnResume: Bool = true
    private var smoothedFps: Double = 60.0
    private var lastFrameTimestampSec: Double?

    init(
        sceneStore: SceneStore,
        backend: RenderBackend = .metal,
        framePrepWorker: BackgroundFramePrepWorker = BackgroundFramePrepWorker(),
        resourcePool: SharedRenderResourcePool = SharedRenderResourcePool(),
        gpuTextures: GpuTextureStore = GpuTextureStore()
    ) {
        self.sceneStore = sceneStore
        self.activeBackend = backend
        self.framePrepWorker = framePrepWorker
        self.resourcePool = resourcePool
        self.textureStreamer = resourcePool.textureStreamer
        self.gpuTextures = gpuTextures
    }

    var isPaused: Bool { paused }
    var currentBackend: RenderBackend { activeBackend }

    /// Update the active backend label (`.metal` vs `.metalReduced`).
    func setBackend(_ backend: RenderBackend) {
        activeBackend = backend
    }

    /// Called when `scenePhase` leaves `.active`: invalidates queued prep
    /// snapshots and pauses background work until foreground return.
    func pauseForBackground() {
        paused = true
        requiresSyncCullOnResume = true
        framePrepWorker.invalidate()
    }

    /// Called when `scenePhase` returns to `.active`: marks the next frame to
    /// run a synchronous cull until `BackgroundFramePrepWorker` supplies a
    /// fresh prepared snapshot.
    func resumeFromBackground() {
        paused = false
        requiresSyncCullOnResume = true
        lastFrameTimestampSec = nil
    }

    /// Shutdown background workers and clear per-session texture/pool state.
    func shutdown() {
        paused = true
        framePrepWorker.shutdown()
        textureStreamer.shutdown()
        gpuTextures.clear()
    }

    /// Execute one frame's culling, texture upload drain, LOD histogram, and
    /// live diagnostics snapshot computation.
    func stepFrame(
        timestampSec: Double,
        camera: SIMD3<Float>,
        drawDistanceMeters: Float,
        lodFactor: Float,
        culler: FrustumCuller?,
        filter: SceneCullFilter = .allowAll,
        selfLocalId: Int64? = nil,
        isMouselook: Bool = false,
        waterHiddenLocalIds: Set<Int64> = [],
        jellyDolledIds: Set<Int64> = [],
        assetBlacklistStore: AssetBlacklistStore? = nil,
        selfAvatarId: UUID? = nil,
        maxGpuTextureUploadsPerFrame: Int = 4,
        uploadTextureToGpu: (PriorityTextureLoadQueue.Request, SharedTextureEntry) -> Bool
    ) -> FilamentWorldPipelineStepOutput {
        // Update smoothed FPS from real frame deltas.
        if let prev = lastFrameTimestampSec {
            let dt = timestampSec - prev
            if dt > 0.0005 && dt < 2.0 {
                let instantFps = 1.0 / dt
                smoothedFps = smoothedFps * 0.85 + instantFps * 0.15
            }
        }
        lastFrameTimestampSec = timestampSec

        gpuTextures.beginFrame()

        let currentVersion = sceneStore.version
        let rawCulling: SceneCullingResult
        let usedBackgroundPrep: Bool

        if !requiresSyncCullOnResume,
           let prepared = framePrepWorker.consumeIfFresh(
               sceneVersion: currentVersion,
               camera: camera,
               drawDistanceMeters: drawDistanceMeters,
               isMouselook: isMouselook,
               filter: filter,
               selfLocalId: selfLocalId
           ) {
            rawCulling = prepared
            usedBackgroundPrep = true
        } else {
            rawCulling = SharedSceneCuller.collectCandidates(
                index: sceneStore,
                camera: camera,
                drawDistanceMeters: drawDistanceMeters,
                culler: culler,
                filter: filter,
                selfLocalId: selfLocalId,
                isMouselook: isMouselook,
                waterHiddenLocalIds: waterHiddenLocalIds,
                isJellyDolled: { jellyDolledIds.contains($0) }
            )
            usedBackgroundPrep = false
            requiresSyncCullOnResume = false
        }

        let culling: SceneCullingResult
        if let assetBlacklistStore, !assetBlacklistStore.snapshot.objectAndAvatarIds.isEmpty {
            var filteredCandidates: [SceneDrawCandidate] = []
            filteredCandidates.reserveCapacity(rawCulling.candidates.count)
            var removedCount = 0
            var removedAvatars = 0
            var removedAttachments = 0
            var culledAvatarIds = rawCulling.culledAvatarIds
            let parentLookup: (UInt64) -> AssetBlacklistNode? = { [sceneStore] parentLocalId in
                guard let parent = sceneStore.object(localId: Int64(bitPattern: parentLocalId)) else {
                    return nil
                }
                return AssetBlacklistNode(
                    localId: UInt64(bitPattern: parent.localId),
                    fullId: parent.fullId,
                    parentId: parent.parentId.map { UInt64(bitPattern: $0) } ?? 0,
                    isAvatar: parent.isAvatar
                )
            }
            for candidate in rawCulling.candidates {
                let obj = candidate.object
                let node = AssetBlacklistNode(
                    localId: UInt64(bitPattern: obj.localId),
                    fullId: obj.fullId,
                    parentId: obj.parentId.map { UInt64(bitPattern: $0) } ?? 0,
                    isAvatar: obj.isAvatar
                )
                if assetBlacklistStore.isObjectDerendered(
                    node,
                    parentLookup: parentLookup,
                    selfAvatarId: selfAvatarId
                ) {
                    removedCount += 1
                    if obj.isAvatar {
                        removedAvatars += 1
                        culledAvatarIds.insert(obj.localId)
                    }
                    if candidate.attachRoot != nil {
                        removedAttachments += 1
                    }
                    continue
                }
                filteredCandidates.append(candidate)
            }
            culling = SceneCullingResult(
                candidates: filteredCandidates,
                avatarsCount: max(0, rawCulling.avatarsCount - removedAvatars),
                attachmentsCount: max(0, rawCulling.attachmentsCount - removedAttachments),
                culledCount: rawCulling.culledCount + removedCount,
                culledAvatarIds: culledAvatarIds
            )
        } else {
            culling = rawCulling
        }

        // Offload the next frame's frustum cull & priority sort to BackgroundFramePrepWorker.
        if !paused {
            framePrepWorker.schedule(
                index: sceneStore,
                camera: camera,
                drawDistanceMeters: drawDistanceMeters,
                culler: culler,
                filter: filter,
                selfLocalId: selfLocalId,
                isMouselook: isMouselook,
                waterHiddenLocalIds: waterHiddenLocalIds,
                isJellyDolledSnapshot: jellyDolledIds
            )
        }

        // Drain decoded textures ready for Metal GPU upload in priority order.
        let uploadedCount = textureStreamer.drainReadyForGpu(
            maxItems: maxGpuTextureUploadsPerFrame,
            shouldContinue: { [weak self] in !(self?.paused ?? true) },
            consumer: { req, entry in
                uploadTextureToGpu(req, entry)
            }
        )

        // Compute per-frame LOD histogram and diagnostic drawn records.
        var lowest = 0
        var low = 0
        var medium = 0
        var highLod = 0
        var drawnRecords: [DiagnosticDrawnRecord] = []
        drawnRecords.reserveCapacity(culling.candidates.count)

        for candidate in culling.candidates {
            let obj = candidate.object
            let dist = sqrt(max(candidate.distSq, 0))
            let radius = max(0.5 * simd_length(obj.scale), 0.1)
            let detail = MeshLod.selectDetail(
                distance: dist,
                radius: radius,
                lodFactor: lodFactor
            )
            switch detail {
            case 0: lowest += 1
            case 1: low += 1
            case 2: medium += 1
            default: highLod += 1
            }

            let kind: String
            if obj.isAvatar {
                kind = "avatar"
            } else if obj.isMesh {
                kind = "mesh"
            } else if obj.isSculpt {
                kind = "sculpt"
            } else {
                kind = "prim"
            }

            drawnRecords.append(DiagnosticDrawnRecord(
                localId: obj.localId,
                geometryKind: kind,
                meshLod: obj.isMesh ? MeshLod.lodName(detail: detail) : nil,
                skinningMode: obj.isAvatar ? "rigged" : "static",
                faceCount: 1
            ))
        }

        let vramMb = Int(gpuTextures.textureBytesUsed / (1024 * 1024))
        let diagnostics = SceneDiagnostics.buildSnapshot(
            backend: activeBackend,
            drawn: drawnRecords,
            objectsInRegion: sceneStore.objectCount,
            culled: culling.culledCount,
            avatars: culling.avatarsCount,
            jellyDolls: jellyDolledIds.count,
            fps: max(Int(smoothedFps.rounded()), 0),
            vramUsedMb: vramMb
        )

        return FilamentWorldPipelineStepOutput(
            culling: culling,
            usedBackgroundPrep: usedBackgroundPrep,
            lodCounts: FilamentLodCounts(
                lowest: lowest,
                low: low,
                medium: medium,
                highLod: highLod
            ),
            diagnostics: diagnostics,
            texturesUploadedThisFrame: uploadedCount
        )
    }
}
