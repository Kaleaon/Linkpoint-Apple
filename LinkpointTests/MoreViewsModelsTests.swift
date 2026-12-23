// MoreViewsModelsTests.swift — Unit tests for standalone calendar invite
// export (`CalendarEventDraft` / `GroupIcs`), local contacts CRUD
// (`LocalContactsStore`), and live parcel snapshot / gating integration
// (`ParcelSnapshot` / `ParcelAdminGatingPolicy`).

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class MoreViewsModelsTests: XCTestCase {
    // MARK: - CalendarEventDraft & GroupIcs invite export

    func testCalendarEventDraftBuildsValidRfc5545Invite() {
        let start = Date(timeIntervalSince1970: 1_765_555_200) // 2025-12-12T16:00:00Z
        let stamp = Date(timeIntervalSince1970: 1_765_551_600)
        let draft = CalendarEventDraft(
            uid: "event-123@linkpoint",
            title: "Live Jazz Night, Rooftop; VIP",
            startDate: start,
            durationMinutes: 90,
            useSltTimeZone: true,
            location: "secondlife://Sand%20Box/128/128/30",
            notes: "Doors open early\nBring friends",
            reminderMinutes: 15
        )

        XCTAssertTrue(draft.canExport)
        XCTAssertEqual(draft.effectiveTimeZone, GroupIcs.sltTimeZone)
        XCTAssertEqual(draft.suggestedFileName, "Live-Jazz-Night-Rooftop-VIP.ics")

        let ics = draft.buildIcs(now: stamp)
        XCTAssertNotNil(ics)
        let text = ics ?? ""
        XCTAssertTrue(text.contains("BEGIN:VCALENDAR\r\n"))
        XCTAssertTrue(text.contains("VERSION:2.0\r\n"))
        XCTAssertTrue(text.contains("UID:event-123@linkpoint\r\n"))
        XCTAssertTrue(text.contains("SUMMARY:Live Jazz Night\\, Rooftop\\; VIP\r\n"))
        XCTAssertTrue(text.contains("LOCATION:secondlife://Sand%20Box/128/128/30\r\n"))
        XCTAssertTrue(text.contains("DESCRIPTION:Doors open early\\nBring friends\r\n"))
        XCTAssertTrue(text.contains("TRIGGER:-PT15M\r\n"))
        XCTAssertTrue(text.hasSuffix("END:VCALENDAR\r\n"))
    }

    func testCalendarEventDraftRejectsBlankTitleAndClampsDuration() {
        let start = Date(timeIntervalSince1970: 1_765_555_200)
        let blank = CalendarEventDraft(title: "   ", startDate: start, durationMinutes: 5)
        XCTAssertFalse(blank.canExport)
        XCTAssertNil(blank.buildIcs(now: start))
        XCTAssertEqual(blank.clampedDurationMinutes, 15)
        XCTAssertEqual(blank.endDate, start.addingTimeInterval(15 * 60))
    }

    #if canImport(CoreTransferable) && canImport(UniformTypeIdentifiers)
        func testCalendarEventIcsTransferableWritesTemporaryFile() throws {
            let start = Date(timeIntervalSince1970: 1_765_555_200)
            let draft = CalendarEventDraft(
                uid: "export-test@linkpoint",
                title: "Grid Town Hall",
                startDate: start,
                durationMinutes: 60,
                location: "secondlife://Welcome%20Hub/128/128/25",
                reminderMinutes: nil
            )
            let transferable = CalendarEventIcsTransferable(draft: draft)
            XCTAssertTrue(transferable.canExport)

            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("linkpoint-ics-test-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let fileURL = try transferable.writeTemporaryIcsFile(now: start, directory: tempDir)
            XCTAssertEqual(fileURL.lastPathComponent, "Grid-Town-Hall.ics")
            let contents = try String(contentsOf: fileURL, encoding: .utf8)
            XCTAssertTrue(contents.contains("SUMMARY:Grid Town Hall\r\n"))
            XCTAssertFalse(contents.contains("BEGIN:VALARM"))
        }
    #endif

    // MARK: - LocalContactsStore CRUD & Search

    @MainActor
    func testLocalContactsStoreCrudPersistenceAndSearch() {
        let suiteName = "linkpoint.tests.contacts.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = LocalContactsStore(defaults: defaults)
        store.bindAccount(gridKey: "secondlife", name: "Alice Tester")
        XCTAssertTrue(store.contacts.isEmpty)

        // Reject blank names.
        XCTAssertNil(store.add(name: "   "))
        XCTAssertTrue(store.contacts.isEmpty)

        // Create two contacts and verify alphabetical sort + persistence.
        let zoeUUID = UUID().uuidString
        guard let zoe = store.add(
            name: "Zoe Builder",
            residentUUID: zoeUUID,
            notes: "Mesh architect",
            slurl: "secondlife://Sandbox/64/64/25"
        ) else {
            return XCTFail("Expected Zoe contact to be created")
        }
        guard let alex = store.add(
            name: "Alex DJ",
            notes: "Friday rooftop set",
            slurl: "https://maps.secondlife.com/secondlife/Sandbox/128/128/30"
        ) else {
            return XCTFail("Expected Alex contact to be created")
        }

        XCTAssertEqual(store.contacts.map(\.name), ["Alex DJ", "Zoe Builder"])
        XCTAssertEqual(zoe.parsedResidentUUID?.uuidString, zoeUUID)
        XCTAssertNotNil(zoe.validSlurlURL)
        XCTAssertNotNil(alex.validSlurlURL)

        // Reload in a fresh store instance bound to the same account.
        let reloaded = LocalContactsStore(defaults: defaults)
        reloaded.bindAccount(gridKey: "secondlife", name: "Alice Tester")
        XCTAssertEqual(reloaded.contacts.count, 2)
        XCTAssertEqual(reloaded.filtered(query: "rooftop").map(\.id), [alex.id])
        XCTAssertEqual(reloaded.filtered(query: zoeUUID.prefix(8).lowercased()).map(\.id), [zoe.id])

        // Update contact and verify re-sort + persistence.
        var editedZoe = zoe
        editedZoe.name = "Aiden Builder"
        editedZoe.notes = "Updated studio note"
        XCTAssertTrue(reloaded.update(editedZoe))
        XCTAssertEqual(reloaded.contacts.map(\.name), ["Aiden Builder", "Alex DJ"])

        // Delete contact and verify removal persists.
        reloaded.delete(id: alex.id)
        let afterDelete = LocalContactsStore(defaults: defaults)
        afterDelete.bindAccount(gridKey: "secondlife", name: "Alice Tester")
        XCTAssertEqual(afterDelete.contacts.map(\.id), [zoe.id])
    }

    @MainActor
    func testLocalContactsStoreIsolatesAccountsAcrossAvatarsAndGrids() {
        let suiteName = "linkpoint.tests.contacts.isolation.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = LocalContactsStore(defaults: defaults)

        store.bindAccount(gridKey: "agni", name: "Alice Resident")
        guard let aliceContact = store.add(name: "Alice Friend", notes: "Agni note") else {
            return XCTFail("Expected contact for Alice on Agni")
        }

        // Switching to a different avatar on the same grid must not leak Alice's contacts.
        store.bindAccount(gridKey: "agni", name: "Bob Resident")
        XCTAssertTrue(store.contacts.isEmpty)
        guard let bobContact = store.add(name: "Bob Friend", notes: "Bob note") else {
            return XCTFail("Expected contact for Bob on Agni")
        }

        // Switching to the same avatar name on a different grid must also be isolated.
        store.bindAccount(gridKey: "aditi", name: "Alice Resident")
        XCTAssertTrue(store.contacts.isEmpty)
        guard let aditiContact = store.add(name: "Aditi Friend", notes: "Beta grid") else {
            return XCTFail("Expected contact for Alice on Aditi")
        }

        // Verify each account wrote to its own AccountUserDefaults key.
        let agniAliceKey = LocalContactsStore.storageKey(gridKey: "agni", name: "Alice Resident")
        XCTAssertEqual(
            agniAliceKey,
            AccountUserDefaults.key(domain: LocalContactsStore.storageDomain, gridKey: "agni", name: "Alice Resident")
        )
        XCTAssertNotNil(defaults.data(forKey: agniAliceKey))
        XCTAssertNotNil(defaults.data(forKey: LocalContactsStore.storageKey(gridKey: "agni", name: "Bob Resident")))
        XCTAssertNotNil(defaults.data(forKey: LocalContactsStore.storageKey(gridKey: "aditi", name: "Alice Resident")))
        XCTAssertNil(defaults.data(forKey: LocalContactsStore.legacyStorageKey))

        // Switching back restores each account's own contacts intact.
        store.bindAccount(gridKey: "agni", name: "Alice Resident")
        XCTAssertEqual(store.contacts.map(\.id), [aliceContact.id])

        store.bindAccount(gridKey: "agni", name: "Bob Resident")
        XCTAssertEqual(store.contacts.map(\.id), [bobContact.id])

        store.bindAccount(gridKey: "aditi", name: "Alice Resident")
        XCTAssertEqual(store.contacts.map(\.id), [aditiContact.id])
    }

    @MainActor
    func testLocalContactsStoreLogoutResetAndUnboundWriteRejection() {
        let suiteName = "linkpoint.tests.contacts.unbound.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = LocalContactsStore(defaults: defaults)
        XCTAssertTrue(store.contacts.isEmpty)

        // Unbound store ignores all mutations and does not persist anything.
        XCTAssertNil(store.add(name: "Orphan Contact", notes: "Should not save"))
        let dummy = LocalContact(name: "Dummy")
        XCTAssertFalse(store.update(dummy))
        store.delete(id: dummy.id)
        store.delete(ids: [dummy.id])
        XCTAssertTrue(store.contacts.isEmpty)
        XCTAssertNil(defaults.data(forKey: LocalContactsStore.legacyStorageKey))

        // Bind an account, save a contact, then log out.
        store.bindAccount(gridKey: "agni", name: "Alice Resident")
        guard let saved = store.add(name: "Saved Friend") else {
            return XCTFail("Expected contact to be saved while bound")
        }
        XCTAssertEqual(store.contacts.map(\.id), [saved.id])

        store.resetForLogout()
        XCTAssertTrue(store.contacts.isEmpty)

        // Mutations while logged out must be ignored and must not alter persisted data.
        XCTAssertNil(store.add(name: "Post Logout Contact"))
        XCTAssertFalse(store.update(saved))
        store.delete(id: saved.id)
        store.delete(ids: [saved.id])
        XCTAssertTrue(store.contacts.isEmpty)

        // Re-binding restores the persisted contact unchanged.
        store.bindAccount(gridKey: "agni", name: "Alice Resident")
        XCTAssertEqual(store.contacts.map(\.id), [saved.id])
    }

    @MainActor
    func testLocalContactsStoreMigratesLegacyKeyOnceToFirstBoundAccount() throws {
        let suiteName = "linkpoint.tests.contacts.migration.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let legacyContact = LocalContact(
            name: "Legacy Friend",
            notes: "Migrated from global key",
            slurl: "secondlife://Ahern/128/128/24"
        )
        let encoded = try JSONEncoder().encode([legacyContact])
        defaults.set(encoded, forKey: LocalContactsStore.legacyStorageKey)

        let store = LocalContactsStore(defaults: defaults)
        XCTAssertTrue(store.contacts.isEmpty)

        // First bound account inherits legacy contacts and removes the legacy key.
        store.bindAccount(gridKey: "agni", name: "First Resident")
        XCTAssertEqual(store.contacts.map(\.id), [legacyContact.id])
        XCTAssertNil(defaults.data(forKey: LocalContactsStore.legacyStorageKey))
        XCTAssertNotNil(defaults.data(forKey: LocalContactsStore.storageKey(gridKey: "agni", name: "First Resident")))

        // Subsequent accounts do not inherit the migrated legacy contacts.
        store.bindAccount(gridKey: "agni", name: "Second Resident")
        XCTAssertTrue(store.contacts.isEmpty)
        XCTAssertNil(defaults.data(forKey: LocalContactsStore.storageKey(gridKey: "agni", name: "Second Resident")))

        // Existing scoped contacts are not overwritten if a legacy key reappears.
        let secondLegacy = LocalContact(name: "Unexpected Legacy")
        defaults.set(try JSONEncoder().encode([secondLegacy]), forKey: LocalContactsStore.legacyStorageKey)
        store.bindAccount(gridKey: "agni", name: "First Resident")
        XCTAssertEqual(store.contacts.map(\.id), [legacyContact.id])
    }

    @MainActor
    func testSocialChatStoreBindsAndResetsLocalContactsStoreAcrossSessions() {
        let suiteName = "linkpoint.tests.social.contacts.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let social = SocialChatStore(chatLogStore: nil, muteDefaults: defaults)
        XCTAssertTrue(social.localContactsStore.contacts.isEmpty)
        XCTAssertNil(social.localContactsStore.add(name: "Signed Out Contact"))

        social.bindSession(gridKey: "agni", name: "Alice Resident")
        guard let aliceContact = social.localContactsStore.add(name: "Alice Contact") else {
            return XCTFail("Expected contact to be added during Alice session")
        }
        XCTAssertEqual(social.localContactsStore.contacts.map(\.id), [aliceContact.id])

        social.resetForLogout()
        XCTAssertTrue(social.localContactsStore.contacts.isEmpty)
        XCTAssertNil(social.localContactsStore.add(name: "After Logout"))

        social.bindSession(gridKey: "agni", name: "Bob Resident")
        XCTAssertTrue(social.localContactsStore.contacts.isEmpty)

        social.bindSession(gridKey: "agni", name: "Alice Resident")
        XCTAssertEqual(social.localContactsStore.contacts.map(\.id), [aliceContact.id])
    }

    // MARK: - ParcelSnapshot & ParcelAdminGatingPolicy

    func testParcelSnapshotProjectsToParcelAdminGatingAndDecodesFlags() {
        let ownerId = UUID()
        let snapshot = ParcelSnapshot(
            localId: 42,
            name: "Harbor Plaza",
            descriptionText: "Public dock",
            ownerId: ownerId,
            isGroupOwned: false,
            area: 1024,
            flags: ParcelFlags.allowFly | ParcelFlags.allowOtherScripts | ParcelFlags.allowVoiceChat,
            musicUrl: "https://stream.example/radio",
            maxPrims: 351,
            totalPrims: 120
        )

        XCTAssertEqual(snapshot.displayName, "Harbor Plaza")
        XCTAssertEqual(snapshot.adminParcel.localId, 42)
        XCTAssertEqual(snapshot.adminParcel.ownerId, ownerId)
        XCTAssertEqual(snapshot.flagLabels, ["Allow Fly", "Allow Scripts", "Allow Voice"])

        XCTAssertEqual(
            ParcelAdminGatingPolicy.authority(
                parcel: snapshot.adminParcel,
                selfId: ownerId,
                groups: []
            ),
            .owner
        )

        let readOnlyState = ParcelAdminGatingPolicy.controlState(canManage: false, saving: false)
        XCTAssertTrue(readOnlyState.bannerVisible)
        XCTAssertTrue(readOnlyState.fieldsReadOnly)
        XCTAssertFalse(readOnlyState.saveEnabled)
        XCTAssertFalse(readOnlyState.accessControlsEnabled)
        XCTAssertFalse(readOnlyState.returnEnabled)
    }
}

final class ContactsDeleteLabelsTests: XCTestCase {
    func testEnglishLabelNamesTheContact() {
        XCTAssertEqual(
            ContactsDeleteLabels.english.label(
                name: "Alice Resident"
            ),
            "Delete contact Alice Resident"
        )
    }

    func testResolveUsesLocalizedTemplate() {
        let labels = ContactsDeleteLabels.resolve { _ in
            "Kontakt {name} löschen"
        }
        XCTAssertEqual(
            labels.label(name: "Alice"),
            "Kontakt Alice löschen"
        )
    }

    func testResolveDegradesToEnglish() {
        for bad in ["", "  ",
                    "shell.contacts.delete_contact_name_a11y",
                    "social_contacts_delete_cd",
                    "Delete contact",
                    "Delete %1$s {name}"] {
            let labels = ContactsDeleteLabels.resolve {
                _ in bad
            }
            XCTAssertEqual(
                labels, ContactsDeleteLabels.english,
                "bad value: \(bad)"
            )
        }
    }

    func testDeleteButtonScopeMatchesSwipeDelete() {
        XCTAssertTrue(ContactsDeleteLabels
            .showsDeleteButton(
                isFriend: false, hasLocalContact: true
            ))
        XCTAssertFalse(ContactsDeleteLabels
            .showsDeleteButton(
                isFriend: true, hasLocalContact: true
            ))
        XCTAssertFalse(ContactsDeleteLabels
            .showsDeleteButton(
                isFriend: false, hasLocalContact: false
            ))
        XCTAssertFalse(ContactsDeleteLabels
            .showsDeleteButton(
                isFriend: true, hasLocalContact: false
            ))
    }
}
