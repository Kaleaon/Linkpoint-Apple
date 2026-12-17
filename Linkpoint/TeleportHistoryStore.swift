// TeleportHistoryStore.swift — Teleport history stack and typed teleport targets.
//
// Pure-Swift model compiled in `LinkpointCore` and `Linkpoint.app`.
// Drives shell back/forward navigation (`AppContentShellInputs.canGoBack`,
// `canGoForward`, `onTeleportBack`, `onTeleportForward`) and retry target
// retention in `SessionBridge`.

import Foundation

/// A visited region recorded in the session's teleport history.
public struct TeleportHistoryRecord: Equatable, Identifiable, Codable {
    public var id: UUID
    public var regionName: String
    public var regionHandle: UInt64
    public var x: Float
    public var y: Float
    public var z: Float
    public var visitedAt: Date

    public init(
        id: UUID = UUID(),
        regionName: String,
        regionHandle: UInt64 = 0,
        x: Float = 128,
        y: Float = 128,
        z: Float = 30,
        visitedAt: Date = Date()
    ) {
        self.id = id
        self.regionName = regionName
        self.regionHandle = regionHandle
        self.x = min(255, max(0, x))
        self.y = min(255, max(0, y))
        self.z = min(4096, max(0, z))
        self.visitedAt = visitedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, regionName, regionHandle, x, y, z, visitedAt
    }

    /// Decoded records rebuild through the clamping initializer:
    /// synthesized Codable would otherwise carry persisted
    /// out-of-range coordinates (a finite 1e30 in the JSON) past
    /// the clamp, and `displayLabel`'s `Int(x)` would trap.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            regionName: try container.decode(String.self, forKey: .regionName),
            regionHandle: try container.decode(UInt64.self, forKey: .regionHandle),
            x: try container.decode(Float.self, forKey: .x),
            y: try container.decode(Float.self, forKey: .y),
            z: try container.decode(Float.self, forKey: .z),
            visitedAt: try container.decode(Date.self, forKey: .visitedAt)
        )
    }

    /// Human-readable label for teleport progress and VoiceOver announcements.
    public var displayLabel: String {
        let trimmed = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Region" : trimmed
        // Clamp before converting: the coordinate vars are public,
        // so a mutated extreme/NaN value must not trap `Int(_:)`.
        // Argument order makes NaN land on the lower bound.
        let labelX = Int(min(255, max(0, x)))
        let labelY = Int(min(255, max(0, y)))
        let labelZ = Int(min(4096, max(0, z)))
        return "\(name) (\(labelX), \(labelY), \(labelZ))"
    }

    /// Matches two entries representing the same region (by non-zero handle or case-insensitive name).
    public func isSameRegion(as other: TeleportHistoryRecord) -> Bool {
        if regionHandle != 0 && other.regionHandle != 0 {
            return regionHandle == other.regionHandle
        }
        return regionName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            == other.regionName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// Bounded browser-style back/forward history of visited regions.
public final class TeleportHistoryStore {
    public let maxEntries: Int
    public private(set) var entries: [TeleportHistoryRecord] = []
    public private(set) var currentIndex: Int = -1

    public init(maxEntries: Int = 50) {
        self.maxEntries = max(1, maxEntries)
    }

    public var current: TeleportHistoryRecord? {
        guard currentIndex >= 0 && currentIndex < entries.count else { return nil }
        return entries[currentIndex]
    }

    public var canGoBack: Bool {
        currentIndex > 0 && currentIndex < entries.count
    }

    public var canGoForward: Bool {
        currentIndex >= 0 && currentIndex + 1 < entries.count
    }

    /// Records a newly visited region. Truncates any forward history beyond `currentIndex`.
    /// If the new entry is in the same region as `current`, updates the coordinates in place
    /// instead of pushing a duplicate consecutive entry.
    public func record(_ entry: TeleportHistoryRecord) {
        let trimmed = entry.regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || entry.regionHandle != 0 else { return }

        if let current, current.isSameRegion(as: entry) {
            entries[currentIndex] = TeleportHistoryRecord(
                id: current.id,
                regionName: trimmed.isEmpty ? current.regionName : trimmed,
                regionHandle: entry.regionHandle != 0 ? entry.regionHandle : current.regionHandle,
                x: entry.x,
                y: entry.y,
                z: entry.z,
                visitedAt: entry.visitedAt
            )
            return
        }

        if currentIndex >= 0 && currentIndex + 1 < entries.count {
            entries.removeSubrange((currentIndex + 1) ..< entries.count)
        }

        // Normalize through the clamping initializer, matching the
        // same-region path: a decoded or mutated entry must not
        // store out-of-range coordinates.
        entries.append(TeleportHistoryRecord(
            id: entry.id,
            regionName: entry.regionName,
            regionHandle: entry.regionHandle,
            x: entry.x,
            y: entry.y,
            z: entry.z,
            visitedAt: entry.visitedAt
        ))
        if entries.count > maxEntries {
            let overflow = entries.count - maxEntries
            entries.removeFirst(overflow)
        }
        currentIndex = entries.count - 1
    }

    /// Steps backward one entry and returns it, or nil if at the beginning.
    @discardableResult
    public func goBack() -> TeleportHistoryRecord? {
        guard canGoBack else { return nil }
        currentIndex -= 1
        return entries[currentIndex]
    }

    /// Steps forward one entry and returns it, or nil if at the latest entry.
    @discardableResult
    public func goForward() -> TeleportHistoryRecord? {
        guard canGoForward else { return nil }
        currentIndex += 1
        return entries[currentIndex]
    }

    /// Selects an arbitrary entry by index from the history list without truncating
    /// other entries, moving `currentIndex` to that entry.
    @discardableResult
    public func select(index: Int) -> TeleportHistoryRecord? {
        guard index >= 0 && index < entries.count else { return nil }
        currentIndex = index
        return entries[index]
    }

    /// Selects an arbitrary entry by its unique `id` from the history list without
    /// truncating other entries, moving `currentIndex` to that entry.
    @discardableResult
    public func select(id: UUID) -> TeleportHistoryRecord? {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return nil }
        return select(index: index)
    }

    /// Clears all recorded history (called on logout or grid switch).
    public func clear() {
        entries.removeAll()
        currentIndex = -1
    }
}
