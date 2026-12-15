// LocalContactsStore.swift — On-device resident contacts store for
// `ContactsView` (`MoreScreen.contacts`), persisting names, optional
// resident UUIDs, notes, and SLurl links locally in UserDefaults.

import Foundation
import Observation

/// One locally saved resident contact entry.
struct LocalContact: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name: String
    var residentUUID: String
    var notes: String
    var slurl: String
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        residentUUID: String = "",
        notes: String = "",
        slurl: String = "",
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.residentUUID = residentUUID
        self.notes = notes
        self.slurl = slurl
        self.updatedAt = updatedAt
    }

    var parsedResidentUUID: UUID? {
        let trimmed = residentUUID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return UUID(uuidString: trimmed)
    }

    var validSlurlURL: URL? {
        let trimmed = slurl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else {
            return nil
        }
        guard scheme == "secondlife" || scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }
}

/// On-device store for resident contacts with CRUD, alphabetical sorting,
/// and case-insensitive search.
@MainActor
@Observable
final class LocalContactsStore {
    static let storageKey = "linkpoint.local_contacts.v1"

    private(set) var contacts: [LocalContact] = []

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String

    init(defaults: UserDefaults = .standard, key: String = LocalContactsStore.storageKey) {
        self.defaults = defaults
        self.key = key
        reload()
    }

    func reload() {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([LocalContact].self, from: data) else {
            contacts = []
            return
        }
        contacts = Self.sorted(decoded)
    }

    @discardableResult
    func add(
        name: String,
        residentUUID: String = "",
        notes: String = "",
        slurl: String = "",
        now: Date = Date()
    ) -> LocalContact? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }
        let entry = LocalContact(
            id: UUID(),
            name: trimmedName,
            residentUUID: residentUUID.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            slurl: slurl.trimmingCharacters(in: .whitespacesAndNewlines),
            updatedAt: now
        )
        contacts = Self.sorted(contacts + [entry])
        persist()
        return entry
    }

    @discardableResult
    func update(_ contact: LocalContact, now: Date = Date()) -> Bool {
        let trimmedName = contact.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              let index = contacts.firstIndex(where: { $0.id == contact.id }) else {
            return false
        }
        var updated = contact
        updated.name = trimmedName
        updated.residentUUID = contact.residentUUID.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.notes = contact.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.slurl = contact.slurl.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.updatedAt = now
        contacts[index] = updated
        contacts = Self.sorted(contacts)
        persist()
        return true
    }

    func delete(id: UUID) {
        contacts.removeAll { $0.id == id }
        persist()
    }

    func delete(ids: [UUID]) {
        let idSet = Set(ids)
        contacts.removeAll { idSet.contains($0.id) }
        persist()
    }

    func filtered(query: String) -> [LocalContact] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return contacts }
        let needle = trimmed.lowercased()
        return contacts.filter { contact in
            contact.name.lowercased().contains(needle)
                || contact.residentUUID.lowercased().contains(needle)
                || contact.notes.lowercased().contains(needle)
                || contact.slurl.lowercased().contains(needle)
        }
    }

    private func persist() {
        guard let encoded = try? JSONEncoder().encode(contacts) else { return }
        defaults.set(encoded, forKey: key)
    }

    private static func sorted(_ list: [LocalContact]) -> [LocalContact] {
        list.sorted { lhs, rhs in
            let order = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if order != .orderedSame {
                return order == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

/// Unified contact row combining live Second Life friend presence with
/// optional on-device notes and SLurl bookmarks from `LocalContactsStore`.
struct ContactDirectoryEntry: Identifiable, Equatable {
    let id: String
    let displayName: String
    let residentId: UUID?
    let isFriend: Bool
    let isOnline: Bool
    let localContact: LocalContact?

    var notes: String { localContact?.notes ?? "" }
    var slurl: String { localContact?.slurl ?? "" }
    var validSlurlURL: URL? { localContact?.validSlurlURL }
}

/// Pure-Swift merger and filter for `ContactsView`, unifying synced grid
/// friends with local contacts without modifying `UserDefaults` storage.
enum ContactsDirectoryMerger {
    static func merge(
        friends: [FriendRow],
        localContacts: [LocalContact],
        query: String = ""
    ) -> [ContactDirectoryEntry] {
        var remainingLocals = localContacts
        var merged: [ContactDirectoryEntry] = []

        for friend in friends {
            let localIndex = remainingLocals.firstIndex { local in
                if let parsed = local.parsedResidentUUID {
                    return parsed == friend.id
                }
                return local.name.caseInsensitiveCompare(friend.name) == .orderedSame
            }
            let matchedLocal: LocalContact? = localIndex.map { remainingLocals.remove(at: $0) }
            let resolvedName = friend.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (matchedLocal?.name ?? friend.id.uuidString)
                : friend.name
            merged.append(ContactDirectoryEntry(
                id: "friend-\(friend.id.uuidString.lowercased())",
                displayName: resolvedName,
                residentId: friend.id,
                isFriend: true,
                isOnline: friend.online,
                localContact: matchedLocal
            ))
        }

        for local in remainingLocals {
            merged.append(ContactDirectoryEntry(
                id: "local-\(local.id.uuidString.lowercased())",
                displayName: local.name,
                residentId: local.parsedResidentUUID,
                isFriend: false,
                isOnline: false,
                localContact: local
            ))
        }

        let sorted = merged.sorted { lhs, rhs in
            if lhs.isFriend != rhs.isFriend {
                return lhs.isFriend && !rhs.isFriend
            }
            if lhs.isFriend && lhs.isOnline != rhs.isOnline {
                return lhs.isOnline && !rhs.isOnline
            }
            let nameOrder = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.id < rhs.id
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sorted }
        let needle = trimmed.lowercased()
        return sorted.filter { entry in
            entry.displayName.lowercased().contains(needle)
                || (entry.residentId?.uuidString.lowercased().contains(needle) ?? false)
                || entry.notes.lowercased().contains(needle)
                || entry.slurl.lowercased().contains(needle)
        }
    }
}
