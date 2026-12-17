// LiveTaskInventoryAndLSLEditorTests.swift — Unit tests for
// LiveTaskInventoryGateway, expanded LinkpointBaseCapabilities probes,
// CommerceInventoryStore task-inventory & Quick Unpacker wiring,
// LSLEditorRules dirty/discard/permission logic, and
// SimulatorConnectionGatePolicy gating on Surface.lslEditor.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LiveTaskInventoryAndLSLEditorTests: XCTestCase {
    // MARK: - LiveTaskInventoryGateway

    func testLiveTaskInventoryGatewayHandlesDisconnectedAndMissingCapabilities() {
        var connected = false
        var supportsRead = false
        var supportsCopy = false
        var supportsRemove = false
        let sampleItem = ShoppingTaskItem(
            itemId: UUID(),
            name: "Chair Script",
            assetType: 10,
            typeLabel: "Script",
            nextOwnerMask: 0x0000_8000
        )

        let gateway = LiveTaskInventoryGateway(
            hasSessionProvider: { connected },
            supportsReadProvider: { supportsRead },
            supportsCopyProvider: { supportsCopy },
            supportsRemoveProvider: { supportsRemove },
            cachedContentsProvider: { _ in [sampleItem] },
            requestContentsHandler: { _ in true },
            copyToInventoryHandler: { _ in .succeeded("Copied all") },
            copyAndWearHandler: { _ in .succeeded("Copied & worn") },
            copyItemHandler: { _, item in .succeeded("Copied \(item.name)") },
            removeItemHandler: { _, item in .succeeded("Removed \(item.name)") }
        )

        // Disconnected
        XCTAssertEqual(gateway.capabilityStatus, .unavailable)
        XCTAssertNil(gateway.cachedContents(localId: 100, hasSession: false))
        XCTAssertEqual(gateway.requestContents(localId: 100, hasSession: false), .unavailable)
        XCTAssertEqual(gateway.copyToInventory(localId: 100, hasSession: false), .noSession)
        XCTAssertEqual(gateway.copyAndWear(localId: 100, hasSession: false), .noSession)
        XCTAssertEqual(gateway.copyItem(localId: 100, item: sampleItem, hasSession: false), .noSession)
        XCTAssertEqual(gateway.removeItem(localId: 100, item: sampleItem, hasSession: false), .noSession)

        // Connected without capabilities -> pendingBase per verb
        connected = true
        XCTAssertEqual(gateway.capabilityStatus, .pendingBase)
        XCTAssertEqual(gateway.cachedContents(localId: 100, hasSession: true), [])
        XCTAssertEqual(gateway.requestContents(localId: 100, hasSession: true), .pendingBase)
        if case .pendingBase = gateway.copyToInventory(localId: 100, hasSession: true) {
            // expected
        } else {
            XCTFail("Expected pendingBase when copy capability is absent")
        }
        if case .pendingBase = gateway.removeItem(localId: 100, item: sampleItem, hasSession: true) {
            // expected
        } else {
            XCTFail("Expected pendingBase when remove capability is absent")
        }

        // Read-only live -> read succeeds, copy/remove still pendingBase
        supportsRead = true
        XCTAssertEqual(gateway.capabilityStatus, .available)
        XCTAssertEqual(gateway.cachedContents(localId: 100, hasSession: true), [sampleItem])
        XCTAssertEqual(gateway.requestContents(localId: 100, hasSession: true), .available)
        if case .pendingBase = gateway.copyItem(localId: 100, item: sampleItem, hasSession: true) {
            // expected
        } else {
            XCTFail("Expected pendingBase when copy capability is absent")
        }

        // All live
        supportsCopy = true
        supportsRemove = true
        XCTAssertEqual(gateway.copyToInventory(localId: 100, hasSession: true), .succeeded("Copied all"))
        XCTAssertEqual(gateway.copyAndWear(localId: 100, hasSession: true), .succeeded("Copied & worn"))
        XCTAssertEqual(gateway.copyItem(localId: 100, item: sampleItem, hasSession: true), .succeeded("Copied Chair Script"))
        XCTAssertEqual(gateway.removeItem(localId: 100, item: sampleItem, hasSession: true), .succeeded("Removed Chair Script"))
    }

    // MARK: - LinkpointBaseCapabilities Probes

    func testLinkpointBaseCapabilitiesProbesGranularTaskInventoryAndScriptSelectors() {
        XCTAssertFalse(LinkpointBaseCapabilities.none.taskInventoryRead)
        XCTAssertFalse(LinkpointBaseCapabilities.none.taskInventoryCopy)
        XCTAssertFalse(LinkpointBaseCapabilities.none.taskInventoryRemove)
        XCTAssertFalse(LinkpointBaseCapabilities.none.taskInventoryInsert)
        XCTAssertFalse(LinkpointBaseCapabilities.none.scriptControl)
        XCTAssertFalse(LinkpointBaseCapabilities.none.scriptCompile)

        XCTAssertTrue(LinkpointBaseCapabilities.allLive.taskInventoryRead)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.taskInventoryCopy)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.taskInventoryRemove)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.taskInventoryInsert)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.scriptControl)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.scriptCompile)

        let readOnly = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "requestTaskInventoryLocalId:" },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(readOnly.taskInventory)
        XCTAssertTrue(readOnly.taskInventoryRead)
        XCTAssertFalse(readOnly.taskInventoryCopy)
        XCTAssertFalse(readOnly.taskInventoryRemove)
        XCTAssertFalse(readOnly.taskInventoryInsert)
        XCTAssertFalse(readOnly.scriptControl)
        XCTAssertFalse(readOnly.scriptCompile)

        let removeOnly = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "removeTaskInventoryItemLocalId:itemId:" },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(removeOnly.taskInventory)
        XCTAssertTrue(removeOnly.taskInventoryRemove)
        XCTAssertFalse(removeOnly.taskInventoryRead)
        XCTAssertFalse(removeOnly.taskInventoryCopy)

        let insertOnly = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "rezScriptAsyncLocalId:name:source:running:mono:completionHandler:" },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(insertOnly.taskInventory)
        XCTAssertTrue(insertOnly.taskInventoryInsert)
        XCTAssertFalse(insertOnly.scriptCompile)

        let scriptCaps = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: {
                $0 == "resetScriptLocalId:itemId:"
                    || $0 == "updateScriptTaskLocalId:itemId:source:running:mono:completionHandler:"
            },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(scriptCaps.scriptControl)
        XCTAssertTrue(scriptCaps.scriptCompile)
        XCTAssertFalse(scriptCaps.taskInventory)
    }

    // MARK: - CommerceInventoryStore Task Inventory & Script Operations

    @MainActor
    func testCommerceInventoryStoreTaskInventoryRemoveInsertAndScriptFlow() async {
        let scriptId = UUID()
        let notecardId = UUID()
        var remoteEntries: [TaskInventoryEntry] = [
            TaskInventoryEntry(
                id: scriptId,
                name: "Door Script",
                assetType: 10,
                canCopy: true,
                isScript: true,
                ownerMask: 0x7FFF_FFFF
            ),
            TaskInventoryEntry(
                id: notecardId,
                name: "Read Me",
                assetType: 7,
                canCopy: true,
                isScript: false,
                ownerMask: 0x7FFF_FFFF
            ),
        ]

        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Scripter Resident", agentId: UUID())
        store.setBaseCapabilities(.allLive)
        store.onRequestTaskInventory = { _ in true }
        store.onTaskInventoryItems = { _ in remoteEntries }
        store.onRemoveTaskInventoryItem = { _, itemId in
            remoteEntries.removeAll { $0.id == itemId }
            return true
        }
        store.onInsertTaskInventoryItem = { _, itemId in
            remoteEntries.append(
                TaskInventoryEntry(
                    id: itemId,
                    name: "Added Texture",
                    assetType: 0,
                    canCopy: true,
                    isScript: false
                )
            )
            return true
        }
        store.onSaveCompileScript = { _, _, running, mono in
            .succeeded(logLines: ["Compile successful."], running: running, mono: mono)
        }
        store.onResetScript = { _, _ in true }
        store.onSetScriptRunning = { _, _, _ in true }

        let initial = await store.loadTaskInventory(localId: 501)
        XCTAssertEqual(initial?.count, 2)

        let removed = await store.removeTaskInventoryItem(localId: 501, itemId: notecardId)
        XCTAssertTrue(removed)
        XCTAssertEqual(store.taskInventoryByLocalId[501]?.map(\.itemId), [scriptId])

        let insertedId = UUID()
        let inserted = await store.insertTaskInventoryItem(localId: 501, itemId: insertedId)
        XCTAssertTrue(inserted)
        XCTAssertEqual(store.taskInventoryByLocalId[501]?.count, 2)

        let scriptItem = ShoppingTaskItem(
            itemId: scriptId,
            name: "Door Script",
            assetType: 10,
            typeLabel: "Script",
            nextOwnerMask: 0x0000_8000,
            ownerMask: 0x7FFF_FFFF
        )
        let target = LSLEditorTarget.objectScript(localId: 501, objectName: "Front Door", item: scriptItem)
        let compileResult = await store.saveAndCompileScript(
            target: target,
            source: LSLEditorRules.defaultNewScriptSource,
            running: true,
            mono: true
        )
        XCTAssertEqual(compileResult, .succeeded(logLines: ["Compile successful."], running: true, mono: true))

        let runningUpdated = await store.setScriptRunning(localId: 501, itemId: scriptId, running: false)
        XCTAssertTrue(runningUpdated)
        let resetOk = await store.resetScript(localId: 501, itemId: scriptId)
        XCTAssertTrue(resetOk)

        // Read-only script rejects saveAndCompileScript
        let readOnlyItem = ShoppingTaskItem(
            itemId: scriptId,
            name: "Locked Script",
            assetType: 10,
            typeLabel: "Script",
            nextOwnerMask: 0,
            ownerMask: 0
        )
        let readOnlyTarget = LSLEditorTarget.objectScript(localId: 501, objectName: "Front Door", item: readOnlyItem)
        let denied = await store.saveAndCompileScript(
            target: readOnlyTarget,
            source: "// blocked",
            running: true,
            mono: true
        )
        XCTAssertFalse(denied.didSucceed)
    }

    @MainActor
    func testQuickUnpackerSupportsLiveTaskInventoryGateway() {
        let item = ShoppingTaskItem(
            itemId: UUID(),
            name: "Shoes",
            assetType: 5,
            typeLabel: "Clothing",
            nextOwnerMask: 0x0000_8000
        )
        let gateway = LiveTaskInventoryGateway(
            hasSessionProvider: { true },
            cachedContentsProvider: { _ in [item] },
            requestContentsHandler: { _ in true },
            copyToInventoryHandler: { _ in .succeeded("Copied") },
            copyAndWearHandler: { _ in .succeeded("Worn") },
            copyItemHandler: { _, _ in .succeeded("Copied item") },
            removeItemHandler: { _, _ in .succeeded("Removed item") }
        )
        let store = CommerceInventoryStore(taskInventoryGateway: gateway)
        store.onRezInventoryItem = { _, _, done in done(nil) }
        store.onRezzedObjectCandidates = { [] }
        store.onCreateInventoryFolderReturningId = { _, _, done in done(UUID(), nil) }
        store.onDeleteObject = { _, _ in true }

        XCTAssertTrue(store.supportsQuickUnpack)
        XCTAssertTrue(store.supportsBoxUnpacking)
    }

    // MARK: - LSLEditorRules & SimulatorConnectionGatePolicy for Surface.lslEditor

    func testLSLEditorRulesByteCountDirtyAndDiscardLogic() {
        let ascii = "default { state_entry() {} }"
        XCTAssertEqual(LSLEditorRules.byteCount(ascii), ascii.utf8.count)
        let unicode = "// 🚀 日本語"
        XCTAssertEqual(LSLEditorRules.byteCount(unicode), unicode.utf8.count)
        XCTAssertGreaterThan(LSLEditorRules.byteCount(unicode), unicode.count)

        XCTAssertFalse(LSLEditorRules.isDirty(source: ascii, initialSource: ascii))
        XCTAssertFalse(LSLEditorRules.shouldConfirmDiscard(source: ascii, initialSource: ascii))
        XCTAssertFalse(LSLEditorRules.shouldPreventInteractiveDismiss(
            source: ascii,
            initialSource: ascii,
            compiling: false
        ))

        let edited = ascii + "\n// edited"
        XCTAssertTrue(LSLEditorRules.isDirty(source: edited, initialSource: ascii))
        XCTAssertTrue(LSLEditorRules.shouldConfirmDiscard(source: edited, initialSource: ascii))
        XCTAssertTrue(LSLEditorRules.shouldPreventInteractiveDismiss(
            source: edited,
            initialSource: ascii,
            compiling: false
        ))
        XCTAssertTrue(LSLEditorRules.shouldPreventInteractiveDismiss(
            source: ascii,
            initialSource: ascii,
            compiling: true
        ))
    }

    func testLSLEditorConnectionGatingDisablesMutatingControlsAndKeepsLocalInputAndCloseActive() {
        let nonConnectedStates: [SimulatorConnectionGatePolicy.ConnectionState] = [
            .disconnected,
            .connecting,
            .reconnecting,
            .loggingOut,
        ]

        for state in nonConnectedStates {
            XCTAssertFalse(LSLEditorRules.canSaveAndCompile(
                isModifiable: true,
                loading: false,
                compiling: false,
                capabilityAvailable: true,
                connectionState: state,
                scene: .active
            ))
            XCTAssertFalse(LSLEditorRules.canToggleRunning(
                isObjectScript: true,
                isModifiable: true,
                loading: false,
                busy: false,
                capabilityAvailable: true,
                connectionState: state,
                scene: .active
            ))
            XCTAssertFalse(LSLEditorRules.canToggleMono(
                isModifiable: true,
                loading: false,
                busy: false,
                capabilityAvailable: true,
                connectionState: state,
                scene: .active
            ))
            XCTAssertFalse(LSLEditorRules.canResetScript(
                isObjectScript: true,
                isModifiable: true,
                loading: false,
                busy: false,
                capabilityAvailable: true,
                connectionState: state,
                scene: .active
            ))

            // Local text editing and Close remain enabled during reconnects/disconnects
            XCTAssertTrue(LSLEditorRules.canEditLocalText(
                isModifiable: true,
                loading: false,
                connectionState: state,
                scene: .active
            ))
            XCTAssertTrue(LSLEditorRules.canCloseSheet(
                compiling: false,
                connectionState: state,
                scene: .active
            ))
            XCTAssertNotNil(SimulatorConnectionGatePolicy.banner(state: state, scene: .active))
        }

        // Connected + active enables all mutating controls for modifiable scripts
        XCTAssertTrue(LSLEditorRules.canSaveAndCompile(
            isModifiable: true,
            loading: false,
            compiling: false,
            capabilityAvailable: true,
            connectionState: .connected,
            scene: .active
        ))
        XCTAssertTrue(LSLEditorRules.canToggleRunning(
            isObjectScript: true,
            isModifiable: true,
            loading: false,
            busy: false,
            capabilityAvailable: true,
            connectionState: .connected,
            scene: .active
        ))
        XCTAssertTrue(LSLEditorRules.canToggleMono(
            isModifiable: true,
            loading: false,
            busy: false,
            capabilityAvailable: true,
            connectionState: .connected,
            scene: .active
        ))
        XCTAssertTrue(LSLEditorRules.canResetScript(
            isObjectScript: true,
            isModifiable: true,
            loading: false,
            busy: false,
            capabilityAvailable: true,
            connectionState: .connected,
            scene: .active
        ))
        XCTAssertNil(SimulatorConnectionGatePolicy.banner(state: .connected, scene: .active))

        // Connected + background disables mutating controls while keeping local edit and close enabled
        XCTAssertFalse(LSLEditorRules.canSaveAndCompile(
            isModifiable: true,
            loading: false,
            compiling: false,
            capabilityAvailable: true,
            connectionState: .connected,
            scene: .background
        ))
        XCTAssertTrue(LSLEditorRules.canEditLocalText(
            isModifiable: true,
            loading: false,
            connectionState: .connected,
            scene: .background
        ))
        XCTAssertTrue(LSLEditorRules.canCloseSheet(
            compiling: false,
            connectionState: .connected,
            scene: .background
        ))

        // Local Running state updates only after confirmed dispatch
        var localRunning = true
        let refusedOutcome = SimulatorConnectionGatePolicy.runApplyingLocalMutation(
            state: { .reconnecting },
            scene: .active,
            action: {},
            applyLocal: { localRunning = false }
        )
        XCTAssertFalse(refusedOutcome.didDispatch)
        XCTAssertTrue(localRunning)

        let dispatchedOutcome = SimulatorConnectionGatePolicy.runApplyingLocalMutation(
            state: { .connected },
            scene: .active,
            action: {},
            applyLocal: { localRunning = false }
        )
        XCTAssertTrue(dispatchedOutcome.didDispatch)
        XCTAssertFalse(localRunning)
    }
}
