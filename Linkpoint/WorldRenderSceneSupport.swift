// WorldRenderSceneSupport.swift — Composable pure-Swift scene helpers shared
// across `FilamentWorldRenderEngine` and `MetalWorldRenderEngine`:
//   1. `PrimGeometryCacheKey` (per-prim geometry cache key)
//   2. `WorldRenderSceneDefaults` (shared cache/upload limits)
//   3. `WorldTerrainFingerprint` (strided heightfield hash & rebuild guard)
//   4. `WorldPrimSubmeshCache<Submesh>` (ref-counted or clear-on-cap submesh cache)
//   5. `WorldTextureUploadDriver<GpuTexture>` (streamed texture upload coordinator)
//   6. `WorldCameraMath.avatarRigModelMatrix(for:)` (avatar rig transform math)
//   7. `WorldRenderLifecycleHelper` (deferred swapchain drain & lifecycle observers)

import Foundation
import simd
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

// MARK: - Shared Scene Defaults

/// Shared default cache and texture-streaming limits used by both 3D world
/// render engines (`FilamentWorldRenderEngine` and `MetalWorldRenderEngine`).
enum WorldRenderSceneDefaults {
    static let maxCachedPrimMeshes: Int = 256
    static let maxResidentGpuTextures: Int = 192
    static let maxGpuTextureUploadsPerFrame: Int = 4
    static let maxTexturePoolBytes: Int64 = 48 * 1024 * 1024
}

// MARK: - Per-Prim Geometry Cache Key

/// Cache key for per-prim GPU geometry (`PrimVolume` parameters or cached mesh/sculpt asset).
struct PrimGeometryCacheKey: Hashable {
    var sculptAssetId: UUID?
    var sculptRevision: UInt64
    var pathCurve: Int
    var profileCurve: Int
    var pathBegin: Float
    var pathEnd: Float
    var pathScaleX: Float
    var pathScaleY: Float
    var shearX: Float
    var shearY: Float
    var twist: Float
    var twistBegin: Float
    var radiusOffset: Float
    var taperX: Float
    var taperY: Float
    var revolutions: Float
    var skew: Float
    var profileBegin: Float
    var profileEnd: Float
    var profileHollow: Float
    var planarUvKey: PlanarUvCacheKey?

    init(prim: WorldRenderPrim, sculptRevision: UInt64 = 0) {
        self.sculptAssetId = prim.sculptAssetId
        self.sculptRevision = sculptRevision
        let p = prim.primParams
        self.pathCurve = p.pathCurve
        self.profileCurve = p.profileCurve
        self.pathBegin = p.pathBegin
        self.pathEnd = p.pathEnd
        self.pathScaleX = p.pathScaleX
        self.pathScaleY = p.pathScaleY
        self.shearX = p.shearX
        self.shearY = p.shearY
        self.twist = p.twist
        self.twistBegin = p.twistBegin
        self.radiusOffset = p.radiusOffset
        self.taperX = p.taperX
        self.taperY = p.taperY
        self.revolutions = p.revolutions
        self.skew = p.skew
        self.profileBegin = p.profileBegin
        self.profileEnd = p.profileEnd
        self.profileHollow = p.profileHollow
        self.planarUvKey = PlanarUvProjector.cacheKey(for: prim)
    }
}

// MARK: - Terrain Heightfield Fingerprinting

/// Tracks a strided heightfield + water-height fingerprint to avoid redundant
/// terrain mesh rebuilds and GPU uploads across frames.
struct WorldTerrainFingerprint {
    private(set) var lastFingerprint: Int = 0

    static func compute(heights: [Float], waterHeight: Float) -> Int {
        var hasher = Hasher()
        hasher.combine(heights.count)
        hasher.combine(waterHeight.bitPattern)
        let strideStep = max(heights.count / 32, 1)
        var i = 0
        while i < heights.count {
            hasher.combine(heights[i].bitPattern)
            i += strideStep
        }
        return hasher.finalize()
    }

    /// Rebuilds the terrain mesh when the strided fingerprint changes and
    /// commits `lastFingerprint` only if `apply` succeeds (returns `true`).
    @discardableResult
    mutating func rebuildIfNeeded(
        heights: [Float],
        waterHeight: Float,
        maxCellsPerSide: Int,
        apply: ((vertices: [WorldLitVertex], indices: [UInt32])) -> Bool
    ) -> Bool {
        let fingerprint = Self.compute(heights: heights, waterHeight: waterHeight)
        guard fingerprint != lastFingerprint else { return false }

        guard let mesh = WorldProceduralGeometry.buildHeightfieldTerrainMesh(
            heights: heights,
            waterHeight: waterHeight,
            maxCellsPerSide: maxCellsPerSide
        ) else {
            return false
        }

        guard apply(mesh) else { return false }
        lastFingerprint = fingerprint
        return true
    }

    mutating func reset() {
        lastFingerprint = 0
    }
}

// MARK: - Generic Per-Prim GPU Submesh Cache

/// Eviction strategy for `WorldPrimSubmeshCache`.
enum WorldPrimSubmeshEvictionPolicy {
    /// Reference-counted eviction: `retainOrBuild` increments `refCount`,
    /// `release(key:)` decrements it, and only entries with `refCount == 0`
    /// are evicted when `count >= maxEntries` (Filament).
    case refCounted
    /// Full-clear eviction: clears all cached entries when `count >= maxEntries` (Metal).
    case clearOnCap
}

/// Cached entry stored inside `WorldPrimSubmeshCache`.
struct WorldPrimSubmeshCacheEntry<Submesh> {
    let submeshes: [Submesh]
    var refCount: Int
}

/// Pure-Swift generic cache for per-prim GPU submeshes, modeled after
/// `WaterPrimBufferCache<BufferPair>` so both Filament (ref-counted buffer
/// destruction) and Metal (clear-on-cap) share lookup, build, fallback, and
/// eviction orchestration.
struct WorldPrimSubmeshCache<Submesh> {
    let maxEntries: Int
    let evictionPolicy: WorldPrimSubmeshEvictionPolicy
    private(set) var entries: [PrimGeometryCacheKey: WorldPrimSubmeshCacheEntry<Submesh>] = [:]

    init(
        maxEntries: Int = WorldRenderSceneDefaults.maxCachedPrimMeshes,
        evictionPolicy: WorldPrimSubmeshEvictionPolicy
    ) {
        self.maxEntries = max(maxEntries, 1)
        self.evictionPolicy = evictionPolicy
    }

    var count: Int { entries.count }

    /// Looks up or builds GPU submeshes for `prim`.
    /// - Parameters:
    ///   - prim: Scene prim whose geometry is requested.
    ///   - meshSupply: Optional mesh/sculpt supply for revision lookup and tessellation.
    ///   - timeSeconds: Optional elapsed time in seconds for flexible prim animation.
    ///   - makeSubmesh: Uploads a single non-empty `WorldBuiltSubmesh` into backend GPU buffers.
    ///   - makeFallback: Produces a fallback submesh (e.g. unit cube) when no built submesh uploads.
    ///   - onEvict: Optional per-submesh destroy callback invoked when entries are evicted at cap.
    mutating func retainOrBuild(
        for prim: WorldRenderPrim,
        meshSupply: WaterPrimMeshSupply?,
        timeSeconds: Float = 0,
        makeSubmesh: (WorldBuiltSubmesh) -> Submesh?,
        makeFallback: () -> Submesh?,
        onEvict: ((Submesh) -> Void)? = nil
    ) -> (key: PrimGeometryCacheKey, submeshes: [Submesh]) {
        let rev = prim.sculptAssetId.flatMap { meshSupply?.revision(for: $0) } ?? 0
        let key = PrimGeometryCacheKey(prim: prim, sculptRevision: rev)
        if var cached = entries[key] {
            if evictionPolicy == .refCounted {
                cached.refCount += 1
                entries[key] = cached
            }
            return (key, cached.submeshes)
        }

        let rawBuilt = WorldPrimGeometryBuilder.buildSubmeshes(
            for: prim,
            meshSupply: meshSupply,
            timeSeconds: timeSeconds
        )
        let built = PlanarUvProjector.applyIfNeeded(submeshes: rawBuilt, prim: prim)
        var gpuSubmeshes: [Submesh] = []
        gpuSubmeshes.reserveCapacity(built.count)
        for sub in built {
            guard !sub.vertices.isEmpty, !sub.indices.isEmpty,
                  let uploaded = makeSubmesh(sub) else {
                continue
            }
            gpuSubmeshes.append(uploaded)
        }

        if gpuSubmeshes.isEmpty, let fallback = makeFallback() {
            gpuSubmeshes.append(fallback)
        }

        evictIfNeeded(onEvict: onEvict)
        entries[key] = WorldPrimSubmeshCacheEntry(
            submeshes: gpuSubmeshes,
            refCount: evictionPolicy == .refCounted ? 1 : 0
        )
        return (key, gpuSubmeshes)
    }

    /// Decrements the reference count for `key` (no-op for `.clearOnCap` or unknown keys).
    mutating func release(key: PrimGeometryCacheKey?) {
        guard evictionPolicy == .refCounted,
              let key,
              var entry = entries[key] else {
            return
        }
        entry.refCount = max(entry.refCount - 1, 0)
        entries[key] = entry
    }

    /// Applies the configured eviction policy if `entries.count >= maxEntries`.
    mutating func evictIfNeeded(onEvict: ((Submesh) -> Void)? = nil) {
        guard entries.count >= maxEntries else { return }
        switch evictionPolicy {
        case .refCounted:
            let unreferencedKeys = entries.compactMap { $0.value.refCount == 0 ? $0.key : nil }
            for key in unreferencedKeys {
                if let entry = entries.removeValue(forKey: key), let onEvict {
                    for sub in entry.submeshes {
                        onEvict(sub)
                    }
                }
            }
        case .clearOnCap:
            if let onEvict {
                for entry in entries.values {
                    for sub in entry.submeshes {
                        onEvict(sub)
                    }
                }
            }
            entries.removeAll(keepingCapacity: true)
        }
    }

    /// Clears all cached entries, invoking `onEvict` for every cached submesh first.
    mutating func clear(
        keepingCapacity: Bool = false,
        onEvict: ((Submesh) -> Void)? = nil
    ) {
        if let onEvict {
            for entry in entries.values {
                for sub in entry.submeshes {
                    onEvict(sub)
                }
            }
        }
        entries.removeAll(keepingCapacity: keepingCapacity)
    }
}

/// Bounded FIFO of resident textures evicted while still
/// referenced by scene records (session 1838). Filament
/// resolves are rebuild-time, not per-frame binds, so an
/// admission or memory-warning eviction otherwise leaves
/// the record bound to white until the next structural
/// rebuild re-resolves it. The engine notes evicted ids
/// here (only when a record still references them) and
/// re-resolves a bounded number per frame at distant
/// priority, so a mass eviction cannot turn into a
/// refetch storm that defeats the eviction. Explicit
/// evictions forget their ids instead of requeueing.
struct EvictedTextureRequeueQueue {
    let capacity: Int
    private(set) var pending: [UUID] = []
    private var pendingSet: Set<UUID> = []

    init(capacity: Int = 256) {
        self.capacity = max(capacity, 1)
    }

    var isEmpty: Bool { pending.isEmpty }

    mutating func noteEvicted(id: UUID, stillReferenced: Bool) {
        guard stillReferenced, !pendingSet.contains(id) else {
            return
        }
        if pending.count >= capacity {
            pendingSet.remove(pending.removeFirst())
        }
        pending.append(id)
        pendingSet.insert(id)
    }

    mutating func noteInstalled(id: UUID) {
        guard pendingSet.remove(id) != nil else { return }
        pending.removeAll { $0 == id }
    }

    mutating func forget(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        pending.removeAll { ids.contains($0) }
        pendingSet.subtract(ids)
    }

    mutating func drain(maxCount: Int) -> [UUID] {
        let count = min(max(maxCount, 0), pending.count)
        let drained = Array(pending.prefix(count))
        pending.removeFirst(count)
        for id in drained {
            pendingSet.remove(id)
        }
        return drained
    }
}

// MARK: - Generic Streamed Texture Upload Driver

/// Owns `SharedRenderResourcePool`, `TextureUploadFrameCoordinator`, and the
/// resident GPU texture dictionary for a world render engine. Parameterizes
/// texture creation, cap eviction, previous-texture replacement, and installation
/// so Filament and Metal preserve exact runtime behavior without duplicating
/// streaming, overflow-safe byte estimation, or frame-budget admission.
final class WorldTextureUploadDriver<GpuTexture> {
    let resourcePool: SharedRenderResourcePool
    let uploadCoordinator: TextureUploadFrameCoordinator
    let maxResidentGpuTextures: Int
    let maxGpuTextureUploadsPerFrame: Int
    var compressionProfile: TextureCompressionProfile = .uncompressed
    var blockCompressor: TextureBlockCompressor?
    private(set) var gpuTextures: [UUID: GpuTexture] = [:]
    /// GPU residency accounting (session 1834, engine
    /// adoption of the cycle-968/969 flush-gated eviction):
    /// installs feed `noteUpload`, resident resolves feed
    /// `markUsed`, and every other removal path keeps the
    /// accounting in sync. Session 1835: the Filament
    /// engine drives `beginResidencyFrame` per display-link
    /// tick, so `usedThisFrame` means resolved/uploaded
    /// this frame and the budget rule can actually evict
    /// (before that it only grew and nothing was ever
    /// evictable). `evictUnusedTextures` is still NOT
    /// called per frame: resolves happen at material-apply
    /// / rebuild time, not per-frame bind, so unused-this-
    /// frame would white-out bound textures. Mirror cycle
    /// 971 wired it as the iOS memory-pressure trigger:
    /// the Filament engine observes
    /// `UIApplication.didReceiveMemoryWarningNotification`
    /// and evicts unused resident textures through the
    /// flush gate, rebinding evicted ids to white.
    /// Session 1836 gave the Metal renderer the same
    /// frame + memory-warning wiring with Metal
    /// parameters (ARC-retained `MTLTexture`, so the
    /// flush gate is trivially satisfied and eviction
    /// just drops the driver's reference).
    let residency = GpuTextureStore()

    init(
        maxTexturePoolBytes: Int64 = WorldRenderSceneDefaults.maxTexturePoolBytes,
        maxResidentGpuTextures: Int = WorldRenderSceneDefaults.maxResidentGpuTextures,
        maxGpuTextureUploadsPerFrame: Int = WorldRenderSceneDefaults.maxGpuTextureUploadsPerFrame,
        uploadCoordinator: TextureUploadFrameCoordinator = TextureUploadFrameCoordinator(),
        compressionProfile: TextureCompressionProfile = .uncompressed,
        blockCompressor: TextureBlockCompressor? = nil
    ) {
        self.resourcePool = SharedRenderResourcePool(maxTexturePoolBytes: maxTexturePoolBytes)
        self.uploadCoordinator = uploadCoordinator
        self.maxResidentGpuTextures = max(maxResidentGpuTextures, 1)
        self.maxGpuTextureUploadsPerFrame = max(maxGpuTextureUploadsPerFrame, 1)
        self.compressionProfile = compressionProfile
        self.blockCompressor = blockCompressor
    }

    var isSceneActive: Bool {
        get { uploadCoordinator.budget.isSceneActive }
        set { uploadCoordinator.budget.isSceneActive = newValue }
    }

    /// Overflow-safe RGBA8 byte estimate (`width * height * 4`), clamping to `Int64.max`.
    static func estimateRgbaBytes(width: Int, height: Int) -> Int64 {
        guard width > 0, height > 0 else { return 0 }
        let pixels = Int64(width).multipliedReportingOverflow(by: Int64(height))
        let byteProduct = pixels.partialValue.multipliedReportingOverflow(by: 4)
        return (pixels.overflow || byteProduct.overflow) ? .max : byteProduct.partialValue
    }

    /// Attempts validated block compression for a decoded texture entry using
    /// `compressionProfile` and `blockCompressor`, falling back cleanly to
    /// uncompressed RGBA8 whenever compression is disabled or validation fails.
    func prepareCompressedUpload(
        entry: SharedTextureEntry,
        rgbaTopDown: Data
    ) -> (format: TexturePixelFormat, levels: [Data], gpuBytes: Int64) {
        let targetFormat = compressionProfile.formatFor(hasAlpha: entry.data.hasAlpha)
        if targetFormat.isCompressed,
           let compressor = blockCompressor,
           let compressedLevels = TextureBlockCompression.compressValidated(
               compressor,
               rgbaTopDown: Array(rgbaTopDown),
               width: entry.data.width,
               height: entry.data.height,
               format: targetFormat
           ) {
            return (
                format: targetFormat,
                levels: compressedLevels.map { Data($0) },
                gpuBytes: TextureCompressionBytes.gpuBytes(
                    width: entry.data.width,
                    height: entry.data.height,
                    format: targetFormat
                )
            )
        }
        return (
            format: .rgba8,
            levels: [rgbaTopDown],
            gpuBytes: TextureCompressionBytes.gpuBytes(
                width: entry.data.width,
                height: entry.data.height,
                format: .rgba8
            )
        )
    }

    /// Disk-cache key for compressed mip pyramids governed by
    /// `CompressedTextureCacheCodec` and `TextureCompressionProfile`.
    func compressedCacheKey(textureId: UUID) -> String {
        let versionTag = CompressedTextureCacheCodec.cacheVersionTag
        let suffix = compressionProfile.cacheKeySuffix
        return "\(textureId.uuidString.lowercased())_\(versionTag)_\(suffix)"
    }

    /// Validates a serialized compressed texture payload before decoding and
    /// verifies its level-0 byte size via `TexturePixelFormat.mipLevelBytes`.
    static func decodeValidatedCompressedCache(_ bytes: [UInt8]) -> CompressedTextureData? {
        guard bytes.count >= CompressedTextureCacheCodec.headerBytes else { return nil }
        guard let wireFormat = TexturePixelFormat.fromWireId(bytes[6]),
              wireFormat.isCompressed
        else {
            return nil
        }
        guard let decoded = CompressedTextureCacheCodec.decode(bytes),
              decoded.levels.count <= CompressedTextureCacheCodec.maxLevels,
              let level0 = decoded.levels.first,
              Int64(level0.count) == decoded.pixelFormat.mipLevelBytes(
                  width: decoded.width, height: decoded.height
              )
        else {
            return nil
        }
        return decoded
    }

    /// Returns a resident GPU texture immediately if present, otherwise enqueues
    /// an async stream request via `resourcePool.textureStreamer`.
    func resolveTexture(
        id: UUID?,
        fetcher: TextureFetchSource?,
        priorityTier: Int,
        distanceSq: Float,
        targetMaxDimension: Int
    ) -> GpuTexture? {
        guard let id else { return nil }
        if let existing = gpuTextures[id] {
            residency.markUsed(id: id)
            return existing
        }
        if let fetcher {
            _ = resourcePool.textureStreamer.requestStreamAsync(
                fetcher: fetcher,
                id: id,
                priorityTier: priorityTier,
                distanceSq: distanceSq,
                targetMaxDimension: targetMaxDimension,
                prepareTopDownSlab: true,
                enqueueGpuUploadIfPooled: true
            )
        }
        return nil
    }

    /// Pumps async texture streams and drains ready textures within the current
    /// frame's upload budget (`TextureUploadFrameCoordinator`).
    func pumpAndUpload(
        fetcher: TextureFetchSource?,
        canContinue: @escaping () -> Bool,
        consumeImmediately: Bool = true,
        createTexture: @escaping (_ width: Int, _ height: Int, _ rgba: Data) -> GpuTexture?,
        onEvictAll: ((_ evicted: [UUID: GpuTexture]) -> Void)? = nil,
        onReplacePrevious: ((_ id: UUID, _ previous: GpuTexture) -> Void)? = nil,
        onInstalled: ((_ id: UUID, _ texture: GpuTexture) -> Void)? = nil,
        onResidencyEvict: ((_ id: UUID, _ texture: GpuTexture) -> Void)? = nil,
        flushAndWait: (() -> Bool)? = nil
    ) {
        pumpAndUploadWithEntry(
            fetcher: fetcher,
            canContinue: canContinue,
            consumeImmediately: consumeImmediately,
            createTexture: { _, entry, rgba in
                createTexture(entry.data.width, entry.data.height, rgba)
            },
            onEvictAll: onEvictAll,
            onReplacePrevious: onReplacePrevious,
            onInstalled: onInstalled,
            onResidencyEvict: onResidencyEvict,
            flushAndWait: flushAndWait
        )
    }

    /// Variant of `pumpAndUpload` that passes the full queue request and pooled
    /// texture entry to `createTexture` (used by `FilamentWorldRenderEngine` for
    /// format-aware compressed uploads and completion-callback CPU eviction).
    func pumpAndUploadWithEntry(
        fetcher: TextureFetchSource?,
        canContinue: @escaping () -> Bool,
        consumeImmediately: Bool = true,
        createTexture: @escaping (
            _ req: PriorityTextureLoadQueue.Request,
            _ entry: SharedTextureEntry,
            _ rgba: Data
        ) -> GpuTexture?,
        onEvictAll: ((_ evicted: [UUID: GpuTexture]) -> Void)? = nil,
        onReplacePrevious: ((_ id: UUID, _ previous: GpuTexture) -> Void)? = nil,
        onInstalled: ((_ id: UUID, _ texture: GpuTexture) -> Void)? = nil,
        onResidencyEvict: ((_ id: UUID, _ texture: GpuTexture) -> Void)? = nil,
        flushAndWait: (() -> Bool)? = nil
    ) {
        guard canContinue(), let fetcher else { return }
        uploadCoordinator.beginFrameBudget()
        _ = resourcePool.textureStreamer.pumpAsyncStreams(fetcher: fetcher)
        _ = resourcePool.textureStreamer.drainReadyForGpu(
            maxItems: maxGpuTextureUploadsPerFrame,
            shouldContinue: canContinue,
            consumer: { [weak self] req, entry in
                guard let self, canContinue() else { return false }
                let width = entry.data.width
                let height = entry.data.height
                guard width > 0, height > 0 else { return true }
                guard let rgba = entry.metalTopDownLevel0 ?? entry.data.levels.first,
                      rgba.count >= width * height * 4 else {
                    return true
                }

                let estimatedBytes = Self.estimateRgbaBytes(width: width, height: height)
                guard self.uploadCoordinator
                    .canAcceptForegroundUpload(estimatedBytes: estimatedBytes) else {
                    self.uploadCoordinator.budget.markDeferred()
                    self.resourcePool.textureStreamer.requeueReadyForGpu(req)
                    return false
                }

                // Flush-gated residency admission (session
                // 1835, Android PR #3702 at the destroy
                // site): budget/count-cap evictions destroy
                // resident textures, so they must not run
                // until Filament has flushed past in-flight
                // frames. A flush timeout defers this upload
                // (requeued, drain stops) with accounting
                // untouched; no victims means no flush.
                let incomingBytes = TextureEviction.gpuBytes(
                    levelSizes: entry.data.levels.map { $0.count }
                )
                guard self.prepareResidencyAdmission(
                    incomingBytes: incomingBytes,
                    flushAndWait: flushAndWait,
                    destroy: onResidencyEvict
                ) != nil else {
                    self.resourcePool.textureStreamer
                        .requeueReadyForGpu(req)
                    return false
                }

                guard let tex = createTexture(req, entry, rgba) else {
                    return true
                }

                if self.gpuTextures.count >= self.maxResidentGpuTextures {
                    onEvictAll?(self.gpuTextures)
                    self.gpuTextures.removeAll(keepingCapacity: true)
                    self.residency.clear()
                }
                if let previous = self.gpuTextures.removeValue(forKey: req.id) {
                    onReplacePrevious?(req.id, previous)
                }
                self.gpuTextures[req.id] = tex
                // Budget-rule residency eviction: ids the store
                // evicted to admit this upload leave the resident
                // dictionary here and reach the caller's destroy
                // (rebind first) via `onResidencyEvict`. Callers
                // that pass no closure (Metal) simply drop the
                // handle, which ARC releases.
                let residencyEvicted = self.residency.noteUpload(
                    id: req.id,
                    levelSizes: entry.data.levels.map { $0.count }
                )
                for evictedId in residencyEvicted where evictedId != req.id {
                    if let evictedTex = self.gpuTextures.removeValue(forKey: evictedId) {
                        onResidencyEvict?(evictedId, evictedTex)
                    }
                }
                onInstalled?(req.id, tex)
                self.uploadCoordinator.budget.recordUpload(estimatedBytes: estimatedBytes)
                if consumeImmediately,
                   canContinue(),
                   UploadedCpuEvictionPolicy.shouldConsumeTexture(
                       isPreviewMip: entry.data.isPreviewMip
                   ) {
                    _ = self.resourcePool.consumeAfterGpuUpload(id: req.id)
                }
                return true
            }
        )
    }

    /// Evict only the specified texture UUIDs from resident GPU textures and the
    /// backing `SharedRenderResourcePool`, invoking `destroy` for each evicted GPU handle.
    @discardableResult
    func evictTextures(
        _ ids: Set<UUID>,
        destroy: ((_ id: UUID, _ texture: GpuTexture) -> Void)? = nil
    ) -> Set<UUID> {
        guard !ids.isEmpty else { return [] }
        var evicted = Set<UUID>()
        for id in ids {
            residency.remove(id: id)
            if let removed = gpuTextures.removeValue(forKey: id) {
                destroy?(id, removed)
                evicted.insert(id)
            }
        }
        let poolEvicted = resourcePool.evictTextures(ids)
        return evicted.union(poolEvicted)
    }

    /// Evict all synthetic local textures from resident GPU textures and the backing pool.
    @discardableResult
    func evictLocalTextures(
        destroy: ((_ id: UUID, _ texture: GpuTexture) -> Void)? = nil
    ) -> Set<UUID> {
        let localGpuIds = Set(gpuTextures.keys.filter { LocalTextureRegistry.isLocalTextureId($0) })
        let evictedGpu = evictTextures(localGpuIds, destroy: destroy)
        let evictedPool = resourcePool.evictLocalTextures()
        return evictedGpu.union(evictedPool)
    }

    /// Flush-gated admission for an incoming upload
    /// (session 1835): evicts budget-rule victims (oldest
    /// first, never used this frame) and destroys them via
    /// `destroy`, but only after `flushAndWait` succeeds
    /// when the caller supplies one; the count-cap
    /// evict-all the pump performs next is covered by the
    /// same flush. Returns the evicted ids, or `nil` when
    /// a flush timeout defers admission (nothing evicted,
    /// accounting preserved — the caller requeues the
    /// upload and retries next frame). Within budget and
    /// under the count cap, no flush is performed. A nil
    /// `flushAndWait` keeps the ungated behaviour for
    /// callers with no in-flight-frame hazard (Metal/ARC).
    @discardableResult
    func prepareResidencyAdmission(
        incomingBytes: Int64,
        flushAndWait: (() -> Bool)?,
        destroy: ((_ id: UUID, _ texture: GpuTexture) -> Void)? = nil
    ) -> [UUID]? {
        let residentCount = max(gpuTextures.count,
                                residency.textureCount)
        let countCapHit = residentCount >= maxResidentGpuTextures
        let evicted: [UUID]
        if let flushAndWait {
            if countCapHit,
               residency.textureBytesUsed + incomingBytes
               <= residency.budgetBytes {
                // Count-cap evict-all alone still destroys
                // resident textures: same flush gate.
                guard flushAndWait() else { return nil }
                evicted = []
            } else if let gated = residency.evictForAdmission(
                incomingBytes: incomingBytes,
                flushAndWait: flushAndWait
            ) {
                evicted = gated
            } else {
                return nil
            }
        } else {
            evicted = residency.evictFor(incomingBytes: incomingBytes)
        }
        for id in evicted {
            if let removed = gpuTextures.removeValue(forKey: id) {
                destroy?(id, removed)
            }
        }
        return evicted
    }

    /// Start a residency frame: clears the used-this-frame
    /// set so `evictUnusedTextures` can tell bound textures
    /// from idle ones. The engine frame loop is the caller
    /// (wiring owed; see `residency`).
    func beginResidencyFrame() {
        residency.beginFrame()
    }

    /// Flush-gated unused-texture eviction (cycles 968/969
    /// contract at the driver that owns the resident
    /// dictionary): destroys every resident texture not
    /// resolved this frame, oldest-used first, only after
    /// `flushAndWait` succeeds; a flush timeout destroys
    /// nothing and preserves accounting for a next-frame
    /// retry; no victims means no flush. The CPU pool entry
    /// stays, so a re-resolve re-uploads without a refetch.
    @discardableResult
    func evictUnusedTextures(
        flushAndWait: () -> Bool,
        destroy: ((_ id: UUID, _ texture: GpuTexture) -> Void)? = nil
    ) -> [UUID] {
        let evicted = residency.evictAllUnusedThisFrame(
            flushAndWait: flushAndWait
        )
        for id in evicted {
            if let removed = gpuTextures.removeValue(forKey: id) {
                destroy?(id, removed)
            }
        }
        return evicted
    }

    /// Destroys resident GPU textures and clears the texture resource pool.
    func tearDown(destroy: ((GpuTexture) -> Void)? = nil) {
        if let destroy {
            for tex in gpuTextures.values {
                destroy(tex)
            }
        }
        gpuTextures.removeAll()
        residency.clear()
        resourcePool.clear()
    }
}

// MARK: - Avatar Rig Model Matrix Math

extension WorldCameraMath {
    /// Ground-anchored base position for an articulated avatar rig
    /// (`position.z - scale.z * 0.5`).
    static func avatarRigBasePosition(for prim: WorldRenderPrim) -> SIMD3<Float> {
        SIMD3<Float>(
            prim.position.x,
            prim.position.y,
            prim.position.z - (prim.scale.z * 0.5)
        )
    }

    /// Builds the model matrix for a classic articulated avatar rig, applying
    /// `PoseRiggedUnifyPolicy.fallbackPoseScaleZ` unless `useUnscaledSelfPreview`
    /// is active (in which case the self-avatar shape preview geometry is
    /// already built at target proportions).
    static func avatarRigModelMatrix(
        for prim: WorldRenderPrim,
        fallbackScaleZ: Float? = nil,
        isAnimesh: Bool? = nil,
        useUnscaledSelfPreview: Bool = false
    ) -> simd_float4x4 {
        let scaleFactor: Float = useUnscaledSelfPreview
            ? 1.0
            : PoseRiggedUnifyPolicy.fallbackPoseScaleZ(
                isAnimesh: isAnimesh ?? prim.isAnimesh,
                scaleZ: max(fallbackScaleZ ?? prim.scale.z, 0.5)
            ) / 1.8
        let rigBasePos = avatarRigBasePosition(for: prim)
        return modelMatrix(
            position: rigBasePos,
            rotation: prim.rotation,
            scale: SIMD3<Float>(scaleFactor, scaleFactor, scaleFactor)
        )
    }
}

// MARK: - Deferred Drain & App Lifecycle Observer Helper

/// Presets preserving each render backend's macOS AppKit lifecycle observer set.
enum WorldRenderAppKitObserverPreset {
    /// Pause on `didHide`; resume on `didUnhide` and `didBecomeActive` (Filament).
    case hideUnhideAndActive
    /// Pause on `willResignActive` and `didHide`; resume on `didBecomeActive` (Metal).
    case resignHideAndActive
}

/// Manages deferred swapchain drain scheduling/cancellation and foreground/background
/// `NotificationCenter` observers for a world render engine.
final class WorldRenderLifecycleHelper {
    private let notificationCenter: NotificationCenter
    private let drainQueue: DispatchQueue
    private var deferredDrainWorkItem: DispatchWorkItem?
    private var lifecycleObservers: [NSObjectProtocol] = []

    init(
        notificationCenter: NotificationCenter = .default,
        drainQueue: DispatchQueue = .main
    ) {
        self.notificationCenter = notificationCenter
        self.drainQueue = drainQueue
    }

    deinit {
        cancelDeferredSwapChainDrain()
        removeObservers()
    }

    var activeObserverCount: Int { lifecycleObservers.count }
    var hasPendingDeferredDrain: Bool { deferredDrainWorkItem != nil }

    func scheduleDeferredSwapChainDrain(
        delayMs: Int64,
        action: @escaping () -> Void
    ) {
        deferredDrainWorkItem?.cancel()
        let item = DispatchWorkItem(block: action)
        deferredDrainWorkItem = item
        drainQueue.asyncAfter(
            deadline: .now() + .milliseconds(Int(delayMs)),
            execute: item
        )
    }

    func cancelDeferredSwapChainDrain() {
        deferredDrainWorkItem?.cancel()
        deferredDrainWorkItem = nil
    }

    /// Installs platform-appropriate UIKit or AppKit lifecycle observers.
    func installObservers(
        appKitPreset: WorldRenderAppKitObserverPreset,
        notificationQueue: OperationQueue? = .main,
        onPause: @escaping () -> Void,
        onResume: @escaping () -> Void
    ) {
        #if canImport(UIKit)
            installObservers(
                pauseNotifications: [
                    UIApplication.willResignActiveNotification,
                    UIApplication.didEnterBackgroundNotification,
                ],
                resumeNotifications: [
                    UIApplication.didBecomeActiveNotification,
                ],
                notificationQueue: notificationQueue,
                onPause: onPause,
                onResume: onResume
            )
        #elseif canImport(AppKit)
            switch appKitPreset {
            case .hideUnhideAndActive:
                installObservers(
                    pauseNotifications: [
                        NSApplication.didHideNotification,
                    ],
                    resumeNotifications: [
                        NSApplication.didUnhideNotification,
                        NSApplication.didBecomeActiveNotification,
                    ],
                    notificationQueue: notificationQueue,
                    onPause: onPause,
                    onResume: onResume
                )
            case .resignHideAndActive:
                installObservers(
                    pauseNotifications: [
                        NSApplication.willResignActiveNotification,
                        NSApplication.didHideNotification,
                    ],
                    resumeNotifications: [
                        NSApplication.didBecomeActiveNotification,
                    ],
                    notificationQueue: notificationQueue,
                    onPause: onPause,
                    onResume: onResume
                )
            }
        #else
            _ = appKitPreset
            _ = notificationQueue
            _ = onPause
            _ = onResume
        #endif
    }

    /// Installs observers for explicit pause and resume notification names.
    func installObservers(
        pauseNotifications: [Notification.Name],
        resumeNotifications: [Notification.Name],
        notificationQueue: OperationQueue? = .main,
        onPause: @escaping () -> Void,
        onResume: @escaping () -> Void
    ) {
        removeObservers()
        var observers: [NSObjectProtocol] = []
        observers.reserveCapacity(pauseNotifications.count + resumeNotifications.count)
        for name in pauseNotifications {
            observers.append(
                notificationCenter.addObserver(
                    forName: name,
                    object: nil,
                    queue: notificationQueue
                ) { _ in
                    onPause()
                }
            )
        }
        for name in resumeNotifications {
            observers.append(
                notificationCenter.addObserver(
                    forName: name,
                    object: nil,
                    queue: notificationQueue
                ) { _ in
                    onResume()
                }
            )
        }
        lifecycleObservers = observers
    }

    func removeObservers() {
        for obs in lifecycleObservers {
            notificationCenter.removeObserver(obs)
        }
        lifecycleObservers = []
    }
}

// MARK: - Scaled-Scene Metal Target Coordinator (`ScaledSceneMetalTargetPolicy`)

/// Coordinates dynamic render-scale resolution, governor-scaled draw distance,
/// and offscreen allocation/composite decisions shared by both world renderers.
final class WorldScaledSceneCoordinator {
    private let controller = ScaledSceneMetalTargetPolicy.Controller()
    private(set) var lastPlan = ScaledSceneMetalTargetPolicy.AllocationPlan(
        allocateSceneTarget: false,
        allocateBloomTargets: false,
        allocateDofTargets: false,
        allocateDepthTexture: false,
        scene: nil,
        half: nil,
        failureReason: nil
    )
    private(set) var lastCompositePath: ScaledSceneMetalTargetPolicy.CompositePath = .directNative
    private(set) var appliedScalePercent: Int = 100

    var activeScale: Float { controller.activeScale }

    func reset() {
        controller.reset()
        lastCompositePath = .directNative
        appliedScalePercent = 100
    }

    func effectiveDrawDistanceMeters(
        userMeters: Float,
        thermal: ScaledSceneMetalTargetPolicy.ThermalPressure,
        gpuOverloaded: Bool
    ) -> Float {
        let caps = ScaledSceneMetalTargetPolicy.governorCaps(
            thermal: thermal,
            gpuOverloaded: gpuOverloaded
        )
        let scale = caps?.drawDistanceScale ?? 1.0
        return ScaledSceneMetalTargetPolicy.effectiveDrawDistanceMeters(
            userMeters: userMeters,
            drawDistanceScale: scale
        )
    }

    @discardableResult
    func updateFrame(
        nativeWidth: Int,
        nativeHeight: Int,
        maxDimension: Int,
        dynamicResolutionEnabled: Bool,
        thermal: ScaledSceneMetalTargetPolicy.ThermalPressure,
        gpuOverloaded: Bool,
        emaFrameTimeMs: Float,
        targetFrameTimeMs: Float,
        nowNanos: Int64,
        sceneActive: Bool,
        wantBloom: Bool = false,
        wantDofDepth: Bool = false
    ) -> ScaledSceneMetalTargetPolicy.AllocationPlan {
        let caps = ScaledSceneMetalTargetPolicy.governorCaps(
            thermal: thermal,
            gpuOverloaded: gpuOverloaded
        )
        let maxScale = caps?.maxRenderScale ?? ScaledSceneMetalTargetPolicy.maximumScale
        let profile = ScaledSceneMetalTargetPolicy.Profile(
            enabled: dynamicResolutionEnabled,
            minScale: ScaledSceneMetalTargetPolicy.minimumScale,
            maxScale: maxScale
        )
        let capability = ScaledSceneMetalTargetPolicy.capability(
            metalTargetSupported: maxDimension >= ScaledSceneMetalTargetPolicy.minimumTargetDimension,
            targetBroken: false
        )
        let activeScale = controller.update(
            profile: profile,
            metalTargetSupported: capability.dynamicResolutionEnabled,
            targetBroken: false,
            emaFrameTimeMs: emaFrameTimeMs,
            targetFrameTimeMs: targetFrameTimeMs,
            nowNanos: nowNanos,
            sceneActive: sceneActive
        )
        let scaledDims = ScaledSceneMetalTargetPolicy.scaledDimensions(
            nativeWidth: nativeWidth,
            nativeHeight: nativeHeight,
            scale: activeScale,
            maxDimension: maxDimension
        )
        let wantOffscreen = activeScale < 0.999 || wantBloom || wantDofDepth
        let plan = ScaledSceneMetalTargetPolicy.allocationPlan(
            metalTargetSupported: capability.dynamicResolutionEnabled,
            targetBroken: false,
            scene: scaledDims,
            wantOffscreenScene: wantOffscreen,
            wantBloom: wantBloom,
            wantDofDepth: wantDofDepth,
            colorFormat: .bgra8Unorm,
            depthFormat: .depth32Float,
            depthSampleable: true
        )
        lastPlan = plan
        lastCompositePath = ScaledSceneMetalTargetPolicy.compositePath(
            plan: plan,
            postProcessingActive: wantBloom || wantDofDepth,
            sceneActive: sceneActive
        )
        appliedScalePercent = ScaledSceneMetalTargetPolicy.appliedRenderScalePercent(
            appliedScale: activeScale,
            offscreenAllocated: plan.allocateSceneTarget
        )
        return plan
    }

    func memoryWarningAction() -> ScaledSceneMetalTargetPolicy.MemoryWarningAction {
        ScaledSceneMetalTargetPolicy.memoryWarningAction(plan: lastPlan)
    }
}

// MARK: - Scene Residual Pick & Skinning Guard (`RendererSceneResidualPolicy`)

/// Shared helpers wiring `RendererSceneResidualPolicy` contracts for pick
/// generation gating, HUD scale clamping, and rigged/avatar half-extents.
enum WorldScenePickResidualHelper {
    static func pickAccepted(destroyed: Bool, generationMatches: Bool) -> Bool {
        RendererPickD448.pickResultAccepted(
            destroyed: destroyed,
            generationMatches: generationMatches
        )
    }

    static func clampedHudScale(_ scale: SIMD3<Float>) -> SIMD3<Float> {
        let clamped = HudPickD448.clampedScale(Vec3D448(scale.x, scale.y, scale.z))
        return SIMD3<Float>(clamped.x, clamped.y, clamped.z)
    }

    static func pickHalfExtents(for prim: WorldRenderPrim) -> SIMD3<Float> {
        let rigged = WorldPickerD448.isRigged(
            isAvatar: prim.isAvatar,
            providerSaysRigged: prim.hasSkin
        )
        let extents = WorldPickerD448.halfExtents(
            isAvatar: prim.isAvatar,
            isRigged: rigged,
            scale: Vec3D448(prim.scale.x, prim.scale.y, prim.scale.z),
            shearX: prim.primParams.shearX,
            shearY: prim.primParams.shearY,
            radiusOffset: prim.primParams.radiusOffset
        )
        return SIMD3<Float>(extents.x, extents.y, extents.z)
    }
}
