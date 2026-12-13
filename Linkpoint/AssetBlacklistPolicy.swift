import Foundation

// MARK: - Asset Blacklist / derender policy (cycle 529)

//
// Android PR #388 "Add temporary and permanent
// object/avatar derender with Asset Blacklist manager"
// (merge 2969e570, 19 files +1518/-36, shipped in
// v2.0.0.433): core AssetBlacklistStore (temporary
// session entries + persisted permanent entries, types
// Object/Avatar/Texture/Sound, self-avatar guard,
// parent-chain resolution), JSON codec (cap 5000, name
// 160, region 120), per-account/grid persistence key
// asset_blacklist_v1_<sanitized>, temporary cleared on
// logout/disconnect/region-handle change, permanent
// reloaded on CONNECTED, WorldPicker + both renderers
// skip derendered roots/children/attachments, manager
// screen with search + scope/type filters + Restore +
// Clear temporary.
//
// Prior iOS credit, untouched: the "blacklist" layout
// slot already exists (LayoutModel extraDef, Docked-
// SessionWindow slot lists); mute-list / jelly render
// decisions are a separate mechanism and stay separate.
// No blacklist store existed on iOS — that is the gap.
// This is the pure policy the SwiftUI manager, picker
// and Filament Metal culler wire to. Policy only; no
// live wiring claimed (G-529-1).
//
// iOS translation (never an Android/macOS copy):
// - Single-window touch shell: one store for the one
//   scene; temporary entries are session state and are
//   cleared on logout, disconnect and region change,
//   never persisted. Strict lifecycle: backgrounding
//   alone does NOT clear temporary entries (the session
//   survives suspension); only the session events do.
// - Permanent entries persist per account/grid under
//   the same asset_blacklist_v1_ key shape in the app
//   sandbox (UserDefaults/file store at the call site);
//   no entitlement change, no App Group sharing.
// - Parent-chain checks take a lookup closure so the
//   scene store stays the owner of objects; safe areas
//   do not apply to culling/picking policy.
//
// Defects in the Android slice, recorded, not copied:
// (1) Unknown type wire key silently decoded as OBJECT,
//     turning a corrupt texture/sound entry into an
//     object derender. Here unknown types fail parsing
//     and the entry is skipped on decode.
// (2) Encode took the first 5000 and kept zero/duplicate
//     UUIDs that decode then dropped, so encode/decode
//     was not a round trip. Here encode normalizes,
//     dedupes (first wins) and drops the zero UUID,
//     exactly as decode does.
// (3) The store itself was unbounded (cap lived only in
//     the codec) and version bumped on no-op re-adds and
//     identical reloads, invalidating renderer caches
//     for nothing. Here both scopes cap at 5000 and
//     version moves only on an actual change.
// (4) Parent walk stopped at depth 8 with no cycle
//     guard, so a deeper chain silently stayed visible.
//     Here the walk is cycle-guarded (visited set) with
//     a 256 safety cap, and stops at the self avatar so
//     own attachments are never derendered via the
//     avatar entry (a direct attachment entry still is).
// (5) Snapshot ordering sorted by timestamp only, ties
//     in map order. Here ties break by UUID string, so
//     manager order is deterministic across launches.
// (6) Name/region caps counted UTF-16 units and encode
//     did not trim while decode did. Here both sides
//     trim and cap by grapheme cluster (Character).

public enum AssetBlacklistType: String, CaseIterable, Equatable {
    case object
    case avatar
    case texture
    case sound

    public var wireKey: String { rawValue }

    public var label: String {
        switch self {
        case .object: return "Object"
        case .avatar: return "Avatar"
        case .texture: return "Texture"
        case .sound: return "Sound"
        }
    }

    /// Strict parse: unknown keys return nil (defect 1).
    public init?(wireKey: String?) {
        guard let key = wireKey?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(), !key.isEmpty else { return nil }
        self.init(rawValue: key)
    }
}

public struct AssetBlacklistEntry: Equatable {
    public let id: UUID
    public let name: String
    public let type: AssetBlacklistType
    public let regionName: String
    public let timestampMs: Int64

    public init(
        id: UUID,
        name: String,
        type: AssetBlacklistType,
        regionName: String,
        timestampMs: Int64
    ) {
        self.id = id
        self.name = AssetBlacklistPolicy.normalizedName(name)
        self.type = type
        self.regionName =
            AssetBlacklistPolicy.normalizedRegion(regionName)
        self.timestampMs = max(0, timestampMs)
    }
}

public struct AssetBlacklistSnapshot: Equatable {
    public let temporaryEntries: [AssetBlacklistEntry]
    public let permanentEntries: [AssetBlacklistEntry]

    public init(
        temporaryEntries: [AssetBlacklistEntry] = [],
        permanentEntries: [AssetBlacklistEntry] = []
    ) {
        self.temporaryEntries =
            AssetBlacklistPolicy.sorted(temporaryEntries)
        self.permanentEntries =
            AssetBlacklistPolicy.sorted(permanentEntries)
    }

    public static let empty = AssetBlacklistSnapshot()

    public var temporaryIds: Set<UUID> {
        Set(temporaryEntries.map(\.id))
    }

    public var permanentIds: Set<UUID> {
        Set(permanentEntries.map(\.id))
    }

    public var allIds: Set<UUID> {
        temporaryIds.union(permanentIds)
    }

    /// Object/avatar ids for culling, rendering, picking.
    public var objectAndAvatarIds: Set<UUID> {
        ids(ofTypes: [.object, .avatar])
    }

    public var textureIds: Set<UUID> { ids(ofTypes: [.texture]) }

    public var soundIds: Set<UUID> { ids(ofTypes: [.sound]) }

    public var allEntries: [AssetBlacklistEntry] {
        temporaryEntries + permanentEntries
    }

    public var isEmpty: Bool {
        temporaryEntries.isEmpty && permanentEntries.isEmpty
    }

    public func contains(_ id: UUID) -> Bool {
        allIds.contains(id)
    }

    public func isTemporary(_ id: UUID) -> Bool {
        temporaryIds.contains(id)
    }

    public func isPermanent(_ id: UUID) -> Bool {
        permanentIds.contains(id)
    }

    private func ids(
        ofTypes types: Set<AssetBlacklistType>
    ) -> Set<UUID> {
        Set(allEntries.filter { types.contains($0.type) }
            .map(\.id))
    }
}

public enum AssetBlacklistScope: Equatable {
    case all
    case temporary
    case permanent
}

/// One scene node as the parent-chain check sees it.
public struct AssetBlacklistNode: Equatable {
    public let localId: UInt64
    public let fullId: UUID?
    public let parentId: UInt64
    public let isAvatar: Bool

    public init(
        localId: UInt64,
        fullId: UUID?,
        parentId: UInt64,
        isAvatar: Bool
    ) {
        self.localId = localId
        self.fullId = fullId
        self.parentId = parentId
        self.isAvatar = isAvatar
    }
}

public enum AssetBlacklistPolicy {
    public static let maxEntries = 5_000
    public static let maxNameLength = 160
    public static let maxRegionLength = 120
    public static let maxParentDepth = 256
    public static let zeroUUID = UUID(
        uuidString: "00000000-0000-0000-0000-000000000000"
    )!

    public static func normalizedName(_ name: String) -> String {
        String(name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(maxNameLength))
    }

    public static func normalizedRegion(
        _ region: String
    ) -> String {
        String(region
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(maxRegionLength))
    }

    /// Newest first; UUID string breaks ties (defect 5).
    public static func sorted(
        _ entries: [AssetBlacklistEntry]
    ) -> [AssetBlacklistEntry] {
        entries.sorted { a, b in
            if a.timestampMs != b.timestampMs {
                return a.timestampMs > b.timestampMs
            }
            return a.id.uuidString < b.id.uuidString
        }
    }

    public static func isValidTarget(
        _ id: UUID?,
        selfAvatarId: UUID? = nil
    ) -> Bool {
        guard let id, id != zeroUUID else { return false }
        return selfAvatarId == nil || id != selfAvatarId
    }

    /// True when the node or any ancestor (linkset root,
    /// attachment root, wearing avatar) is derendered.
    /// The self avatar is never derendered, and the walk
    /// stops there (defect 4).
    public static func isObjectDerendered(
        _ node: AssetBlacklistNode,
        parentLookup: (UInt64) -> AssetBlacklistNode?,
        derenderedIds: Set<UUID>,
        selfAvatarId: UUID? = nil
    ) -> Bool {
        if derenderedIds.isEmpty { return false }
        if node.isAvatar, let selfAvatarId,
           node.fullId == selfAvatarId {
            return false
        }
        if let fullId = node.fullId,
           fullId != selfAvatarId,
           derenderedIds.contains(fullId) {
            return true
        }
        var visited: Set<UInt64> = [node.localId]
        var current = node
        var depth = 0
        while current.parentId != 0, depth < maxParentDepth {
            depth += 1
            guard let parent = parentLookup(current.parentId),
                  visited.insert(parent.localId).inserted
            else { return false }
            if let fullId = parent.fullId,
               fullId == selfAvatarId {
                return false
            }
            if let fullId = parent.fullId,
               derenderedIds.contains(fullId) {
                return true
            }
            current = parent
        }
        return false
    }

    /// Manager list: scope + type + search (name, UUID,
    /// region, type label), newest first within scope.
    public static func filter(
        _ snapshot: AssetBlacklistSnapshot,
        scope: AssetBlacklistScope = .all,
        type: AssetBlacklistType? = nil,
        query: String = ""
    ) -> [(entry: AssetBlacklistEntry, isPermanent: Bool)] {
        var rows: [(AssetBlacklistEntry, Bool)] = []
        if scope != .permanent {
            rows += snapshot.temporaryEntries.map { ($0, false) }
        }
        if scope != .temporary {
            rows += snapshot.permanentEntries.map { ($0, true) }
        }
        let needle = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return rows.filter { entry, _ in
            if let type, entry.type != type { return false }
            if needle.isEmpty { return true }
            return entry.name.lowercased().contains(needle)
                || entry.id.uuidString.lowercased()
                .contains(needle)
                || entry.regionName.lowercased().contains(needle)
                || entry.type.label.lowercased().contains(needle)
                || entry.type.wireKey.contains(needle)
        }.map { (entry: $0.0, isPermanent: $0.1) }
    }

    /// Per-account/grid persistence key, Android shape.
    public static func persistenceKey(
        accountKey: String
    ) -> String {
        "asset_blacklist_v1_" + sanitizedKey(accountKey)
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

    // MARK: JSON codec (permanent entries only)

    public static func encode(
        _ entries: [AssetBlacklistEntry]
    ) -> String {
        var seen: Set<UUID> = []
        var wire: [[String: Any]] = []
        for entry in entries {
            if wire.count >= maxEntries { break }
            guard entry.id != zeroUUID,
                  seen.insert(entry.id).inserted else { continue }
            wire.append([
                "id": entry.id.uuidString.lowercased(),
                "name": entry.name,
                "type": entry.type.wireKey,
                "regionName": entry.regionName,
                "timestampMs": entry.timestampMs,
            ])
        }
        guard let data = try? JSONSerialization.data(
                  withJSONObject: wire, options: [.sortedKeys]
              ),
              let text = String(data: data, encoding: .utf8)
        else { return "[]" }
        return text
    }

    public static func decode(
        _ raw: String?
    ) -> [AssetBlacklistEntry] {
        guard let raw,
              !raw.trimmingCharacters(
                  in: .whitespacesAndNewlines
              ).isEmpty,
              let data = raw.data(using: .utf8),
              let parsed = try? JSONSerialization
                  .jsonObject(with: data),
              let rows = parsed as? [[String: Any]]
        else { return [] }
        var seen: Set<UUID> = []
        var out: [AssetBlacklistEntry] = []
        for row in rows {
            if out.count >= maxEntries { break }
            guard let idText = row["id"] as? String,
                  let id = UUID(uuidString: idText
                      .trimmingCharacters(
                          in: .whitespacesAndNewlines
                      )),
                  id != zeroUUID,
                  seen.insert(id).inserted,
                  let type = AssetBlacklistType(
                      wireKey: row["type"] as? String ?? "object"
                  )
            else { continue }
            let stamp = (row["timestampMs"] as? NSNumber)?
                .int64Value ?? 0
            out.append(AssetBlacklistEntry(
                id: id,
                name: row["name"] as? String ?? "",
                type: type,
                regionName: row["regionName"] as? String ?? "",
                timestampMs: stamp
            ))
        }
        return out
    }
}

/// Thread-safe store. Version moves only on real change
/// so renderer cache invalidation stays honest.
public final class AssetBlacklistStore {
    private let lock = NSLock()
    private var temporary: [UUID: AssetBlacklistEntry] = [:]
    private var permanent: [UUID: AssetBlacklistEntry] = [:]
    public private(set) var version: Int64 = 0
    public private(set) var snapshot: AssetBlacklistSnapshot

    public init(initialPermanent: [AssetBlacklistEntry] = []) {
        for entry in initialPermanent {
            if entry.id != AssetBlacklistPolicy.zeroUUID,
               permanent[entry.id] == nil,
               permanent.count < AssetBlacklistPolicy.maxEntries {
                permanent[entry.id] = entry
            }
        }
        snapshot = AssetBlacklistSnapshot(
            permanentEntries: Array(permanent.values)
        )
    }

    @discardableResult
    public func addTemporary(
        _ entry: AssetBlacklistEntry,
        selfAvatarId: UUID? = nil
    ) -> Bool {
        guard AssetBlacklistPolicy.isValidTarget(
            entry.id, selfAvatarId: selfAvatarId
        )
        else { return false }
        lock.lock()
        defer { lock.unlock() }
        if permanent[entry.id] != nil { return false }
        if temporary[entry.id] == entry { return true }
        if temporary[entry.id] == nil,
           temporary.count >= AssetBlacklistPolicy.maxEntries {
            return false
        }
        temporary[entry.id] = entry
        publishLocked()
        return true
    }

    /// Add or promote temporary to permanent.
    @discardableResult
    public func addPermanent(
        _ entry: AssetBlacklistEntry,
        selfAvatarId: UUID? = nil
    ) -> Bool {
        guard AssetBlacklistPolicy.isValidTarget(
            entry.id, selfAvatarId: selfAvatarId
        )
        else { return false }
        lock.lock()
        defer { lock.unlock() }
        if permanent[entry.id] == entry,
           temporary[entry.id] == nil {
            return true
        }
        if permanent[entry.id] == nil,
           permanent.count >= AssetBlacklistPolicy.maxEntries {
            return false
        }
        temporary.removeValue(forKey: entry.id)
        permanent[entry.id] = entry
        publishLocked()
        return true
    }

    /// Restore: remove from both scopes.
    @discardableResult
    public func remove(_ id: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let removedTemp = temporary.removeValue(forKey: id) != nil
        let removedPerm = permanent.removeValue(forKey: id) != nil
        if removedTemp || removedPerm {
            publishLocked()
            return true
        }
        return false
    }

    /// Logout / disconnect / region change.
    @discardableResult
    public func clearTemporary() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if temporary.isEmpty { return false }
        temporary.removeAll()
        publishLocked()
        return true
    }

    /// Account/grid switch or CONNECTED reload.
    public func loadPermanent(
        _ entries: [AssetBlacklistEntry],
        clearTemporary: Bool = false,
        selfAvatarId: UUID? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }
        var next: [UUID: AssetBlacklistEntry] = [:]
        for entry in entries {
            guard AssetBlacklistPolicy.isValidTarget(
                      entry.id, selfAvatarId: selfAvatarId
                  ),
                  next[entry.id] == nil,
                  next.count < AssetBlacklistPolicy.maxEntries
            else { continue }
            next[entry.id] = entry
        }
        let nextTemporary: [UUID: AssetBlacklistEntry]
        if clearTemporary {
            nextTemporary = [:]
        } else {
            nextTemporary = temporary.filter {
                next[$0.key] == nil
            }
        }
        if next == permanent, nextTemporary == temporary {
            return
        }
        permanent = next
        temporary = nextTemporary
        publishLocked()
    }

    @discardableResult
    public func clearAll() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if temporary.isEmpty, permanent.isEmpty { return false }
        temporary.removeAll()
        permanent.removeAll()
        publishLocked()
        return true
    }

    public func isBlacklisted(_ id: UUID?) -> Bool {
        guard let id else { return false }
        lock.lock()
        defer { lock.unlock() }
        return snapshot.contains(id)
    }

    public func isObjectDerendered(
        _ node: AssetBlacklistNode,
        parentLookup: (UInt64) -> AssetBlacklistNode?,
        selfAvatarId: UUID? = nil
    ) -> Bool {
        lock.lock()
        let ids = snapshot.objectAndAvatarIds
        lock.unlock()
        return AssetBlacklistPolicy.isObjectDerendered(
            node,
            parentLookup: parentLookup,
            derenderedIds: ids,
            selfAvatarId: selfAvatarId
        )
    }

    private func publishLocked() {
        version += 1
        snapshot = AssetBlacklistSnapshot(
            temporaryEntries: Array(temporary.values),
            permanentEntries: Array(permanent.values)
        )
    }
}
