// XCTest suite for NotecardDraftStore.swift — verifies per-account isolation,
// atomic write & reload, clear on save/discard, corrupt-file resilience, and
// exclusion of embeddedItemsBlock bytes from disk.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class NotecardDraftStoreTests: XCTestCase {
    private var tempRoot: URL?

    override func setUpWithError() throws {
        try super.setUpWithError()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NotecardDraftStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        tempRoot = root
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        tempRoot = nil
        try super.tearDownWithError()
    }

    private func makeStore() throws -> NotecardDraftStore {
        let root = try XCTUnwrap(tempRoot)
        return NotecardDraftStore(rootDirectory: root)
    }

    func testAtomicWriteAndReloadForEditAndCreateModes() throws {
        let store = try makeStore()
        let itemId = UUID()
        let folderId = UUID()
        let editKey = NotecardDraftKey.edit(itemId: itemId)
        let createKey = NotecardDraftKey.create(folderId: folderId)
        let savedDate = Date(timeIntervalSince1970: 1_700_000_000)

        let editDraft = NotecardDraft(
            key: editKey,
            title: "Region Rules",
            bodyText: "Line 1\nLine 2 — café ✨",
            updatedAt: savedDate
        )
        XCTAssertTrue(
            store.save(editDraft, for: editKey, gridKey: "agni", accountName: "Alice Resident")
        )
        XCTAssertTrue(
            store.exists(for: editKey, gridKey: "agni", accountName: "Alice Resident")
        )
        let loadedEdit = store.load(for: editKey, gridKey: "agni", accountName: "Alice Resident")
        XCTAssertEqual(loadedEdit, editDraft)

        let createDraft = NotecardDraft(
            key: createKey,
            title: "My New Note",
            bodyText: "Draft body text",
            updatedAt: savedDate
        )
        XCTAssertTrue(
            store.save(createDraft, for: createKey, gridKey: "agni", accountName: "Alice Resident")
        )
        let loadedCreate = store.load(for: createKey, gridKey: "agni", accountName: "Alice Resident")
        XCTAssertEqual(loadedCreate, createDraft)

        // Overwrite atomically with updated content.
        let updatedDraft = NotecardDraft(
            key: editKey,
            title: "Region Rules",
            bodyText: "Updated body after reconnect",
            updatedAt: Date(timeIntervalSince1970: 1_700_000_500)
        )
        XCTAssertTrue(
            store.save(updatedDraft, for: editKey, gridKey: "agni", accountName: "Alice Resident")
        )
        XCTAssertEqual(
            store.load(for: editKey, gridKey: "agni", accountName: "Alice Resident"),
            updatedDraft
        )
    }

    func testPerAccountIsolationAcrossGridsAndAvatars() throws {
        let store = try makeStore()
        let itemId = UUID()
        let key = NotecardDraftKey.edit(itemId: itemId)
        let aliceAgni = NotecardDraft(key: key, title: "Note", bodyText: "Alice on Agni")
        let bobAgni = NotecardDraft(key: key, title: "Note", bodyText: "Bob on Agni")
        let aliceAditi = NotecardDraft(key: key, title: "Note", bodyText: "Alice on Aditi")

        XCTAssertTrue(store.save(aliceAgni, for: key, gridKey: "agni", accountName: "Alice Resident"))
        XCTAssertTrue(store.save(bobAgni, for: key, gridKey: "agni", accountName: "Bob Resident"))
        XCTAssertTrue(store.save(aliceAditi, for: key, gridKey: "aditi", accountName: "Alice Resident"))

        XCTAssertEqual(
            store.load(for: key, gridKey: "agni", accountName: "Alice Resident")?.bodyText,
            "Alice on Agni"
        )
        XCTAssertEqual(
            store.load(for: key, gridKey: "agni", accountName: "Bob Resident")?.bodyText,
            "Bob on Agni"
        )
        XCTAssertEqual(
            store.load(for: key, gridKey: "aditi", accountName: "Alice Resident")?.bodyText,
            "Alice on Aditi"
        )
        XCTAssertNil(
            store.load(for: key, gridKey: "osgrid", accountName: "Alice Resident")
        )

        // Clearing one account does not affect other accounts.
        XCTAssertTrue(store.clear(for: key, gridKey: "agni", accountName: "Alice Resident"))
        XCTAssertNil(store.load(for: key, gridKey: "agni", accountName: "Alice Resident"))
        XCTAssertEqual(
            store.load(for: key, gridKey: "agni", accountName: "Bob Resident")?.bodyText,
            "Bob on Agni"
        )
        XCTAssertEqual(
            store.load(for: key, gridKey: "aditi", accountName: "Alice Resident")?.bodyText,
            "Alice on Aditi"
        )
    }

    func testClearOnSaveOrDiscardIsIdempotent() throws {
        let store = try makeStore()
        let key = NotecardDraftKey.create(folderId: UUID())
        let draft = NotecardDraft(key: key, title: "Draft", bodyText: "Body")

        // Clearing a non-existent draft succeeds idempotently.
        XCTAssertTrue(store.clear(for: key, gridKey: "agni", accountName: "Alice Resident"))

        XCTAssertTrue(store.save(draft, for: key, gridKey: "agni", accountName: "Alice Resident"))
        XCTAssertTrue(store.exists(for: key, gridKey: "agni", accountName: "Alice Resident"))

        XCTAssertTrue(store.clear(for: key, gridKey: "agni", accountName: "Alice Resident"))
        XCTAssertFalse(store.exists(for: key, gridKey: "agni", accountName: "Alice Resident"))
        XCTAssertNil(store.load(for: key, gridKey: "agni", accountName: "Alice Resident"))
    }

    func testCorruptFileResilience() throws {
        let store = try makeStore()
        let key = NotecardDraftKey.edit(itemId: UUID())
        let url = try XCTUnwrap(
            store.fileURL(for: key, gridKey: "agni", accountName: "Alice Resident")
        )
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        // 1. Malformed JSON.
        try "{not valid json".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertNil(store.load(for: key, gridKey: "agni", accountName: "Alice Resident"))

        // 2. Invalid UTF-8 binary garbage.
        try Data([0xFF, 0xFE, 0x00, 0x80]).write(to: url, options: [.atomic])
        XCTAssertNil(store.load(for: key, gridKey: "agni", accountName: "Alice Resident"))

        // 3. Valid JSON with mismatched targetKey (fail-closed against cross-item bleed).
        let wrongTargetJSON = """
        {"bodyText":"Wrong","targetKey":"edit-00000000-0000-0000-0000-000000000000","title":"Wrong","updatedAt":"2026-01-01T00:00:00Z"}
        """
        try wrongTargetJSON.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertNil(store.load(for: key, gridKey: "agni", accountName: "Alice Resident"))
    }

    func testEmbeddedItemsBlockIsNeverPersistedToDisk() throws {
        XCTAssertFalse(NotecardEmbeddedItemsPolicy.blockPersistedToDisk)
        let store = try makeStore()

        let itemId = UUID()
        let key = NotecardDraftKey.edit(itemId: itemId)
        let draft = NotecardDraft(
            key: key,
            title: "Guide with Embedded Landmark",
            bodyText: "Visit our welcome area."
        )
        XCTAssertTrue(store.save(draft, for: key, gridKey: "agni", accountName: "Alice Resident"))

        let url = try XCTUnwrap(
            store.fileURL(for: key, gridKey: "agni", accountName: "Alice Resident")
        )
        let rawDiskContents = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(rawDiskContents.contains("LLEmbeddedItems"))
        XCTAssertFalse(rawDiskContents.contains("embeddedItemsBlock"))

        let jsonObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(rawDiskContents.utf8)) as? [String: Any]
        )
        XCTAssertEqual(
            Set(jsonObject.keys),
            Set(["targetKey", "title", "bodyText", "updatedAt"])
        )
    }

    func testMeaningfulChangesDetection() {
        let createKey = NotecardDraftKey.create(folderId: UUID())
        let emptyCreate = NotecardDraft(key: createKey, title: "New Notecard", bodyText: "   ")
        XCTAssertFalse(
            emptyCreate.hasMeaningfulChanges(
                isCreate: true,
                defaultTitle: "New Notecard",
                initialBody: ""
            )
        )
        let renamedCreate = NotecardDraft(key: createKey, title: "Custom Title", bodyText: "")
        XCTAssertTrue(
            renamedCreate.hasMeaningfulChanges(
                isCreate: true,
                defaultTitle: "New Notecard",
                initialBody: ""
            )
        )

        let editKey = NotecardDraftKey.edit(itemId: UUID())
        let unchangedEdit = NotecardDraft(key: editKey, title: "Card", bodyText: "Original")
        XCTAssertFalse(
            unchangedEdit.hasMeaningfulChanges(
                isCreate: false,
                defaultTitle: "Card",
                initialBody: "Original"
            )
        )
        let modifiedEdit = NotecardDraft(key: editKey, title: "Card", bodyText: "Modified")
        XCTAssertTrue(
            modifiedEdit.hasMeaningfulChanges(
                isCreate: false,
                defaultTitle: "Card",
                initialBody: "Original"
            )
        )
    }
}
