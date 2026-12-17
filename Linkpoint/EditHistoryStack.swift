import Foundation

// MARK: - Bounded edit undo/redo history (mirror cycle 674, iOS)

//
// Android b02a3d89 (PR #1037, in d70978d5..1038eb43) added
// EditHistoryStack: a pure bounded undo/redo stack of immutable
// state snapshots backing the 50-step studio undo/redo (Build
// Studio / appearance draft controllers record atomic
// before -> after transitions). Semantics mirrored exactly:
//
// - capacity counts undoable transitions; up to capacity + 1
//   snapshots are stored including the initial baseline, and
//   the oldest entries evict first when capacity is exceeded;
// - pushing a new edit truncates any redo branch ahead of the
//   cursor;
// - consecutive identical snapshots are deduplicated, so
//   repeated no-op pushes do not pollute history;
// - recordTransition seeds `before` only when the stack is
//   empty, then pushes `after` (Android's comment also claims
//   seeding on divergence, but its code does not — the code is
//   what is mirrored, not the comment);
// - undo/redo move the cursor one step and return the restored
//   snapshot, or nil at either end.
//
// iOS parameters: a value type, so a single-window touch studio
// sheet can hold it in @State next to the draft it histories
// (copy-on-write array storage; no shared mutable reference
// across sheets). canUndo/canRedo drive the touch undo/redo
// buttons' disabled state and undoCount/redoCount their
// accessibility values when the studio sheets bind; no view is
// claimed here, and backgrounding/lifecycle never mutates the
// stack (history is per-sheet, in-memory only, as on Android).
// UNVERIFIED-ON-APPLE — Appetize/Xcode verdict owed.

/// Bounded undo/redo history of immutable `Snapshot` values.
struct EditHistoryStack<Snapshot: Equatable> {
    /// Android `DEFAULT_CAPACITY`: 50 undoable transitions.
    static var defaultCapacity: Int { 50 }

    let maxCapacity: Int
    private var entries: [Snapshot] = []
    private var cursor: Int = -1

    init(maxCapacity: Int = EditHistoryStack.defaultCapacity) {
        precondition(maxCapacity >= 1, "maxCapacity must be >= 1, was \(maxCapacity)")
        self.maxCapacity = maxCapacity
    }

    /// True when at least one prior snapshot can be restored.
    var canUndo: Bool { cursor > 0 }

    /// True when at least one undone snapshot can be re-applied.
    var canRedo: Bool { cursor >= 0 && cursor < entries.count - 1 }

    /// Number of undo steps currently available.
    var undoCount: Int { cursor > 0 ? cursor : 0 }

    /// Number of redo steps currently available.
    var redoCount: Int {
        cursor >= 0 ? max(entries.count - 1 - cursor, 0) : 0
    }

    /// The snapshot at the current cursor, or nil if empty.
    var current: Snapshot? {
        entries.indices.contains(cursor) ? entries[cursor] : nil
    }

    /// True when no snapshots are stored.
    var isEmpty: Bool { entries.isEmpty }

    /// Appends `snapshot` at the cursor, truncating any redo
    /// entries ahead of it and evicting the oldest entry if the
    /// undo step count would exceed `maxCapacity`. A snapshot
    /// identical to `current` is ignored.
    mutating func push(_ snapshot: Snapshot) {
        if entries.indices.contains(cursor), entries[cursor] == snapshot {
            return
        }
        while entries.count - 1 > cursor {
            entries.removeLast()
        }
        entries.append(snapshot)
        cursor = entries.count - 1
        let maxStoredSnapshots = maxCapacity + 1
        while entries.count > maxStoredSnapshots {
            entries.removeFirst()
            cursor = max(cursor - 1, 0)
        }
    }

    /// Records an atomic transition from `before` to `after`:
    /// seeds `before` when the stack is empty, then pushes
    /// `after`. A no-op transition records nothing.
    mutating func recordTransition(before: Snapshot, after: Snapshot) {
        if before == after { return }
        if isEmpty {
            push(before)
        }
        push(after)
    }

    /// Moves the cursor back one step and returns the restored
    /// snapshot, or nil when `canUndo` is false.
    mutating func undo() -> Snapshot? {
        if !canUndo { return nil }
        cursor -= 1
        return entries[cursor]
    }

    /// Moves the cursor forward one step and returns the
    /// re-applied snapshot, or nil when `canRedo` is false.
    mutating func redo() -> Snapshot? {
        if !canRedo { return nil }
        cursor += 1
        return entries[cursor]
    }

    /// Clears all stored snapshots and resets the cursor.
    mutating func clear() {
        entries.removeAll()
        cursor = -1
    }
}
