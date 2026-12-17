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

/// Per-channel Second Life server mute bitmask (`LLMute::EFlags`).
public struct MuteFlags: OptionSet, Equatable, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let text = MuteFlags(rawValue: 1 << 0)
    public static let voice = MuteFlags(rawValue: 1 << 1)
    public static let particles = MuteFlags(rawValue: 1 << 2)
    public static let sounds = MuteFlags(rawValue: 1 << 3)
    public static let all: MuteFlags = [.text, .voice, .particles, .sounds]

    /// Individual mute channels exposed in UI badges and toggles.
    public enum Channel: Int, CaseIterable, Identifiable, Equatable, Sendable {
        case text = 0x1
        case voice = 0x2
        case particles = 0x4
        case sounds = 0x8

        public var id: Int { rawValue }

        public var flag: MuteFlags {
            MuteFlags(rawValue: rawValue)
        }

        public var label: String {
            switch self {
            case .text: return "Text"
            case .voice: return "Voice"
            case .particles: return "Particles"
            case .sounds: return "Sounds"
            }
        }

        public var sfSymbol: String {
            switch self {
            case .text: return "text.bubble"
            case .voice: return "mic.slash"
            case .particles: return "sparkles"
            case .sounds: return "speaker.slash"
            }
        }
    }

    /// Resolves server wire flags for UI display, treating legacy `0` entries as full mute (`0xF`).
    public static func effective(from rawFlags: Int) -> MuteFlags {
        if rawFlags == 0 {
            return .all
        }
        return MuteFlags(rawValue: rawFlags & MuteFlags.all.rawValue)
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

    /// Effective per-channel mute flags, treating legacy `flags == 0` as full mute.
    public var effectiveFlags: MuteFlags {
        MuteFlags.effective(from: flags)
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

    /// Canonical deduplication key for a server mute entry: `(id, name.lowercased(), type)`.
    public static func deduplicationKey(for entry: MuteEntry) -> String {
        "\(entry.id.uuidString.lowercased())|\(entry.name.lowercased())|\(entry.type.rawValue)"
    }

    /// Deduplicates entries by `(id, name.lowercased(), type)` and returns them sorted.
    public static func deduplicated(_ entries: [MuteEntry]) -> [MuteEntry] {
        var seen = Set<String>()
        var result: [MuteEntry] = []
        for entry in entries {
            let key = deduplicationKey(for: entry)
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
