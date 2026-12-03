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
//   `WaterPrimMesh` keyed by the prim's sculpt asset id, and both are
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
// - Skin data is dropped upstream: `triangulated()` keeps positions
//   + normals only (the iOS `WaterPrimMeshFace` carries no uvs, no
//   skin — the decision needs positions and normals only), and the
//   plan is computed on the bind pose; rigged water is out of scope.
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
    /// sculpt-map grid face).
    private var supplied: [UUID: WaterPrimMesh] = [:]
    /// Asset ids whose fetch or decode failed.
    private var failed: Set<UUID> = []

    /// Start (or join) the fetch for a sculpt asset id. Returns true
    /// when a fetch must start now — the world view calls this every
    /// sync for visible mesh/sculpt prims; it is cheap once started.
    /// Returns false when the fetch already started, the mesh already
    /// arrived, or the id already failed.
    @discardableResult
    func request(assetId: UUID) -> Bool {
        if requested.contains(assetId) { return false }
        requested.insert(assetId)
        return true
    }

    /// Record the decoded faces for an asset id (the feed point calls
    /// this with the base's LlMesh decode / Sculpt.build result).
    /// Clears any recorded failure for that id.
    func noteSupplied(assetId: UUID, mesh: WaterPrimMesh) {
        supplied[assetId] = mesh
        failed.remove(assetId)
    }

    /// Record a fetch or decode failure for an asset id. The id stays
    /// failed until `clear()` — a later `request` returns false and
    /// `peek` stays nil, so a failed sculpt never blocks the sync loop.
    func noteFailed(assetId: UUID) {
        failed.insert(assetId)
    }

    /// The decoded faces for an asset id if they have arrived, nil
    /// while pending, failed or unavailable.
    func peek(assetId: UUID) -> WaterPrimMesh? {
        if failed.contains(assetId) { return nil }
        return supplied[assetId]
    }

    /// The triangulated mesh for an asset id if its faces have
    /// arrived, nil while pending, failed or unavailable — the form
    /// `planFor` takes for a mesh/sculpt prim (one face per triangle,
    /// fresh sequential triangle ids, not SL face numbers).
    func peekTriangulated(assetId: UUID) -> WaterPrimMesh? {
        peek(assetId: assetId)?.triangulated()
    }

    /// True when the fetch for an asset id has started (requested,
    /// supplied or failed).
    func hasRequested(assetId: UUID) -> Bool {
        requested.contains(assetId)
    }

    /// True when an asset id has failed.
    func hasFailed(assetId: UUID) -> Bool {
        failed.contains(assetId)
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
        failed.removeAll()
    }
}
