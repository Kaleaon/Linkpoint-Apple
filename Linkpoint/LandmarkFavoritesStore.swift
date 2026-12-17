// LandmarkFavoritesStore.swift — Pure-Swift per-grid pinned landmark favorites store.
//
// Persists ordered pinned landmark UUIDs per grid in `UserDefaults`, completely
// separate from `OutfitLookbookStore` (which remains dedicated to outfit folders).
// Compiles inside `LinkpointCore` so persistence, pinning, and ordering are
// unit-tested via `swift test`.

import Foundation
import Observation

/// Dedicated per-grid store for pinned favorite landmarks surfaced in the 3D HUD
/// collapsible Favorites bar and `PlacesDrawerView`.
@MainActor
@Observable
final class LandmarkFavoritesStore {
    static let defaultsKeyPrefix = "linkpoint.landmarkFavorites.v1."

    /// Ordered list of pinned landmark IDs (normalized lowercase UUID strings) for
    /// the currently bound grid.
    private(set) var pinnedLandmarkIds: [String] = []

    /// Currently bound grid key, if any.
    private(set) var activeGridKey: String?

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - Key & ID normalization

    /// Normalizes a grid key into a safe `UserDefaults` suffix.
    static func normalizedGridKey(_ gridKey: String) -> String {
        let trimmed = gridKey
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !trimmed.isEmpty else { return "default" }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let sanitized = trimmed.unicodeScalars.map { scalar -> String in
            allowed.contains(scalar) ? String(scalar) : "_"
        }.joined()
        return sanitized.isEmpty ? "default" : sanitized
    }

    /// `UserDefaults` key for a grid's ordered pinned landmark IDs.
    static func defaultsKey(forGridKey gridKey: String) -> String {
        "\(defaultsKeyPrefix)\(normalizedGridKey(gridKey))"
    }

    /// Normalizes a landmark ID for case-insensitive matching and deduplication.
    static func normalizedLandmarkId(_ landmarkId: String) -> String? {
        let trimmed = landmarkId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.lowercased()
    }

    // MARK: - Grid lifecycle

    /// Binds the store to `gridKey` and loads that grid's ordered pinned landmarks.
    func bindGrid(_ gridKey: String) {
        let normalized = Self.normalizedGridKey(gridKey)
        activeGridKey = normalized
        pinnedLandmarkIds = loadPinnedIds(forGridKey: normalized)
    }

    /// Clears in-memory state on logout without deleting persisted per-grid favorites.
    func unbindGrid() {
        activeGridKey = nil
        pinnedLandmarkIds = []
    }

    /// Removes persisted pinned favorites for `gridKey`.
    func clearGridData(gridKey: String) {
        let normalized = Self.normalizedGridKey(gridKey)
        defaults.removeObject(forKey: Self.defaultsKey(forGridKey: normalized))
        if activeGridKey == normalized {
            pinnedLandmarkIds = []
        }
    }

    // MARK: - Pin / Unpin / Reorder

    func isPinned(_ landmarkId: String) -> Bool {
        guard let normalized = Self.normalizedLandmarkId(landmarkId) else { return false }
        return pinnedLandmarkIds.contains(normalized)
    }

    /// Pins `landmarkId` to the end of the favorites list if not already pinned.
    /// No-op while unbound (logged out / between grids): an unbound pin could
    /// never persist (`persistPinnedIds` needs a grid key), so accepting it
    /// in memory only showed a favorite that vanished on the next bind
    /// (mirror cycle 714).
    func pin(_ landmarkId: String) {
        guard activeGridKey != nil else { return }
        guard let normalized = Self.normalizedLandmarkId(landmarkId) else { return }
        guard !pinnedLandmarkIds.contains(normalized) else { return }
        pinnedLandmarkIds.append(normalized)
        persistPinnedIds()
    }

    /// Removes `landmarkId` from the favorites list.
    func unpin(_ landmarkId: String) {
        guard activeGridKey != nil else { return }
        guard let normalized = Self.normalizedLandmarkId(landmarkId) else { return }
        let before = pinnedLandmarkIds.count
        pinnedLandmarkIds.removeAll { $0 == normalized }
        if pinnedLandmarkIds.count != before {
            persistPinnedIds()
        }
    }

    /// Toggles pin state for `landmarkId` and returns the new pinned state.
    @discardableResult
    func togglePin(_ landmarkId: String) -> Bool {
        if isPinned(landmarkId) {
            unpin(landmarkId)
            return false
        }
        pin(landmarkId)
        return isPinned(landmarkId)
    }

    /// Reorders pinned landmarks using SwiftUI `IndexSet` move semantics.
    func reorder(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard activeGridKey != nil else { return }
        guard !source.isEmpty else { return }
        let validSource = source.filter { $0 >= 0 && $0 < pinnedLandmarkIds.count }
        guard !validSource.isEmpty else { return }
        let moving = validSource.map { pinnedLandmarkIds[$0] }
        let clampedDestination = max(0, min(destination, pinnedLandmarkIds.count))
        let removedBeforeDestination = validSource.filter { $0 < clampedDestination }.count
        var updated = pinnedLandmarkIds
        for index in validSource.sorted(by: >) {
            updated.remove(at: index)
        }
        let insertIndex = max(0, min(clampedDestination - removedBeforeDestination, updated.count))
        updated.insert(contentsOf: moving, at: insertIndex)
        guard updated != pinnedLandmarkIds else { return }
        pinnedLandmarkIds = updated
        persistPinnedIds()
    }

    /// Moves `landmarkId` to `targetIndex` (clamped to valid bounds).
    func move(landmarkId: String, toIndex targetIndex: Int) {
        guard activeGridKey != nil else { return }
        guard let normalized = Self.normalizedLandmarkId(landmarkId),
              let currentIndex = pinnedLandmarkIds.firstIndex(of: normalized) else { return }
        let clampedTarget = max(0, min(targetIndex, pinnedLandmarkIds.count - 1))
        guard currentIndex != clampedTarget else { return }
        var updated = pinnedLandmarkIds
        let item = updated.remove(at: currentIndex)
        updated.insert(item, at: clampedTarget)
        pinnedLandmarkIds = updated
        persistPinnedIds()
    }

    /// Moves `landmarkId` one slot earlier in the favorites bar.
    func moveUp(_ landmarkId: String) {
        guard let normalized = Self.normalizedLandmarkId(landmarkId),
              let index = pinnedLandmarkIds.firstIndex(of: normalized),
              index > 0 else { return }
        move(landmarkId: normalized, toIndex: index - 1)
    }

    /// Moves `landmarkId` one slot later in the favorites bar.
    func moveDown(_ landmarkId: String) {
        guard let normalized = Self.normalizedLandmarkId(landmarkId),
              let index = pinnedLandmarkIds.firstIndex(of: normalized),
              index + 1 < pinnedLandmarkIds.count else { return }
        move(landmarkId: normalized, toIndex: index + 1)
    }

    /// Removes pinned IDs that no longer exist in `validLandmarkIds`.
    func pruneOrphans(validLandmarkIds: Set<String>) {
        guard activeGridKey != nil else { return }
        let normalizedValid = Set(validLandmarkIds.compactMap(Self.normalizedLandmarkId))
        let filtered = pinnedLandmarkIds.filter { normalizedValid.contains($0) }
        guard filtered != pinnedLandmarkIds else { return }
        pinnedLandmarkIds = filtered
        persistPinnedIds()
    }

    /// Resolves available landmarks in the persisted favorites order, omitting
    /// any pinned IDs not currently present in `landmarks`.
    func orderedPinnedLandmarks(from landmarks: [TextModeLandmark]) -> [TextModeLandmark] {
        guard !pinnedLandmarkIds.isEmpty, !landmarks.isEmpty else { return [] }
        var byNormalizedId: [String: TextModeLandmark] = [:]
        for landmark in landmarks {
            if let key = Self.normalizedLandmarkId(landmark.id), byNormalizedId[key] == nil {
                byNormalizedId[key] = landmark
            }
        }
        return pinnedLandmarkIds.compactMap { byNormalizedId[$0] }
    }

    // MARK: - Persistence

    private func loadPinnedIds(forGridKey gridKey: String) -> [String] {
        guard let stored = defaults.stringArray(forKey: Self.defaultsKey(forGridKey: gridKey)) else {
            return []
        }
        var seen = Set<String>()
        var deduped: [String] = []
        for raw in stored {
            guard let normalized = Self.normalizedLandmarkId(raw), !seen.contains(normalized) else {
                continue
            }
            seen.insert(normalized)
            deduped.append(normalized)
        }
        return deduped
    }

    private func persistPinnedIds() {
        guard let activeGridKey else { return }
        defaults.set(pinnedLandmarkIds, forKey: Self.defaultsKey(forGridKey: activeGridKey))
    }
}
