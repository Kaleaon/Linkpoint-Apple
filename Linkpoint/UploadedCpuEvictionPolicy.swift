// Linkpoint for iOS — uploaded-CPU-copy eviction / staged-flip policy
// (mirror cycle 442, STAGED behind s896).
//
// Translation of Android PR60 merge
// 0cb897023a3392d11f330dcbca6a900cabd64475 "perf(world): evict
// uploaded CPU copies and stage top-down flips via
// textureStagingPool" (12 files, +807/-156; parents cd40b9cb +
// f3e0a05f). Android facts pinned verbatim:
// - SharedTextureEntry loses filamentTopDownLevel0 permanently:
//   totalBytes == dataBytes; putTexture(id,data) only; full-res
//   never downgraded by preview mip (pre-existing guard, top-down
//   attach branch deleted); attachFilamentTopDownLevel0 deleted;
//   trimMemory no longer drops top-down duplicates first.
// - Backend-swap pin: AtomicInteger depth, isBackendSwapPinned =
//   depth > 0, begin +1, end max(depth-1, 0). While pinned every
//   consume/evict returns false and shells DO putTexture /
//   putGeometry / attach*Packed; while unpinned shells skip those
//   puts entirely (GpuTextures, GlesTextureCache, WorldRenderer,
//   AvatarRenderer, GlesWorldRenderer, GlesEnvironmentPasses) and
//   consume after upload. AvatarRenderer fresh-packed unpinned
//   path consumes the (possibly absent) key BEFORE uploadPacked
//   of the local packed list — order pinned, not "fixed".
// - consumeAfterGpuUpload(id): pinned -> false; else remove entry,
//   poolBytes = max(poolBytes - totalBytes, 0), ALWAYS notify
//   streamer.onTextureConsumed(id) (even when absent), return
//   whether an entry was removed. evictUnpinnedTexture: pinned
//   or absent -> false, no streamer notify.
// - consumeGeometryAfterGpuUpload(key, keepCpuFacesForSkinning):
//   pinned/absent -> false. keep=false: remove whole entry,
//   bytes clamped >= 0, true. keep=true: drop BOTH packed slabs
//   (gles+filament bytes subtracted, clamped), then riggedCap =
//   min(maxGeometryPoolBytes, maxRiggedGeometryPoolBytes); entry
//   total > cap -> remove it too; else evict OTHER geometry to
//   cap protecting this key; true either way.
// - Caps: MIN_POOL_BYTES 1024; texture 128 MiB, geometry 96 MiB
//   (pre-existing), NEW rigged 24 MiB; constructor caps coerced
//   >= MIN. Stats gain readyForGpuBytes.
// - Ready-for-GPU queue: DEFAULT_MAX_READY_FOR_GPU_BYTES 32 MiB,
//   mutable. enqueueReadyForGpuBounded replaces prior tracked
//   bytes for the id (total = max(total - prev + safe, 0), safe
//   = max(entryBytes,0)), cap = max(maxReady, MIN); while total
//   > cap poll LOWEST priority excluding the just-enqueued id
//   (highest tier, farthest distanceSq, oldest generation),
//   untrack its bytes, then evictUnpinnedTexture(victim) and drop
//   its track unless active. Sole oversized new entry stays.
//   pollNextReadyForGpu untracks bytes; requeue re-bounds with
//   pooled totalBytes ?? 0; onTextureConsumed removes queue
//   entry + untracks + drops track unless active; clear() zeroes
//   tracked bytes. Dispatch: readyForGpuBytes >= maxReady
//   (UNclamped comparison) -> 0 dispatches, rechecked per loop.
//   PriorityTextureLoadQueue gains remove(id) and
//   pollLowestPriority(excludeId).
// - Top-down flip staging: createFilamentTopDownLevel0Buffer(d,
//   stagingPool) borrows stagingPool.acquire(level0.size) instead
//   of allocateDirect; rowBytes = width*4; flip rows only when
//   height > 1 AND size == rowBytes*height. GpuTextures fallback
//   staging pool: minSlab 4 KiB, maxRetainedSlab 4 MiB,
//   maxTotalRetained 12 MiB. Descriptor callback (direct
//   executor, runs inline) releases slab — recycle ONLY inside
//   PixelBufferDescriptor completion, never synchronously after
//   setImage; setImage throw releases slab then rethrows.
//   destroy(): staging clear only when sharedPool == nil.
//   Upload consume only when !isPreviewMip (both backends).
//   NOTE: PR60 patch leaves a stale t.uploadImage(engine,0,buf,..)
//   line after setImage with buf no longer defined in the hunk —
//   not mirrored; later upload work (PR58, cycle 439) owns it.
// - GlesGeometryCache scratch path: uploadStatic/uploadRigged/
//   updateStaticVertices take optional scratchPool; nil = legacy
//   pack path. Scratch: n<=0 or no indices -> nil; useUint =
//   isEs3 && n > 65535; vert n*stride, idx count*(4|2); acquire
//   both, fill in place, create VBO then IBO (IBO fail deletes
//   VBO), VAO only ES3, release idx then vert in finally.
//   Rigged fill: joints clamped 0...max(maxBone,0) as Float,
//   weights clamped >=0, normalized when sum > 1e-5 else
//   (1,0,0,0); normals default (0,0,1), uv/joint/weight 0;
//   rigged half extents (+0.5,+0.5,+1.2) floored (1,1,1.2);
//   static half floored 1e-4. Index fill clamps to 0...65535
//   for ushort. updateStaticVertices rejects rigged/mismatched/
//   empty, scratch via withScratch(n*STATIC_STRIDE).
// - Tests +241/-19: descriptor flip+recycle+reuse (miss1/hit1),
//   pin retain then consume, source guards (no
//   attachFilamentTopDownLevel0), 200x512x512 textures + 250
//   8000-vert meshes retain < 24 MiB, 199 slab hits, rigged
//   packed-drop + 24 MiB cap, ready queue 4 KiB test cap evicts
//   lowest-priority unread, self-avatar protection.
//
// Overlap guard: e258-B VRAM clamp (427), PR77 preload (435),
// PR58 upload isolation (439) are NOT re-mirrored here.
//
// iOS parameters (translation, never Android/macOS copy):
// Filament on Metal, iosArm64/iosSimulatorArm64 XCFramework;
// there is no GLES backend and no backend swap on iOS, so the
// pin translates to an explicit "retain for re-upload" pin
// (e.g. scene rebuild / memory-warning recovery) with identical
// depth semantics — never faked as a live swap. Staging slabs
// are Metal upload buffers recycled in the Filament completion
// callback on the render thread, foreground-active only; strict
// lifecycle: backgrounding never consumes a copy whose upload
// callback has not fired. Single-window touch shell: renderer-
// internal, safe areas do not inset it. Existing iOS
// SharedRenderResourcePool.swift / SharedTextureStreamer.swift
// have none of this yet — contract + vectors only, wiring is
// catch-up. Apple proof pending (no Xcode).

import Foundation

enum UploadedCpuEvictionPolicy {
    static let minPoolBytes: Int64 = 1024
    static let defaultMaxTexturePoolBytes: Int64 = 128 * 1024 * 1024
    static let defaultMaxGeometryPoolBytes: Int64 = 96 * 1024 * 1024
    static let defaultMaxRiggedGeometryPoolBytes: Int64 = 24 * 1024 * 1024
    static let defaultMaxReadyForGpuBytes: Int64 = 32 * 1024 * 1024
    static let stagingMinSlabBytes = 4 * 1024
    static let stagingMaxRetainedSlabBytes = 4 * 1024 * 1024
    static let stagingMaxTotalRetainedBytes: Int64 = 12 * 1024 * 1024
    static let uintIndexVertexThreshold = 65535

    static func coercedCap(_ cap: Int64) -> Int64 { max(cap, minPoolBytes) }
    static func clampedSubtract(_ total: Int64, _ delta: Int64) -> Int64 {
        max(total - delta, 0)
    }

    /// Pin depth: begin +1, end floored at 0; pinned iff depth > 0.
    static func pinDepth(afterBegin depth: Int) -> Int { depth + 1 }
    static func pinDepth(afterEnd depth: Int) -> Int { max(depth - 1, 0) }
    static func isPinned(depth: Int) -> Bool { depth > 0 }

    /// Shells put/attach into the pool only while pinned.
    static func shouldPoolOnUpload(pinned: Bool) -> Bool { pinned }
    /// Post-upload consume fires only for non-preview textures.
    static func shouldConsumeTexture(isPreviewMip: Bool) -> Bool { !isPreviewMip }

    struct ConsumeTextureResult: Equatable {
        var removed: Bool
        var poolBytes: Int64
        var notifyStreamer: Bool
    }

    static func consumeTexture(
        pinned: Bool, entryBytes: Int64?, poolBytes: Int64
    ) -> ConsumeTextureResult {
        if pinned {
            return ConsumeTextureResult(removed: false, poolBytes: poolBytes,
                                        notifyStreamer: false)
        }
        guard let entryBytes else {
            // Absent: still notifies streamer, returns false.
            return ConsumeTextureResult(removed: false, poolBytes: poolBytes,
                                        notifyStreamer: true)
        }
        return ConsumeTextureResult(
            removed: true,
            poolBytes: clampedSubtract(poolBytes, entryBytes),
            notifyStreamer: true
        )
    }

    static func evictUnpinnedTexture(
        pinned: Bool, entryBytes: Int64?, poolBytes: Int64
    ) -> (removed: Bool, poolBytes: Int64) {
        if pinned { return (false, poolBytes) }
        guard let entryBytes else { return (false, poolBytes) }
        return (true, clampedSubtract(poolBytes, entryBytes))
    }

    enum GeometryConsume: Equatable {
        case refused // pinned or absent
        case removedWhole(poolBytes: Int64)
        case keptCpuFaces(poolBytes: Int64, evictOthersToCap: Int64?)
        case keptEntryRemovedOverCap(poolBytes: Int64)
    }

    static func consumeGeometry(
        pinned: Bool,
        present: Bool,
        keepCpuFacesForSkinning: Bool,
        cpuBytes: Int64,
        packedBytes: Int64,
        poolBytes: Int64,
        maxGeometryPoolBytes: Int64,
        maxRiggedGeometryPoolBytes: Int64
    ) -> GeometryConsume {
        if pinned || !present { return .refused }
        let total = cpuBytes + packedBytes
        if !keepCpuFacesForSkinning {
            return .removedWhole(poolBytes: clampedSubtract(poolBytes, total))
        }
        var bytes = poolBytes
        if packedBytes > 0 { bytes = clampedSubtract(bytes, packedBytes) }
        let riggedCap = min(maxGeometryPoolBytes, maxRiggedGeometryPoolBytes)
        if cpuBytes > riggedCap {
            return .keptEntryRemovedOverCap(
                poolBytes: clampedSubtract(bytes, cpuBytes)
            )
        }
        return .keptCpuFaces(poolBytes: bytes, evictOthersToCap: riggedCap)
    }

    struct ReadyRequest: Equatable {
        var id: String
        var priorityTier: Int
        var distanceSq: Float
        var generation: Int64
        var entryBytes: Int64
        var isActive: Bool
    }

    /// Lowest priority = highest tier, farthest, oldest generation.
    static func isLowerPriority(_ a: ReadyRequest, than b: ReadyRequest) -> Bool {
        if a.priorityTier != b.priorityTier { return a.priorityTier > b.priorityTier }
        if a.distanceSq != b.distanceSq { return a.distanceSq > b.distanceSq }
        return a.generation < b.generation
    }

    static func pollLowestPriority(
        _ queue: [ReadyRequest], excludeId: String?
    ) -> ReadyRequest? {
        var victim: ReadyRequest?
        for req in queue where req.id != excludeId {
            if victim == nil || isLowerPriority(req, than: victim!) {
                victim = req
            }
        }
        return victim
    }

    /// Bounded enqueue: returns surviving queue, tracked total, and
    /// evicted ids in eviction order (pool-evict + track-drop
    /// unless active, applied by caller).
    static func enqueueReadyBounded(
        queue: [ReadyRequest],
        trackedBytes: Int64,
        newRequest: ReadyRequest,
        maxReadyForGpuBytes: Int64
    ) -> (queue: [ReadyRequest], trackedBytes: Int64, evicted: [ReadyRequest]) {
        var queue = queue
        let prev = queue.first(where: { $0.id == newRequest.id })?.entryBytes ?? 0
        queue.removeAll(where: { $0.id == newRequest.id })
        queue.append(newRequest)
        var total = max(trackedBytes - prev + max(newRequest.entryBytes, 0), 0)
        let cap = max(maxReadyForGpuBytes, minPoolBytes)
        var evicted: [ReadyRequest] = []
        while total > cap {
            guard let victim = pollLowestPriority(queue, excludeId: newRequest.id)
            else { break }
            queue.removeAll(where: { $0.id == victim.id })
            total = clampedSubtract(total, max(victim.entryBytes, 0))
            evicted.append(victim)
        }
        return (queue, total, evicted)
    }

    /// Dispatch gate uses the UNclamped maxReady comparison.
    static func dispatchBlocked(readyBytes: Int64, maxReady: Int64) -> Bool {
        readyBytes >= maxReady
    }

    /// Top-down flip applies only to exact RGBA8 level-0 layouts.
    static func shouldFlipRows(width: Int, height: Int, level0Bytes: Int) -> Bool {
        height > 1 && level0Bytes == width * 4 * height
    }

    static func flippedRows(_ pixels: [UInt8], width: Int, height: Int) -> [UInt8] {
        guard shouldFlipRows(width: width, height: height, level0Bytes: pixels.count)
        else { return pixels }
        let row = width * 4
        var out: [UInt8] = []
        out.reserveCapacity(pixels.count)
        for y in stride(from: height - 1, through: 0, by: -1) {
            out.append(contentsOf: pixels[(y * row) ..< ((y + 1) * row)])
        }
        return out
    }

    static func useUintIndices(isEs3: Bool, vertexCount: Int) -> Bool {
        isEs3 && vertexCount > uintIndexVertexThreshold
    }

    static func clampedJoint(_ joint: Int, maxBoneIndex: Int) -> Float {
        Float(min(max(joint, 0), max(maxBoneIndex, 0)))
    }

    static func normalizedWeights(
        _ w: (Float, Float, Float, Float)
    ) -> (Float, Float, Float, Float) {
        let a = max(w.0, 0), b = max(w.1, 0), c = max(w.2, 0), d = max(w.3, 0)
        let sum = a + b + c + d
        if sum > 1e-5 {
            let inv = 1 / sum
            return (a * inv, b * inv, c * inv, d * inv)
        }
        return (1, 0, 0, 0)
    }
}
