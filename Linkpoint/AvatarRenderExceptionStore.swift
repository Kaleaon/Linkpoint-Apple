import Foundation

// MARK: - Per-Avatar Render Exception Policy & Store

/// Per-avatar render override matching Firestorm `FSFloaterAvatarRenderSettings`
/// and Second Life `LLFloaterAvatarRenderSettings` (`AV_ALWAYS_RENDER`,
/// `AV_RENDER_NORMALLY`, `AV_DO_NOT_RENDER`).
///
/// Kept strictly separate from `AssetBlacklistStore` derendering (which hides
/// avatars completely) and server mute lists: `.doNotRender` renders the avatar
/// as a simplified JellyDoll silhouette and skips non-HUD rigid attachments.
public enum AvatarRenderSetting: String, CaseIterable, Equatable, Hashable, Codable {
    case alwaysRender = "always_render"
    case renderNormally = "render_normally"
    case doNotRender = "do_not_render"

    public var wireKey: String { rawValue }

    public var label: String {
        switch self {
        case .alwaysRender:
            return "Always Render"
        case .renderNormally:
            return "Render Normally"
        case .doNotRender:
            return "Do Not Render"
        }
    }

    public var shortLabel: String {
        switch self {
        case .alwaysRender:
            return "Always"
        case .renderNormally:
            return "Normal"
        case .doNotRender:
            return "Never"
        }
    }

    /// Strict parse: unknown wire keys return `nil` so corrupt records are skipped.
    public init?(wireKey: String?) {
        guard let key = wireKey?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
            !key.isEmpty
        else { return nil }
        self.init(rawValue: key)
    }
}

/// Filter mode for the QuickPrefs Avatar Render Exceptions manager list.
public enum AvatarRenderExceptionFilter: String, CaseIterable, Equatable, Hashable {
    case all
    case alwaysRender
    case doNotRender

    public var label: String {
        switch self {
        case .all:
            return "All"
        case .alwaysRender:
            return "Always Render"
        case .doNotRender:
            return "Do Not Render"
        }
    }
}

/// One persisted non-default per-avatar render exception.
public struct AvatarRenderExceptionEntry: Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let setting: AvatarRenderSetting
    public let timestampMs: Int64

    public init(
        id: UUID,
        name: String,
        setting: AvatarRenderSetting,
        timestampMs: Int64
    ) {
        self.id = id
        self.name = AvatarRenderExceptionPolicy.normalizedName(name)
        self.setting = setting
        self.timestampMs = max(0, timestampMs)
    }
}

/// Immutable snapshot of all saved per-avatar render exceptions.
public struct AvatarRenderExceptionSnapshot: Equatable {
    public let entries: [AvatarRenderExceptionEntry]
    public let overrides: [UUID: AvatarRenderSetting]

    public init(entries: [AvatarRenderExceptionEntry] = []) {
        let sortedEntries = AvatarRenderExceptionPolicy.sorted(entries)
        self.entries = sortedEntries
        var map: [UUID: AvatarRenderSetting] = [:]
        map.reserveCapacity(sortedEntries.count)
        for entry in sortedEntries where entry.setting != .renderNormally {
            map[entry.id] = entry.setting
        }
        self.overrides = map
    }

    public static let empty = AvatarRenderExceptionSnapshot()

    public var isEmpty: Bool { entries.isEmpty }

    public var count: Int { entries.count }

    public func setting(for id: UUID) -> AvatarRenderSetting {
        overrides[id] ?? .renderNormally
    }
}

public enum AvatarRenderExceptionPolicy {
    public static let maxEntries = 5_000
    public static let maxNameLength = 160
    public static let zeroUUID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    public static func normalizedName(_ name: String) -> String {
        String(
            name
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(maxNameLength)
        )
    }

    /// Deterministic ordering: newest first; UUID string breaks ties.
    public static func sorted(
        _ entries: [AvatarRenderExceptionEntry]
    ) -> [AvatarRenderExceptionEntry] {
        entries.sorted { a, b in
            if a.timestampMs != b.timestampMs {
                return a.timestampMs > b.timestampMs
            }
            return a.id.uuidString < b.id.uuidString
        }
    }

    /// Rejects `nil`, the zero UUID, and the local user's own avatar UUID.
    public static func isValidTarget(
        _ id: UUID?,
        selfAvatarId: UUID? = nil
    ) -> Bool {
        guard let id, id != zeroUUID else { return false }
        return selfAvatarId == nil || id != selfAvatarId
    }

    /// Resolves whether a scene prim should render as a JellyDoll.
    ///
    /// Precedence:
    /// 1. Non-avatars (including Animesh) and the self avatar are never JellyDolled.
    /// 2. `.alwaysRender` forces `false` regardless of `estimatedArc`.
    /// 3. `.doNotRender` forces `true` regardless of `estimatedArc`.
    /// 4. `.renderNormally` evaluates `estimatedArc > maxAvatarComplexity`,
    ///    unless `alwaysShowFriends && isFriend` (Android e6374d72:
    ///    the friend exemption sits below the explicit override,
    ///    so `.doNotRender` still JellyDolls a friend).
    public static func resolveJellyDolled(
        isAvatar: Bool,
        isSelf: Bool,
        avatarId: UUID?,
        estimatedArc: Int,
        maxAvatarComplexity: Int,
        overrides: [UUID: AvatarRenderSetting],
        isFriend: Bool = false,
        alwaysShowFriends: Bool = false
    ) -> Bool {
        guard isAvatar, !isSelf else { return false }
        let setting = avatarId.flatMap { overrides[$0] } ?? .renderNormally
        switch setting {
        case .alwaysRender:
            return false
        case .doNotRender:
            return true
        case .renderNormally:
            if alwaysShowFriends && isFriend { return false }
            return estimatedArc > maxAvatarComplexity
        }
    }

    /// Filters manager entries by mode and case-insensitive search query.
    public static func filter(
        _ snapshot: AvatarRenderExceptionSnapshot,
        mode: AvatarRenderExceptionFilter = .all,
        query: String = ""
    ) -> [AvatarRenderExceptionEntry] {
        let needle = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return snapshot.entries.filter { entry in
            switch mode {
            case .all:
                break
            case .alwaysRender:
                if entry.setting != .alwaysRender { return false }
            case .doNotRender:
                if entry.setting != .doNotRender { return false }
            }
            if needle.isEmpty { return true }
            return entry.name.lowercased().contains(needle)
                || entry.id.uuidString.lowercased().contains(needle)
                || entry.setting.label.lowercased().contains(needle)
                || entry.setting.wireKey.contains(needle)
        }
    }

    /// Per-account and grid `UserDefaults` persistence key.
    public static func persistenceKey(accountKey: String) -> String {
        "avatar_render_exceptions_v1_" + sanitizedKey(accountKey)
    }

    public static func persistenceKey(gridKey: String, name: String) -> String {
        persistenceKey(accountKey: "\(gridKey)_\(name)")
    }

    public static func sanitizedKey(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics
            .union(CharacterSet(charactersIn: "_-"))
        let cleaned = raw.unicodeScalars.map {
            allowed.contains($0) ? Character($0) : "_"
        }
        let key = String(cleaned)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return key.isEmpty ? "default" : key
    }

    // MARK: - Bounded JSON Codec

    /// Encodes non-default entries into bounded, normalized, deduplicated JSON.
    public static func encode(_ entries: [AvatarRenderExceptionEntry]) -> String {
        var seen: Set<UUID> = []
        var wire: [[String: Any]] = []
        for entry in entries {
            if wire.count >= maxEntries { break }
            guard entry.id != zeroUUID,
                  entry.setting != .renderNormally,
                  seen.insert(entry.id).inserted
            else { continue }
            wire.append([
                "id": entry.id.uuidString.lowercased(),
                "name": entry.name,
                "setting": entry.setting.wireKey,
                "timestampMs": entry.timestampMs,
            ])
        }
        guard let data = try? JSONSerialization.data(
                  withJSONObject: wire,
                  options: [.sortedKeys]
              ),
              let text = String(data: data, encoding: .utf8)
        else { return "[]" }
        return text
    }

    /// Decodes persisted JSON, skipping invalid UUIDs, zero UUID, unknown or
    /// default settings, duplicates, and entries beyond `maxEntries`.
    public static func decode(_ raw: String?) -> [AvatarRenderExceptionEntry] {
        guard let raw,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let data = raw.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data),
              let rows = parsed as? [[String: Any]]
        else { return [] }
        var seen: Set<UUID> = []
        var out: [AvatarRenderExceptionEntry] = []
        for row in rows {
            if out.count >= maxEntries { break }
            guard let idText = row["id"] as? String,
                  let id = UUID(
                      uuidString: idText.trimmingCharacters(in: .whitespacesAndNewlines)
                  ),
                  id != zeroUUID,
                  seen.insert(id).inserted,
                  let setting = AvatarRenderSetting(wireKey: row["setting"] as? String),
                  setting != .renderNormally
            else { continue }
            let stamp = (row["timestampMs"] as? NSNumber)?.int64Value ?? 0
            out.append(
                AvatarRenderExceptionEntry(
                    id: id,
                    name: row["name"] as? String ?? "",
                    setting: setting,
                    timestampMs: stamp
                )
            )
        }
        return out
    }
}

/// Thread-safe store for persisted per-avatar render exceptions.
/// `version` increments only when the effective entry set changes.
public final class AvatarRenderExceptionStore {
    private let lock = NSLock()
    private var entries: [UUID: AvatarRenderExceptionEntry] = [:]
    public private(set) var version: Int64 = 0
    public private(set) var snapshot: AvatarRenderExceptionSnapshot

    public init(
        initialEntries: [AvatarRenderExceptionEntry] = [],
        selfAvatarId: UUID? = nil
    ) {
        for entry in initialEntries {
            guard AvatarRenderExceptionPolicy.isValidTarget(entry.id, selfAvatarId: selfAvatarId),
                  entry.setting != .renderNormally,
                  entries[entry.id] == nil,
                  entries.count < AvatarRenderExceptionPolicy.maxEntries
            else { continue }
            entries[entry.id] = entry
        }
        snapshot = AvatarRenderExceptionSnapshot(entries: Array(entries.values))
    }

    public var overrides: [UUID: AvatarRenderSetting] {
        lock.lock()
        defer { lock.unlock() }
        return snapshot.overrides
    }

    public func setting(for id: UUID?) -> AvatarRenderSetting {
        guard let id else { return .renderNormally }
        lock.lock()
        defer { lock.unlock() }
        return snapshot.setting(for: id)
    }

    /// Sets a per-avatar render override. Setting `.renderNormally` removes any
    /// stored exception. Returns `true` when the request was accepted (including
    /// idempotent no-ops) and `false` when rejected (zero UUID, self avatar, or
    /// store capacity reached for a new entry).
    @discardableResult
    public func setSetting(
        _ setting: AvatarRenderSetting,
        for id: UUID,
        name: String,
        timestampMs: Int64,
        selfAvatarId: UUID? = nil
    ) -> Bool {
        guard AvatarRenderExceptionPolicy.isValidTarget(id, selfAvatarId: selfAvatarId) else {
            return false
        }
        lock.lock()
        defer { lock.unlock() }
        if setting == .renderNormally {
            if entries.removeValue(forKey: id) != nil {
                publishLocked()
            }
            return true
        }
        let nextEntry = AvatarRenderExceptionEntry(
            id: id,
            name: name,
            setting: setting,
            timestampMs: timestampMs
        )
        if let existing = entries[id],
           existing.setting == nextEntry.setting,
           existing.name == nextEntry.name {
            return true
        }
        if entries[id] == nil, entries.count >= AvatarRenderExceptionPolicy.maxEntries {
            return false
        }
        entries[id] = nextEntry
        publishLocked()
        return true
    }

    @discardableResult
    public func remove(_ id: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard entries.removeValue(forKey: id) != nil else { return false }
        publishLocked()
        return true
    }

    /// Replaces store contents on account/grid bind or reload.
    public func load(
        _ loadedEntries: [AvatarRenderExceptionEntry],
        selfAvatarId: UUID? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }
        var next: [UUID: AvatarRenderExceptionEntry] = [:]
        for entry in loadedEntries {
            guard AvatarRenderExceptionPolicy.isValidTarget(entry.id, selfAvatarId: selfAvatarId),
                  entry.setting != .renderNormally,
                  next[entry.id] == nil,
                  next.count < AvatarRenderExceptionPolicy.maxEntries
            else { continue }
            next[entry.id] = entry
        }
        if next == entries { return }
        entries = next
        publishLocked()
    }

    @discardableResult
    public func clearAll() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !entries.isEmpty else { return false }
        entries.removeAll()
        publishLocked()
        return true
    }

    private func publishLocked() {
        version += 1
        snapshot = AvatarRenderExceptionSnapshot(entries: Array(entries.values))
    }
}
