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

        // Reload in a fresh store instance to verify persistence.
        let reloaded = LocalContactsStore(defaults: defaults)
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
        XCTAssertEqual(afterDelete.contacts.map(\.id), [zoe.id])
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
            flags: (1 << 0) | (1 << 1) | (1 << 15),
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
