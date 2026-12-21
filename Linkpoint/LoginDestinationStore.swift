// LoginDestinationStore.swift — Per-account login favorites, recent regions,
// privacy preference, and grid-scoped starter destinations.
//
// Pure-Swift model & persistence store compiled in `LinkpointCore` and
// `Linkpoint.app`. Stores only non-sensitive destination metadata (region
// names, landmark labels, and coordinates) under per-account `UserDefaults`
// keys via `AccountUserDefaults` and `RecentTeleportCodec`. Never stores
// credentials, session tokens, or private inventory IDs in shared global keys,
// and fails open on corrupt or missing data so login is never blocked.

import Foundation

/// Per-account privacy preference controlling whether personal favorite
/// landmarks and recently visited regions appear in the login `Start at` menu.
struct LoginDestinationPrivacyPreferences: AccountJSONPreferences, Equatable {
    static let prefsDomain = "login.destination_privacy"
    static let `default` = LoginDestinationPrivacyPreferences(showDestinationsAtLogin: true)

    var showDestinationsAtLogin: Bool
}

/// Cached favorite landmark destination shown in the login `Start at` menu.
/// Contains only non-sensitive destination metadata (label, region name, coordinates).
struct LoginFavoriteLandmark: Codable, Equatable, Hashable, Identifiable {
    let label: String
    let regionName: String
    let x: Int
    let y: Int
    let z: Int
    let updatedAtMs: Int64

    var id: String {
        "\(label.lowercased())|\(regionName.lowercased())|\(x)|\(y)|\(z)"
    }

    init(
        label: String,
        regionName: String,
        x: Int = SlurlParser.defaultX,
        y: Int = SlurlParser.defaultY,
        z: Int = SlurlParser.defaultZ,
        updatedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        let trimmedRegion = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.regionName = trimmedRegion
        self.label = trimmedLabel.isEmpty ? trimmedRegion : trimmedLabel
        self.x = min(SlurlParser.maxXY, max(SlurlParser.minXY, x))
        self.y = min(SlurlParser.maxXY, max(SlurlParser.minXY, y))
        self.z = min(SlurlParser.maxZ, max(SlurlParser.minZ, z))
        self.updatedAtMs = updatedAtMs
    }

    var destination: SlurlDestination {
        SlurlDestination(region: regionName, x: x, y: y, z: z)
    }

    var startLocationUri: String {
        destination.toStartLocationUri()
    }

    /// Human-readable label shown in the login menu and `Start at` button.
    var menuLabel: String {
        if label.caseInsensitiveCompare(regionName) == .orderedSame {
            return destination.toDisplayLabel()
        }
        return "\(label) — \(regionName)"
    }
}

/// Persisted recent region entry formatted for the login `Start at` menu.
struct LoginRecentRegion: Equatable, Hashable, Identifiable {
    let regionName: String
    let regionHandle: Int64
    let x: Int
    let y: Int
    let z: Int
    let timestampMs: Int64

    var id: String {
        "\(regionName.lowercased())|\(x)|\(y)|\(z)"
    }

    init(entry: TeleportHistoryEntry) {
        regionName = entry.regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        regionHandle = entry.regionHandle
        x = LoginRecentRegion.clampedRoundedCoordinate(
            entry.x, minimum: SlurlParser.minXY, maximum: SlurlParser.maxXY
        )
        y = LoginRecentRegion.clampedRoundedCoordinate(
            entry.y, minimum: SlurlParser.minXY, maximum: SlurlParser.maxXY
        )
        z = LoginRecentRegion.clampedRoundedCoordinate(
            entry.z, minimum: SlurlParser.minZ, maximum: SlurlParser.maxZ
        )
        timestampMs = entry.timestampMs
    }

    /// Session 1459: rounded coordinate clamped to
    /// `minimum...maximum` without trapping. The
    /// clamp used to sit outside `Int(value.rounded())`,
    /// so a persisted recent-region coordinate that
    /// was NaN, infinite, or out of Int range trapped
    /// on login-menu load instead of failing open.
    /// NaN reads as `minimum`; in-range rounding is
    /// unchanged.
    static func clampedRoundedCoordinate(
        _ value: Float,
        minimum: Int,
        maximum: Int
    ) -> Int {
        guard value.isFinite else {
            if value.isNaN { return minimum }
            return value > 0 ? maximum : minimum
        }
        if value >= Float(maximum) { return maximum }
        if value <= Float(minimum) { return minimum }
        return Int(value.rounded())
    }

    var destination: SlurlDestination {
        SlurlDestination(region: regionName, x: x, y: y, z: z)
    }

    var startLocationUri: String {
        destination.toStartLocationUri()
    }

    var menuLabel: String {
        destination.toDisplayLabel()
    }
}

/// Grid-scoped curated starter fallback destination for the login `Start at` menu.
struct LoginStarterDestination: Equatable, Hashable, Identifiable {
    let id: String
    let label: String
    let destination: SlurlDestination

    var startLocationUri: String {
        destination.toStartLocationUri()
    }
}

/// Complete, offline-ready snapshot of destinations for the login `Start at` menu.
struct LoginDestinationMenuSnapshot: Equatable {
    let showPersonalDestinations: Bool
    let favorites: [LoginFavoriteLandmark]
    let recentRegions: [LoginRecentRegion]
    let starterDestinations: [LoginStarterDestination]
    let hasStoredPersonalHistory: Bool

    static let empty = LoginDestinationMenuSnapshot(
        showPersonalDestinations: true,
        favorites: [],
        recentRegions: [],
        starterDestinations: [],
        hasStoredPersonalHistory: false
    )
}

/// Stateless per-account persistence store for login favorites, recent regions,
/// privacy preferences, and grid-scoped curated starter destinations.
enum LoginDestinationStore {
    static let recentRegionsDomain = "login.recent_regions"
    static let favoriteLandmarksDomain = "login.favorite_landmarks"
    static let maxRecentRegions = 12
    static let maxFavoriteLandmarks = 32

    private struct AccountKey {
        let gridKey: String
        let name: String
    }

    private static func normalizedAccount(gridKey: String, name: String) -> AccountKey? {
        let trimmedGrid = gridKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmedGrid.isEmpty, !trimmedName.isEmpty else { return nil }
        return AccountKey(gridKey: trimmedGrid, name: trimmedName)
    }

    // MARK: - Privacy Preference

    static func showDestinationsAtLogin(
        gridKey: String,
        name: String,
        defaults: UserDefaults = .standard
    ) -> Bool {
        guard let account = normalizedAccount(gridKey: gridKey, name: name) else {
            return LoginDestinationPrivacyPreferences.default.showDestinationsAtLogin
        }
        return LoginDestinationPrivacyPreferences.load(
            gridKey: account.gridKey,
            name: account.name,
            defaults: defaults
        ).showDestinationsAtLogin
    }

    static func setShowDestinationsAtLogin(
        _ enabled: Bool,
        gridKey: String,
        name: String,
        defaults: UserDefaults = .standard
    ) {
        guard let account = normalizedAccount(gridKey: gridKey, name: name) else { return }
        LoginDestinationPrivacyPreferences(showDestinationsAtLogin: enabled).save(
            gridKey: account.gridKey,
            name: account.name,
            defaults: defaults
        )
    }

    // MARK: - Recent Regions (RecentTeleportCodec + AccountUserDefaults)

    static func loadRecentRegions(
        gridKey: String,
        name: String,
        defaults: UserDefaults = .standard
    ) -> [LoginRecentRegion] {
        guard let account = normalizedAccount(gridKey: gridKey, name: name) else {
            return []
        }
        let raw = AccountUserDefaults.loadString(
            domain: recentRegionsDomain,
            gridKey: account.gridKey,
            name: account.name,
            defaults: defaults
        )
        let decoded = RecentTeleportCodec.decode(raw)
        return deduplicateByRegion(decoded, limit: maxRecentRegions)
            .map(LoginRecentRegion.init(entry:))
    }

    @discardableResult
    static func recordRecentRegion(
        gridKey: String,
        name: String,
        regionName: String,
        regionHandle: Int64 = 0,
        x: Float = Float(SlurlParser.defaultX),
        y: Float = Float(SlurlParser.defaultY),
        z: Float = Float(SlurlParser.defaultZ),
        timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        defaults: UserDefaults = .standard
    ) -> [LoginRecentRegion] {
        guard let account = normalizedAccount(gridKey: gridKey, name: name) else {
            return []
        }
        let trimmedRegion = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRegion.isEmpty else {
            return loadRecentRegions(gridKey: gridKey, name: name, defaults: defaults)
        }

        let clampedX = clampedCoordinate(
            x, minimum: SlurlParser.minXY, maximum: SlurlParser.maxXY
        )
        let clampedY = clampedCoordinate(
            y, minimum: SlurlParser.minXY, maximum: SlurlParser.maxXY
        )
        let clampedZ = clampedCoordinate(
            z, minimum: SlurlParser.minZ, maximum: SlurlParser.maxZ
        )
        let incoming = TeleportHistoryEntry(
            regionName: trimmedRegion,
            regionHandle: regionHandle,
            x: clampedX,
            y: clampedY,
            z: clampedZ,
            timestampMs: timestampMs
        )

        let rawExisting = AccountUserDefaults.loadString(
            domain: recentRegionsDomain,
            gridKey: account.gridKey,
            name: account.name,
            defaults: defaults
        )
        let existing = RecentTeleportCodec.decode(rawExisting)
        let merged = TeleportHistoryFilter.mergeRecent(
            incoming: [incoming],
            existing: existing,
            maxEntries: TeleportHistoryFilter.defaultMaxRecent
        )
        let deduped = deduplicateByRegion(merged, limit: maxRecentRegions)
        let encoded = RecentTeleportCodec.encode(deduped)
        AccountUserDefaults.saveString(
            encoded,
            domain: recentRegionsDomain,
            gridKey: account.gridKey,
            name: account.name,
            defaults: defaults
        )
        return deduped.map(LoginRecentRegion.init(entry:))
    }

    /// Session 1459: Float clamp that never persists
    /// NaN (`min`/`max` propagate it, and the stored
    /// recent then trapped on decode). NaN reads as
    /// `minimum`, infinities saturate.
    private static func clampedCoordinate(
        _ value: Float,
        minimum: Int,
        maximum: Int
    ) -> Float {
        guard value.isFinite else {
            if value.isNaN { return Float(minimum) }
            return value > 0 ? Float(maximum) : Float(minimum)
        }
        return min(Float(maximum), max(Float(minimum), value))
    }

    private static func deduplicateByRegion(
        _ entries: [TeleportHistoryEntry],
        limit: Int
    ) -> [TeleportHistoryEntry] {
        var seenRegionKeys: Set<String> = []
        var result: [TeleportHistoryEntry] = []
        for entry in entries {
            let trimmed = entry.regionName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            guard seenRegionKeys.insert(key).inserted else { continue }
            result.append(entry)
            if result.count >= limit { break }
        }
        return result
    }

    // MARK: - Favorite Landmarks (AccountUserDefaults JSON)

    static func loadFavoriteLandmarks(
        gridKey: String,
        name: String,
        defaults: UserDefaults = .standard
    ) -> [LoginFavoriteLandmark] {
        guard let account = normalizedAccount(gridKey: gridKey, name: name) else {
            return []
        }
        let stored = AccountUserDefaults.loadJSON(
            [LoginFavoriteLandmark].self,
            domain: favoriteLandmarksDomain,
            gridKey: account.gridKey,
            name: account.name,
            defaultValue: [],
            defaults: defaults
        )
        return normalizeFavorites(stored)
    }

    @discardableResult
    static func saveFavoriteLandmark(
        gridKey: String,
        name: String,
        label: String,
        regionName: String,
        x: Int = SlurlParser.defaultX,
        y: Int = SlurlParser.defaultY,
        z: Int = SlurlParser.defaultZ,
        timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        defaults: UserDefaults = .standard
    ) -> [LoginFavoriteLandmark] {
        guard let account = normalizedAccount(gridKey: gridKey, name: name) else {
            return []
        }
        let trimmedRegion = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRegion.isEmpty else {
            return loadFavoriteLandmarks(gridKey: gridKey, name: name, defaults: defaults)
        }
        let candidate = LoginFavoriteLandmark(
            label: label,
            regionName: trimmedRegion,
            x: x,
            y: y,
            z: z,
            updatedAtMs: timestampMs
        )
        var existing = loadFavoriteLandmarks(gridKey: gridKey, name: name, defaults: defaults)
        existing.removeAll {
            $0.label.caseInsensitiveCompare(candidate.label) == .orderedSame
        }
        existing.insert(candidate, at: 0)
        let normalized = normalizeFavorites(existing)
        AccountUserDefaults.saveJSON(
            normalized,
            domain: favoriteLandmarksDomain,
            gridKey: account.gridKey,
            name: account.name,
            defaults: defaults
        )
        return normalized
    }

    @discardableResult
    static func removeFavoriteLandmark(
        gridKey: String,
        name: String,
        label: String,
        defaults: UserDefaults = .standard
    ) -> [LoginFavoriteLandmark] {
        guard let account = normalizedAccount(gridKey: gridKey, name: name) else {
            return []
        }
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLabel.isEmpty else {
            return loadFavoriteLandmarks(gridKey: gridKey, name: name, defaults: defaults)
        }
        var existing = loadFavoriteLandmarks(gridKey: gridKey, name: name, defaults: defaults)
        let beforeCount = existing.count
        existing.removeAll {
            $0.label.caseInsensitiveCompare(trimmedLabel) == .orderedSame
        }
        if existing.count != beforeCount {
            AccountUserDefaults.saveJSON(
                existing,
                domain: favoriteLandmarksDomain,
                gridKey: account.gridKey,
                name: account.name,
                defaults: defaults
            )
        }
        return existing
    }

    private static func normalizeFavorites(
        _ favorites: [LoginFavoriteLandmark]
    ) -> [LoginFavoriteLandmark] {
        // Session 1459: rebuild through the clamping
        // init — Codable's synthesized init bypasses
        // it, so stored JSON could carry coordinates
        // past the SLurl bounds (and untrimmed labels)
        // straight into the login menu destination.
        let sorted = favorites
            .map {
                LoginFavoriteLandmark(
                    label: $0.label,
                    regionName: $0.regionName,
                    x: $0.x,
                    y: $0.y,
                    z: $0.z,
                    updatedAtMs: $0.updatedAtMs
                )
            }
            .filter { !$0.regionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.updatedAtMs > $1.updatedAtMs }
        var seenLabels: Set<String> = []
        var result: [LoginFavoriteLandmark] = []
        for favorite in sorted {
            let key = favorite.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty, seenLabels.insert(key).inserted else { continue }
            result.append(favorite)
            if result.count >= maxFavoriteLandmarks { break }
        }
        return result
    }

    // MARK: - Clear History

    static func clear(
        gridKey: String,
        name: String,
        defaults: UserDefaults = .standard
    ) {
        guard let account = normalizedAccount(gridKey: gridKey, name: name) else { return }
        let recentKey = AccountUserDefaults.key(
            domain: recentRegionsDomain,
            gridKey: account.gridKey,
            name: account.name
        )
        let favoritesKey = AccountUserDefaults.key(
            domain: favoriteLandmarksDomain,
            gridKey: account.gridKey,
            name: account.name
        )
        defaults.removeObject(forKey: recentKey)
        defaults.removeObject(forKey: favoritesKey)
    }

    // MARK: - Grid-Scoped Curated Starter Destinations

    static func starterDestinations(forGridKey gridKey: String?) -> [LoginStarterDestination] {
        DestinationGuideCatalog.destinations(forGridKey: gridKey).compactMap { item in
            guard let parsed = SlurlParser.parse(item.slurl) else { return nil }
            let destination = SlurlDestination(
                region: parsed.region,
                x: parsed.x,
                y: parsed.y,
                z: parsed.z
            )
            return LoginStarterDestination(
                id: item.id,
                label: item.name,
                destination: destination
            )
        }
    }

    // MARK: - Login Menu Snapshot

    static func menuSnapshot(
        gridKey: String,
        name: String,
        defaults: UserDefaults = .standard
    ) -> LoginDestinationMenuSnapshot {
        let starters = starterDestinations(forGridKey: gridKey)
        let showPersonal = showDestinationsAtLogin(
            gridKey: gridKey,
            name: name,
            defaults: defaults
        )
        let storedFavorites = loadFavoriteLandmarks(
            gridKey: gridKey,
            name: name,
            defaults: defaults
        )
        let storedRecents = loadRecentRegions(
            gridKey: gridKey,
            name: name,
            defaults: defaults
        )
        let hasHistory = !storedFavorites.isEmpty || !storedRecents.isEmpty
        return LoginDestinationMenuSnapshot(
            showPersonalDestinations: showPersonal,
            favorites: showPersonal ? storedFavorites : [],
            recentRegions: showPersonal ? storedRecents : [],
            starterDestinations: starters,
            hasStoredPersonalHistory: hasHistory
        )
    }
}
