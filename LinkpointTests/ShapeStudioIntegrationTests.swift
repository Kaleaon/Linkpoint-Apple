// Linkpoint for iOS — Integration tests for ShapeSliderCatalog,
// SsaShapeSyncCoordinator, CommerceInventoryStore shape/rebake flows,
// HoverSyncCoordinator, and RenderingSettingsStore hover gate wiring.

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

private final class StubCapabilityHTTPTransport: CapabilityHTTPTransport, @unchecked Sendable {
    struct RecordedRequest {
        let method: String
        let url: String
        let contentType: String?
        let bodyString: String
    }

    private let lock = NSLock()
    private var recorded: [RecordedRequest] = []
    private let handler: (URLRequest) throws -> (Data, Int)

    init(handler: @escaping (URLRequest) throws -> (Data, Int)) {
        self.handler = handler
    }

    var requests: [RecordedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let bodyString = request.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let entry = RecordedRequest(
            method: request.httpMethod ?? "GET",
            url: request.url?.absoluteString ?? "",
            contentType: request.value(forHTTPHeaderField: "Content-Type"),
            bodyString: bodyString
        )
        lock.lock()
        recorded.append(entry)
        lock.unlock()

        let (data, status) = try handler(request)
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.invalid")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        return (data, response)
    }
}

final class ShapeStudioIntegrationTests: XCTestCase {
    // MARK: - 1. Canonical 83-Slider Catalog

    func testCanonicalSliderCatalogSatisfiesPolicyTableContract() {
        let sliders = ShapeSliderCatalog.canonicalSliders
        XCTAssertEqual(sliders.count, BodyShapeEditorPolicy.editableSliderCountComment)
        XCTAssertGreaterThanOrEqual(sliders.count, BodyShapeEditorPolicy.editableSliderCountFloor)
        XCTAssertTrue(BodyShapeEditorPolicy.tableIsValid(sliders))

        // Every one of the 9 categories has at least one slider.
        for category in BodyShapeEditorPolicy.shapeCategories {
            XCTAssertFalse(
                BodyShapeEditorPolicy.slidersForCategory(category, in: sliders).isEmpty,
                "Category \(category) must not be empty"
            )
        }

        // Pinned wire indices (s1813 audit vs Android
        // shape_params.json @9564936b, avatar_lad.xml
        // group="0" ID-sorted): Height 25, Gender 31,
        // Egg Head 102, Package 209, Hover 248 included.
        XCTAssertTrue(sliders.contains { $0.id == 33 && $0.paramIndex == AppearanceWire148Policy.idxHeight })
        XCTAssertTrue(sliders.contains {
            $0.id == BodyShapeEditorPolicy.eggHeadParamId && $0.paramIndex == BodyShapeEditorPolicy.idxEggHead
        })
        XCTAssertTrue(sliders.contains {
            $0.id == 80 && $0.paramIndex == BodyShapeEditorPolicy.idxMale
        })
        XCTAssertTrue(sliders.contains { $0.id == 879 && $0.paramIndex == 209 })
        XCTAssertTrue(sliders.contains { $0.id == 11001 && $0.paramIndex == 248 })
        // No paramIndex collision with non-shape catalog.
        let shapeIdx = Set(sliders.map(\.paramIndex))
        let nonShapeIdx = Set(
            ShapeSliderCatalog.nonShapeSliders.map { $0.spec.paramIndex }
        )
        XCTAssertTrue(shapeIdx.isDisjoint(with: nonShapeIdx))
    }

    func testSliderCatalogWearableRoundTripPreservesRanges() {
        let sample = """
        LLWearable version 22
        Roundtrip Shape

        permissions 0
        {
            base_mask\t7fffffff
            owner_mask\t7fffffff
        }
        sale_info\t0
        {
            sale_type\tnot
            sale_price\t10
        }
        type 0
        parameters 2
        33 0.7500
        646 -0.5000
        textures 0
        """
        let parsed = SsaWearableAssetCodec.parse(sample)
        XCTAssertNotNil(parsed)
        let bytes = ShapeSliderCatalog.visualParams(from: parsed!)
        XCTAssertEqual(bytes.count, BodyShapeEditorPolicy.standardParamCount)

        let back = ShapeSliderCatalog.wearableParameters(from: bytes)
        XCTAssertEqual(back[33] ?? 0, 0.75, accuracy: 0.01)
        XCTAssertEqual(back[646] ?? 0, -0.50, accuracy: 0.02)
    }

    // MARK: - 2. Ephemeral URLSession Configuration

    @MainActor
    func testCoordinatorsUseEphemeralUrlSessionWithoutCacheOrCookies() {
        let shapeCoordinator = SsaShapeSyncCoordinator()
        let shapeConfig = shapeCoordinator.sessionConfiguration
        XCTAssertNotNil(shapeConfig)
        XCTAssertNil(shapeConfig?.urlCache)
        XCTAssertNil(shapeConfig?.httpCookieStorage)
        XCTAssertEqual(shapeConfig?.requestCachePolicy, .reloadIgnoringLocalCacheData)

        let hoverCoordinator = HoverSyncCoordinator()
        let hoverConfig = hoverCoordinator.sessionConfiguration
        XCTAssertNotNil(hoverConfig)
        XCTAssertNil(hoverConfig?.urlCache)
        XCTAssertNil(hoverConfig?.httpCookieStorage)
        XCTAssertEqual(hoverConfig?.requestCachePolicy, .reloadIgnoringLocalCacheData)
    }

    // MARK: - 3. SSA Shape Fetch, Upload, Bake, and Guards

    @MainActor
    func testEditableShapeInPlaceSaveFetchesPreservesMetadataUploadsAndBakes() async {
        let shapeItemId = UUID()
        let oldAssetId = UUID()
        let newAssetId = UUID()
        let cofFolderId = UUID()
        let bodyPartsFolderId = UUID()
        let agentId = UUID()

        let originalAsset = """
        LLWearable version 22
        Classic Tall

        permissions 0
        {
            base_mask\t7fffffff
            owner_mask\t7fffffff
            creator_id\taaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa
        }
        sale_info\t0
        {
            sale_type\tnot
            sale_price\t25
        }
        type 0
        parameters 2
        33 0.5000
        999 0.7700
        textures 1
        0 11111111-2222-4333-8444-555555555555
        """

        let transport = StubCapabilityHTTPTransport { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("ViewerAsset") {
                return (Data(originalAsset.utf8), 200)
            }
            if url.contains("UpdateAgentInventory") {
                let xml = "<llsd><map><key>uploader</key><string>https://sim.example/upload/step2</string></map></llsd>"
                return (Data(xml.utf8), 200)
            }
            if url.contains("upload/step2") {
                let xml = "<llsd><map><key>new_asset</key><uuid>\(newAssetId.uuidString.lowercased())</uuid></map></llsd>"
                return (Data(xml.utf8), 200)
            }
            if url.contains("UpdateAvatarAppearance") {
                let xml = "<llsd><map><key>success</key><boolean>1</boolean></map></llsd>"
                return (Data(xml.utf8), 200)
            }
            return (Data(), 404)
        }

        let store = CommerceInventoryStore(shapeSyncTransport: transport)
        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: agentId)
        store.applyCapabilities([
            "ViewerAsset": "https://sim.example/cap/ViewerAsset",
            "UpdateAgentInventory": "https://sim.example/cap/UpdateAgentInventory",
            "NewFileAgentInventory": "https://sim.example/cap/NewFileAgentInventory",
            "UpdateAvatarAppearance": "https://sim.example/cap/UpdateAvatarAppearance",
        ])

        let shapeItem = InventoryItemInfo(
            id: shapeItemId,
            parentId: bodyPartsFolderId,
            name: "Classic Tall",
            assetType: 13,
            description: "",
            assetId: oldAssetId,
            invType: 18,
            flags: 0,
            baseMask: 0x7FFF_FFFF,
            ownerMask: 0x7FFF_FFFF
        )
        let snapshot = InventorySnapshot(
            rootId: UUID(),
            folders: [
                cofFolderId: InventoryFolderInfo(id: cofFolderId, parentId: nil, name: "Current Outfit", typeDefault: 46, version: 7),
                bodyPartsFolderId: InventoryFolderInfo(id: bodyPartsFolderId, parentId: nil, name: "Body Parts", typeDefault: 13, version: 1),
            ],
            items: [bodyPartsFolderId: [shapeItem]],
            loaded: [cofFolderId, bodyPartsFolderId]
        )
        store.applyInventorySnapshot(snapshot)
        store.wearablesController.handleInboundAgentWearablesUpdate(
            agentMatch: .selfAgent,
            serial: 1,
            entries: [InboundWearableEntry(slotCode: 0, itemId: shapeItemId, assetId: oldAssetId, name: "Classic Tall")],
            inventory: snapshot
        )

        let fetched = await store.fetchWornShapeAsset(assetId: oldAssetId)
        XCTAssertNotNil(fetched)
        XCTAssertEqual(fetched?.name, "Classic Tall")

        let outcome = await store.saveEditedShape(
            editedParams: [33: 0.85],
            saveAsNew: false,
            existingAsset: fetched,
            existingFetchFailed: false
        )

        XCTAssertEqual(
            outcome.result,
            .success(assetId: newAssetId.uuidString.lowercased(), usedUdpFallback: false)
        )
        XCTAssertEqual(
            store.appearanceSyncState,
            SsaShapeSaveBakePolicy.bakeSucceededState(saveAsNew: false, targetName: "Classic Tall")
        )

        let reqs = transport.requests
        XCTAssertEqual(reqs.count, 4)
        XCTAssertTrue(reqs[0].url.contains("bodypart_id=\(oldAssetId.uuidString.lowercased())"))
        XCTAssertTrue(reqs[1].url.contains("UpdateAgentInventory"))
        XCTAssertTrue(reqs[1].bodyString.contains(shapeItemId.uuidString.lowercased()))
        // Step 2 preserves unedited param 999, permissions, sale_info, and texture 0.
        XCTAssertTrue(reqs[2].bodyString.contains("33 0.85"))
        XCTAssertTrue(reqs[2].bodyString.contains("999 0.77"))
        XCTAssertTrue(reqs[2].bodyString.contains("aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"))
        XCTAssertTrue(reqs[2].bodyString.contains("sale_price\t25"))
        XCTAssertTrue(reqs[2].bodyString.contains("11111111-2222-4333-8444-555555555555"))
        XCTAssertTrue(reqs[3].url.contains("UpdateAvatarAppearance"))
        XCTAssertTrue(reqs[3].bodyString.contains("<key>cof_version</key><integer>7</integer>"))
    }

    @MainActor
    func testFetchFailureRefusesInPlaceOverwrite() async {
        let shapeItemId = UUID()
        let oldAssetId = UUID()
        let bodyPartsFolderId = UUID()

        let transport = StubCapabilityHTTPTransport { _ in
            return (Data(), 500)
        }

        let store = CommerceInventoryStore(shapeSyncTransport: transport)
        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: UUID())
        store.applyCapabilities([
            "ViewerAsset": "https://sim.example/cap/ViewerAsset",
            "UpdateAgentInventory": "https://sim.example/cap/UpdateAgentInventory",
            "UpdateAvatarAppearance": "https://sim.example/cap/UpdateAvatarAppearance",
        ])

        let shapeItem = InventoryItemInfo(
            id: shapeItemId,
            parentId: bodyPartsFolderId,
            name: "Protected Shape",
            assetType: 13,
            description: "",
            assetId: oldAssetId,
            invType: 18,
            flags: 0,
            baseMask: 0x7FFF_FFFF,
            ownerMask: 0x7FFF_FFFF
        )
        let snapshot = InventorySnapshot(
            rootId: UUID(),
            folders: [
                bodyPartsFolderId: InventoryFolderInfo(id: bodyPartsFolderId, parentId: nil, name: "Body Parts", typeDefault: 13, version: 1),
            ],
            items: [bodyPartsFolderId: [shapeItem]],
            loaded: [bodyPartsFolderId]
        )
        store.applyInventorySnapshot(snapshot)
        store.wearablesController.handleInboundAgentWearablesUpdate(
            agentMatch: .selfAgent,
            serial: 1,
            entries: [InboundWearableEntry(slotCode: 0, itemId: shapeItemId, assetId: oldAssetId, name: "Protected Shape")],
            inventory: snapshot
        )

        let fetched = await store.fetchWornShapeAsset(assetId: oldAssetId)
        XCTAssertNil(fetched)

        let outcome = await store.saveEditedShape(
            editedParams: [33: 0.90],
            saveAsNew: false,
            existingAsset: nil,
            existingFetchFailed: true
        )

        XCTAssertEqual(outcome.state, SsaShapeSaveBakePolicy.failure(for: .refuseExistingFetchFailed))
        // Only the failed ViewerAsset GET occurred; zero upload POSTs were sent.
        XCTAssertEqual(transport.requests.count, 1)
    }

    @MainActor
    func testNoModifyShapeDirectsToSaveAsAndCreatesNewWearable() async {
        let oldShapeItemId = UUID()
        let oldAssetId = UUID()
        let newItemId = UUID()
        let newAssetId = UUID()
        let bodyPartsFolderId = UUID()
        let cofFolderId = UUID()

        let transport = StubCapabilityHTTPTransport { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("NewFileAgentInventory") {
                let xml = "<llsd><map><key>uploader</key><string>https://sim.example/upload/newshape</string></map></llsd>"
                return (Data(xml.utf8), 200)
            }
            if url.contains("upload/newshape") {
                let xml = """
                <llsd><map>
                <key>new_inventory_item</key><uuid>\(newItemId.uuidString.lowercased())</uuid>
                <key>new_asset</key><uuid>\(newAssetId.uuidString.lowercased())</uuid>
                </map></llsd>
                """
                return (Data(xml.utf8), 200)
            }
            if url.contains("UpdateAvatarAppearance") {
                let xml = "<llsd><map><key>success</key><boolean>1</boolean></map></llsd>"
                return (Data(xml.utf8), 200)
            }
            return (Data(), 404)
        }

        let store = CommerceInventoryStore(shapeSyncTransport: transport)
        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: UUID())
        // Deliberately omit UpdateAgentInventory to also verify clean degradation.
        store.applyCapabilities([
            "NewFileAgentInventory": "https://sim.example/cap/NewFileAgentInventory",
            "UpdateAvatarAppearance": "https://sim.example/cap/UpdateAvatarAppearance",
        ])

        let noModItem = InventoryItemInfo(
            id: oldShapeItemId,
            parentId: bodyPartsFolderId,
            name: "NoMod Shape",
            assetType: 13,
            description: "",
            assetId: oldAssetId,
            invType: 18,
            flags: 0,
            baseMask: SsaShapeSaveBakePolicy.permCopy,
            ownerMask: SsaShapeSaveBakePolicy.permCopy
        )
        let snapshot = InventorySnapshot(
            rootId: UUID(),
            folders: [
                cofFolderId: InventoryFolderInfo(id: cofFolderId, parentId: nil, name: "Current Outfit", typeDefault: 46, version: 3),
                bodyPartsFolderId: InventoryFolderInfo(id: bodyPartsFolderId, parentId: nil, name: "Body Parts", typeDefault: 13, version: 1),
            ],
            items: [bodyPartsFolderId: [noModItem]],
            loaded: [cofFolderId, bodyPartsFolderId]
        )
        store.applyInventorySnapshot(snapshot)
        store.wearablesController.handleInboundAgentWearablesUpdate(
            agentMatch: .selfAgent,
            serial: 1,
            entries: [InboundWearableEntry(slotCode: 0, itemId: oldShapeItemId, assetId: oldAssetId, name: "NoMod Shape")],
            inventory: snapshot
        )

        XCTAssertFalse(store.canModifyWornShape)

        // In-place save is refused with requiresSaveAsNew == true.
        let refused = await store.saveEditedShape(editedParams: [33: 0.7], saveAsNew: false)
        XCTAssertEqual(refused.state, SsaShapeSaveBakePolicy.failure(for: .refuseNoModify))
        XCTAssertEqual(SsaShapeSaveBakePolicy.bannerAction(for: refused.state), .saveAsNew)

        // Save As uploads via NewFileAgentInventory, updates worn Shape, and bakes.
        let created = await store.saveEditedShape(
            editedParams: [33: 0.7],
            saveAsNew: true,
            newShapeName: "My Editable Copy"
        )
        XCTAssertEqual(
            created.result,
            .success(assetId: newAssetId.uuidString.lowercased(), usedUdpFallback: false)
        )
        XCTAssertEqual(store.wearablesController.wornBySlot[.shape]?.itemId, newItemId)
        XCTAssertEqual(store.wearablesController.wornBySlot[.shape]?.assetId, newAssetId)
        XCTAssertEqual(
            store.appearanceSyncState,
            SsaShapeSaveBakePolicy.bakeSucceededState(saveAsNew: true, targetName: "My Editable Copy")
        )
    }

    @MainActor
    func testManualRebakeHandlesRetryableFailureAndLifecycleReset() async {
        var attempt = 0
        let transport = StubCapabilityHTTPTransport { _ in
            attempt += 1
            if attempt == 1 {
                return (Data(), 503)
            }
            return (Data("<llsd><map><key>success</key><boolean>1</boolean></map></llsd>".utf8), 200)
        }

        let store = CommerceInventoryStore(shapeSyncTransport: transport)
        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: UUID())
        store.applyCapabilities([
            "UpdateAvatarAppearance": "https://sim.example/cap/UpdateAvatarAppearance",
        ])

        let first = await store.requestManualRebake()
        XCTAssertEqual(SsaShapeSaveBakePolicy.bannerAction(for: first), .retry)

        await store.retryLastAppearanceSync()
        XCTAssertEqual(store.appearanceSyncState, .succeeded(message: "Appearance baked on grid"))

        store.cancelAppearanceSyncForLifecycleBoundary()
        XCTAssertEqual(store.appearanceSyncState, .idle)
    }

    // MARK: - 4. HoverSyncGate Debouncing, Immediate Sync, and Lifecycle

    @MainActor
    func testHoverSliderDragsCoalesceIntoSingleAgentPreferencesPost() async throws {
        let transport = StubCapabilityHTTPTransport { _ in
            return (Data(), 200)
        }

        let store = RenderingSettingsStore(
            hoverSyncTransport: transport,
            hoverDebounceNanoseconds: 40_000_000 // 40 ms for fast unit test
        )
        store.bindSession(gridKey: "agni", name: "Test Resident")
        store.applyCapabilities([
            HoverHeightSyncPolicy.agentPreferencesCapName: "https://sim.example/cap/AgentPreferences",
        ])

        // Rapid slider drags update local rendering immediately, but coalesce POSTs.
        store.setQuickPrefsHoverHeight(0.10, syncImmediately: false)
        XCTAssertEqual(store.quickPrefsHoverHeight, 0.10, accuracy: 0.0001)
        store.setQuickPrefsHoverHeight(0.20, syncImmediately: false)
        XCTAssertEqual(store.quickPrefsHoverHeight, 0.20, accuracy: 0.0001)
        store.setQuickPrefsHoverHeight(0.32, syncImmediately: false)
        XCTAssertEqual(store.quickPrefsHoverHeight, 0.32, accuracy: 0.0001)
        XCTAssertEqual(transport.requests.count, 0)

        // Poll for the debounced POST: a fixed sleep flakes on a
        // loaded runner (Appetize 49060401372) and subscripting
        // the empty array then trapped, aborting the suite.
        for _ in 0 ..< 500 where transport.requests.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertEqual(transport.requests.count, 1)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.url, "https://sim.example/cap/AgentPreferences")
        XCTAssertEqual(request.contentType, "application/llsd+xml")
        XCTAssertTrue(request.bodyString.contains("<key>hover_height</key>"))
        XCTAssertTrue(request.bodyString.contains("<real>0.320000</real>"))
    }

    @MainActor
    func testHoverStepperAndResetPostImmediatelyAndCapUnavailableDegradesCleanly() async throws {
        let transport = StubCapabilityHTTPTransport { _ in
            return (Data(), 200)
        }

        let store = RenderingSettingsStore(
            hoverSyncTransport: transport,
            hoverDebounceNanoseconds: 220_000_000
        )
        store.bindSession(gridKey: "agni", name: "Test Resident")

        // Missing AgentPreferences cap degrades cleanly to local-only.
        store.setQuickPrefsHoverHeight(0.15, syncImmediately: true)
        XCTAssertEqual(store.quickPrefsHoverHeight, 0.15, accuracy: 0.0001)
        XCTAssertEqual(store.hoverSyncCoordinator.lastOutcome, .localOnly(.capUnavailable))
        XCTAssertEqual(transport.requests.count, 0)

        // Once cap is available, Reset posts immediately without waiting 220 ms.
        store.applyCapabilities([
            HoverHeightSyncPolicy.agentPreferencesCapName: "https://sim.example/cap/AgentPreferences",
        ])
        store.setQuickPrefsHoverHeight(0.0, syncImmediately: true)
        for _ in 0 ..< 500 where transport.requests.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertEqual(transport.requests.count, 1)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertTrue(request.bodyString.contains("<real>0.000000</real>"))
    }

    @MainActor
    func testHoverDisconnectCancelsDebounceAndKeepsLocalValueWhileLogoutClears() async throws {
        let transport = StubCapabilityHTTPTransport { _ in
            return (Data(), 200)
        }

        let store = RenderingSettingsStore(
            hoverSyncTransport: transport,
            hoverDebounceNanoseconds: 60_000_000
        )
        store.bindSession(gridKey: "agni", name: "Test Resident")
        store.applyCapabilities([
            HoverHeightSyncPolicy.agentPreferencesCapName: "https://sim.example/cap/AgentPreferences",
        ])

        store.setQuickPrefsHoverHeight(-0.25, syncImmediately: false)
        // Background/disconnect before debounce fires cancels the POST and keeps local value.
        store.handleHoverSyncDisconnectOrBackground()

        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(transport.requests.count, 0)
        XCTAssertEqual(store.quickPrefsHoverHeight, -0.25, accuracy: 0.0001)
        XCTAssertEqual(store.hoverSyncCoordinator.gate.localHover, -0.25, accuracy: 0.0001)

        // Full logout tears down and clears local hover to 0.
        store.resetForLogout()
        XCTAssertEqual(store.quickPrefsHoverHeight, 0, accuracy: 0.0001)
        XCTAssertEqual(store.hoverSyncCoordinator.gate.localHover, 0, accuracy: 0.0001)
    }

    // MARK: - 5. SSA Shape Capability Derivation, Preflight & Legacy Failure

    @MainActor
    func testSupportsBodyShapeSaveAndPreflightsReflectSsaCapabilities() {
        let store = CommerceInventoryStore()
        XCTAssertFalse(store.supportsBodyShapeSave)

        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: UUID())
        // Without SSA capabilities, save remains disabled.
        XCTAssertFalse(store.supportsBodyShapeSave)

        // With UpdateAvatarAppearance + UpdateAgentInventory + NewFileAgentInventory, both preflights succeed.
        store.applyCapabilities([
            SsaShapeSaveBakePolicy.ssaCap: "https://sim.example/cap/UpdateAvatarAppearance",
            BodyShapeEditorPolicy.updateAgentInventoryCap: "https://sim.example/cap/UpdateAgentInventory",
            SsaShapeSaveBakePolicy.companionCap: "https://sim.example/cap/NewFileAgentInventory",
        ])
        XCTAssertTrue(store.supportsBodyShapeSave)

        let inPlace = store.evaluateShapeInPlacePreflight(
            rlvaBlocked: false,
            hasWornShape: true,
            canModify: true
        )
        if case .success(_, let usedUdpFallback) = inPlace {
            XCTAssertFalse(usedUdpFallback)
        } else {
            XCTFail("Expected in-place preflight success when SSA capabilities are present")
        }

        let saveAs = store.evaluateShapeSaveAsPreflight(
            rlvaBlocked: false,
            hasBodyPartsFolder: true
        )
        if case .success(_, let usedUdpFallback) = saveAs {
            XCTAssertFalse(usedUdpFallback)
        } else {
            XCTFail("Expected save-as preflight success when SSA capabilities are present")
        }
    }

    @MainActor
    func testSaveShapeFailsExplicitlyWhenUpdateAvatarAppearanceMissing() async {
        let transport = StubCapabilityHTTPTransport { _ in
            return (Data(), 200)
        }
        let coordinator = SsaShapeSyncCoordinator(transport: transport)
        let request = SsaShapeSaveRequest(
            editedParams: [33: 0.8],
            saveAsNew: false,
            newShapeName: nil,
            newShapeDescription: nil,
            existingAsset: nil,
            existingFetchFailed: false,
            wornItemId: UUID(),
            wornItemName: "Legacy Shape",
            wornItemKnown: true,
            wornItemCanModify: true,
            bodyPartsFolderId: UUID(),
            cofVersion: 1,
            ownerId: UUID().uuidString.lowercased(),
            creatorId: UUID().uuidString.lowercased(),
            rlvaBlocked: false
        )

        // Even when supportsLiveWearablePackets is true, missing UpdateAvatarAppearance returns explicit failure.
        let outcome = await coordinator.saveShape(
            request: request,
            connected: true,
            capabilities: [
                BodyShapeEditorPolicy.updateAgentInventoryCap: "https://sim.example/cap/UpdateAgentInventory",
            ],
            supportsLiveWearablePackets: true,
            onLinkNewShapeToCof: { _, _, _, _ in }
        )

        if case .error(let reason) = outcome.result {
            XCTAssertTrue(reason.contains("UpdateAvatarAppearance"))
        } else {
            XCTFail("Expected explicit .error when UpdateAvatarAppearance is missing, got \(outcome.result)")
        }
        if case .failed(_, let requiresSaveAsNew, let retryable) = outcome.state {
            XCTAssertFalse(requiresSaveAsNew)
            XCTAssertFalse(retryable)
        } else {
            XCTFail("Expected .failed sync state when UpdateAvatarAppearance is missing")
        }
        XCTAssertEqual(transport.requests.count, 0)
    }

    @MainActor
    func testLiveShapePreviewPublishesAndClearsOnCancelOrLogout() {
        let store = CommerceInventoryStore()
        XCTAssertNil(store.liveShapePreviewVisualParams)

        var draft = ShapeSliderCatalog.neutralVisualParams()
        draft[AppearanceWire148Policy.idxHeight] = 240
        store.updateLiveShapePreview(visualParams: draft)
        XCTAssertEqual(store.liveShapePreviewVisualParams?.count, BodyShapeEditorPolicy.standardParamCount)
        XCTAssertEqual(store.liveShapePreviewVisualParams?[AppearanceWire148Policy.idxHeight], 240)

        store.clearLiveShapePreview()
        XCTAssertNil(store.liveShapePreviewVisualParams)

        store.updateLiveShapePreview(visualParams: draft)
        XCTAssertNotNil(store.liveShapePreviewVisualParams)
        store.resetForLogout()
        XCTAssertNil(store.liveShapePreviewVisualParams)
    }

    @MainActor
    func testCameraDirectorStoreLocalSelfPoserOverridesAndPresets() {
        let store = CameraDirectorStore()
        XCTAssertTrue(store.supportsLocalSelfPoser)
        XCTAssertFalse(store.hasActiveSelfPoserOverrides)
        XCTAssertEqual(store.activeSelfPoserPreset, .neutral)

        // Setting a bone rotation updates self overrides only; remote avatars stay empty.
        let dirtied = store.setSelfPoserBoneRotation(
            boneName: SelfPoserJoint.mHead.rawValue,
            pitchDegrees: 25,
            yawDegrees: -15,
            rollDegrees: 10,
            trackedAvatarIds: [101, 202]
        )
        XCTAssertEqual(dirtied, [101, 202])
        XCTAssertTrue(store.hasActiveSelfPoserOverrides)
        XCTAssertNotNil(store.selfPoserOverridesForAvatar(isSelf: true)["mHead"])
        XCTAssertTrue(store.selfPoserOverridesForAvatar(isSelf: false).isEmpty)

        // Single-bone reset clears only that bone.
        store.setSelfPoserBoneRotation(
            boneName: SelfPoserJoint.mShoulderLeft.rawValue,
            pitchDegrees: -40,
            yawDegrees: 0,
            rollDegrees: 0
        )
        store.resetSelfPoserBone(SelfPoserJoint.mHead.rawValue)
        XCTAssertNil(store.selfPoserOverridesForAvatar(isSelf: true)["mHead"])
        XCTAssertNotNil(store.selfPoserOverridesForAvatar(isSelf: true)["mShoulderLeft"])

        // Presets populate self overrides and full reset restores neutral.
        store.applySelfPoserPreset(.wave)
        XCTAssertEqual(store.activeSelfPoserPreset, .wave)
        XCTAssertNotNil(store.selfPoserOverridesForAvatar(isSelf: true)["mShoulderRight"])

        store.resetAllSelfPoserOverrides()
        XCTAssertFalse(store.hasActiveSelfPoserOverrides)
        XCTAssertEqual(store.activeSelfPoserPreset, .neutral)
        XCTAssertTrue(store.selfPoserOverridesForAvatar(isSelf: true).isEmpty)
    }

    // MARK: - 10. Unified 17-Wearable Studio Catalog, Tints, Alpha & Clothing Sync

    func testNonShapeSliderCatalogCoversWearableTypesAndSexTags() {
        let nonShape = ShapeSliderCatalog.nonShapeSliders
        XCTAssertGreaterThanOrEqual(nonShape.count, 60)

        let coveredSlots = Set(nonShape.map(\.wearable.wearableTypeCode))
        // Skin(1), Hair(2), Eyes(3), Shirt(4), Pants(5), Shoes(6), Socks(7),
        // Jacket(8), Gloves(9), Undershirt(10), Underpants(11), Skirt(12), Physics(15)
        for expectedSlot in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 15] {
            XCTAssertTrue(coveredSlots.contains(expectedSlot), "Missing sliders for slot \(expectedSlot)")
        }

        // Facial hair on Hair slot (2) is male-only.
        let maleHair = UnifiedShapeEditorPolicy.visibleSliders(
            slotCode: 2, category: "", query: "", isMale: true, in: ShapeSliderCatalog.allSexTaggedSliders
        )
        let femaleHair = UnifiedShapeEditorPolicy.visibleSliders(
            slotCode: 2, category: "", query: "", isMale: false, in: ShapeSliderCatalog.allSexTaggedSliders
        )
        XCTAssertGreaterThan(maleHair.count, femaleHair.count)
        XCTAssertTrue(maleHair.contains { $0.spec.id == 168 }) // Mustache
        XCTAssertFalse(femaleHair.contains { $0.spec.id == 168 })

        // Breast physics on Physics slot (15) is female-only; Belly/Butt physics are unisex.
        let malePhysics = UnifiedShapeEditorPolicy.visibleSliders(
            slotCode: 15, category: "", query: "", isMale: true, in: ShapeSliderCatalog.allSexTaggedSliders
        )
        let femalePhysics = UnifiedShapeEditorPolicy.visibleSliders(
            slotCode: 15, category: "", query: "", isMale: false, in: ShapeSliderCatalog.allSexTaggedSliders
        )
        XCTAssertGreaterThan(femalePhysics.count, malePhysics.count)
        XCTAssertTrue(femalePhysics.contains { $0.spec.category == "Breast Physics" })
        XCTAssertFalse(malePhysics.contains { $0.spec.category == "Breast Physics" })
        XCTAssertTrue(malePhysics.contains { $0.spec.category == "Belly Physics" })
        XCTAssertTrue(malePhysics.contains { $0.spec.category == "Butt Physics" })
    }

    func testAll11WearableTintSpecsRoundTripRGBAndVisualParams() {
        let specs = ShapeSliderCatalog.wearableTintSpecs
        XCTAssertEqual(specs.count, 11)
        let expectedSlots: Set<Int> = [4, 5, 6, 7, 8, 9, 10, 11, 12, 14, 16]
        XCTAssertEqual(Set(specs.map(\.slotCode)), expectedSlots)

        for spec in specs {
            XCTAssertEqual(ShapeSliderCatalog.tintSpec(forSlotCode: spec.slotCode), spec)
            let sampleRGB = ShapeSliderCatalog.WearableTintRGB(red: 0.25, green: 0.5, blue: 0.75)
            let base = CanonicalWearable(name: "Tint Test", typeCode: spec.slotCode)
            let updated = spec.applyRGB(sampleRGB, to: base)
            let serialized = updated.serialize()
            let reparsed = try? WearableCodecPolicy.parse(serialized)
            XCTAssertNotNil(reparsed)

            let neutralParams = ShapeSliderCatalog.neutralVisualParams()
            let readBack = spec.readRGB(from: reparsed, visualParams: neutralParams)
            XCTAssertEqual(readBack.red, 0.25, accuracy: 0.002)
            XCTAssertEqual(readBack.green, 0.5, accuracy: 0.002)
            XCTAssertEqual(readBack.blue, 0.75, accuracy: 0.002)

            let updatedParams = spec.applyRGBToVisualParams(sampleRGB, base: neutralParams)
            if let rIdx = spec.redWireIndex {
                XCTAssertEqual(Double(updatedParams[rIdx]) / 255.0, 0.25, accuracy: 0.01)
            }
            if let gIdx = spec.greenWireIndex {
                XCTAssertEqual(Double(updatedParams[gIdx]) / 255.0, 0.5, accuracy: 0.01)
            }
            if let bIdx = spec.blueWireIndex {
                XCTAssertEqual(Double(updatedParams[bIdx]) / 255.0, 0.75, accuracy: 0.01)
            }
        }
        XCTAssertNil(ShapeSliderCatalog.tintSpec(forSlotCode: 0))
    }

    func testAlphaMaskVisibilityTogglesAndAll34TextureSlots() {
        var totalSlots = 0
        var texturedKindsCount = 0
        for slot in WearableResolutionPolicy.Slot.allCases {
            let entries = ShapeSliderCatalog.textureSlots(for: slot)
            if !entries.isEmpty {
                texturedKindsCount += 1
                totalSlots += entries.count
            }
        }
        XCTAssertEqual(texturedKindsCount, 15)
        XCTAssertEqual(totalSlots, 34)

        let alphaSlots = ShapeSliderCatalog.textureSlots(for: .alpha)
        XCTAssertEqual(alphaSlots.count, 5)
        var alphaWearable = CanonicalWearable(name: "Body Alpha", typeCode: WearableResolutionPolicy.Slot.alpha.code)
        for entry in alphaSlots {
            XCTAssertFalse(ShapeSliderCatalog.isAlphaRegionHidden(wearable: alphaWearable, teIndex: entry.teIndex))
            alphaWearable = ShapeSliderCatalog.withAlphaRegionHidden(
                wearable: alphaWearable,
                teIndex: entry.teIndex,
                hidden: true
            )
            XCTAssertTrue(ShapeSliderCatalog.isAlphaRegionHidden(wearable: alphaWearable, teIndex: entry.teIndex))
            XCTAssertEqual(alphaWearable.textureId(entry.teIndex), AvatarTextureSlotRegistryPolicy.invisibleAssetId)

            alphaWearable = ShapeSliderCatalog.withAlphaRegionHidden(
                wearable: alphaWearable,
                teIndex: entry.teIndex,
                hidden: false
            )
            XCTAssertFalse(ShapeSliderCatalog.isAlphaRegionHidden(wearable: alphaWearable, teIndex: entry.teIndex))
            XCTAssertEqual(alphaWearable.textureId(entry.teIndex), AvatarTextureSlotRegistryPolicy.defaultAssetId)
        }
    }

    @MainActor
    func testClothingWearableFetchSaveInPlaceAndSaveAsCopy() async {
        let shirtItemId = UUID()
        let oldAssetId = UUID()
        let updatedAssetId = UUID()
        let copyItemId = UUID()
        let copyAssetId = UUID()
        let clothingFolderId = UUID()
        let cofFolderId = UUID()
        let customTextureId = "22222222-3333-4444-8555-666666666666"

        let existingShirt = """
        LLWearable version 22
        Classic Tee

        \tpermissions 0
        \t{
        \t\tbase_mask\t7fffffff
        \t\towner_mask\t7fffffff
        \t\tgroup_mask\t00000000
        \t\teveryone_mask\t00000000
        \t\tnext_owner_mask\t00082000
        \t\tcreator_id\taaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa
        \t\towner_id\tbbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb
        \t\tlast_owner_id\t00000000-0000-0000-0000-000000000000
        \t\tgroup_id\t00000000-0000-0000-0000-000000000000
        \t}
        \tsale_info\t0
        \t{
        \t\tsale_type\tnot
        \t\tsale_price\t10
        \t}
        type 4
        parameters 1
        800 0.5
        textures 1
        4 11111111-2222-4333-8444-555555555555
        """

        let transport = StubCapabilityHTTPTransport { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("ViewerAsset") {
                return (Data(existingShirt.utf8), 200)
            }
            if url.contains("UpdateAgentInventory") {
                let xml = "<llsd><map><key>uploader</key><string>https://sim.example/upload/shirt-inplace</string></map></llsd>"
                return (Data(xml.utf8), 200)
            }
            if url.contains("upload/shirt-inplace") {
                let xml = "<llsd><map><key>new_asset</key><uuid>\(updatedAssetId.uuidString.lowercased())</uuid></map></llsd>"
                return (Data(xml.utf8), 200)
            }
            if url.contains("NewFileAgentInventory") {
                let xml = "<llsd><map><key>uploader</key><string>https://sim.example/upload/shirt-copy</string></map></llsd>"
                return (Data(xml.utf8), 200)
            }
            if url.contains("upload/shirt-copy") {
                let xml = """
                <llsd><map>
                <key>new_inventory_item</key><uuid>\(copyItemId.uuidString.lowercased())</uuid>
                <key>new_asset</key><uuid>\(copyAssetId.uuidString.lowercased())</uuid>
                </map></llsd>
                """
                return (Data(xml.utf8), 200)
            }
            if url.contains("UpdateAvatarAppearance") {
                let xml = "<llsd><map><key>success</key><boolean>1</boolean></map></llsd>"
                return (Data(xml.utf8), 200)
            }
            return (Data(), 404)
        }

        let store = CommerceInventoryStore(shapeSyncTransport: transport)
        store.bindSession(gridKey: "agni", name: "Test Resident", agentId: UUID())
        store.applyCapabilities([
            "ViewerAsset": "https://sim.example/cap/ViewerAsset",
            "UpdateAgentInventory": "https://sim.example/cap/UpdateAgentInventory",
            "NewFileAgentInventory": "https://sim.example/cap/NewFileAgentInventory",
            "UpdateAvatarAppearance": "https://sim.example/cap/UpdateAvatarAppearance",
        ])

        let shirtItem = InventoryItemInfo(
            id: shirtItemId,
            parentId: clothingFolderId,
            name: "Classic Tee",
            assetType: 5,
            description: "",
            assetId: oldAssetId,
            invType: 18,
            flags: 4,
            baseMask: 0x7FFF_FFFF,
            ownerMask: 0x7FFF_FFFF
        )
        let snapshot = InventorySnapshot(
            rootId: UUID(),
            folders: [
                cofFolderId: InventoryFolderInfo(id: cofFolderId, parentId: nil, name: "Current Outfit", typeDefault: 46, version: 9),
                clothingFolderId: InventoryFolderInfo(id: clothingFolderId, parentId: nil, name: "Clothing", typeDefault: 5, version: 1),
            ],
            items: [clothingFolderId: [shirtItem]],
            loaded: [cofFolderId, clothingFolderId]
        )
        store.applyInventorySnapshot(snapshot)
        store.wearablesController.handleInboundAgentWearablesUpdate(
            agentMatch: .selfAgent,
            serial: 1,
            entries: [InboundWearableEntry(slotCode: 4, itemId: shirtItemId, assetId: oldAssetId, name: "Classic Tee")],
            inventory: snapshot
        )

        // 1. Fetch via clothing_id=
        let fetched = await store.fetchWornWearableAsset(slot: .shirt, assetId: oldAssetId)
        XCTAssertNotNil(fetched)
        XCTAssertEqual(fetched?.typeCode, 4)
        XCTAssertEqual(fetched?.name, "Classic Tee")
        XCTAssertTrue(transport.requests[0].url.contains("clothing_id=\(oldAssetId.uuidString.lowercased())"))

        // 2. Save in-place with updated tint RGB + custom texture
        let inPlace = await store.saveEditedWearable(
            slot: .shirt,
            editedParams: [803: 0.25, 804: 0.5, 805: 0.75],
            editedTextures: [4: customTextureId],
            saveAsNew: false,
            existingWearable: fetched,
            existingFetchFailed: false
        )
        XCTAssertEqual(
            inPlace.result,
            .success(assetId: updatedAssetId.uuidString.lowercased(), usedUdpFallback: false)
        )
        let uploadBody = transport.requests[2].bodyString
        XCTAssertTrue(uploadBody.contains("type 4\n"))
        XCTAssertTrue(uploadBody.contains("803 0.25"))
        XCTAssertTrue(uploadBody.contains("4 \(customTextureId)"))

        // 3. Save as Copy uploads as "clothing" into Clothing folder (typeDefault 5)
        let copyOutcome = await store.saveEditedWearable(
            slot: .shirt,
            editedParams: [803: 0.8],
            editedTextures: [4: customTextureId],
            saveAsNew: true,
            newName: "Crimson Tee",
            newDescription: "Edited in studio",
            existingWearable: inPlace.savedWearable,
            existingFetchFailed: false
        )
        XCTAssertEqual(
            copyOutcome.result,
            .success(assetId: copyAssetId.uuidString.lowercased(), usedUdpFallback: false)
        )
        let newFileQuote = transport.requests.first { $0.url.contains("NewFileAgentInventory") }
        XCTAssertNotNil(newFileQuote)
        XCTAssertTrue(newFileQuote?.bodyString.contains("<string>clothing</string>") ?? false)
        XCTAssertTrue(newFileQuote?.bodyString.contains(clothingFolderId.uuidString.lowercased()) ?? false)
        XCTAssertEqual(store.wornWearableEntry(for: .shirt)?.itemId, copyItemId)
    }

    func testHoverHeightPreservedDuringNonHoverWearableEdits() {
        var params = ShapeSliderCatalog.neutralVisualParams()
        params[UnifiedShapeEditorPolicy.idxHover] = 200
        let initialZ = UnifiedShapeEditorPolicy.hoverHeightZ(params: params)
        XCTAssertGreaterThan(initialZ, 0.5)
        let previousHover = PreviewHover(x: 0, y: 0, z: initialZ)

        // Editing a non-hover slider (e.g. Height id 33) must preserve previous hover Z.
        let heightSpec = ShapeSliderCatalog.canonicalSliders.first { $0.id == 33 }!
        let resolved = UnifiedShapeEditorPolicy.resolvePreviewHover(
            edited: heightSpec,
            params: ShapeSliderCatalog.neutralVisualParams(),
            previous: previousHover
        )
        XCTAssertEqual(resolved.z, initialZ, accuracy: 0.0001)
    }

    // MARK: - 11. SSA Shape Uploader & Capability Endpoint Policy Validation

    @MainActor
    func testSsaShapeSyncCoordinatorBlocksUnsafeStep2UploaderUrlsForUpdateAndNewFile() async {
        let blockedUploaders = [
            "http://127.0.0.1:8080/internal-probe",
            "https://127.0.0.1:8443/internal-probe",
            "https://192.168.1.10/lan-target",
            "http://169.254.169.254/latest/meta-data",
            "http://sim.example/upload/cleartext-downgrade",
            "file:///etc/passwd",
        ]

        for saveAsNew in [false, true] {
            for uploader in blockedUploaders {
                let transport = StubCapabilityHTTPTransport { request in
                    let url = request.url?.absoluteString ?? ""
                    if url.contains("UpdateAgentInventory") || url.contains("NewFileAgentInventory") {
                        let xml = "<llsd><map><key>uploader</key><string>\(uploader)</string></map></llsd>"
                        return (Data(xml.utf8), 200)
                    }
                    XCTFail("Step-2 or bake must not be dispatched for blocked uploader \(uploader)")
                    return (Data(), 500)
                }

                let coordinator = SsaShapeSyncCoordinator(
                    transport: transport,
                    endpointSecurityPolicy: .publicOnly
                )
                let request = SsaShapeSaveRequest(
                    editedParams: [33: 0.75],
                    saveAsNew: saveAsNew,
                    newShapeName: saveAsNew ? "Blocked Copy" : nil,
                    newShapeDescription: "",
                    existingAsset: nil,
                    existingFetchFailed: false,
                    wornItemId: UUID(),
                    wornItemName: "Classic Tall",
                    wornItemKnown: true,
                    wornItemCanModify: true,
                    bodyPartsFolderId: UUID(),
                    cofVersion: 3,
                    ownerId: UUID().uuidString.lowercased(),
                    creatorId: UUID().uuidString.lowercased(),
                    rlvaBlocked: false
                )

                let outcome = await coordinator.saveShape(
                    request: request,
                    connected: true,
                    capabilities: [
                        SsaShapeSaveBakePolicy.ssaCap: "https://sim.example/cap/UpdateAvatarAppearance",
                        BodyShapeEditorPolicy.updateAgentInventoryCap: "https://sim.example/cap/UpdateAgentInventory",
                        SsaShapeSaveBakePolicy.companionCap: "https://sim.example/cap/NewFileAgentInventory",
                    ],
                    supportsLiveWearablePackets: true
                )

                if case .error = outcome.result {
                    // Expected.
                } else {
                    XCTFail("Expected .error for blocked uploader \(uploader), got \(outcome.result)")
                }
                if case .failed(_, let requiresSaveAsNew, let retryable) = outcome.state {
                    XCTAssertFalse(requiresSaveAsNew, uploader)
                    XCTAssertFalse(retryable, "Blocked uploader \(uploader) must not be retryable")
                } else {
                    XCTFail("Expected non-retryable .failed state for \(uploader), got \(outcome.state)")
                }
                XCTAssertEqual(
                    transport.requests.count,
                    1,
                    "Expected only Step-1 request before blocking uploader \(uploader)"
                )
            }
        }
    }

    @MainActor
    func testSsaShapeSyncCoordinatorBlocksUnsafeStep1CapabilityUrlsWithoutDispatch() async {
        let blockedCaps = [
            "http://127.0.0.1:8080/cap/upload",
            "https://192.168.1.50/cap/upload",
            "http://sim.example/cap/cleartext",
        ]
        for saveAsNew in [false, true] {
            for cap in blockedCaps {
                let transport = StubCapabilityHTTPTransport { _ in
                    XCTFail("Transport must not be called for blocked Step-1 capability \(cap)")
                    return (Data(), 500)
                }
                let coordinator = SsaShapeSyncCoordinator(
                    transport: transport,
                    endpointSecurityPolicy: .publicOnly
                )
                let request = SsaShapeSaveRequest(
                    editedParams: [33: 0.65],
                    saveAsNew: saveAsNew,
                    newShapeName: saveAsNew ? "Blocked Cap Copy" : nil,
                    newShapeDescription: "",
                    existingAsset: nil,
                    existingFetchFailed: false,
                    wornItemId: UUID(),
                    wornItemName: "Classic Tall",
                    wornItemKnown: true,
                    wornItemCanModify: true,
                    bodyPartsFolderId: UUID(),
                    cofVersion: 2,
                    ownerId: UUID().uuidString.lowercased(),
                    creatorId: UUID().uuidString.lowercased(),
                    rlvaBlocked: false
                )

                let outcome = await coordinator.saveShape(
                    request: request,
                    connected: true,
                    capabilities: [
                        SsaShapeSaveBakePolicy.ssaCap: "https://sim.example/cap/UpdateAvatarAppearance",
                        BodyShapeEditorPolicy.updateAgentInventoryCap: cap,
                        SsaShapeSaveBakePolicy.companionCap: cap,
                    ],
                    supportsLiveWearablePackets: true
                )

                if case .failed(_, _, let retryable) = outcome.state {
                    XCTAssertFalse(retryable, "Blocked Step-1 cap \(cap) must not be retryable")
                } else {
                    XCTFail("Expected .failed state for blocked Step-1 cap \(cap)")
                }
                XCTAssertEqual(transport.requests.count, 0)
            }
        }
    }

    @MainActor
    func testSsaShapeSyncCoordinatorAllowsLocalHttpUnderAllowLocalAndBlocksDowngrade() async {
        let newAssetId = UUID()
        let transport = StubCapabilityHTTPTransport { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("UpdateAgentInventory") {
                let xml = "<llsd><map><key>uploader</key><string>http://127.0.0.1:9000/upload/step2</string></map></llsd>"
                return (Data(xml.utf8), 200)
            }
            if url.contains("upload/step2") {
                let xml = "<llsd><map><key>new_asset</key><uuid>\(newAssetId.uuidString.lowercased())</uuid></map></llsd>"
                return (Data(xml.utf8), 200)
            }
            if url.contains("UpdateAvatarAppearance") {
                let xml = "<llsd><map><key>success</key><boolean>1</boolean></map></llsd>"
                return (Data(xml.utf8), 200)
            }
            return (Data(), 404)
        }

        let coordinator = SsaShapeSyncCoordinator(
            transport: transport,
            endpointSecurityPolicy: .allowLocal
        )
        let request = SsaShapeSaveRequest(
            editedParams: [33: 0.70],
            saveAsNew: false,
            newShapeName: nil,
            newShapeDescription: nil,
            existingAsset: nil,
            existingFetchFailed: false,
            wornItemId: UUID(),
            wornItemName: "Local Shape",
            wornItemKnown: true,
            wornItemCanModify: true,
            bodyPartsFolderId: UUID(),
            cofVersion: 4,
            ownerId: UUID().uuidString.lowercased(),
            creatorId: UUID().uuidString.lowercased(),
            rlvaBlocked: false
        )

        // Local OpenSim HTTP Step-1 + local HTTP Step-2 succeeds under .allowLocal.
        let allowedOutcome = await coordinator.saveShape(
            request: request,
            connected: true,
            capabilities: [
                SsaShapeSaveBakePolicy.ssaCap: "http://127.0.0.1:9000/cap/UpdateAvatarAppearance",
                BodyShapeEditorPolicy.updateAgentInventoryCap: "http://127.0.0.1:9000/cap/UpdateAgentInventory",
            ],
            supportsLiveWearablePackets: true
        )
        XCTAssertEqual(
            allowedOutcome.result,
            .success(assetId: newAssetId.uuidString.lowercased(), usedUdpFallback: false)
        )
        XCTAssertEqual(transport.requests.count, 3)

        // Even under .allowLocal, HTTPS Step-1 must not downgrade to cleartext HTTP Step-2.
        let downgradeTransport = StubCapabilityHTTPTransport { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("UpdateAgentInventory") {
                let xml = "<llsd><map><key>uploader</key><string>http://127.0.0.1:9000/upload/step2</string></map></llsd>"
                return (Data(xml.utf8), 200)
            }
            XCTFail("Step-2 must not be sent on HTTPS->HTTP downgrade")
            return (Data(), 500)
        }
        let downgradeCoordinator = SsaShapeSyncCoordinator(
            transport: downgradeTransport,
            endpointSecurityPolicy: .allowLocal
        )
        let downgradeOutcome = await downgradeCoordinator.saveShape(
            request: request,
            connected: true,
            capabilities: [
                SsaShapeSaveBakePolicy.ssaCap: "https://127.0.0.1:9000/cap/UpdateAvatarAppearance",
                BodyShapeEditorPolicy.updateAgentInventoryCap: "https://127.0.0.1:9000/cap/UpdateAgentInventory",
            ],
            supportsLiveWearablePackets: true
        )
        if case .failed(_, _, let retryable) = downgradeOutcome.state {
            XCTAssertFalse(retryable)
        } else {
            XCTFail("Expected non-retryable .failed state on HTTPS->HTTP downgrade")
        }
        XCTAssertEqual(downgradeTransport.requests.count, 1)
    }
}

final class WearableTintPickerPolicy1123Tests: XCTestCase {
    private typealias RGB = ShapeSliderCatalog.WearableTintRGB

    func testHexStringQuantizesAndClamps() {
        XCTAssertEqual(RGB.white.hexString, "#FFFFFF")
        XCTAssertEqual(RGB(red: 0, green: 0.5, blue: 1).hexString, "#0080FF")
        XCTAssertEqual(RGB(red: -1, green: .nan, blue: 2).hexString, "#00FFFF")
    }

    func testParseHexAcceptsShortAndLongForms() {
        XCTAssertEqual(RGB.parseHex("#0F8")?.hexString, "#00FF88")
        XCTAssertEqual(RGB.parseHex(" 336699 ")?.hexString, "#336699")
        XCTAssertEqual(RGB.parseHex("#aabbcc")?.hexString, "#AABBCC")
    }

    func testParseHexRejectsNonHexAndWrongLengths() {
        for raw in ["", "#12", "#1234", "#12345", "#1234567", "0x336699",
                    "-33669", "+33669", "#GGGGGG", "#33 669"] {
            XCTAssertNil(RGB.parseHex(raw), raw)
        }
    }

    func testMatchesQuantizedIgnoresSubByteDifferences() {
        XCTAssertTrue(RGB(red: 0.5, green: 0.5, blue: 0.5)
            .matchesQuantized(RGB(red: 128.0 / 255.0, green: 0.501, blue: 0.499)))
        XCTAssertFalse(RGB(red: 0.5, green: 0.5, blue: 0.5)
            .matchesQuantized(RGB(red: 0.6, green: 0.5, blue: 0.5)))
    }

    func testHSVRoundTripsPrimariesAndGreys() {
        for rgb in [RGB(red: 1, green: 0, blue: 0),
                    RGB(red: 0, green: 1, blue: 0),
                    RGB(red: 0, green: 0, blue: 1),
                    RGB(red: 0.25, green: 0.5, blue: 0.75),
                    RGB(red: 0.4, green: 0.4, blue: 0.4),
                    RGB(red: 0, green: 0, blue: 0)] {
            XCTAssertTrue(RGB.fromHSV(rgb.hsv).matchesQuantized(rgb), rgb.hexString)
        }
        XCTAssertEqual(RGB(red: 1, green: 0, blue: 0).hsv.hue, 0, accuracy: 1e-9)
        XCTAssertEqual(RGB(red: 0, green: 1, blue: 0).hsv.hue, 120, accuracy: 1e-9)
        XCTAssertEqual(RGB(red: 0.4, green: 0.4, blue: 0.4).hsv.saturation, 0, accuracy: 1e-9)
    }

    func testFromHSVWrapsHueAndRejectsNonFinite() {
        XCTAssertTrue(RGB.fromHSV(RGB.HSV(hue: 360, saturation: 1, value: 1))
            .matchesQuantized(RGB(red: 1, green: 0, blue: 0)))
        XCTAssertTrue(RGB.fromHSV(RGB.HSV(hue: -120, saturation: 1, value: 1))
            .matchesQuantized(RGB(red: 0, green: 0, blue: 1)))
        XCTAssertEqual(RGB.fromHSV(RGB.HSV(hue: .nan, saturation: 1, value: 1)), .white)
    }

    func testQuickSwatchesMatchAndroidTable() {
        XCTAssertEqual(RGB.quickSwatches.map(\.key),
                       ["white", "silver", "charcoal", "black",
                        "crimson", "amber", "emerald", "cobalt"])
        XCTAssertEqual(RGB.quickSwatches.first?.rgb, .white)
        XCTAssertEqual(RGB.quickSwatches.last?.rgb.hexString, "#2666D9")
    }

    func testResetTargetPrefersSavedThenWhiteThenNil() {
        let saved = RGB(red: 0.2, green: 0.4, blue: 0.6)
        XCTAssertEqual(RGB.resetTarget(current: .white, saved: saved), saved)
        XCTAssertEqual(RGB.resetTarget(current: saved, saved: saved), .white)
        XCTAssertNil(RGB.resetTarget(current: .white, saved: .white))
        XCTAssertEqual(RGB.resetTarget(current: saved, saved: nil), .white)
        XCTAssertNil(RGB.resetTarget(current: .white, saved: nil))
    }
}
