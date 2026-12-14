import Foundation

// Mirror cycle 585 (iOS): bounded animation cache,
// session metadata/name maps, and texture upload hints.
//
// Android PR #676, merge 73d869cb58b9141924f19171264d3
// d5282c439d6 (head e955bb26349d1fd685d295aa2eaed26d11
// 4542b8), newest substantive landing in
// 3bce7eca..73d869cb. Semantics:
//  * Decoded animations live in an 8 MiB byte-LRU;
//    peek/request refreshes recency, LRU entries evict
//    until the byte cap holds. trimMemory drops
//    completed animations but preserves failure entries.
//  * Session maps are synchronized access-ordered LRU
//    collections with exact caps (below); snapshots are
//    taken under the same lock, LRU -> MRU order.
//  * Entering a simulator clears region-scoped object
//    metadata (properties/owners/group-owned) and
//    requested object props right after scene clear,
//    while grid-wide known resident/group names and the
//    landmark cache survive (still LRU-capped). A full
//    reset also clears known names.
//  * Texture queuedHints prune only once every hinted
//    colour-space variant is resident full-resolution
//    (media textures count as full) and the frame was
//    not budget-deferred; deferred uploads and preview
//    mips awaiting promotion retain hints so the
//    non-compact RGB565 restriction stays intact.
//    Eviction removes hints only when no non-media
//    resident variant (full or preview) remains.
//
// iOS parameters: trim runs on memory warning / scene
// backgrounding, never on the touch path; single
// window; Metal texture residency is the full-res
// signal. No macOS code or settings.
//
// Defects not copied: non-positive caps are explicit
// (retain-none) instead of LinkedHashMap ambiguity,
// the byte estimate saturates instead of overflowing,
// and containsKey does not refresh recency (matching
// LinkedHashMap access-order: get/put refresh only).

enum SessionCacheCaps {
    static let objectProperties = 4096
    static let objectOwners = 4096
    static let groupOwnedObjects = 4096
    static let requestedObjectProps = 8192
    static let landmarkAssets = 512
    static let knownNames = 8192
    static let requestedNames = 8192
    static let groupNames = 2048
    static let requestedGroupNames = 2048
    static let animationCacheBytes: Int64 = 8 * 1024 * 1024
}

/// Thread-safe access-ordered LRU map. `get`/`put`
/// refresh recency; `containsKey` does not. A cap of
/// zero retains nothing.
final class BoundedLruMap<Key: Hashable, Value> {
    let maxEntries: Int
    private let lock = NSLock()
    private var order: [Key] = []
    private var storage: [Key: Value] = [:]

    init(maxEntries: Int) {
        self.maxEntries = max(maxEntries, 0)
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return storage.count
    }

    private func touchLocked(_ key: Key) {
        if let i = order.firstIndex(of: key) {
            order.remove(at: i)
            order.append(key)
        }
    }

    func get(_ key: Key) -> Value? {
        lock.lock(); defer { lock.unlock() }
        guard let value = storage[key] else { return nil }
        touchLocked(key)
        return value
    }

    @discardableResult
    func put(_ key: Key, _ value: Value) -> Value? {
        lock.lock(); defer { lock.unlock() }
        let old = storage[key]
        storage[key] = value
        if old == nil {
            order.append(key)
        } else {
            touchLocked(key)
        }
        while storage.count > maxEntries, let eldest = order.first {
            order.removeFirst()
            storage.removeValue(forKey: eldest)
        }
        return old
    }

    func putAll(_ pairs: [(Key, Value)]) {
        for (key, value) in pairs { put(key, value) }
    }

    func containsKey(_ key: Key) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return storage[key] != nil
    }

    @discardableResult
    func remove(_ key: Key) -> Value? {
        lock.lock(); defer { lock.unlock() }
        order.removeAll { $0 == key }
        return storage.removeValue(forKey: key)
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        order.removeAll()
        storage.removeAll()
    }

    /// Snapshot under lock, least- to most-recently used.
    func snapshot() -> [(Key, Value)] {
        lock.lock(); defer { lock.unlock() }
        return order.compactMap { key in
            storage[key].map { (key, $0) }
        }
    }
}

/// Thread-safe access-ordered LRU set; re-adding an
/// element refreshes it and reports false.
final class BoundedLruSet<Element: Hashable> {
    private let map: BoundedLruMap<Element, Bool>

    init(maxEntries: Int) {
        map = BoundedLruMap(maxEntries: maxEntries)
    }

    var count: Int { map.count }

    @discardableResult
    func add(_ element: Element) -> Bool {
        map.put(element, true) == nil
    }

    func contains(_ element: Element) -> Bool {
        map.containsKey(element)
    }

    @discardableResult
    func remove(_ element: Element) -> Bool {
        map.remove(element) != nil
    }

    func clear() { map.clear() }

    func snapshot() -> [Element] {
        map.snapshot().map { $0.0 }
    }
}

struct AnimSizeInput: Equatable {
    var emoteNameLength: Int
    /// (nameLength, rotationKeys, positionKeys) per joint.
    var joints: [(nameLength: Int, rotations: Int,
                  positions: Int)]
    /// (sourceVolumeLength, targetVolumeLength).
    var constraints: [(sourceLength: Int, targetLength: Int)]

    static func == (lhs: AnimSizeInput,
                    rhs: AnimSizeInput) -> Bool {
        lhs.emoteNameLength == rhs.emoteNameLength
            && lhs.joints.count == rhs.joints.count
            && zip(lhs.joints, rhs.joints).allSatisfy {
                $0.nameLength == $1.nameLength
                    && $0.rotations == $1.rotations
                    && $0.positions == $1.positions
            }
            && lhs.constraints.count == rhs.constraints.count
            && zip(lhs.constraints, rhs.constraints).allSatisfy {
                $0.sourceLength == $1.sourceLength
                    && $0.targetLength == $1.targetLength
            }
    }
}

struct RegionEntryResetPlan: Equatable {
    var clearObjectProperties: Bool
    var clearObjectOwners: Bool
    var clearGroupOwnedObjects: Bool
    var clearRequestedObjectProps: Bool
    var clearKnownNames: Bool
    var clearGroupNames: Bool
    var clearLandmarkCache: Bool
}

enum TextureHintColorSpace: String, Equatable {
    case srgb
    case linear
}

enum BoundedSessionCachesPolicy {
    /// Exact Android estimateAnimBytes, saturating:
    /// 128 + emote*2 + joints(64 + name*2 + rot*48 +
    /// pos*48) + constraints(128 + source*2 + target*2).
    static func estimateAnimBytes(_ anim: AnimSizeInput) -> Int64 {
        func sat(_ a: Int64, _ b: Int64) -> Int64 {
            let r = a.addingReportingOverflow(b)
            return r.overflow ? Int64.max : r.partialValue
        }
        func term(_ count: Int, _ per: Int64) -> Int64 {
            guard count > 0 else { return 0 }
            let r = Int64(count).multipliedReportingOverflow(by: per)
            return r.overflow ? Int64.max : r.partialValue
        }
        var total = sat(128, term(anim.emoteNameLength, 2))
        for joint in anim.joints {
            total = sat(total, 64)
            total = sat(total, term(joint.nameLength, 2))
            total = sat(total, term(joint.rotations, 48))
            total = sat(total, term(joint.positions, 48))
        }
        for constraint in anim.constraints {
            total = sat(total, 128)
            total = sat(total, term(constraint.sourceLength, 2))
            total = sat(total, term(constraint.targetLength, 2))
        }
        return total
    }

    /// Byte-LRU eviction: entries LRU -> MRU with byte
    /// sizes; returns ids to evict until total <= cap.
    /// A single entry over cap evicts too (not retained).
    static func animEvictions(
        entriesLruFirst: [(id: String, bytes: Int64)],
        capBytes: Int64 = SessionCacheCaps.animationCacheBytes
    ) -> [String] {
        var total: Int64 = 0
        for entry in entriesLruFirst {
            let r = total.addingReportingOverflow(
                max(entry.bytes, 0)
            )
            total = r.overflow ? Int64.max : r.partialValue
        }
        var evict: [String] = []
        for entry in entriesLruFirst {
            if total <= max(capBytes, 0) { break }
            evict.append(entry.id)
            total -= max(entry.bytes, 0)
        }
        return evict
    }

    /// trimMemory: drop completed, preserve failures.
    static func trimMemoryDrops(isFailure: Bool) -> Bool {
        !isFailure
    }

    /// Region entry (clearKnownNames=false) vs full
    /// reset (true). Group names / landmarks always
    /// survive region entry; only caps bound them.
    static func resetPlan(clearKnownNames: Bool)
        -> RegionEntryResetPlan {
        RegionEntryResetPlan(
            clearObjectProperties: true,
            clearObjectOwners: true,
            clearGroupOwnedObjects: true,
            clearRequestedObjectProps: true,
            clearKnownNames: clearKnownNames,
            clearGroupNames: false,
            clearLandmarkCache: false
        )
    }

    /// Prune queuedHints after an upload frame only
    /// when not budget-deferred and every hinted
    /// variant is resident full-resolution.
    static func shouldPruneHints(
        hinted: [TextureHintColorSpace],
        residentFull: Set<TextureHintColorSpace>,
        mediaResident: Bool,
        deferredThisFrame: Bool
    ) -> Bool {
        guard !deferredThisFrame else { return false }
        if mediaResident { return true }
        return hinted.allSatisfy { residentFull.contains($0) }
    }

    /// Eviction removes hints only when no non-media
    /// resident variant (full or preview) remains.
    static func shouldRemoveHintsOnEviction(
        residentVariants: Set<TextureHintColorSpace>
    ) -> Bool {
        residentVariants.isEmpty
    }

    /// iOS: run trim on memory warning or scene
    /// backgrounding, never while touch is active.
    static func shouldTrimNow(
        memoryWarning: Bool,
        sceneBackgrounded: Bool,
        touchActive: Bool
    ) -> Bool {
        (memoryWarning || sceneBackgrounded) && !touchActive
    }
}
