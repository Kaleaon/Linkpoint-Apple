// Linkpoint for iOS — spatial octree (mirror cycle 185).
//
// The Swift mirror of Android trunk `SpatialOctree.kt`
// (commit c6c98df0, ancestor of remote head 12562dbd) — the pipeline
// remainder after cycle 181 mirrored the aurora/god-rays half.
//
// Thread-safe incremental region octree modelled on Lumiya's
// `SpatialTree`, for O(log N + K) frustum and draw-distance pruning
// over thousands of world prims, sculpts, and meshes. Each entry
// lives in at most one node — the deepest octant that completely
// encloses its bounding sphere — with an overflow bucket for
// extreme out-of-region coordinates (e.g. high skyboxes or
// mega-prims). Updates and removals locate the owning node in O(1)
// via `nodeById`.
//
// iOS parameters (translation, never an Android copy):
// - Android's `ReentrantReadWriteLock` becomes one `NSLock`: the
//   tree is written on scene-sync and read on the frame-prep
//   worker, and a single lock keeps the port small and obviously
//   correct. Positions are `SIMD3<Float>` (region space, Z-up),
//   matching the iOS `FrustumCuller` / `CameraPose` in
//   `PredictiveTexturePreloader.swift`.
// - Node pruning needs the AABB test Android added in the same
//   commit (`FrustumCuller.intersectsAabb`, positive p-vertex
//   against all 6 planes). That test CANNOT live here: the iOS
//   `FrustumCuller.Plane` is private to
//   `PredictiveTexturePreloader.swift`, so no other file can read
//   the planes. `query` therefore takes the AABB test as an
//   optional closure; when it is nil, node-level pruning is skipped
//   and per-entry sphere tests still apply (correct, just slower).
//   LANDING STEP: the landing session adds `intersectsAabb` to the
//   tracked `FrustumCuller` (same p-vertex rule) and passes it in
//   from the culler / prep worker — it must NOT also be defined in
//   this file.
// - The `transformedLength` rule (inverse-transpose normal,
//   1e-5 zero-length guard) from the queued 7c1b7849 delta is NOT
//   ported here — see docs/MIRROR-CYCLE-185.md. Where this
//   pipeline touches normal transforms (packed Metal geometry in
//   `SharedRenderResourcePool`), the mandated transform is
//   `GeometryNormals.transformNormal` (inverse transpose, +Z
//   fallback on degenerate input), never a plain model-matrix
//   multiply.
//
// HONEST LINES:
// - No Xcode compile on this VM — Apple proof pending. Verified by
//   `vectors.py` swift_balance only, plus the XCTest goldens in
//   `AdaptiveOptimizationPipelineTests` (same 6-object scene as
//   Android's `SpatialOctreeAndSceneIndexTest`).
// - iOS has no `SceneStore` yet; the indexed scene queries that
//   consume this tree live behind the `SceneCullIndex` protocol in
//   `SharedSceneCuller.swift`, with `SceneCullOctreeIndex` as the
//   concrete adapter. The full parent-chain world transform is a
//   SceneStore follow-up (see that file).

import Foundation
import simd

/// Incremental region octree over bounding spheres (Android
/// `SpatialOctree`, verbatim constants and semantics).
final class SpatialOctree {
    static let defaultMinCoord: Float = -128
    static let defaultMaxCoord: Float = 384
    static let defaultMinZ: Float = -64
    static let defaultMaxZ: Float = 4096
    static let maxDepth = 6
    static let maxNodeEntries = 16
    static let minNodeSpan: Float = 4
    static let minRadius: Float = 0.25
    static let epsilon: Float = 0.05
    static let defaultNearGuardDistSq: Float = 64

    private final class Entry {
        let id: Int64
        var center: SIMD3<Float>
        var radius: Float
        var ownerNode: Node?

        init(id: Int64, center: SIMD3<Float>, radius: Float) {
            self.id = id
            self.center = center
            self.radius = radius
        }
    }

    private final class Node {
        let minX: Float; let minY: Float; let minZ: Float
        let maxX: Float; let maxY: Float; let maxZ: Float
        let depth: Int
        let parent: Node?
        let midX: Float; let midY: Float; let midZ: Float
        var entries: [Entry] = []
        var children: [Node?]?
        var totalCount = 0

        init(minX: Float, minY: Float, minZ: Float,
             maxX: Float, maxY: Float, maxZ: Float,
             depth: Int, parent: Node? = nil) {
            self.minX = minX; self.minY = minY; self.minZ = minZ
            self.maxX = maxX; self.maxY = maxY; self.maxZ = maxZ
            self.depth = depth
            self.parent = parent
            self.midX = (minX + maxX) * 0.5
            self.midY = (minY + maxY) * 0.5
            self.midZ = (minZ + maxZ) * 0.5
        }

        func containsSphere(center: SIMD3<Float>, radius: Float) -> Bool {
            center.x - radius >= minX && center.x + radius <= maxX &&
                center.y - radius >= minY && center.y + radius <= maxY &&
                center.z - radius >= minZ && center.z + radius <= maxZ
        }

        func minDistSqToPoint(_ p: SIMD3<Float>) -> Float {
            let dx: Float = p.x < minX ? minX - p.x : (p.x > maxX ? p.x - maxX : 0)
            let dy: Float = p.y < minY ? minY - p.y : (p.y > maxY ? p.y - maxY : 0)
            let dz: Float = p.z < minZ ? minZ - p.z : (p.z > maxZ ? p.z - maxZ : 0)
            return dx * dx + dy * dy + dz * dz
        }

        /// Child octant that completely encloses the sphere, or -1
        /// when the sphere straddles a mid-plane.
        func childIndexFor(center: SIMD3<Float>, radius: Float) -> Int {
            let left = center.x + radius <= midX
            let right = center.x - radius >= midX
            if !left && !right { return -1 }
            let downY = center.y + radius <= midY
            let upY = center.y - radius >= midY
            if !downY && !upY { return -1 }
            let downZ = center.z + radius <= midZ
            let upZ = center.z - radius >= midZ
            if !downZ && !upZ { return -1 }
            let bx = right ? 1 : 0
            let by = upY ? 2 : 0
            let bz = upZ ? 4 : 0
            return bx | by | bz
        }

        func getOrCreateChild(_ idx: Int) -> Node {
            if children == nil { children = [Node?](repeating: nil, count: 8) }
            if let existing = children![idx] { return existing }
            let cMinX: Float = (idx & 1) != 0 ? midX : minX
            let cMaxX: Float = (idx & 1) != 0 ? maxX : midX
            let cMinY: Float = (idx & 2) != 0 ? midY : minY
            let cMaxY: Float = (idx & 2) != 0 ? maxY : midY
            let cMinZ: Float = (idx & 4) != 0 ? midZ : minZ
            let cMaxZ: Float = (idx & 4) != 0 ? maxZ : midZ
            let child = Node(
                minX: cMinX, minY: cMinY, minZ: cMinZ,
                maxX: cMaxX, maxY: cMaxY, maxZ: cMaxZ,
                depth: depth + 1, parent: self
            )
            children![idx] = child
            return child
        }
    }

    private let lock = NSLock()
    private let root: Node
    private var overflow: [Entry] = []
    private var byId: [Int64: Entry] = [:]

    init(minCoord: Float = defaultMinCoord,
         maxCoord: Float = defaultMaxCoord,
         minZ: Float = defaultMinZ,
         maxZ: Float = defaultMaxZ) {
        self.root = Node(
            minX: minCoord, minY: minCoord, minZ: minZ,
            maxX: maxCoord, maxY: maxCoord, maxZ: maxZ, depth: 0
        )
    }

    var size: Int {
        lock.lock(); defer { lock.unlock() }
        return byId.count
    }

    func upsert(id: Int64, center: SIMD3<Float>, radius: Float) {
        guard center.x.isFinite && center.y.isFinite && center.z.isFinite
        else { return }
        let safeRadius = max(abs(radius), SpatialOctree.minRadius)
        lock.lock(); defer { lock.unlock() }
        if let existing = byId[id] {
            if abs(existing.center.x - center.x) < SpatialOctree.epsilon &&
                abs(existing.center.y - center.y) < SpatialOctree.epsilon &&
                abs(existing.center.z - center.z) < SpatialOctree.epsilon &&
                abs(existing.radius - safeRadius) < SpatialOctree.epsilon {
                return
            }
            let owner = existing.ownerNode
            existing.center = center
            existing.radius = safeRadius
            // Fast path: still belongs to the same node and does not
            // need relocation.
            if let owner = owner,
               owner.containsSphere(center: center, radius: safeRadius) {
                let deeperIdx: Int
                if owner.depth < SpatialOctree.maxDepth
                    && owner.children != nil {
                    deeperIdx = owner.childIndexFor(
                        center: center, radius: safeRadius
                    )
                } else {
                    deeperIdx = -1
                }
                if deeperIdx < 0 { return }
            }
            detachLocked(existing)
            insertLocked(existing)
            return
        }
        let entry = Entry(id: id, center: center, radius: safeRadius)
        byId[id] = entry
        insertLocked(entry)
    }

    func remove(id: Int64) {
        lock.lock(); defer { lock.unlock() }
        guard let existing = byId.removeValue(forKey: id) else { return }
        detachLocked(existing)
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        byId.removeAll()
        overflow.removeAll()
        root.entries.removeAll()
        root.children = nil
        root.totalCount = 0
    }

    /// Collect IDs of indexed objects whose bounding sphere lies
    /// within `maxDistanceMeters` of `camera` and intersects
    /// `culler` (except within `nearGuardDistSq` of the camera).
    /// `intersectsAabb`, when supplied, prunes whole nodes; when
    /// nil, node pruning is skipped (see the header note).
    func query(
        camera: SIMD3<Float>,
        maxDistanceMeters: Float,
        culler: FrustumCuller?,
        nearGuardDistSq: Float = defaultNearGuardDistSq,
        outIds: inout [Int64],
        intersectsAabb: ((_ min: SIMD3<Float>, _ max: SIMD3<Float>) -> Bool)? = nil,
        onCulled: (Int) -> Void = { _ in }
    ) {
        let maxDistSq = maxDistanceMeters * maxDistanceMeters
        lock.lock(); defer { lock.unlock() }
        for e in overflow {
            testAndEmit(
                e, camera: camera, maxDistSq: maxDistSq, culler: culler,
                nearGuardDistSq: nearGuardDistSq, outIds: &outIds,
                onCulled: onCulled
            )
        }
        if root.totalCount > 0 {
            queryNodeLocked(
                root, camera: camera, maxDistSq: maxDistSq, culler: culler,
                nearGuardDistSq: nearGuardDistSq, outIds: &outIds,
                intersectsAabb: intersectsAabb, onCulled: onCulled
            )
        }
    }

    private func queryNodeLocked(
        _ node: Node,
        camera: SIMD3<Float>,
        maxDistSq: Float,
        culler: FrustumCuller?,
        nearGuardDistSq: Float,
        outIds: inout [Int64],
        intersectsAabb: ((_ min: SIMD3<Float>, _ max: SIMD3<Float>) -> Bool)?,
        onCulled: (Int) -> Void
    ) {
        guard node.totalCount > 0 else { return }
        if node.minDistSqToPoint(camera) > maxDistSq { return }
        if let intersectsAabb = intersectsAabb, culler != nil,
           !intersectsAabb(
               SIMD3<Float>(node.minX, node.minY, node.minZ),
               SIMD3<Float>(node.maxX, node.maxY, node.maxZ)
           ) {
            onCulled(node.totalCount)
            return
        }
        for e in node.entries {
            testAndEmit(
                e, camera: camera, maxDistSq: maxDistSq, culler: culler,
                nearGuardDistSq: nearGuardDistSq, outIds: &outIds,
                onCulled: onCulled
            )
        }
        guard let kids = node.children else { return }
        for k in 0 ..< 8 {
            guard let child = kids[k], child.totalCount > 0 else { continue }
            queryNodeLocked(
                child, camera: camera, maxDistSq: maxDistSq, culler: culler,
                nearGuardDistSq: nearGuardDistSq, outIds: &outIds,
                intersectsAabb: intersectsAabb, onCulled: onCulled
            )
        }
    }

    private func testAndEmit(
        _ e: Entry,
        camera: SIMD3<Float>,
        maxDistSq: Float,
        culler: FrustumCuller?,
        nearGuardDistSq: Float,
        outIds: inout [Int64],
        onCulled: (Int) -> Void
    ) {
        let dx = e.center.x - camera.x
        let dy = e.center.y - camera.y
        let dz = e.center.z - camera.z
        let d2 = dx * dx + dy * dy + dz * dz
        // Allow large meshes/prims whose center is slightly beyond
        // draw distance if their radius reaches inside.
        if d2 > maxDistSq {
            let maxReach = sqrt(maxDistSq) + e.radius
            if d2 > maxReach * maxReach { return }
        }
        if let culler = culler, d2 > nearGuardDistSq,
           !culler.intersectsSphere(center: e.center, radius: e.radius) {
            onCulled(1)
            return
        }
        outIds.append(e.id)
    }

    private func insertLocked(_ entry: Entry) {
        if !root.containsSphere(center: entry.center, radius: entry.radius) {
            entry.ownerNode = nil
            overflow.append(entry)
            return
        }
        var cur = root
        cur.totalCount += 1
        while cur.depth < SpatialOctree.maxDepth {
            let spanX = cur.maxX - cur.minX
            if spanX * 0.5 < SpatialOctree.minNodeSpan { break }
            let idx = cur.childIndexFor(
                center: entry.center, radius: entry.radius
            )
            if idx < 0 { break }
            let canDescend = cur.children != nil
                || cur.entries.count >= SpatialOctree.maxNodeEntries
            if !canDescend { break }
            let child = cur.getOrCreateChild(idx)
            cur = child
            cur.totalCount += 1
        }
        cur.entries.append(entry)
        entry.ownerNode = cur
        if cur.depth < SpatialOctree.maxDepth
            && cur.entries.count > SpatialOctree.maxNodeEntries
            && (cur.maxX - cur.minX) * 0.5 >= SpatialOctree.minNodeSpan {
            splitLocked(cur)
        }
    }

    private func splitLocked(_ node: Node) {
        var i = node.entries.count - 1
        while i >= 0 {
            let e = node.entries[i]
            let idx = node.childIndexFor(
                center: e.center, radius: e.radius
            )
            if idx >= 0 {
                node.entries.remove(at: i)
                let child = node.getOrCreateChild(idx)
                child.totalCount += 1
                child.entries.append(e)
                e.ownerNode = child
            }
            i -= 1
        }
    }

    private func detachLocked(_ entry: Entry) {
        guard let owner = entry.ownerNode else {
            if let idx = overflow.firstIndex(where: { $0 === entry }) {
                overflow.remove(at: idx)
            }
            return
        }
        if let idx = owner.entries.firstIndex(where: { $0 === entry }) {
            owner.entries.remove(at: idx)
            var p: Node? = owner
            while let node = p {
                node.totalCount = max(node.totalCount - 1, 0)
                p = node.parent
            }
        }
        entry.ownerNode = nil
    }
}
