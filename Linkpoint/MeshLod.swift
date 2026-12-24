// Linkpoint for iOS — mesh level-of-detail policy (design §6).
//
// Swift mirror of the Android trunk's LOD policy (Linkpoint-Android
// remote main 122e8a05, local 040245d, sessions 234/235, COMPLETE
// ~22:50 CST): `MeshLod.kt` (pure resolver) + the `MeshFetcher`
// download-once / decode-per-LOD shape (`AssetFetcher.kt`) + the
// `WorldRenderer` selection shape (`WorldRenderer.kt:260-352`).
//
// THE VIEWER RULE (spec-capture browser-task:e1b3487a, pinned
// cf58687 — read before "fixing" anything here):
// - `LLVOVolume::calcLOD()` (`llvovolume.cpp:~1525-1670`) computes
//   `tan_angle = (lod_factor*radius)/distance`, rounds it to 0.01
//   (`ll_round(tan_angle, 0.01f)`), and `getDetailFromTan()`
//   (`LLVolumeLODGroup`, `indra/llmath/llvolumemgr.cpp:328`) maps it
//   through the thresholds {0.03, 0.06, 0.24, 3.0} — 0 = lowest for
//   tan ≤ 0.03, 1 ≤ 0.06, 2 ≤ 0.24, else 3 = highest.
// - `RenderVolumeLODFactor` defaults to 1.0 (`settings.xml:10285-
//   10294`, clamped ≥ 0.01 in `llappviewer.cpp:570`; the MAX_LOD_FACTOR
//   upper clamp was not pinned, so this port clamps only the lower
//   bound — same as the trunk).
// - NO HYSTERESIS: the same thresholds apply both directions; a level
//   change applies as soon as the detail changes.
// - The trunk radius is 0.5·|scale| (the bounding sphere of the scaled
//   unit prim). The viewer's radius is
//   `getVolume()->mLODScaleBias.scaledVec(getScale()).length()`; the
//   trunk does not model `mLODScaleBias` — this mirror carries the
//   trunk choice, not a re-decision.
//
// NOT modelled here (recorded in the design §6 treatment, not hidden):
// the viewer's `sDistanceFactor` / `rampDist` squared-scale / `F_PI/3`
// distance shaping, the FOV factor, HUD volumes forcing detail 3, and
// rigged volumes using the avatar's distance + dynamic-box radius.
// `lodFactor` Prefs wiring is a follow-up. Frustum culling stays a
// later chunk (the trunk culls by distance only — MAX_DISTANCE 192,
// no AABB test).
//
// iOS PARAMETERS (translation, never a copy of Android):
// - Touch input, single-window phone/tablet form factor, safe areas,
//   strict app lifecycle and background limits — so the store is
//   per-session state (cleared on logout, see SessionBridge) and
//   never does background mesh work: no background sessions, no
//   downloads while suspended; the store is drained on logout.
// - No macOS code: this file is iOS only. macOS gets its own
//   translation in linkpoint-mac (different parameters — mouse +
//   keyboard, multi-window, menu bar — a memory-warning trigger
//   does not exist there the same way).
//
// WHAT THIS FILE IS (and is not):
// - `MeshLod` is the pure policy: no Filament, no UIKit, Foundation
//   only. It answers "which detail, for this distance and radius".
// - `MeshLodStore` is the per-session fetcher/selection shape the
//   renderer calls: per-(asset, LOD) decoded-mesh cache, download-once
//   bookkeeping, per-LOD failure reporting, and the draw-signature
//   term that makes approach rebuild at a higher LOD and retreat drop
//   it. It holds NO mesh bytes and NO Filament objects yet — the
//   actual download/decode lives in the base (`LlMesh.decode`,
//   preferred-first order; the XCFramework does not expose a
//   Swift-callable mesh fetcher yet — see the TODO(first-Xcode-build)
//   pins), so the store tracks ids + LOD names + decode metadata and
//   returns what the renderer must fetch or destroy; the Filament
//   mesh-LOD switch is the renderer remainder.
// - `MeshLodStore` mirrors the trunk's `MeshFetcher` semantics
//   exactly where the shell can observe them: `peek` returns the
//   decoded record only if it has arrived (null while pending, failed
//   or unavailable); `request` starts (or joins) the single download
//   for an id; a missing LOD falls back to the highest available
//   decode; `failure` reports download AND per-LOD decode failures.

import Foundation

/// Mesh level-of-detail selection — pure Swift mirror of
/// `MeshLod` (Linkpoint-Android `core/.../scene/MeshLod.kt`,
/// sessions 234/235).
enum MeshLod {
    /// `LLVolumeLODGroup::getDetailFromTan()` thresholds
    /// (`llvolumemgr.cpp:328`).
    static let detailThresholds: [Float] = [0.03, 0.06, 0.24, 3.0]

    /// `RenderVolumeLODFactor` default (`settings.xml:10294`).
    static let defaultLodFactor: Float = 1.0

    /// Minimum `RenderVolumeLODFactor` (`llappviewer.cpp:570`).
    static let minLodFactor: Float = 0.01

    /// LOD header keys in `LlMesh` order, indexed by viewer detail
    /// (0 = lowest).
    static let lodNames = ["lowest_lod", "low_lod", "medium_lod", "high_lod"]

    /// The viewer detail (0 = lowest, 3 = highest) for an object
    /// `distance` metres from the camera with bounding-sphere
    /// `radius` metres, at the given `RenderVolumeLODFactor`. A
    /// non-positive or NaN distance means the camera is inside the
    /// object: highest detail. A zero radius subtends nothing:
    /// lowest detail.
    static func selectDetail(distance: Float, radius: Float, lodFactor: Float = defaultLodFactor) -> Int {
        if distance <= 0 || distance.isNaN { return 3 }
        if radius <= 0 || radius.isNaN { return 0 }
        let factor = max(lodFactor, minLodFactor)
        // ll_round(tan_angle, 0.01f): round to the nearest hundredth
        // first — the rounding moves the effective boundaries (e.g.
        // tan 0.0345 rounds to 0.03, so detail 0 holds a little past
        // the raw 0.03 threshold). Swift `.rounded()` rounds half
        // away from zero (verified R1, cycle 15); Kotlin `round()`
        // ties are unpinned. CORRECTION (cycle 15): exact .5 ties
        // ARE reachable — dyadic quotients (and f32 rounding of the
        // *100 product) land on k+0.5, e.g. factor 0.5, radius 1.3,
        // distance 10 gives pre-round exactly 6.5 — and a tie can
        // move the detail one step vs banker's rounding (25 of
        // 279,040 grid inputs; e.g. 6.5 -> Swift 7 -> tan 0.07 ->
        // detail 2, banker's 6 -> tan 0.06 -> detail 1). The Swift
        // rule is the pin; the divergence is accepted, not a bug.
        let tan = (factor * radius / distance * 100).rounded() / 100
        if tan <= detailThresholds[0] { return 0 }
        if tan <= detailThresholds[1] { return 1 }
        if tan <= detailThresholds[2] { return 2 }
        return 3
    }

    /// The `LlMesh` header key for a viewer `detail` (0 = lowest,
    /// 3 = highest). Out-of-range details clamp, as in the trunk.
    static func lodName(detail: Int) -> String {
        lodNames[min(max(detail, 0), 3)]
    }

    /// The `LlMesh` header key for an object `distance` metres away.
    static func selectLodName(distance: Float, radius: Float, lodFactor: Float = defaultLodFactor) -> String {
        lodName(detail: selectDetail(distance: distance, radius: radius, lodFactor: lodFactor))
    }

    /// Bounding-sphere radius of an object for LOD selection: half
    /// the length of its scale vector. Trunk choice (design §6,
    /// session 235) — the viewer's `mLODScaleBias` is unmodelled.
    /// Avatars never reach here (they draw as prims).
    static func meshRadius(scaleX: Float, scaleY: Float, scaleZ: Float) -> Float {
        0.5 * (scaleX * scaleX + scaleY * scaleY + scaleZ * scaleZ).squareRoot()
    }
}

/// One decoded mesh LOD, as the renderer consumes it: the LOD that
/// was actually decoded (after the preferred-first fallback — see
/// `LlMesh.decode`), plus the face/vertex counts the renderer needs
/// for diagnostics. The GPU buffers themselves live in the renderer,
/// not here.
struct DecodedMeshRecord: Equatable {
    /// The LOD key that was actually decoded (`lowest_lod` …
    /// `high_lod`); may differ from the requested LOD when the asset
    /// does not carry it — the trunk falls back via `LlMesh.decode`'s
    /// preferred-first order.
    let lod: String
    /// Triangle count of the decoded faces.
    let triangleCount: Int
    /// Vertex count of the decoded faces.
    let vertexCount: Int
}

/// Per-(asset, LOD) key into the decoded-mesh cache. A null LOD in
/// the trunk means "highest available" — here that is spelled as
/// the `high_lod` key, because the shell never asks the base for an
/// unqualified decode; the base's default (highest-first) decode is
/// what fills it.
struct MeshLodKey: Hashable {
    let assetId: UUID
    let lod: String
}

/// Per-session mesh LOD fetcher/selection shape — Swift mirror of
/// the trunk's `MeshFetcher` (`core/.../scene/AssetFetcher.kt:19-84`)
/// + the `WorldRenderer` selection shape (`WorldRenderer.kt:260-352`).
///
/// The trunk downloads the raw asset once per id (one asset carries
/// all four LOD blocks) and decodes the requested LOD on first use
/// into a per-(id, LOD) cache. This shell cannot download or decode
/// yet — the base's `LlMesh.decode` and the `GetMesh2` capability
/// are not exposed to Swift (TODO(first-Xcode-build)) — so the store
/// tracks the same state transitions with the bytes supplied by the
/// feed point (`noteDownloaded` / `noteDecoded`) and answers the
/// same questions the renderer asks: which LOD for this object,
/// is it decoded yet, does anything need fetching, did it fail.
///
/// The store is per-session state: cleared on logout, never doing
/// background work.
final class MeshLodStore {
    // Session 1864 (Android 933d4696) refused the null
    // UUID; session 1870 (Android 38736071) widens the
    // guard to the blank/invisible/BoM texture sentinels
    // and session 1904 (Android fcd9f46c) adds the
    // default-avatar sentinel via the shared predicate
    // MaterialFetcher refuses: a mesh slot carrying one
    // (corrupt or hand-edited prim data) names no mesh
    // asset. This store is the iOS MeshFetcher mirror,
    // so every id entry point refuses the whole set:
    // request starts no download, peek/failure serve
    // nothing, and the feed points (noteDownloaded /
    // noteDecoded / noteFailed) cache no download /
    // decode / failure entry for a sentinel. The
    // transient-capability eviction stays unguarded so
    // a poisoned entry can still be cleaned up.
    private static func isSentinelId(_ id: UUID) -> Bool {
        AvatarTextureSlots.isSentinelMaterialId(id)
    }

    /// Raw assets whose download has landed (one download per id,
    /// however many LODs are decoded from it).
    private var downloads: Set<UUID> = []
    /// Decoded meshes, one record per (id, LOD).
    private var decoded: [MeshLodKey: DecodedMeshRecord] = [:]
    /// Per-LOD decode failures, keyed like `decoded` (download
    /// failures are recorded under the `high_lod` key, matching the
    /// trunk's default-decode job).
    private var failures: [MeshLodKey: Error] = [:]

    /// The decoded mesh at the requested LOD if it has arrived, nil
    /// while pending, failed or unavailable. A requested LOD the
    /// asset does not carry falls back to the highest decoded LOD
    /// available for that id, mirroring `LlMesh.decode`'s
    /// preferred-first order.
    func peek(id: UUID, preferredLod: String? = nil) -> DecodedMeshRecord? {
        if Self.isSentinelId(id) { return nil }
        if let lod = preferredLod {
            if let exact = decoded[MeshLodKey(assetId: id, lod: lod)] { return exact }
            // Preferred-first fallback: the highest decoded LOD we
            // hold for this asset. `lodNames` is lowest-first, so the
            // last match wins.
            var fallback: DecodedMeshRecord?
            for name in MeshLod.lodNames {
                if let record = decoded[MeshLodKey(assetId: id, lod: name)] { fallback = record }
            }
            return fallback
        }
        return decoded[MeshLodKey(assetId: id, lod: MeshLod.lodNames[3])]
    }

    /// Start (or join) the download for an id. Returns true when a
    /// download must start now — call every frame for visible
    /// meshes; it is cheap once started. Returns false when the raw
    /// asset already landed (the trunk's `request(id)` still returns
    /// the default decode job in that case; here the renderer reads
    /// it through `peek`).
    @discardableResult
    func request(id: UUID) -> Bool {
        if Self.isSentinelId(id) { return false }
        if downloads.contains(id) { return false }
        downloads.insert(id)
        return true
    }

    /// Record that the raw asset bytes for an id have landed (one
    /// download per id, however many LODs are decoded from it).
    func noteDownloaded(id: UUID) {
        if Self.isSentinelId(id) { return }
        downloads.insert(id)
    }

    /// Record a decoded LOD for an id (the feed point calls this
    /// with the base's decode result). Clears any recorded failure
    /// for that (id, LOD).
    func noteDecoded(id: UUID, lod: String, record: DecodedMeshRecord) {
        if Self.isSentinelId(id) { return }
        decoded[MeshLodKey(assetId: id, lod: lod)] = record
        failures.removeValue(forKey: MeshLodKey(assetId: id, lod: lod))
    }

    /// Record a failure for an id: a download failure (pass
    /// `lod: nil`, recorded under the default-decode key) or a
    /// per-LOD decode failure (pass the LOD that failed).
    func noteFailed(id: UUID, lod: String? = nil, error: Error) {
        if Self.isSentinelId(id) { return }
        failures[MeshLodKey(assetId: id, lod: lod ?? MeshLod.lodNames[3])] = error
    }

    /// Record a transient no-capability failure for an id (mirror
    /// cycle 786, Android 30bf10fb/91fa4cf5): the GetMesh2
    /// capability was not yet available, so nothing was fetched
    /// and the failure must not poison the store. Evicts the
    /// download marker and every recorded failure for the id —
    /// mirroring the trunk evicting its cached download/decode
    /// jobs on `NoCapabilityException` — so the next `request(id:)`
    /// retries once the capability lands. Decoded records are
    /// kept: a transient capability gap never discards a mesh
    /// already held. Permanent failures still go through
    /// `noteFailed`, which keeps the id failed.
    func noteTransientCapabilityFailure(id: UUID) {
        downloads.remove(id)
        for name in MeshLod.lodNames {
            failures.removeValue(forKey: MeshLodKey(assetId: id, lod: name))
        }
    }

    /// The first recorded failure for an id — a per-LOD decode
    /// failure if one exists, else the download failure — or nil
    /// when nothing for this id has failed yet. Mirrors the trunk's
    /// `failure(id)`, which checks decoded jobs before the download.
    func failure(id: UUID) -> Error? {
        if Self.isSentinelId(id) { return nil }
        for name in MeshLod.lodNames {
            if let error = failures[MeshLodKey(assetId: id, lod: name)] { return error }
        }
        return nil
    }

    /// The LOD key the renderer draws for an object at `distance`
    /// metres with the given scale — the one-call selection form,
    /// mirroring `WorldRenderer`'s per-frame `selectLodName` call
    /// (distance from the camera, radius 0.5·|scale|).
    func selectLodName(distance: Float, scaleX: Float, scaleY: Float, scaleZ: Float, lodFactor: Float = MeshLod.defaultLodFactor) -> String {
        MeshLod.selectLodName(
            distance: distance,
            radius: MeshLod.meshRadius(scaleX: scaleX, scaleY: scaleY, scaleZ: scaleZ),
            lodFactor: lodFactor
        )
    }

    /// The draw-signature term for a mesh LOD, mirroring
    /// `WorldRenderer.signature`'s `meshLod?.hashCode()` term: the
    /// LOD is part of the signature, so approaching an object
    /// rebuilds it at a higher LOD and retreating drops it — no
    /// hysteresis, viewer-faithful. The hash is the deterministic
    /// Java-`String.hashCode` fold (h = h * 31 + byte, 32-bit
    /// wrapping), NOT Swift's per-process-randomized `hashValue`,
    /// so signatures are stable across launches and match the
    /// trunk's term exactly.
    static func lodSignatureTerm(lodName: String) -> Int32 {
        var h: Int32 = 0
        for byte in lodName.utf8 { h = h &* 31 &+ Int32(byte) }
        return h
    }

    /// Fold a mesh LOD into a draw signature, mirroring the trunk's
    /// `h = h * 31 + (meshLod?.hashCode() ?: 0)` in 32-bit wrapping
    /// Kotlin-`Int` arithmetic. A nil LOD (a non-mesh object)
    /// contributes 0, as in the trunk.
    static func signatureWithLod(base: Int32, lodName: String?) -> Int32 {
        base &* 31 &+ (lodName.map(lodSignatureTerm) ?? 0)
    }

    /// Bulk snapshot of decoded meshes, keyed per
    /// (id, LOD) as held (session 1900, Android
    /// 94f1341e loadedMeshes): a legacy poisoned
    /// sentinel entry is never served to snapshot
    /// consumers (diagnostics, offline renderer),
    /// even though the feed points already refuse
    /// sentinels - defense in depth at the bulk seam,
    /// matching Android. Removal/clear stay unguarded.
    func loadedMeshes() -> [MeshLodKey: DecodedMeshRecord] {
        decoded.filter { !Self.isSentinelId($0.key.assetId) }
    }

    /// Number of decoded (id, LOD) records held.
    var decodedCount: Int { decoded.count }

    /// Number of ids with a landed download.
    var downloadCount: Int { downloads.count }

    /// Number of recorded failures.
    var failedCount: Int { failures.count }

    /// Drop all LOD state (logout): a mesh never survives into a
    /// region it does not belong to. (The Filament destroy for each
    /// held mesh is the renderer remainder's.)
    func clear() {
        downloads.removeAll()
        decoded.removeAll()
        failures.removeAll()
    }
}
