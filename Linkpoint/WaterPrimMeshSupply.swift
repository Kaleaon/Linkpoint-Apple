// Linkpoint for iOS — mesh/sculpt prim supply for Killer Frost water prims
// (mirror cycle 104; Android 3b0b7c70, WorldRenderer.kt / PrimVolume.kt /
// WaterPrimRender.kt, blobs 3ed79322… / 60d059b5… / 66ffb182…).
//
// The trunk's `WorldRenderer.syncWaterPrims` resolves a mesh/sculpt prim's
// asset through `cpuFacesForPick` — the fetched asset's faces from the
// cached, request-once `MeshFetcher` / `SculptFetcher` — and hands
// `planFor` the triangulated mesh (`PrimMesh.triangulated()`); while the
// asset is still downloading the prim is planned on a later sync (the
// fetchers request each asset once). This file is the iOS shell side of
// that supply: the per-session, request-once store the world view reads
// when it builds a `WaterPrimDrawSupply` for a marked mesh/sculpt prim.
//
// iOS parameters (translation, never a copy of Android):
// - Touch input, single-window phone/tablet form factor, strict app
//   lifecycle and background limits — so the store is per-session state
//   (cleared on logout / region leave, see SessionBridge
//   `clearWaterPrimPlans`), never does background mesh work, and never
//   holds a download: the base's `LlMesh.decode` / `Sculpt.build` and the
//   `GetMesh2` capability are not exposed to Swift yet
//   (TODO(first-Xcode-build)), so the store tracks ids + the decoded
//   faces the feed point supplies (`noteSupplied`) and answers the same
//   questions the renderer asks: must a fetch start, has the mesh
//   arrived, did it fail. The actual download/decode lives in the base.
// - The store does not care whether the faces came from an LlMesh
//   decode or a sculpt-map grid (`Sculpt.build`): both arrive as one
//   `PrimMesh` keyed by the prim's sculpt asset id, and both are
//   triangulated on read — one LlMesh submesh face, and a sculpt map's
//   single grid face even more so, spans the whole shape, so the
//   per-face surface test only means something per triangle.
// - No macOS code: this file is iOS only. macOS gets its own
//   translation in linkpoint-mac (different parameters).
//
// WHAT THIS FILE IS (and is not):
// - `WaterPrimMeshSupply` is the fetcher shape: request-once
//   bookkeeping + the decoded faces per sculpt asset id, with the
//   triangulated mesh as the read form. It holds no Filament objects
//   and does no picking — the picking consumer (`cpuFacesForPick` on
//   the trunk) reads the same store through `peek` when it lands.
// - A failed id stays failed until `clear()`: the trunk's fetchers
//   request each asset once, and a retry is a new session's job, not
//   a per-sync retry — a failed sculpt never blocks the sync loop.
// - Skin data is dropped upstream: `PrimMesh.triangulated()` keeps
//   positions, normals, and optional UVs (dropping skin joints and
//   weights on `MeshFace`), and the plan is computed on the bind
//   pose; rigged water is out of scope.
//
// Unverified until a device/CI run proves it: no Filament entity
// exists for a water prim yet, so nothing on screen changes from
// this file alone.

import Foundation

/// Per-session mesh/sculpt prim supply — Swift mirror of the trunk's
/// `cpuFacesForPick` + `MeshFetcher` / `SculptFetcher` request-once
/// shape (`core/.../scene/AssetFetcher.kt`, `Semaphore(4)` mesh /
/// `Semaphore(2)` sculpt), as the water-prim sync consumes it.
///
/// The trunk downloads the raw asset once per id and decodes it on
/// first use. This shell cannot download or decode yet — the base's
/// `LlMesh.decode` / `Sculpt.build` are not exposed to Swift
/// (TODO(first-Xcode-build)) — so the store tracks the same state
/// transitions with the faces supplied by the feed point
/// (`noteSupplied`) and answers the same questions the world view
/// asks: must a fetch start, has the mesh arrived, did it fail.
///
/// The store is per-session state: cleared on logout / region leave,
/// never doing background work.
final class WaterPrimMeshSupply {
    /// Asset ids whose fetch has started (one request per id,
    /// however many syncs ask).
    private var requested: Set<UUID> = []
    /// Decoded faces per sculpt asset id (LlMesh faces or a
    /// sculpt-map grid face), preserving `skinWeights`, `skinJoints`,
    /// and optional `MeshSkin` for rigged avatar meshes.
    private var supplied: [UUID: PrimMesh] = [:]
    /// Decoded `MeshSkin` per asset id for rigged mesh bodies,
    /// attachments, and animesh roots.
    private var suppliedSkins: [UUID: MeshSkin] = [:]
    /// Cached triangulated meshes per sculpt asset id, populated lazily on
    /// first `peekTriangulated` read and invalidated on supply/fail/clear.
    private var triangulatedCache: [UUID: PrimMesh] = [:]
    /// Precomputed local AABB bounds per sculpt asset id (`nil` value means
    /// an empty mesh was cached).
    private var boundsCache: [UUID: [Float]?] = [:]
    /// Monotonic revision per supplied asset id so downstream sync caches
    /// can detect asset replacement in O(1) time.
    private var revisions: [UUID: UInt64] = [:]
    private var nextRevision: UInt64 = 1
    /// Asset ids whose fetch or decode failed.
    private var failed: Set<UUID> = []

    // Session 1870 (Android 38736071): this supply serves
    // mesh and sculpt prims from one id space, so it
    // refuses the set both fetchers refuse -- null,
    // invisible, BoM (SculptSentinelPolicy). The blank
    // texture stays allowed here because it is a real
    // sculpt map; a blank mesh id is refused upstream
    // by MeshLodStore, which knows it is a mesh.
    private static func isRefusedId(_ assetId: UUID) -> Bool {
        !SculptSentinelPolicy.mayRequest(assetId)
    }

    /// Number of times `PrimMesh.triangulated()` was executed for cache
    /// misses since the last `clear()`.
    private(set) var triangulationBuildCount: Int = 0

    /// Start (or join) the fetch for a sculpt asset id. Returns true
    /// when a fetch must start now — the world view calls this every
    /// sync for visible mesh/sculpt prims; it is cheap once started.
    /// Returns false when the fetch already started, the mesh already
    /// arrived, or the id already failed.
    @discardableResult
    func request(assetId: UUID) -> Bool {
        if Self.isRefusedId(assetId) { return false }
        if requested.contains(assetId) { return false }
        requested.insert(assetId)
        return true
    }

    /// Record the decoded faces (and optional `MeshSkin`) for an asset id
    /// (the feed point calls this with the base's LlMesh decode /
    /// Sculpt.build result). Preserves `MeshFace.skinWeights`,
    /// `MeshFace.skinJoints`, and `MeshSkin` for rigged avatar meshes.
    /// Clears any recorded failure and invalidates any cached triangulated
    /// mesh and local bounds for that id.
    func noteSupplied(assetId: UUID, mesh: PrimMesh, skin: MeshSkin? = nil) {
        if Self.isRefusedId(assetId) { return }
        let resolvedSkin = skin ?? mesh.skin
        let storedMesh: PrimMesh
        if resolvedSkin != mesh.skin {
            storedMesh = PrimMesh(faces: mesh.faces, skin: resolvedSkin)
        } else {
            storedMesh = mesh
        }
        supplied[assetId] = storedMesh
        if let resolvedSkin {
            suppliedSkins[assetId] = resolvedSkin
        } else {
            suppliedSkins.removeValue(forKey: assetId)
        }
        triangulatedCache.removeValue(forKey: assetId)
        boundsCache.removeValue(forKey: assetId)
        failed.remove(assetId)
        revisions[assetId] = nextRevision
        nextRevision &+= 1
    }

    /// Decode a sculpt-map texture (`PooledTextureData`, RGBA8 or RGB8) through
    /// `Sculpt.build(image:sculptType:)` and feed the resulting mesh into
    /// `noteSupplied(assetId:mesh:)`. Returns `true` when non-empty geometry
    /// was supplied, or `false` (marking the asset failed via `noteFailed`)
    /// when the texture payload is empty or invalid.
    @discardableResult
    func supplySculptTexture(
        assetId: UUID,
        textureData: PooledTextureData,
        sculptType: Int = 1
    ) -> Bool {
        // Sentinel sculpt ids decode nothing and record
        // no failure tombstone (Android 38736071).
        if Self.isRefusedId(assetId) { return false }
        guard textureData.width > 0,
              textureData.height > 0,
              let level0 = textureData.levels.first,
              !level0.isEmpty else {
            noteFailed(assetId: assetId)
            return false
        }
        let pixelCount = textureData.width * textureData.height
        let components = level0.count >= pixelCount * 4
            ? 4
            : (level0.count >= pixelCount * 3 ? 3 : 0)
        guard components > 0 else {
            noteFailed(assetId: assetId)
            return false
        }
        let image = SculptImage(
            width: textureData.width,
            height: textureData.height,
            components: components,
            data: [UInt8](level0)
        )
        let face = Sculpt.build(image: image, sculptType: sculptType)
        guard !face.positions.isEmpty, !face.indices.isEmpty else {
            noteFailed(assetId: assetId)
            return false
        }
        noteSupplied(assetId: assetId, mesh: PrimMesh(faces: [face]))
        return true
    }

    /// Record a fetch or decode failure for an asset id. The id stays
    /// failed until `clear()` — a later `request` returns false and
    /// `peek` stays nil, so a failed sculpt never blocks the sync loop.
    /// Invalidates any cached triangulated mesh and bounds for that id.
    func noteFailed(assetId: UUID) {
        if Self.isRefusedId(assetId) { return }
        failed.insert(assetId)
        suppliedSkins.removeValue(forKey: assetId)
        triangulatedCache.removeValue(forKey: assetId)
        boundsCache.removeValue(forKey: assetId)
    }

    /// The decoded faces (with `skinWeights`, `skinJoints`, and `skin`
    /// preserved) for an asset id if they have arrived, nil while
    /// pending, failed or unavailable.
    func peek(assetId: UUID) -> PrimMesh? {
        if Self.isRefusedId(assetId) || failed.contains(assetId) { return nil }
        return supplied[assetId]
    }

    /// The decoded `MeshSkin` for a rigged LLMesh asset id, or nil when
    /// the asset is unrigged, pending, or failed.
    func peekSkin(assetId: UUID) -> MeshSkin? {
        if Self.isRefusedId(assetId) || failed.contains(assetId) { return nil }
        return suppliedSkins[assetId] ?? supplied[assetId]?.skin
    }

    /// True when the supplied LLMesh asset carries a decoded `MeshSkin`.
    func hasSkin(assetId: UUID) -> Bool {
        peekSkin(assetId: assetId) != nil
    }

    /// The triangulated mesh for an asset id if its faces have
    /// arrived, nil while pending, failed or unavailable — the form
    /// `planFor` takes for a mesh/sculpt prim (one face per triangle,
    /// fresh sequential triangle ids, not SL face numbers).
    /// Memoized per asset id so repeated steady-state reads are O(1).
    func peekTriangulated(assetId: UUID) -> PrimMesh? {
        if Self.isRefusedId(assetId) || failed.contains(assetId) { return nil }
        if let cached = triangulatedCache[assetId] { return cached }
        guard let raw = supplied[assetId] else { return nil }
        let tri = raw.triangulated()
        triangulationBuildCount += 1
        triangulatedCache[assetId] = tri
        boundsCache[assetId] = tri.bounds()
        return tri
    }

    /// Precomputed local-space AABB `[minX, minY, minZ, maxX, maxY, maxZ]`
    /// for a supplied asset id, or nil while pending, failed, or empty.
    func peekLocalBounds(assetId: UUID) -> [Float]? {
        if Self.isRefusedId(assetId) || failed.contains(assetId) { return nil }
        if let cached = boundsCache[assetId] { return cached }
        guard let tri = peekTriangulated(assetId: assetId) else { return nil }
        if let cached = boundsCache[assetId] { return cached }
        let bounds = tri.bounds()
        boundsCache[assetId] = bounds
        return bounds
    }

    /// Current monotonic revision for a supplied asset id, or nil while
    /// pending, failed, or unavailable.
    func revision(for assetId: UUID) -> UInt64? {
        if Self.isRefusedId(assetId) || failed.contains(assetId) { return nil }
        return revisions[assetId]
    }

    /// True when the fetch for an asset id has started (requested,
    /// supplied or failed).
    func hasRequested(assetId: UUID) -> Bool {
        requested.contains(assetId)
    }

    /// True when an asset id has failed.
    func hasFailed(assetId: UUID) -> Bool {
        !Self.isRefusedId(assetId) && failed.contains(assetId)
    }

    /// Number of asset ids with supplied faces.
    var suppliedCount: Int { supplied.count }

    /// Number of asset ids requested.
    var requestedCount: Int { requested.count }

    /// Number of failed asset ids.
    var failedCount: Int { failed.count }

    /// Drop all supply state (logout / region leave): a mesh never
    /// survives into a region it does not belong to.
    func clear() {
        requested.removeAll()
        supplied.removeAll()
        suppliedSkins.removeAll()
        triangulatedCache.removeAll()
        boundsCache.removeAll()
        revisions.removeAll()
        failed.removeAll()
        triangulationBuildCount = 0
    }
}
