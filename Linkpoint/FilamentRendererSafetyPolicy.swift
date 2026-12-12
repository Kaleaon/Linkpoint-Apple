// Linkpoint for iOS — Filament renderer crash-safety policy
// (mirror cycle 441, STAGED behind s896).
//
// Translation of Android PR70 merge
// 3e699e623f843035ee60ad4f77f5d713dfa8388f "fix(world): prevent
// Filament MaterialInstance, texture, and shadow cascade crashes"
// (4 files, +555/-88; parents 3409846b + 9fc84b79). Android facts
// pinned verbatim:
// - Crash 1 (issues #53/#48): RenderableManager
//   .getMaterialInstanceAt allocates a FRESH Java wrapper around
//   the same native handle per call, so active-set membership by
//   wrapper identity never matched and retired instances still
//   bound to a primitive were destroyed. Fix: collect native
//   handles (Long, 0 = null/destroyed via safeMaterialNativeObject
//   catching IllegalStateException) across ALL
//   getPrimitiveCount(ri) slots — drawn prims, HUD prims
//   (HudRenderer.collectActiveMaterialInstances now MutableSet
//   <Long>, primitiveCount not faces.indices), beacon primitives,
//   plus beaconMaterial handle only when !beaconUsesCustomFilamat.
//   Capacity hint drawn.size * 2. Materials.reclaimUnusedRetired
//   takes Set<Long>.
// - MaterialRetirementLogic.reclaimUnused (pure): empty retired
//   = 0, no batch call. Handle 0 = already destroyed: purge from
//   tracking (onRemoveRetired: also drop from the 4 retired lit/
//   masked/unlit/blend sets, add to purged identity set) WITHOUT
//   double-destroy. Handle not in active: remove + queue destroy.
//   Handle in active: keep retired until detached. Batch callback
//   fires when toDestroy OR stale-purged is non-empty (even if
//   toDestroy is empty): it first strips textureBindings slots
//   whose instance is in the purged set (dropping emptied entries),
//   then destroyMaterialInstance only for handles still non-zero.
//   Returns toDestroy count (purged zero-handles do not count).
// - Crash 2 (issue #38): a destroyed Texture left bound aborts at
//   commit(). TextureRebindLogic.rebindSlots (pure): nil/empty
//   slots = 0; dead instances (handle 0) are skipped untouched;
//   live slots rebind, then trackReplacement only when a real
//   replacement exists, then retireSlot (evicts cache key embedding
//   the old native handle — ABA guard); returns rebound count.
//   onBeforeDestroyTexture: replacement validated by
//   safeTextureNativeObject (destroyed replacement = no
//   replacement); target = valid replacement ?? white; use-flag
//   zeroed only when no valid replacement; tracking only when
//   replacement is neither white nor whiteCubemap. Projector:
//   live lit/masked instances get uProjMap = target, uUseProjector
//   0 when no valid replacement; currentProjectorTexture =
//   validReplacement; lastAppliedProjector cleared when nil.
// - Valid-texture filtering at instance creation: face() (1 slot,
//   uTexture/uUseTexture) and lit opaque / lit masked / lit
//   skinned (4 slots each: base, normal, MR, emissive) drop
//   destroyed textures to nil BEFORE keying (key handle 0), bind
//   white, use-flag 0, and track only the valid texture.
//   reproject(): active only when projector != nil AND texture
//   valid. destroy-all: destroyMaterialInstance only when the
//   handle is still non-zero.
// - WorldRenderer.refreshTextures re-resolves all 4 PBR slots via
//   gpuTextures.peekResident(id) ?? fetched texture AFTER fetching,
//   so an intra-frame preview-mip promotion on a shared UUID
//   cannot leave a destroyed handle in instanceForWithLabel.
// - Crash 3 (issue #49): syncSunShadows clamps cascades to 1...4
//   (clampedCascades) for shadowCascades AND the split-position
//   selection, and only calls setCascadeSplitPositions when
//   clamped > 1. The 3-element strictly-increasing split array
//   itself is pre-existing FilamentRenderPolicy behaviour PR70
//   tests (FILAMENT_CASCADE_SPLIT_ARRAY_LENGTH = 3; Filament reads
//   indices 0..2), not new PR70 code — pinned, not re-claimed.
// - New FilamentRendererSafetyTest.kt (+318): 9 tests over the
//   three crash paths (multi-primitive handle match incl. index 7,
//   zero-handle purge, source guards, eviction rebind, preview-mip
//   promotion re-track then eviction, dead-instance skip, resident
//   re-resolve guard, cascade splits over 6 inputs x cascades
//   -1...5, clamp guard).
//
// iOS parameters (translation, never Android/macOS copy):
// Filament on Metal via iosArm64/iosSimulatorArm64 XCFramework;
// handles are the C++ MaterialInstance*/Texture* pointers carried
// as UInt64 (0 = null/destroyed) across the Swift/C++ seam —
// wrapper identity is never the comparison, exactly as Android
// learned. Single-window touch shell: renderer-internal, safe
// areas/notch do not inset it. Strict lifecycle: collect/reclaim/
// rebind run on the render thread while the scene is foreground-
// active, before commit; backgrounding and memory warnings never
// destroy a still-bound instance — retirement waits for detach.
// No iOS Filament renderer wiring exists yet — contract + vectors
// only, no CAMetalLayer/Filament surface faked. Apple proof
// pending (no Xcode).

import Foundation

enum FilamentRendererSafetyPolicy {
    /// 0 is the null/destroyed native handle on every path.
    static let nullHandle: UInt64 = 0
    static let cascadeSplitArrayLength = 3
    static let minCascades = 1
    static let maxCascades = 4
    static let androidTestCount = 9

    /// safeMaterialNativeObject / safeTextureNativeObject: nil or
    /// already-destroyed wrapper yields 0, never a stale pointer.
    static func safeHandle(_ handle: UInt64?, destroyed: Bool) -> UInt64 {
        guard let handle, !destroyed else { return nullHandle }
        return handle
    }

    static func isValidTexture(_ handle: UInt64?, destroyed: Bool) -> Bool {
        safeHandle(handle, destroyed: destroyed) != nullHandle
    }

    /// Active handles across every primitive slot of every source
    /// (drawn, HUD, beacon); zero handles never enter the set.
    static func collectActiveHandles(
        primitiveSlotsPerRenderable: [[UInt64]],
        extraHandles: [UInt64] = []
    ) -> Set<UInt64> {
        var active = Set<UInt64>()
        for slots in primitiveSlotsPerRenderable {
            for handle in slots where handle != nullHandle {
                active.insert(handle)
            }
        }
        for handle in extraHandles where handle != nullHandle {
            active.insert(handle)
        }
        return active
    }

    /// Beacon material joins the active set only in the
    /// non-custom-filamat case, and only with a live handle.
    static func beaconMaterialHandle(_ handle: UInt64,
                                     usesCustomFilamat: Bool) -> UInt64? {
        if usesCustomFilamat || handle == nullHandle { return nil }
        return handle
    }

    struct ReclaimPlan: Equatable {
        var keptRetired: [UInt64]
        var purgedZeroHandle: [UInt64]
        var toDestroy: [UInt64]
        var batchCallbackFires: Bool
        var reclaimedCount: Int { toDestroy.count }
    }

    /// MaterialRetirementLogic.reclaimUnused, handle-level.
    static func reclaimUnused(retired: [UInt64],
                              active: Set<UInt64>) -> ReclaimPlan {
        var kept: [UInt64] = []
        var purged: [UInt64] = []
        var destroy: [UInt64] = []
        for handle in retired {
            if handle == nullHandle {
                purged.append(handle)
            } else if !active.contains(handle) {
                destroy.append(handle)
            } else {
                kept.append(handle)
            }
        }
        return ReclaimPlan(
            keptRetired: kept,
            purgedZeroHandle: purged,
            toDestroy: destroy,
            batchCallbackFires: !destroy.isEmpty || !purged.isEmpty
        )
    }

    /// Batch destroy re-checks each handle: only still-live
    /// instances reach destroyMaterialInstance.
    static func destroyableHandles(_ handles: [UInt64],
                                   destroyed: Set<UInt64>) -> [UInt64] {
        handles.filter { $0 != nullHandle && !destroyed.contains($0) }
    }

    struct BoundSlot: Equatable {
        var instanceHandle: UInt64
        var textureParam: String
        var useFlagParam: String?
    }

    struct RebindPlan: Equatable {
        var rebound: [BoundSlot]
        var skippedDead: [BoundSlot]
        var tracksReplacement: Bool
        var reboundCount: Int { rebound.count }
    }

    /// TextureRebindLogic.rebindSlots: dead instances skipped
    /// untouched; live slots rebind (+ track replacement only
    /// when one exists, + retire) in slot order.
    static func rebindSlots(_ slots: [BoundSlot]?,
                            hasReplacement: Bool) -> RebindPlan {
        guard let slots, !slots.isEmpty else {
            return RebindPlan(rebound: [], skippedDead: [],
                              tracksReplacement: false)
        }
        var rebound: [BoundSlot] = []
        var skipped: [BoundSlot] = []
        for slot in slots {
            if slot.instanceHandle == nullHandle {
                skipped.append(slot)
            } else {
                rebound.append(slot)
            }
        }
        return RebindPlan(rebound: rebound, skippedDead: skipped,
                          tracksReplacement: hasReplacement && !rebound.isEmpty)
    }

    struct ReplacementPlan: Equatable {
        var targetIsWhitePlaceholder: Bool
        var clearUseFlag: Bool
        var trackReplacement: Bool
    }

    /// onBeforeDestroyTexture replacement validation: a destroyed
    /// replacement counts as none; white/whiteCubemap targets are
    /// bound but never tracked.
    static func replacementPlan(replacementHandle: UInt64?,
                                replacementDestroyed: Bool,
                                replacementIsWhite: Bool,
                                replacementIsWhiteCubemap: Bool)
        -> ReplacementPlan {
        let valid = isValidTexture(replacementHandle,
                                   destroyed: replacementDestroyed)
        return ReplacementPlan(
            targetIsWhitePlaceholder: !valid,
            clearUseFlag: !valid,
            trackReplacement: valid && !replacementIsWhite
                && !replacementIsWhiteCubemap
        )
    }

    /// Texture slots validated before keying/binding per factory.
    static let validatedSlotsByFactory: [String: [String]] = [
        "face": ["uTexture"],
        "litOpaque": ["texture", "normalTexture", "mrTexture",
                      "emissiveTexture"],
        "litMasked": ["texture", "normalTexture", "mrTexture",
                      "emissiveTexture"],
        "litSkinned": ["baseColorMap", "normalMap", "mrMap",
                       "emissiveMap"],
    ]

    /// Key handle for a possibly-destroyed texture: 0 when invalid
    /// (bind white, use-flag 0, track nothing).
    static func keyHandle(textureHandle: UInt64?,
                          destroyed: Bool) -> UInt64 {
        safeHandle(textureHandle, destroyed: destroyed)
    }

    /// reproject(): active only with a projector AND valid texture.
    static func projectorActive(hasProjector: Bool,
                                textureHandle: UInt64?,
                                textureDestroyed: Bool) -> Bool {
        hasProjector && isValidTexture(textureHandle,
                                       destroyed: textureDestroyed)
    }

    /// Resident re-resolve: peekResident(id) wins when an id is
    /// present; the originally fetched texture is the fallback.
    static func resolveResident(hasId: Bool,
                                residentHandle: UInt64?,
                                fetchedHandle: UInt64?) -> UInt64? {
        if hasId, let residentHandle { return residentHandle }
        return fetchedHandle
    }

    /// The 4 PBR slots re-resolved before instance creation.
    static let residentSlots = ["liveTex", "liveNormalTex",
                                "liveMrTex", "liveEmissiveTex"]

    struct ShadowPlan: Equatable {
        var clampedCascades: Int
        var setsSplitPositions: Bool
        var splitArrayLength: Int
    }

    /// syncSunShadows: clamp 1...4 first, splits only when > 1.
    static func shadowPlan(cascades: Int) -> ShadowPlan {
        let clamped = min(max(cascades, minCascades), maxCascades)
        return ShadowPlan(clampedCascades: clamped,
                          setsSplitPositions: clamped > 1,
                          splitArrayLength: cascadeSplitArrayLength)
    }
}
