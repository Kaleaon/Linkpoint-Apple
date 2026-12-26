// Linkpoint for iOS — shared render-resource pool (mirror cycle 185).
//
// The Swift mirror of Android trunk `SharedRenderResourcePool.kt`
// (commit c6c98df0, ancestor of remote head 12562dbd) — the pipeline
// remainder after cycle 181 mirrored the aurora/god-rays half.
// Also mirrors the `TextureData` / `TextureEviction` additions from
// the same commit (J2K distance target, GPU mip-pyramid bytes,
// RGB565 packing).
//
// Session-scoped, thread-safe, byte-bounded LRU pool of decoded
// textures, tessellated/mirrored CPU geometry, and pre-packed
// per-backend vertex/index buffer slabs.
//
// iOS parameters (translation, never an Android copy):
// - Android pools across TWO backends (Filament + OpenGL ES) so a
//   backend swap rebuilds from RAM. iOS has ONE renderer — Filament
//   on Metal — so there is exactly one packed slab type,
//   `PackedMetalMeshFace`, and no GLES packed type. The pool still
//   matters on iOS: it keeps decoded textures and tessellated
//   geometry hot across scene rebuilds, disconnects, and the
//   adaptive governor's budget steps, without re-decoding J2K or
//   re-tessellating prims.
// - `PooledTextureData` is the decoded-texture carrier (Android
//   `TextureData`: width/height/levels/isPreviewMip/
//   targetMaxDimension). iOS has no decoded-texture type yet —
//   `TextureEntry` is per-face appearance, not pixels — so this
//   file defines the carrier the Metal uploader will consume.
//   `metalTopDownLevel0` is the row-flipped level-0 slab (Android
//   `filamentTopDownLevel0`, renamed: Metal uploads top-row-first
//   too). `Data` is copy-on-write, so "duplicate before upload"
//   is free — `duplicateMetalTopDownLevel0()` returns an
//   independent value with no cursor to share.
// - `SharedGeometryKey.Prim` holds the iOS `PrimParams`
//   (Equatable, not Hashable); the key hashes its fields manually.
//   `MeshFace` is the existing trunk mirror in
//   `MeshAssetDiagnostics.swift`.
// - Android's `NativeBufferPool` staging/scratch slabs have no iOS
//   equivalent: Metal staging goes through `MTLBuffer` allocation
//   at upload time (renderer leg). `trimMemory` therefore drops the
//   top-down duplicates and halves budgets, mirroring Android's
//   non-aggressive path minus the slab clears — the pool never
//   pretends to own Metal buffers it does not.
// - Threading: one `NSLock` per section (textures / geometry),
//   mirroring Android's two locks. The streamer (see
//   `SharedTextureStreamer.swift`) holds the pool `unowned` — the
//   pool owns the streamer, so the pool always outlives it.
// - Normal transforms: packed Metal faces carry tangent data built
//   with `GeometryNormals.transformNormal` (inverse transpose, +Z
//   fallback) — never a plain model-matrix multiply. The queued
//   7c1b7849 `transformedLength` rule (1e-5 zero-length guard) is
//   recorded in docs/MIRROR-CYCLE-185.md, not ported here.
//
// HONEST LINES:
// - No Xcode compile on this VM — Apple proof pending. Verified by
//   `vectors.py` swift_balance only, plus the XCTest goldens in
//   `AdaptiveOptimizationPipelineTests` (preview/full promotion,
//   no-downgrade, LRU eviction, trim — same numbers as Android's
//   `SharedRenderResourcePoolTest`).
// - Nothing consumes this pool yet: the Metal world view (O116.5)
//   and the Metal texture uploader are the follow-ups that call
//   `putTexture` / `getOrPutFaces` / `attachMetalPacked`.

import Foundation

// MARK: - Decoded texture carrier (Android TextureData)

/// One decoded texture (Android `TextureData`). `levels[0]` is the
/// full-resolution RGBA8 base level; further levels are the CPU mip
/// chain when the decoder built one. `isPreviewMip` marks a
/// low-resolution placeholder that a full decode later replaces.
struct PooledTextureData: Equatable {
    let width: Int
    let height: Int
    let hasAlpha: Bool
    let levels: [Data]
    var isPreviewMip: Bool
    var targetMaxDimension: Int
    var pixelFormat: TexturePixelFormat
    /// Android `TextureData.isFullyTransparent`: every
    /// alpha byte zero (only meaningful with hasAlpha).
    /// Defaults false so existing producers that never
    /// scanned pixels keep their previous verdict;
    /// local RGBA registration computes it (s2025).
    var isFullyTransparent: Bool

    init(
        width: Int,
        height: Int,
        hasAlpha: Bool,
        levels: [Data],
        isPreviewMip: Bool,
        targetMaxDimension: Int,
        pixelFormat: TexturePixelFormat = .rgba8,
        isFullyTransparent: Bool = false
    ) {
        self.width = width
        self.height = height
        self.hasAlpha = hasAlpha
        self.levels = levels
        self.isPreviewMip = isPreviewMip
        self.targetMaxDimension = targetMaxDimension
        self.pixelFormat = pixelFormat
        self.isFullyTransparent = isFullyTransparent
    }

    /// Expected GPU mip levels for the larger side
    /// (log2(max(w, h)) + 1, at least 1).
    func expectedGpuMipLevels() -> Int {
        TextureCompressionBytes.mipLevelCount(width: width, height: height)
    }

    /// GPU bytes of an uploaded texture (format-aware mip pyramid via
    /// `TextureCompressionBytes.gpuBytes`, or the sum of CPU levels when
    /// a multi-level chain is already materialized).
    func gpuBytes() -> Int64 {
        if levels.count > 1 || (width <= 1 && height <= 1) {
            return levels.reduce(0) { $0 + Int64($1.count) }
        }
        return TextureCompressionBytes.gpuBytes(
            width: width, height: height, format: pixelFormat
        )
    }
}

/// J2K distance target-dimension policy (Android
/// `J2kHeader.recommendedTargetDimension`, verbatim).
enum TextureDistancePolicy {
    static let minPreloadMipDimension = 32
    static let defaultPreloadMipDimension = 64
    static let avatarPreloadMipDimension = 128

    /// Lumiya-inspired screen-coverage & distance-based J2K decode
    /// dimension target. Large distant objects or close objects
    /// decode full `maxDimension`; small distant scenery steps down
    /// by wavelet power-of-two levels (especially when
    /// `discardBoost` > 0 under GPU load).
    static func recommendedTargetDimension(
        distanceMeters: Float,
        boundingRadiusMeters: Float = 1.5,
        maxDimension: Int = 512,
        discardBoost: Int = 0,
        isAvatarOrAttachment: Bool = false
    ) -> Int {
        let safeMax = max(maxDimension, minPreloadMipDimension)
        let safeDist: Float =
            distanceMeters.isFinite && distanceMeters >= 0
                ? distanceMeters : 0
        if isAvatarOrAttachment && safeDist <= 28 { return safeMax }
        let safeRadius = max(boundingRadiusMeters, 0.25)
        // Apparent angular ratio: radius / distance. Close or huge
        // objects get full resolution.
        let angular = safeRadius / max(safeDist, 1)
        var shift: Int
        if safeDist <= 14 || angular >= 0.30 {
            shift = 0
        } else if safeDist <= 38 || angular >= 0.10 {
            shift = 1
        } else if safeDist <= 85 || angular >= 0.04 {
            shift = 2
        } else {
            shift = 3
        }
        if safeDist > 16 && discardBoost > 0 {
            shift += min(max(discardBoost, 0), 2)
        }
        let stepped = safeMax >> shift
        return min(max(stepped, minPreloadMipDimension), safeMax)
    }
}

/// Pixel packing helpers (Android `TextureOps`).
enum TexturePixelPacking {
    /// Pack RGBA8 bytes to little-endian RGB565 (5 red, 6 green,
    /// 5 blue). Goldens: red 0xF800, green 0x07E0, blue 0x001F,
    /// white 0xFFFF.
    static func packRgb565(rgba: [UInt8]) -> [UInt8] {
        let pixelCount = rgba.count / 4
        var out: [UInt8] = []
        out.reserveCapacity(pixelCount * 2)
        for i in 0 ..< pixelCount {
            let r = UInt16(rgba[i * 4]) >> 3
            let g = UInt16(rgba[i * 4 + 1]) >> 2
            let b = UInt16(rgba[i * 4 + 2]) >> 3
            let packed: UInt16 = (r << 11) | (g << 5) | b
            out.append(UInt8(packed & 0xFF))
            out.append(UInt8((packed >> 8) & 0xFF))
        }
        return out
    }

    /// Build a top-row-first RGBA8 level-0 slab from a bottom-up
    /// decoded texture (Android
    /// `SharedTextureStreamer.createFilamentTopDownLevel0Buffer`).
    /// Returns the input unchanged when the size does not match a
    /// full `width * height * 4` image or the height is 1.
    static func topDownLevel0(
        rgba: Data, width: Int, height: Int
    ) -> Data {
        guard UploadedCpuEvictionPolicy.shouldFlipRows(
            width: width, height: height, level0Bytes: rgba.count
        ) else {
            return rgba
        }
        return Data(
            UploadedCpuEvictionPolicy.flippedRows(
                Array(rgba), width: width, height: height
            )
        )
    }
}

// MARK: - Pool entries

/// Pooled decoded texture entry.
final class SharedTextureEntry {
    let id: UUID
    let data: PooledTextureData
    let dataBytes: Int64
    var metalTopDownLevel0: Data?

    var totalBytes: Int64 {
        dataBytes + Int64(metalTopDownLevel0?.count ?? 0)
    }

    init(
        id: UUID, data: PooledTextureData, dataBytes: Int64,
        metalTopDownLevel0: Data? = nil
    ) {
        self.id = id
        self.data = data
        self.dataBytes = dataBytes
        self.metalTopDownLevel0 = metalTopDownLevel0
    }

    /// An independent copy of the cached Metal top-down level-0
    /// slab, if present (`Data` is copy-on-write — no shared
    /// cursor, unlike Android's `ByteBuffer.duplicate()`).
    func duplicateMetalTopDownLevel0() -> Data? {
        metalTopDownLevel0
    }
}

/// Backend-agnostic lookup key for tessellated/decoded geometry
/// (Android `SharedGeometryKey`). iOS has one backend (Metal), so
/// the GLES/Filament split collapses to one packed slab type.
enum SharedGeometryKey: Hashable {
    case prim(params: PrimParams, mirrorMask: Int)
    case mesh(assetId: UUID, lod: String, mirrorMask: Int)
    case sculpt(assetId: UUID, type: Int, mirrorMask: Int)
    case riggedMesh(assetId: UUID, lod: String, maxBoneIndex: Int)

    static func == (lhs: SharedGeometryKey, rhs: SharedGeometryKey) -> Bool {
        switch (lhs, rhs) {
        case let (.prim(a, am), .prim(b, bm)):
            return a == b && am == bm
        case let (.mesh(a, al, am), .mesh(b, bl, bm)):
            return a == b && al == bl && am == bm
        case let (.sculpt(a, at, am), .sculpt(b, bt, bm)):
            return a == b && at == bt && am == bm
        case let (.riggedMesh(a, al, am), .riggedMesh(b, bl, bm)):
            return a == b && al == bl && am == bm
        default:
            return false
        }
    }

    func hash(into hasher: inout Hasher) {
        switch self {
        case let .prim(params, mirrorMask):
            hasher.combine(0)
            // PrimParams is Equatable, not Hashable: hash its
            // fields in declaration order.
            hasher.combine(params.pathCurve)
            hasher.combine(params.profileCurve)
            hasher.combine(params.pathBegin)
            hasher.combine(params.pathEnd)
            hasher.combine(params.pathScaleX)
            hasher.combine(params.pathScaleY)
            hasher.combine(params.shearX)
            hasher.combine(params.shearY)
            hasher.combine(params.twist)
            hasher.combine(params.twistBegin)
            hasher.combine(params.radiusOffset)
            hasher.combine(params.taperX)
            hasher.combine(params.taperY)
            hasher.combine(params.revolutions)
            hasher.combine(params.skew)
            hasher.combine(params.profileBegin)
            hasher.combine(params.profileEnd)
            hasher.combine(params.profileHollow)
            hasher.combine(mirrorMask)
        case let .mesh(assetId, lod, mirrorMask):
            hasher.combine(1)
            hasher.combine(assetId)
            hasher.combine(lod)
            hasher.combine(mirrorMask)
        case let .sculpt(assetId, type, mirrorMask):
            hasher.combine(2)
            hasher.combine(assetId)
            hasher.combine(type)
            hasher.combine(mirrorMask)
        case let .riggedMesh(assetId, lod, maxBoneIndex):
            hasher.combine(3)
            hasher.combine(assetId)
            hasher.combine(lod)
            hasher.combine(maxBoneIndex)
        }
    }
}

/// Pre-packed Metal vertex (+ tangent quaternion), optional
/// skinning stream, and index buffers (Android
/// `PackedFilamentMeshFace`, renamed: Metal is the only backend).
/// Buffers are `Data` — pass a copy to Metal; shared cursors do
/// not exist here. Normals in `vertexData` are built with
/// `GeometryNormals.transformNormal` (inverse transpose).
struct PackedMetalMeshFace {
    let faceIndex: Int
    let vertexCount: Int
    let indexCount: Int
    let isGpuSkinned: Bool
    let useUint32Indices: Bool
    let vertexData: Data
    let skinData: Data?
    let indexData: Data
    let boundsCenter: SIMD3<Float>
    let boundsHalfExtents: SIMD3<Float>

    var byteSize: Int64 {
        Int64(vertexData.count)
            + Int64(skinData?.count ?? 0)
            + Int64(indexData.count)
            + 112
    }
}

/// Pooled geometry + optional pre-packed Metal buffer slabs.
final class SharedGeometryEntry {
    let key: SharedGeometryKey
    let faces: [MeshFace]
    let cpuBytes: Int64
    var metalPacked: [PackedMetalMeshFace]?
    var metalPackedBytes: Int64

    var totalBytes: Int64 { cpuBytes + metalPackedBytes }

    init(
        key: SharedGeometryKey, faces: [MeshFace], cpuBytes: Int64,
        metalPacked: [PackedMetalMeshFace]? = nil
    ) {
        self.key = key
        self.faces = faces
        self.cpuBytes = cpuBytes
        self.metalPacked = metalPacked
        self.metalPackedBytes = metalPacked?.reduce(0) { $0 + $1.byteSize } ?? 0
    }

    func currentMetalPacked() -> [PackedMetalMeshFace]? { metalPacked }
}

/// Snapshot of shared pool residency and hit/miss counters.
struct SharedRenderPoolStats {
    let textureEntries: Int
    let texturePoolBytes: Int64
    let textureBudgetBytes: Int64
    let textureHits: Int64
    let textureMisses: Int64
    let geometryEntries: Int
    let geometryPoolBytes: Int64
    let geometryBudgetBytes: Int64
    let geometryHits: Int64
    let geometryMisses: Int64
    let packedHits: Int64
    let streamingQueued: Int
    let streamingActive: Int
    let readyForGpuCount: Int
    let readyForGpuBytes: Int64
    let asyncStreamsCompleted: Int64
    let asyncPrefetchesCompleted: Int64
    let failedStreams: Int64
}

// MARK: - Pool

/// Session-scoped, thread-safe, byte-bounded LRU pool of decoded
/// textures, tessellated/mirrored CPU geometry, and pre-packed Metal
/// buffer slabs (Android `SharedRenderResourcePool`, Metal-only).
final class SharedRenderResourcePool {
    static let minPoolBytes: Int64 = UploadedCpuEvictionPolicy.minPoolBytes
    static let defaultMaxTexturePoolBytes: Int64 = UploadedCpuEvictionPolicy.defaultMaxTexturePoolBytes
    static let defaultMaxGeometryPoolBytes: Int64 = UploadedCpuEvictionPolicy.defaultMaxGeometryPoolBytes
    static let defaultMaxRiggedGeometryPoolBytes: Int64 =
        UploadedCpuEvictionPolicy.defaultMaxRiggedGeometryPoolBytes
    private static let textureObjectOverheadBytes: Int64 = 128

    private let textureLock = NSLock()
    private let geometryLock = NSLock()
    private let pinLock = NSLock()

    private(set) var maxTexturePoolBytes: Int64
    private(set) var maxGeometryPoolBytes: Int64
    private(set) var maxRiggedGeometryPoolBytes: Int64
    private var retainForReuploadPinDepth: Int = 0

    /// LRU order: least-recently-used first. Access-ordered in O(1)
    /// via `IndexedLRU` (Android `LinkedHashMap` access-order).
    private var textureOrder = IndexedLRU<UUID>()
    private var textureEntries: [UUID: SharedTextureEntry] = [:]
    private var _texturePoolBytes: Int64 = 0

    private var geometryOrder = IndexedLRU<SharedGeometryKey>()
    private var geometryEntries: [SharedGeometryKey: SharedGeometryEntry] = [:]
    private var _geometryPoolBytes: Int64 = 0

    private var _textureHits: Int64 = 0
    private var _textureMisses: Int64 = 0
    private var _geometryHits: Int64 = 0
    private var _geometryMisses: Int64 = 0
    private var _packedHits: Int64 = 0

    /// Asynchronous texture streaming & priority pre-fetching
    /// coordinator for this pool. Lazy: the streamer holds the pool
    /// unowned, so it can only be created once the pool itself is
    /// fully initialized — `SharedTextureStreamer(pool: self)` in
    /// `init` is a definite-initialization error ("'self' used
    /// before all stored properties are initialized"). Every use
    /// is post-init (method bodies + tests), so laziness changes
    /// no behaviour.
    lazy var textureStreamer: SharedTextureStreamer =
        SharedTextureStreamer(pool: self)

    var textureCount: Int {
        textureLock.lock(); defer { textureLock.unlock() }
        return textureEntries.count
    }

    var texturePoolBytes: Int64 {
        textureLock.lock(); defer { textureLock.unlock() }
        return _texturePoolBytes
    }

    var geometryCount: Int {
        geometryLock.lock(); defer { geometryLock.unlock() }
        return geometryEntries.count
    }

    var geometryPoolBytes: Int64 {
        geometryLock.lock(); defer { geometryLock.unlock() }
        return _geometryPoolBytes
    }

    var textureHits: Int64 {
        textureLock.lock(); defer { textureLock.unlock() }
        return _textureHits
    }

    var textureMisses: Int64 {
        textureLock.lock(); defer { textureLock.unlock() }
        return _textureMisses
    }

    var geometryHits: Int64 {
        geometryLock.lock(); defer { geometryLock.unlock() }
        return _geometryHits
    }

    var geometryMisses: Int64 {
        geometryLock.lock(); defer { geometryLock.unlock() }
        return _geometryMisses
    }

    var packedHits: Int64 {
        geometryLock.lock(); defer { geometryLock.unlock() }
        return _packedHits
    }

    var isRetainForReuploadPinned: Bool {
        pinLock.lock(); defer { pinLock.unlock() }
        return UploadedCpuEvictionPolicy.isPinned(depth: retainForReuploadPinDepth)
    }

    func beginRetainForReuploadPin() {
        pinLock.lock(); defer { pinLock.unlock() }
        retainForReuploadPinDepth = UploadedCpuEvictionPolicy.pinDepth(
            afterBegin: retainForReuploadPinDepth
        )
    }

    func endRetainForReuploadPin() {
        pinLock.lock(); defer { pinLock.unlock() }
        retainForReuploadPinDepth = UploadedCpuEvictionPolicy.pinDepth(
            afterEnd: retainForReuploadPinDepth
        )
    }

    init(
        maxTexturePoolBytes: Int64 = defaultMaxTexturePoolBytes,
        maxGeometryPoolBytes: Int64 = defaultMaxGeometryPoolBytes,
        maxRiggedGeometryPoolBytes: Int64 = defaultMaxRiggedGeometryPoolBytes
    ) {
        self.maxTexturePoolBytes = UploadedCpuEvictionPolicy.coercedCap(maxTexturePoolBytes)
        self.maxGeometryPoolBytes = UploadedCpuEvictionPolicy.coercedCap(maxGeometryPoolBytes)
        self.maxRiggedGeometryPoolBytes = UploadedCpuEvictionPolicy.coercedCap(
            maxRiggedGeometryPoolBytes
        )
    }

    /// Update shared texture & geometry RAM budgets proportionally
    /// to Settings -> VRAM Budget.
    func updateVramBudgetMb(_ vramBudgetMb: Int) {
        let clampedMb = min(max(vramBudgetMb, 64), 1024)
        applyEffectiveVramBudgetMb(clampedMb)
    }

    /// Update shared texture & geometry RAM budgets capped at 40% of a
    /// caller-supplied unified-memory budget (`RendererCrashSafetyPolicy`).
    func updateVramBudgetMb(_ vramBudgetMb: Int, memoryBudgetBytes: Int64) {
        let effectiveMb = effectiveVramBudgetMb(
            requestedMb: vramBudgetMb,
            memoryBudgetBytes: memoryBudgetBytes
        )
        applyEffectiveVramBudgetMb(effectiveMb)
    }

    /// Tier-aware form (Android a180a783): a constrained
    /// device's effective budget is additionally capped
    /// at the 256 MiB tier ceiling, whatever memory
    /// budget the caller supplies.
    func updateVramBudgetMb(
        _ vramBudgetMb: Int,
        memoryBudgetBytes: Int64,
        deviceTier: DeviceTier
    ) {
        let effectiveMb = effectiveVramBudgetMb(
            requestedMb: vramBudgetMb,
            memoryBudgetBytes: memoryBudgetBytes,
            deviceTier: deviceTier
        )
        applyEffectiveVramBudgetMb(effectiveMb)
    }

    private func applyEffectiveVramBudgetMb(_ effectiveMb: Int) {
        let nextTexCap = Int64(RenderPoolBudgetSplit.textureCapMb(effectiveMb: effectiveMb)) * 1024 * 1024
        let nextGeomCap = Int64(RenderPoolBudgetSplit.geometryCapMb(effectiveMb: effectiveMb)) * 1024 * 1024
        maxTexturePoolBytes = nextTexCap
        maxGeometryPoolBytes = nextGeomCap
        textureLock.lock()
        evictTexturesToBudgetLocked(nextTexCap)
        textureLock.unlock()
        geometryLock.lock()
        evictGeometryToBudgetLocked(nextGeomCap)
        geometryLock.unlock()
    }

    /// Evict a texture's CPU copy after GPU upload completes (no-op while
    /// retain-for-reupload pinned). Always notifies `textureStreamer` when
    /// unpinned even if the entry was already absent.
    @discardableResult
    func consumeAfterGpuUpload(id: UUID) -> Bool {
        let pinned = isRetainForReuploadPinned
        textureLock.lock()
        let entryBytes = textureEntries[id]?.totalBytes
        let result = UploadedCpuEvictionPolicy.consumeTexture(
            pinned: pinned,
            entryBytes: entryBytes,
            poolBytes: _texturePoolBytes
        )
        if result.removed {
            textureEntries.removeValue(forKey: id)
            textureOrder.remove(id)
            _texturePoolBytes = result.poolBytes
        }
        textureLock.unlock()
        if result.notifyStreamer {
            textureStreamer.onTextureConsumed(id: id)
        }
        return result.removed
    }

    /// Evict an unpinned texture without notifying the streamer (used by
    /// ready-for-GPU queue overflow eviction).
    @discardableResult
    func evictUnpinnedTexture(id: UUID) -> Bool {
        let pinned = isRetainForReuploadPinned
        textureLock.lock(); defer { textureLock.unlock() }
        let entryBytes = textureEntries[id]?.totalBytes
        let result = UploadedCpuEvictionPolicy.evictUnpinnedTexture(
            pinned: pinned,
            entryBytes: entryBytes,
            poolBytes: _texturePoolBytes
        )
        if result.removed {
            textureEntries.removeValue(forKey: id)
            textureOrder.remove(id)
            _texturePoolBytes = result.poolBytes
        }
        return result.removed
    }

    /// Evict CPU geometry after GPU upload. When `keepCpuFacesForSkinning` is
    /// true, packed Metal slabs are dropped while retaining CPU faces bounded
    /// by `min(maxGeometryPoolBytes, maxRiggedGeometryPoolBytes)`.
    @discardableResult
    func consumeGeometryAfterGpuUpload(
        key: SharedGeometryKey,
        keepCpuFacesForSkinning: Bool = false
    ) -> Bool {
        let pinned = isRetainForReuploadPinned
        geometryLock.lock(); defer { geometryLock.unlock() }
        let existing = geometryEntries[key]
        let decision = UploadedCpuEvictionPolicy.consumeGeometry(
            pinned: pinned,
            present: existing != nil,
            keepCpuFacesForSkinning: keepCpuFacesForSkinning,
            cpuBytes: existing?.cpuBytes ?? 0,
            packedBytes: existing?.metalPackedBytes ?? 0,
            poolBytes: _geometryPoolBytes,
            maxGeometryPoolBytes: maxGeometryPoolBytes,
            maxRiggedGeometryPoolBytes: maxRiggedGeometryPoolBytes
        )
        switch decision {
        case .refused:
            return false
        case let .removedWhole(poolBytes):
            geometryEntries.removeValue(forKey: key)
            geometryOrder.remove(key)
            _geometryPoolBytes = poolBytes
            return true
        case let .keptCpuFaces(poolBytes, evictCap):
            existing?.metalPacked = nil
            existing?.metalPackedBytes = 0
            _geometryPoolBytes = poolBytes
            if let evictCap {
                evictGeometryToBudgetLocked(evictCap, protectKey: key)
            }
            return true
        case let .keptEntryRemovedOverCap(poolBytes):
            geometryEntries.removeValue(forKey: key)
            geometryOrder.remove(key)
            _geometryPoolBytes = poolBytes
            return true
        }
    }

    /// Retrieve a pooled decoded texture without re-decoding or
    /// hitting disk.
    func getTexture(id: UUID) -> SharedTextureEntry? {
        if SharedRenderPoolNullIdPolicy
            .isNonFetchableTextureId(id) { return nil }
        textureLock.lock(); defer { textureLock.unlock() }
        if let entry = textureEntries[id] {
            _textureHits += 1
            touchTextureLocked(id)
            return entry
        }
        _textureMisses += 1
        return nil
    }

    /// Peek without mutating hit/miss stats (useful for preload
    /// checks). Does NOT move the entry in LRU order.
    func peekTexture(id: UUID) -> SharedTextureEntry? {
        if SharedRenderPoolNullIdPolicy
            .isNonFetchableTextureId(id) { return nil }
        textureLock.lock(); defer { textureLock.unlock() }
        return textureEntries[id]
    }

    /// Store decoded texture data in the LRU pool. Full-resolution
    /// entries are never downgraded back to preview mips;
    /// conversely, uploading a full-resolution texture replaces any
    /// prior preview-mip entry in place.
    @discardableResult
    func putTexture(
        id: UUID, data: PooledTextureData,
        metalTopDownLevel0: Data? = nil
    ) -> SharedTextureEntry {
        let dataBytes = SharedRenderResourcePool.estimateTextureBytes(data)
        if SharedRenderPoolNullIdPolicy
            .isNonFetchableTextureId(id) {
            return SharedTextureEntry(
                id: id, data: data, dataBytes: dataBytes,
                metalTopDownLevel0: metalTopDownLevel0
            )
        }
        textureLock.lock(); defer { textureLock.unlock() }
        if let existing = textureEntries[id],
           !existing.data.isPreviewMip && data.isPreviewMip {
            if let slab = metalTopDownLevel0,
               existing.metalTopDownLevel0 == nil {
                let addBytes = Int64(slab.count)
                if existing.totalBytes + addBytes <= maxTexturePoolBytes {
                    existing.metalTopDownLevel0 = slab
                    _texturePoolBytes += addBytes
                    evictTexturesToBudgetLocked(
                        maxTexturePoolBytes, protectKey: id
                    )
                }
            }
            return existing
        }
        let topDownBytes = Int64(metalTopDownLevel0?.count ?? 0)
        let keptSlab: Data? =
            dataBytes + topDownBytes <= maxTexturePoolBytes
                ? metalTopDownLevel0 : nil
        let candidate = SharedTextureEntry(
            id: id, data: data, dataBytes: dataBytes,
            metalTopDownLevel0: keptSlab
        )
        let entryBytes = candidate.totalBytes
        if entryBytes > maxTexturePoolBytes {
            // Too large for the configured pool budget; do not wipe
            // the rest of the cache.
            return candidate
        }
        if let existing = textureEntries[id] {
            _texturePoolBytes = max(
                _texturePoolBytes - existing.totalBytes, 0
            )
        }
        textureEntries[id] = candidate
        textureOrder.insertOrTouch(id)
        _texturePoolBytes += entryBytes
        evictTexturesToBudgetLocked(maxTexturePoolBytes, protectKey: id)
        return candidate
    }

    /// Attach a top-down RGBA level-0 slab produced during a Metal
    /// upload so future uploads reuse it without re-allocating or
    /// row-flipping.
    func attachMetalTopDownLevel0(
        id: UUID, expectedData: PooledTextureData, slab: Data
    ) {
        if SharedRenderPoolNullIdPolicy
            .isNonFetchableTextureId(id) { return }
        textureLock.lock(); defer { textureLock.unlock() }
        guard let existing = textureEntries[id] else { return }
        guard existing.data == expectedData else { return }
        guard existing.metalTopDownLevel0 == nil else { return }
        let bufBytes = Int64(slab.count)
        guard existing.totalBytes + bufBytes <= maxTexturePoolBytes
        else { return }
        existing.metalTopDownLevel0 = slab
        _texturePoolBytes += bufBytes
        evictTexturesToBudgetLocked(maxTexturePoolBytes, protectKey: id)
    }

    /// Request an asynchronous texture stream into the shared pool.
    func requestTextureAsync(
        fetcher: TextureFetchSource,
        id: UUID,
        priorityTier: Int,
        distanceSq: Float,
        targetMaxDimension: Int? = nil,
        highPriority: Bool? = nil,
        prepareTopDownSlab: Bool = false,
        enqueueGpuUploadIfPooled: Bool = false
    ) -> SharedTextureEntry? {
        if SharedRenderPoolNullIdPolicy
            .isNonFetchableTextureId(id) { return nil }
        return textureStreamer.requestStreamAsync(
            fetcher: fetcher, id: id, priorityTier: priorityTier,
            distanceSq: distanceSq,
            targetMaxDimension: targetMaxDimension ?? fetcher.maxDimension,
            highPriority: highPriority
                ?? (priorityTier <= TexturePriorityTier.otherAvatarOrHud),
            prepareTopDownSlab: prepareTopDownSlab,
            enqueueGpuUploadIfPooled: enqueueGpuUploadIfPooled
        )
    }

    /// Enqueue a lower-priority predictive mip pre-fetch.
    func prefetchTextureMipAsync(
        fetcher: TextureFetchSource,
        id: UUID,
        targetMaxDimension: Int = TextureDistancePolicy.defaultPreloadMipDimension,
        priorityScore: Float = 0,
        prepareTopDownSlab: Bool = false
    ) -> Bool {
        if SharedRenderPoolNullIdPolicy
            .isNonFetchableTextureId(id) { return false }
        return textureStreamer.prefetchMipAsync(
            fetcher: fetcher, id: id,
            targetMaxDimension: targetMaxDimension,
            priorityScore: priorityScore,
            prepareTopDownSlab: prepareTopDownSlab
        )
    }

    /// Dispatch queued async decodes in priority order.
    @discardableResult
    func pumpAsyncStreams(
        fetcher: TextureFetchSource,
        maxDispatches: Int = SharedTextureStreamer.defaultMaxDispatches,
        maxConcurrentPrefetchActive: Int = SharedTextureStreamer.defaultMaxConcurrentPrefetchActive,
        prepareTopDownSlab: Bool = false
    ) -> Int {
        textureStreamer.pumpAsyncStreams(
            fetcher: fetcher, maxDispatches: maxDispatches,
            maxConcurrentPrefetchActive: maxConcurrentPrefetchActive,
            prepareTopDownSlab: prepareTopDownSlab
        )
    }

    func enqueueReadyForGpuIfPooled(
        id: UUID, priorityTier: Int, distanceSq: Float,
        highPriority: Bool? = nil
    ) -> Bool {
        if SharedRenderPoolNullIdPolicy
            .isNonFetchableTextureId(id) { return false }
        return textureStreamer.enqueueReadyForGpuIfPooled(
            id: id, priorityTier: priorityTier, distanceSq: distanceSq,
            highPriority: highPriority
                ?? (priorityTier <= TexturePriorityTier.otherAvatarOrHud)
        )
    }

    func streamState(id: UUID) -> TextureStreamState? {
        if SharedRenderPoolNullIdPolicy
            .isNonFetchableTextureId(id) { return nil }
        return textureStreamer.streamState(id: id)
    }

    /// Look up a cached geometry entry and update LRU order.
    func getGeometry(key: SharedGeometryKey) -> SharedGeometryEntry? {
        if SharedRenderPoolNullIdPolicy.isNonFetchableGeometryKey(key) { return nil }
        geometryLock.lock(); defer { geometryLock.unlock() }
        if let entry = geometryEntries[key] {
            _geometryHits += 1
            touchGeometryLocked(key)
            return entry
        }
        _geometryMisses += 1
        return nil
    }

    /// Fetch or build shared tessellated/mirrored CPU faces.
    func getOrPutFaces(
        key: SharedGeometryKey, builder: () -> [MeshFace]?
    ) -> [MeshFace]? {
        if let entry = getGeometry(key: key) { return entry.faces }
        guard let built = builder() else { return nil }
        return putGeometry(key: key, faces: built).faces
    }

    /// Store (or retrieve existing) geometry entry with optional
    /// pre-packed Metal slabs.
    @discardableResult
    func putGeometry(
        key: SharedGeometryKey,
        faces: [MeshFace],
        metalPacked: [PackedMetalMeshFace]? = nil
    ) -> SharedGeometryEntry {
        let cpuBytes = SharedRenderResourcePool.estimateGeometryBytes(faces)
        if SharedRenderPoolNullIdPolicy.isNonFetchableGeometryKey(key) {
            return SharedGeometryEntry(
                key: key, faces: faces, cpuBytes: cpuBytes,
                metalPacked: metalPacked
            )
        }
        geometryLock.lock(); defer { geometryLock.unlock() }
        if let existing = geometryEntries[key] {
            if let metalPacked = metalPacked,
               existing.metalPacked == nil {
                let addBytes = metalPacked.reduce(0) { $0 + $1.byteSize }
                if existing.totalBytes + addBytes <= maxGeometryPoolBytes {
                    existing.metalPacked = metalPacked
                    existing.metalPackedBytes = addBytes
                    _geometryPoolBytes += addBytes
                }
            }
            evictGeometryToBudgetLocked(
                maxGeometryPoolBytes, protectKey: key
            )
            return existing
        }
        let candidate = SharedGeometryEntry(
            key: key, faces: faces, cpuBytes: cpuBytes,
            metalPacked: metalPacked
        )
        if candidate.totalBytes > maxGeometryPoolBytes {
            let minimal = SharedGeometryEntry(
                key: key, faces: faces, cpuBytes: cpuBytes
            )
            if minimal.totalBytes > maxGeometryPoolBytes {
                return candidate
            }
            geometryEntries[key] = minimal
            geometryOrder.insertOrTouch(key)
            _geometryPoolBytes += minimal.totalBytes
            evictGeometryToBudgetLocked(
                maxGeometryPoolBytes, protectKey: key
            )
            return minimal
        }
        geometryEntries[key] = candidate
        geometryOrder.insertOrTouch(key)
        _geometryPoolBytes += candidate.totalBytes
        evictGeometryToBudgetLocked(maxGeometryPoolBytes, protectKey: key)
        return candidate
    }

    func recordPackedHit() {
        geometryLock.lock(); defer { geometryLock.unlock() }
        _packedHits += 1
    }

    func attachMetalPacked(
        key: SharedGeometryKey, faces: [MeshFace],
        packed: [PackedMetalMeshFace]
    ) {
        _ = putGeometry(key: key, faces: faces, metalPacked: packed)
    }

    /// Release pooled entries under OS memory pressure. Gentle trim
    /// drops Metal top-down duplicates first, then evicts to half
    /// budget; aggressive trim empties all pools. (Android also
    /// clears native staging/scratch slabs here; iOS has none —
    /// see the header note.)
    func trimMemory(aggressive: Bool) {
        textureStreamer.clear()
        if aggressive {
            textureLock.lock()
            textureEntries.removeAll()
            textureOrder.removeAll()
            _texturePoolBytes = 0
            textureLock.unlock()
            geometryLock.lock()
            geometryEntries.removeAll()
            geometryOrder.removeAll()
            _geometryPoolBytes = 0
            geometryLock.unlock()
        } else {
            textureLock.lock()
            for entry in textureEntries.values {
                if let slab = entry.metalTopDownLevel0 {
                    _texturePoolBytes = max(
                        _texturePoolBytes - Int64(slab.count), 0
                    )
                    entry.metalTopDownLevel0 = nil
                }
            }
            evictTexturesToBudgetLocked(maxTexturePoolBytes / 2)
            textureLock.unlock()
            geometryLock.lock()
            evictGeometryToBudgetLocked(maxGeometryPoolBytes / 2)
            geometryLock.unlock()
        }
    }

    /// Evict only the specified texture UUIDs from the CPU pool and streamer
    /// without disturbing unrelated scene textures.
    @discardableResult
    func evictTextures(_ ids: Set<UUID>) -> Set<UUID> {
        guard !ids.isEmpty else { return [] }
        textureStreamer.evictTracks(ids)
        var evicted = Set<UUID>()
        textureLock.lock()
        for id in ids {
            if let removed = textureEntries.removeValue(forKey: id) {
                textureOrder.remove(id)
                _texturePoolBytes = max(_texturePoolBytes - removed.totalBytes, 0)
                evicted.insert(id)
            }
        }
        textureLock.unlock()
        return evicted
    }

    /// Evict all synthetic local textures from the CPU pool and streamer.
    @discardableResult
    func evictLocalTextures() -> Set<UUID> {
        textureLock.lock()
        let localIds = Set(textureEntries.keys.filter { LocalTextureRegistry.isLocalTextureId($0) })
        textureLock.unlock()
        return evictTextures(localIds)
    }

    /// Clear all cached textures, geometry, packed buffers, and
    /// streaming queues (e.g. on disconnect).
    func clear() {
        textureStreamer.clear()
        textureLock.lock()
        textureEntries.removeAll()
        textureOrder.removeAll()
        _texturePoolBytes = 0
        textureLock.unlock()
        geometryLock.lock()
        geometryEntries.removeAll()
        geometryOrder.removeAll()
        _geometryPoolBytes = 0
        geometryLock.unlock()
    }

    /// Shut down background streaming and clear the pool.
    func shutdown() {
        textureStreamer.shutdown()
        clear()
    }

    func stats() -> SharedRenderPoolStats {
        let texEntries: Int
        let texBytes: Int64
        let texHits: Int64
        let texMisses: Int64
        textureLock.lock()
        texEntries = textureEntries.count
        texBytes = _texturePoolBytes
        texHits = _textureHits
        texMisses = _textureMisses
        textureLock.unlock()
        let geomEntries: Int
        let geomBytes: Int64
        let geomHits: Int64
        let geomMisses: Int64
        let pHits: Int64
        geometryLock.lock()
        geomEntries = geometryEntries.count
        geomBytes = _geometryPoolBytes
        geomHits = _geometryHits
        geomMisses = _geometryMisses
        pHits = _packedHits
        geometryLock.unlock()
        let streamStats = textureStreamer.stats()
        return SharedRenderPoolStats(
            textureEntries: texEntries,
            texturePoolBytes: texBytes,
            textureBudgetBytes: maxTexturePoolBytes,
            textureHits: texHits,
            textureMisses: texMisses,
            geometryEntries: geomEntries,
            geometryPoolBytes: geomBytes,
            geometryBudgetBytes: maxGeometryPoolBytes,
            geometryHits: geomHits,
            geometryMisses: geomMisses,
            packedHits: pHits,
            streamingQueued: streamStats.queuedCount,
            streamingActive: streamStats.activeCount,
            readyForGpuCount: streamStats.readyForGpuCount,
            readyForGpuBytes: streamStats.readyForGpuBytes,
            asyncStreamsCompleted: streamStats.asyncStreamsCompleted,
            asyncPrefetchesCompleted: streamStats.asyncPrefetchesCompleted,
            failedStreams: streamStats.failedStreams
        )
    }

    // MARK: - LRU helpers (lock held by callers)

    private func touchTextureLocked(_ id: UUID) {
        textureOrder.insertOrTouch(id)
    }

    private func touchGeometryLocked(_ key: SharedGeometryKey) {
        geometryOrder.insertOrTouch(key)
    }

    private func evictTexturesToBudgetLocked(
        _ targetBytes: Int64, protectKey: UUID? = nil
    ) {
        guard _texturePoolBytes > targetBytes else { return }
        textureOrder.evictOldest { key in
            guard _texturePoolBytes > targetBytes else { return .stop }
            // Session 1896: a sentinel protectKey (stale
            // residue / future caller) never shields its
            // entry from budget eviction.
            if let protectKey,
               SharedRenderPoolNullIdPolicy
                   .isActiveFrameProtected(
                       key, activeIds: [protectKey]
                   ) {
                return .skip
            }
            if let entry = textureEntries.removeValue(forKey: key) {
                _texturePoolBytes = max(
                    _texturePoolBytes - entry.totalBytes, 0
                )
            }
            return .remove
        }
    }

    private func evictGeometryToBudgetLocked(
        _ targetBytes: Int64, protectKey: SharedGeometryKey? = nil
    ) {
        guard _geometryPoolBytes > targetBytes else { return }
        geometryOrder.evictOldest { key in
            guard _geometryPoolBytes > targetBytes else { return .stop }
            if key == protectKey {
                return .skip
            }
            if let entry = geometryEntries.removeValue(forKey: key) {
                _geometryPoolBytes = max(
                    _geometryPoolBytes - entry.totalBytes, 0
                )
            }
            return .remove
        }
    }

    static func estimateTextureBytes(_ data: PooledTextureData) -> Int64 {
        var sum = textureObjectOverheadBytes
        for level in data.levels { sum += Int64(level.count) }
        return sum
    }

    static func estimateGeometryBytes(_ faces: [MeshFace]) -> Int64 {
        var sum: Int64 = 64
        for f in faces {
            sum += 64
            sum += Int64(f.positions.count) * 4
            sum += Int64(f.normals.count) * 4
            sum += Int64(f.uvs.count) * 4
            sum += Int64(f.indices.count) * 4
            sum += Int64(f.skinJoints?.count ?? 0) * 4
            sum += Int64(f.skinWeights?.count ?? 0) * 4
        }
        return sum
    }
}

// MARK: - SharedRenderResourcePool null-UUID fail-closed (cycle 996)
//
// Android SharedRenderResourcePool @d1a8b84d: the null UUID
// is the "no texture / no asset" sentinel and must never
// become a pooled entry that later no-texture faces or
// no-asset meshes would be served. Texture gets, peeks,
// requests, prefetches, GPU-ready enqueues, and stream
// state fail closed (nil / false, no hit or miss counted);
// texture and geometry puts return an unstored candidate
// so the non-optional API keeps working without pooling
// the sentinel; geometry keys carrying a null asset id
// (mesh, sculpt, riggedMesh) fail closed the same way,
// while prim keys carry no asset id and are unaffected.
// getOrPutFaces and attachMetalPacked inherit the put
// guard. Removal paths (consume, evict, clear, trim) stay
// unguarded so a legacy poisoned entry can still be
// cleaned up. Near-null ids are unaffected.
enum SharedRenderPoolNullIdPolicy {
    static let nullId = CapabilityAssetNullIdPolicy.nullId

    static func isNullId(_ id: UUID) -> Bool {
        CapabilityAssetNullIdPolicy.isNullId(id)
    }

    /// Session 1894 (Android a59b5124): BoM sentinel
    /// ids name a baked avatar slot, never a fetchable
    /// asset, so texture paths fail closed for them
    /// exactly like the null UUID. Blank/invisible stay
    /// fetchable; removal paths stay unguarded so a
    /// legacy poisoned entry can still be cleaned up.
    static func isNonFetchableTextureId(
        _ id: UUID
    ) -> Bool {
        isNullId(id)
            || AvatarTextureSlots.isBomSentinel(id)
    }

    /// Session 1896 (Android c074f03a): active-frame
    /// protection must not shield a stale null/BoM
    /// asset entry. Faces bound to a sentinel id are
    /// active every frame, so id-only protection would
    /// keep such an entry resident forever even though
    /// get/peek refuse it. iOS keys no media textures
    /// through the pool/GPU store, so Android's media
    /// exception does not apply here; blank/invisible
    /// and ordinary active ids stay protected.
    static func isActiveFrameProtected(
        _ id: UUID, activeIds: Set<UUID>
    ) -> Bool {
        activeIds.contains(id)
            && !isNonFetchableTextureId(id)
    }

    /// Session 1897 (Android 26a3c533): geometry asset
    /// ids follow the texture rule. A Mesh/Sculpt/
    /// RiggedMesh key carrying a null/BoM asset id must
    /// never pool or be served - every avatar face
    /// bound to a sentinel slot could otherwise share
    /// one poisoned entry. Prim keys carry no asset id
    /// and are unaffected; blank/invisible/ordinary
    /// geometry ids stay pooled. getGeometry returns
    /// nil without hit/miss stats, putGeometry returns
    /// the unstored candidate, and getOrPutFaces /
    /// attachMetalPacked inherit both guards. Removal
    /// paths stay unguarded for legacy cleanup. (No
    /// iOS SplitSpecular pack cache exists yet; its
    /// admission policy already refuses disallowed
    /// keys, so Android's get-side guard has no iOS
    /// seam to land on.)
    static func isNonFetchableGeometryKey(
        _ key: SharedGeometryKey
    ) -> Bool {
        switch key {
        case .prim:
            return false
        case let .mesh(assetId, _, _):
            return isNonFetchableTextureId(assetId)
        case let .sculpt(assetId, _, _):
            return isNonFetchableTextureId(assetId)
        case let .riggedMesh(assetId, _, _):
            return isNonFetchableTextureId(assetId)
        }
    }
}
