// TeleportHistoryPersistenceStore.swift — Pure-Swift per-account, per-grid
// teleport history persistence store.
//
// Persists JSON-encoded `TeleportHistoryState` (Back and Forward stacks,
// capped at `TeleportHistoryState.maxEntries`) in `UserDefaults`, keyed by
// normalized grid key and account name. Mirrors `LandmarkFavoritesStore` and
// compiles inside `LinkpointCore` so persistence, per-account isolation,
// clearing, and corrupt-payload fallback are unit-tested via `swift test`.

import Foundation
import Observation

/// Dedicated per-account, per-grid store for persisted teleport history
/// (`backStack` and `forwardStack`) used by `NavigationCoordinator` and
/// surfaced in `PlacesDrawerView`.
@MainActor
@Observable
final class TeleportHistoryPersistenceStore {
    static let defaultsKeyPrefix = "linkpoint.teleportHistory.v1."

    /// Current teleport history state for the bound account and grid.
    private(set) var state = TeleportHistoryState()

    /// Currently bound normalized grid key, if any.
    private(set) var activeGridKey: String?

    /// Currently bound normalized account key, if any.
    private(set) var activeAccountKey: String?

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - Key normalization

    /// Normalizes a grid key into a safe `UserDefaults` key segment.
    static func normalizedGridKey(_ gridKey: String?) -> String {
        sanitizeKeyComponent(gridKey)
    }

    /// Normalizes an account name into a safe `UserDefaults` key segment.
    static func normalizedAccountKey(_ accountName: String?) -> String {
        sanitizeKeyComponent(accountName)
    }

    /// `UserDefaults` key for a `(gridKey, accountName)` pair.
    static func defaultsKey(gridKey: String?, accountName: String?) -> String {
        "\(defaultsKeyPrefix)\(normalizedGridKey(gridKey)).\(normalizedAccountKey(accountName))"
    }

    private static func sanitizeKeyComponent(_ raw: String?) -> String {
        guard let trimmed = raw?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
            !trimmed.isEmpty else {
            return "default"
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let sanitized = trimmed.unicodeScalars.map { scalar -> String in
            allowed.contains(scalar) ? String(scalar) : "_"
        }.joined()
        return sanitized.isEmpty ? "default" : sanitized
    }

    // MARK: - Account lifecycle

    /// Binds the store to `(gridKey, accountName)` and loads that account's
    /// persisted teleport history. Returns the loaded state.
    @discardableResult
    func bindAccount(gridKey: String?, accountName: String?) -> TeleportHistoryState {
        let normalizedGrid = Self.normalizedGridKey(gridKey)
        let normalizedAccount = Self.normalizedAccountKey(accountName)
        activeGridKey = normalizedGrid
        activeAccountKey = normalizedAccount
        let loaded = loadState(gridKey: normalizedGrid, accountName: normalizedAccount)
        state = loaded
        return loaded
    }

    /// Clears in-memory state on disconnect without deleting persisted entries.
    func unbindAccount() {
        activeGridKey = nil
        activeAccountKey = nil
        state = TeleportHistoryState()
    }

    /// Updates in-memory state (enforcing the 32-entry per-stack cap) and
    /// persists it to `UserDefaults` when bound to an account.
    func save(_ newState: TeleportHistoryState) {
        let clamped = Self.clamped(newState)
        state = clamped
        guard let activeGridKey, let activeAccountKey else { return }
        let key = Self.defaultsKey(gridKey: activeGridKey, accountName: activeAccountKey)
        guard let data = try? JSONEncoder().encode(clamped) else { return }
        defaults.set(data, forKey: key)
    }

    /// Clears both in-memory stacks and persisted entries for the currently
    /// bound account and grid.
    func clearActiveHistory() {
        state = TeleportHistoryState()
        guard let activeGridKey, let activeAccountKey else { return }
        let key = Self.defaultsKey(gridKey: activeGridKey, accountName: activeAccountKey)
        defaults.removeObject(forKey: key)
    }

    /// Removes persisted teleport history for `(gridKey, accountName)` and
    /// clears in-memory state if it matches the active binding.
    func clearAccountData(gridKey: String?, accountName: String?) {
        let normalizedGrid = Self.normalizedGridKey(gridKey)
        let normalizedAccount = Self.normalizedAccountKey(accountName)
        let key = Self.defaultsKey(gridKey: normalizedGrid, accountName: normalizedAccount)
        defaults.removeObject(forKey: key)
        if activeGridKey == normalizedGrid && activeAccountKey == normalizedAccount {
            state = TeleportHistoryState()
        }
    }

    // MARK: - Persistence helpers

    private func loadState(gridKey: String, accountName: String) -> TeleportHistoryState {
        let key = Self.defaultsKey(gridKey: gridKey, accountName: accountName)
        guard let data = defaults.data(forKey: key) else {
            return TeleportHistoryState()
        }
        guard let decoded = try? JSONDecoder().decode(TeleportHistoryState.self, from: data) else {
            return TeleportHistoryState()
        }
        return Self.clamped(decoded)
    }

    private static func clamped(_ history: TeleportHistoryState) -> TeleportHistoryState {
        var result = TeleportHistoryState()
        result.backStack = Array(history.backStack.suffix(TeleportHistoryState.maxEntries))
        result.forwardStack = Array(history.forwardStack.suffix(TeleportHistoryState.maxEntries))
        return result
    }
}
