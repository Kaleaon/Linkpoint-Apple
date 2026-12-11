// Linkpoint for iOS — SceneStore dirty-scan / motion-split policy
// (mirror cycle 443, STAGED behind s896).
//
// Translation of Android PR66 merge
// 43b637ee46a85ad5c50da21acb7c89cdeb6f6890 "perf(scene): gate
// media/water scans on dirty updates and split structural vs motion
// versions" (15 files, +835/-57; parents e46dd861 + 0f909b94).
// PR77's later SceneStore/BackgroundFramePrepWorker delta was
// already mirrored in cycle 435 and is NOT re-mirrored here.
//
// Android facts pinned verbatim:
// - SceneStore.version bumps on every change; NEW structuralVersion
//   bumps only on topology/appearance/media/override/texture-bearing
//   updates, never texture-free motion. process(): non-object
//   message returns early (no bump); otherwise version += 1 once
//   per packet and structuralVersion += 1 once iff any Full, any
//   Killed-that-removed, or any Motion with textures != nil.
//   Direct mutators bump BOTH: applyObjectOwner (only on change),
//   generic replace (only if present), clear, putForTest, avatar
//   appearance/animation/hover (hover only if changed),
//   applyObjectMedia, applyOverride. NeedsFull / unknown-motion
//   (request-full) bump version only.
// - MotionConsumer {FILAMENT, GLES}; one BoundedMotionQueue each,
//   MAX_DIRTY_MOTION_IDS = 2_048. addAll: empty no-op; once
//   overflowed, further adds ignored; exceeding 2_048 distinct ids
//   clears the set and sets overflowed. drain: overflow ->
//   (empty, true) and resets; empty -> (empty, false); else ids
//   (set order) and clears. clear() resets both. Motion enqueues
//   root + linkset descendants to depth 8 (updateSpatialSubtree
//   frontier, depth++ < 8) into BOTH queues, even texture-bearing.
// - Dirty sets: dirtyMediaLocalIds, dirtyWaterLocalIds,
//   killedFullIds. recordMediaAndWaterDirty(prev, next) on Full /
//   replace / putForTest only (never Motion): prev fullId replaced
//   by a different fullId -> killed. Media dirty iff prev == nil
//   ? next.mediaVersion != nil : version changed OR (fullId
//   changed AND next.mediaVersion != nil). Water dirty iff
//   prev == nil ? next.text != nil : text changed OR attachment
//   link changed (parentId/attachmentPoint/isAvatar) OR fullId
//   changed. Attachment-link change also dirties descendants to
//   depth 8 that have text != nil. Identical re-delivery dirties
//   nothing. Killed: removes both dirty entries, adds fullId to
//   killed. clear() empties all three sets + motion queues.
//   drainDirtyObjects removes ids and drops ids no longer present.
//   requeueDirty{Media,Water} only if object still exists.
//   markAllMediaDirty: every loaded object with mediaVersion != nil.
// - ViewerSession.checkObjectMedia(killed): prune killed media
//   impls FIRST (O(k), replaces full pruneMediaImpls scan), then
//   ObjectMedia cap absent -> return WITHOUT draining; drain;
//   empty -> return. Per dirty object, in drain order: launch cap
//   reached / fetch already active / cooldown -> requeue; missing
//   fullId / unparsable version / not newer -> skip, no requeue;
//   else launch. Cap arrival (caps fetch contains ObjectMedia):
//   markAllMediaDirty() then checkObjectMedia() immediately.
// - checkWaterPrimMarkers(killed): prune killed from waterPrims
//   map + tracker.removeAll FIRST, then drain; empty -> return
//   (full-scene live-set prune deleted). Per dirty object: no
//   fullId -> skip; not marker and not tracked -> skip; attached =
//   attachmentPoint != 0 || attachmentRoot != nil; tracker.note(
//   id, isMarker, eligible = !attached && !isAvatar); Fetch with
//   no circuit or launch cap reached -> requeue (note already
//   recorded); else markFetched + RequestObjectPropertiesFamily.
//   WaterPrimTracker.removeAll: empty no-op, else subtract set.
//   Object-message path: drainKilledFullIds() once, pass to both.
// - structuralVersion consumers (was version): OutfitBomDialogs
//   remember(selfId, structuralVersion); BackgroundFramePrepWorker
//   versionAtStart; BackgroundAssetCache prefetch gate; both
//   renderers' sync gate, bgPrep consumeIfFresh key, GLES retained
//   draw-cache key. 200 pure opaque motion packets: draw cache
//   reuseHits 200 / rebuildCount 1, prep snapshot still fresh.
// - Filament WorldRenderer: drain FILAMENT every frame, overflow
//   -> forceSync; sync iff structural changed / force / pending
//   streams past interval (policy gate unchanged); syncObjects(
//   now, dt) passes REAL dt to updatePoses (was 0f) and sets
//   posesUpdatedThisFrame so updateAvatarsEveryFrame skips its
//   second updatePoses; else non-empty motion -> O(k)
//   patchMovedDrawnTransforms, no texture/PBR resolve. Patch:
//   effectiveLodFactor = max(lodFactor * lodScaleMultiplier,
//   0.25); avatar or animesh-with-rigged -> world transform,
//   scale (1,1,1); owner-avatar attachment not in animatedDrawnIds
//   -> attachmentWorldTransform (animated ones skipped, per-frame
//   path owns them); else world transform + abs(scale), and mesh
//   with meshLod whose desired LOD (distance, meshRadius,
//   effectiveLodFactor) changed -> forceSync for next sync.
// - GLES renderer (Android-only; no iOS GLES surface): drain GLES,
//   overflow -> forceSync; full sync iff force / structural
//   changed / >200_000_000 ns since last; else patch in place
//   (shared model matrix), invalidate retained draw cache iff a
//   moved object hasTransparentFace or mesh LOD changed (LOD also
//   forceSync; radius = max(abs(scale), 0.5), attachments floored
//   at AVATAR_ATTACHMENT_MIN_RADIUS). GlesDrawnObject gains
//   hasTransparentFace, reset per drawn object each rebuild pass,
//   set when isTransparent = !useAlphaMask && (alpha < 0.98 ||
//   (!bomClearAlphaSkin && tex.hasAlpha)).
// - Tests: SceneStoreMotionVersionTest +216 (depth-8 chain 1..9,
//   structural bump matrix, 2_048+20 overflow, 10k objects / 200
//   packets < 0.50 ms/packet), ObjectMediaTest +55, WaterPrimTest
//   +46, AdaptiveOptimizationPipelineTest +122, override/hover
//   structural assertions +2/+2.
//
// iOS translation (parameters, never a copy): iOS has NO
// SceneStore, NO Filament/Metal world renderer wiring, and its
// BackgroundFramePrepWorker keys on SceneCullIndex.version — so
// this policy is honestly UNWIRED. The FILAMENT queue is the one
// the future Metal renderer drains; GLES is retained only as the
// shared-core contract name (base candidate, U-67 untouched) and
// must not be drained by any iOS shell. Touch/single-window/
// safe-area/lifecycle parameters do not change this policy; on
// backgrounding the queues simply stop draining (overflow then
// forces one structural sync on foreground — Android semantics).
// No protocol behaviour invented. Apple proof pending (no Xcode).

import Foundation

enum SceneDirtyMotionPolicy {
    static let maxDirtyMotionIds = 2_048
    static let linksetDepthLimit = 8
    static let minEffectiveLodFactor: Float = 0.25
    static let glesFullSyncIntervalNanos: Int64 = 200_000_000
    static let transparentAlphaThreshold: Float = 0.98
    static let meshRadiusFloor: Float = 0.5

    enum MotionConsumer: CaseIterable {
        case filament // iOS: drained by the future Metal renderer
        case gles     // contract name only; no iOS GLES surface
    }

    struct MotionDirtyBatch: Equatable {
        var localIds: [Int64]
        var overflowed: Bool
        static let empty = MotionDirtyBatch(localIds: [], overflowed: false)
        static let overflow = MotionDirtyBatch(localIds: [], overflowed: true)
    }

    /// Bounded distinct-id queue; overflow is sticky until drained.
    final class BoundedMotionQueue {
        private let lock = NSLock()
        private var ids: Set<Int64> = []
        private var overflowed = false
        let maxIds: Int
        init(maxIds: Int = SceneDirtyMotionPolicy.maxDirtyMotionIds) {
            self.maxIds = maxIds
        }
        func addAll(_ movedIds: [Int64]) {
            if movedIds.isEmpty { return }
            lock.lock(); defer { lock.unlock() }
            if overflowed { return }
            for id in movedIds {
                ids.insert(id)
                if ids.count > maxIds {
                    ids.removeAll()
                    overflowed = true
                    return
                }
            }
        }
        func drain() -> MotionDirtyBatch {
            lock.lock(); defer { lock.unlock() }
            if overflowed {
                overflowed = false
                ids.removeAll()
                return .overflow
            }
            if ids.isEmpty { return .empty }
            let out = Array(ids)
            ids.removeAll()
            return MotionDirtyBatch(localIds: out, overflowed: false)
        }
        func clear() {
            lock.lock(); defer { lock.unlock() }
            ids.removeAll()
            overflowed = false
        }
    }

    /// Version-split bookkeeping for one process() packet / mutator.
    struct VersionSplit: Equatable {
        var version: Int64 = 0
        var structuralVersion: Int64 = 0
        /// One object packet: version always +1; structural +1 iff
        /// any Full / removed-Killed / texture-bearing Motion.
        mutating func applyPacket(structuralChanged: Bool) {
            if structuralChanged { structuralVersion += 1 }
            version += 1
        }
        /// Direct mutator (owner/replace/clear/putForTest/avatar/
        /// media/override): both +1. Callers gate no-change cases.
        mutating func applyStructuralMutator() {
            structuralVersion += 1
            version += 1
        }
    }

    static func packetIsStructural(hasFull: Bool, hasRemovedKilled: Bool,
                                   hasTextureBearingMotion: Bool) -> Bool {
        hasFull || hasRemovedKilled || hasTextureBearingMotion
    }

    /// Root + descendants to depth 8, Android frontier order.
    static func motionExpansion(root: Int64,
                                children: [Int64: [Int64]]) -> [Int64] {
        var out: [Int64] = [root]
        var frontier = children[root] ?? []
        var depth = 0
        while !frontier.isEmpty && depth < linksetDepthLimit {
            depth += 1
            var next: [Int64] = []
            for cid in frontier {
                out.append(cid)
                next.append(contentsOf: children[cid] ?? [])
            }
            frontier = next
        }
        return out
    }

    struct ObjectFacts: Equatable {
        var localId: Int64
        var fullId: UUID?
        var mediaVersion: String?
        var text: String?
        var parentId: Int64
        var attachmentPoint: Int
        var isAvatar: Bool
    }

    struct DirtyRecord: Equatable {
        var mediaDirty: Bool
        var waterDirty: Bool
        var killedFullId: UUID?
        var attachmentLinkChanged: Bool
    }

    static func recordDirty(prev: ObjectFacts?, next: ObjectFacts) -> DirtyRecord {
        var killed: UUID? = nil
        if let p = prev?.fullId, p != next.fullId { killed = p }
        let mediaDirty: Bool
        if let prev {
            mediaDirty = prev.mediaVersion != next.mediaVersion
                || (prev.fullId != next.fullId && next.mediaVersion != nil)
        } else {
            mediaDirty = next.mediaVersion != nil
        }
        let linkChanged = prev != nil && (prev!.parentId != next.parentId
            || prev!.attachmentPoint != next.attachmentPoint
            || prev!.isAvatar != next.isAvatar)
        let waterDirty: Bool
        if let prev {
            waterDirty = prev.text != next.text || linkChanged
                || prev.fullId != next.fullId
        } else {
            waterDirty = next.text != nil
        }
        return DirtyRecord(mediaDirty: mediaDirty, waterDirty: waterDirty,
                           killedFullId: killed,
                           attachmentLinkChanged: linkChanged)
    }

    /// Descendants (depth <= 8) with text, dirtied on link change.
    static func waterDescendants(root: Int64, children: [Int64: [Int64]],
                                 hasText: [Int64: Bool]) -> [Int64] {
        var out: [Int64] = []
        var frontier = children[root] ?? []
        var depth = 0
        while !frontier.isEmpty && depth < linksetDepthLimit {
            depth += 1
            var next: [Int64] = []
            for cid in frontier {
                if hasText[cid] == true { out.append(cid) }
                next.append(contentsOf: children[cid] ?? [])
            }
            frontier = next
        }
        return out
    }

    /// Drain: ids are removed; ids no longer present are dropped.
    static func drainDirty(ids: inout Set<Int64>,
                           present: Set<Int64>) -> [Int64] {
        if ids.isEmpty { return [] }
        let out = ids.filter { present.contains($0) }
        ids.removeAll()
        return Array(out)
    }

    static func requeue(id: Int64, into ids: inout Set<Int64>,
                        present: Set<Int64>) {
        if present.contains(id) { ids.insert(id) }
    }

    static func markAllMediaDirty(objects: [ObjectFacts]) -> Set<Int64> {
        Set(objects.filter { $0.mediaVersion != nil }.map { $0.localId })
    }

    enum MediaAction: Equatable { case launch, requeue, skip }
    /// Per dirty object, after cap-present drain. Cap-absent returns
    /// before draining (caller); killed prune happens before that.
    static func mediaAction(launched: Int, launchCap: Int,
                            hasFullId: Bool, versionParses: Bool,
                            isNewer: Bool, fetchActive: Bool,
                            inCooldown: Bool) -> MediaAction {
        if launched >= launchCap { return .requeue }
        if !hasFullId || !versionParses || !isNewer { return .skip }
        if fetchActive || inCooldown { return .requeue }
        return .launch
    }

    enum WaterAction: Equatable { case fetch, requeue, skip, none }
    /// noteEvent: 0 = None, 1 = Fetch, 2 = Clear (tracker-owned).
    static func waterAction(hasFullId: Bool, isMarker: Bool,
                            isTracked: Bool, noteEvent: Int,
                            hasCircuit: Bool, launched: Int,
                            launchCap: Int) -> WaterAction {
        if !hasFullId { return .skip }
        if !isMarker && !isTracked { return .skip }
        if noteEvent != 1 { return .none }
        if !hasCircuit || launched >= launchCap { return .requeue }
        return .fetch
    }

    static func waterEligible(attachmentPoint: Int, hasAttachmentRoot: Bool,
                              isAvatar: Bool) -> Bool {
        let attached = attachmentPoint != 0 || hasAttachmentRoot
        return !attached && !isAvatar
    }

    static func trackerRemoveAll(marked: inout Set<UUID>,
                                 killed: Set<UUID>) {
        if killed.isEmpty { return }
        marked.subtract(killed)
    }

    enum FrameAction: Equatable {
        case structuralSync, patchMotion, idle
    }
    /// Filament/Metal frame gate. Overflow forces sync (caller sets
    /// forceSync); posesUpdated is true iff structuralSync ran, so
    /// the per-frame avatar pass must skip its second pose update.
    static func filamentFrame(structuralChanged: Bool, forceSync: Bool,
                              motionOverflowed: Bool, motionCount: Int,
                              syncGateAllows: Bool) -> FrameAction {
        if syncGateAllows && (structuralChanged || forceSync
            || motionOverflowed) {
            return .structuralSync
        }
        if motionCount > 0 { return .patchMotion }
        return .idle
    }

    /// GLES frame gate (Android contract; unused on iOS).
    static func glesFrame(structuralChanged: Bool, forceSync: Bool,
                          motionOverflowed: Bool, motionCount: Int,
                          nanosSinceSync: Int64) -> FrameAction {
        if forceSync || motionOverflowed || structuralChanged
            || nanosSinceSync > glesFullSyncIntervalNanos {
            return .structuralSync
        }
        if motionCount > 0 { return .patchMotion }
        return .idle
    }

    enum PatchKind: Equatable {
        case avatarUnitScale, attachment, animatedSkip, plainAbsScale
    }
    static func filamentPatchKind(isAvatar: Bool, isAnimesh: Bool,
                                  hasRiggedDecoded: Bool,
                                  hasOwnerAvatar: Bool,
                                  inAnimatedDrawn: Bool) -> PatchKind {
        if isAvatar || (isAnimesh && hasRiggedDecoded) {
            return .avatarUnitScale
        }
        if hasOwnerAvatar {
            return inAnimatedDrawn ? .animatedSkip : .attachment
        }
        return .plainAbsScale
    }

    static func effectiveLodFactor(lodFactor: Float,
                                   lodScaleMultiplier: Float) -> Float {
        max(lodFactor * lodScaleMultiplier, minEffectiveLodFactor)
    }

    /// Mesh LOD change during patch -> force next structural sync
    /// (GLES also invalidates retained draw cache).
    static func lodChanged(isMesh: Bool, hasMeshLod: Bool,
                           desiredLod: String?,
                           currentLod: String?) -> Bool {
        isMesh && hasMeshLod && desiredLod != currentLod
    }

    static func glesMeshRadius(scale: (Float, Float, Float),
                               hasOwnerAvatar: Bool,
                               attachmentMinRadius: Float) -> Float {
        let raw = max(abs(scale.0), abs(scale.1), abs(scale.2),
                      meshRadiusFloor)
        return hasOwnerAvatar ? max(raw, attachmentMinRadius) : raw
    }

    static func isTransparentFace(useAlphaMask: Bool, alpha: Float,
                                  bomClearAlphaSkin: Bool,
                                  texHasAlpha: Bool) -> Bool {
        !useAlphaMask && (alpha < transparentAlphaThreshold
            || (!bomClearAlphaSkin && texHasAlpha))
    }
}
