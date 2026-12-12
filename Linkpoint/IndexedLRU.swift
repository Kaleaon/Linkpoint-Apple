// Linkpoint for iOS — O(1) array-backed indexed LRU order tracker.
//
// Shared by `SharedRenderResourcePool` (texture + geometry caches) and
// `GpuTextureStore` (GPU texture eviction accounting). Stores doubly-linked
// list nodes in a contiguous Swift array with a free-slot stack and a
// `[Key: Int]` index map so hits, inserts, touches, removals, and oldest-first
// evictions run in O(1) per entry without external dependencies or element
// shifts.

import Foundation

/// Contiguous, array-backed O(1) LRU order index.
///
/// Nodes are ordered from least-recently-used (`head`) to most-recently-used
/// (`tail`). Removed slots are recycled through `freeSlots` with `key = nil`
/// so evicted keys are released immediately.
struct IndexedLRU<Key: Hashable>: Sequence {
    enum EvictionAction {
        /// Remove the visited key from the LRU and continue walking.
        case remove
        /// Leave the visited key in place (e.g. protected) and continue walking.
        case skip
        /// Stop walking immediately without removing the visited key.
        case stop
    }

    fileprivate struct Node {
        var key: Key?
        var prev: Int
        var next: Int
    }

    private static var none: Int { -1 }

    private var nodes: [Node] = []
    private var freeSlots: [Int] = []
    private var indexByKey: [Key: Int] = [:]
    private var head: Int = -1
    private var tail: Int = -1

    /// Number of keys currently tracked.
    var count: Int { indexByKey.count }

    /// Whether the LRU contains no keys.
    var isEmpty: Bool { indexByKey.isEmpty }

    /// The least-recently-used key, or `nil` when empty.
    var oldestKey: Key? {
        head >= 0 ? nodes[head].key : nil
    }

    /// The most-recently-used key, or `nil` when empty.
    var newestKey: Key? {
        tail >= 0 ? nodes[tail].key : nil
    }

    /// Returns `true` if `key` is currently tracked. O(1).
    func contains(_ key: Key) -> Bool {
        indexByKey[key] != nil
    }

    /// Inserts `key` as the most-recently-used entry, or moves it to the
    /// most-recently-used position if already present. O(1).
    mutating func insertOrTouch(_ key: Key) {
        if let idx = indexByKey[key] {
            moveToTail(idx)
            return
        }
        let idx: Int
        if let recycled = freeSlots.popLast() {
            idx = recycled
            nodes[idx] = Node(key: key, prev: tail, next: Self.none)
        } else {
            idx = nodes.count
            nodes.append(Node(key: key, prev: tail, next: Self.none))
        }
        if tail >= 0 {
            nodes[tail].next = idx
        } else {
            head = idx
        }
        tail = idx
        indexByKey[key] = idx
    }

    /// Moves an existing `key` to the most-recently-used position. O(1).
    /// Returns `true` if `key` was present, `false` otherwise.
    @discardableResult
    mutating func touch(_ key: Key) -> Bool {
        guard let idx = indexByKey[key] else { return false }
        moveToTail(idx)
        return true
    }

    /// Removes `key` from the LRU and recycles its slot. O(1).
    /// Returns `true` if `key` was present, `false` otherwise.
    @discardableResult
    mutating func remove(_ key: Key) -> Bool {
        guard let idx = indexByKey.removeValue(forKey: key) else { return false }
        unlinkAndFree(idx)
        return true
    }

    /// Removes all tracked keys and resets internal storage.
    mutating func removeAll(keepingCapacity: Bool = false) {
        nodes.removeAll(keepingCapacity: keepingCapacity)
        freeSlots.removeAll(keepingCapacity: keepingCapacity)
        indexByKey.removeAll(keepingCapacity: keepingCapacity)
        head = Self.none
        tail = Self.none
    }

    /// Walks keys from oldest (LRU) to newest (MRU), allowing the caller to
    /// remove entries in O(1), skip protected keys, or stop early without
    /// copying or shifting elements.
    mutating func evictOldest(_ visit: (Key) -> EvictionAction) {
        var cur = head
        while cur >= 0 {
            let next = nodes[cur].next
            guard let key = nodes[cur].key else {
                cur = next
                continue
            }
            switch visit(key) {
            case .remove:
                indexByKey.removeValue(forKey: key)
                unlinkAndFree(cur)
                cur = next
            case .skip:
                cur = next
            case .stop:
                return
            }
        }
    }

    // MARK: - Sequence (oldest-first iteration)

    struct Iterator: IteratorProtocol {
        private let nodes: [Node]
        private var current: Int

        fileprivate init(nodes: [Node], head: Int) {
            self.nodes = nodes
            self.current = head
        }

        mutating func next() -> Key? {
            while current >= 0 {
                let node = nodes[current]
                current = node.next
                if let key = node.key {
                    return key
                }
            }
            return nil
        }
    }

    func makeIterator() -> Iterator {
        Iterator(nodes: nodes, head: head)
    }

    // MARK: - Private list manipulation

    private mutating func moveToTail(_ idx: Int) {
        guard idx != tail else { return }
        let prev = nodes[idx].prev
        let next = nodes[idx].next
        if prev >= 0 {
            nodes[prev].next = next
        } else {
            head = next
        }
        if next >= 0 {
            nodes[next].prev = prev
        }
        nodes[idx].prev = tail
        nodes[idx].next = Self.none
        if tail >= 0 {
            nodes[tail].next = idx
        } else {
            head = idx
        }
        tail = idx
    }

    private mutating func unlinkAndFree(_ idx: Int) {
        let prev = nodes[idx].prev
        let next = nodes[idx].next
        if prev >= 0 {
            nodes[prev].next = next
        } else {
            head = next
        }
        if next >= 0 {
            nodes[next].prev = prev
        } else {
            tail = prev
        }
        nodes[idx].key = nil
        nodes[idx].prev = Self.none
        nodes[idx].next = Self.none
        freeSlots.append(idx)
    }
}
