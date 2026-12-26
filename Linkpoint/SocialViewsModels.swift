// Linkpoint for iOS — pure-Swift social view models and helpers.
//
// Shared by LocalChatView, MessagesView, FriendsScreenView,
// ResidentProfileSheet, and SessionBridge, and compiled into
// LinkpointCore so SwiftPM unit tests exercise local mention
// filtering, IM partner grouping, and Friends/Nearby search + sort
// without requiring UIKit or linkpoint_base.

import Foundation

// MARK: - Local chat mention filter

/// Local-chat mention gate (docs/CHAT-MODERNISATION-IOS.md D139.7):
/// applies `MentionDetector.isMention` only when `kind != .system`
/// (`LocalChatKind` and `LocalChatEntry` live in `LocalChatModel.swift`).
enum LocalChatMentionFilter {
    static func isMention(
        kind: LocalChatKind,
        text: String,
        fromName: String,
        outgoing: Bool,
        history: Bool,
        fullName: String?
    ) -> Bool {
        guard kind != .system, let fullName, !fullName.isEmpty else {
            return false
        }
        return MentionDetector.isMention(
            text: text,
            fromName: fromName,
            outgoing: outgoing,
            history: history,
            fullName: fullName
        )
    }
}

// MARK: - Friends & Nearby directory models

/// One resident from `session.friends`.
struct FriendRow: Identifiable, Equatable {
    let id: UUID
    let name: String
    let online: Bool
    let rightsGiven: Int32
    let rightsHas: Int32

    init(
        id: UUID,
        name: String,
        online: Bool,
        rightsGiven: Int32 = 0,
        rightsHas: Int32 = 0
    ) {
        self.id = id
        self.name = name
        self.online = online
        self.rightsGiven = rightsGiven
        self.rightsHas = rightsHas
    }
}

/// One nearby resident from `session.nearby`.
struct NearbyResidentRow: Identifiable, Equatable {
    let id: UUID
    let name: String
    let distanceMetres: Double?
    let isFriend: Bool
}

/// Pure-Swift search and sort helpers for `FriendsScreenView`.
enum FriendsDirectory {
    /// Sort friends with online residents first, then case-insensitive
    /// by name, then UUID for deterministic ordering.
    static func sortFriends(_ friends: [FriendRow]) -> [FriendRow] {
        friends.sorted { lhs, rhs in
            if lhs.online != rhs.online {
                return lhs.online && !rhs.online
            }
            let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// Filter and sort friends by search query (matches name or UUID,
    /// case-insensitive). Empty/whitespace query returns all sorted.
    static func filterFriends(_ friends: [FriendRow], query: String) -> [FriendRow] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = sortFriends(friends)
        guard !trimmed.isEmpty else { return sorted }
        let needle = trimmed.lowercased()
        return sorted.filter { friend in
            friend.name.lowercased().contains(needle)
                || friend.id.uuidString.lowercased().contains(needle)
        }
    }

    /// Mirror cycle 1082 (Android 90887b1a
    /// nearbyWithIdentity): drop nil-UUID nearby
    /// rows -- no identity to count, key, select
    /// or offer profile/IM/call actions to, and
    /// duplicate nil rows collide on the list
    /// key. Partial-zero ids are kept.
    static func nearbyWithIdentity(
        _ nearby: [NearbyResidentRow]
    ) -> [NearbyResidentRow] {
        nearby.filter {
            $0.id.uuidString.lowercased()
                != "00000000-0000-0000-0000-000000000000"
        }
    }

    /// Sort nearby residents by distance ascending (nil distance last),
    /// then case-insensitive name, then UUID.
    static func sortNearby(_ nearby: [NearbyResidentRow]) -> [NearbyResidentRow] {
        nearby.sorted { lhs, rhs in
            let ld = lhs.distanceMetres ?? .greatestFiniteMagnitude
            let rd = rhs.distanceMetres ?? .greatestFiniteMagnitude
            if ld != rd {
                return ld < rd
            }
            let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// Filter and sort nearby residents by search query (matches name
    /// or UUID, case-insensitive). Empty/whitespace query returns all sorted.
    static func filterNearby(_ nearby: [NearbyResidentRow], query: String) -> [NearbyResidentRow] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = sortNearby(nearby)
        guard !trimmed.isEmpty else { return sorted }
        let needle = trimmed.lowercased()
        return sorted.filter { resident in
            resident.name.lowercased().contains(needle)
                || resident.id.uuidString.lowercased().contains(needle)
        }
    }
}

// MARK: - 1:1 IM grouping & selection targets

/// A 1:1 IM partner selection target (mirrors `GroupTarget`).
struct ImTarget: Equatable {
    let partnerId: UUID
    let partnerName: String
}

/// A resident profile sheet target.
struct ResidentProfileTarget: Identifiable, Equatable {
    let id: UUID
    let name: String
    let bio: String?
    let firstLifeBio: String?
    let bornOn: String?
    let partnerId: UUID?
    let profileUrl: String?
    let imageId: UUID?
    let firstLifeImageId: UUID?
    let picks: [ResidentProfilePick]
    let classifieds: [ResidentProfileClassified]
    let picksLoadState: AsyncLoadState<[ResidentProfilePick]>
    let classifiedsLoadState: AsyncLoadState<[ResidentProfileClassified]>
    let groups: [ResidentProfileGroup]
    let fetchedGroups: [String]
    let allowPublish: Bool
    let isFriend: Bool
    let isOnlineOverride: Bool?
    let distanceMeters: Double?
    let isMuted: Bool
    let isSelf: Bool
    let loadState: ResidentProfileLoadState
    let notes: String?

    var hasValidUUID: Bool { id != ResidentProfile.nilUUID }
    var displayName: String { name.isEmpty ? id.uuidString : name }

    init(
        id: UUID,
        name: String,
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
        fetchedGroups: [String] = [],
        allowPublish: Bool = false,
        isFriend: Bool = false,
        isOnlineOverride: Bool? = nil,
        distanceMeters: Double? = nil,
        isMuted: Bool = false,
        isSelf: Bool = false,
        loadState: ResidentProfileLoadState = .pendingBaseVerb,
        notes: String? = nil
    ) {
        self.id = id
        self.name = name
        self.bio = bio
        self.firstLifeBio = firstLifeBio
        self.bornOn = bornOn
        self.partnerId = partnerId
        self.profileUrl = profileUrl
        self.imageId = imageId
        self.firstLifeImageId = firstLifeImageId
        self.picks = picks
        self.classifieds = classifieds
        self.picksLoadState = picksLoadState ?? (picks.isEmpty ? .idle : .loaded(picks))
        self.classifiedsLoadState = classifiedsLoadState ?? (classifieds.isEmpty ? .idle : .loaded(classifieds))
        self.groups = groups
        self.fetchedGroups = fetchedGroups
        self.allowPublish = allowPublish
        self.isFriend = isFriend
        self.isOnlineOverride = isOnlineOverride
        self.distanceMeters = distanceMeters
        self.isMuted = isMuted
        self.isSelf = isSelf
        self.loadState = loadState
        self.notes = notes
    }
}

/// One partner-grouped 1:1 IM conversation summary for `MessagesView`.
struct ImConversationSummary: Identifiable, Equatable {
    let id: UUID
    let partnerName: String
    let entries: [ImChatEntry]
    let lastTimestampMs: Int64?
    let hasIncomingMention: Bool

    init(
        id: UUID,
        partnerName: String,
        entries: [ImChatEntry],
        lastTimestampMs: Int64?,
        hasIncomingMention: Bool = false
    ) {
        self.id = id
        self.partnerName = partnerName
        self.entries = entries
        self.lastTimestampMs = lastTimestampMs
        self.hasIncomingMention = hasIncomingMention
    }

    var lastEntry: ImChatEntry? { entries.last }
}

/// Pure-Swift 1:1 IM partner grouping helper for `MessagesView`.
enum ImThreadGrouper {
    /// Group `entries` by `partnerId`, resolving partner names from
    /// known friends, nearby residents, incoming messages, or an active
    /// `imTarget`, and sorting threads by most recent activity descending.
    /// When `imTarget` is supplied for a partner with no messages yet,
    /// an empty thread summary is included so the resident can send
    /// the first message immediately.
    static func group(
        entries: [ImChatEntry],
        friends: [FriendRow] = [],
        nearby: [NearbyResidentRow] = [],
        imTarget: ImTarget? = nil
    ) -> [ImConversationSummary] {
        var grouped: [UUID: [ImChatEntry]] = [:]
        var partnerNames: [UUID: String] = [:]
        var incomingMentionPartners: Set<UUID> = []

        for friend in friends where !friend.name.isEmpty {
            partnerNames[friend.id] = friend.name
        }
        for resident in nearby where !resident.name.isEmpty {
            if partnerNames[resident.id] == nil {
                partnerNames[resident.id] = resident.name
            }
        }
        if let imTarget, !imTarget.partnerName.isEmpty {
            partnerNames[imTarget.partnerId] = imTarget.partnerName
        }

        for entry in entries {
            grouped[entry.partnerId, default: []].append(entry)
            if !entry.outgoing {
                if !entry.fromName.isEmpty {
                    partnerNames[entry.partnerId] = entry.fromName
                }
                if entry.isMention {
                    incomingMentionPartners.insert(entry.partnerId)
                }
            }
        }

        if let imTarget, grouped[imTarget.partnerId] == nil {
            grouped[imTarget.partnerId] = []
        }

        let summaries: [ImConversationSummary] = grouped.map { partnerId, partnerEntries in
            let fallbackName = partnerNames[partnerId]
                ?? partnerEntries.first(where: { !$0.outgoing && !$0.fromName.isEmpty })?.fromName
                ?? partnerId.uuidString
            return ImConversationSummary(
                id: partnerId,
                partnerName: fallbackName,
                entries: partnerEntries,
                lastTimestampMs: partnerEntries.last?.timestampMs,
                hasIncomingMention: incomingMentionPartners.contains(partnerId)
            )
        }

        return summaries.sorted { lhs, rhs in
            let lt = lhs.lastTimestampMs ?? Int64.min
            let rt = rhs.lastTimestampMs ?? Int64.min
            if lt != rt {
                return lt > rt
            }
            let nameOrder = lhs.partnerName.localizedCaseInsensitiveCompare(rhs.partnerName)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}
