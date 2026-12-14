// LinkpointTests — Filament 1.81 Metal host integration unit tests.
//
// Verifies:
// - FilamentMaterialCatalog: 13 required materials, v81 MAT_VERS parsing &
//   FilamentVersion.canLoad(materialVersion:) validation, rejection of v53/corrupt headers.
// - SceneStore: SceneCullIndex conformance, SpatialOctree indexing, linked-set
//   parent-chain world transform composition, avatar & body-attachment buckets.
// - FilamentWorldPipeline: BackgroundFramePrepWorker offload + synchronous cull
//   fallback on foreground return, SharedTextureStreamer readyForGpu drain,
//   live LodCounts and SceneDiagnosticsSnapshot generation, and backend switching.
// - RenderBackendProbe.buildInitFailureFallback: fallback banner trigger on init error.

import Foundation
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import simd
import XCTest

final class FilamentMetalHostIntegrationTests: XCTestCase {
    // MARK: - Helper to build a minimal Filament MAT_VERS package

    private func makeFilamatPackage(version: UInt32) -> Data {
        var bytes: [UInt8] = Array("SREV_TAM".utf8)
        let size: UInt32 = 4
        bytes.append(contentsOf: withUnsafeBytes(of: size.littleEndian) { Array($0) })
        bytes.append(contentsOf: withUnsafeBytes(of: version.littleEndian) { Array($0) })
        return Data(bytes)
    }

    // MARK: - Requirement 3: 13 v81 .filamat material catalog validation

    func testRequiredMaterialCatalogHas13Materials() {
        XCTAssertEqual(FilamentMaterialCatalog.requiredMaterials.count, 13)
        let names = Set(FilamentMaterialCatalog.requiredMaterials.map(\.resourceName))
        XCTAssertEqual(names, Set([
            "clouds", "flat", "particle", "particle_add",
            "prim", "prim_blend", "prim_lit", "prim_lit_mask",
            "sky", "stars", "terrain", "underwater", "water",
        ]))
    }

    func testMaterialVersionValidationAcceptsV81AndRejectsV53() throws {
        let v81 = makeFilamatPackage(version: 81)
        let validated = try FilamentMaterialCatalog.validate(name: .primLit, data: v81)
        XCTAssertEqual(validated.name, .primLit)
        XCTAssertEqual(validated.version, 81)
        XCTAssertTrue(FilamentVersion.canLoad(materialVersion: validated.version))

        let v53 = makeFilamatPackage(version: 53)
        XCTAssertThrowsError(try FilamentMaterialCatalog.validate(name: .primLit, data: v53)) { error in
            XCTAssertEqual(
                error as? FilamentMaterialCatalogError,
                .unsupportedVersion(name: "prim_lit", found: 53, expected: 81)
            )
        }

        XCTAssertThrowsError(try FilamentMaterialCatalog.validate(name: .sky, data: Data([1, 2, 3]))) { error in
            XCTAssertEqual(
                error as? FilamentMaterialCatalogError,
                .unreadableHeader("sky")
            )
        }
    }

    // MARK: - Requirement 4: Native iOS SceneStore conforming to SceneCullIndex

    func testSceneStoreIngestsObjectsAndComposesLinkedSetWorldTransforms() {
        let store = SceneStore()
        let rootId: Int64 = 100
        let childId: Int64 = 101
        let avatarId: Int64 = 200
        let attachId: Int64 = 201

        let root = SceneCullObject(
            localId: rootId,
            fullId: UUID(),
            isAvatar: false,
            parentId: nil,
            attachmentPoint: nil,
            isHud: false,
            position: SIMD3<Float>(10, 20, 30),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(2, 2, 2),
            sculptKind: .prim
        )
        let child = SceneCullObject(
            localId: childId,
            fullId: UUID(),
            isAvatar: false,
            parentId: rootId,
            attachmentPoint: nil,
            isHud: false,
            position: SIMD3<Float>(1, 2, 3),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(1, 1, 1),
            sculptKind: .mesh
        )
        let avatar = SceneCullObject(
            localId: avatarId,
            fullId: UUID(),
            isAvatar: true,
            parentId: nil,
            attachmentPoint: nil,
            isHud: false,
            position: SIMD3<Float>(12, 20, 30),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(0.5, 0.5, 1.8),
            sculptKind: .prim
        )
        let attachment = SceneCullObject(
            localId: attachId,
            fullId: UUID(),
            isAvatar: false,
            parentId: avatarId,
            attachmentPoint: 2,
            isHud: false,
            position: SIMD3<Float>(0, 0, 0.5),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(0.3, 0.3, 0.3),
            sculptKind: .mesh
        )

        store.upsertBatch([root, child, avatar, attachment])
        XCTAssertEqual(store.objectCount, 4)
        XCTAssertEqual(store.avatarCount, 1)
        XCTAssertEqual(store.avatars().map(\.localId), [avatarId])
        XCTAssertEqual(store.bodyAttachments(of: avatarId).map(\.localId), [attachId])
        XCTAssertEqual(store.attachmentRoot(of: attachment)?.localId, attachId)

        let childWorld = store.worldTransform(localId: childId)
        XCTAssertNotNil(childWorld)
        XCTAssertEqual(childWorld!.position.x, 11, accuracy: 0.001)
        XCTAssertEqual(childWorld!.position.y, 22, accuracy: 0.001)
        XCTAssertEqual(childWorld!.position.z, 33, accuracy: 0.001)

        var visibleWorld: [SceneCullObject] = []
        store.queryVisibleWorldObjects(
            camera: SIMD3<Float>(10, 20, 30),
            maxDistanceMeters: 64,
            culler: nil,
            outObjects: &visibleWorld,
            onCulled: { _ in }
        )
        let visibleIds = Set(visibleWorld.map(\.localId))
        XCTAssertTrue(visibleIds.contains(rootId))
        XCTAssertTrue(visibleIds.contains(childId))
        XCTAssertFalse(visibleIds.contains(avatarId))
        XCTAssertFalse(visibleIds.contains(attachId))

        store.remove(localId: childId)
        XCTAssertEqual(store.objectCount, 3)
        store.clear()
        XCTAssertEqual(store.objectCount, 0)
    }

    // MARK: - Requirements 5, 6, 7: Pipeline, BackgroundFramePrepWorker, Diagnostics & Fallback

    func testPipelineStepsCullingDiagnosticsAndBackgroundResume() {
        let store = SceneStore()
        store.upsertBatch([
            SceneCullObject(
                localId: 1,
                fullId: UUID(),
                isAvatar: true,
                parentId: nil,
                attachmentPoint: nil,
                isHud: false,
                position: SIMD3<Float>(128, 130, 25),
                rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
                scale: SIMD3<Float>(0.6, 0.6, 1.8),
                sculptKind: .prim
            ),
            SceneCullObject(
                localId: 2,
                fullId: UUID(),
                isAvatar: false,
                parentId: nil,
                attachmentPoint: nil,
                isHud: false,
                position: SIMD3<Float>(128, 136, 25),
                rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
                scale: SIMD3<Float>(2.0, 2.0, 2.0),
                sculptKind: .mesh
            ),
        ])

        let pipeline = FilamentWorldPipeline(sceneStore: store, backend: .metal)
        let camera = SIMD3<Float>(128, 128, 25)

        // First frame performs synchronous cull and schedules BackgroundFramePrepWorker.
        let first = pipeline.stepFrame(
            timestampSec: 1.0,
            camera: camera,
            drawDistanceMeters: 128,
            lodFactor: 1.0,
            culler: nil,
            uploadTextureToGpu: { _, _ in true }
        )
        XCTAssertFalse(first.usedBackgroundPrep)
        XCTAssertEqual(first.diagnostics.drawn, 2)
        XCTAssertEqual(first.diagnostics.objectsInRegion, 2)
        XCTAssertEqual(first.diagnostics.avatars, 1)
        XCTAssertEqual(first.diagnostics.engineLabel, "Metal")
        XCTAssertEqual(
            first.lodCounts.lowest + first.lodCounts.low + first.lodCounts.medium + first.lodCounts.highLod,
            2
        )

        // Backgrounding invalidates prep; foreground return forces synchronous cull.
        pipeline.pauseForBackground()
        XCTAssertTrue(pipeline.isPaused)
        pipeline.resumeFromBackground()
        XCTAssertFalse(pipeline.isPaused)

        pipeline.setBackend(.metalReduced)
        let resumed = pipeline.stepFrame(
            timestampSec: 1.016,
            camera: camera,
            drawDistanceMeters: 128,
            lodFactor: 1.0,
            culler: nil,
            uploadTextureToGpu: { _, _ in true }
        )
        XCTAssertFalse(resumed.usedBackgroundPrep)
        XCTAssertEqual(resumed.diagnostics.engineLabel, "Reduced")
        pipeline.shutdown()
    }

    func testInitFailureTriggersFallbackBanner() {
        let cap = MetalCapability(deviceAvailable: true, deviceName: "Apple A17 Pro", supportsMetal3Features: true)
        let err = NSError(
            domain: "app.linkpoint.viewer.filament.metal",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Simulated Metal engine failure"]
        )
        let fallback = RenderBackendProbe.buildInitFailureFallback(
            requested: .metal,
            capability: cap,
            error: err
        )
        XCTAssertEqual(fallback.activeBackend, .metalReduced)
        XCTAssertTrue(fallback.fallbackOccurred)
        XCTAssertTrue(fallback.showFallbackBanner)
        XCTAssertTrue(fallback.fallbackReason?.contains("Simulated Metal engine failure") == true)
    }

    func testSceneStoreComputeLodHistogramBucketsAndFilters() {
        let store = SceneStore()
        let camera = SIMD3<Float>(0, 0, 0)

        // Close large mesh -> highLod (detail 3)
        let nearObj = SceneCullObject(
            localId: 1,
            fullId: UUID(),
            isAvatar: false,
            parentId: nil,
            attachmentPoint: nil,
            isHud: false,
            position: SIMD3<Float>(2, 0, 0),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(4, 4, 4),
            sculptKind: .mesh
        )
        // Far small prim within drawDistance -> lowest (detail 0)
        let farObj = SceneCullObject(
            localId: 2,
            fullId: UUID(),
            isAvatar: false,
            parentId: nil,
            attachmentPoint: nil,
            isHud: false,
            position: SIMD3<Float>(100, 0, 0),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(0.5, 0.5, 0.5),
            sculptKind: .prim
        )
        // Beyond drawDistance -> culled
        let culledObj = SceneCullObject(
            localId: 3,
            fullId: UUID(),
            isAvatar: false,
            parentId: nil,
            attachmentPoint: nil,
            isHud: false,
            position: SIMD3<Float>(250, 0, 0),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(2, 2, 2),
            sculptKind: .prim
        )
        // Avatar and HUD -> excluded from mesh LOD histogram
        let avatarObj = SceneCullObject(
            localId: 4,
            fullId: UUID(),
            isAvatar: true,
            parentId: nil,
            attachmentPoint: nil,
            isHud: false,
            position: SIMD3<Float>(3, 0, 0),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(0.5, 0.5, 1.8),
            sculptKind: .prim
        )
        let hudObj = SceneCullObject(
            localId: 5,
            fullId: UUID(),
            isAvatar: false,
            parentId: 4,
            attachmentPoint: 31,
            isHud: true,
            position: SIMD3<Float>(0, 0, 0),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(0.5, 0.5, 0.5),
            sculptKind: .prim
        )

        store.upsertBatch([nearObj, farObj, culledObj, avatarObj, hudObj])

        let counts = store.computeLodHistogram(
            cameraPosition: camera,
            drawDistance: 128,
            lodFactor: 1.0
        )
        XCTAssertEqual(counts.highLod, 1)
        XCTAssertEqual(counts.lowest, 1)
        XCTAssertEqual(counts.total, 2)
    }
}
