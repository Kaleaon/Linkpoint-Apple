// Linkpoint for iOS — shared scene culler (mirror cycle 185).
//
// The Swift mirror of Android trunk `SharedSceneCuller.kt`
// (commit c6c98df0, ancestor of remote head 12562dbd) — the pipeline
// remainder after cycle 181 mirrored the aurora/god-rays half.
// Includes the `LocalLightBudgeter` from the same file.
//
// Unified 2-pass visibility culler and streaming-priority sorter:
// - Pass 1 evaluates avatars against draw distance, frustum bounds
//   (beyond an 8 m near-camera guard), and the debug filter,
//   recording culled avatar IDs so their attachments are skipped
//   cheaply.
// - Pass 2 evaluates non-HUD body attachments (skipping
//   JellyDolled or culled owners) and world prims/meshes/sculpts
//   (excluding water-hidden prims), then sorts by streaming
//   priority tier followed by ascending distance squared.
//
// iOS parameters (translation, never an Android copy):
// - iOS has NO `SceneStore`, NO `SimObject`, NO `RenderDebugFilter`
//   yet (the trunk types live in linkpoint-base, which has no iOS
//   scene surface — see docs/MIRROR-CYCLE-185.md). This file
//   therefore defines the minimal seam the future iOS scene store
//   conforms to, instead of pretending the store exists:
//   - `SceneCullObject`: the fields the culler actually reads
//     (local id, avatar flag, parent, HUD flag, position, rotation,
//     scale, sculpt kind). Rotation is `simd_quatf`, positions are
//     `SIMD3<Float>` in region space (Z-up).
//   - `SceneCullIndex`: the protocol the culler queries (version,
//     lookup, world transform, avatar / attachment buckets, octree
//     world query). `SceneStore` is the concrete implementation
//     over `SpatialOctree`.
//   - `SceneCullFilter`: the debug-filter seam (`isolatedLocalId`
//     + a `shouldDraw` closure defaulting to allow-all). There is
//     no iOS render-debug filter yet; the closure is the honest
//     placeholder, not invented filter behaviour.
//   - `isHud` is a stored flag on the object: the HUD attachment
//     point set lives in the base `AttachmentPoint` table, which has
//     no iOS mirror yet — the session's attachment mapping supplies
//     the flag at wiring time rather than this file inventing point
//     numbers.
// - The indexed overload (octree world query, O(avatars + visible))
//   and the flat overload (explicit object list) are BOTH mirrored,
//   exactly as Android ships both; the XCTest golden asserts they
//   agree on the same scene.
// - `worldTransform` on the adapter returns the stored position /
//   rotation as the world transform. Linked-set parent-chain
//   composition (a child prim inheriting its root's transform) is a
//   SceneStore follow-up: the adapter documents it, and the culler
//   treats stored positions as world positions until then.
//   Attachments are NOT affected — they use the owner's world
//   transform, exactly as on Android.
// - Priority tiers mirror Android's
//   `WorldRenderOptimization.avatarStreamingPriorityTier` verbatim:
//   self avatar / self attachment 0; other avatar / body attachment
//   within 32 m 1; everything else 2. World prims are tier 2.
// - Normal transforms: wherever this pipeline packs geometry for
//   Metal, normals go through `GeometryNormals.transformNormal`
//   (inverse transpose, +Z fallback) — never a plain model-matrix
//   multiply. The queued 7c1b7849 `transformedLength` rule (1e-5
//   zero-length guard) is recorded in docs/MIRROR-CYCLE-185.md,
//   not ported here.
//
// HONEST LINES:
// - No Xcode compile on this VM — Apple proof pending. Verified by
//   `vectors.py` swift_balance only, plus the XCTest goldens in
//   `AdaptiveOptimizationPipelineTests` (flat-vs-indexed agreement
//   on the same 5-object scene as Android's
//   `AdaptiveOptimizationPipelineTest`).
// - The Metal world view does not exist yet (O116.5); nothing calls
//   this culler today. The candidates it produces are the input the
//   future Metal view draws from.

import Foundation
import simd

// MARK: - Scene seam (pending iOS SceneStore)

/// Sculpt / mesh kind of a scene object (Android `SculptKind`).
enum SceneSculptKind {
    case prim
    case mesh
    case sculpt
}

/// The fields the culler reads from a scene object. `SceneStore`
/// stores and indexes objects in this shape directly.
struct SceneCullObject {
    let localId: Int64
    let fullId: UUID
    let isAvatar: Bool
    /// Parent local id for attachments / linked children, nil for roots.
    let parentId: Int64?
    /// Attachment point number when attached, nil otherwise.
    let attachmentPoint: Int?
    /// True when this is a HUD attachment (supplied by the session's
    /// attachment-point mapping; the base HUD point set has no iOS
    /// mirror yet).
    let isHud: Bool
    /// World position as stored (see the header note on linked-set
    /// composition).
    let position: SIMD3<Float>
    let rotation: simd_quatf
    let scale: SIMD3<Float>
    let sculptKind: SceneSculptKind

    var isMesh: Bool { sculptKind == .mesh }
    var isSculpt: Bool { sculptKind == .sculpt }
    var isPrim: Bool { sculptKind == .prim }
}

/// Debug-filter seam (Android `RenderDebugFilter`). `shouldDraw`
/// defaults to allow-all; the real filter arrives with the
/// diagnostics / renderer leg.
struct SceneCullFilter {
    var isolatedLocalId: Int64?
    var shouldDraw: (
        _ object: SceneCullObject,
        _ isAvatar: Bool,
        _ isSelfAvatar: Bool,
        _ isAttachment: Bool,
        _ isSelfAttachment: Bool,
        _ isMesh: Bool,
        _ isSculpt: Bool,
        _ isPrim: Bool,
        _ isMouselook: Bool
    ) -> Bool

    init(
        isolatedLocalId: Int64? = nil,
        shouldDraw: @escaping (
            _ object: SceneCullObject,
            _ isAvatar: Bool,
            _ isSelfAvatar: Bool,
            _ isAttachment: Bool,
            _ isSelfAttachment: Bool,
            _ isMesh: Bool,
            _ isSculpt: Bool,
            _ isPrim: Bool,
            _ isMouselook: Bool
        ) -> Bool = { _, _, _, _, _, _, _, _, _ in true }
    ) {
        self.isolatedLocalId = isolatedLocalId
        self.shouldDraw = shouldDraw
    }

    static var allowAll: SceneCullFilter { SceneCullFilter() }
}

/// The indexed scene surface the culler queries. `SceneStore`
/// conforms to this over `SpatialOctree`.
protocol SceneCullIndex: AnyObject {
    var version: Int64 { get }
    func object(localId: Int64) -> SceneCullObject?
    /// World transform (position, rotation) or nil when unknown.
    func worldTransform(localId: Int64)
        -> (position: SIMD3<Float>, rotation: simd_quatf)?
    func avatars() -> [SceneCullObject]
    /// Non-HUD body attachments owned by `avatarLocalId`
    /// (attachment roots AND their linked children).
    func bodyAttachments(of avatarLocalId: Int64) -> [SceneCullObject]
    /// The attachment root an attachment descends from, if any.
    func attachmentRoot(of object: SceneCullObject) -> SceneCullObject?
    /// World (non-avatar, non-attachment) objects visible from
    /// `camera` within `maxDistanceMeters`, via the octree.
    func queryVisibleWorldObjects(
        camera: SIMD3<Float>,
        maxDistanceMeters: Float,
        culler: FrustumCuller?,
        outObjects: inout [SceneCullObject],
        onCulled: (Int) -> Void
    )
}

// MARK: - Culler output

/// Prioritized visible draw candidate (Android `SceneDrawCandidate`).
struct SceneDrawCandidate {
    let object: SceneCullObject
    let position: SIMD3<Float>
    let rotation: simd_quatf
    let distSq: Float
    let priorityTier: Int
    let ownerAvatar: SceneCullObject?
    let attachRoot: SceneCullObject?
}

/// Output of one visibility / frustum / streaming-priority pass.
struct SceneCullingResult {
    let candidates: [SceneDrawCandidate]
    let avatarsCount: Int
    let attachmentsCount: Int
    let culledCount: Int
    let culledAvatarIds: Set<Int64>
}

// MARK: - Culler

/// Unified 2-pass visibility culler and streaming-priority sorter
/// (Android `SharedSceneCuller`, verbatim rules).
enum SharedSceneCuller {
    static let nearGuardDistSq: Float = 64 // 8 m near-camera guard
    static let avatarFrustumRadius: Float = 2.5

    /// Streaming priority tier (Android
    /// `WorldRenderOptimization.avatarStreamingPriorityTier`,
    /// verbatim, with `PRIORITY_AVATAR_RANGE_METERS` = 32).
    static func avatarStreamingPriorityTier(
        isAvatar: Bool,
        isSelfAvatar: Bool,
        isBodyAttachment: Bool,
        isSelfAttachment: Bool,
        distSq: Float
    ) -> Int {
        if isSelfAvatar || isSelfAttachment { return 0 }
        if (isAvatar || isBodyAttachment) && distSq <= 32 * 32 {
            return 1
        }
        return 2
    }

    /// Flat pass over an explicit object list (Android
    /// `collectCandidates(all:scene:...)`).
    static func collectCandidates(
        objects: [SceneCullObject],
        index: SceneCullIndex,
        camera: SIMD3<Float>,
        drawDistanceMeters: Float,
        culler: FrustumCuller?,
        filter: SceneCullFilter,
        selfLocalId: Int64?,
        isMouselook: Bool,
        waterHiddenLocalIds: Set<Int64>,
        isJellyDolled: (Int64) -> Bool
    ) -> SceneCullingResult {
        let maxDistSq = drawDistanceMeters * drawDistanceMeters
        var candidates: [SceneDrawCandidate] = []
        candidates.reserveCapacity(min(objects.count, 2048))
        var culledAvatarIds = Set<Int64>()
        var avatars = 0
        var attachments = 0
        var culled = 0

        // Pass 1: avatars.
        for o in objects where o.isAvatar {
            guard let wt = index.worldTransform(localId: o.localId)
            else { continue }
            avatars += 1
            let d2 = distSq(wt.position, camera)
            let isIsolated = filter.isolatedLocalId == o.localId
            if !isIsolated && d2 > maxDistSq {
                culledAvatarIds.insert(o.localId)
                continue
            }
            if !isIsolated && o.localId != selfLocalId && culler != nil
                && d2 > nearGuardDistSq
                && !culler!.intersectsSphere(
                    center: wt.position, radius: avatarFrustumRadius
                ) {
                culledAvatarIds.insert(o.localId)
                culled += 1
                continue
            }
            let isSelfAv = o.localId == selfLocalId
            if !filter.shouldDraw(
                o, true, isSelfAv, false, false, false, false, false,
                isMouselook
            ) {
                continue
            }
            let tier = avatarStreamingPriorityTier(
                isAvatar: true, isSelfAvatar: isSelfAv,
                isBodyAttachment: false, isSelfAttachment: false, distSq: d2
            )
            candidates.append(SceneDrawCandidate(
                object: o, position: wt.position, rotation: wt.rotation,
                distSq: d2, priorityTier: tier,
                ownerAvatar: nil, attachRoot: nil
            ))
        }

        // Pass 2: body attachments and world prims/meshes/sculpts.
        for o in objects where !o.isAvatar {
            if waterHiddenLocalIds.contains(o.localId)
                && filter.isolatedLocalId != o.localId { continue }
            let attachRoot = index.attachmentRoot(of: o)
            let isIsolated = filter.isolatedLocalId == o.localId

            if let attachRoot = attachRoot {
                if attachRoot.isHud { continue }
                guard let ownerAvatar = index.object(
                          localId: attachRoot.parentId ?? -1
                      ),
                      ownerAvatar.isAvatar else { continue }
                if !isIsolated && isJellyDolled(ownerAvatar.localId) {
                    continue
                }
                if !isIsolated
                    && culledAvatarIds.contains(ownerAvatar.localId) {
                    culled += 1
                    continue
                }
                guard let avatarWt = index.worldTransform(
                    localId: ownerAvatar.localId
                ) else { continue }
                attachments += 1
                let d2 = distSq(avatarWt.position, camera)
                if !isIsolated && d2 > maxDistSq { continue }
                let isSelfAtt = ownerAvatar.localId == selfLocalId
                if !filter.shouldDraw(
                    o, false, false, true, isSelfAtt, o.isMesh, o.isSculpt,
                    o.isPrim, isMouselook
                ) {
                    continue
                }
                let tier = avatarStreamingPriorityTier(
                    isAvatar: false, isSelfAvatar: false,
                    isBodyAttachment: true, isSelfAttachment: isSelfAtt,
                    distSq: d2
                )
                candidates.append(SceneDrawCandidate(
                    object: o, position: avatarWt.position,
                    rotation: avatarWt.rotation, distSq: d2,
                    priorityTier: tier, ownerAvatar: ownerAvatar,
                    attachRoot: attachRoot
                ))
                continue
            }

            guard let wt = index.worldTransform(localId: o.localId)
            else { continue }
            let d2 = distSq(wt.position, camera)
            if !isIsolated && d2 > maxDistSq { continue }
            let radius = max(0.5 * simd_length(o.scale), 1)
            if !isIsolated && culler != nil && d2 > nearGuardDistSq
                && !culler!.intersectsSphere(
                    center: wt.position, radius: radius
                ) {
                culled += 1
                continue
            }
            if !filter.shouldDraw(
                o, false, false, false, false, o.isMesh, o.isSculpt,
                o.isPrim, isMouselook
            ) {
                continue
            }
            candidates.append(SceneDrawCandidate(
                object: o, position: wt.position, rotation: wt.rotation,
                distSq: d2, priorityTier: 2,
                ownerAvatar: nil, attachRoot: nil
            ))
        }

        candidates.sort {
            if $0.priorityTier != $1.priorityTier {
                return $0.priorityTier < $1.priorityTier
            }
            return $0.distSq < $1.distSq
        }
        return SceneCullingResult(
            candidates: candidates, avatarsCount: avatars,
            attachmentsCount: attachments, culledCount: culled,
            culledAvatarIds: culledAvatarIds
        )
    }

    /// Indexed O(log N + visible) entry point over the scene index
    /// (Android `collectCandidates(scene:...)`). An isolated object
    /// short-circuits to a single-candidate result.
    static func collectCandidates(
        index: SceneCullIndex,
        camera: SIMD3<Float>,
        drawDistanceMeters: Float,
        culler: FrustumCuller?,
        filter: SceneCullFilter,
        selfLocalId: Int64?,
        isMouselook: Bool,
        waterHiddenLocalIds: Set<Int64>,
        isJellyDolled: (Int64) -> Bool
    ) -> SceneCullingResult {
        let maxDistSq = drawDistanceMeters * drawDistanceMeters
        if let isolatedId = filter.isolatedLocalId {
            guard let single = index.object(localId: isolatedId)
            else {
                return SceneCullingResult(
                    candidates: [], avatarsCount: 0, attachmentsCount: 0,
                    culledCount: 0, culledAvatarIds: []
                )
            }
            let attachRoot = index.attachmentRoot(of: single)
            let ownerAv = attachRoot.flatMap {
                index.object(localId: $0.parentId ?? -1)
            }.flatMap { $0.isAvatar ? $0 : nil }
            let wt: (position: SIMD3<Float>, rotation: simd_quatf)?
            if let ownerAv = ownerAv {
                wt = index.worldTransform(localId: ownerAv.localId)
            } else {
                wt = index.worldTransform(localId: single.localId)
            }
            guard let wt = wt else {
                return SceneCullingResult(
                    candidates: [], avatarsCount: 0, attachmentsCount: 0,
                    culledCount: 0, culledAvatarIds: []
                )
            }
            let d2 = distSq(wt.position, camera)
            let tier = avatarStreamingPriorityTier(
                isAvatar: single.isAvatar,
                isSelfAvatar: single.isAvatar
                    && single.localId == selfLocalId,
                isBodyAttachment: attachRoot != nil
                    && !(attachRoot?.isHud ?? true),
                isSelfAttachment: ownerAv?.localId == selfLocalId,
                distSq: d2
            )
            return SceneCullingResult(
                candidates: [SceneDrawCandidate(
                    object: single, position: wt.position,
                    rotation: wt.rotation, distSq: d2, priorityTier: tier,
                    ownerAvatar: ownerAv, attachRoot: attachRoot
                )],
                avatarsCount: single.isAvatar ? 1 : 0,
                attachmentsCount: ownerAv != nil ? 1 : 0,
                culledCount: 0, culledAvatarIds: []
            )
        }

        var candidates: [SceneDrawCandidate] = []
        candidates.reserveCapacity(512)
        var culledAvatarIds = Set<Int64>()
        var avatars = 0
        var attachments = 0
        var culled = 0

        // Pass 1: avatars + their non-HUD body attachments.
        for av in index.avatars() {
            guard let wt = index.worldTransform(localId: av.localId)
            else { continue }
            avatars += 1
            let d2 = distSq(wt.position, camera)
            if d2 > maxDistSq {
                culledAvatarIds.insert(av.localId)
                continue
            }
            if av.localId != selfLocalId && culler != nil
                && d2 > nearGuardDistSq
                && !culler!.intersectsSphere(
                    center: wt.position, radius: avatarFrustumRadius
                ) {
                culledAvatarIds.insert(av.localId)
                culled += 1
                culled += index.bodyAttachments(of: av.localId).count
                continue
            }
            let isSelfAv = av.localId == selfLocalId
            if filter.shouldDraw(
                av, true, isSelfAv, false, false, false, false, false,
                isMouselook
            ) {
                let avTier = avatarStreamingPriorityTier(
                    isAvatar: true, isSelfAvatar: isSelfAv,
                    isBodyAttachment: false, isSelfAttachment: false,
                    distSq: d2
                )
                candidates.append(SceneDrawCandidate(
                    object: av, position: wt.position, rotation: wt.rotation,
                    distSq: d2, priorityTier: avTier,
                    ownerAvatar: nil, attachRoot: nil
                ))
            }

            let bodyAtts = index.bodyAttachments(of: av.localId)
            let jelly = isJellyDolled(av.localId)
            for attObj in bodyAtts {
                if waterHiddenLocalIds.contains(attObj.localId) { continue }
                attachments += 1
                if jelly { continue }
                guard let attachRoot = index.attachmentRoot(of: attObj)
                else { continue }
                if !filter.shouldDraw(
                    attObj, false, false, true, isSelfAv, attObj.isMesh,
                    attObj.isSculpt, attObj.isPrim, isMouselook
                ) {
                    continue
                }
                let tier = avatarStreamingPriorityTier(
                    isAvatar: false, isSelfAvatar: false,
                    isBodyAttachment: true, isSelfAttachment: isSelfAv,
                    distSq: d2
                )
                candidates.append(SceneDrawCandidate(
                    object: attObj, position: wt.position,
                    rotation: wt.rotation, distSq: d2, priorityTier: tier,
                    ownerAvatar: av, attachRoot: attachRoot
                ))
            }
        }

        // Pass 2: octree query over world prims/meshes/sculpts.
        var visibleWorld: [SceneCullObject] = []
        visibleWorld.reserveCapacity(512)
        index.queryVisibleWorldObjects(
            camera: camera, maxDistanceMeters: drawDistanceMeters,
            culler: culler, outObjects: &visibleWorld,
            onCulled: { count in culled += count }
        )
        for o in visibleWorld {
            if waterHiddenLocalIds.contains(o.localId) { continue }
            guard let wt = index.worldTransform(localId: o.localId)
            else { continue }
            let d2 = distSq(wt.position, camera)
            if d2 > maxDistSq { continue }
            if !filter.shouldDraw(
                o, false, false, false, false, o.isMesh, o.isSculpt,
                o.isPrim, isMouselook
            ) {
                continue
            }
            candidates.append(SceneDrawCandidate(
                object: o, position: wt.position, rotation: wt.rotation,
                distSq: d2, priorityTier: 2,
                ownerAvatar: nil, attachRoot: nil
            ))
        }

        candidates.sort {
            if $0.priorityTier != $1.priorityTier {
                return $0.priorityTier < $1.priorityTier
            }
            return $0.distSq < $1.distSq
        }
        return SceneCullingResult(
            candidates: candidates, avatarsCount: avatars,
            attachmentsCount: attachments, culledCount: culled,
            culledAvatarIds: culledAvatarIds
        )
    }

    private static func distSq(
        _ a: SIMD3<Float>, _ b: SIMD3<Float>
    ) -> Float {
        let dx = a.x - b.x
        let dy = a.y - b.y
        let dz = a.z - b.z
        return dx * dx + dy * dy + dz * dz
    }
}

// MARK: - Local light budgeter

/// Shared local-light candidate scorer and capper (Android
/// `LocalLightBudgeter`). Scores lights by effective reach relative
/// to camera distance (distanceSq - radius^2 bias plus intensity
/// weighting) so nearby bright lights win deterministically when a
/// dense region exposes dozens of light-bearing prims.
enum LocalLightBudgeter {
    static let defaultMetalMaxLocalLights = 24
    static let defaultGlesMaxLocalLights = 8

    /// Select up to `maxLights` highest-priority lights within
    /// `maxRangeMeters` of `cameraPos`. Deterministic ordering
    /// (best-scored first, tie-broken by `idOf`).
    static func selectTopLights<T>(
        candidates: [T],
        cameraPos: SIMD3<Float>,
        maxLights: Int,
        maxRangeMeters: Float,
        idOf: (T) -> Int64,
        posOf: (T) -> SIMD3<Float>,
        radiusOf: (T) -> Float,
        intensityOf: (T) -> Float
    ) -> [T] {
        guard !candidates.isEmpty && maxLights > 0 else { return [] }
        var scored: [(score: Float, item: T)] = []
        scored.reserveCapacity(candidates.count)
        for c in candidates {
            let radius = radiusOf(c)
            let intensity = intensityOf(c)
            if radius <= 0.05 || intensity <= 0.001 { continue }
            let p = posOf(c)
            let dx = p.x - cameraPos.x
            let dy = p.y - cameraPos.y
            let dz = p.z - cameraPos.z
            let distSq = dx * dx + dy * dy + dz * dz
            let reach = maxRangeMeters + radius
            if distSq > reach * reach { continue }
            // Lower score = higher priority: reward closer lights,
            // larger radius, and higher intensity.
            let effectiveDistSq = max(distSq - radius * radius * 0.5, 0)
            let score = effectiveDistSq / max(intensity, 0.1)
            scored.append((score, c))
        }
        scored.sort {
            if $0.score != $1.score { return $0.score < $1.score }
            return idOf($0.item) < idOf($1.item)
        }
        return Array(scored.prefix(maxLights).map { $0.item })
    }
}

// MARK: - Terrain Hi-Z occlusion gate (Android 41b49fb4)

/// Whether terrain may rasterize into the software Hi-Z
/// pyramid this frame. Opaque box/mesh occluders are never
/// gated by this verdict: underground, a solid indoor wall
/// still occludes (Android 41b49fb4).
enum TerrainHiZOcclusionVerdict: Equatable {
    /// Feed the conservative terrain min-heights to Hi-Z.
    case rasterizeTerrain
    /// Debug filter hides terrain: hidden terrain must not
    /// occlude objects behind a hill.
    case skipHiddenTerrain
    /// No heightmap snapshot: nothing to rasterize.
    case skipNoSnapshot
    /// Camera at or below surface + margin: terrain skirts
    /// (64 m deep) would hide underground scenes.
    case skipUndergroundOrGrazing
}

/// Terrain Hi-Z gating, mirrored from Android 41b49fb4
/// (`SharedSceneCuller` + `SoftwareOcclusionRasterizer` +
/// `HeightmapSnapshot.OCCLUSION_CAMERA_MARGIN_M`).
///
/// iOS parameters: region space is Z-up metres, one region
/// is 256 m, the occlusion grid is 32 x 32 cells of 8 m.
/// The gate is a pure verdict for the future Metal culler
/// host; nothing rasterizes Hi-Z on iOS yet.
enum TerrainHiZOcclusionGatePolicy {
    static let regionSizeM: Float = 256
    static let occlusionGridDim = 32
    static let occlusionCellSizeM: Float = 8
    static let occlusionSafetyMarginM: Float = 0.5
    static let occlusionSkirtDepthM: Float = 64
    /// Clearance above the surface (0.5 m safety margin +
    /// near-plane clearance) inside which terrain skirts
    /// are skipped.
    static let occlusionCameraMarginM: Float = 1

    /// Culler-layer verdict (Android `SharedSceneCuller`):
    /// hidden terrain and a missing snapshot never
    /// rasterize; a camera inside region bounds at or
    /// below `surfaceHeightM + margin` skips terrain.
    /// Out-of-bounds, non-finite camera, and unknown or
    /// non-finite surface heights preserve distant terrain
    /// occlusion, exactly as Android does.
    static func verdict(
        showTerrain: Bool,
        hasSnapshot: Bool,
        cameraXM: Float,
        cameraYM: Float,
        cameraZM: Float,
        surfaceHeightM: Float?
    ) -> TerrainHiZOcclusionVerdict {
        guard showTerrain else { return .skipHiddenTerrain }
        guard hasSnapshot else { return .skipNoSnapshot }
        let inRegionBounds = cameraXM.isFinite
            && cameraYM.isFinite && cameraZM.isFinite
            && cameraXM >= 0 && cameraXM < regionSizeM
            && cameraYM >= 0 && cameraYM < regionSizeM
        if inRegionBounds, let surfaceHeightM,
           surfaceHeightM.isFinite,
           cameraZM <= surfaceHeightM + occlusionCameraMarginM {
            return .skipUndergroundOrGrazing
        }
        return .rasterizeTerrain
    }

    /// Rasterizer-layer guard (Android
    /// `KotlinSoftwareOcclusionRasterizer`): skip terrain
    /// cells entirely when the camera's own occlusion cell
    /// minimum height is finite and the camera is at or
    /// below it plus clearance. Any non-finite input, a
    /// camera outside the grid, or a short heights array
    /// preserves terrain rasterization.
    static func rasterizerSkipsTerrain(
        terrainMinHeights: [Float],
        gridDim: Int = occlusionGridDim,
        cellSizeM: Float = occlusionCellSizeM,
        cameraXM: Float,
        cameraYM: Float,
        cameraZM: Float,
        cameraClearanceM: Float = occlusionCameraMarginM
    ) -> Bool {
        guard gridDim > 0, cellSizeM.isFinite, cellSizeM > 0,
              cameraXM.isFinite, cameraYM.isFinite,
              cameraZM.isFinite, cameraClearanceM.isFinite
        else { return false }
        let gridXF = (cameraXM / cellSizeM).rounded(.down)
        let gridYF = (cameraYM / cellSizeM).rounded(.down)
        let gridDimF = Float(gridDim)
        guard gridXF >= 0, gridXF < gridDimF,
              gridYF >= 0, gridYF < gridDimF
        else { return false }
        let index = Int(gridYF) * gridDim + Int(gridXF)
        guard terrainMinHeights.indices.contains(index)
        else { return false }
        let cameraCellMinH = terrainMinHeights[index]
        return cameraCellMinH.isFinite
            && cameraZM <= cameraCellMinH + cameraClearanceM
    }
}
