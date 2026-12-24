// Linkpoint for iOS — GPU texture memory eviction (design §6).
//
// Swift mirror of the Android trunk's eviction policy
// (Linkpoint-Android remote main 158606e0, sessions 231/232/233):
// `TextureEviction.kt` (DEFAULT_BUDGET_BYTES 256 MiB trunk default,
// selectVictims oldest-first never-used-this-frame, gpuBytes exact
// mip-chain sum) + the `GpuTextures` integration (frame counter,
// lastUsed/bytes accounting, evictFor on upload,
// textureCount/textureBytesUsed diagnostics).
//
// THE VIEWER DOES NOT DO THIS (spec-capture browser-task:e1b3487a,
// pinned cf58687 — read before "fixing" anything here):
// - Under pressure the viewer raises discard levels (mip shedding
//   via `LLImageGL::scaleDown()`, driven by virtual size /
//   on-screen state / discard bias; `llviewertexture.cpp:3035`,
//   `llviewertexturelist.cpp:901` at cf58687). Whole-texture
//   deletion is only a lazy flush (refs <= 3, lastReferenced
//   > 30 s). The trunk uploads each texture as one immutable
//   Filament texture with its full RGBA8 mip chain, so it has no
//   re-upload-at-lower-discard path — whole-texture eviction under
//   a byte budget is the trunk's translation, a DELIBERATE trunk
//   deviation, recorded in the design, not a parity miss to chase
//   silently. This iOS mirror keeps the same deviation.
// - `llviewertexturemanager.cpp` does NOT exist (header-only static
//   interface in `llviewertexture.h:619`); `setCachedRawImage` does
//   not exist at cf58687. Do not go looking for either.
// - Budget formula (viewer, `llviewertexture.cpp:483`):
//   RenderMaxVRAMBudget 0 = autodetect, budget = max(1024, VRAM/2)
//   MB, target = max(min(budget - 512, budget x 0.8), 768 MB).
//   The trunk default (256 MiB) is NOT a viewer value — the trunk
//   has no GPU VRAM detection to feed the formula. The formula is
//   implemented here as `viewerBudgetMB` / `viewerTargetMB` so the
//   numbers are pinned and testable, but the store runs on the
//   trunk default until the renderer can report real VRAM.
// - LOD thresholds {0.03, 0.06, 0.24, 3.0}, RenderVolumeLODFactor
//   1.0, no hysteresis, rigged NOT excluded from culling — the LOD
//   policy (selectMeshLod resolver + MeshFetcher wiring) is a LATER
//   chunk, not this one; nothing here pre-empts it.
// - No generic object-count cap exists in the viewer.
//
// iOS PARAMETERS (translation, never a copy of Android):
// - Touch input, single-window phone/tablet form factor, safe
//   areas, strict app lifecycle and background limits — so the
//   store adds `evictAllUnusedThisFrame()`, driven by
//   `didReceiveMemoryWarning` (see SessionBridge), as an
//   ADDITIONAL eviction trigger alongside the budget rule, and
//   never does background texture work: no background sessions,
//   no uploads while suspended; the store is drained on logout.
// - No macOS code: this file is iOS only. macOS gets its own
//   translation in linkpoint-mac (different parameters — mouse +
//   keyboard, multi-window, menu bar — a memory-warning trigger
//   does not exist there the same way).
//
// WHAT THIS FILE IS (and is not):
// - `TextureEviction` is the pure policy: no Filament, no UIKit,
//   Foundation only. It answers "which textures go, in what
//   order" and "how many bytes does this mip chain cost".
// - `GpuTextureStore` is the per-session accounting layer the
//   renderer calls: frame counter, lastUsed/bytes maps, used-this-
//   frame set, evict-on-upload, texture count/bytes diagnostics,
//   cleared on logout. It holds NO Filament texture objects yet —
//   the Filament world view does not exist in this shell, so the
//   store tracks ids + bytes and returns the evicted ids; the
//   renderer remainder owns the actual `destroyTexture` call for
//   each returned id (see the TODO(first-Xcode-build) pins).
// - The store is per-session state: a texture never survives
//   logout into the next region (SessionBridge.clearTextures).

import Foundation

/// GPU texture memory eviction policy — pure Swift mirror of
/// `TextureEviction` (Linkpoint-Android `core/.../image/
/// TextureEviction.kt`, sessions 231/232/233).
enum TextureEviction {
    /// Trunk default budget, 256 MiB. NOT a viewer value: the
    /// viewer's autodetect formula is `budget = max(1024, VRAM/2)`
    /// MB with a 768 MB floor (`llviewertexture.cpp:483`), and the
    /// trunk has no GPU VRAM detection to feed it. Recorded as
    /// tunable, not hard-wired as parity.
    static let defaultBudgetBytes: Int64 = 256 * 1024 * 1024

    /// One uploaded texture as the policy sees it.
    struct Entry: Equatable {
        let id: UUID
        let bytes: Int64
        let lastUsedFrame: Int64
    }

    /// Victims to evict, oldest-used first, so that admitting
    /// `incomingBytes` keeps the total at or under `budgetBytes`.
    /// Entries in `usedThisFrame` are never returned. Returns an
    /// empty list when the projected total is already within
    /// budget. When the incoming texture alone exceeds the budget,
    /// every eligible entry is returned and the texture is still
    /// admitted (the viewer likewise never refuses a texture, it
    /// only sheds mips — after evicting everything else eligible).
    ///
    /// `sorted(by:)` is stable in Swift, so equal `lastUsedFrame`
    /// keeps insertion order and the choice is deterministic —
    /// the same guarantee Kotlin's `sortedBy` gives the trunk.
    static func selectVictims(
        entries: [Entry],
        incomingBytes: Int64,
        budgetBytes: Int64,
        usedThisFrame: Set<UUID>
    ) -> [UUID] {
        var over = entries.reduce(0) { $0 + $1.bytes } + incomingBytes - budgetBytes
        guard over > 0 else { return [] }
        var victims: [UUID] = []
        for entry in entries.sorted(by: { $0.lastUsedFrame < $1.lastUsedFrame }) {
            guard over > 0 else { break }
            guard !usedThisFrame.contains(entry.id) else { continue }
            victims.append(entry.id)
            over -= entry.bytes
        }
        return victims
    }

    /// Exact GPU bytes of an uploaded texture: the sum of its
    /// RGBA8 mip levels. `levelSizes` are the byte sizes of each
    /// mip level, base level first — the trunk's `TextureData.levels`
    /// are RGBA8, so this IS the viewer's `getMipBytes` sum.
    static func gpuBytes(levelSizes: [Int]) -> Int64 {
        levelSizes.reduce(0) { $0 + Int64($1) }
    }

    /// The viewer's autodetect budget (`llviewertexture.cpp:483`):
    /// `budget = max(1024, VRAM/2)` MB. `vramMB` is the detected
    /// GPU memory in MiB; a RenderMaxVRAMBudget of 0 means
    /// autodetect, i.e. this formula. Pinned here for the test
    /// vectors — the store does NOT use it yet (no VRAM detection
    /// on iOS in this shell; see `defaultBudgetBytes`).
    static func viewerBudgetMB(vramMB: Int64) -> Int64 {
        max(1024, vramMB / 2)
    }

    /// The viewer's eviction target (`llviewertexture.cpp:483`):
    /// `target = max(min(budget - 512, budget x 0.8), 768 MB)`.
    /// The viewer sheds mips until usage is at or under this, not
    /// under the full budget — the trunk evicts whole textures to
    /// the full budget instead (deliberate deviation, see header).
    static func viewerTargetMB(budgetMB: Int64) -> Int64 {
        max(min(budgetMB - 512, budgetMB * 4 / 5), 768)
    }
}

/// Per-session GPU texture accounting + eviction, mirroring
/// Android's `GpuTextures` (`app/.../world/GpuTextures.kt`) in iOS
/// parameters. The renderer calls `beginFrame()` once per frame,
/// `noteUpload(id:levelSizes:)` when a decoded texture is uploaded
/// (returns the ids to destroy — the caller owns the Filament
/// destroy), and `markUsed(id:)` when a texture is bound for a
/// draw. `textureCount` / `textureBytesUsed` are the diagnostics
/// the connected view shows; the store is cleared on logout.
///
/// Threading: the renderer calls this from the render thread in
/// the full app; this shell has no renderer yet, so the store is
/// deliberately a plain class with no synchronisation — the
/// renderer remainder owns the serialisation (TODO, first
/// Filament view). SessionBridge touches it only from @MainActor.
final class GpuTextureStore {
    /// Uploaded textures currently held, for diagnostics.
    var textureCount: Int { bytes.count }
    /// Exact GPU bytes currently held (sum of the uploaded mip
    /// chains).
    var textureBytesUsed: Int64 { bytesUsed }

    private var lru = IndexedLRU<UUID>()
    private var bytes: [UUID: Int64] = [:]
    private var usedThisFrame: Set<UUID> = []
    private var frame: Int64 = 0
    private var bytesUsed: Int64 = 0
    /// The budget this store evicts against. Defaults to the
    /// trunk default; the renderer may raise it once it can
    /// report real VRAM (see `TextureEviction.viewerBudgetMB`).
    var budgetBytes: Int64 = TextureEviction.defaultBudgetBytes

    /// Called once per frame so a burst of arrivals does not
    /// stall one frame. Mirrors `GpuTextures.beginFrame`.
    func beginFrame() {
        usedThisFrame.removeAll()
        frame += 1
    }

    /// Mark a texture used this frame — called when it is bound
    /// for a draw. A texture used this frame is never evicted.
    func markUsed(id: UUID) {
        // Mirror cycle 1021 (Android 859c4e17): unbinding
        // a surface showing a BoM slot must not LRU-touch
        // or used-this-frame-protect a stale sentinel
        // entry, or it evades eviction indefinitely even
        // though get/peek refuse it. Null id likewise.
        // iOS keys no media textures through this store,
        // so no media exception applies; blank/invisible
        // stay resident; removal paths stay unguarded.
        if SharedRenderPoolNullIdPolicy
            .isNonFetchableTextureId(id) { return }
        guard bytes[id] != nil else { return }
        lru.touch(id)
        usedThisFrame.insert(id)
    }

    /// Record an upload and evict least-recently-used textures not
    /// used this frame until admitting it fits the budget.
    /// Returns the evicted ids, oldest-used first — the caller
    /// destroys the Filament texture for each (TODO, first
    /// Filament view: no Filament texture exists in this shell yet,
    /// so today the ids are accounting-only and the return value
    /// is what the test vectors pin). A single texture larger than
    /// the whole budget is still admitted, after evicting
    /// everything else eligible.
    @discardableResult
    func noteUpload(id: UUID, levelSizes: [Int]) -> [UUID] {
        // Mirror cycle 1021 (Android 859c4e17): a BoM/null
        // id never names a fetchable asset, so it is never
        // admitted to GPU residency accounting (no LRU
        // insert/touch, no used-this-frame protection).
        if SharedRenderPoolNullIdPolicy
            .isNonFetchableTextureId(id) { return [] }
        let incoming = TextureEviction.gpuBytes(levelSizes: levelSizes)
        let evicted = evictFor(incomingBytes: incoming)
        if let previousBytes = bytes.updateValue(incoming, forKey: id) {
            bytesUsed -= previousBytes
        }
        lru.insertOrTouch(id)
        usedThisFrame.insert(id)
        bytesUsed += incoming
        return evicted
    }

    /// Session 1896 (Android c074f03a): used-this-frame
    /// protection never applies to a null/BoM id, even
    /// if a stale sentinel somehow sits in the active
    /// set; blank/invisible/ordinary ids stay protected.
    private func isProtectedThisFrame(_ id: UUID) -> Bool {
        SharedRenderPoolNullIdPolicy.isActiveFrameProtected(
            id, activeIds: usedThisFrame
        )
    }

    /// Evict least-recently-used textures not used this frame until
    /// admitting `incomingBytes` fits the budget. The budget-rule
    /// trigger, called from `noteUpload`.
    @discardableResult
    func evictFor(incomingBytes: Int64) -> [UUID] {
        var over = bytesUsed + incomingBytes - budgetBytes
        guard over > 0 else { return [] }
        var victims: [UUID] = []
        lru.evictOldest { id in
            guard over > 0 else { return .stop }
            if isProtectedThisFrame(id) { return .skip }
            let removedBytes = bytes.removeValue(forKey: id) ?? 0
            bytesUsed -= removedBytes
            over -= removedBytes
            victims.append(id)
            return .remove
        }
        return victims
    }

    /// iOS-only additional trigger: evict everything not used this
    /// frame. Called from `didReceiveMemoryWarning` (see
    /// SessionBridge) — the OS is telling us memory is scarce, so
    /// the budget rule is not the binding constraint any more.
    /// Textures used this frame stay (they are on screen now);
    /// everything else goes, and the next frame re-uploads on
    /// demand through the fetcher. Returns the evicted ids.
    @discardableResult
    func evictAllUnusedThisFrame() -> [UUID] {
        // Walk from the LRU head so victims are already in oldest-used
        // order, matching the budget rule without copying or sorting.
        var victims: [UUID] = []
        lru.evictOldest { id in
            if isProtectedThisFrame(id) { return .skip }
            bytesUsed -= bytes.removeValue(forKey: id) ?? 0
            victims.append(id)
            return .remove
        }
        return victims
    }

    /// Flush-gated unreferenced eviction (mirror cycle 968,
    /// Android PR #3702): the caller destroys the returned
    /// ids, so destruction must not proceed until Filament
    /// has flushed -- a texture still referenced by an
    /// in-flight frame must not be destroyed under it. No
    /// victims means no flush (Android returns before
    /// flushing when its eviction set is empty); a flush
    /// timeout (`false`) defers the whole eviction and
    /// preserves resident accounting untouched, so the
    /// next frame can retry. The ungated form above stays
    /// for the memory-warning path, where the OS demand
    /// outranks deferral.
    @discardableResult
    func evictAllUnusedThisFrame(flushAndWait: () -> Bool) -> [UUID] {
        guard bytes.keys.contains(where: { !isProtectedThisFrame($0) })
        else { return [] }
        guard flushAndWait() else { return [] }
        return evictAllUnusedThisFrame()
    }

    /// Flush-gated budget eviction, same contract as above
    /// for the tier-cap/budget trigger (Android
    /// `enforceTierCap`): over-budget with an evictable
    /// victim flushes first; timeout defers with accounting
    /// preserved; within budget or nothing evictable never
    /// flushes.
    @discardableResult
    func evictFor(incomingBytes: Int64,
                  flushAndWait: () -> Bool) -> [UUID] {
        guard bytesUsed + incomingBytes > budgetBytes,
              bytes.keys.contains(where: { !isProtectedThisFrame($0) })
        else { return [] }
        guard flushAndWait() else { return [] }
        return evictFor(incomingBytes: incomingBytes)
    }

    /// Flush-gated budget eviction that distinguishes a
    /// flush-timeout deferral (`nil`: victims exist, nothing
    /// evicted, accounting preserved, retry next frame) from
    /// a clean admission (`[]`: within budget or nothing
    /// evictable, no flush performed). Session 1835: the
    /// upload driver defers the upload itself on `nil`
    /// instead of destroying textures an in-flight frame
    /// may still reference.
    func evictForAdmission(incomingBytes: Int64,
                           flushAndWait: () -> Bool) -> [UUID]? {
        guard bytesUsed + incomingBytes > budgetBytes,
              bytes.keys.contains(where: { !isProtectedThisFrame($0) })
        else { return [] }
        guard flushAndWait() else { return nil }
        return evictFor(incomingBytes: incomingBytes)
    }

    /// Drop one id's accounting without evicting anything
    /// else (session 1834): the caller is already destroying
    /// that texture through another path (explicit evict,
    /// count-cap clear, replacement), so residency must not
    /// keep counting bytes that no longer exist. Unknown ids
    /// are tolerated.
    func remove(id: UUID) {
        if let removedBytes = bytes.removeValue(forKey: id) {
            bytesUsed -= removedBytes
        }
        lru.remove(id)
        usedThisFrame.remove(id)
    }

    /// Drop all accounting. Called on logout — a texture never
    /// survives logout into the next region. (The Filament destroy
    /// for each held id is the renderer remainder's, as in
    /// `noteUpload`.)
    func clear() {
        lru.removeAll()
        bytes.removeAll()
        usedThisFrame.removeAll()
        bytesUsed = 0
    }
}
