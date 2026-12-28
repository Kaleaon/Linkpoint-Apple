// Linkpoint for iOS — Unit tests for GestureAssetCodec, GestureListFilter,
// GestureViewerAssetURL, UpdateGestureAgentInventory two-step LLSD upload,
// and CommerceInventoryStore gesture management flows.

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

private final class GestureMockCapabilityTransport: CapabilityHTTPTransport, @unchecked Sendable {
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

final class GestureManagerAndCodecTests: XCTestCase {
    // MARK: - Gesture Asset Codec (Parse & Serialize)

    func testGestureAssetCodecRoundTripsAllFourStepTypes() {
        let animId = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!
        let soundId = UUID(uuidString: "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")!
        let original = GestureAsset(
            key: 0x83, // F2
            mask: GestureShortcutFormatter.maskControl,
            trigger: "/wave",
            replaceWith: "waves hello!",
            steps: [
                GestureStep(kind: .animation(name: "Wave", assetId: animId, stop: false)),
                GestureStep(kind: .sound(name: "Chime", assetId: soundId, flags: 0)),
                GestureStep(kind: .chat(text: "Hello everyone!", flags: 0)),
                GestureStep(kind: .wait(seconds: 1.5, waitForTime: true, waitForAnimations: true)),
                GestureStep(kind: .animation(name: "Wave", assetId: animId, stop: true)),
            ]
        )

        let encoded = GestureAssetCodec.serialize(original)
        let parsed = GestureAssetCodec.parse(encoded)

        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.key, original.key)
        XCTAssertEqual(parsed?.mask, original.mask)
        XCTAssertEqual(parsed?.trigger, original.trigger)
        XCTAssertEqual(parsed?.replaceWith, original.replaceWith)
        XCTAssertEqual(parsed?.shortcutDisplayLabel, "Ctrl+F2")
        XCTAssertEqual(parsed?.steps.map(\.kind), original.steps.map(\.kind))
    }

    func testGestureAssetCodecHandlesEmptyGestureAndCrlfLineEndings() {
        let crlfPayload = "2\r\n0\r\n0\r\n/hi\r\nHi!\r\n1\r\n2\r\nHey there\r\n0\r\n"
        let parsed = GestureAssetCodec.parse(crlfPayload)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.trigger, "/hi")
        XCTAssertEqual(parsed?.replaceWith, "Hi!")
        XCTAssertNil(parsed?.shortcutDisplayLabel)
        XCTAssertEqual(parsed?.steps.map(\.kind), [.chat(text: "Hey there", flags: 0)])

        let emptyRoundTrip = GestureAssetCodec.parse(GestureAssetCodec.serialize(.empty))
        XCTAssertEqual(emptyRoundTrip?.steps.count, 0)
        XCTAssertEqual(emptyRoundTrip?.trigger, "")
        XCTAssertEqual(emptyRoundTrip?.replaceWith, "")
    }

    func testGestureAssetCodecSanitizesNewlinesInSingleLineFields() {
        let dirty = GestureAsset(
            trigger: "/greet\ninjected",
            replaceWith: "hello\r\nworld",
            steps: [
                GestureStep(kind: .chat(text: "line1\nline2", flags: 0)),
            ]
        )
        let encoded = GestureAssetCodec.serialize(dirty)
        let parsed = GestureAssetCodec.parse(encoded)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.trigger, "/greet injected")
        XCTAssertEqual(parsed?.replaceWith, "hello world")
        XCTAssertEqual(parsed?.steps.map(\.kind), [.chat(text: "line1 line2", flags: 0)])
    }

    func testGestureAssetCodecRejectsInvalidVersionTruncatedOrUnknownStep() {
        XCTAssertNil(GestureAssetCodec.parse(Data()))
        XCTAssertNil(GestureAssetCodec.parse("1\n0\n0\n\n\n0\n"))
        XCTAssertNil(GestureAssetCodec.parse("2\n0\n0\n/a\n\n1\n0\nAnimOnly\n"))
        XCTAssertNil(GestureAssetCodec.parse("2\n0\n0\n/a\n\n1\n99\nfoo\n0\n"))
        XCTAssertNil(GestureAssetCodec.parse("2\n0\n0\n/a\n\n1\n0\nBadUuid\nnot-a-uuid\n0\n"))
    }

    func testGestureAssetCodecRejectsNegativeAndOversizedStepCount() {
        XCTAssertNil(GestureAssetCodec.parse("2\n0\n0\n/neg\n\n-1\n"))
        XCTAssertNil(GestureAssetCodec.parse("2\n0\n0\n/over\n\n\(GestureAssetCodec.maxStepCount + 1)\n"))
        XCTAssertNil(GestureAssetCodec.parse("2\n0\n0\n/huge\n\n1000000000\n"))
        XCTAssertNil(GestureAssetCodec.parse("2\n0\n0\n/max\n\n\(Int.max)\n"))
    }

    func testGestureAssetCodecParsesUpToMaxStepCountAndPreservesEofEarlyTermination() {
        let maxSteps = (0 ..< GestureAssetCodec.maxStepCount).map { index in
            GestureStep(kind: .chat(text: "step-\(index)", flags: 0))
        }
        let maxAsset = GestureAsset(trigger: "/max", replaceWith: "", steps: maxSteps)
        let parsedMax = GestureAssetCodec.parse(GestureAssetCodec.serialize(maxAsset))
        XCTAssertNotNil(parsedMax)
        XCTAssertEqual(parsedMax?.steps.count, GestureAssetCodec.maxStepCount)
        XCTAssertEqual(parsedMax?.steps.first?.kind, .chat(text: "step-0", flags: 0))
        XCTAssertEqual(
            parsedMax?.steps.last?.kind,
            .chat(text: "step-\(GestureAssetCodec.maxStepCount - 1)", flags: 0)
        )

        let eofPayload = "2\n0\n0\n/eof\n\n100\n2\nHi\n0\n4\n"
        let parsedEof = GestureAssetCodec.parse(eofPayload)
        XCTAssertNotNil(parsedEof)
        XCTAssertEqual(parsedEof?.trigger, "/eof")
        XCTAssertEqual(parsedEof?.steps.map(\.kind), [.chat(text: "Hi", flags: 0)])
    }

    func testShortcutFormatterFormatsFunctionAndAsciiKeys() {
        XCTAssertNil(GestureShortcutFormatter.displayLabel(key: 0, mask: 0))
        XCTAssertEqual(
            GestureShortcutFormatter.displayLabel(
                key: 0x82,
                mask: GestureShortcutFormatter.maskControl | GestureShortcutFormatter.maskShift
            ),
            "Ctrl+Shift+F1"
        )
        XCTAssertEqual(
            GestureShortcutFormatter.displayLabel(
                key: 0x47,
                mask: GestureShortcutFormatter.maskAlt
            ),
            "Alt+G"
        )
    }

    func testShortcutPickerModifiersAndFunctionKeysRoundTrip() {
        XCTAssertEqual(GestureShortcutModifier.allCases.map(\.rawValue), [0, 0x0004, 0x0001])
        XCTAssertEqual(
            GestureShortcutKey.allCases.map(\.rawValue),
            [0, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89, 0x8A, 0x8B, 0x8C, 0x8D]
        )

        for modifier in GestureShortcutModifier.allCases {
            for key in GestureShortcutKey.allCases where key != .none {
                let asset = GestureAsset(
                    key: key.rawValue,
                    mask: modifier.rawValue,
                    trigger: "/test",
                    replaceWith: ""
                )
                let parsed = GestureAssetCodec.parse(GestureAssetCodec.serialize(asset))
                XCTAssertEqual(parsed?.key, key.rawValue)
                XCTAssertEqual(parsed?.mask, modifier.rawValue)
                let expectedLabel = modifier.displayName.map { "\($0)+\(key.displayName ?? "")" }
                    ?? key.displayName
                XCTAssertEqual(parsed?.shortcutDisplayLabel, expectedLabel)
            }
        }
    }

    func testSerializeNormalizesMaskToZeroWhenKeyIsUnbound() {
        let cleared = GestureAsset(
            key: GestureShortcutKey.none.rawValue,
            mask: GestureShortcutModifier.control.rawValue,
            trigger: "/clear"
        )
        let serialized = GestureAssetCodec.serializeToString(cleared)
        let lines = serialized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        XCTAssertEqual(lines[1], "0")
        XCTAssertEqual(lines[2], "0")

        let parsed = GestureAssetCodec.parse(serialized)
        XCTAssertEqual(parsed?.key, 0)
        XCTAssertEqual(parsed?.mask, 0)
        XCTAssertNil(parsed?.shortcutDisplayLabel)
    }

    func testLegacyNonStandardShortcutBindingsArePreservedOnRoundTrip() {
        let legacyCases: [(key: Int, mask: Int, expectedLabel: String)] = [
            (0x82, GestureShortcutFormatter.maskControl | GestureShortcutFormatter.maskShift, "Ctrl+Shift+F1"),
            (0x47, GestureShortcutFormatter.maskAlt, "Alt+G"),
            (0x82, 0, "F1"),
        ]
        for legacy in legacyCases {
            let asset = GestureAsset(key: legacy.key, mask: legacy.mask, trigger: "/legacy")
            let parsed = GestureAssetCodec.parse(GestureAssetCodec.serialize(asset))
            XCTAssertEqual(parsed?.key, legacy.key)
            XCTAssertEqual(parsed?.mask, legacy.mask)
            XCTAssertEqual(parsed?.shortcutDisplayLabel, legacy.expectedLabel)
        }
    }

    func testShortcutConflictDetectorFindsActiveDuplicatesAndReservedCtrlF10() {
        XCTAssertTrue(
            GestureShortcutConflictDetector.isReservedShortcut(
                key: GestureShortcutKey.f10.rawValue,
                mask: GestureShortcutModifier.control.rawValue
            )
        )
        XCTAssertFalse(
            GestureShortcutConflictDetector.isReservedShortcut(
                key: GestureShortcutKey.f10.rawValue,
                mask: GestureShortcutModifier.shift.rawValue
            )
        )
        XCTAssertFalse(
            GestureShortcutConflictDetector.isReservedShortcut(
                key: GestureShortcutKey.f2.rawValue,
                mask: GestureShortcutModifier.control.rawValue
            )
        )

        let selfId = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
        let activeMatchId = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
        let inactiveMatchId = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
        let activeDifferentMaskId = UUID(uuidString: "00000000-0000-4000-8000-000000000004")!
        let activeUncachedId = UUID(uuidString: "00000000-0000-4000-8000-000000000005")!

        let activeIds: Set<UUID> = [selfId, activeMatchId, activeDifferentMaskId, activeUncachedId]
        let metadata: [UUID: GestureListMetadata] = [
            selfId: GestureListMetadata(
                trigger: "/self",
                replaceWith: nil,
                shortcutLabel: "Ctrl+F2",
                key: GestureShortcutKey.f2.rawValue,
                mask: GestureShortcutModifier.control.rawValue
            ),
            activeMatchId: GestureListMetadata(
                trigger: "/wave",
                replaceWith: nil,
                shortcutLabel: "Ctrl+F2",
                key: GestureShortcutKey.f2.rawValue,
                mask: GestureShortcutModifier.control.rawValue
            ),
            inactiveMatchId: GestureListMetadata(
                trigger: "/inactive",
                replaceWith: nil,
                shortcutLabel: "Ctrl+F2",
                key: GestureShortcutKey.f2.rawValue,
                mask: GestureShortcutModifier.control.rawValue
            ),
            activeDifferentMaskId: GestureListMetadata(
                trigger: "/shift",
                replaceWith: nil,
                shortcutLabel: "Shift+F2",
                key: GestureShortcutKey.f2.rawValue,
                mask: GestureShortcutModifier.shift.rawValue
            ),
        ]

        let conflicts = GestureShortcutConflictDetector.conflictingActiveGestureIds(
            key: GestureShortcutKey.f2.rawValue,
            mask: GestureShortcutModifier.control.rawValue,
            excludingItemId: selfId,
            activeGestureIds: activeIds,
            metadataByItemId: metadata
        )
        XCTAssertEqual(conflicts, [activeMatchId])

        let unboundConflicts = GestureShortcutConflictDetector.conflictingActiveGestureIds(
            key: GestureShortcutKey.none.rawValue,
            mask: GestureShortcutModifier.control.rawValue,
            excludingItemId: selfId,
            activeGestureIds: activeIds,
            metadataByItemId: metadata
        )
        XCTAssertTrue(unboundConflicts.isEmpty)
    }

    @MainActor
    func testCacheGestureMetadataStoresNormalizedShortcutKeyAndMask() {
        let store = CommerceInventoryStore()
        let boundId = UUID()
        let unboundId = UUID()

        store.cacheGestureMetadata(
            itemId: boundId,
            from: GestureAsset(
                key: GestureShortcutKey.f5.rawValue,
                mask: GestureShortcutModifier.shift.rawValue,
                trigger: "/cheer"
            )
        )
        XCTAssertEqual(store.gestureMetadataByItemId[boundId]?.key, GestureShortcutKey.f5.rawValue)
        XCTAssertEqual(store.gestureMetadataByItemId[boundId]?.mask, GestureShortcutModifier.shift.rawValue)
        XCTAssertEqual(store.gestureMetadataByItemId[boundId]?.shortcutLabel, "Shift+F5")

        store.cacheGestureMetadata(
            itemId: unboundId,
            from: GestureAsset(
                key: GestureShortcutKey.none.rawValue,
                mask: GestureShortcutModifier.control.rawValue,
                trigger: "/none"
            )
        )
        XCTAssertEqual(store.gestureMetadataByItemId[unboundId]?.key, 0)
        XCTAssertEqual(store.gestureMetadataByItemId[unboundId]?.mask, 0)
        XCTAssertNil(store.gestureMetadataByItemId[unboundId]?.shortcutLabel)
    }

    // MARK: - UpdateGestureAgentInventory LLSD Encoding & Upload

    func testEncodeUpdateGestureAgentInventoryRequestContainsLowercaseItemId() {
        let itemId = UUID(uuidString: "AABBCCDD-1122-4333-8444-556677889900")!
        let xml = String(
            decoding: InventoryUploadLlsdCodec.encodeUpdateGestureAgentInventoryRequest(itemId: itemId),
            as: UTF8.self
        )
        XCTAssertTrue(xml.contains("<llsd><map>"))
        XCTAssertTrue(xml.contains("<key>item_id</key><uuid>aabbccdd-1122-4333-8444-556677889900</uuid>"))
        XCTAssertTrue(xml.contains("</map></llsd>"))
    }

    func testUpdateGestureAgentInventoryTwoStepUploadSucceeds() async throws {
        let itemId = UUID(uuidString: "12345678-1234-4123-8123-123456789abc")!
        let newAssetId = UUID(uuidString: "99999999-8888-4777-8666-555555555555")!
        let payload = GestureAssetCodec.serialize(
            GestureAsset(trigger: "/cheer", replaceWith: "cheers!", steps: [
                GestureStep(kind: .chat(text: "Hooray!", flags: 0)),
            ])
        )

        let transport = GestureMockCapabilityTransport { _, callIndex in
            if callIndex == 0 {
                let body = """
                <llsd><map>
                    <key>state</key><string>upload</string>
                    <key>uploader</key><string>https://sim.secondlife.com/cap/gesture-upload-1</string>
                </map></llsd>
                """
                return (Data(body.utf8), 200)
            }
            let body = """
            <llsd><map>
                <key>state</key><string>complete</string>
                <key>new_asset</key><uuid>\(newAssetId.uuidString.lowercased())</uuid>
            </map></llsd>
            """
            return (Data(body.utf8), 200)
        }

        let client = InventoryCapabilityUploadClient(transport: transport)
        let receipt = try await client.updateGestureAgentInventory(
            capUrl: "https://sim.secondlife.com/cap/update-gesture",
            itemId: itemId,
            encodedGestureData: payload
        )

        XCTAssertEqual(receipt.assetId, newAssetId)
        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertEqual(transport.requests[0].contentType, InventoryUploadLlsdCodec.llsdXmlContentType)
        XCTAssertTrue(
            String(decoding: transport.requests[0].body, as: UTF8.self)
                .contains(itemId.uuidString.lowercased())
        )
        XCTAssertEqual(transport.requests[1].url, "https://sim.secondlife.com/cap/gesture-upload-1")
        XCTAssertEqual(transport.requests[1].contentType, InventoryUploadLlsdCodec.octetStreamContentType)
        XCTAssertEqual(transport.requests[1].body, payload)
    }

    func testUpdateGestureAgentInventoryRejectsEmptyPayloadAndInvalidUrl() async {
        let client = InventoryCapabilityUploadClient(
            transport: GestureMockCapabilityTransport { _, _ in (Data(), 200) }
        )
        let itemId = UUID()

        do {
            _ = try await client.updateGestureAgentInventory(
                capUrl: "https://sim.secondlife.com/cap/update-gesture",
                itemId: itemId,
                encodedGestureData: Data()
            )
            XCTFail("Expected invalidPayload error")
        } catch let error as AssetUploadBridgeError {
            if case .invalidPayload = error {
                // Expected.
            } else {
                XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            _ = try await client.updateGestureAgentInventory(
                capUrl: "http://untrusted.example.com/cap/update-gesture",
                itemId: itemId,
                encodedGestureData: GestureAssetCodec.serialize(.empty)
            )
            XCTFail("Expected blockedBySecurityPolicy error")
        } catch let error as AssetUploadBridgeError {
            if case .blockedBySecurityPolicy = error {
                // Expected.
            } else {
                XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            _ = try await client.updateGestureAgentInventory(
                capUrl: "   ",
                itemId: itemId,
                encodedGestureData: GestureAssetCodec.serialize(.empty)
            )
            XCTFail("Expected invalidCapabilityUrl error")
        } catch let error as AssetUploadBridgeError {
            XCTAssertEqual(error, .invalidCapabilityUrl)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - Search, Active Filter, and Store Projection

    func testGestureListFilterMatchesNameTriggerReplaceWithAndActiveOnly() {
        let wave = TextModeGesture(
            id: UUID().uuidString,
            name: "Friendly Wave",
            isActive: true,
            trigger: "/wave",
            replaceWith: "waves warmly",
            shortcutLabel: "Ctrl+F2"
        )
        let dance = TextModeGesture(
            id: UUID().uuidString,
            name: "Victory Dance",
            isActive: false,
            trigger: "/dance",
            replaceWith: "busts a move"
        )
        let bow = TextModeGesture(
            id: UUID().uuidString,
            name: "Formal Bow",
            isActive: true,
            trigger: "/bow"
        )
        let list = [wave, dance, bow]

        XCTAssertEqual(GestureListFilter.filter(list, query: "", activeOnly: false), list)
        XCTAssertEqual(GestureListFilter.filter(list, query: "", activeOnly: true), [wave, bow])
        XCTAssertEqual(GestureListFilter.filter(list, query: "victory", activeOnly: false), [dance])
        XCTAssertEqual(GestureListFilter.filter(list, query: "/BOW", activeOnly: false), [bow])
        XCTAssertEqual(GestureListFilter.filter(list, query: "warmly", activeOnly: true), [wave])
        XCTAssertEqual(GestureListFilter.filter(list, query: "/dance", activeOnly: true), [])
    }

    @MainActor
    func testCommerceInventoryStoreProjectsActiveStateTriggersAndShortcuts() {
        let store = CommerceInventoryStore()
        let folderId = UUID()
        let waveId = UUID()
        let clapId = UUID()
        let waveAssetId = UUID()

        let snapshot = InventorySnapshot(
            rootId: folderId,
            folders: [
                folderId: InventoryFolderInfo(
                    id: folderId,
                    parentId: nil,
                    name: "Gestures",
                    typeDefault: InventoryActionPolicy.assetGesture,
                    version: 1
                ),
            ],
            items: [
                folderId: [
                    InventoryItemInfo(
                        id: waveId,
                        parentId: folderId,
                        name: "Wave",
                        assetType: InventoryActionPolicy.assetGesture,
                        description: "Greeting wave",
                        assetId: waveAssetId,
                        invType: InventoryActionPolicy.assetGesture
                    ),
                    InventoryItemInfo(
                        id: clapId,
                        parentId: folderId,
                        name: "Clap",
                        assetType: InventoryActionPolicy.assetGesture,
                        description: "",
                        assetId: UUID(),
                        invType: InventoryActionPolicy.assetGesture
                    ),
                ],
            ],
            loaded: [folderId]
        )
        store.applyInventorySnapshot(snapshot)
        store.applyActiveGestureIds([waveId])
        store.cacheGestureMetadata(
            itemId: waveId,
            from: GestureAsset(key: 0x84, mask: GestureShortcutFormatter.maskShift, trigger: "/old", replaceWith: "")
        )

        let triggers = [
            LocalChatGestureTrigger(itemId: waveId, trigger: "/wave", replaceWith: "waves!"),
        ]
        let projected = store.gestures(triggers: triggers)
        XCTAssertEqual(projected.map(\.name), ["Clap", "Wave"])

        let wave = projected.first { $0.itemId == waveId }
        XCTAssertEqual(wave?.isActive, true)
        XCTAssertEqual(wave?.trigger, "/wave")
        XCTAssertEqual(wave?.replaceWith, "waves!")
        XCTAssertEqual(wave?.shortcutLabel, "Shift+F3")
        XCTAssertEqual(wave?.description, "Greeting wave")

        let clap = projected.first { $0.itemId == clapId }
        XCTAssertEqual(clap?.isActive, false)
        XCTAssertNil(clap?.trigger)

        // Parameterless call used by TextModeView remains compatible.
        let legacy = store.gestures()
        XCTAssertEqual(legacy.count, 2)
    }

    // MARK: - Missing Capability & Security Error Handling + Store Flows

    @MainActor
    func testMissingCapabilitiesReportClearErrors() async {
        let store = CommerceInventoryStore()
        let folderId = UUID()
        let item = InventoryItemInfo(
            id: UUID(),
            parentId: folderId,
            name: "Wave",
            assetType: InventoryActionPolicy.assetGesture,
            description: "",
            assetId: UUID(),
            invType: InventoryActionPolicy.assetGesture
        )

        // Disconnected session -> noSession
        do {
            _ = try await store.saveGestureAsset(item: item, document: .empty)
            XCTFail("Expected noSession")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .noSession)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // Connected without capabilities -> noUpdateGestureCap / noViewerAssetCap / gestureCreateUnavailable
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        store.applyCapabilities([:])

        do {
            _ = try await store.saveGestureAsset(item: item, document: .empty)
            XCTFail("Expected noUpdateGestureCap")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .noUpdateGestureCap)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            _ = try await store.fetchGestureAsset(assetId: UUID())
            XCTFail("Expected noViewerAssetCap")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .noViewerAssetCap)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            _ = try await store.createGesture(name: "Test Gesture")
            XCTFail("Expected gestureCreateUnavailable")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .gestureCreateUnavailable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // No-modify item -> gestureModifyPermissionDenied
        let readOnlyItem = InventoryItemInfo(
            id: UUID(),
            parentId: folderId,
            name: "Locked Gesture",
            assetType: InventoryActionPolicy.assetGesture,
            description: "",
            assetId: UUID(),
            invType: InventoryActionPolicy.assetGesture,
            ownerMask: 0
        )
        store.applyCapabilities([
            "UpdateGestureAgentInventory": "https://sim.secondlife.com/cap/update-gesture",
        ])
        do {
            _ = try await store.saveGestureAsset(item: readOnlyItem, document: .empty)
            XCTFail("Expected gestureModifyPermissionDenied")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .gestureModifyPermissionDenied)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testCreateAndSaveGestureViaCapabilitiesUpdatesInventoryAndRefreshesTriggers() async throws {
        let createdItemId = UUID(uuidString: "11111111-aaaa-4bbb-8ccc-222222222222")!
        let createdAssetId = UUID(uuidString: "33333333-aaaa-4bbb-8ccc-444444444444")!
        let updatedAssetId = UUID(uuidString: "55555555-aaaa-4bbb-8ccc-666666666666")!
        let gesturesFolderId = UUID()

        let transport = GestureMockCapabilityTransport { request, callIndex in
            switch callIndex {
            case 0: // NewFileAgentInventory step 1
                let xml = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
                XCTAssertTrue(xml.contains("<key>asset_type</key><string>gesture</string>"))
                XCTAssertTrue(xml.contains("<key>inventory_type</key><string>gesture</string>"))
                XCTAssertTrue(xml.contains("<key>expected_upload_cost</key><integer>0</integer>"))
                return (Data("""
                <llsd><map>
                    <key>state</key><string>upload</string>
                    <key>uploader</key><string>https://sim.secondlife.com/cap/new-gesture-uploader</string>
                </map></llsd>
                """.utf8), 200)
            case 1: // NewFileAgentInventory step 2
                return (Data("""
                <llsd><map>
                    <key>state</key><string>complete</string>
                    <key>new_asset</key><uuid>\(createdAssetId.uuidString.lowercased())</uuid>
                    <key>new_inventory_item</key><uuid>\(createdItemId.uuidString.lowercased())</uuid>
                </map></llsd>
                """.utf8), 200)
            case 2: // UpdateGestureAgentInventory step 1
                return (Data("""
                <llsd><map>
                    <key>state</key><string>upload</string>
                    <key>uploader</key><string>https://sim.secondlife.com/cap/update-gesture-uploader</string>
                </map></llsd>
                """.utf8), 200)
            default: // UpdateGestureAgentInventory step 2
                return (Data("""
                <llsd><map>
                    <key>state</key><string>complete</string>
                    <key>new_asset</key><uuid>\(updatedAssetId.uuidString.lowercased())</uuid>
                </map></llsd>
                """.utf8), 200)
            }
        }

        let store = CommerceInventoryStore(uploadTransport: transport)
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        store.applyCapabilities([
            "NewFileAgentInventory": "https://sim.secondlife.com/cap/new-file",
            "UpdateGestureAgentInventory": "https://sim.secondlife.com/cap/update-gesture",
        ])
        store.applyInventorySnapshot(
            InventorySnapshot(
                rootId: gesturesFolderId,
                folders: [
                    gesturesFolderId: InventoryFolderInfo(
                        id: gesturesFolderId,
                        parentId: nil,
                        name: "Gestures",
                        typeDefault: InventoryActionPolicy.assetGesture,
                        version: 1
                    ),
                ],
                items: [:],
                loaded: [gesturesFolderId]
            )
        )

        var triggerRefreshCount = 0
        store.onRefreshGestureTriggers = { triggerRefreshCount += 1 }

        let created = try await store.createGesture(name: "Greeting", description: "Initial")
        XCTAssertEqual(created.id, createdItemId)
        XCTAssertEqual(created.assetId, createdAssetId)
        XCTAssertEqual(created.assetType, InventoryActionPolicy.assetGesture)
        XCTAssertEqual(created.parentId, gesturesFolderId)

        let edited = GestureAsset(
            trigger: "/greet",
            replaceWith: "greets everyone",
            steps: [GestureStep(kind: .chat(text: "Hello!", flags: 0))]
        )
        let savedAssetId = try await store.saveGestureAsset(
            item: created,
            document: edited,
            description: "Updated greeting"
        )
        XCTAssertEqual(savedAssetId, updatedAssetId)
        XCTAssertEqual(triggerRefreshCount, 1)

        let storedItem = store.inventoryItemForGesture(id: createdItemId)
        XCTAssertEqual(storedItem?.assetId, updatedAssetId)
        XCTAssertEqual(storedItem?.description, "Updated greeting")

        let projected = store.gestures()
        XCTAssertEqual(projected.first?.trigger, "/greet")
        XCTAssertEqual(projected.first?.replaceWith, "greets everyone")
    }

    func testGestureViewerAssetUrlEnforcesEndpointSecurityPolicy() {
        let assetId = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!
        let valid = GestureViewerAssetURL.build(
            capUrl: "https://sim.secondlife.com/cap/viewer-asset",
            assetId: assetId,
            policy: .publicOnly
        )
        XCTAssertEqual(
            valid?.absoluteString,
            "https://sim.secondlife.com/cap/viewer-asset?gesture_id=11111111-2222-4333-8444-555555555555"
        )

        let blocked = GestureViewerAssetURL.build(
            capUrl: "http://127.0.0.1:9000/cap/viewer-asset",
            assetId: assetId,
            policy: .publicOnly
        )
        XCTAssertNil(blocked)
    }
}

final class GestureLoadedMetadataPolicyTests: XCTestCase {
    private func metadata(_ trigger: String) -> GestureListMetadata {
        GestureListMetadata(trigger: trigger, replaceWith: nil, shortcutLabel: nil)
    }

    func testMatchingItemAndAssetCaches() {
        let item = UUID()
        let asset = UUID()
        let merged = GestureLoadedMetadataPolicy.mergeLoadedMetadata(
            existing: [:],
            loaded: [(itemId: item, assetId: asset, metadata: metadata("/wave"))],
            currentAssetIdByItemId: [item: asset]
        )
        XCTAssertEqual(merged[item]?.trigger, "/wave")
        XCTAssertTrue(
            GestureLoadedMetadataPolicy.shouldCacheLoadedMetadata(
                fetchedAssetId: asset,
                currentAssetId: asset
            )
        )
    }

    func testReplacedAssetIsNotOverwrittenByStaleLoad() {
        let item = UUID()
        let existing = [item: metadata("/new")]
        let merged = GestureLoadedMetadataPolicy.mergeLoadedMetadata(
            existing: existing,
            loaded: [(itemId: item, assetId: UUID(), metadata: metadata("/stale"))],
            currentAssetIdByItemId: [item: UUID()]
        )
        XCTAssertEqual(merged, existing)
    }

    func testRemovedItemIsNotResurrected() {
        let other = UUID()
        let existing = [other: metadata("/other")]
        let merged = GestureLoadedMetadataPolicy.mergeLoadedMetadata(
            existing: existing,
            loaded: [(itemId: UUID(), assetId: UUID(), metadata: metadata("/gone"))],
            currentAssetIdByItemId: [other: UUID()]
        )
        XCTAssertEqual(merged, existing)
        XCTAssertFalse(
            GestureLoadedMetadataPolicy.shouldCacheLoadedMetadata(
                fetchedAssetId: UUID(),
                currentAssetId: nil
            )
        )
    }

    func testBatchMergesOnlyStillMatchingEntries() {
        let itemA = UUID()
        let assetA = UUID()
        let itemB = UUID()
        let existing = [itemB: metadata("/current-b")]
        let merged = GestureLoadedMetadataPolicy.mergeLoadedMetadata(
            existing: existing,
            loaded: [
                (itemId: itemA, assetId: assetA, metadata: metadata("/a")),
                (itemId: itemB, assetId: UUID(), metadata: metadata("/stale-b")),
            ],
            currentAssetIdByItemId: [itemA: assetA, itemB: UUID()]
        )
        XCTAssertEqual(merged[itemA]?.trigger, "/a")
        XCTAssertEqual(merged[itemB]?.trigger, "/current-b")
        XCTAssertEqual(
            GestureLoadedMetadataPolicy.mergeLoadedMetadata(
                existing: existing,
                loaded: [],
                currentAssetIdByItemId: [:]
            ),
            existing
        )
    }
}

final class WorldGesturesQuickPlayLabelsTests: XCTestCase {
    private func templated(_ key: L10nKey) -> String {
        var value = "L:" + key.rawValue
        if key.rawValue.hasSuffix("_cd")
            || key.rawValue.contains("fallback")
            || key.rawValue.contains("hotkey")
            || key.rawValue.contains("matches")
            || key.rawValue.contains("sort_chip")
            || key.rawValue.contains("trigger_prefix") {
            value += " %1$@"
        }
        if key.rawValue.contains("section") {
            value += " (%1$lld)"
        }
        return value
    }

    func testResolveUsesLocalizedValues() {
        let labels = WorldGesturesQuickPlayLabels.resolve {
            templated($0)
        }
        XCTAssertEqual(
            labels.openManager,
            "L:world_gestures_open_manager"
        )
        XCTAssertEqual(labels.title, "L:world_gestures_title")
    }

    func testResolveDegradesPerFieldToEnglish() {
        let labels = WorldGesturesQuickPlayLabels.resolve {
            switch $0.rawValue {
            case "world_gestures_open_manager":
                return "  "
            case "world_gestures_title":
                return $0.rawValue
            case "world_gestures_play_cd":
                return "Play without placeholder"
            case "world_gestures_active_section":
                return "Active (%1$lld) (%1$lld)"
            default:
                return templated($0)
            }
        }
        let english = WorldGesturesQuickPlayLabels.english
        XCTAssertEqual(labels.openManager, english.openManager)
        XCTAssertEqual(labels.title, english.title)
        XCTAssertEqual(labels.playCd, english.playCd)
        XCTAssertEqual(
            labels.activeSection, english.activeSection
        )
        XCTAssertEqual(
            labels.enabledLabel,
            "L:world_gestures_enabled_label"
        )
    }

    func testEnglishDefaultsAndRenderHelpers() {
        let english = WorldGesturesQuickPlayLabels.english
        XCTAssertEqual(
            english.openManager, "Open Gestures manager"
        )
        XCTAssertEqual(
            english.activeSectionTitle(count: 3),
            "Active Gestures (3)"
        )
        XCTAssertEqual(
            english.inventorySectionTitle(count: 12),
            "Inventory Gestures (12)"
        )
        XCTAssertEqual(
            english.playCdLabel(name: "Wave"), "Play Wave"
        )
    }
}

final class WorldGesturesQuickPlayPolicyTests: XCTestCase {
    private func gesture(
        id: String, name: String, active: Bool,
        trigger: String? = nil, replaceWith: String? = nil,
        description: String = ""
    ) -> TextModeGesture {
        TextModeGesture(
            id: id, name: name, description: description,
            isActive: active, trigger: trigger,
            replaceWith: replaceWith
        )
    }

    func testSectionsAndMuteGating() {
        let all = [
            gesture(id: "a", name: "Wave", active: true),
            gesture(id: "b", name: "Bow", active: false),
        ]
        XCTAssertEqual(
            WorldGesturesQuickPlayPolicy
                .activeGestures(all).map(\.id), ["a"]
        )
        XCTAssertEqual(
            WorldGesturesQuickPlayPolicy
                .inventoryGestures(all).count, 2
        )
        XCTAssertTrue(WorldGesturesQuickPlayPolicy
            .showsDisabledBanner(gesturesEnabled: false))
        XCTAssertFalse(WorldGesturesQuickPlayPolicy
            .showsDisabledBanner(gesturesEnabled: true))
        XCTAssertFalse(WorldGesturesQuickPlayPolicy
            .playEnabled(gesturesEnabled: false))
        XCTAssertTrue(WorldGesturesQuickPlayPolicy
            .playEnabled(gesturesEnabled: true))
    }

    func testDisplayNameFallbacks() {
        let labels = WorldGesturesQuickPlayLabels.english
        XCTAssertEqual(
            WorldGesturesQuickPlayPolicy.displayName(
                gesture(id: "123456789", name: " Wave ",
                        active: true),
                labels: labels
            ),
            "Wave"
        )
        XCTAssertEqual(
            WorldGesturesQuickPlayPolicy.displayName(
                gesture(id: "123456789", name: " ",
                        active: true, trigger: "/wave"),
                labels: labels
            ),
            "/wave"
        )
        XCTAssertEqual(
            WorldGesturesQuickPlayPolicy.displayName(
                gesture(id: "123456789", name: "",
                        active: true),
                labels: labels
            ),
            "Gesture 12345678"
        )
    }

    func testSubtitles() {
        let labels = WorldGesturesQuickPlayLabels.english
        XCTAssertEqual(
            WorldGesturesQuickPlayPolicy.activeSubtitle(
                gesture(id: "a", name: "Wave", active: true,
                        trigger: "/wave",
                        replaceWith: "waves"),
                labels: labels
            ),
            "Trigger: /wave · waves"
        )
        XCTAssertEqual(
            WorldGesturesQuickPlayPolicy.inventorySubtitle(
                gesture(id: "b", name: "Bow", active: false),
                labels: labels
            ),
            "Inactive gesture"
        )
        XCTAssertEqual(
            WorldGesturesQuickPlayPolicy.inventorySubtitle(
                gesture(id: "b", name: "Bow", active: false,
                        description: "A bow"),
                labels: labels
            ),
            "A bow"
        )
    }
}

final class GesturesManagerMuteGatingTests: XCTestCase {
    func testManagerPlayAndBannerAreInverse() {
        // GesturesView binds the same policy as the
        // quick-play sheet: muted shows the banner and
        // disables Play; enabled hides it and allows Play.
        XCTAssertTrue(WorldGesturesQuickPlayPolicy
            .showsDisabledBanner(gesturesEnabled: false))
        XCTAssertFalse(WorldGesturesQuickPlayPolicy
            .playEnabled(gesturesEnabled: false))
        XCTAssertFalse(WorldGesturesQuickPlayPolicy
            .showsDisabledBanner(gesturesEnabled: true))
        XCTAssertTrue(WorldGesturesQuickPlayPolicy
            .playEnabled(gesturesEnabled: true))
    }
}

/// Session 1872 (iOS): gesture/notecard/landmark/LSL
/// sentinel refusal (Android 691e2e19).
/// Session 1907 (Android 103ab259): default-avatar
/// joins both gesture sentinel lists below.
final class Session1872SentinelTests: XCTestCase {
    private var sentinels: [UUID] {
        [
            AvatarTextureSlots.nullId,
            AvatarTextureSlots.blankId,
            AvatarTextureSlots.imgInvisible,
            AvatarTextureSlots.imgTransparent,
            AvatarTextureSlots.imgDefaultAvatar,
            AvatarTextureSlots.bomHead,
            AvatarTextureSlots.bomAux3,
        ]
    }

    func test1872MayFetchRefusesEverySentinelClass() {
        let ordinary = UUID(uuidString:
            "00000000-0000-0000-0000-000000000187")!
        for id in sentinels {
            XCTAssertFalse(
                CapabilityAssetSentinelPolicy.mayFetch(id: id), "\(id)")
            XCTAssertFalse(
                CapabilityAssetSentinelPolicy.mayRequest(
                    id: id, forceRetry: true), "\(id)")
        }
        XCTAssertTrue(
            CapabilityAssetSentinelPolicy.mayFetch(id: ordinary))
    }

    @MainActor
    func test1872SentinelFetchesRefuseBeforeSession() async {
        let store = CommerceInventoryStore()
        var playHandlerCalled = false
        store.onPlayGestureAsset = { _ in
            playHandlerCalled = true
            return true
        }
        for id in sentinels {
            let landmark = await store.fetchLandmarkAsset(assetId: id)
            XCTAssertNil(landmark, "\(id)")
            do {
                _ = try await store.fetchGestureAsset(assetId: id)
                XCTFail("sentinel gesture fetch must throw: \(id)")
            } catch {
                XCTAssertTrue(
                    String(describing: error).contains("unsupportedVerb"),
                    "\(id): \(error)")
            }
            XCTAssertFalse(
                store.playGestureAsset(assetId: id.uuidString), "\(id)")
        }
        XCTAssertFalse(playHandlerCalled)
        var notecardError: Error?
        store.fetchNotecard(assetId: AvatarTextureSlots.blankId) { _, error in
            notecardError = error
        }
        XCTAssertTrue(
            String(describing: notecardError)
                .contains("no readable asset ID"))
        var notecardTextError: Error?
        store.fetchNotecardText(assetId: AvatarTextureSlots.bomHead) { _, error in
            notecardTextError = error
        }
        XCTAssertTrue(
            String(describing: notecardTextError)
                .contains("no readable asset ID"))
    }
}

/// Session 1890 (Android a830c4a5): sentinel animation /
/// sound steps skipped at execution (live + local
/// preview), real steps still fire.
final class Session1890GestureStepSentinelTests: XCTestCase {
    func testSentinelAnimAndSoundStepsSkippedRealKept() {
        // Android GesturePlaybackSessionTest vectors.
        let sentinels = [
            AvatarTextureSlots.nullId,
            AvatarTextureSlots.blankId,
            AvatarTextureSlots.imgInvisible,
            AvatarTextureSlots.imgDefaultAvatar,
            AvatarTextureSlots.bomHead,
            AvatarTextureSlots.bomAux3,
        ]
        let realAnim = UUID()
        let realSound = UUID()
        var steps: [GestureStep] = []
        for sentinel in sentinels {
            steps.append(GestureStep(kind: .animation(
                name: "sentinel-anim", assetId: sentinel,
                stop: false)))
            steps.append(GestureStep(kind: .sound(
                name: "sentinel-sound", assetId: sentinel,
                flags: 0)))
        }
        steps.append(GestureStep(kind: .animation(
            name: "wave", assetId: realAnim, stop: false)))
        steps.append(GestureStep(kind: .sound(
            name: "chime", assetId: realSound, flags: 0)))
        steps.append(GestureStep(kind: .chat(
            text: "hi", flags: 0)))
        steps.append(GestureStep(kind: .wait(
            seconds: 1, waitForTime: true,
            waitForAnimations: false)))

        let executable =
            GestureStepExecutionPolicy.executableSteps(steps)
        XCTAssertEqual(executable.count, 4)
        XCTAssertEqual(
            GestureStepExecutionPolicy
                .localPreviewSoundAssetIds(steps),
            [realSound])
        for sentinel in sentinels {
            XCTAssertTrue(GestureStepExecutionPolicy
                .isSentinelStepAssetId(sentinel), "\(sentinel)")
        }
        XCTAssertFalse(GestureStepExecutionPolicy
            .isSentinelStepAssetId(realAnim))
        // Transparent is not in Android's gesture set.
        XCTAssertFalse(GestureStepExecutionPolicy
            .isSentinelStepAssetId(
                AvatarTextureSlots.imgTransparent))
    }
}

/// Session 1891: gesture step-execution host (Android
/// executeGestureSteps live + local preview semantics).
@MainActor
final class Session1891GestureStepHostTests: XCTestCase {
    private let realAnim = UUID(
        uuidString: "11111111-1111-4111-8111-111111111111")!
    private let realSound = UUID(
        uuidString: "22222222-2222-4222-8222-222222222222")!

    func testLiveSkipsSentinelsTracksWaitsCaps() async throws {
        var events: [String] = []
        var waits: [(Int, [UUID])] = []
        var sinks = GestureStepExecutionHost.Sinks()
        sinks.animation = { id, start in
            events.append("anim \(id) \(start)")
        }
        sinks.sound = { events.append("sound \($0)") }
        sinks.chat = { events.append("chat \($0)") }
        sinks.wait = { delay, anims in
            waits.append((delay, anims))
            return true
        }
        let steps = [
            GestureStep(kind: .animation(
                name: "bom", assetId: AvatarTextureSlots.bomHead,
                stop: false)),
            GestureStep(kind: .animation(
                name: "wave", assetId: realAnim, stop: false)),
            GestureStep(kind: .sound(
                name: "blank",
                assetId: AvatarTextureSlots.blankId, flags: 0)),
            GestureStep(kind: .sound(
                name: "chime", assetId: realSound, flags: 0)),
            GestureStep(kind: .chat(text: "/1 hi", flags: 0)),
            GestureStep(kind: .wait(
                seconds: 999, waitForTime: true,
                waitForAnimations: true)),
            GestureStep(kind: .animation(
                name: "wave", assetId: realAnim, stop: true)),
        ]
        try await GestureStepExecutionHost.execute(
            steps: steps, sinks: sinks)
        XCTAssertEqual(events, [
            "anim \(realAnim) true",
            "sound \(realSound)",
            "chat /1 hi",
            "anim \(realAnim) false",
        ])
        XCTAssertEqual(waits.count, 1)
        XCTAssertEqual(waits.first?.0, 30_000)
        XCTAssertEqual(waits.first?.1, [realAnim])
    }

    func testLiveDisconnectedAndCancellationStopsStarted()
        async {
        var events: [String] = []
        var sinks = GestureStepExecutionHost.Sinks()
        sinks.animation = { id, start in
            events.append("anim \(id) \(start)")
        }
        sinks.isConnected = { false }
        try? await GestureStepExecutionHost.execute(
            steps: [GestureStep(kind: .animation(
                name: "wave", assetId: realAnim,
                stop: false))],
            sinks: sinks)
        XCTAssertEqual(events, [])

        sinks.isConnected = { true }
        sinks.wait = { _, _ in throw CancellationError() }
        do {
            try await GestureStepExecutionHost.execute(
                steps: [
                    GestureStep(kind: .animation(
                        name: "wave", assetId: realAnim,
                        stop: false)),
                    GestureStep(kind: .wait(
                        seconds: 5, waitForTime: true,
                        waitForAnimations: false)),
                ],
                sinks: sinks)
            XCTFail("cancellation must rethrow")
        } catch is CancellationError {
            XCTAssertEqual(events, [
                "anim \(realAnim) true",
                "anim \(realAnim) false",
            ])
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }

    func testLocalPreviewSkipsAnimTrimsChatAlwaysStops()
        async throws {
        var events: [String] = []
        var delays: [Int] = []
        var sinks = GestureStepExecutionHost.Sinks()
        sinks.animation = { _, _ in events.append("anim") }
        sinks.sound = { _ in events.append("live-sound") }
        sinks.localSound = { events.append("sound \($0)") }
        sinks.localChat = { events.append("chat \($0)") }
        sinks.stopLocalPreview = { events.append("stop") }
        sinks.wait = { delay, _ in
            delays.append(delay)
            return true
        }
        try await GestureStepExecutionHost.execute(
            steps: [
                GestureStep(kind: .animation(
                    name: "wave", assetId: realAnim,
                    stop: false)),
                GestureStep(kind: .sound(
                    name: "bom",
                    assetId: AvatarTextureSlots.bomAux3,
                    flags: 0)),
                GestureStep(kind: .sound(
                    name: "chime", assetId: realSound,
                    flags: 0)),
                GestureStep(kind: .chat(
                    text: "  hello  ", flags: 0)),
                GestureStep(kind: .chat(
                    text: "   ", flags: 0)),
                GestureStep(kind: .wait(
                    seconds: 999, waitForTime: true,
                    waitForAnimations: true)),
            ],
            localOnly: true,
            sinks: sinks)
        XCTAssertEqual(events, [
            "sound \(realSound)", "chat hello", "stop",
        ])
        XCTAssertEqual(delays, [15_000])
    }
}

/// Mirror cycle 1017: playGesture/playGestureAsset fall
/// back to fetch + s1891 step host when no session-bridge
/// player is wired; handler keeps precedence, sentinel
/// and disconnected refuse without fetching.
final class Mirror1017GesturePlayWiringTests: XCTestCase {
    private let assetId = UUID(
        uuidString: "11111111-2222-4333-8444-555555555555")!
    private let animId = UUID(
        uuidString: "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")!
    private let soundId = UUID(
        uuidString: "12345678-1234-4234-8234-123456789abc")!

    @MainActor
    func testFetchAndExecuteStepsThroughSinks() async {
        let store = CommerceInventoryStore()
        store.bindSession(
            gridKey: "agni", name: "Tester Resident",
            agentId: UUID())
        store.applyCapabilities([
            "ViewerAsset":
                "https://sim.secondlife.com/cap/viewer-asset",
        ])
        let document = GestureAsset(steps: [
            GestureStep(kind: .animation(
                name: "wave", assetId: animId, stop: false)),
            GestureStep(kind: .sound(
                name: "chime", assetId: soundId, flags: 0)),
            GestureStep(kind: .chat(
                text: "/1 hi", flags: 0)),
            GestureStep(kind: .animation(
                name: "wave", assetId: animId, stop: true)),
        ])
        var fetched: [UUID] = []
        store.onFetchGestureAsset = { id, _, _ in
            fetched.append(id)
            return GestureAssetCodec.serialize(document)
        }
        var events: [String] = []
        store.onStartAnimation = { events.append("start \($0)") }
        store.onStopAnimation = { events.append("stop \($0)") }
        store.onGestureSoundTrigger = {
            events.append("sound \($0)")
        }
        store.onGestureChat = { events.append("chat \($0)") }
        let played = await store.playGestureAsset(
            assetId: assetId)
        XCTAssertTrue(played)
        XCTAssertEqual(fetched, [assetId])
        XCTAssertEqual(events, [
            "start \(animId.uuidString)",
            "sound \(soundId)",
            "chat /1 hi",
            "stop \(animId.uuidString)",
        ])
    }

    @MainActor
    func testSentinelAndDisconnectedRefuseWithoutFetch()
        async {
        let store = CommerceInventoryStore()
        var fetchCount = 0
        store.onFetchGestureAsset = { _, _, _ in
            fetchCount += 1
            return Data()
        }
        // Disconnected: ordinary and sentinel both refuse.
        let offline = await store.playGestureAsset(
            assetId: assetId)
        XCTAssertFalse(offline)
        store.bindSession(
            gridKey: "agni", name: "Tester Resident",
            agentId: UUID())
        store.applyCapabilities([
            "ViewerAsset":
                "https://sim.secondlife.com/cap/viewer-asset",
        ])
        let sentinel = await store.playGestureAsset(
            assetId: AvatarTextureSlots.bomHead)
        XCTAssertFalse(sentinel)
        XCTAssertEqual(fetchCount, 0)
    }

    @MainActor
    func testSyncHandlerPrecedenceAndUnwiredRefusal() {
        let store = CommerceInventoryStore()
        // Unwired and disconnected: sync play refuses.
        XCTAssertFalse(store.playGestureAsset(
            assetId: assetId.uuidString))
        XCTAssertFalse(store.playGesture(
            itemId: assetId.uuidString))
        var handlerCalls: [String] = []
        store.onPlayGestureAsset = { id in
            handlerCalls.append(id)
            return true
        }
        XCTAssertTrue(store.playGestureAsset(
            assetId: assetId.uuidString))
        XCTAssertEqual(handlerCalls, [assetId.uuidString])
    }
}

/// Session 1893: gestures-enabled mute gate lifted to
/// CommerceInventoryStore - muted play refuses at every
/// entry point (bridge handler, sync fallback, async
/// fetch-and-execute) with no handler call and no fetch;
/// absent key defaults on, matching Android.
final class Session1893GestureMuteGateTests: XCTestCase {
    private let assetId = UUID(
        uuidString: "11111111-2222-4333-8444-555555555555")!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "Session1893GestureMuteGateTests"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    @MainActor
    func testAbsentKeyDefaultsOnAndSetterPersists() {
        let store = CommerceInventoryStore()
        store.gesturesEnabledDefaults = defaults
        XCTAssertTrue(store.gesturesEnabled)
        store.gesturesEnabled = false
        XCTAssertFalse(store.gesturesEnabled)
        XCTAssertEqual(
            defaults.object(
                forKey: CommerceInventoryStore
                    .gesturesEnabledDefaultsKey) as? Bool,
            false)
        store.gesturesEnabled = true
        XCTAssertTrue(store.gesturesEnabled)
    }

    @MainActor
    func testMutedSyncPlayRefusesBeforeHandler() {
        let store = CommerceInventoryStore()
        store.gesturesEnabledDefaults = defaults
        store.gesturesEnabled = false
        var handlerCalls: [String] = []
        store.onPlayGesture = { id in
            handlerCalls.append(id)
            return true
        }
        store.onPlayGestureAsset = { id in
            handlerCalls.append(id)
            return true
        }
        XCTAssertFalse(store.playGesture(
            itemId: assetId.uuidString))
        XCTAssertFalse(store.playGestureAsset(
            assetId: assetId.uuidString))
        XCTAssertEqual(handlerCalls, [])
        // Unmuted: handler precedence is restored.
        store.gesturesEnabled = true
        XCTAssertTrue(store.playGestureAsset(
            assetId: assetId.uuidString))
        XCTAssertEqual(handlerCalls, [assetId.uuidString])
    }

    @MainActor
    func testMutedAsyncPlayRefusesWithoutFetch() async {
        let store = CommerceInventoryStore()
        store.gesturesEnabledDefaults = defaults
        store.gesturesEnabled = false
        store.bindSession(
            gridKey: "agni", name: "Tester Resident",
            agentId: UUID())
        store.applyCapabilities([
            "ViewerAsset":
                "https://sim.secondlife.com/cap/viewer-asset",
        ])
        var fetchCount = 0
        store.onFetchGestureAsset = { _, _, _ in
            fetchCount += 1
            return Data()
        }
        let played = await store.playGestureAsset(
            assetId: assetId)
        XCTAssertFalse(played)
        XCTAssertEqual(fetchCount, 0)
    }
}

/// Session 1895: gesture chat-step sink resolution
/// (Android LocalChatCommandParser + canSendChat vectors).
final class Session1895GestureChatSinkTests: XCTestCase {
    private func resolve(
        _ text: String, sendchatRestricted: Bool = false
    ) -> GestureChatStepPolicy.Resolved? {
        var store = RlvaRestrictionStore(enabled: true)
        if sendchatRestricted {
            _ = store.handle(
                object: UUID(
                    uuidString:
                        "11111111-1111-1111-1111-111111111111")!,
                behaviour: "sendchat", option: "", param: "n")
        }
        return GestureChatStepPolicy.resolveLiveChat(
            text, canSendChat: {
                store.canSendChat(channel: $0)
            })
    }

    func testPlainAndEmoteAndUnknownStayChannelZero() {
        XCTAssertEqual(
            resolve("  Hello world  "),
            .init(message: "Hello world", chatType: 1,
                  channel: 0))
        XCTAssertEqual(
            resolve("/me waves hello"),
            .init(message: "/me waves hello", chatType: 1,
                  channel: 0))
        XCTAssertEqual(
            resolve("/unknown arg"),
            .init(message: "/unknown arg", chatType: 1,
                  channel: 0))
    }

    func testChannelAndRangePrefixes() {
        XCTAssertEqual(
            resolve("/1 dance"),
            .init(message: "dance", chatType: 1, channel: 1))
        XCTAssertEqual(
            resolve("/-42   reset hud  "),
            .init(message: "reset hud", chatType: 1,
                  channel: -42))
        XCTAssertEqual(
            resolve("/SHOUT   LOUD  "),
            .init(message: "LOUD", chatType: 2, channel: 0))
        XCTAssertEqual(
            resolve("/whisper secret"),
            .init(message: "secret", chatType: 0, channel: 0))
        XCTAssertEqual(
            resolve("/Say normal"),
            .init(message: "normal", chatType: 1, channel: 0))
    }

    func testBarePrefixesAndBlankResolveNil() {
        for text in ["", "   ", "/1", "/-42", "/shout",
                     "/whisper", "/say"] {
            XCTAssertNil(resolve(text), text)
        }
    }

    func testSendchatRestrictsChannelZeroOnly() {
        XCTAssertNil(resolve("hello",
                             sendchatRestricted: true))
        XCTAssertNil(resolve("/shout hello",
                             sendchatRestricted: true))
        XCTAssertEqual(
            resolve("/5 hello", sendchatRestricted: true),
            .init(message: "hello", chatType: 1, channel: 5))
        XCTAssertEqual(
            resolve("/-1 hello", sendchatRestricted: true),
            .init(message: "hello", chatType: 1, channel: -1))
    }

    func testLocalPreviewRendering() {
        XCTAssertEqual(
            GestureChatStepPolicy.localPreviewText(
                "/shout hi there"), "hi there")
        XCTAssertEqual(
            GestureChatStepPolicy.localPreviewText(
                "  plain  "), "plain")
        XCTAssertNil(
            GestureChatStepPolicy.localPreviewText("/1"))
        XCTAssertNil(
            GestureChatStepPolicy.localPreviewText("   "))
    }
}

/// Session 1995 (Android d7074bcc): re-drive gesture
/// hydration when reactivated with a newer asset
/// mid-fetch.
final class Session1995GestureFetchRedriveTests:
    XCTestCase
{
    private let item = UUID(
        uuidString: "11111111-2222-4333-8444-555555555555")!
    private let otherItem = UUID(
        uuidString: "22222222-3333-4444-8555-666666666666")!
    private let oldAsset = UUID(
        uuidString: "33333333-4444-4555-8666-777777777777")!
    private let newAsset = UUID(
        uuidString: "44444444-5555-4666-8777-888888888888")!

    private func entry(
        itemId: UUID? = nil,
        assetId: UUID? = nil,
        name: String = "Wave Hello",
        loaded: Bool = false
    ) -> GestureFetchRedrivePolicy.ActiveEntry {
        .init(
            itemId: itemId ?? item,
            assetId: assetId ?? newAsset,
            name: name,
            loaded: loaded)
    }

    private func redrive(
        fetched: UUID? = nil,
        entries: [GestureFetchRedrivePolicy.ActiveEntry]? = nil,
        claimed: Set<UUID> = []
    ) -> GestureFetchRedrivePolicy.Redrive? {
        GestureFetchRedrivePolicy.redriveAfterFetch(
            itemId: item,
            fetchedAssetId: fetched ?? oldAsset,
            activeEntries: entries ?? [entry()],
            claimedItemIds: claimed)
    }

    func testNewerAssetMidFetchRedrivesOnce() {
        XCTAssertEqual(
            redrive(),
            .init(
                itemId: item, assetId: newAsset,
                name: "Wave Hello"))
    }

    func testSameAssetCompletionNeverRedrives() {
        // A failed fetch of the current asset must
        // not loop.
        XCTAssertNil(redrive(fetched: newAsset))
    }

    func testLoadedOrDeactivatedEntryOwesNothing() {
        XCTAssertNil(redrive(entries: [entry(loaded: true)]))
        XCTAssertNil(redrive(entries: []))
        XCTAssertNil(
            redrive(entries: [entry(itemId: otherItem)]))
    }

    func testSentinelAssetNeverRedrives() {
        for sentinel in [
            AvatarTextureSlots.nullId,
            AvatarTextureSlots.blankId,
            AvatarTextureSlots.imgDefaultAvatar,
            AvatarTextureSlots.bomHead,
        ] {
            XCTAssertNil(
                redrive(entries: [entry(assetId: sentinel)]),
                "\(sentinel)")
        }
    }

    func testHeldClaimBlocksRedrive() {
        XCTAssertNil(redrive(claimed: [item]))
        XCTAssertNotNil(redrive(claimed: [otherItem]))
    }

    func testFirstMatchWinsAndChainTerminates() {
        let newer = UUID(
            uuidString: "55555555-6666-4777-8888-999999999999")!
        let entries = [
            entry(), entry(assetId: newer, name: "Newer"),
        ]
        XCTAssertEqual(
            redrive(entries: entries)?.assetId, newAsset)
        // The re-driven fetch completes: same asset,
        // no loop; a further replacement during it
        // chains exactly once.
        XCTAssertNil(
            redrive(fetched: newAsset, entries: [entry()]))
        XCTAssertEqual(
            redrive(
                fetched: newAsset,
                entries: [entry(assetId: newer)])?.assetId,
            newer)
    }
}
