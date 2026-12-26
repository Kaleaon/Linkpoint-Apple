// ContactSetsStore.swift — Per-account local Contact Sets, resident aliases,
// contrast-checked colour resolution, Conference IM set selection, and
// confirmed batch teleport planning.
//
// Persists per-account JSON under
// `Application Support/linkpoint/contact_sets/<grid>_<name>/contact-sets.json`
// via `AccountFileStore`, keeping sets and pseudonyms isolated per grid and
// avatar account. Included in `LinkpointCore` for fast unit testing.

import Foundation
import Observation

/// A curated accessible colour preset for Contact Sets.
struct ContactSetColorPreset: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let hex: UInt32

    var rgb: LinkpointRGB {
        LinkpointRGB(hex: hex)
    }

    static let presets: [ContactSetColorPreset] = [
        ContactSetColorPreset(id: "coral", name: "Coral", hex: 0xFFD94E4E),
        ContactSetColorPreset(id: "amber", name: "Amber", hex: 0xFFD9822B),
        ContactSetColorPreset(id: "emerald", name: "Emerald", hex: 0xFF1F9D6B),
        ContactSetColorPreset(id: "teal", name: "Teal", hex: 0xFF148F9E),
        ContactSetColorPreset(id: "cobalt", name: "Cobalt", hex: 0xFF2E6FD9),
        ContactSetColorPreset(id: "indigo", name: "Indigo", hex: 0xFF6B5CE7),
        ContactSetColorPreset(id: "magenta", name: "Magenta", hex: 0xFFC2418A),
        ContactSetColorPreset(id: "slate", name: "Slate", hex: 0xFF5C6F82),
    ]

    static let defaultHex: UInt32 = presets[4].hex
}

/// One user-defined local Contact Set grouping friends and/or non-friend UUIDs.
struct ContactSet: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    /// Opaque 0xFFRRGGBB colour token.
    var colorHex: UInt32
    /// Deduplicated resident UUIDs belonging to this set (friends or non-friends).
    var memberIds: [UUID]
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        colorHex: UInt32 = ContactSetColorPreset.defaultHex,
        memberIds: [UUID] = [],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex | 0xFF00_0000
        self.memberIds = Self.deduplicated(memberIds)
        self.updatedAt = updatedAt
    }

    var rgb: LinkpointRGB {
        LinkpointRGB(hex: colorHex)
    }

    func contains(_ residentId: UUID) -> Bool {
        memberIds.contains(residentId)
    }

    /// Session 1975 (Android c15dd273 storedIdentityUuid):
    /// the nil UUID is no identity. As a set member it
    /// sat invisibly in the member list (no friend row
    /// can deselect it), inflated the member count and
    /// was saved back on every edit; as an alias key it
    /// named the nil agent. Partial-zero UUIDs are
    /// real ids and are kept.
    static func isNilUUID(_ id: UUID) -> Bool {
        id.uuidString.lowercased()
            == "00000000-0000-0000-0000-000000000000"
    }

    static func deduplicated(_ ids: [UUID]) -> [UUID] {
        var seen: Set<UUID> = []
        var result: [UUID] = []
        for id in ids
        where !isNilUUID(id) && seen.insert(id).inserted {
            result.append(id)
        }
        return result
    }

    // Session 1975: synthesized Codable bypassed init,
    // so a persisted nil member (and a colour without
    // its alpha byte) decoded straight back in. Decode
    // through the same sanitisation as init; the wire
    // shape is unchanged.
    private enum CodingKeys: String, CodingKey {
        case id, name, colorHex, memberIds, updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        colorHex = try container.decode(
            UInt32.self, forKey: .colorHex) | 0xFF00_0000
        memberIds = Self.deduplicated(
            try container.decode([UUID].self, forKey: .memberIds))
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(colorHex, forKey: .colorHex)
        try container.encode(memberIds, forKey: .memberIds)
        try container.encode(updatedAt, forKey: .updatedAt)
    }
}

/// Versioned on-disk snapshot for per-account Contact Sets and resident aliases.
struct ContactSetsSnapshot: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version: Int
    var sets: [ContactSet]
    /// Map of lowercased resident UUID string -> trimmed alias/pseudonym.
    var aliases: [String: String]

    init(
        version: Int = ContactSetsSnapshot.currentVersion,
        sets: [ContactSet] = [],
        aliases: [String: String] = [:]
    ) {
        self.version = version
        self.sets = sets
        self.aliases = aliases
    }
}

/// Result of selecting a Contact Set as participants for a Conference IM.
struct ContactSetConferenceSelection: Equatable, Sendable {
    let participantIds: [UUID]
    let totalEligibleCount: Int
    let truncatedCount: Int

    var wasTruncated: Bool { truncatedCount > 0 }

    var canStart: Bool {
        ConferenceImSelectionPolicy.canStart(participantIds: participantIds)
    }
}

/// Confirmed batch teleport offer plan for online friends in a Contact Set.
struct ContactSetBatchTeleportPlan: Equatable, Sendable {
    static let spamWarningThreshold = 10

    let setId: UUID
    let setName: String
    let recipients: [FriendRow]

    var count: Int { recipients.count }

    var requiresLargeSetWarning: Bool {
        recipients.count > Self.spamWarningThreshold
    }
}

/// Pure-Swift policy helpers for Contact Set colour contrast/colourblind
/// resolution, alias display fallback, Conference IM selection capping,
/// batch teleport planning, and list filtering.
enum ContactSetsPolicy {
    /// Okabe-Ito colourblind-safe categorical palette (opaque 0xFFRRGGBB).
    private static let okabeItoPalette: [LinkpointRGB] = [
        LinkpointRGB(hex: 0xFFE69F00), // orange
        LinkpointRGB(hex: 0xFF56B4E9), // sky blue
        LinkpointRGB(hex: 0xFF009E73), // bluish green
        LinkpointRGB(hex: 0xFFF0E442), // yellow
        LinkpointRGB(hex: 0xFF0072B2), // blue
        LinkpointRGB(hex: 0xFFD55E00), // vermillion
        LinkpointRGB(hex: 0xFFCC79A7), // reddish purple
    ]

    /// Maps an arbitrary RGB colour to the nearest Okabe-Ito colourblind-safe
    /// hue using perceptual sRGB Euclidean distance.
    static func nearestOkabeItoRGB(for rgb: LinkpointRGB) -> LinkpointRGB {
        var best = okabeItoPalette[0]
        var bestDistance = Double.greatestFiniteMagnitude
        for candidate in okabeItoPalette {
            let dr = rgb.red - candidate.red
            let dg = rgb.green - candidate.green
            let db = rgb.blue - candidate.blue
            let distance = 2.0 * dr * dr + 4.0 * dg * dg + 3.0 * db * db
            if distance < bestDistance {
                bestDistance = distance
                best = candidate
            }
        }
        return best
    }

    /// Resolves a Contact Set colour against `surface`, honouring the active
    /// colourblind preset and clamping contrast to WCAG AA (4.5:1) or
    /// WCAG AAA (7.0:1) when `highContrast` is enabled.
    static func resolvedColorRGB(
        rawHex: UInt32,
        against surface: LinkpointRGB,
        colourblindPreset: AccessibilityColourblindPreset,
        highContrast: Bool
    ) -> LinkpointRGB {
        let base = LinkpointRGB(hex: rawHex | 0xFF00_0000)
        let mapped = colourblindPreset == .off ? base : nearestOkabeItoRGB(for: base)
        let minRatio = highContrast ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText
        return ColorContrast.ensureMinContrast(fg: mapped, bg: surface, minRatio: minRatio)
    }

    /// Resolves foreground text colour for a tinted Contact Set capsule pill
    /// composited over `surface` at `tintAlpha`.
    static func resolvedBadgeForegroundRGB(
        rawHex: UInt32,
        onSurface surface: LinkpointRGB,
        tintAlpha: Double = 0.16,
        colourblindPreset: AccessibilityColourblindPreset,
        highContrast: Bool
    ) -> LinkpointRGB {
        let base = LinkpointRGB(hex: rawHex | 0xFF00_0000)
        let mapped = colourblindPreset == .off ? base : nearestOkabeItoRGB(for: base)
        let minRatio = highContrast ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText
        return ColorContrast.ensureMinContrastOnTintedSurface(
            fg: mapped,
            surface: surface,
            tintAlpha: tintAlpha,
            minRatio: minRatio
        )
    }

    /// Returns the primary display label for a resident: alias when set and
    /// names are not hidden by RLVa, otherwise the grid name, otherwise `fallback`.
    static func displayName(
        gridName: String,
        alias: String?,
        hideResidentNames: Bool = false,
        fallback: String = "Resident"
    ) -> String {
        if hideResidentNames {
            return fallback
        }
        if let alias {
            let trimmedAlias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedAlias.isEmpty {
                return trimmedAlias
            }
        }
        let trimmedGrid = gridName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedGrid.isEmpty ? fallback : trimmedGrid
    }

    /// Returns the original grid name as a secondary subtitle when a distinct
    /// alias is active and RLVa is not hiding resident names.
    static func secondaryGridName(
        gridName: String,
        alias: String?,
        hideResidentNames: Bool = false
    ) -> String? {
        guard !hideResidentNames, let alias else { return nil }
        let trimmedAlias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedGrid = gridName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAlias.isEmpty, !trimmedGrid.isEmpty else { return nil }
        guard trimmedAlias.caseInsensitiveCompare(trimmedGrid) != .orderedSame else { return nil }
        return trimmedGrid
    }

    /// Selects eligible conference IM participants from a Contact Set,
    /// deduplicating, excluding `selfId`, and capping at
    /// `ConferenceImBounds.maxParticipants` (20).
    static func conferenceSelection(
        forSet set: ContactSet,
        excluding selfId: UUID? = nil
    ) -> ContactSetConferenceSelection {
        var seen: Set<UUID> = []
        var eligible: [UUID] = []
        for id in set.memberIds {
            // Session 1975: never invite the nil agent,
            // even if memberIds was mutated directly.
            if ContactSet.isNilUUID(id) { continue }
            if let selfId, id == selfId { continue }
            guard seen.insert(id).inserted else { continue }
            eligible.append(id)
        }
        let capped = ConferenceImSelectionPolicy.normalizedParticipants(
            eligible,
            excluding: selfId
        )
        return ContactSetConferenceSelection(
            participantIds: capped,
            totalEligibleCount: eligible.count,
            truncatedCount: max(0, eligible.count - capped.count)
        )
    }

    /// Builds a batch teleport offer plan containing only online friends who
    /// belong to `set`, excluding `selfId`, sorted deterministically.
    static func batchTeleportPlan(
        forSet set: ContactSet,
        friends: [FriendRow],
        excluding selfId: UUID? = nil
    ) -> ContactSetBatchTeleportPlan {
        let memberSet = Set(set.memberIds)
        let eligible = FriendsDirectory.sortFriends(
            friends.filter { friend in
                friend.online
                    && memberSet.contains(friend.id)
                    && friend.id != selfId
            }
        )
        return ContactSetBatchTeleportPlan(
            setId: set.id,
            setName: set.name,
            recipients: eligible
        )
    }

    /// Formats the status banner text after dispatching batch teleport offers
    /// for a Contact Set.
    static func batchTeleportFeedback(
        sentCount: Int,
        plan: ContactSetBatchTeleportPlan
    ) -> String {
        let clampedSent = max(0, sentCount)
        return "Sent \(clampedSent) of \(plan.count) teleport offer\(plan.count == 1 ? "" : "s") for \"\(plan.setName)\"."
    }

    /// Filters and sorts friends by optional Contact Set membership and search
    /// query (matching grid name, UUID, or local alias).
    static func filterFriends(
        _ friends: [FriendRow],
        query: String,
        set: ContactSet?,
        aliases: [UUID: String]
    ) -> [FriendRow] {
        let scoped: [FriendRow]
        if let set {
            let memberSet = Set(set.memberIds)
            scoped = friends.filter { memberSet.contains($0.id) }
        } else {
            scoped = friends
        }
        let sorted = FriendsDirectory.sortFriends(scoped)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sorted }
        let needle = trimmed.lowercased()
        return sorted.filter { friend in
            friend.name.lowercased().contains(needle)
                || friend.id.uuidString.lowercased().contains(needle)
                || (aliases[friend.id]?.lowercased().contains(needle) ?? false)
        }
    }

    /// Filters and sorts nearby residents by optional Contact Set membership
    /// and search query (matching grid name, UUID, or local alias).
    static func filterNearby(
        _ nearby: [NearbyResidentRow],
        query: String,
        set: ContactSet?,
        aliases: [UUID: String]
    ) -> [NearbyResidentRow] {
        let scoped: [NearbyResidentRow]
        if let set {
            let memberSet = Set(set.memberIds)
            scoped = nearby.filter { memberSet.contains($0.id) }
        } else {
            scoped = nearby
        }
        let sorted = FriendsDirectory.sortNearby(scoped)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sorted }
        let needle = trimmed.lowercased()
        return sorted.filter { resident in
            resident.name.lowercased().contains(needle)
                || resident.id.uuidString.lowercased().contains(needle)
                || (aliases[resident.id]?.lowercased().contains(needle) ?? false)
        }
    }

    /// Filters merged `ContactsDirectoryMerger` entries by optional Contact Set
    /// membership and search query (matching display name, UUID, notes, SLurl,
    /// or local alias).
    static func filterContacts(
        _ entries: [ContactDirectoryEntry],
        query: String,
        set: ContactSet?,
        aliases: [UUID: String]
    ) -> [ContactDirectoryEntry] {
        let scoped: [ContactDirectoryEntry]
        if let set {
            let memberSet = Set(set.memberIds)
            scoped = entries.filter { entry in
                guard let residentId = entry.residentId else { return false }
                return memberSet.contains(residentId)
            }
        } else {
            scoped = entries
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return scoped }
        let needle = trimmed.lowercased()
        return scoped.filter { entry in
            let aliasMatch = entry.residentId.flatMap { aliases[$0]?.lowercased().contains(needle) } ?? false
            return entry.displayName.lowercased().contains(needle)
                || (entry.residentId?.uuidString.lowercased().contains(needle) ?? false)
                || entry.notes.lowercased().contains(needle)
                || entry.slurl.lowercased().contains(needle)
                || aliasMatch
        }
    }
}

/// Per-account observable store for local Contact Sets and resident aliases.
@MainActor
@Observable
final class ContactSetsStore {
    static let storageCategory = "contact_sets"
    static let storageFileName = "contact-sets.json"

    /// Ordered Contact Sets; index 0 is highest priority for colour resolution.
    private(set) var sets: [ContactSet] = []

    /// Optional per-resident local alias (pseudonym) keyed by resident UUID.
    private(set) var aliases: [UUID: String] = [:]

    private(set) var activeGridKey: String?
    private(set) var activeAccountName: String?

    @ObservationIgnored private let fileStore: AccountFileStore

    init(
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.fileStore = AccountFileStore(
            category: Self.storageCategory,
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: rootDirectory,
            fileManager: fileManager
        )
    }

    /// Switches the active account scope, loading that account's Contact Sets
    /// and aliases from `AccountFileStore`, or clearing state when signed out.
    func setAccount(gridKey: String?, accountName: String?) {
        let trimmedGrid = gridKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedName = accountName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedName.isEmpty else {
            activeGridKey = nil
            activeAccountName = nil
            sets = []
            aliases = [:]
            return
        }
        let resolvedGrid = trimmedGrid.isEmpty ? "default" : trimmedGrid
        if activeGridKey == resolvedGrid && activeAccountName == trimmedName {
            return
        }
        activeGridKey = resolvedGrid
        activeAccountName = trimmedName
        reload()
    }

    /// Reloads the active account's persisted snapshot from disk.
    func reload() {
        guard let gridKey = activeGridKey, let accountName = activeAccountName else {
            sets = []
            aliases = [:]
            return
        }
        guard let data = fileStore.loadData(
            fileName: Self.storageFileName,
            gridKey: gridKey,
            name: accountName
        ) else {
            sets = []
            aliases = [:]
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snapshot = try? decoder.decode(ContactSetsSnapshot.self, from: data) else {
            sets = []
            aliases = [:]
            return
        }
        sets = snapshot.sets
        var decodedAliases: [UUID: String] = [:]
        for (rawId, rawAlias) in snapshot.aliases {
            let trimmed = rawAlias.trimmingCharacters(in: .whitespacesAndNewlines)
            // Session 1975 (Android storedIdentityUuid):
            // trim, then nil/blank/garbage alias keys
            // identify nobody; partial-zero keys keep.
            let trimmedId = rawId.trimmingCharacters(
                in: .whitespacesAndNewlines)
            if let uuid = UUID(uuidString: trimmedId),
               !ContactSet.isNilUUID(uuid), !trimmed.isEmpty {
                decodedAliases[uuid] = trimmed
            }
        }
        aliases = decodedAliases
    }

    // MARK: - Set CRUD

    func set(id: UUID) -> ContactSet? {
        sets.first { $0.id == id }
    }

    @discardableResult
    func createSet(
        name: String,
        colorHex: UInt32 = ContactSetColorPreset.defaultHex,
        initialMembers: [UUID] = [],
        now: Date = Date()
    ) -> ContactSet? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let created = ContactSet(
            id: UUID(),
            name: trimmed,
            colorHex: colorHex,
            memberIds: initialMembers,
            updatedAt: now
        )
        sets.append(created)
        persist()
        return created
    }

    @discardableResult
    func renameSet(id: UUID, name: String, now: Date = Date()) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = sets.firstIndex(where: { $0.id == id }) else {
            return false
        }
        sets[index].name = trimmed
        sets[index].updatedAt = now
        persist()
        return true
    }

    @discardableResult
    func recolorSet(id: UUID, colorHex: UInt32, now: Date = Date()) -> Bool {
        guard let index = sets.firstIndex(where: { $0.id == id }) else {
            return false
        }
        sets[index].colorHex = colorHex | 0xFF00_0000
        sets[index].updatedAt = now
        persist()
        return true
    }

    @discardableResult
    func deleteSet(id: UUID) -> Bool {
        guard let index = sets.firstIndex(where: { $0.id == id }) else {
            return false
        }
        sets.remove(at: index)
        persist()
        return true
    }

    @discardableResult
    func moveSet(id: UUID, toIndex destination: Int) -> Bool {
        guard let source = sets.firstIndex(where: { $0.id == id }) else {
            return false
        }
        let clamped = min(max(destination, 0), sets.count - 1)
        guard source != clamped else { return true }
        let item = sets.remove(at: source)
        sets.insert(item, at: clamped)
        persist()
        return true
    }

    // MARK: - Membership

    @discardableResult
    func addMember(_ residentId: UUID, toSet setId: UUID, now: Date = Date()) -> Bool {
        // Session 1975: the nil UUID is no member.
        guard !ContactSet.isNilUUID(residentId) else { return false }
        guard let index = sets.firstIndex(where: { $0.id == setId }) else {
            return false
        }
        if !sets[index].memberIds.contains(residentId) {
            sets[index].memberIds.append(residentId)
            sets[index].updatedAt = now
            persist()
        }
        return true
    }

    @discardableResult
    func removeMember(_ residentId: UUID, fromSet setId: UUID, now: Date = Date()) -> Bool {
        guard let index = sets.firstIndex(where: { $0.id == setId }) else {
            return false
        }
        let before = sets[index].memberIds.count
        sets[index].memberIds.removeAll { $0 == residentId }
        if sets[index].memberIds.count != before {
            sets[index].updatedAt = now
            persist()
        }
        return true
    }

    @discardableResult
    func toggleMember(_ residentId: UUID, inSet setId: UUID, now: Date = Date()) -> Bool {
        guard let target = set(id: setId) else { return false }
        if target.contains(residentId) {
            return removeMember(residentId, fromSet: setId, now: now)
        }
        return addMember(residentId, toSet: setId, now: now)
    }

    func isMember(_ residentId: UUID, ofSet setId: UUID) -> Bool {
        set(id: setId)?.contains(residentId) ?? false
    }

    /// All Contact Sets containing `residentId`, in priority order.
    func sets(for residentId: UUID) -> [ContactSet] {
        sets.filter { $0.contains(residentId) }
    }

    /// Highest-priority Contact Set containing `residentId` (first in `sets`).
    func highestPrioritySet(for residentId: UUID) -> ContactSet? {
        sets.first { $0.contains(residentId) }
    }

    /// Resolves the highest-priority Contact Set colour for `residentId`
    /// against `surface`, honouring colourblind and high-contrast settings.
    func resolvedColorRGB(
        for residentId: UUID,
        against surface: LinkpointRGB,
        colourblindPreset: AccessibilityColourblindPreset,
        highContrast: Bool
    ) -> LinkpointRGB? {
        guard let topSet = highestPrioritySet(for: residentId) else {
            return nil
        }
        return ContactSetsPolicy.resolvedColorRGB(
            rawHex: topSet.colorHex,
            against: surface,
            colourblindPreset: colourblindPreset,
            highContrast: highContrast
        )
    }

    // MARK: - Aliases

    func alias(for residentId: UUID) -> String? {
        guard let raw = aliases[residentId] else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func setAlias(_ alias: String?, for residentId: UUID) {
        // Session 1975: no alias for the nil agent;
        // clearing also drops any legacy nil entry.
        if ContactSet.isNilUUID(residentId) {
            aliases.removeValue(forKey: residentId)
            persist()
            return
        }
        let trimmed = alias?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            aliases.removeValue(forKey: residentId)
        } else {
            aliases[residentId] = trimmed
        }
        persist()
    }

    func displayName(
        for residentId: UUID,
        gridName: String,
        hideResidentNames: Bool = false,
        fallback: String = "Resident"
    ) -> String {
        ContactSetsPolicy.displayName(
            gridName: gridName,
            alias: alias(for: residentId),
            hideResidentNames: hideResidentNames,
            fallback: fallback
        )
    }

    func secondaryGridName(
        for residentId: UUID,
        gridName: String,
        hideResidentNames: Bool = false
    ) -> String? {
        ContactSetsPolicy.secondaryGridName(
            gridName: gridName,
            alias: alias(for: residentId),
            hideResidentNames: hideResidentNames
        )
    }

    // MARK: - Persistence

    private func persist() {
        guard let gridKey = activeGridKey, let accountName = activeAccountName else {
            return
        }
        var serializedAliases: [String: String] = [:]
        for (id, value) in aliases where !ContactSet.isNilUUID(id) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                serializedAliases[id.uuidString.lowercased()] = trimmed
            }
        }
        let snapshot = ContactSetsSnapshot(
            version: ContactSetsSnapshot.currentVersion,
            sets: sets,
            aliases: serializedAliases
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }
        fileStore.saveData(
            data,
            fileName: Self.storageFileName,
            gridKey: gridKey,
            name: accountName
        )
    }
}

/// Default teleport offer/request messages (Android 4df79d87
/// social_teleport_default_offer_message /
/// social_teleport_default_request_message, catalog x11
/// s1684). Android prefills its teleport dialogs with the
/// localized default and falls back to it when blanked; iOS
/// has no message dialog yet, so the store seam resolves a
/// nil/blank message to the localized default instead of
/// the old hardcoded English argument defaults. Per-field
/// degradation as in MicRecorderLabels.
struct TeleportDefaultMessageLabels {
    var offer = "Join me"
    var request = "Could you send me a teleport?"

    static let english = TeleportDefaultMessageLabels()

    static func localized(in locale: Locale)
        -> TeleportDefaultMessageLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> TeleportDefaultMessageLabels {
        typealias K = L10n.Shell.Contacts
        return TeleportDefaultMessageLabels(
            offer: plain(
                localized(K.teleportDefaultOfferMessage),
                key: K.teleportDefaultOfferMessage
            ) ?? english.offer,
            request: plain(
                localized(K.teleportDefaultRequestMessage),
                key: K.teleportDefaultRequestMessage
            ) ?? english.request
        )
    }

    func resolvedOffer(message: String?) -> String {
        resolved(message, fallback: offer)
    }

    func resolvedRequest(message: String?) -> String {
        resolved(message, fallback: request)
    }

    private func resolved(
        _ message: String?, fallback: String
    ) -> String {
        guard let message,
              !message.trimmingCharacters(
                  in: .whitespacesAndNewlines
              ).isEmpty
        else { return fallback }
        return message
    }

    private static func plain(
        _ value: String, key: L10nKey
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}
