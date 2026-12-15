// MuteListPolicy.swift — Pure-Swift server-synced mute list models,
// validation, deterministic sorting, and filtering for Slice 3 moderation.

import Foundation

/// Second Life server mute entry category (`LLMuted::EType`).
public enum MuteEntryType: Int, CaseIterable, Equatable, Sendable {
    case byName = 0
    case resident = 1
    case object = 2
    case group = 3
    case external = 4

    public var label: String {
        switch self {
        case .byName: return "By Name"
        case .resident: return "Resident"
        case .object: return "Object"
        case .group: return "Group"
        case .external: return "External"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .byName: return "textformat"
        case .resident: return "person.crop.circle.badge.xmark"
        case .object: return "cube.transparent"
        case .group: return "person.3"
        case .external: return "globe"
        }
    }

    public init(wireValue: Int) {
        self = MuteEntryType(rawValue: wireValue) ?? .byName
    }
}

/// One entry in the Second Life server-synced mute list.
public struct MuteEntry: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let type: MuteEntryType
    public let flags: Int

    public init(
        id: UUID,
        name: String,
        type: MuteEntryType,
        flags: Int = 0
    ) {
        self.id = id
        self.name = MuteListPolicy.normalizedName(name)
        self.type = type
        self.flags = flags
    }

    public var displayName: String {
        name.isEmpty ? id.uuidString : name
    }
}

/// Pure-Swift sorting, filtering, and validation for server mute lists.
public enum MuteListPolicy {
    public static let maxNameLength = 160
    public static let zeroUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    public static func normalizedName(_ raw: String) -> String {
        String(
            raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(maxNameLength)
        )
    }

    /// Returns true when the entry is valid for submission to the server mute list:
    /// `.byName` requires a non-empty name; UUID-backed types require either a
    /// non-zero UUID or a non-empty name, and never self-mute.
    public static func isValidEntry(
        id: UUID,
        name: String,
        type: MuteEntryType,
        selfAgentId: UUID? = nil
    ) -> Bool {
        if let selfAgentId, id == selfAgentId, id != zeroUUID {
            return false
        }
        let cleaned = normalizedName(name)
        if type == .byName {
            return !cleaned.isEmpty
        }
        return id != zeroUUID || !cleaned.isEmpty
    }

    /// Deterministic alphabetical sort (case-insensitive name, tie-broken by UUID).
    public static func sorted(_ entries: [MuteEntry]) -> [MuteEntry] {
        entries.sorted { lhs, rhs in
            let order = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if order != .orderedSame {
                return order == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// Deduplicates entries by `(id, name.lowercased(), type)` and returns them sorted.
    public static func deduplicated(_ entries: [MuteEntry]) -> [MuteEntry] {
        var seen = Set<String>()
        var result: [MuteEntry] = []
        for entry in entries {
            let key = "\(entry.id.uuidString.lowercased())|\(entry.name.lowercased())|\(entry.type.rawValue)"
            if seen.insert(key).inserted {
                result.append(entry)
            }
        }
        return sorted(result)
    }

    /// Filters mute entries by search query and optional `MuteEntryType`.
    public static func filtered(
        _ entries: [MuteEntry],
        query: String,
        typeFilter: MuteEntryType? = nil
    ) -> [MuteEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return sorted(entries).filter { entry in
            if let typeFilter, entry.type != typeFilter {
                return false
            }
            guard !trimmed.isEmpty else { return true }
            return entry.displayName.lowercased().contains(trimmed)
                || entry.id.uuidString.lowercased().contains(trimmed)
                || entry.type.label.lowercased().contains(trimmed)
        }
    }
}
