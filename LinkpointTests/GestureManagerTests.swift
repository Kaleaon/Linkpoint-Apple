// Linkpoint for Apple — Unit tests for LLMultiGesture v2 codec,
// UpdateGestureAgentInventory LLSD upload encoding, Animation/Sound asset
// picker labels, and GestureEditorLogic state/validation rules.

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
    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    private let handler: (URLRequest, Int) throws -> (Data, Int)

    init(handler: @escaping (URLRequest, Int) throws -> (Data, Int)) {
        self.handler = handler
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    private func recordRequest(_ request: URLRequest) -> Int {
        lock.lock()
        defer { lock.unlock() }
        let index = recorded.count
        recorded.append(request)
        return index
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let index = recordRequest(request)

        let (data, status) = try handler(request, index)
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
    // MARK: - LLMultiGesture v2 Codec

    func testRoundTripPreservesHeaderKeyMaskAndAllStepTypes() {
        let animId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let soundId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let original = GestureAsset(
            key: 65,
            mask: 3,
            trigger: "/wave",
            replaceWith: "waves enthusiastically",
            steps: [
                GestureStep(kind: .animation(name: "WaveHello", assetId: animId, stop: false)),
                GestureStep(kind: .sound(name: "Chime", assetId: soundId, flags: 0)),
                GestureStep(kind: .wait(seconds: 1.5, waitForTime: true, waitForAnimations: true)),
                GestureStep(kind: .chat(text: "Hello everyone!", flags: 0)),
                GestureStep(kind: .animation(name: "WaveHello", assetId: animId, stop: true)),
            ]
        )

        let data = GestureAssetCodec.serialize(original)
        let parsed = GestureAssetCodec.parse(data)

        XCTAssertEqual(parsed?.key, original.key)
        XCTAssertEqual(parsed?.mask, original.mask)
        XCTAssertEqual(parsed?.trigger, original.trigger)
        XCTAssertEqual(parsed?.replaceWith, original.replaceWith)
        XCTAssertEqual(parsed?.steps.map(\.kind), original.steps.map(\.kind))
    }

    func testSerializeSanitizesSingleLineFields() {
        let animId = UUID(uuidString: "12345678-1234-1234-1234-123456789abc")!
        let asset = GestureAsset(
            key: 12,
            mask: 4,
            trigger: "/hi\r\nthere",
            replaceWith: "line1\nline2\rline3",
            steps: [
                GestureStep(kind: .animation(name: "Dance\nMove", assetId: animId, stop: false)),
                GestureStep(kind: .chat(text: "Hello\r\nWorld", flags: 0)),
            ]
        )

        let data = GestureAssetCodec.serialize(asset)
        let parsed = GestureAssetCodec.parse(data)

        XCTAssertEqual(parsed?.key, 12)
        XCTAssertEqual(parsed?.mask, 4)
        XCTAssertEqual(parsed?.trigger, "/hi there")
        XCTAssertEqual(parsed?.replaceWith, "line1 line2 line3")
        XCTAssertEqual(parsed?.steps.count, 2)
        XCTAssertEqual(parsed?.steps[0].kind, .animation(name: "Dance Move", assetId: animId, stop: false))
        XCTAssertEqual(parsed?.steps[1].kind, .chat(text: "Hello World", flags: 0))
    }

    func testSerializeCapsStepsAt64AndClampsWaitSeconds() {
        var manySteps: [GestureStep] = (0 ..< 70).map { idx in
            GestureStep(kind: .chat(text: "Step \(idx)", flags: 0))
        }
        manySteps[0] = GestureStep(kind: .wait(seconds: 99.0, waitForTime: true, waitForAnimations: false))
        manySteps[1] = GestureStep(kind: .wait(seconds: -5.0, waitForTime: false, waitForAnimations: true))
        manySteps[2] = GestureStep(kind: .wait(seconds: .nan, waitForTime: true, waitForAnimations: false))
        manySteps[3] = GestureStep(kind: .wait(seconds: 4.0, waitForTime: false, waitForAnimations: false))

        let data = GestureAssetCodec.serialize(GestureAsset(steps: manySteps))
        let parsed = GestureAssetCodec.parse(data)

        XCTAssertEqual(parsed?.steps.count, GestureAssetCodec.maxSteps)
        XCTAssertEqual(parsed?.steps[0].kind, .wait(seconds: 30.0, waitForTime: true, waitForAnimations: false))
        XCTAssertEqual(parsed?.steps[1].kind, .wait(seconds: 0.0, waitForTime: false, waitForAnimations: true))
        XCTAssertEqual(parsed?.steps[2].kind, .wait(seconds: 0.0, waitForTime: true, waitForAnimations: false))
        XCTAssertEqual(parsed?.steps[3].kind, .wait(seconds: 0.0, waitForTime: false, waitForAnimations: false))
    }

    func testParseHandlesLegacyZeroWaitFlagWithPositiveSecondsAndRejectsTruncatedHeader() {
        let payload = "2\n0\n0\n/bow\n\n1\n3\n2.5\n0\n"
        let parsed = GestureAssetCodec.parse(Data(payload.utf8))
        XCTAssertEqual(
            parsed?.steps.map(\.kind),
            [.wait(seconds: 2.5, waitForTime: true, waitForAnimations: false)]
        )

        XCTAssertNil(GestureAssetCodec.parse(Data("2\n0\n0".utf8)))
        XCTAssertNil(GestureAssetCodec.parse(Data("not_a_number\n0\n0\n\n\n0\n".utf8)))
    }

    // MARK: - UpdateGestureAgentInventory LLSD Encoding & Upload

    func testEncodeUpdateGestureAgentInventoryRequestUsesLowercaseItemId() {
        let itemId = UUID(uuidString: "A1B2C3D4-E5F6-4708-9A0B-C1D2E3F40506")!
        let encoded = InventoryUploadLlsdCodec.encodeUpdateGestureAgentInventoryRequest(itemId: itemId)
        let xml = String(data: encoded, encoding: .utf8) ?? ""

        XCTAssertTrue(xml.contains("<key>item_id</key><uuid>a1b2c3d4-e5f6-4708-9a0b-c1d2e3f40506</uuid>"))
        XCTAssertTrue(xml.contains("<llsd><map>"))
    }

    func testUpdateGestureAgentInventoryTwoStepUploadSucceeds() async throws {
        let itemId = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
        let newAssetId = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
        let uploaderUrl = "https://sim.example.com/cap/gesture-upload-step2"
        let gesturePayload = GestureAssetCodec.serialize(
            GestureAsset(trigger: "/cheer", steps: [GestureStep(kind: .chat(text: "Hooray!", flags: 0))])
        )

        let transport = GestureMockHTTPTransport { _, index in
            if index == 0 {
                let step1Xml = """
                <?xml version="1.0" encoding="UTF-8"?>
                <llsd><map>
                <key>state</key><string>upload</string>
                <key>uploader</key><string>\(uploaderUrl)</string>
                </map></llsd>
                """
                return (Data(step1Xml.utf8), 200)
            }
            let step2Xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <llsd><map>
            <key>state</key><string>complete</string>
            <key>new_asset</key><uuid>\(newAssetId.uuidString.lowercased())</uuid>
            </map></llsd>
            """
            return (Data(step2Xml.utf8), 200)
        }

        let client = InventoryCapabilityUploadClient(transport: transport)
        let completion = try await client.updateGestureAgentInventory(
            capUrl: "https://sim.example.com/cap/UpdateGestureAgentInventory",
            itemId: itemId,
            encodedGestureData: gesturePayload
        )

        XCTAssertEqual(completion.assetId, newAssetId)
        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertEqual(transport.requests[0].value(forHTTPHeaderField: "Content-Type"), "application/llsd+xml")
        XCTAssertEqual(transport.requests[1].url?.absoluteString, uploaderUrl)
        XCTAssertEqual(transport.requests[1].httpBody, gesturePayload)
    }

    // MARK: - Asset Picker Labels for Sound (1) and Animation (20)

    func testAssetPickerLabelsCoverSoundAnimationTextureAndMaterial() {
        XCTAssertEqual(InventoryAssetPickerLogic.assetTypeLabel(for: InventoryAssetPickerLogic.assetSound), "Sound")
        XCTAssertEqual(InventoryAssetPickerLogic.assetTypeLabel(for: 1), "Sound")
        XCTAssertEqual(InventoryAssetPickerLogic.assetTypeLabel(for: InventoryAssetPickerLogic.assetAnimation), "Animation")
        XCTAssertEqual(InventoryAssetPickerLogic.assetTypeLabel(for: 20), "Animation")
        XCTAssertEqual(InventoryAssetPickerLogic.assetTypeLabel(for: InventoryAssetPickerLogic.assetTexture), "Texture")
        XCTAssertEqual(InventoryAssetPickerLogic.assetTypeLabel(for: InventoryAssetPickerLogic.assetMaterial), "PBR Material")
    }

    // MARK: - Gesture Editor State, Permissions & Sectioning

    func testDraftStepMutationReorderingAnd64StepCap() {
        var draft = GestureEditorDraft(name: "Greeting")
        XCTAssertTrue(draft.appendStep(.chat(text: "First", flags: 0)))
        XCTAssertTrue(draft.appendStep(.chat(text: "Second", flags: 0)))
        XCTAssertTrue(draft.insertStep(.wait(seconds: 1.0, waitForTime: true, waitForAnimations: false), at: 1))

        XCTAssertEqual(draft.steps.count, 3)
        let secondId = draft.steps[2].id
        XCTAssertTrue(draft.moveStepUp(id: secondId))
        XCTAssertEqual(draft.steps[1].step, .chat(text: "Second", flags: 0))

        XCTAssertTrue(draft.moveStepDown(id: secondId))
        XCTAssertEqual(draft.steps[2].step, .chat(text: "Second", flags: 0))

        XCTAssertNotNil(draft.removeStep(id: secondId))
        XCTAssertEqual(draft.steps.count, 2)

        for idx in 0 ..< 70 {
            draft.appendStep(.chat(text: "Fill \(idx)", flags: 0))
        }
        XCTAssertEqual(draft.steps.count, GestureAssetCodec.maxSteps)
        XCTAssertFalse(draft.canAddStep)
        XCTAssertFalse(draft.appendStep(.chat(text: "Overflow", flags: 0)))
    }

    func testReadOnlyGuardsDistinguishLibraryAndNoModifyPermissions() {
        let userRootId = UUID()
        let userGesturesId = UUID()
        let libraryRootId = UUID()
        let libraryGesturesId = UUID()

        let folders: [UUID: InventoryFolderInfo] = [
            userRootId: InventoryFolderInfo(id: userRootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            userGesturesId: InventoryFolderInfo(id: userGesturesId, parentId: userRootId, name: "Gestures", typeDefault: 21, version: 1),
            libraryRootId: InventoryFolderInfo(id: libraryRootId, parentId: nil, name: "Library", typeDefault: 8, version: 1),
            libraryGesturesId: InventoryFolderInfo(id: libraryGesturesId, parentId: libraryRootId, name: "Gestures", typeDefault: 21, version: 1),
        ]

        let editableItem = InventoryItemInfo(
            id: UUID(),
            parentId: userGesturesId,
            name: "My Wave",
            assetType: 21,
            description: "",
            assetId: UUID(),
            ownerMask: 0x7FFFFFFF
        )
        let noModifyItem = InventoryItemInfo(
            id: UUID(),
            parentId: userGesturesId,
            name: "Purchased Clap",
            assetType: 21,
            description: "",
            assetId: UUID(),
            ownerMask: 0x00008000 // copy only, no modify (0x4000)
        )
        let libraryItem = InventoryItemInfo(
            id: UUID(),
            parentId: libraryGesturesId,
            name: "Default Hey",
            assetType: 21,
            description: "",
            assetId: UUID(),
            ownerMask: 0x7FFFFFFF
        )

        let snapshot = InventorySnapshot(
            rootId: userRootId,
            folders: folders,
            items: [
                userGesturesId: [editableItem, noModifyItem],
                libraryGesturesId: [libraryItem],
            ],
            loaded: [userGesturesId, libraryGesturesId]
        )

        XCTAssertNil(GestureEditorLogic.readOnlyReason(for: editableItem, in: snapshot))
        XCTAssertEqual(GestureEditorLogic.readOnlyReason(for: noModifyItem, in: snapshot), .noModifyPermission)
        XCTAssertEqual(GestureEditorLogic.readOnlyReason(for: libraryItem, in: snapshot), .libraryItem)
        XCTAssertFalse(GestureEditorLogic.canCreateGesture(in: libraryGesturesId, snapshot: snapshot))
        XCTAssertTrue(GestureEditorLogic.canCreateGesture(in: userGesturesId, snapshot: snapshot))
        XCTAssertEqual(GestureEditorLogic.resolveTargetGestureFolderId(in: snapshot), userGesturesId)
    }

    func testDirtyTrackingAndCanSaveValidation() {
        let initial = GestureEditorDraft(name: "Wave", trigger: "/wave", activateOnSave: true)
        var modified = initial
        XCTAssertFalse(GestureEditorLogic.isDirty(draft: modified, initialDraft: initial))
        XCTAssertFalse(
            GestureEditorLogic.canSave(
                draft: modified,
                initialDraft: initial,
                isCreate: false,
                isSaving: false,
                isLoading: false,
                isReadOnly: false
            )
        )

        modified.trigger = "/hello"
        XCTAssertTrue(GestureEditorLogic.isDirty(draft: modified, initialDraft: initial))
        XCTAssertTrue(
            GestureEditorLogic.canSave(
                draft: modified,
                initialDraft: initial,
                isCreate: false,
                isSaving: false,
                isLoading: false,
                isReadOnly: false
            )
        )
        XCTAssertFalse(
            GestureEditorLogic.canSave(
                draft: modified,
                initialDraft: initial,
                isCreate: false,
                isSaving: false,
                isLoading: false,
                isReadOnly: true
            )
        )

        modified.name = "   "
        XCTAssertFalse(
            GestureEditorLogic.canSave(
                draft: modified,
                initialDraft: initial,
                isCreate: true,
                isSaving: false,
                isLoading: false,
                isReadOnly: false
            )
        )
    }

    func testBuildSectionedListProjectsActiveInventoryAndTriggerMetadata() {
        let activeLoadedId = UUID()
        let activeUnloadedId = UUID()
        let inactiveId = UUID()
        let folderId = UUID()

        let items = [
            InventoryItemInfo(id: activeLoadedId, parentId: folderId, name: "Alpha Wave", assetType: 21, description: "", assetId: UUID()),
            InventoryItemInfo(id: inactiveId, parentId: folderId, name: "Beta Clap", assetType: 21, description: "", assetId: UUID()),
        ]
        let triggers = [
            LocalChatGestureTrigger(itemId: activeLoadedId, trigger: "/wave", replaceWith: "waves"),
            LocalChatGestureTrigger(itemId: activeUnloadedId, trigger: "/dance", replaceWith: ""),
        ]

        let sectioned = GestureEditorLogic.buildSectionedList(
            items: items,
            activeGestureIds: [activeLoadedId, activeUnloadedId],
            triggers: triggers
        )

        XCTAssertEqual(sectioned.active.count, 2)
        XCTAssertEqual(sectioned.inventory.count, 2)
        XCTAssertEqual(sectioned.active.first(where: { $0.id == activeLoadedId })?.trigger, "/wave")
        XCTAssertEqual(sectioned.active.first(where: { $0.id == activeLoadedId })?.replaceWith, "waves")
        XCTAssertEqual(sectioned.active.first(where: { $0.id == activeUnloadedId })?.name, "/dance")
        XCTAssertFalse(sectioned.inventory.first(where: { $0.id == inactiveId })?.isActive ?? true)
    }
}
