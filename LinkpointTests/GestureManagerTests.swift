// Linkpoint for iOS — Unit tests for GestureManagerModel (v2 codec, filtering,
// save permissions), InventoryCapabilityUploadClient.updateGestureAgentInventory,
// and CommerceInventoryStore gesture creation, editing, fetching, and triggers.

import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class GestureMockHTTPTransport: CapabilityHTTPTransport, @unchecked Sendable {
    struct RecordedRequest {
        let method: String
        let url: String
        let contentType: String?
        let body: Data
    }

    private let lock = NSLock()
    private var recorded: [RecordedRequest] = []
    private let handler: (URLRequest, Int) throws -> (Data, Int)

    init(handler: @escaping (URLRequest, Int) throws -> (Data, Int)) {
        self.handler = handler
    }

    var requests: [RecordedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let entry = RecordedRequest(
            method: request.httpMethod ?? "GET",
            url: request.url?.absoluteString ?? "",
            contentType: request.value(forHTTPHeaderField: "Content-Type"),
            body: request.httpBody ?? Data()
        )
        let callIndex: Int
        lock.lock()
        callIndex = recorded.count
        recorded.append(entry)
        lock.unlock()

        let (data, status) = try handler(request, callIndex)
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://sim.example.com")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        return (data, response)
    }
}

final class GestureManagerTests: XCTestCase {
    // MARK: - Second Life Gesture v2 Codec

    func testGestureAssetCodecRoundTripsAllFourStepTypes() throws {
        let animId = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!
        let soundId = UUID(uuidString: "66666666-7777-4888-9999-aaaaaaaaaaaa")!
        let original = GestureAssetDocument(
            version: 2,
            key: 0,
            mask: 0,
            trigger: "/wave",
            replaceText: "waves warmly!",
            steps: [
                GestureStep(kind: .animation(name: "Wave Hello", assetId: animId, isStop: false)),
                GestureStep(kind: .sound(name: "Chime", assetId: soundId, flags: 0)),
                GestureStep(kind: .chat(text: "/me waves at everyone!", flags: 0)),
                GestureStep(kind: .wait(seconds: 1.5, waitForAnimations: true)),
                GestureStep(kind: .animation(name: "Wave Hello", assetId: animId, isStop: true)),
            ]
        )

        let encoded = GestureAssetCodec.encode(original)
        let decoded = try GestureAssetCodec.decode(encoded)

        XCTAssertEqual(decoded.version, 2)
        XCTAssertEqual(decoded.key, 0)
        XCTAssertEqual(decoded.mask, 0)
        XCTAssertEqual(decoded.trigger, "/wave")
        XCTAssertEqual(decoded.replaceText, "waves warmly!")
        XCTAssertEqual(decoded.steps.count, 5)
        XCTAssertEqual(decoded.steps.map(\.kind), original.steps.map(\.kind))
    }

    func testGestureAssetCodecSanitizesNewlinesAndHandlesCrlf() throws {
        let doc = GestureAssetDocument(
            trigger: "/hi\nthere",
            replaceText: "Hello\r\nfriend",
            steps: [GestureStep(kind: .chat(text: "Line 1\nLine 2", flags: 0))]
        )
        let encoded = GestureAssetCodec.encode(doc)
        let crlfData = Data(
            String(decoding: encoded, as: UTF8.self)
                .replacingOccurrences(of: "\n", with: "\r\n")
                .utf8
        )
        let decoded = try GestureAssetCodec.decode(crlfData)

        XCTAssertEqual(decoded.trigger, "/hi there")
        XCTAssertEqual(decoded.replaceText, "Hello friend")
        XCTAssertEqual(decoded.steps.map(\.kind), [.chat(text: "Line 1 Line 2", flags: 0)])
    }

    func testGestureAssetCodecRejectsUnsupportedVersionAndTruncatedSteps() {
        let v1Payload = Data("1\n0\n0\n/wave\n\n0\n".utf8)
        XCTAssertThrowsError(try GestureAssetCodec.decode(v1Payload)) { error in
            XCTAssertEqual(error as? GestureAssetCodecError, .unsupportedVersion(1))
        }

        let truncatedPayload = Data("2\n0\n0\n/wave\n\n1\n2\nHello\n".utf8)
        XCTAssertThrowsError(try GestureAssetCodec.decode(truncatedPayload))
    }

    // MARK: - Search, Active Filter, Reordering, and Permissions

    func testGestureManagerLogicFiltersByNameTriggerReplacementAndActiveState() {
        let g1 = TextModeGesture(
            id: UUID().uuidString,
            name: "Friendly Wave",
            isActive: true,
            trigger: "/wave",
            replaceText: "waves warmly",
            canOwnerModify: true
        )
        let g2 = TextModeGesture(
            id: UUID().uuidString,
            name: "Victory Dance",
            isActive: false,
            trigger: "/dance",
            replaceText: "dances with joy",
            canOwnerModify: false
        )

        XCTAssertEqual(
            GestureManagerLogic.filter([g1, g2], searchQuery: "", filter: .activeOnly),
            [g1]
        )
        XCTAssertEqual(
            GestureManagerLogic.filter([g1, g2], searchQuery: "/DANCE", filter: .all),
            [g2]
        )
        XCTAssertEqual(
            GestureManagerLogic.filter([g1, g2], searchQuery: "warmly", filter: .all),
            [g1]
        )
        XCTAssertEqual(
            GestureManagerLogic.filter([g1, g2], searchQuery: "victory", filter: .activeOnly),
            []
        )
    }

    func testGestureManagerLogicCanSaveRespectsModifyPermissionAndCapabilities() {
        XCTAssertFalse(
            GestureManagerLogic.canSave(
                isCreate: false,
                name: "Locked Gesture",
                canOwnerModify: false,
                isSaving: false,
                isLoading: false,
                hasRequiredCapability: true
            )
        )
        XCTAssertFalse(
            GestureManagerLogic.canSave(
                isCreate: true,
                name: "New Gesture",
                canOwnerModify: true,
                isSaving: false,
                isLoading: false,
                hasRequiredCapability: false
            )
        )
        XCTAssertTrue(
            GestureManagerLogic.canSave(
                isCreate: false,
                name: "Modifiable Gesture",
                canOwnerModify: true,
                isSaving: false,
                isLoading: false,
                hasRequiredCapability: true
            )
        )
    }

    func testGestureManagerLogicMoveStepReordersInPlace() {
        let s1 = GestureStep(kind: .chat(text: "First", flags: 0))
        let s2 = GestureStep(kind: .wait(seconds: 1.0, waitForAnimations: false))
        let s3 = GestureStep(kind: .chat(text: "Second", flags: 0))
        var steps = [s1, s2, s3]

        GestureManagerLogic.moveStep(in: &steps, fromIndex: 2, toIndex: 0)
        XCTAssertEqual(steps, [s3, s1, s2])
    }

    // MARK: - Store Integration: Enriched List, Create, Save, and Fetch

    @MainActor
    func testStoreEnrichesGesturesWithActiveStateTriggersAndModifyPermissions() {
        let gesturesFolderId = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
        let activeId = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
        let lockedId = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!

        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        let folder = InventoryFolderInfo(
            id: gesturesFolderId,
            parentId: nil,
            name: "Gestures",
            typeDefault: 21,
            version: 1
        )
        let activeItem = InventoryItemInfo(
            id: activeId,
            parentId: gesturesFolderId,
            name: "Wave",
            assetType: 21,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permModify
        )
        let lockedItem = InventoryItemInfo(
            id: lockedId,
            parentId: gesturesFolderId,
            name: "Store Cheer",
            assetType: 21,
            description: "",
            assetId: UUID(),
            ownerMask: 0
        )
        store.applyInventorySnapshot(
            InventorySnapshot(
                rootId: gesturesFolderId,
                folders: [gesturesFolderId: folder],
                items: [gesturesFolderId: [activeItem, lockedItem]],
                loaded: [gesturesFolderId]
            )
        )
        store.applyActiveGestureIds([activeId])

        let triggers = [
            LocalChatGestureTrigger(itemId: activeId, trigger: "/wave", replaceWith: "waves!"),
        ]
        let list = store.gestures(triggers: triggers)

        XCTAssertEqual(list.count, 2)
        let locked = list.first { $0.itemId == lockedId }
        let active = list.first { $0.itemId == activeId }

        XCTAssertEqual(active?.isActive, true)
        XCTAssertEqual(active?.trigger, "/wave")
        XCTAssertEqual(active?.replaceText, "waves!")
        XCTAssertEqual(active?.canOwnerModify, true)

        XCTAssertEqual(locked?.isActive, false)
        XCTAssertEqual(locked?.trigger, "")
        XCTAssertEqual(locked?.canOwnerModify, false)
    }

    @MainActor
    func testCreateGestureUploadsV2PayloadViaNewFileAgentInventory() async throws {
        let gesturesFolderId = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
        let createdAssetId = UUID(uuidString: "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")!
        let createdItemId = UUID(uuidString: "bbbbbbbb-cccc-4ddd-8eee-ffffffffffff")!

        let transport = GestureMockHTTPTransport { _, callIndex in
            if callIndex == 0 {
                let step1 = """
                <llsd><map>
                    <key>state</key><string>upload</string>
                    <key>uploader</key><string>https://sim.secondlife.com/cap/gesture-uploader</string>
                    <key>upload_price</key><integer>0</integer>
                </map></llsd>
                """
                return (Data(step1.utf8), 200)
            }
            let step2 = """
            <llsd><map>
                <key>state</key><string>complete</string>
                <key>new_asset</key><uuid>\(createdAssetId.uuidString.lowercased())</uuid>
                <key>new_inventory_item</key><uuid>\(createdItemId.uuidString.lowercased())</uuid>
            </map></llsd>
            """
            return (Data(step2.utf8), 200)
        }

        let store = CommerceInventoryStore(uploadTransport: transport)
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        store.applyCapabilities([
            "NewFileAgentInventory": "https://sim.secondlife.com/cap/new-file",
        ])
        let folder = InventoryFolderInfo(
            id: gesturesFolderId,
            parentId: nil,
            name: "Gestures",
            typeDefault: 21,
            version: 1
        )
        store.applyInventorySnapshot(
            InventorySnapshot(
                rootId: gesturesFolderId,
                folders: [gesturesFolderId: folder],
                items: [gesturesFolderId: []],
                loaded: [gesturesFolderId]
            )
        )

        var activatedId: UUID?
        store.onSetGestureActive = { itemId, active, completion in
            if active { activatedId = itemId }
            completion(nil)
        }

        let doc = GestureAssetDocument(
            trigger: "/hello",
            replaceText: "says hi!",
            steps: [GestureStep(kind: .chat(text: "Hello everyone!", flags: 0))]
        )
        let resultId = try await store.createGesture(name: "Greeting", document: doc, activate: true)

        XCTAssertEqual(resultId, createdItemId)
        XCTAssertEqual(activatedId, createdItemId)
        XCTAssertEqual(transport.requests.count, 2)
        let step1Xml = String(decoding: transport.requests[0].body, as: UTF8.self)
        XCTAssertTrue(step1Xml.contains("<key>asset_type</key><string>gesture</string>"))
        XCTAssertTrue(step1Xml.contains("<key>inventory_type</key><string>gesture</string>"))
        XCTAssertTrue(step1Xml.contains("<key>folder_id</key><uuid>\(gesturesFolderId.uuidString.lowercased())</uuid>"))
        let decodedPayload = try GestureAssetCodec.decode(transport.requests[1].body)
        XCTAssertEqual(decodedPayload.trigger, "/hello")
        XCTAssertEqual(decodedPayload.replaceText, "says hi!")
    }

    @MainActor
    func testSaveGestureEnforcesModifyPermissionAndUploadsViaUpdateGestureAgentInventory() async throws {
        let parentId = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
        let itemId = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
        let newAssetId = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!

        let transport = GestureMockHTTPTransport { _, callIndex in
            if callIndex == 0 {
                let step1 = """
                <llsd><map>
                    <key>state</key><string>upload</string>
                    <key>uploader</key><string>https://sim.secondlife.com/cap/update-gesture-uploader</string>
                </map></llsd>
                """
                return (Data(step1.utf8), 200)
            }
            let step2 = """
            <llsd><map>
                <key>state</key><string>complete</string>
                <key>new_asset</key><uuid>\(newAssetId.uuidString.lowercased())</uuid>
            </map></llsd>
            """
            return (Data(step2.utf8), 200)
        }

        let store = CommerceInventoryStore(uploadTransport: transport)
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        store.applyCapabilities([
            "UpdateGestureAgentInventory": "https://sim.secondlife.com/cap/update-gesture",
        ])

        let readOnlyItem = InventoryItemInfo(
            id: itemId,
            parentId: parentId,
            name: "No-Mod Gesture",
            assetType: 21,
            description: "",
            assetId: UUID(),
            ownerMask: 0
        )
        do {
            try await store.saveGesture(item: readOnlyItem, document: GestureAssetDocument())
            XCTFail("Expected gestureModifyPermissionDenied")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .gestureModifyPermissionDenied)
        }

        var refreshedTriggers = false
        store.onRefreshGestureTriggers = {
            refreshedTriggers = true
        }

        let editableItem = InventoryItemInfo(
            id: itemId,
            parentId: parentId,
            name: "Mod Gesture",
            assetType: 21,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permModify
        )
        let doc = GestureAssetDocument(
            trigger: "/cheer",
            replaceText: "cheers loudly!",
            steps: [GestureStep(kind: .chat(text: "Hooray!", flags: 0))]
        )
        try await store.saveGesture(item: editableItem, document: doc)

        XCTAssertTrue(refreshedTriggers)
        XCTAssertEqual(transport.requests.count, 2)
        let step1Xml = String(decoding: transport.requests[0].body, as: UTF8.self)
        XCTAssertTrue(step1Xml.contains("<key>item_id</key><uuid>\(itemId.uuidString.lowercased())</uuid>"))
        let uploadedDoc = try GestureAssetCodec.decode(transport.requests[1].body)
        XCTAssertEqual(uploadedDoc.trigger, "/cheer")
    }
}
