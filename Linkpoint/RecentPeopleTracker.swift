// Linkpoint for iOS — pure-Swift recent people encounter tracker,
// versioned per-account JSON persistence, and filter/sort logic.
//
// Pure Foundation — no UIKit, SwiftUI, or `linkpoint_base` imports —
// so both the Xcode app target and SwiftPM `LinkpointCore` / `LinkpointTests`
// compile and test it cleanly on Linux and macOS.

import Foundation

/// How a resident was most recently encountered during a session.
enum RecentInteractionSource: String, Codable, CaseIterable, Equatable, Hashable, Sendable {
    case localChat = "LOCAL_CHAT"
    case im = "IM"
    case nearby = "NEARBY"
    case leftRegion = "LEFT_REGION"

    var localizationKey: String {
        switch self {
        case .localChat:
            return "people.recent.source.local_chat"
        case .im:
            return "people.recent.source.im"
        case .nearby:
            return "people.recent.source.nearby"
        case .leftRegion:
            return "people.recent.source.left_region"
        }
    }
}

/// A resident recently encountered via local chat, instant message, or radar presence.
struct RecentPerson: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let name: String?
    let source: RecentInteractionSource
    let lastSeenAtMs: Int64
}

/// Source filter options for `RecentPeopleView`.
enum RecentPeopleFilter: String, CaseIterable, Identifiable, Equatable, Sendable {
    case all
    case chat
    case im
    case nearby

    var id: String { rawValue }

    var localizationKey: String {
        switch self {
        case .all:
            return "people.recent.filter.all"
        case .chat:
            return "people.recent.filter.chat"
        case .im:
            return "people.recent.filter.im"
        case .nearby:
            return "people.recent.filter.nearby"
        }
    }
}

/// Sort modes for `RecentPeopleView`.
enum RecentPeopleSort: String, CaseIterable, Identifiable, Equatable, Sendable {
    case mostRecent
    case name

    var id: String { rawValue }

    var localizationKey: String {
        switch self {
        case .mostRecent:
            return "people.recent.sort.most_recent"
        case .name:
            return "people.recent.sort.name"
        }
    }
}

/// Wire-format record for persisted recent people entries.
struct PersistedRecentPerson: Codable, Equatable, Sendable {
    let id: String
    let name: String?
    let source: String
    let lastSeenAtMs: Int64

    init(
        id: String,
        name: String? = nil,
        source: String = RecentInteractionSource.nearby.rawValue,
        lastSeenAtMs: Int64 = 0
    ) {
        self.id = id
        self.name = name
        self.source = source
        self.lastSeenAtMs = lastSeenAtMs
    }
}

/// Versioned on-disk snapshot for per-account recent people history.
struct RecentPeopleSnapshot: Codable, Equatable, Sendable {
    static let currentVersion = 1

    let version: Int
    let entries: [PersistedRecentPerson]

    init(
        version: Int = RecentPeopleSnapshot.currentVersion,
        entries: [PersistedRecentPerson] = []
    ) {
        self.version = version
        self.entries = entries
    }
}

/// Bounded JSON serializer/deserializer for per-account `RecentPerson` snapshots.
///
/// Drops malformed or null UUIDs, clamps display names to `maxNameLength`,
/// deduplicates entries by resident UUID (keeping the newest timestamp and
/// preserving non-nil names), sorts newest-first, and caps at `RecentPeopleTracker.maxEntries`.
enum RecentPeopleCodec {
    static let maxNameLength = 120
    static let nullUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    static func cleanName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.count > maxNameLength {
            return String(trimmed.prefix(maxNameLength))
        }
        return trimmed
    }

    static func sortNewestFirst(_ people: [RecentPerson]) -> [RecentPerson] {
        people.sorted { lhs, rhs in
            if lhs.lastSeenAtMs != rhs.lastSeenAtMs {
                return lhs.lastSeenAtMs > rhs.lastSeenAtMs
            }
            return lhs.id.uuidString.lowercased() < rhs.id.uuidString.lowercased()
        }
    }

    static func encode(_ entries: [RecentPerson]) -> Data? {
        let filtered = entries.filter { $0.id != nullUUID }
        let bounded = Array(sortNewestFirst(filtered).prefix(RecentPeopleTracker.maxEntries))
        let persisted = bounded.map { person in
            PersistedRecentPerson(
                id: person.id.uuidString.lowercased(),
                name: cleanName(person.name),
                source: person.source.rawValue,
                lastSeenAtMs: max(0, person.lastSeenAtMs)
            )
        }
        let snapshot = RecentPeopleSnapshot(entries: persisted)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(snapshot)
    }

    static func decode(_ data: Data) -> [RecentPerson] {
        guard !data.isEmpty else { return [] }
        let decoder = JSONDecoder()
        let rawEntries: [PersistedRecentPerson]
        if let snapshot = try? decoder.decode(RecentPeopleSnapshot.self, from: data) {
            rawEntries = snapshot.entries
        } else if let legacyList = try? decoder.decode([PersistedRecentPerson].self, from: data) {
            rawEntries = legacyList
        } else {
            return []
        }

        var byId: [UUID: RecentPerson] = [:]
        byId.reserveCapacity(min(rawEntries.count, RecentPeopleTracker.maxEntries))

        for item in rawEntries {
            let trimmedId = item.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let uuid = UUID(uuidString: trimmedId), uuid != nullUUID else {
                continue
            }
            let source = RecentInteractionSource(rawValue: item.source) ?? .nearby
            let name = cleanName(item.name)
            let ts = max(0, item.lastSeenAtMs)

            if let existing = byId[uuid] {
                if ts > existing.lastSeenAtMs {
                    byId[uuid] = RecentPerson(
                        id: uuid,
                        name: name ?? existing.name,
                        source: source,
                        lastSeenAtMs: ts
                    )
                } else if existing.name == nil, let name {
                    byId[uuid] = RecentPerson(
                        id: existing.id,
                        name: name,
                        source: existing.source,
                        lastSeenAtMs: existing.lastSeenAtMs
                    )
                }
            } else {
                byId[uuid] = RecentPerson(
                    id: uuid,
                    name: name,
                    source: source,
                    lastSeenAtMs: ts
                )
            }
        }

        return Array(sortNewestFirst(Array(byId.values)).prefix(RecentPeopleTracker.maxEntries))
    }
}

/// Per-account JSON persistence backed by `AccountFileStore` under
/// `recent_people/<grid>_<name>/recent-people.json`.
struct RecentPeopleStore {
    static let storageCategory = "recent_people"
    static let storageFileName = "recent-people.json"

    private let fileStore: AccountFileStore

    init(
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        fileStore = AccountFileStore(
            category: Self.storageCategory,
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: rootDirectory,
            fileManager: fileManager
        )
    }

    func load(gridKey: String, name: String) -> [RecentPerson] {
        guard let data = fileStore.loadData(
            fileName: Self.storageFileName,
            gridKey: gridKey,
            name: name
        ) else {
            return []
        }
        return RecentPeopleCodec.decode(data)
    }

    @discardableResult
    func save(_ entries: [RecentPerson], gridKey: String, name: String) -> Bool {
        guard let data = RecentPeopleCodec.encode(entries) else {
            return false
        }
        return fileStore.saveData(
            data,
            fileName: Self.storageFileName,
            gridKey: gridKey,
            name: name
        )
    }

    @discardableResult
    func clear(gridKey: String, name: String) -> Bool {
        fileStore.remove(
            fileName: Self.storageFileName,
            gridKey: gridKey,
            name: name,
            missingSucceeds: true
        )
    }
}

/// Pure-Swift, thread-safe tracker for recently encountered residents.
///
/// Derives entries exclusively from existing session streams (local chat,
/// IM, nearby radar, and resolved names) with zero additional protocol packets.
/// Bounded to `maxEntries` (default 200), evicting the oldest entries first.
final class RecentPeopleTracker: @unchecked Sendable {
    static let maxEntries = 200
    static let nearbyTouchIntervalMs: Int64 = 60_000

    private let maxEntries: Int
    private let lock = NSLock()
    private var entries: [UUID: RecentPerson] = [:]

    init(maxEntries: Int = RecentPeopleTracker.maxEntries) {
        self.maxEntries = max(1, maxEntries)
    }

    /// Returns the current recent residents sorted by most recent timestamp descending.
    func snapshot() -> [RecentPerson] {
        lock.lock()
        defer { lock.unlock() }
        return snapshotLocked()
    }

    /// Clears all tracked residents and returns an empty snapshot.
    @discardableResult
    func clear() -> [RecentPerson] {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
        return []
    }

    /// Replaces the tracked set with `persistedEntries`, excluding `selfId` and
    /// `RecentPeopleCodec.nullUUID`, refreshing names via `knownNameLookup`,
    /// and enforcing `maxEntries`.
    @discardableResult
    func hydrate(
        _ persistedEntries: [RecentPerson],
        selfId: UUID? = nil,
        knownNameLookup: (UUID) -> String? = { _ in nil }
    ) -> [RecentPerson] {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
        for item in persistedEntries {
            if isExcluded(item.id, selfId: selfId) { continue }
            let resolvedName = RecentPeopleCodec.cleanName(knownNameLookup(item.id))
                ?? RecentPeopleCodec.cleanName(item.name)
            let ts = max(0, item.lastSeenAtMs)
            if let existing = entries[item.id] {
                if ts >= existing.lastSeenAtMs {
                    entries[item.id] = RecentPerson(
                        id: item.id,
                        name: resolvedName ?? existing.name,
                        source: item.source,
                        lastSeenAtMs: ts
                    )
                }
            } else {
                entries[item.id] = RecentPerson(
                    id: item.id,
                    name: resolvedName,
                    source: item.source,
                    lastSeenAtMs: ts
                )
            }
        }
        evictOverflowLocked()
        return snapshotLocked()
    }

    /// Records a single resident interaction. Returns the updated snapshot if state
    /// changed, or `nil` if the resident was excluded or nothing changed.
    func record(
        id: UUID,
        name: String?,
        source: RecentInteractionSource,
        timestampMs: Int64,
        selfId: UUID? = nil
    ) -> [RecentPerson]? {
        lock.lock()
        defer { lock.unlock() }
        guard upsertLocked(
            id: id,
            name: name,
            source: source,
            timestampMs: timestampMs,
            selfId: selfId
        ) else {
            return nil
        }
        evictOverflowLocked()
        return snapshotLocked()
    }

    /// Records a live incoming `LocalChatEntry`. Excludes historical replays,
    /// outgoing lines, object IMs, system lines, self, and null UUIDs.
    func recordLocalChatEntry(
        _ entry: LocalChatEntry,
        selfId: UUID? = nil,
        knownNameLookup: (UUID) -> String? = { _ in nil }
    ) -> [RecentPerson]? {
        guard !entry.history, !entry.outgoing, entry.kind == .local else {
            return nil
        }
        guard let fromId = entry.fromId, !isExcluded(fromId, selfId: selfId) else {
            return nil
        }
        let resolvedName = RecentPeopleCodec.cleanName(knownNameLookup(fromId))
            ?? RecentPeopleCodec.cleanName(entry.fromName)
        return record(
            id: fromId,
            name: resolvedName,
            source: .localChat,
            timestampMs: entry.timestampMs,
            selfId: selfId
        )
    }

    /// Records a live 1-to-1 IM entry (incoming or outgoing). Excludes historical
    /// replays, self, and null UUIDs.
    func recordImEntry(
        partnerId: UUID,
        fromId: UUID?,
        fromName: String,
        outgoing: Bool,
        history: Bool,
        timestampMs: Int64,
        selfId: UUID? = nil,
        knownNameLookup: (UUID) -> String? = { _ in nil }
    ) -> [RecentPerson]? {
        guard !history else { return nil }
        let targetId = partnerId
        guard !isExcluded(targetId, selfId: selfId) else { return nil }
        let resolvedName: String?
        if outgoing {
            resolvedName = RecentPeopleCodec.cleanName(knownNameLookup(targetId))
        } else {
            let senderId = fromId ?? targetId
            resolvedName = RecentPeopleCodec.cleanName(knownNameLookup(senderId))
                ?? RecentPeopleCodec.cleanName(fromName)
        }
        return record(
            id: targetId,
            name: resolvedName,
            source: .im,
            timestampMs: timestampMs,
            selfId: selfId
        )
    }

    /// Records residents present in a live radar snapshot and marks departed
    /// residents by diffing `previousNearbyIds` against `currentNearby`.
    ///
    /// Preserves richer `.localChat` and `.im` sources on routine radar ticks
    /// and departures, while transitioning returning `.leftRegion` residents
    /// back to `.nearby` and departing `.nearby` residents to `.leftRegion`.
    func recordNearbyUpdate(
        currentNearby: [(id: UUID, name: String?)],
        previousNearbyIds: Set<UUID>,
        timestampMs: Int64,
        selfId: UUID? = nil,
        knownNameLookup: (UUID) -> String? = { _ in nil }
    ) -> [RecentPerson]? {
        lock.lock()
        defer { lock.unlock() }
        if currentNearby.isEmpty && previousNearbyIds.isEmpty {
            return nil
        }
        let ts = max(0, timestampMs)
        var changed = false
        var currentIds: Set<UUID> = []
        currentIds.reserveCapacity(currentNearby.count)

        for resident in currentNearby {
            currentIds.insert(resident.id)
            if isExcluded(resident.id, selfId: selfId) { continue }
            let resolvedName = RecentPeopleCodec.cleanName(resident.name)
                ?? RecentPeopleCodec.cleanName(knownNameLookup(resident.id))
            if let existing = entries[resident.id] {
                let nextName = resolvedName ?? existing.name
                let nextSource: RecentInteractionSource = existing.source == .leftRegion
                    ? .nearby
                    : existing.source
                let shouldBumpTimestamp = existing.source == .leftRegion
                    || (existing.source == .nearby && ts - existing.lastSeenAtMs >= Self.nearbyTouchIntervalMs)
                let nextTs = shouldBumpTimestamp ? max(existing.lastSeenAtMs, ts) : existing.lastSeenAtMs
                if nextName != existing.name || nextSource != existing.source || nextTs != existing.lastSeenAtMs {
                    entries[resident.id] = RecentPerson(
                        id: resident.id,
                        name: nextName,
                        source: nextSource,
                        lastSeenAtMs: nextTs
                    )
                    changed = true
                }
            } else {
                entries[resident.id] = RecentPerson(
                    id: resident.id,
                    name: resolvedName,
                    source: .nearby,
                    lastSeenAtMs: ts
                )
                changed = true
            }
        }

        let departedIds = previousNearbyIds.subtracting(currentIds)
        for departedId in departedIds {
            if isExcluded(departedId, selfId: selfId) { continue }
            let resolvedName = RecentPeopleCodec.cleanName(knownNameLookup(departedId))
            if let existing = entries[departedId] {
                let nextSource: RecentInteractionSource = existing.source == .nearby
                    ? .leftRegion
                    : existing.source
                let nextName = resolvedName ?? existing.name
                let nextTs = max(existing.lastSeenAtMs, ts)
                if nextName != existing.name || nextSource != existing.source || nextTs != existing.lastSeenAtMs {
                    entries[departedId] = RecentPerson(
                        id: departedId,
                        name: nextName,
                        source: nextSource,
                        lastSeenAtMs: nextTs
                    )
                    changed = true
                }
            } else {
                entries[departedId] = RecentPerson(
                    id: departedId,
                    name: resolvedName,
                    source: .leftRegion,
                    lastSeenAtMs: ts
                )
                changed = true
            }
        }

        guard changed else { return nil }
        evictOverflowLocked()
        return snapshotLocked()
    }

    /// Refreshes the stored display name for a tracked resident when resolved.
    /// Returns the updated snapshot if the name changed, or `nil` otherwise.
    func updateKnownName(id: UUID, name: String) -> [RecentPerson]? {
        lock.lock()
        defer { lock.unlock() }
        guard let existing = entries[id],
              let resolved = RecentPeopleCodec.cleanName(name),
              existing.name != resolved else {
            return nil
        }
        entries[id] = RecentPerson(
            id: existing.id,
            name: resolved,
            source: existing.source,
            lastSeenAtMs: existing.lastSeenAtMs
        )
        return snapshotLocked()
    }

    private func upsertLocked(
        id: UUID,
        name: String?,
        source: RecentInteractionSource,
        timestampMs: Int64,
        selfId: UUID?
    ) -> Bool {
        guard !isExcluded(id, selfId: selfId) else { return false }
        let clean = RecentPeopleCodec.cleanName(name)
        let ts = max(0, timestampMs)
        guard let existing = entries[id] else {
            entries[id] = RecentPerson(
                id: id,
                name: clean,
                source: source,
                lastSeenAtMs: ts
            )
            return true
        }
        let nextName = clean ?? existing.name
        let nextTs = max(existing.lastSeenAtMs, ts)
        let nextSource = ts >= existing.lastSeenAtMs ? source : existing.source
        if nextName == existing.name && nextTs == existing.lastSeenAtMs && nextSource == existing.source {
            return false
        }
        entries[id] = RecentPerson(
            id: id,
            name: nextName,
            source: nextSource,
            lastSeenAtMs: nextTs
        )
        return true
    }

    private func evictOverflowLocked() {
        guard entries.count > maxEntries else { return }
        let oldestFirst = entries.values.sorted { lhs, rhs in
            if lhs.lastSeenAtMs != rhs.lastSeenAtMs {
                return lhs.lastSeenAtMs < rhs.lastSeenAtMs
            }
            return lhs.id.uuidString.lowercased() < rhs.id.uuidString.lowercased()
        }
        let overflowCount = entries.count - maxEntries
        for item in oldestFirst.prefix(overflowCount) {
            entries.removeValue(forKey: item.id)
        }
    }

    private func snapshotLocked() -> [RecentPerson] {
        RecentPeopleCodec.sortNewestFirst(Array(entries.values))
    }

    private func isExcluded(_ id: UUID, selfId: UUID?) -> Bool {
        id == RecentPeopleCodec.nullUUID || (selfId != nil && id == selfId)
    }
}

/// Pure-Swift filtering, sorting, and formatting helpers for `RecentPeopleView`.
enum RecentPeopleFilterSortLogic {
    struct RelativeTimeDescriptor: Equatable, Sendable {
        let localizationKey: String
        let count: Int?
    }

    static func resolveRawName(
        for person: RecentPerson,
        knownNames: [UUID: String]
    ) -> String? {
        if let known = RecentPeopleCodec.cleanName(knownNames[person.id]) {
            return known
        }
        return RecentPeopleCodec.cleanName(person.name)
    }

    static func filterAndSort(
        people: [RecentPerson],
        query: String,
        filter: RecentPeopleFilter,
        sort: RecentPeopleSort,
        knownNames: [UUID: String] = [:],
        aliases: [UUID: String] = [:],
        activeContactSet: ContactSet? = nil,
        hideResidentNames: Bool = false,
        residentFallback: String = "Resident",
        aResidentFallback: String = "A resident"
    ) -> [RecentPerson] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = people.filter { person in
            if let activeContactSet, !activeContactSet.contains(person.id) {
                return false
            }
            let matchesSource: Bool
            switch filter {
            case .all:
                matchesSource = true
            case .chat:
                matchesSource = person.source == .localChat
            case .im:
                matchesSource = person.source == .im
            case .nearby:
                matchesSource = person.source == .nearby || person.source == .leftRegion
            }
            guard matchesSource else { return false }
            guard !needle.isEmpty else { return true }

            let rawName = resolveRawName(for: person, knownNames: knownNames) ?? ""
            let alias = aliases[person.id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if hideResidentNames {
                return !alias.isEmpty && alias.lowercased().contains(needle)
            }
            return rawName.lowercased().contains(needle)
                || (!alias.isEmpty && alias.lowercased().contains(needle))
        }

        switch sort {
        case .mostRecent:
            return RecentPeopleCodec.sortNewestFirst(filtered)
        case .name:
            return filtered.sorted { lhs, rhs in
                let lhsName = displayName(
                    for: lhs,
                    knownNames: knownNames,
                    aliases: aliases,
                    hideResidentNames: hideResidentNames,
                    residentFallback: residentFallback,
                    aResidentFallback: aResidentFallback
                )
                let rhsName = displayName(
                    for: rhs,
                    knownNames: knownNames,
                    aliases: aliases,
                    hideResidentNames: hideResidentNames,
                    residentFallback: residentFallback,
                    aResidentFallback: aResidentFallback
                )
                let cmp = lhsName.localizedCaseInsensitiveCompare(rhsName)
                if cmp != .orderedSame {
                    return cmp == .orderedAscending
                }
                if lhs.lastSeenAtMs != rhs.lastSeenAtMs {
                    return lhs.lastSeenAtMs > rhs.lastSeenAtMs
                }
                return lhs.id.uuidString.lowercased() < rhs.id.uuidString.lowercased()
            }
        }
    }

    static func displayName(
        for person: RecentPerson,
        knownNames: [UUID: String],
        aliases: [UUID: String],
        hideResidentNames: Bool = false,
        residentFallback: String = "Resident",
        aResidentFallback: String = "A resident"
    ) -> String {
        let rawName = resolveRawName(for: person, knownNames: knownNames) ?? ""
        if hideResidentNames {
            if let alias = aliases[person.id]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !alias.isEmpty {
                return alias
            }
            return aResidentFallback
        }
        if let alias = aliases[person.id]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !alias.isEmpty {
            return alias
        }
        return rawName.isEmpty ? residentFallback : rawName
    }

    static func initials(for displayName: String) -> String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "—" else { return "?" }
        let parts = trimmed.split(whereSeparator: \.isWhitespace)
        guard !parts.isEmpty else { return "?" }
        if parts.count == 1 {
            return String(parts[0].prefix(2)).uppercased()
        }
        let first = parts[0].first.map(String.init) ?? ""
        let second = parts[1].first.map(String.init) ?? ""
        return (first + second).uppercased()
    }

    static func relativeTimeDescriptor(
        lastSeenAtMs: Int64,
        nowMs: Int64
    ) -> RelativeTimeDescriptor? {
        guard lastSeenAtMs > 0 else { return nil }
        let deltaSec = max(0, nowMs - lastSeenAtMs) / 1_000
        if deltaSec < 60 {
            return RelativeTimeDescriptor(
                localizationKey: "people.recent.time.just_now",
                count: nil
            )
        }
        if deltaSec < 3_600 {
            return RelativeTimeDescriptor(
                localizationKey: "people.recent.time.minutes_ago",
                count: Int(deltaSec / 60)
            )
        }
        if deltaSec < 86_400 {
            return RelativeTimeDescriptor(
                localizationKey: "people.recent.time.hours_ago",
                count: Int(deltaSec / 3_600)
            )
        }
        return RelativeTimeDescriptor(
            localizationKey: "people.recent.time.days_ago",
            count: Int(deltaSec / 86_400)
        )
    }
}
