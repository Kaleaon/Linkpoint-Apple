// Linkpoint for iOS — Session-scoped Local Prim Texture Registry.
//
// Pure-Swift mirror of Android `LocalTextureRegistry.kt` (PR #1980):
// - Allocates synthetic UUIDs in a dedicated 52-bit reserved client-only namespace
//   (`4c504c54-4c54-4xxx-[89ab]xxx-xxxxxxxxxxxx`, ASCII "LPLT-LT" + UUID v4 + RFC 4122 variant)
//   so outgoing simulator packet guards can reject/sanitize them statelessly in O(1).
// - Enforces strict entry-count and total resident-byte caps, evicting the oldest entries
//   when limits are exceeded and returning evicted synthetic UUIDs + face restore descriptors.
// - Tracks per-prim-face bindings `(localId, faceIndex)` along with each face's earliest
//   non-synthetic original server texture UUID so `ObjectImage` sanitization, Revert Face,
//   and Upload-to-Grid promotion always know the true server texture.

import Foundation

/// Dimension, entry-count, and resident-byte limits for `LocalTextureRegistry`.
struct LocalTextureBudget: Equatable, Sendable {
    let maxDimension: Int
    let maxEntries: Int
    let maxTotalBytes: Int64
}

/// Result of a `LocalTextureRegistry.trimMemory` or budget-tightening pass.
struct LocalTextureTrimResult: Equatable, Sendable {
    let evictedTextureIds: [UUID]
    let faceRestores: [LocalTextureFaceRestore]
    let clearedBomSlots: [Int]

    init(
        evictedTextureIds: [UUID],
        faceRestores: [LocalTextureFaceRestore],
        clearedBomSlots: [Int] = []
    ) {
        self.evictedTextureIds = evictedTextureIds
        self.faceRestores = faceRestores
        self.clearedBomSlots = clearedBomSlots
    }
}

/// Bounded, session-scoped client-only texture registered for zero-L$ prim face or BoM preview.
///
/// `id` is a synthetic UUID from `LocalTextureRegistry`'s reserved private namespace
/// (`LocalTextureRegistry.isLocalTextureId(id) == true`) and MUST NEVER be transmitted
/// to a simulator in `ObjectImage`, `ModifyMaterialParams`, or server appearance packets.
struct LocalTextureEntry: Equatable, Identifiable {
    let id: UUID
    let displayName: String
    let width: Int
    let height: Int
    let hasAlpha: Bool
    /// Computed from the registered RGBA alpha bytes
    /// (Android 1990ff57); see textureData.
    var isFullyTransparent: Bool {
        textureData.isFullyTransparent
    }
    let textureData: PooledTextureData
    let pngBytes: Data
    let createdAtMs: Int64
    /// Monotonically increasing revision incremented on every in-place `updatePixels` hot-reload.
    let contentVersion: Int64

    init(
        id: UUID,
        displayName: String,
        width: Int,
        height: Int,
        hasAlpha: Bool,
        textureData: PooledTextureData,
        pngBytes: Data,
        createdAtMs: Int64,
        contentVersion: Int64 = 1
    ) {
        self.id = id
        self.displayName = displayName
        self.width = width
        self.height = height
        self.hasAlpha = hasAlpha
        self.textureData = textureData
        self.pngBytes = pngBytes
        self.createdAtMs = createdAtMs
        self.contentVersion = contentVersion
    }

    /// Approximate resident pixel memory across all mip levels in bytes.
    var pixelBytes: Int64 {
        textureData.levels.reduce(Int64(0)) { $0 + Int64($1.count) }
    }

    /// Total resident heap bytes retained by this entry (mip levels + any retained PNG bytes).
    var residentBytes: Int64 {
        pixelBytes + Int64(pngBytes.count)
    }
}

/// Identifies a single client-only Bakes on Mesh channel bound to a local texture override.
struct LocalBomChannelBinding: Equatable, Hashable, Sendable {
    let bakedSlot: Int
    let localTextureId: UUID
}

/// Identifies a single prim face bound to a local texture override.
struct LocalTextureFaceBinding: Equatable, Hashable, Sendable {
    let localId: Int64
    let faceIndex: Int
    let localTextureId: UUID
    let originalServerTextureId: UUID
}

/// Describes a prim face whose texture should be restored to `originalServerTextureId`.
struct LocalTextureFaceRestore: Equatable, Hashable, Sendable {
    let localId: Int64
    let faceIndex: Int
    let originalServerTextureId: UUID
}

/// Describes a prim face promoted from a local preview texture to a confirmed server asset UUID.
struct LocalTextureFacePromotion: Equatable, Hashable, Sendable {
    let localId: Int64
    let faceIndex: Int
    let serverAssetId: UUID
}

/// Result of registering or updating a local texture in `LocalTextureRegistry`.
struct LocalTextureRegistrationResult: Equatable {
    let entry: LocalTextureEntry
    let evictedTextureIds: [UUID]
    let faceRestores: [LocalTextureFaceRestore]
    let clearedBomSlots: [Int]

    init(
        entry: LocalTextureEntry,
        evictedTextureIds: [UUID],
        faceRestores: [LocalTextureFaceRestore],
        clearedBomSlots: [Int] = []
    ) {
        self.entry = entry
        self.evictedTextureIds = evictedTextureIds
        self.faceRestores = faceRestores
        self.clearedBomSlots = clearedBomSlots
    }
}

/// Thread-safe, session-scoped registry of client-only Local Textures.
final class LocalTextureRegistry {
    static let maxDimensionCeiling: Int = 1024
    static let defaultMaxEntries: Int = 16
    static let defaultMaxTotalBytes: Int64 = 32 * 1024 * 1024
    static let constrainedMaxEntries: Int = 8
    static let constrainedMaxTotalBytes: Int64 = 4 * 1024 * 1024

    /// Reserved 52-bit prefix (`4c504c54-4c54-4...` = ASCII `"LPLT-LT"` + UUID v4 nibble).
    private static let localUuidPrefixBytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) = (
        0x4C, 0x50, 0x4C, 0x54, 0x4C, 0x54
    )

    private struct FaceKey: Hashable {
        let localId: Int64
        let faceIndex: Int
    }

    private let lock = NSLock()
    private var sequence: UInt64 = 1
    private var entriesById: [UUID: LocalTextureEntry] = [:]
    private var insertionOrder: [UUID] = []
    private var faceBindings: [FaceKey: LocalTextureFaceBinding] = [:]
    private var faceBindingOrder: [FaceKey] = []
    private var bomBindings: [Int: LocalBomChannelBinding] = [:]
    private var bomBindingOrder: [Int] = []

    private var _maxDimension: Int
    private var _maxEntries: Int
    private var _maxTotalBytes: Int64
    private let clockMs: () -> Int64
    private let onEvictedFaces: ([LocalTextureFaceRestore]) -> Void
    private let onClearedBomSlots: ([Int]) -> Void

    init(
        maxEntries: Int = LocalTextureRegistry.defaultMaxEntries,
        maxTotalBytes: Int64 = LocalTextureRegistry.defaultMaxTotalBytes,
        maxDimension: Int = LocalTextureRegistry.maxDimensionCeiling,
        clockMs: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000.0) },
        onEvictedFaces: @escaping ([LocalTextureFaceRestore]) -> Void = { _ in },
        onClearedBomSlots: @escaping ([Int]) -> Void = { _ in }
    ) {
        self._maxDimension = min(max(maxDimension, 1), Self.maxDimensionCeiling)
        self._maxEntries = max(maxEntries, 1)
        self._maxTotalBytes = max(maxTotalBytes, 1)
        self.clockMs = clockMs
        self.onEvictedFaces = onEvictedFaces
        self.onClearedBomSlots = onClearedBomSlots
    }

    /// Active maximum width/height for registered local textures.
    var maxDimension: Int {
        lock.lock(); defer { lock.unlock() }
        return _maxDimension
    }

    /// Active maximum number of retained local texture entries.
    var maxEntries: Int {
        lock.lock(); defer { lock.unlock() }
        return _maxEntries
    }

    /// Active maximum resident bytes (mip levels + any retained PNG bytes).
    var maxTotalBytes: Int64 {
        lock.lock(); defer { lock.unlock() }
        return _maxTotalBytes
    }

    /// Number of registered local textures in the current session.
    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return entriesById.count
    }

    /// Total mip-chain pixel bytes currently held by registered local textures.
    var totalPixelBytes: Int64 {
        lock.lock(); defer { lock.unlock() }
        return entriesById.values.reduce(Int64(0)) { $0 + $1.pixelBytes }
    }

    /// Total resident heap bytes (mip levels + retained PNG bytes) currently held.
    var totalResidentBytes: Int64 {
        lock.lock(); defer { lock.unlock() }
        return entriesById.values.reduce(Int64(0)) { $0 + $1.residentBytes }
    }

    /// Snapshot of all active session-scoped local textures (oldest first, newest last).
    var activeEntries: [LocalTextureEntry] {
        lock.lock(); defer { lock.unlock() }
        return insertionOrder.compactMap { entriesById[$0] }
    }

    /// Snapshot of all active prim-face local texture bindings.
    var activeBindings: [LocalTextureFaceBinding] {
        lock.lock(); defer { lock.unlock() }
        return faceBindingOrder.compactMap { faceBindings[$0] }
    }

    /// Snapshot of all active client-only Bakes on Mesh channel bindings.
    var activeBomBindings: [LocalBomChannelBinding] {
        lock.lock(); defer { lock.unlock() }
        return bomBindingOrder.compactMap { bomBindings[$0] }
    }

    /// Reconfigure active dimension, entry-count, and resident-byte budgets.
    @discardableResult
    func updateBudget(
        maxDimension: Int? = nil,
        maxEntries: Int? = nil,
        maxTotalBytes: Int64? = nil
    ) -> LocalTextureTrimResult {
        lock.lock()
        if let maxDimension {
            _maxDimension = min(max(maxDimension, 1), Self.maxDimensionCeiling)
        }
        if let maxEntries {
            _maxEntries = max(maxEntries, 1)
        }
        if let maxTotalBytes {
            _maxTotalBytes = max(maxTotalBytes, 1)
        }
        let result = evictToLimitsLocked(
            targetMaxEntries: _maxEntries,
            targetMaxBytes: _maxTotalBytes,
            protectedId: nil
        )
        lock.unlock()

        if !result.faceRestores.isEmpty {
            onEvictedFaces(result.faceRestores)
        }
        if !result.clearedBomSlots.isEmpty {
            onClearedBomSlots(result.clearedBomSlots)
        }
        return result
    }

    /// Release local texture memory under OS memory pressure.
    /// - `aggressive == false`: halves active entry-count and resident-byte ceilings and evicts oldest entries.
    /// - `aggressive == true`: clears all local textures, face bindings, and BoM channel overrides.
    @discardableResult
    func trimMemory(aggressive: Bool) -> LocalTextureTrimResult {
        lock.lock()
        if entriesById.isEmpty && faceBindings.isEmpty && bomBindings.isEmpty {
            lock.unlock()
            return LocalTextureTrimResult(evictedTextureIds: [], faceRestores: [], clearedBomSlots: [])
        }
        let result: LocalTextureTrimResult
        if aggressive {
            let evictedIds = insertionOrder
            let restores = faceBindingOrder.compactMap { key -> LocalTextureFaceRestore? in
                guard let binding = faceBindings[key] else { return nil }
                return LocalTextureFaceRestore(
                    localId: binding.localId,
                    faceIndex: binding.faceIndex,
                    originalServerTextureId: binding.originalServerTextureId
                )
            }
            let clearedBom = bomBindingOrder
            entriesById.removeAll()
            insertionOrder.removeAll()
            faceBindings.removeAll()
            faceBindingOrder.removeAll()
            bomBindings.removeAll()
            bomBindingOrder.removeAll()
            result = LocalTextureTrimResult(
                evictedTextureIds: evictedIds,
                faceRestores: restores,
                clearedBomSlots: clearedBom
            )
        } else {
            let targetEntries = max(_maxEntries / 2, 1)
            let targetBytes = max(_maxTotalBytes / 2, 1)
            result = evictToLimitsLocked(
                targetMaxEntries: targetEntries,
                targetMaxBytes: targetBytes,
                protectedId: nil
            )
        }
        lock.unlock()

        if !result.faceRestores.isEmpty {
            onEvictedFaces(result.faceRestores)
        }
        if !result.clearedBomSlots.isEmpty {
            onClearedBomSlots(result.clearedBomSlots)
        }
        return result
    }

    /// Register a bounded power-of-two RGBA8 local texture and return its synthetic entry
    /// along with any evicted synthetic UUIDs that renderers should evict from GPU caches.
    ///
    /// Returns `nil` when `width` or `height` is not a valid power of two in `1...maxDimensionCeiling`
    /// or `rgbaBytes.count != width * height * 4`.
    @discardableResult
    func register(
        displayName: String,
        width: Int,
        height: Int,
        rgbaBytes: Data,
        hasAlpha: Bool,
        pngBytes: Data = Data()
    ) -> LocalTextureRegistrationResult? {
        guard width >= 1, width <= Self.maxDimensionCeiling, Self.isPowerOfTwo(width),
              height >= 1, height <= Self.maxDimensionCeiling, Self.isPowerOfTwo(height) else {
            return nil
        }
        let expectedBytes = width * height * 4
        guard rgbaBytes.count == expectedBytes else {
            return nil
        }

        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = String((trimmedName.isEmpty ? "Local Texture" : trimmedName).prefix(63))

        let textureData = PooledTextureData(
            width: width,
            height: height,
            hasAlpha: hasAlpha,
            levels: [rgbaBytes],
            isPreviewMip: false,
            targetMaxDimension: max(width, height),
            isFullyTransparent: Self.isRgbaFullyTransparent(
                rgbaBytes, hasAlpha: hasAlpha)
        )

        lock.lock()
        let syntheticId = nextSyntheticUuidLocked()
        let entry = LocalTextureEntry(
            id: syntheticId,
            displayName: cleanName,
            width: width,
            height: height,
            hasAlpha: hasAlpha,
            textureData: textureData,
            pngBytes: pngBytes,
            createdAtMs: clockMs()
        )
        entriesById[syntheticId] = entry
        insertionOrder.append(syntheticId)
        let trimResult = evictToLimitsLocked(
            targetMaxEntries: _maxEntries,
            targetMaxBytes: _maxTotalBytes,
            protectedId: syntheticId
        )
        lock.unlock()

        if !trimResult.faceRestores.isEmpty {
            onEvictedFaces(trimResult.faceRestores)
        }
        if !trimResult.clearedBomSlots.isEmpty {
            onClearedBomSlots(trimResult.clearedBomSlots)
        }
        return LocalTextureRegistrationResult(
            entry: entry,
            evictedTextureIds: trimResult.evictedTextureIds,
            faceRestores: trimResult.faceRestores,
            clearedBomSlots: trimResult.clearedBomSlots
        )
    }

    /// Replace the RGBA8 pixel data and PNG export bytes for an existing synthetic `localTextureId`
    /// in place without minting a new synthetic UUID.
    ///
    /// Preserves `id`, `displayName`, `createdAtMs`, prim-face bindings, and BoM channel bindings,
    /// increments `contentVersion`, and enforces `maxDimensionCeiling`, `maxEntries`, and
    /// `maxTotalBytes` while protecting `localTextureId` from self-eviction.
    @discardableResult
    func updatePixels(
        localTextureId: UUID,
        width: Int,
        height: Int,
        rgbaBytes: Data,
        hasAlpha: Bool,
        pngBytes: Data = Data()
    ) -> LocalTextureRegistrationResult? {
        guard Self.isLocalTextureId(localTextureId) else { return nil }
        guard width >= 1, width <= Self.maxDimensionCeiling, Self.isPowerOfTwo(width),
              height >= 1, height <= Self.maxDimensionCeiling, Self.isPowerOfTwo(height) else {
            return nil
        }
        let expectedBytes = width * height * 4
        guard rgbaBytes.count == expectedBytes else {
            return nil
        }

        let textureData = PooledTextureData(
            width: width,
            height: height,
            hasAlpha: hasAlpha,
            levels: [rgbaBytes],
            isPreviewMip: false,
            targetMaxDimension: max(width, height),
            isFullyTransparent: Self.isRgbaFullyTransparent(
                rgbaBytes, hasAlpha: hasAlpha)
        )

        lock.lock()
        guard let existing = entriesById[localTextureId] else {
            lock.unlock()
            return nil
        }
        let updated = LocalTextureEntry(
            id: existing.id,
            displayName: existing.displayName,
            width: width,
            height: height,
            hasAlpha: hasAlpha,
            textureData: textureData,
            pngBytes: pngBytes.isEmpty ? existing.pngBytes : pngBytes,
            createdAtMs: existing.createdAtMs,
            contentVersion: existing.contentVersion + 1
        )
        entriesById[localTextureId] = updated
        let trimResult = evictToLimitsLocked(
            targetMaxEntries: _maxEntries,
            targetMaxBytes: _maxTotalBytes,
            protectedId: localTextureId
        )
        lock.unlock()

        if !trimResult.faceRestores.isEmpty {
            onEvictedFaces(trimResult.faceRestores)
        }
        if !trimResult.clearedBomSlots.isEmpty {
            onClearedBomSlots(trimResult.clearedBomSlots)
        }
        return LocalTextureRegistrationResult(
            entry: updated,
            evictedTextureIds: trimResult.evictedTextureIds,
            faceRestores: trimResult.faceRestores,
            clearedBomSlots: trimResult.clearedBomSlots
        )
    }

    /// Look up a registered `LocalTextureEntry` by its synthetic `id`.
    func entry(for id: UUID) -> LocalTextureEntry? {
        lock.lock(); defer { lock.unlock() }
        return entriesById[id]
    }

    /// Resolve decoded GPU-ready `PooledTextureData` for `id`, or `nil` if not a registered local texture.
    func resolveTextureData(id: UUID) -> PooledTextureData? {
        guard Self.isLocalTextureId(id) else { return nil }
        lock.lock(); defer { lock.unlock() }
        return entriesById[id]?.textureData
    }

    /// Record a client-only binding of `localTextureId` onto `(localId, faceIndex)`.
    ///
    /// Preserves the earliest non-synthetic `originalServerTextureId` for that face so repeated
    /// local-texture swaps still know which real server UUID to restore or emit in sanitized packets.
    @discardableResult
    func bindFace(
        localId: Int64,
        faceIndex: Int,
        localTextureId: UUID,
        originalServerTextureId: UUID
    ) -> Bool {
        guard Self.isLocalTextureId(localTextureId) else { return false }
        let safeOriginal = Self.isLocalTextureId(originalServerTextureId)
            ? FaceAppearance.nullId
            : originalServerTextureId

        lock.lock()
        defer { lock.unlock() }
        guard entriesById[localTextureId] != nil else { return false }
        let key = FaceKey(localId: localId, faceIndex: faceIndex)
        let preservedOriginal = faceBindings[key]?.originalServerTextureId ?? safeOriginal
        if faceBindings[key] == nil {
            faceBindingOrder.append(key)
        }
        faceBindings[key] = LocalTextureFaceBinding(
            localId: localId,
            faceIndex: faceIndex,
            localTextureId: localTextureId,
            originalServerTextureId: preservedOriginal
        )
        return true
    }

    /// Unbind a single prim face and return its original server texture UUID if it was bound.
    @discardableResult
    func unbindFace(localId: Int64, faceIndex: Int) -> UUID? {
        lock.lock(); defer { lock.unlock() }
        let key = FaceKey(localId: localId, faceIndex: faceIndex)
        guard let removed = faceBindings.removeValue(forKey: key) else { return nil }
        faceBindingOrder.removeAll { $0 == key }
        return removed.originalServerTextureId
    }

    /// Return the active binding for `(localId, faceIndex)`, if any.
    func bindingForFace(localId: Int64, faceIndex: Int) -> LocalTextureFaceBinding? {
        lock.lock(); defer { lock.unlock() }
        return faceBindings[FaceKey(localId: localId, faceIndex: faceIndex)]
    }

    /// Return all active bindings targeting `localTextureId`.
    func bindingsForTexture(_ localTextureId: UUID) -> [LocalTextureFaceBinding] {
        lock.lock(); defer { lock.unlock() }
        return faceBindingOrder.compactMap { key in
            guard let binding = faceBindings[key], binding.localTextureId == localTextureId else {
                return nil
            }
            return binding
        }
    }

    /// Return the original server texture UUID for `(localId, faceIndex)` if currently overridden.
    func originalServerTextureId(localId: Int64, faceIndex: Int) -> UUID? {
        lock.lock(); defer { lock.unlock() }
        return faceBindings[FaceKey(localId: localId, faceIndex: faceIndex)]?.originalServerTextureId
    }

    // MARK: - Client-Only Bakes on Mesh Channel Overrides

    /// Record a client-only Bakes on Mesh preview override for `bakedSlot` (restricted to the
    /// 11 canonical `BakedTextureChannel` TE slots) pointing to `localTextureId`.
    ///
    /// Does NOT mutate server-baked UUIDs or `linkpoint_base` appearance state and never
    /// transmits over simulator packets.
    @discardableResult
    func bindBomChannel(
        bakedSlot: Int,
        localTextureId: UUID
    ) -> Bool {
        guard Self.isLocalTextureId(localTextureId) else { return false }
        guard AvatarTextureSlotRegistryPolicy.bakedIndexToSlot.contains(bakedSlot) else {
            return false
        }
        lock.lock()
        defer { lock.unlock() }
        guard entriesById[localTextureId] != nil else { return false }
        if bomBindings[bakedSlot] == nil {
            bomBindingOrder.append(bakedSlot)
        }
        bomBindings[bakedSlot] = LocalBomChannelBinding(
            bakedSlot: bakedSlot,
            localTextureId: localTextureId
        )
        return true
    }

    /// Remove a client-only BoM channel preview override for `bakedSlot`. Returns true if removed.
    @discardableResult
    func unbindBomChannel(bakedSlot: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard bomBindings.removeValue(forKey: bakedSlot) != nil else { return false }
        bomBindingOrder.removeAll { $0 == bakedSlot }
        return true
    }

    /// Return the active client-only BoM override binding for `bakedSlot`, if any.
    func bomBindingForSlot(_ bakedSlot: Int) -> LocalBomChannelBinding? {
        lock.lock(); defer { lock.unlock() }
        return bomBindings[bakedSlot]
    }

    /// Resolve the client-only synthetic local texture UUID bound to BoM `bakedSlot`, or `nil`
    /// if no preview override is active or the entry was evicted.
    func resolveBomOverride(bakedSlot: Int) -> UUID? {
        lock.lock(); defer { lock.unlock() }
        guard let id = bomBindings[bakedSlot]?.localTextureId, entriesById[id] != nil else {
            return nil
        }
        return id
    }

    /// Return all active client-only BoM channel bindings targeting `localTextureId`.
    func bomBindingsForTexture(_ localTextureId: UUID) -> [LocalBomChannelBinding] {
        lock.lock(); defer { lock.unlock() }
        return bomBindingOrder.compactMap { slot in
            guard let binding = bomBindings[slot], binding.localTextureId == localTextureId else {
                return nil
            }
            return binding
        }
    }

    /// Remove a registered local texture and unbind all prim faces and BoM channels referencing it.
    /// Returns the list of faces whose original server texture should be restored locally.
    @discardableResult
    func removeTexture(_ localTextureId: UUID) -> [LocalTextureFaceRestore] {
        lock.lock()
        entriesById.removeValue(forKey: localTextureId)
        insertionOrder.removeAll { $0 == localTextureId }
        let restores = removeBindingsLocked(for: localTextureId)
        let clearedBom = removeBomBindingsLocked(for: localTextureId)
        lock.unlock()

        if !clearedBom.isEmpty {
            onClearedBomSlots(clearedBom)
        }
        return restores
    }

    /// Promote `localTextureId` to a confirmed `serverAssetId` after grid upload succeeds.
    /// Removes the local texture entry and all its face/BoM bindings, returning every bound face
    /// so the caller can apply `serverAssetId` to the simulator via `ObjectImage`.
    @discardableResult
    func promoteTexture(
        _ localTextureId: UUID,
        toServerAssetId serverAssetId: UUID
    ) -> [LocalTextureFacePromotion] {
        guard !Self.isLocalTextureId(serverAssetId) else { return [] }
        lock.lock()
        entriesById.removeValue(forKey: localTextureId)
        insertionOrder.removeAll { $0 == localTextureId }
        var promotions: [LocalTextureFacePromotion] = []
        var remainingOrder: [FaceKey] = []
        remainingOrder.reserveCapacity(faceBindingOrder.count)
        for key in faceBindingOrder {
            guard let binding = faceBindings[key] else { continue }
            if binding.localTextureId == localTextureId {
                promotions.append(
                    LocalTextureFacePromotion(
                        localId: binding.localId,
                        faceIndex: binding.faceIndex,
                        serverAssetId: serverAssetId
                    )
                )
                faceBindings.removeValue(forKey: key)
            } else {
                remainingOrder.append(key)
            }
        }
        faceBindingOrder = remainingOrder
        let clearedBom = removeBomBindingsLocked(for: localTextureId)
        lock.unlock()

        if !clearedBom.isEmpty {
            onClearedBomSlots(clearedBom)
        }
        return promotions
    }

    /// Sanitize a `TextureEntry` before sending an `ObjectImage` packet to the simulator so that
    /// NO synthetic local texture UUID can ever be transmitted over the network.
    ///
    /// Any face (or default) carrying a synthetic local UUID is replaced with its recorded original
    /// server UUID (or `FaceAppearance.nullId` if none was recorded).
    func sanitizeForSimulator(
        localId: Int64,
        textureEntry: TextureEntry
    ) -> TextureEntry {
        lock.lock(); defer { lock.unlock() }
        let sanitizedDefault: FaceAppearance
        var changed = false
        if Self.isLocalTextureId(textureEntry.defaultFace.textureId) {
            let fallback = faceBindings[FaceKey(localId: localId, faceIndex: -1)]?.originalServerTextureId
                ?? faceBindings[FaceKey(localId: localId, faceIndex: 0)]?.originalServerTextureId
                ?? FaceAppearance.nullId
            sanitizedDefault = textureEntry.defaultFace.replacingTextureId(fallback)
            changed = true
        } else {
            sanitizedDefault = textureEntry.defaultFace
        }

        var sanitizedFaces: [Int: FaceAppearance] = [:]
        sanitizedFaces.reserveCapacity(textureEntry.explicitFaces.count)
        for faceIdx in textureEntry.explicitFaces {
            let face = textureEntry.face(faceIdx)
            if Self.isLocalTextureId(face.textureId) {
                let fallback = faceBindings[FaceKey(localId: localId, faceIndex: faceIdx)]?.originalServerTextureId
                    ?? faceBindings[FaceKey(localId: localId, faceIndex: -1)]?.originalServerTextureId
                    ?? sanitizedDefault.textureId
                sanitizedFaces[faceIdx] = face.replacingTextureId(fallback)
                changed = true
            } else {
                sanitizedFaces[faceIdx] = face
            }
        }

        if !changed {
            return textureEntry
        }
        return TextureEntry(defaultFace: sanitizedDefault, faces: sanitizedFaces)
    }

    /// Clear all session-scoped local textures, face bindings, and BoM overrides (called on
    /// disconnect, logout, or region change). Returns all cleared synthetic UUIDs so renderers
    /// can evict GPU memory.
    @discardableResult
    func clear() -> Set<UUID> {
        lock.lock()
        let cleared = Set(entriesById.keys)
        let clearedBom = bomBindingOrder
        entriesById.removeAll()
        insertionOrder.removeAll()
        faceBindings.removeAll()
        faceBindingOrder.removeAll()
        bomBindings.removeAll()
        bomBindingOrder.removeAll()
        lock.unlock()

        if !clearedBom.isEmpty {
            onClearedBomSlots(clearedBom)
        }
        return cleared
    }

    // MARK: - Stateless Synthetic UUID Guards

    /// O(1) stateless check whether `uuid` belongs to the synthetic local texture namespace.
    static func isLocalTextureId(_ uuid: UUID) -> Bool {
        let bytes = uuid.uuid
        guard bytes.0 == localUuidPrefixBytes.0,
              bytes.1 == localUuidPrefixBytes.1,
              bytes.2 == localUuidPrefixBytes.2,
              bytes.3 == localUuidPrefixBytes.3,
              bytes.4 == localUuidPrefixBytes.4,
              bytes.5 == localUuidPrefixBytes.5 else {
            return false
        }
        let versionNibble = bytes.6 & 0xF0
        let variantBits = bytes.8 & 0xC0
        return versionNibble == 0x40 && variantBits == 0x80
    }

    /// True when `text` (such as a `gltf_json` override document) embeds a synthetic local UUID.
    static func containsSyntheticUuid(in text: String) -> Bool {
        let lower = text.lowercased()
        guard lower.contains("4c504c54-4c54-4") else { return false }
        let pattern = "4c504c54-4c54-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}"
        return lower.range(of: pattern, options: .regularExpression) != nil
    }

    /// True when `textureEntry` contains any synthetic local texture UUID on any face or default.
    static func containsSyntheticUuid(in textureEntry: TextureEntry) -> Bool {
        if isLocalTextureId(textureEntry.defaultFace.textureId) {
            return true
        }
        return textureEntry.explicitFaces.contains { isLocalTextureId(textureEntry.face($0).textureId) }
    }

    /// True when a `BuildStudioPbrEditorState` references any synthetic local texture UUID.
    static func containsSyntheticUuid(in pbrState: BuildStudioPbrEditorState) -> Bool {
        let candidates: [UUID?] = [
            pbrState.baseMaterialId,
            pbrState.baseColorTextureId,
            pbrState.normalTextureId,
            pbrState.metallicRoughnessTextureId,
            pbrState.emissiveTextureId,
        ]
        return candidates.contains { uuid in
            guard let uuid else { return false }
            return isLocalTextureId(uuid)
        }
    }

    /// True when `value` is a positive power of two.
    static func isPowerOfTwo(_ value: Int) -> Bool {
        value > 0 && (value & (value - 1)) == 0
    }

    /// Android `isRgbaFullyTransparent` (1990ff57),
    /// verbatim semantics: true only when `hasAlpha`
    /// is enabled and every pixel in the non-empty
    /// RGBA8 buffer has an alpha byte of 0. A buffer
    /// under one pixel, or zero alpha bytes with the
    /// alpha flag off, is never fully transparent.
    static func isRgbaFullyTransparent(
        _ rgba: Data, hasAlpha: Bool
    ) -> Bool {
        guard hasAlpha, rgba.count >= 4 else { return false }
        var index = 3
        while index < rgba.count {
            if rgba[index] != 0 { return false }
            index += 4
        }
        return true
    }

    // MARK: - Private helpers (lock held)

    private func nextSyntheticUuidLocked() -> UUID {
        let seq = sequence
        sequence &+= 1
        let nowMs = UInt64(bitPattern: clockMs())
        let b6 = UInt8(0x40 | ((seq >> 8) & 0x0F))
        let b7 = UInt8(seq & 0xFF)
        let lsb = (UInt64(0x80) << 56) | ((nowMs & 0x3FFF_FFFF_FFFF) << 16) | (seq & 0xFFFF)
        let bytes: uuid_t = (
            Self.localUuidPrefixBytes.0,
            Self.localUuidPrefixBytes.1,
            Self.localUuidPrefixBytes.2,
            Self.localUuidPrefixBytes.3,
            Self.localUuidPrefixBytes.4,
            Self.localUuidPrefixBytes.5,
            b6,
            b7,
            UInt8((lsb >> 56) & 0xFF),
            UInt8((lsb >> 48) & 0xFF),
            UInt8((lsb >> 40) & 0xFF),
            UInt8((lsb >> 32) & 0xFF),
            UInt8((lsb >> 24) & 0xFF),
            UInt8((lsb >> 16) & 0xFF),
            UInt8((lsb >> 8) & 0xFF),
            UInt8(lsb & 0xFF)
        )
        return UUID(uuid: bytes)
    }

    private func evictToLimitsLocked(
        targetMaxEntries: Int,
        targetMaxBytes: Int64,
        protectedId: UUID?
    ) -> LocalTextureTrimResult {
        var evictedIds: [UUID] = []
        var restores: [LocalTextureFaceRestore] = []
        var clearedBomSlots: [Int] = []
        var residentBytes = entriesById.values.reduce(Int64(0)) { $0 + $1.residentBytes }

        var index = 0
        while index < insertionOrder.count && (entriesById.count > targetMaxEntries || residentBytes > targetMaxBytes) {
            let candidateId = insertionOrder[index]
            if candidateId == protectedId {
                index += 1
                continue
            }
            insertionOrder.remove(at: index)
            if let removed = entriesById.removeValue(forKey: candidateId) {
                residentBytes -= removed.residentBytes
                evictedIds.append(candidateId)
                restores.append(contentsOf: removeBindingsLocked(for: candidateId))
                clearedBomSlots.append(contentsOf: removeBomBindingsLocked(for: candidateId))
            }
        }
        return LocalTextureTrimResult(
            evictedTextureIds: evictedIds,
            faceRestores: restores,
            clearedBomSlots: clearedBomSlots
        )
    }

    private func removeBomBindingsLocked(for localTextureId: UUID) -> [Int] {
        var clearedSlots: [Int] = []
        var remainingOrder: [Int] = []
        remainingOrder.reserveCapacity(bomBindingOrder.count)
        for slot in bomBindingOrder {
            guard let binding = bomBindings[slot] else { continue }
            if binding.localTextureId == localTextureId {
                clearedSlots.append(slot)
                bomBindings.removeValue(forKey: slot)
            } else {
                remainingOrder.append(slot)
            }
        }
        bomBindingOrder = remainingOrder
        return clearedSlots
    }

    private func removeBindingsLocked(for localTextureId: UUID) -> [LocalTextureFaceRestore] {
        var restores: [LocalTextureFaceRestore] = []
        var remainingOrder: [FaceKey] = []
        remainingOrder.reserveCapacity(faceBindingOrder.count)
        for key in faceBindingOrder {
            guard let binding = faceBindings[key] else { continue }
            if binding.localTextureId == localTextureId {
                restores.append(
                    LocalTextureFaceRestore(
                        localId: binding.localId,
                        faceIndex: binding.faceIndex,
                        originalServerTextureId: binding.originalServerTextureId
                    )
                )
                faceBindings.removeValue(forKey: key)
            } else {
                remainingOrder.append(key)
            }
        }
        faceBindingOrder = remainingOrder
        return restores
    }
}

private extension FaceAppearance {
    func replacingTextureId(_ newTextureId: UUID) -> FaceAppearance {
        FaceAppearance(
            textureId: newTextureId,
            color: color,
            repeatU: repeatU,
            repeatV: repeatV,
            glow: glow,
            offsetU: offsetU,
            offsetV: offsetV,
            rotation: rotation,
            fullbright: fullbright,
            bump: bump,
            shiny: shiny,
            hasMedia: hasMedia,
            texGen: texGen
        )
    }
}
