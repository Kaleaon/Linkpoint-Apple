// Linkpoint for iOS — pure-Swift social suite models and policies.
//
// Included in `LinkpointCore` (Package.swift) so every parser, thread
// grouper, friend/nearby sorter, profile builder, notification store,
// and snooze/DND filter is unit-testable via `swift test` without
// UIKit or `linkpoint_base`.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

// MARK: - Local chat models & composer trigger parsing

/// Wire chat type for local chat (`ChatFromViewer.ChatData.Type`):
/// 0 = Whisper (10 m), 1 = Say (20 m), 2 = Shout (100 m).
public enum LocalChatMode: Int32, CaseIterable, Equatable, Codable, Identifiable {
    case whisper = 0
    case say = 1
    case shout = 2

    public var id: Int32 { rawValue }

    public var label: String {
        switch self {
        case .whisper: return "Whisper"
        case .say: return "Say"
        case .shout: return "Shout"
        }
    }

    public var shortLabel: String {
        switch self {
        case .whisper: return "W"
        case .say: return "Say"
        case .shout: return "S"
        }
    }

    public var rangeDescription: String {
        switch self {
        case .whisper: return "10 m"
        case .say: return "20 m"
        case .shout: return "100 m"
        }
    }
}

/// Social suite convenience initializer and emote formatting helpers
/// on the canonical `LocalChatEntry` defined in `LocalChatModel.swift`.
public extension LocalChatEntry {
    init(
        id: Int64,
        fromId: UUID?,
        fromName: String,
        text: String,
        kind: LocalChatKind,
        outgoing: Bool,
        timestampMs: Int64,
        history: Bool,
        isMention: Bool
    ) {
        self.init(
            id: id,
            kind: kind,
            fromId: fromId,
            fromName: fromName,
            text: text,
            outgoing: outgoing,
            timestampMs: timestampMs,
            history: history,
            isMention: isMention
        )
    }

    /// True when the line is a `/me` emote (leading "/me " or "/me").
    var isEmote: Bool {
        let lower = text.lowercased()
        return lower == "/me" || lower.hasPrefix("/me ")
    }

    /// Formatted display text: `/me waves` renders as `<fromName> waves`
    /// in local chat; regular lines render verbatim.
    var displayText: String {
        guard isEmote else { return text }
        let body = String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        if body.isEmpty { return text }
        return "\(fromName.isEmpty ? "Resident" : fromName) \(body)"
    }
}

/// Result of parsing one local chat composer submission, preserving
/// the exact dispatch order from `ChatComposer.swift` (U-65 §6.1):
/// 1. Trim -> `.empty`
/// 2. `/lua` prefix -> `.macro` (never sent to public chat)
/// 3. Chat-type triggers (`/me`, `/shout`, `/whisper`, `/<ch>`)
/// 4. Gesture expansion (reserved)
/// 5. CmdLine eligibility (channel-0 only, D65.15)
/// 6. Chat send (`text`, `mode`, `channel`)
public enum LocalChatParsedInput: Equatable {
    case empty
    case macro(line: String)
    case chat(text: String, mode: LocalChatMode, channel: Int32, allowCmdLine: Bool)
}

public enum LocalChatInputParser {
    /// Parse raw composer text with the selected mode, channel, and
    /// configured macro prefix (default `"/lua"`).
    public static func parse(
        line: String,
        selectedMode: LocalChatMode = .say,
        selectedChannel: Int32 = 0,
        luaPrefix: String = "/lua"
    ) -> LocalChatParsedInput {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .empty }

        // Step 2: `/lua` prefix always wins — never sent to public chat.
        if !luaPrefix.isEmpty, trimmed.hasPrefix(luaPrefix) {
            return .macro(line: trimmed)
        }

        // Step 3: Chat-type triggers run before CmdLine.
        let lower = trimmed.lowercased()

        // `/me` emote trigger — sent verbatim on selected channel, never CmdLine.
        if lower == "/me" || lower.hasPrefix("/me ") {
            return .chat(
                text: trimmed,
                mode: selectedMode,
                channel: selectedChannel,
                allowCmdLine: false
            )
        }

        // `/shout <text>` trigger
        if lower == "/shout" || lower.hasPrefix("/shout ") {
            if lower == "/shout" { return .empty }
            let body = String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespaces)
            if body.isEmpty { return .empty }
            return .chat(
                text: body,
                mode: .shout,
                channel: selectedChannel,
                allowCmdLine: false
            )
        }

        // `/whisper <text>` trigger
        if lower == "/whisper" || lower.hasPrefix("/whisper ") {
            if lower == "/whisper" { return .empty }
            let body = String(trimmed.dropFirst(9)).trimmingCharacters(in: .whitespaces)
            if body.isEmpty { return .empty }
            return .chat(
                text: body,
                mode: .whisper,
                channel: selectedChannel,
                allowCmdLine: false
            )
        }

        // `/<channel> <text>` trigger (e.g. `/1 open`, `/-42 ping`).
        if trimmed.hasPrefix("/"), let spaceIdx = trimmed.firstIndex(of: " ") {
            let token = String(trimmed[trimmed.index(after: trimmed.startIndex) ..< spaceIdx])
            if let parsedChannel = Int32(token) {
                let body = String(trimmed[trimmed.index(after: spaceIdx)...])
                    .trimmingCharacters(in: .whitespaces)
                if body.isEmpty { return .empty }
                return .chat(
                    text: body,
                    mode: selectedMode,
                    channel: parsedChannel,
                    allowCmdLine: parsedChannel == 0
                )
            }
        }

        // Step 5/6: Ordinary chat; CmdLine only intercepts channel 0 (D65.15).
        return .chat(
            text: trimmed,
            mode: selectedMode,
            channel: selectedChannel,
            allowCmdLine: selectedChannel == 0
        )
    }

    /// Inserts or prepends `/me ` in the composer draft without duplicating it.
    public static func applyEmotePrefix(to draft: String) -> String {
        let trimmed = draft.trimmingCharacters(in: .whitespaces)
        if trimmed.lowercased() == "/me" || trimmed.lowercased().hasPrefix("/me ") {
            return draft
        }
        return trimmed.isEmpty ? "/me " : "/me \(trimmed)"
    }
}

// MARK: - 1-to-1 IM thread grouping

/// Lightweight descriptor of one IM line so `ImThreadBuilder` is
/// testable in `LinkpointCore` without importing `ChatModernisation`.
public struct ImMessageDescriptor: Equatable {
    public let id: Int64
    public let partnerId: UUID
    public let fromName: String
    public let text: String
    public let outgoing: Bool
    public let timestampMs: Int64
    public let isMention: Bool

    public init(
        id: Int64,
        partnerId: UUID,
        fromName: String,
        text: String,
        outgoing: Bool,
        timestampMs: Int64,
        isMention: Bool
    ) {
        self.id = id
        self.partnerId = partnerId
        self.fromName = fromName
        self.text = text
        self.outgoing = outgoing
        self.timestampMs = timestampMs
        self.isMention = isMention
    }
}

/// Summary row for one 1-to-1 IM conversation in `MessagesView`.
public struct ImThreadSummary: Identifiable, Equatable {
    public let id: UUID
    public let partnerName: String
    public let lastMessageText: String
    public let lastFromName: String
    public let lastTimestampMs: Int64
    public let messageCount: Int
    public let hasUnreadMention: Bool
    public let isDetached: Bool

    public init(
        id: UUID,
        partnerName: String,
        lastMessageText: String,
        lastFromName: String,
        lastTimestampMs: Int64,
        messageCount: Int,
        hasUnreadMention: Bool,
        isDetached: Bool
    ) {
        self.id = id
        self.partnerName = partnerName
        self.lastMessageText = lastMessageText
        self.lastFromName = lastFromName
        self.lastTimestampMs = lastTimestampMs
        self.messageCount = messageCount
        self.hasUnreadMention = hasUnreadMention
        self.isDetached = isDetached
    }
}

public extension ImThreadBuilder {
    /// Group IM messages by `partnerId`, resolve each partner's best
    /// display name from known names or incoming message headers, and
    /// sort newest-first (tie-break by partner name, then UUID).
    static func buildThreads(
        messages: [ImMessageDescriptor],
        knownNames: [UUID: String] = [:],
        detachedPartners: Set<UUID> = []
    ) -> [ImThreadSummary] {
        var grouped: [UUID: [ImMessageDescriptor]] = [:]
        for msg in messages {
            grouped[msg.partnerId, default: []].append(msg)
        }
        return grouped.compactMap { partnerId, lines in
            guard let last = lines.max(by: {
                if $0.timestampMs != $1.timestampMs { return $0.timestampMs < $1.timestampMs }
                return $0.id < $1.id
            }) else { return nil }
            let resolvedName: String = {
                if let known = knownNames[partnerId], !known.trimmingCharacters(in: .whitespaces).isEmpty {
                    return known
                }
                if let incoming = lines.last(where: { !$0.outgoing && !$0.fromName.isEmpty }) {
                    return incoming.fromName
                }
                if !last.fromName.isEmpty && !last.outgoing {
                    return last.fromName
                }
                return "Resident"
            }()
            return ImThreadSummary(
                id: partnerId,
                partnerName: resolvedName,
                lastMessageText: last.text,
                lastFromName: last.fromName,
                lastTimestampMs: last.timestampMs,
                messageCount: lines.count,
                hasUnreadMention: lines.contains(where: { $0.isMention }),
                isDetached: detachedPartners.contains(partnerId)
            )
        }.sorted { lhs, rhs in
            if lhs.lastTimestampMs != rhs.lastTimestampMs {
                return lhs.lastTimestampMs > rhs.lastTimestampMs
            }
            let cmp = lhs.partnerName.localizedCaseInsensitiveCompare(rhs.partnerName)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

// MARK: - Friends & Nearby typed lists

/// One resident from `session.friends`.
public struct FriendEntry: Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let isOnline: Bool

    public init(id: UUID, name: String, isOnline: Bool) {
        self.id = id
        self.name = name
        self.isOnline = isOnline
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Resident" : trimmed
    }
}

/// One nearby avatar from `session.nearby`.
public struct NearbyResidentEntry: Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let distanceMeters: Double?

    public init(id: UUID, name: String, distanceMeters: Double?) {
        self.id = id
        self.name = name
        self.distanceMeters = distanceMeters
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Resident" : trimmed
    }

    public var distanceLabel: String {
        guard let d = distanceMeters, d.isFinite, d >= 0 else { return "—" }
        return "\(Int(d.rounded())) m"
    }
}

public enum PeopleListHelper {
    /// Online friends first, then offline, each alphabetically by displayName.
    public static func sortedFriends(_ friends: [FriendEntry]) -> [FriendEntry] {
        friends.sorted { lhs, rhs in
            if lhs.isOnline != rhs.isOnline { return lhs.isOnline && !rhs.isOnline }
            let cmp = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// Nearby residents sorted closest-first (nil distances last), then alphabetically.
    public static func sortedNearby(_ nearby: [NearbyResidentEntry]) -> [NearbyResidentEntry] {
        nearby.sorted { lhs, rhs in
            switch (lhs.distanceMeters, rhs.distanceMeters) {
            case let (l?, r?) where l != r:
                return l < r
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                let cmp = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        }
    }

    /// Build the deduplicated, sorted mention-candidate name list from
    /// typed friends, nearby avatars, and additional seen senders,
    /// excluding the signed-in resident themself (O-139-2).
    public static func mentionCandidates(
        friends: [FriendEntry],
        nearby: [NearbyResidentEntry],
        extraNames: [String],
        excluding selfName: String?
    ) -> [String] {
        mentionCandidates(
            friendNames: friends.map(\.name),
            nearbyNames: nearby.map(\.name),
            extraNames: extraNames,
            excluding: selfName
        )
    }

    /// Build the deduplicated, sorted mention-candidate name list from
    /// canonical `FriendRow` and `NearbyResidentRow` lists plus extra
    /// seen senders, excluding the signed-in resident themself.
    static func mentionCandidates(
        friends: [FriendRow],
        nearby: [NearbyResidentRow],
        extraNames: [String],
        excluding selfName: String?
    ) -> [String] {
        mentionCandidates(
            friendNames: friends.map(\.name),
            nearbyNames: nearby.map(\.name),
            extraNames: extraNames,
            excluding: selfName
        )
    }

    private static func mentionCandidates(
        friendNames: [String],
        nearbyNames: [String],
        extraNames: [String],
        excluding selfName: String?
    ) -> [String] {
        var names = Set<String>()
        for name in friendNames where !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            names.insert(name)
        }
        for name in nearbyNames where !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            names.insert(name)
        }
        for extra in extraNames where !extra.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            names.insert(extra)
        }
        if let selfName {
            let lowerSelf = selfName.lowercased()
            names = names.filter { $0.lowercased() != lowerSelf }
        }
        return names.sorted {
            $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
        }
    }
}

// MARK: - Resident profile model & server mute-list entries

/// Load state for grid-fetched profile details (bio, born-on, photos, picks, groups).
/// Never fabricates grid data when disconnected or when a region lacks profile data.
public enum ResidentProfileLoadState: Equatable, Sendable {
    /// Local facts (name, friend/online, nearby distance) are shown;
    /// simulator-fetched bio/picks await the `linkpoint-base` profile verb.
    case pendingBaseVerb
    /// Profile details are currently being fetched over `AgentProfile` or UDP.
    case loading
    /// Simulator profile details were returned by the bridge.
    case loaded
    /// Profile fetch could not run (e.g. disconnected or timeout).
    case unavailable(String)
}

/// Global (grid-wide) 3D coordinates matching `linkpoint-base` `Vec3d` / `LLVector3d`.
public struct ResidentGlobalPosition: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    /// True when the global position points to a valid grid region (nonzero X or Y).
    public var hasPosition: Bool {
        x > 0 || y > 0
    }

    /// Converts a Second Life region handle and local region coordinates into global grid coordinates.
    public static func from(
        regionHandle: Int64,
        localPosition: (x: Double, y: Double, z: Double)?
    ) -> ResidentGlobalPosition {
        guard regionHandle != 0 else {
            return ResidentGlobalPosition(x: 0, y: 0, z: 0)
        }
        let unsigned = UInt64(bitPattern: regionHandle)
        let regionOriginX = Double(unsigned >> 32)
        let regionOriginY = Double(unsigned & 0xFFFF_FFFF)
        let localX = min(255.0, max(0.0, localPosition?.x ?? 128.0))
        let localY = min(255.0, max(0.0, localPosition?.y ?? 128.0))
        let localZ = min(4096.0, max(0.0, localPosition?.z ?? 25.0))
        return ResidentGlobalPosition(
            x: regionOriginX + localX,
            y: regionOriginY + localY,
            z: localZ
        )
    }
}

/// One profile pick returned by `AgentProfile` / `AvatarPicksReply` / `PickInfoReply`.
public struct ResidentProfilePick: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let description: String
    public let simName: String
    public let snapshotId: UUID?
    public let parcelId: UUID?
    public let posGlobal: ResidentGlobalPosition?

    public init(
        id: UUID,
        name: String,
        description: String = "",
        simName: String = "",
        snapshotId: UUID? = nil,
        parcelId: UUID? = nil,
        posGlobal: ResidentGlobalPosition? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.simName = simName
        self.snapshotId = CapabilityAssetSentinelPolicy.snapshotOrInsigniaId(snapshotId)
        self.parcelId = parcelId == ResidentProfile.nilUUID ? nil : parcelId
        self.posGlobal = posGlobal
    }

    /// Region handle and local coordinates derived from `posGlobal`.
    public var directoryCoords: MapSearchTeleportPolicy.DirectoryCoords {
        let pos = posGlobal ?? ResidentGlobalPosition(x: 0, y: 0, z: 0)
        return MapSearchTeleportPolicy.directoryCoords(
            globalX: pos.x,
            globalY: pos.y,
            globalZ: pos.z,
            flags: 0
        )
    }

    /// Resolved teleport target (region handle first, sim-name fallback, else unavailable).
    public var inspectorTeleport: MapSearchTeleportPolicy.InspectorTeleport {
        MapSearchTeleportPolicy.inspectorTeleport(
            name: name,
            simName: simName,
            coords: directoryCoords
        )
    }
}

/// One classified ad returned by `AvatarClassifiedReply` / `ClassifiedInfoReply`.
public struct ResidentProfileClassified: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let description: String
    public let simName: String
    public let parcelName: String
    public let parcelId: UUID?
    public let snapshotId: UUID?
    public let posGlobal: ResidentGlobalPosition?
    public let category: Int
    public let classifiedFlags: Int
    public let priceForListing: Int
    public let creationDate: Int64?
    public let expirationDate: Int64?

    public init(
        id: UUID,
        name: String,
        description: String = "",
        simName: String = "",
        parcelName: String = "",
        parcelId: UUID? = nil,
        snapshotId: UUID? = nil,
        posGlobal: ResidentGlobalPosition? = nil,
        category: Int = 0,
        classifiedFlags: Int = 0,
        priceForListing: Int = 0,
        creationDate: Int64? = nil,
        expirationDate: Int64? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.simName = simName
        self.parcelName = parcelName
        self.parcelId = parcelId == ResidentProfile.nilUUID ? nil : parcelId
        self.snapshotId = CapabilityAssetSentinelPolicy.snapshotOrInsigniaId(snapshotId)
        self.posGlobal = posGlobal
        self.category = category
        self.classifiedFlags = classifiedFlags
        self.priceForListing = priceForListing
        self.creationDate = creationDate
        self.expirationDate = expirationDate
    }

    /// Region handle, local coordinates, and maturity rating derived from `posGlobal` and `classifiedFlags`.
    public var directoryCoords: MapSearchTeleportPolicy.DirectoryCoords {
        let pos = posGlobal ?? ResidentGlobalPosition(x: 0, y: 0, z: 0)
        return MapSearchTeleportPolicy.directoryCoords(
            globalX: pos.x,
            globalY: pos.y,
            globalZ: pos.z,
            flags: Int64(classifiedFlags)
        )
    }

    /// Resolved teleport target (region handle first, sim-name fallback, else unavailable).
    public var inspectorTeleport: MapSearchTeleportPolicy.InspectorTeleport {
        MapSearchTeleportPolicy.inspectorTeleport(
            name: name,
            simName: simName,
            coords: directoryCoords
        )
    }

    /// Maturity label derived from `classifiedFlags` via `MapSearchTeleportPolicy`.
    public var maturityLabel: String {
        directoryCoords.maturityLabel
    }

    /// Human-readable Second Life classified category label.
    public var categoryLabel: String {
        switch category {
        case 0: return "Any"
        case 1: return "Shopping"
        case 2: return "Land Rental"
        case 3: return "Property Rental"
        case 4: return "Special Attraction"
        case 5: return "New Products"
        case 6: return "Employment"
        case 7: return "Wanted"
        case 8: return "Service"
        case 9: return "Personal"
        default: return "Category \(category)"
        }
    }
}

/// One group listed on a resident's grid profile.
public struct ResidentProfileGroup: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let title: String
    public let insigniaId: UUID?

    public init(
        id: UUID,
        name: String,
        title: String = "",
        insigniaId: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.title = title
        self.insigniaId = CapabilityAssetSentinelPolicy.snapshotOrInsigniaId(insigniaId)
    }
}

/// Grid-fetched profile payload returned by `ResidentProfileGateway.fetchProfile`.
public struct ResidentProfileDetails: Equatable, Sendable {
    public let bio: String?
    public let firstLifeBio: String?
    public let bornOn: String?
    public let partnerId: UUID?
    public let profileUrl: String?
    public let imageId: UUID?
    public let firstLifeImageId: UUID?
    public let picks: [ResidentProfilePick]
    public let classifieds: [ResidentProfileClassified]
    public let picksLoadState: AsyncLoadState<[ResidentProfilePick]>
    public let classifiedsLoadState: AsyncLoadState<[ResidentProfileClassified]>
    public let groups: [ResidentProfileGroup]
    public let allowPublish: Bool
    public let isOnline: Bool?
    public let notes: String?

    public init(
        bio: String? = nil,
        firstLifeBio: String? = nil,
        bornOn: String? = nil,
        partnerId: UUID? = nil,
        profileUrl: String? = nil,
        imageId: UUID? = nil,
        firstLifeImageId: UUID? = nil,
        picks: [ResidentProfilePick] = [],
        classifieds: [ResidentProfileClassified] = [],
        picksLoadState: AsyncLoadState<[ResidentProfilePick]>? = nil,
        classifiedsLoadState: AsyncLoadState<[ResidentProfileClassified]>? = nil,
        groups: [ResidentProfileGroup] = [],
        allowPublish: Bool = true,
        isOnline: Bool? = nil,
        notes: String? = nil
    ) {
        self.bio = bio
        self.firstLifeBio = firstLifeBio
        self.bornOn = bornOn
        self.partnerId = partnerId
        self.profileUrl = profileUrl
        self.imageId =
            CapabilityAssetSentinelPolicy.profileImageId(imageId)
        self.firstLifeImageId =
            CapabilityAssetSentinelPolicy
                .profileImageId(firstLifeImageId)
        self.picks = picks
        self.classifieds = classifieds
        self.picksLoadState = picksLoadState ?? (picks.isEmpty ? .empty(message: nil) : .loaded(picks))
        self.classifiedsLoadState = classifiedsLoadState ?? (classifieds.isEmpty ? .empty(message: nil) : .loaded(classifieds))
        self.groups = groups
        self.allowPublish = allowPublish
        self.isOnline = isOnline
        self.notes = notes
    }
}

/// Editable self-profile fields submitted via `AgentProfile` capability PUT.
public struct ResidentProfileEditDraft: Equatable, Sendable {
    public var about: String
    public var firstLifeAbout: String
    public var allowPublish: Bool
    public var imageId: UUID?
    public var firstLifeImageId: UUID?
    public var profileUrl: String

    public init(
        about: String,
        firstLifeAbout: String = "",
        allowPublish: Bool = true,
        imageId: UUID? = nil,
        firstLifeImageId: UUID? = nil,
        profileUrl: String = ""
    ) {
        self.about = about
        self.firstLifeAbout = firstLifeAbout
        self.allowPublish = allowPublish
        self.imageId =
            CapabilityAssetSentinelPolicy.profileImageId(imageId)
        self.firstLifeImageId =
            CapabilityAssetSentinelPolicy
                .profileImageId(firstLifeImageId)
        self.profileUrl = profileUrl
    }
}

/// Pure-Swift LLSD XML serializer for `AgentProfile` capability self-profile updates.
public enum AgentProfileUpdateCodec {
    public static let maxProfileUrlLength = 255

    /// Validates a profile web URL string. Returns `nil` when valid (including empty
    /// to clear the field) or a user-facing error description when invalid.
    public static func validateProfileUrl(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return nil
        }
        if trimmed.count > maxProfileUrlLength {
            return "Profile URL must be \(maxProfileUrlLength) characters or fewer."
        }
        if trimmed.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }) {
            return "Profile URL cannot contain spaces or control characters."
        }
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return "Profile URL must start with http:// or https:// and include a valid host."
        }
        return nil
    }

    /// Returns the trimmed valid URL (or `""` when empty), or `nil` when invalid.
    public static func normalizedProfileUrl(_ raw: String) -> String? {
        guard validateProfileUrl(raw) == nil else { return nil }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func encodeLlsdXml(_ draft: ResidentProfileEditDraft) -> String {
        let escapedAbout = LlsdXmlCodec.xmlEscape(draft.about)
        let escapedFirstLife = LlsdXmlCodec.xmlEscape(draft.firstLifeAbout)
        let publishTag = draft.allowPublish ? "<boolean>1</boolean>" : "<boolean>0</boolean>"
        // Re-mask at encode: draft image ids are
        // mutable vars, so a BoM sentinel assigned
        // after init must still never go outbound.
        let slImageId = (CapabilityAssetSentinelPolicy
            .profileImageId(draft.imageId)
            ?? ResidentProfile.nilUUID).uuidString.lowercased()
        let flImageId = (CapabilityAssetSentinelPolicy
            .profileImageId(draft.firstLifeImageId)
            ?? ResidentProfile.nilUUID).uuidString.lowercased()
        let safeUrl = normalizedProfileUrl(draft.profileUrl) ?? ""
        let escapedUrl = LlsdXmlCodec.xmlEscape(safeUrl)
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>\
        <key>sl_about_text</key><string>\(escapedAbout)</string>\
        <key>fl_about_text</key><string>\(escapedFirstLife)</string>\
        <key>allow_publish</key>\(publishTag)\
        <key>sl_image_id</key><uuid>\(slImageId)</uuid>\
        <key>fl_image_id</key><uuid>\(flImageId)</uuid>\
        <key>profile_url</key><string>\(escapedUrl)</string>\
        </map></llsd>
        """
    }

    public enum UpdateTransportError: Error, Equatable, Sendable {
        case invalidProfileUrl(String)
        case encodingFailed
        case httpStatus(Int)
    }

    /// Resolves and validates the `AgentProfile` capability PUT target URL
    /// against `policy`, requiring `https://` whenever `!policy.allowsLocal`.
    public static func resolveCapabilityEndpointUrl(
        capBase: String,
        agentId: UUID,
        policy: EndpointSecurityPolicy
    ) throws -> URL {
        let trimmedInput = capBase.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBase = trimmedInput.hasSuffix("/") ? String(trimmedInput.dropLast()) : trimmedInput
        let rawUrl = "\(trimmedBase)/\(agentId.uuidString.lowercased())"
        let validated = try policy.validateUrl(rawUrl)
        if !policy.allowsLocal && validated.scheme?.lowercased() != "https" {
            throw EndpointBlockedError(
                "HTTPS is required for remote AgentProfile capability endpoints."
            )
        }
        return validated
    }

    /// Builds the LLSD XML `PUT` `URLRequest` for an `AgentProfile` update.
    public static func buildUpdateRequest(
        url: URL,
        draft: ResidentProfileEditDraft
    ) throws -> URLRequest {
        if let urlError = validateProfileUrl(draft.profileUrl) {
            throw UpdateTransportError.invalidProfileUrl(urlError)
        }
        let bodyString = encodeLlsdXml(draft)
        guard let bodyData = bodyString.data(using: .utf8) else {
            throw UpdateTransportError.encodingFailed
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("application/llsd+xml", forHTTPHeaderField: "Content-Type")
        request.setValue("application/llsd+xml", forHTTPHeaderField: "Accept")
        request.httpBody = bodyData
        return request
    }

    /// Executes an `AgentProfile` `PUT` update through `sessionHolder.boundedData`
    /// with the 1 MiB `HttpResponseCapPolicy.maxCapabilityResponseBytes` limit.
    public static func performUpdate(
        capBase: String,
        agentId: UUID,
        draft: ResidentProfileEditDraft,
        policy: EndpointSecurityPolicy,
        sessionHolder: EndpointPolicySessionHolder
    ) async throws {
        let url = try resolveCapabilityEndpointUrl(
            capBase: capBase,
            agentId: agentId,
            policy: policy
        )
        let request = try buildUpdateRequest(url: url, draft: draft)
        let (_, response) = try await sessionHolder.boundedData(
            for: request,
            maxResponseBytes: HttpResponseCapPolicy.maxCapabilityResponseBytes
        )
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200 ... 299).contains(status) else {
            throw UpdateTransportError.httpStatus(status)
        }
    }

    /// Maps transport, endpoint-policy, and response-cap errors to a clear
    /// user-facing message for `SocialProfileGatewayOutcome.failed(...)`.
    public static func formatErrorMessage(_ error: Error) -> String {
        if let transportError = error as? UpdateTransportError {
            switch transportError {
            case .invalidProfileUrl(let message):
                return message
            case .encodingFailed:
                return "Could not encode profile update."
            case .httpStatus(let status):
                return "Could not save profile (HTTP \(status))."
            }
        }
        if let blocked = error as? EndpointBlockedError {
            return "Could not save profile: \(blocked.message)"
        }
        if let capError = error as? HttpResponseCapError {
            if let tooLarge = capError.tooLarge {
                return "Could not save profile: \(tooLarge.message)"
            }
            return "Could not save profile: HTTP response exceeded the allowed size limit."
        }
        if let tooLarge = error as? HttpResponseTooLarge {
            return "Could not save profile: \(tooLarge.message)"
        }
        return "Could not save profile: \(error.localizedDescription)"
    }
}

/// Editable draft submitted via `PickInfoUpdate` (Low 185).
public struct ResidentProfilePickDraft: Identifiable, Equatable, Sendable {
    public var id: UUID { pickId }
    public var pickId: UUID
    public var name: String
    public var description: String
    public var simName: String
    public var parcelName: String
    public var parcelId: UUID?
    public var snapshotId: UUID?
    public var posGlobal: ResidentGlobalPosition
    public var topPick: Bool
    public var sortOrder: Int
    public var enabled: Bool
    public var isNew: Bool

    public init(
        pickId: UUID = UUID(),
        name: String = "",
        description: String = "",
        simName: String = "",
        parcelName: String = "",
        parcelId: UUID? = nil,
        snapshotId: UUID? = nil,
        posGlobal: ResidentGlobalPosition = ResidentGlobalPosition(x: 0, y: 0, z: 0),
        topPick: Bool = false,
        sortOrder: Int = 0,
        enabled: Bool = true,
        isNew: Bool = true
    ) {
        self.pickId = pickId
        self.name = name
        self.description = description
        self.simName = simName
        self.parcelName = parcelName
        self.parcelId = parcelId == ResidentProfile.nilUUID ? nil : parcelId
        self.snapshotId = CapabilityAssetSentinelPolicy.snapshotOrInsigniaId(snapshotId)
        self.posGlobal = posGlobal
        self.topPick = topPick
        self.sortOrder = sortOrder
        self.enabled = enabled
        self.isNew = isNew
    }

    public init(from pick: ResidentProfilePick) {
        self.init(
            pickId: pick.id,
            name: pick.name,
            description: pick.description,
            simName: pick.simName,
            parcelName: "",
            parcelId: pick.parcelId,
            snapshotId: pick.snapshotId,
            posGlobal: pick.posGlobal ?? ResidentGlobalPosition(x: 0, y: 0, z: 0),
            topPick: false,
            sortOrder: 0,
            enabled: true,
            isNew: false
        )
    }
}

/// Maturity level encoded into `ClassifiedInfoUpdate.ClassifiedFlags`.
public enum ResidentClassifiedMaturity: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case general = 0
    case moderate = 1
    case adult = 2

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .general: return "General"
        case .moderate: return "Moderate"
        case .adult: return "Adult"
        }
    }

    public var flagBits: Int {
        switch self {
        case .general: return 0x00
        case .moderate: return 0x01
        case .adult: return 0x02
        }
    }

    public init(fromClassifiedFlags flags: Int) {
        if (flags & 0x02) != 0 {
            self = .adult
        } else if (flags & 0x01) != 0 {
            self = .moderate
        } else {
            self = .general
        }
    }
}

/// Second Life classified category IDs matching `ResidentProfileClassified.categoryLabel`.
public enum ResidentClassifiedCategory: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case any = 0
    case shopping = 1
    case landRental = 2
    case propertyRental = 3
    case specialAttraction = 4
    case newProducts = 5
    case employment = 6
    case wanted = 7
    case service = 8
    case personal = 9

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .any: return "Any"
        case .shopping: return "Shopping"
        case .landRental: return "Land Rental"
        case .propertyRental: return "Property Rental"
        case .specialAttraction: return "Special Attraction"
        case .newProducts: return "New Products"
        case .employment: return "Employment"
        case .wanted: return "Wanted"
        case .service: return "Service"
        case .personal: return "Personal"
        }
    }
}

/// Editable draft submitted via `ClassifiedInfoUpdate` (Low 45).
public struct ResidentProfileClassifiedDraft: Identifiable, Equatable, Sendable {
    /// `CLASS_FLAG_AUTO_RENEW` (`1 << 5`) from Second Life `llclassifiedflags.h`.
    public static let autoRenewFlagBit = 0x20

    public var id: UUID { classifiedId }
    public var classifiedId: UUID
    public var name: String
    public var description: String
    public var category: Int
    public var maturity: ResidentClassifiedMaturity
    public var autoRenew: Bool
    public var priceForListing: Int
    public var simName: String
    public var parcelName: String
    public var parcelId: UUID?
    public var parentEstate: Int
    public var snapshotId: UUID?
    public var posGlobal: ResidentGlobalPosition
    public var isNew: Bool
    public var originalPrice: Int

    public init(
        classifiedId: UUID = UUID(),
        name: String = "",
        description: String = "",
        category: Int = ResidentClassifiedCategory.shopping.rawValue,
        maturity: ResidentClassifiedMaturity = .general,
        autoRenew: Bool = false,
        priceForListing: Int = 50,
        simName: String = "",
        parcelName: String = "",
        parcelId: UUID? = nil,
        parentEstate: Int = 0,
        snapshotId: UUID? = nil,
        posGlobal: ResidentGlobalPosition = ResidentGlobalPosition(x: 0, y: 0, z: 0),
        isNew: Bool = true,
        originalPrice: Int = 0
    ) {
        self.classifiedId = classifiedId
        self.name = name
        self.description = description
        self.category = category
        self.maturity = maturity
        self.autoRenew = autoRenew
        self.priceForListing = priceForListing
        self.simName = simName
        self.parcelName = parcelName
        self.parcelId = parcelId == ResidentProfile.nilUUID ? nil : parcelId
        self.parentEstate = parentEstate
        self.snapshotId = CapabilityAssetSentinelPolicy.snapshotOrInsigniaId(snapshotId)
        self.posGlobal = posGlobal
        self.isNew = isNew
        self.originalPrice = originalPrice
    }

    public init(from classified: ResidentProfileClassified) {
        self.init(
            classifiedId: classified.id,
            name: classified.name,
            description: classified.description,
            category: classified.category,
            maturity: ResidentClassifiedMaturity(fromClassifiedFlags: classified.classifiedFlags),
            autoRenew: (classified.classifiedFlags & Self.autoRenewFlagBit) != 0,
            priceForListing: classified.priceForListing,
            simName: classified.simName,
            parcelName: classified.parcelName,
            parcelId: classified.parcelId,
            parentEstate: 0,
            snapshotId: classified.snapshotId,
            posGlobal: classified.posGlobal ?? ResidentGlobalPosition(x: 0, y: 0, z: 0),
            isNew: false,
            originalPrice: classified.priceForListing
        )
    }

    /// Packed `ClassifiedFlags` byte sent on the wire in `ClassifiedInfoUpdate`.
    public var classifiedFlags: Int {
        maturity.flagBits | (autoRenew ? Self.autoRenewFlagBit : 0)
    }

    /// Second Life charges L$ when creating a new classified or increasing the listing price.
    public var requiresFeeConfirmation: Bool {
        if isNew {
            return true
        }
        return priceForListing > originalPrice
    }

    /// Additional L$ charged on this update (full price for new listings, or increase delta when editing).
    public var feeConfirmationAmount: Int {
        if isNew {
            return max(0, priceForListing)
        }
        return max(0, priceForListing - originalPrice)
    }
}

/// Pure-Swift validation and normalization rules for profile picks, classifieds, and private notes.
public enum ResidentProfileWriteValidator {
    public static let maxPickNameLength = 63
    public static let maxPickDescriptionLength = 1023
    public static let maxClassifiedNameLength = 63
    public static let maxClassifiedDescriptionLength = 255
    public static let maxClassifiedPrice = 999_999
    public static let maxNotesLength = 1023

    /// Returns `true` when `value` contains disallowed ASCII/Unicode control scalars.
    private static func containsDisallowedControlCharacters(_ value: String, allowNewlines: Bool) -> Bool {
        for scalar in value.unicodeScalars {
            if scalar == "\0" {
                return true
            }
            if CharacterSet.controlCharacters.contains(scalar) {
                if allowNewlines, scalar == "\n" || scalar == "\r" || scalar == "\t" {
                    continue
                }
                return true
            }
        }
        return false
    }

    /// Validates a pick draft before transmitting `PickInfoUpdate`.
    public static func validatePick(_ draft: ResidentProfilePickDraft) -> String? {
        let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName.isEmpty {
            return "Pick title cannot be empty."
        }
        if trimmedName.count > maxPickNameLength {
            return "Pick title must be \(maxPickNameLength) characters or fewer."
        }
        if containsDisallowedControlCharacters(trimmedName, allowNewlines: false) {
            return "Pick title cannot contain line breaks or control characters."
        }
        if draft.description.count > maxPickDescriptionLength {
            return "Pick description must be \(maxPickDescriptionLength) characters or fewer."
        }
        if containsDisallowedControlCharacters(draft.description, allowNewlines: true) {
            return "Pick description contains unsupported control characters."
        }
        return nil
    }

    /// Returns a trimmed, validated pick draft ready for `PickInfoUpdate`, or `nil` if invalid.
    public static func normalizedPick(_ draft: ResidentProfilePickDraft) -> ResidentProfilePickDraft? {
        guard validatePick(draft) == nil else { return nil }
        var copy = draft
        copy.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.description = draft.description.trimmingCharacters(in: .whitespacesAndNewlines)
        // A BoM snapshot assigned after init clears
        // like null before PickInfoUpdate (s1881).
        copy.snapshotId = CapabilityAssetSentinelPolicy
            .snapshotOrInsigniaId(copy.snapshotId)
        return copy
    }

    /// Validates a classified draft before transmitting `ClassifiedInfoUpdate`.
    public static func validateClassified(_ draft: ResidentProfileClassifiedDraft) -> String? {
        let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName.isEmpty {
            return "Classified title cannot be empty."
        }
        if trimmedName.count > maxClassifiedNameLength {
            return "Classified title must be \(maxClassifiedNameLength) characters or fewer."
        }
        if containsDisallowedControlCharacters(trimmedName, allowNewlines: false) {
            return "Classified title cannot contain line breaks or control characters."
        }
        if draft.description.count > maxClassifiedDescriptionLength {
            return "Classified description must be \(maxClassifiedDescriptionLength) characters or fewer."
        }
        if containsDisallowedControlCharacters(draft.description, allowNewlines: true) {
            return "Classified description contains unsupported control characters."
        }
        if ResidentClassifiedCategory(rawValue: draft.category) == nil {
            return "Choose a valid classified category."
        }
        if draft.priceForListing < 0 || draft.priceForListing > maxClassifiedPrice {
            return "Listing price must be between L$0 and L$\(maxClassifiedPrice)."
        }
        return nil
    }

    /// Returns a trimmed, validated classified draft ready for `ClassifiedInfoUpdate`, or `nil` if invalid.
    public static func normalizedClassified(_ draft: ResidentProfileClassifiedDraft) -> ResidentProfileClassifiedDraft? {
        guard validateClassified(draft) == nil else { return nil }
        var copy = draft
        copy.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.description = draft.description.trimmingCharacters(in: .whitespacesAndNewlines)
        // A BoM snapshot assigned after init clears
        // like null before ClassifiedInfoUpdate.
        copy.snapshotId = CapabilityAssetSentinelPolicy
            .snapshotOrInsigniaId(copy.snapshotId)
        return copy
    }

    /// Validates private resident notes before transmitting `AvatarNotesUpdate`.
    public static func validateNotes(_ raw: String) -> String? {
        if raw.count > maxNotesLength {
            return "Notes must be \(maxNotesLength) characters or fewer."
        }
        if containsDisallowedControlCharacters(raw, allowNewlines: true) {
            return "Notes contain unsupported control characters."
        }
        return nil
    }

    /// Returns normalized notes ready for `AvatarNotesUpdate`, or `nil` when invalid.
    public static func normalizedNotes(_ raw: String) -> String? {
        guard validateNotes(raw) == nil else { return nil }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// One server-synced mute-list entry from `session.muteStore`.
public struct MutedResidentEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let flags: Int

    public init(id: UUID, name: String, flags: Int = 0xF) {
        self.id = id
        self.name = name
        self.flags = flags
    }
}

public struct ResidentProfile: Identifiable, Equatable, Sendable {
    /// Canonical all-zeros UUID used when a resident name could not be resolved
    /// to a real agent UUID (never synthesizes a random UUID).
    public static let nilUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    public let id: UUID
    public let displayName: String
    public let isFriend: Bool
    public let isOnline: Bool?
    public let distanceMeters: Double?
    public let sharedGroups: [String]
    public let bio: String?
    public let firstLifeBio: String?
    public let bornOn: String?
    public let partnerId: UUID?
    public let profileUrl: String?
    public let imageId: UUID?
    public let firstLifeImageId: UUID?
    public let picks: [ResidentProfilePick]
    public let classifieds: [ResidentProfileClassified]
    public let groups: [ResidentProfileGroup]
    public let allowPublish: Bool
    public let isMuted: Bool
    public let isSelf: Bool
    public let loadState: ResidentProfileLoadState

    public var hasValidUUID: Bool {
        id != Self.nilUUID
    }

    /// Names of the groups listed on this profile, in order.
    public var groupNames: [String] {
        groups.map(\.name)
    }

    public init(
        id: UUID,
        displayName: String,
        isFriend: Bool,
        isOnline: Bool?,
        distanceMeters: Double?,
        sharedGroups: [String],
        bio: String? = nil,
        firstLifeBio: String? = nil,
        bornOn: String? = nil,
        partnerId: UUID? = nil,
        profileUrl: String? = nil,
        imageId: UUID? = nil,
        firstLifeImageId: UUID? = nil,
        picks: [ResidentProfilePick] = [],
        classifieds: [ResidentProfileClassified] = [],
        groups: [ResidentProfileGroup] = [],
        allowPublish: Bool = true,
        isMuted: Bool = false,
        isSelf: Bool = false,
        loadState: ResidentProfileLoadState = .pendingBaseVerb
    ) {
        self.id = id
        self.displayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Resident"
            : displayName
        self.isFriend = isFriend
        self.isOnline = isOnline
        self.distanceMeters = distanceMeters
        self.sharedGroups = sharedGroups
        self.bio = bio
        self.firstLifeBio = firstLifeBio
        self.bornOn = bornOn
        self.partnerId = partnerId
        self.profileUrl = profileUrl
        self.imageId =
            CapabilityAssetSentinelPolicy.profileImageId(imageId)
        self.firstLifeImageId =
            CapabilityAssetSentinelPolicy
                .profileImageId(firstLifeImageId)
        self.picks = picks
        self.classifieds = classifieds
        self.groups = groups
        self.allowPublish = allowPublish
        self.isMuted = isMuted
        self.isSelf = isSelf
        self.loadState = loadState
    }
}

public enum ResidentProfileBuilder {
    /// Assemble an honest `ResidentProfile` from live bridge data
    /// (friends, nearby avatars, mute list, and optional grid profile details).
    public static func build(
        id: UUID,
        fallbackName: String,
        friends: [FriendEntry],
        nearby: [NearbyResidentEntry],
        sharedGroups: [String] = [],
        bio: String? = nil,
        bornOn: String? = nil,
        details: ResidentProfileDetails? = nil,
        isMuted: Bool = false,
        isSelf: Bool = false,
        loadState: ResidentProfileLoadState = .pendingBaseVerb
    ) -> ResidentProfile {
        let friend = friends.first(where: { $0.id == id })
        let nearbyAvatar = nearby.first(where: { $0.id == id })
        let name: String = {
            if let f = friend, !f.name.isEmpty { return f.name }
            if let n = nearbyAvatar, !n.name.isEmpty { return n.name }
            return fallbackName
        }()
        let resolvedGroups = details?.groups ?? []
        let resolvedGroupNames = sharedGroups.isEmpty
            ? resolvedGroups.map(\.name).filter { !$0.isEmpty }
            : sharedGroups
        return ResidentProfile(
            id: id,
            displayName: name,
            isFriend: friend != nil,
            isOnline: details?.isOnline ?? friend?.isOnline,
            distanceMeters: nearbyAvatar?.distanceMeters,
            sharedGroups: resolvedGroupNames,
            bio: details?.bio ?? bio,
            firstLifeBio: details?.firstLifeBio,
            bornOn: details?.bornOn ?? bornOn,
            partnerId: details?.partnerId,
            profileUrl: details?.profileUrl,
            imageId: details?.imageId,
            firstLifeImageId: details?.firstLifeImageId,
            picks: details?.picks ?? [],
            classifieds: details?.classifieds ?? [],
            groups: resolvedGroups,
            allowPublish: details?.allowPublish ?? true,
            isMuted: isMuted,
            isSelf: isSelf,
            loadState: loadState
        )
    }
}

// MARK: - Script permission prompt model

public struct ScriptPermissionPrompt: Identifiable, Equatable {
    public let id: String
    public let taskId: String
    public let itemId: String
    public let objectName: String
    public let objectOwner: String
    public let questions: Int
    public let receivedAtMs: Int64
    public let experienceId: UUID?

    public init(
        id: String? = nil,
        taskId: String,
        itemId: String,
        objectName: String,
        objectOwner: String,
        questions: Int,
        receivedAtMs: Int64,
        experienceId: UUID? = nil
    ) {
        self.taskId = taskId
        self.itemId = itemId
        self.objectName = objectName
        self.objectOwner = objectOwner
        self.questions = questions
        self.receivedAtMs = receivedAtMs
        self.experienceId = experienceId
        self.id = id ?? NotificationCenterPolicy.scriptPermissionRefId(
            taskId: taskId, itemId: itemId, questions: questions
        )
    }

    public var referenceId: String {
        NotificationCenterPolicy.scriptPermissionRefId(
            taskId: taskId, itemId: itemId, questions: questions
        )
    }

    public var requiresCaution: Bool {
        NotificationCenterPolicy.requiresCaution(questions: questions)
    }

    public var isDebitRequest: Bool {
        NotificationCenterPolicy.isDebitRequest(questions: questions)
    }

    public var isExperienceRequest: Bool {
        NotificationCenterPolicy.isExperienceRequest(questions: questions) || experienceId != nil
    }

    public var permissionLabels: [String] {
        NotificationCenterPolicy.permissionLabels(questions: questions)
    }
}

/// Pure-Swift snapshot of `linkpoint_base.PendingOffer.ScriptPermissions`
/// extracted from `session.offers` so deduplication and routing into
/// `SocialChatStore` are directly unit-testable in `LinkpointCore`.
public struct LiveScriptPermissionOffer: Equatable, Sendable {
    public let offerId: String
    public let taskId: String
    public let itemId: String
    public let objectName: String
    public let objectOwner: String
    public let questions: Int
    public let experienceId: UUID?

    public init(
        offerId: String,
        taskId: String,
        itemId: String,
        objectName: String,
        objectOwner: String,
        questions: Int,
        experienceId: UUID? = nil
    ) {
        self.offerId = offerId
        self.taskId = taskId
        self.itemId = itemId
        self.objectName = objectName
        self.objectOwner = objectOwner
        self.questions = questions
        self.experienceId = experienceId
    }

    public var promptId: String {
        NotificationCenterPolicy.scriptPermissionRefId(
            taskId: taskId,
            itemId: itemId,
            questions: questions
        )
    }
}

/// Pure-Swift snapshot of `linkpoint_base.PendingOffer.LoadUrl` extracted from
/// `session.offers` so deduplication and web-link routing into `SocialChatStore`
/// are directly unit-testable in `LinkpointCore`.
public struct LiveLoadUrlOffer: Equatable, Sendable {
    public let offerId: String
    public let objectName: String
    public let objectId: String
    public let message: String
    public let url: String

    public init(
        offerId: String,
        objectName: String,
        objectId: String,
        message: String,
        url: String
    ) {
        self.offerId = offerId
        self.objectName = objectName
        self.objectId = objectId
        self.message = message
        self.url = url
    }
}

// MARK: - Notification center per-account persistence store

public enum NotificationCenterStore {
    /// Load persisted notifications for `agentId`, expiring any active
    /// session-bound items from a previous session and saving back
    /// when any item transitioned to `.expired`.
    public static func restoreForLogin(
        agentId: String,
        defaults: UserDefaults = .standard
    ) -> PersistedNotifications {
        let key = NotificationCenterPolicy.storageKey(agentId: agentId)
        guard let raw = defaults.string(forKey: key),
              let decoded = NotificationCenterPolicy.decode(raw) else {
            return PersistedNotifications()
        }
        let expired = NotificationCenterPolicy.expireSessionBound(
            decoded.items,
            summary: "Expired (previous session)"
        )
        let restored = PersistedNotifications(items: expired, doNotDisturb: decoded.doNotDisturb)
        if expired != decoded.items {
            save(restored, agentId: agentId, defaults: defaults)
        }
        return restored
    }

    /// Persist notifications + Do Not Disturb flag under the
    /// account-isolated key `notifications_<agentId>`.
    public static func save(
        _ state: PersistedNotifications,
        agentId: String,
        defaults: UserDefaults = .standard
    ) {
        let key = NotificationCenterPolicy.storageKey(agentId: agentId)
        guard let encoded = NotificationCenterPolicy.encode(state) else { return }
        defaults.set(encoded, forKey: key)
    }

    /// Expire active session-bound notifications on disconnect, logout,
    /// or account switch, persist the expired state, and return the
    /// persisted snapshot (caller resets in-memory feed/unread/DND).
    @discardableResult
    public static func expireAndPersistOnLogout(
        _ state: PersistedNotifications,
        agentId: String,
        defaults: UserDefaults = .standard
    ) -> PersistedNotifications {
        let expired = NotificationCenterPolicy.expireSessionBound(
            state.items,
            summary: "Expired (logged out)"
        )
        let updated = PersistedNotifications(items: expired, doNotDisturb: state.doNotDisturb)
        save(updated, agentId: agentId, defaults: defaults)
        return updated
    }
}

// MARK: - Group snooze & DND notification filter (Requirement 8)

public enum GroupSnoozeNotificationFilter {
    /// Visible unread badge count for a group row: suppressed to 0
    /// while the group is snoozed (O-139-1), otherwise `rawUnread`.
    public static func visibleUnreadCount(rawUnread: Int, isSnoozed: Bool) -> Int {
        guard !isSnoozed, rawUnread > 0 else { return 0 }
        return rawUnread
    }

    /// Whether a group chat notification banner should surface.
    /// Suppressed when the group is snoozed or Do Not Disturb is on.
    public static func shouldShowGroupBanner(isSnoozed: Bool, doNotDisturb: Bool) -> Bool {
        !isSnoozed && !doNotDisturb
    }

    /// Whether non-caution banners (offers / dialogs / non-caution
    /// permissions) should surface. Caution modals ALWAYS remain
    /// visible via `NotificationCenterPolicy.showCautionModal`.
    public static func shouldShowOfferBanner(doNotDisturb: Bool, zen: Bool = false) -> Bool {
        NotificationCenterPolicy.showOffersBanner(doNotDisturb: doNotDisturb, zen: zen)
    }

    public static func shouldShowScriptDialog(doNotDisturb: Bool, zen: Bool = false) -> Bool {
        NotificationCenterPolicy.showScriptDialogCard(doNotDisturb: doNotDisturb, zen: zen)
    }

    public static func shouldShowScriptCautionModal(hasCautionPrompt: Bool) -> Bool {
        NotificationCenterPolicy.showCautionModal(hasCautionPrompt: hasCautionPrompt)
    }
}
