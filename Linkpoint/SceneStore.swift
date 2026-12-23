// Linkpoint for iOS — Native iOS SceneStore conforming to SceneCullIndex.
//
// Ingests region objects (avatars, body/HUD attachments, prims, meshes, sculpts)
// from SessionBridge, indexes them in a SpatialOctree, resolves linked-set
// parent-chain world transforms, and serves thread-safe queries to
// SharedSceneCuller and BackgroundFramePrepWorker.

import Foundation
import simd

/// Resolved self-worn attachment record stored in `SceneStore` for Build Studio attachment mode.
struct SelfWornAttachmentRecord: Equatable, Sendable {
    let localId: Int64
    let fullId: UUID?
    let parentId: Int64?
    let attachmentPoint: Int
    let name: String
    var localPosition: SIMD3<Float>
    var localRotation: simd_quatf
    var scale: SIMD3<Float>
    let inventoryItemId: UUID?
    let isHud: Bool

    var attachmentPointName: String? {
        guard attachmentPoint > 0 else { return nil }
        return OutfitActionPolicy.attachmentPoints.first { $0.id == attachmentPoint }?.label
    }

    var attachmentTransform: BuildStudioObjectTransform {
        BuildStudioObjectTransform(
            position: localPosition,
            rotation: localRotation,
            scale: scale,
            coordinateSpace: .attachmentLocal
        )
    }
}

/// Pure-Swift LOD histogram counts computed from `SceneStore` for `LodDebugOverlay`.
struct SceneLodCounts: Equatable {
    let lowest: Int
    let low: Int
    let medium: Int
    let highLod: Int

    var total: Int { lowest + low + medium + highLod }
}

/// Compatibility alias retained for callers migrating from the legacy
/// `SharedSceneCuller.swift` octree wrapper onto `SceneStore`.
typealias SceneCullOctreeIndex = SceneStore

/// Thread-safe native iOS scene store for the active region.
/// Conforms to `SceneCullIndex` (`SharedSceneCuller.swift`) so both the
/// synchronous culler and `BackgroundFramePrepWorker` query it directly.
final class SceneStore: SceneCullIndex {
    private let lock = NSLock()
    private var objects: [Int64: SceneCullObject] = [:]
    private var avatarIds: Set<Int64> = []
    private var childrenByParent: [Int64: Set<Int64>] = [:]
    private var selfAttachments: [Int64: SelfWornAttachmentRecord] = [:]
    private let octree = SpatialOctree()
    private var _version: Int64 = 0

    /// Monotonic revision bumped on every object upsert, removal, or clear.
    var version: Int64 {
        lock.lock(); defer { lock.unlock() }
        return _version
    }

    /// Total number of objects currently stored in the active region.
    var objectCount: Int {
        lock.lock(); defer { lock.unlock() }
        return objects.count
    }

    /// Compatibility alias for `objectCount`.
    var size: Int { objectCount }

    /// Total number of avatars currently stored in the active region.
    var avatarCount: Int {
        lock.lock(); defer { lock.unlock() }
        return avatarIds.count
    }

    /// Upsert a single region object and update its spatial octree entry.
    func upsert(_ object: SceneCullObject) {
        lock.lock()
        upsertLocked(object)
        _version += 1
        lock.unlock()
    }

    /// Compatibility alias for `upsert(_:)`.
    func put(_ object: SceneCullObject) {
        upsert(object)
    }

    /// Upsert a batch of region objects under a single lock acquisition.
    func upsertBatch(_ batch: [SceneCullObject]) {
        guard !batch.isEmpty else { return }
        lock.lock()
        for object in batch {
            upsertLocked(object)
        }
        _version += 1
        lock.unlock()
    }

    /// Remove an object by local id (ObjectKill).
    func remove(localId: Int64) {
        lock.lock()
        guard let removed = objects.removeValue(forKey: localId) else {
            lock.unlock()
            return
        }
        avatarIds.remove(localId)
        selfAttachments.removeValue(forKey: localId)
        if let parentId = removed.parentId {
            childrenByParent[parentId]?.remove(localId)
            if childrenByParent[parentId]?.isEmpty == true {
                childrenByParent.removeValue(forKey: parentId)
            }
        }
        octree.remove(id: localId)
        _version += 1
        lock.unlock()
    }

    /// Clear all objects on logout or region change.
    func clear() {
        lock.lock()
        objects.removeAll()
        avatarIds.removeAll()
        childrenByParent.removeAll()
        selfAttachments.removeAll()
        octree.clear()
        _version += 1
        lock.unlock()
    }

    /// Snapshot of all objects currently in the store.
    func allObjects() -> [SceneCullObject] {
        lock.lock(); defer { lock.unlock() }
        return Array(objects.values)
    }

    /// Replace the resolved self-worn attachment index from the latest scene snapshot.
    func replaceSelfAttachments(_ records: [SelfWornAttachmentRecord]) {
        lock.lock()
        var next: [Int64: SelfWornAttachmentRecord] = [:]
        next.reserveCapacity(records.count)
        for record in records where record.localId > 0 {
            next[record.localId] = record
        }
        selfAttachments = next
        lock.unlock()
    }

    /// Look up a resolved self-worn attachment by its live scene `localId`.
    func selfAttachment(localId: Int64) -> SelfWornAttachmentRecord? {
        guard localId > 0 else { return nil }
        lock.lock(); defer { lock.unlock() }
        return selfAttachments[localId]
    }

    /// Snapshot of all currently resolved self-worn attachments.
    func allSelfAttachments() -> [SelfWornAttachmentRecord] {
        lock.lock(); defer { lock.unlock() }
        return selfAttachments.values.sorted { $0.localId < $1.localId }
    }

    /// Resolve a worn inventory item (and optional resolved link target) to a live self-worn attachment.
    func resolveSelfAttachment(
        forItem item: InventoryItemInfo,
        resolvedItem: InventoryItemInfo? = nil
    ) -> SelfWornAttachmentRecord? {
        lock.lock()
        let candidates = selfAttachments.values.sorted { $0.localId < $1.localId }
        lock.unlock()
        guard !candidates.isEmpty else { return nil }

        let candidateIds: Set<UUID> = Set(
            [item.id, item.assetId, resolvedItem?.id, resolvedItem?.assetId]
                .compactMap { $0 }
        )

        if let byInventoryId = candidates.first(where: { record in
            guard let invId = record.inventoryItemId else { return false }
            return candidateIds.contains(invId)
        }) {
            return byInventoryId
        }

        if let byFullId = candidates.first(where: { record in
            guard let fullId = record.fullId else { return false }
            return candidateIds.contains(fullId)
        }) {
            return byFullId
        }

        let targetNames = [resolvedItem?.name, item.name]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for targetName in targetNames {
            if let byName = candidates.first(where: {
                $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    .caseInsensitiveCompare(targetName) == .orderedSame
            }) {
                return byName
            }
        }
        return nil
    }

    /// Optimistically update a self-worn attachment's stored local offset, rotation, and scale.
    func updateSelfAttachmentTransform(
        localId: Int64,
        transform: BuildStudioObjectTransform
    ) {
        guard localId > 0, transform.hasFiniteComponents else { return }
        lock.lock()
        if var existing = selfAttachments[localId] {
            existing.localPosition = transform.position
            existing.localRotation = transform.quaternion
            existing.scale = transform.scale
            selfAttachments[localId] = existing
        }
        lock.unlock()
    }

    /// Computes live mesh/prim LOD detail counts across all non-avatar, non-HUD
    /// objects within `drawDistance` of `cameraPosition` using `MeshLod.selectDetail`.
    func computeLodHistogram(
        cameraPosition: SIMD3<Float>,
        drawDistance: Float,
        lodFactor: Float
    ) -> SceneLodCounts {
        lock.lock()
        let snapshot = Array(objects.values)
        lock.unlock()

        var lowest = 0
        var low = 0
        var medium = 0
        var highLod = 0

        for obj in snapshot {
            if obj.isAvatar || obj.isHud {
                continue
            }
            let worldPos = worldTransform(localId: obj.localId)?.position ?? obj.position
            let distance = simd_distance(cameraPosition, worldPos)
            if distance > drawDistance {
                continue
            }
            let radius = MeshLod.meshRadius(
                scaleX: obj.scale.x,
                scaleY: obj.scale.y,
                scaleZ: obj.scale.z
            )
            switch MeshLod.selectDetail(
                distance: distance,
                radius: radius,
                lodFactor: lodFactor
            ) {
            case 0: lowest += 1
            case 1: low += 1
            case 2: medium += 1
            default: highLod += 1
            }
        }
        return SceneLodCounts(lowest: lowest, low: low, medium: medium, highLod: highLod)
    }

    // MARK: - SceneCullIndex

    func object(localId: Int64) -> SceneCullObject? {
        lock.lock(); defer { lock.unlock() }
        return objects[localId]
    }

    /// Resolves world-space (position, rotation) for `localId`, composing
    /// linked-set parent chains for child prims while guarding against cycles.
    func worldTransform(localId: Int64) -> (position: SIMD3<Float>, rotation: simd_quatf)? {
        lock.lock(); defer { lock.unlock() }
        return worldTransformLocked(localId: localId)
    }

    /// Evaluates whether `localId` has active local-frame kinematics under
    /// `ParentFramePolicy` (linear velocity/acceleration root-only; angular
    /// velocity roots and non-avatar children).
    func hasActiveLocalKinematics(
        localId: Int64,
        velocity: SIMD3<Float>,
        acceleration: SIMD3<Float>,
        angularVelocity: SIMD3<Float>
    ) -> Bool {
        lock.lock()
        let obj = objects[localId]
        lock.unlock()
        guard let obj else { return false }
        let kinematics = ParentFramePolicy.Kinematics(
            parentId: UInt32(max(0, obj.parentId ?? 0)),
            isAvatar: obj.isAvatar,
            velocity: ParentFramePolicy.Vec3(x: velocity.x, y: velocity.y, z: velocity.z),
            acceleration: ParentFramePolicy.Vec3(x: acceleration.x, y: acceleration.y, z: acceleration.z),
            angularVelocity: ParentFramePolicy.Vec3(x: angularVelocity.x, y: angularVelocity.y, z: angularVelocity.z)
        )
        return ParentFramePolicy.hasActiveLocalKinematics(kinematics)
    }

    /// Returns which local kinematics channels may extrapolate over `dtSeconds`.
    func extrapolationChannels(
        localId: Int64,
        velocity: SIMD3<Float>,
        acceleration: SIMD3<Float>,
        angularVelocity: SIMD3<Float>,
        dtSeconds: Float
    ) -> (linear: Bool, angular: Bool) {
        lock.lock()
        let obj = objects[localId]
        lock.unlock()
        guard let obj else { return (false, false) }
        let kinematics = ParentFramePolicy.Kinematics(
            parentId: UInt32(max(0, obj.parentId ?? 0)),
            isAvatar: obj.isAvatar,
            velocity: ParentFramePolicy.Vec3(x: velocity.x, y: velocity.y, z: velocity.z),
            acceleration: ParentFramePolicy.Vec3(x: acceleration.x, y: acceleration.y, z: acceleration.z),
            angularVelocity: ParentFramePolicy.Vec3(x: angularVelocity.x, y: angularVelocity.y, z: angularVelocity.z)
        )
        return ParentFramePolicy.extrapolation(kinematics, dtSeconds: dtSeconds)
    }

    /// Resolves an avatar's world position by composing its seat/vehicle parent
    /// chain when seated, falling back to `coarseFallback` only when the scene
    /// object or parent chain is unavailable (`ParentFramePolicy`).
    func resolveAvatarWorldPosition(
        localId: Int64,
        coarseFallback: SIMD3<Float>? = nil
    ) -> ParentFramePolicy.ResolvedPosition? {
        lock.lock()
        let sceneVec: ParentFramePolicy.Vec3? = {
            guard let avatar = objects[localId] else { return nil }
            let pos: SIMD3<Float>
            if let parentId = avatar.parentId, parentId != 0,
               let parentTransform = worldTransformLocked(localId: parentId) {
                pos = parentTransform.position + parentTransform.rotation.act(avatar.position)
            } else {
                pos = avatar.position
            }
            return ParentFramePolicy.Vec3(x: pos.x, y: pos.y, z: pos.z)
        }()
        lock.unlock()
        let coarseVec = coarseFallback.map { ParentFramePolicy.Vec3(x: $0.x, y: $0.y, z: $0.z) }
        return ParentFramePolicy.resolveAvatarWorldPosition(sceneWorld: sceneVec, coarse: coarseVec)
    }

    /// Extracts the live seat/vehicle parent world transform for a seated avatar
    /// so `CameraRig` / `XrCameraRig` can anchor and rotate sit-camera offsets.
    func seatFrame(forAvatarLocalId localId: Int64) -> ParentFramePolicy.SitFrame? {
        lock.lock()
        defer { lock.unlock() }
        guard let avatar = objects[localId],
              let parentId = avatar.parentId,
              parentId > 0,
              let parentTransform = worldTransformLocked(localId: parentId) else {
            return nil
        }
        let origin = ParentFramePolicy.Vec3(
            x: parentTransform.position.x,
            y: parentTransform.position.y,
            z: parentTransform.position.z
        )
        let q = parentTransform.rotation.vector
        let rotation = ParentFramePolicy.Quat(x: q.x, y: q.y, z: q.z, w: q.w)
        return ParentFramePolicy.seatFrame(
            ownParentId: UInt32(parentId),
            parentOrigin: origin,
            parentRotation: rotation
        )
    }

    func avatars() -> [SceneCullObject] {
        lock.lock(); defer { lock.unlock() }
        return avatarIds.compactMap { objects[$0] }
    }

    func bodyAttachments(of avatarLocalId: Int64) -> [SceneCullObject] {
        lock.lock(); defer { lock.unlock() }
        guard let rootIds = childrenByParent[avatarLocalId] else { return [] }
        var result: [SceneCullObject] = []
        for rootId in rootIds {
            guard let root = objects[rootId], !root.isAvatar, !root.isHud else { continue }
            result.append(root)
            if let childIds = childrenByParent[rootId] {
                for childId in childIds {
                    guard let child = objects[childId], !child.isAvatar, !child.isHud else { continue }
                    result.append(child)
                }
            }
        }
        return result
    }

    func attachmentRoot(of object: SceneCullObject) -> SceneCullObject? {
        lock.lock(); defer { lock.unlock() }
        return attachmentRootLocked(object)
    }

    func queryVisibleWorldObjects(
        camera: SIMD3<Float>,
        maxDistanceMeters: Float,
        culler: FrustumCuller?,
        outObjects: inout [SceneCullObject],
        onCulled: (Int) -> Void
    ) {
        var ids: [Int64] = []
        let aabbTest: ((_ min: SIMD3<Float>, _ max: SIMD3<Float>) -> Bool)? = culler.map { c in
            { min, max in c.intersectsAabb(min: min, max: max) }
        }
        octree.query(
            camera: camera,
            maxDistanceMeters: maxDistanceMeters,
            culler: culler,
            outIds: &ids,
            intersectsAabb: aabbTest,
            onCulled: onCulled
        )
        lock.lock(); defer { lock.unlock() }
        for id in ids {
            guard let obj = objects[id] else { continue }
            if obj.isAvatar { continue }
            if attachmentRootLocked(obj) != nil { continue }
            outObjects.append(obj)
        }
    }

    // MARK: - Private locked helpers

    private func upsertLocked(_ object: SceneCullObject) {
        if let previous = objects[object.localId], previous.parentId != object.parentId {
            if let oldParent = previous.parentId {
                childrenByParent[oldParent]?.remove(object.localId)
                if childrenByParent[oldParent]?.isEmpty == true {
                    childrenByParent.removeValue(forKey: oldParent)
                }
            }
        }
        objects[object.localId] = object
        if object.isAvatar {
            avatarIds.insert(object.localId)
        } else {
            avatarIds.remove(object.localId)
        }
        if let parentId = object.parentId {
            childrenByParent[parentId, default: []].insert(object.localId)
        }

        let worldPos = worldTransformLocked(localId: object.localId)?.position ?? object.position
        let radius = max(0.5 * simd_length(object.scale), 1.0)
        octree.upsert(id: object.localId, center: worldPos, radius: radius)

        // If this object is a root with linked children, refresh their octree positions.
        if let childIds = childrenByParent[object.localId] {
            for childId in childIds {
                guard let child = objects[childId] else { continue }
                let childWorldPos = worldTransformLocked(localId: childId)?.position ?? child.position
                let childRadius = max(0.5 * simd_length(child.scale), 1.0)
                octree.upsert(id: childId, center: childWorldPos, radius: childRadius)
            }
        }
    }

    private func worldTransformLocked(
        localId: Int64
    ) -> (position: SIMD3<Float>, rotation: simd_quatf)? {
        guard let obj = objects[localId] else { return nil }
        guard let parentId = obj.parentId,
              !obj.isAvatar,
              obj.attachmentPoint == nil else {
            return (obj.position, obj.rotation)
        }

        // Compose linked-set parent chain up to root (max depth 8, cycle guarded).
        var chain: [SceneCullObject] = [obj]
        var visited: Set<Int64> = [localId]
        var currentParentId: Int64? = parentId
        while let pid = currentParentId,
              chain.count < 8,
              !visited.contains(pid),
              let parent = objects[pid] {
            visited.insert(pid)
            chain.append(parent)
            if parent.isAvatar || parent.attachmentPoint != nil {
                break
            }
            currentParentId = parent.parentId
        }

        guard let root = chain.last else { return (obj.position, obj.rotation) }
        var worldPos = root.position
        var worldRot = root.rotation
        for idx in stride(from: chain.count - 2, through: 0, by: -1) {
            let child = chain[idx]
            worldPos += worldRot.act(child.position)
            worldRot = simd_normalize(worldRot * child.rotation)
        }
        return (worldPos, worldRot)
    }

    private func attachmentRootLocked(_ object: SceneCullObject) -> SceneCullObject? {
        if object.attachmentPoint != nil { return object }
        var visited: Set<Int64> = [object.localId]
        var current: SceneCullObject? = object
        while let parentId = current?.parentId,
              !visited.contains(parentId),
              let parent = objects[parentId] {
            visited.insert(parentId)
            if parent.attachmentPoint != nil { return parent }
            current = parent
        }
        return nil
    }
}

// Session 1737 (iOS): per-entity Texture Refresh
// collection policy landed (s1736 stage; Android
// fd64e022 contract via c894 mac leg live read of
// SceneStoreEntityTexturesTest + strings_world at
// ae88ff91; iOS gap re-verified live this session:
// code search TextureRefresh = 0 hits). Linkset
// root+descendants; avatar = baked slots + worn
// attachments; attachment-only otherwise; skip
// null/blank/local/invisible; BoM sentinel -> baked;
// mesh sculpt type 5 excluded; projector/media
// counted; cycle-safe; duplicates collapse. Avatar
// adds every bakedBySlot value explicitly. English
// labels verbatim; catalog x11 landed s1739
// (TextureRefreshLabels); cache eviction/
// refetch caller, selection-menu + avatar-health
// call sites still owed, disclosed; no caller
// fabricated. iOS: selection context menu +
// avatar-health sheet, 44 pt floor, VoiceOver.
// UNVERIFIED-ON-APPLE.
enum TextureRefreshPolicy {
    // English labels verbatim Android
    // strings_world.xml at ae88ff91 (fd64e022).
    enum Label {
        static let action = "Texture Refresh"
        static let noTextures =
            "No textures to refresh"
        static let refreshedOne =
            "Refreshed %1$d texture"
        static let refreshedOther =
            "Refreshed %1$d textures"
        static let avatarTitle = "Refresh Textures"
        static let avatarSubtitle =
            "Reload your avatar and "
                + "worn attachment textures"

        static func refreshed(count: Int) -> String {
            if count <= 0 { return noTextures }
            let template = count == 1
                ? refreshedOne : refreshedOther
            return template.replacingOccurrences(
                of: "%1$d", with: String(count)
            )
        }
    }

    struct Prim: Equatable {
        var localId: Int64
        var parentId: Int64 = 0
        var isAvatar = false
        var defaultTexture: UUID?
        var faceTextures: [Int: UUID] = [:]
        var sculptAsset: UUID?
        var sculptType: Int?
        var projectorTexture: UUID?
        var mediaTextureIds: [UUID] = []
    }

    struct Sentinels {
        var nullId: UUID
        var blankId: UUID
        var invisibleId: UUID
        var localIds: Set<UUID> = []
        // BoM sentinel -> baked slot
        // -> avatar baked texture.
        var bomSentinelToSlot: [UUID: Int] = [:]
        var bakedBySlot: [Int: UUID] = [:]
    }

    // Highest non-avatar ancestor (attachment root
    // stops below the avatar); avatar itself is
    // its own root. Cycle-safe.
    static func linksetRoot(
        of prim: Prim, in prims: [Int64: Prim]
    ) -> Prim {
        var current = prim
        var visited: Set<Int64> = [prim.localId]
        while current.parentId != 0,
              let parent = prims[current.parentId],
              !visited.contains(parent.localId) {
            if parent.isAvatar && !current.isAvatar {
                break
            }
            visited.insert(parent.localId)
            current = parent
            if current.isAvatar { break }
        }
        return current
    }

    static func collect(
        selected: Prim,
        prims: [Int64: Prim],
        sentinels: Sentinels
    ) -> Set<UUID> {
        let root = linksetRoot(of: selected, in: prims)
        var members: [Prim] = []
        var frontier = [root]
        var seen: Set<Int64> = []
        while let next = frontier.popLast() {
            guard seen.insert(next.localId).inserted
            else { continue }
            members.append(next)
            for prim in prims.values
                where prim.parentId == next.localId {
                frontier.append(prim)
            }
        }
        var result: Set<UUID> = []
        func add(_ id: UUID?) {
            guard let id else { return }
            if let slot = sentinels.bomSentinelToSlot[id] {
                if let baked = sentinels.bakedBySlot[slot] {
                    add(baked)
                }
                return
            }
            guard id != sentinels.nullId,
                  id != sentinels.blankId,
                  id != sentinels.invisibleId,
                  !sentinels.localIds.contains(id)
            else { return }
            result.insert(id)
        }
        // Avatar selection includes every baked slot,
        // even one no worn face currently references.
        if root.isAvatar {
            for baked in sentinels.bakedBySlot.values {
                add(baked)
            }
        }
        for prim in members {
            add(prim.defaultTexture)
            for id in prim.faceTextures.values { add(id) }
            // Mesh (type 5) sculpt asset is not a texture.
            if prim.sculptType != 5 { add(prim.sculptAsset) }
            add(prim.projectorTexture)
            for id in prim.mediaTextureIds { add(id) }
        }
        return result
    }
}
