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
        store.applyBaseCapabilities(.allLive)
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

    // MARK: - LSL Syntax Tokenization

    func testLSLTokenizerClassifiesTypesKeywordsEventsBuiltinsConstantsStringsNumbersAndComments() {
        let script = """
        // Single-line comment with llSay and integer
        /* Multi-line
           block comment with "string" */
        integer gCount = 42;
        float gRate = 1.5e-2;
        vector gPos = ZERO_VECTOR;
        default
        {
            state_entry()
            {
                if (gCount != 0x10 && TRUE)
                {
                    llSay(PUBLIC_CHANNEL, "Hello \\"World\\"!");
                }
                else
                {
                    return;
                }
            }

            touch_start(integer total_number)
            {
                llOwnerSay("Touched");
            }
        }
        """

        let tokens = LSLEditorRules.tokenizeLSL(script)
        let nsScript = script as NSString
        let pairs: [(LSLTokenKind, String)] = tokens.map { ($0.kind, nsScript.substring(with: $0.range)) }

        XCTAssertTrue(pairs.contains { $0.0 == .comment && $0.1 == "// Single-line comment with llSay and integer" })
        XCTAssertTrue(pairs.contains { $0.0 == .comment && $0.1.hasPrefix("/* Multi-line") && $0.1.hasSuffix("*/") })
        XCTAssertTrue(pairs.contains { $0.0 == .type && $0.1 == "integer" })
        XCTAssertTrue(pairs.contains { $0.0 == .type && $0.1 == "float" })
        XCTAssertTrue(pairs.contains { $0.0 == .type && $0.1 == "vector" })
        XCTAssertTrue(pairs.contains { $0.0 == .number && $0.1 == "42" })
        XCTAssertTrue(pairs.contains { $0.0 == .number && $0.1 == "1.5e-2" })
        XCTAssertTrue(pairs.contains { $0.0 == .number && $0.1 == "0x10" })
        XCTAssertTrue(pairs.contains { $0.0 == .constant && $0.1 == "ZERO_VECTOR" })
        XCTAssertTrue(pairs.contains { $0.0 == .constant && $0.1 == "TRUE" })
        XCTAssertTrue(pairs.contains { $0.0 == .constant && $0.1 == "PUBLIC_CHANNEL" })
        XCTAssertTrue(pairs.contains { $0.0 == .keyword && $0.1 == "default" })
        XCTAssertTrue(pairs.contains { $0.0 == .keyword && $0.1 == "if" })
        XCTAssertTrue(pairs.contains { $0.0 == .keyword && $0.1 == "else" })
        XCTAssertTrue(pairs.contains { $0.0 == .keyword && $0.1 == "return" })
        XCTAssertTrue(pairs.contains { $0.0 == .event && $0.1 == "state_entry" })
        XCTAssertTrue(pairs.contains { $0.0 == .event && $0.1 == "touch_start" })
        XCTAssertTrue(pairs.contains { $0.0 == .builtinFunction && $0.1 == "llSay" })
        XCTAssertTrue(pairs.contains { $0.0 == .builtinFunction && $0.1 == "llOwnerSay" })
        XCTAssertTrue(pairs.contains { $0.0 == .string && $0.1 == "\"Hello \\\"World\\\"!\"" })

        // Verify ranges are strictly non-overlapping and sorted
        var prevEnd = 0
        for token in tokens {
            XCTAssertGreaterThanOrEqual(token.range.location, prevEnd)
            XCTAssertGreaterThan(token.range.length, 0)
            prevEnd = token.range.location + token.range.length
        }
        XCTAssertLessThanOrEqual(prevEnd, nsScript.length)
    }

    func testLSLTokenizerHandlesUnicodeUTF16OffsetsUnclosedCommentsAndLargeScripts() {
        let unicodeScript = "string msg = \"🚀 Hello\";\nllSay(0, msg); /* unclosed"
        let tokens = LSLEditorRules.tokenizeLSL(unicodeScript)
        let nsScript = unicodeScript as NSString

        guard let sayToken = tokens.first(where: { $0.kind == .builtinFunction }) else {
            XCTFail("Expected llSay builtin token")
            return
        }
        XCTAssertEqual(nsScript.substring(with: sayToken.range), "llSay")

        guard let commentToken = tokens.last else {
            XCTFail("Expected trailing unclosed block comment token")
            return
        }
        XCTAssertEqual(commentToken.kind, .comment)
        XCTAssertEqual(nsScript.substring(with: commentToken.range), "/* unclosed")

        // 1,000-line script smoke test
        let block = "    llSay(PUBLIC_CHANNEL, \"Line\"); // comment\n"
        let largeScript = "default {\nstate_entry() {\n" + String(repeating: block, count: 1_000) + "}\n}\n"
        let largeTokens = LSLEditorRules.tokenizeLSL(largeScript)
        XCTAssertGreaterThanOrEqual(largeTokens.count, 4_000)
    }

    // MARK: - Line / Column <-> UTF-16 Offset Mapping

    func testLSLLineAndColumnOffsetMapping() {
        let empty = ""
        XCTAssertEqual(LSLEditorRules.lineCount(in: empty), 1)
        XCTAssertEqual(LSLEditorRules.cursorPosition(atUTF16Offset: 0, in: empty), LSLCursorPosition(line: 1, column: 1))
        XCTAssertEqual(LSLEditorRules.utf16Offset(line: 1, column: 1, in: empty), 0)

        let source = "default\n{\n    llSay(0, \"🚀\");\n}\n"
        XCTAssertEqual(LSLEditorRules.lineCount(in: source), 5)

        // Line 1, Col 1 -> offset 0
        XCTAssertEqual(LSLEditorRules.utf16Offset(line: 1, column: 1, in: source), 0)
        // Line 2, Col 1 -> '{' at offset 8
        XCTAssertEqual(LSLEditorRules.utf16Offset(line: 2, column: 1, in: source), 8)
        // Line 3, Col 5 -> 'l' in "llSay" at offset 14
        let line3Col5 = LSLEditorRules.utf16Offset(line: 3, column: 5, in: source)
        XCTAssertEqual((source as NSString).substring(with: NSRange(location: line3Col5, length: 5)), "llSay")
        XCTAssertEqual(LSLEditorRules.cursorPosition(atUTF16Offset: line3Col5, in: source), LSLCursorPosition(line: 3, column: 5))

        // Clamping out-of-range lines and columns
        let clampedLine = LSLEditorRules.utf16Offset(line: 999, column: 1, in: source)
        XCTAssertEqual(clampedLine, (source as NSString).length)
        let clampedCol = LSLEditorRules.utf16Offset(line: 1, column: 999, in: source)
        XCTAssertEqual(clampedCol, 7) // end of "default" before '\n'

        // CRLF handling
        let crlf = "line1\r\nline2\r\nline3"
        XCTAssertEqual(LSLEditorRules.lineCount(in: crlf), 3)
        let line2Start = LSLEditorRules.utf16Offset(line: 2, column: 1, in: crlf)
        XCTAssertEqual((crlf as NSString).substring(with: NSRange(location: line2Start, length: 5)), "line2")
        XCTAssertEqual(LSLEditorRules.cursorPosition(atUTF16Offset: line2Start + 2, in: crlf), LSLCursorPosition(line: 2, column: 3))
    }

    // MARK: - Find & Replace

    func testLSLFindAndReplaceOperations() {
        let initial = "integer count = 0;\ninteger COUNT = 1;\nllSay(0, (string)count);\n"

        // Case-insensitive search finds 3 matches
        let insensitive = LSLEditorRules.findMatches(query: "count", in: initial, caseSensitive: false)
        XCTAssertEqual(insensitive.count, 3)

        // Case-sensitive search finds 2 matches
        let sensitive = LSLEditorRules.findMatches(query: "count", in: initial, caseSensitive: true)
        XCTAssertEqual(sensitive.count, 2)

        // Empty query returns no matches
        XCTAssertTrue(LSLEditorRules.findMatches(query: "", in: initial, caseSensitive: false).isEmpty)

        // Forward and backward wrap-around navigation
        XCTAssertEqual(LSLEditorRules.nextMatchIndex(current: nil, count: 3, forward: true), 0)
        XCTAssertEqual(LSLEditorRules.nextMatchIndex(current: nil, count: 3, forward: false), 2)
        XCTAssertEqual(LSLEditorRules.nextMatchIndex(current: 2, count: 3, forward: true), 0)
        XCTAssertEqual(LSLEditorRules.nextMatchIndex(current: 0, count: 3, forward: false), 2)
        XCTAssertNil(LSLEditorRules.nextMatchIndex(current: 0, count: 0, forward: true))

        // Single Replace updates source and triggers dirty state
        guard let replacedSingle = LSLEditorRules.replaceMatch(
            at: sensitive[0],
            with: "total",
            in: initial
        ) else {
            XCTFail("Expected single replace to succeed")
            return
        }
        XCTAssertTrue(LSLEditorRules.isDirty(source: replacedSingle.updatedSource, initialSource: initial))
        XCTAssertTrue(replacedSingle.updatedSource.hasPrefix("integer total = 0;"))
        XCTAssertEqual(
            (replacedSingle.updatedSource as NSString).substring(with: replacedSingle.insertedRange),
            "total"
        )

        // Replace All updates all case-sensitive matches
        let replacedAll = LSLEditorRules.replaceAll(
            query: "count",
            with: "total",
            in: initial,
            caseSensitive: true
        )
        XCTAssertEqual(replacedAll.count, 2)
        XCTAssertEqual(
            replacedAll.updatedSource,
            "integer total = 0;\ninteger COUNT = 1;\nllSay(0, (string)total);\n"
        )
        XCTAssertTrue(LSLEditorRules.isDirty(source: replacedAll.updatedSource, initialSource: initial))
    }

    // MARK: - Compiler Diagnostic Parsing

    func testLSLCompileDiagnosticParserExtractsCoordinatesAndPreservesNonCoordinateLines() {
        let syntaxErr = LSLEditorRules.parseCompileDiagnostic("(12, 5) : ERROR : Syntax error")
        XCTAssertTrue(syntaxErr.isNavigable)
        XCTAssertEqual(syntaxErr.location, LSLDiagnosticLocation(line: 12, column: 5))
        XCTAssertEqual(syntaxErr.message, "ERROR : Syntax error")

        let compactErr = LSLEditorRules.parseCompileDiagnostic("(4,19): Name not defined within scope")
        XCTAssertTrue(compactErr.isNavigable)
        XCTAssertEqual(compactErr.location, LSLDiagnosticLocation(line: 4, column: 19))
        XCTAssertEqual(compactErr.message, "Name not defined within scope")

        let zeroBasedErr = LSLEditorRules.parseCompileDiagnostic("(0, 0) : ERROR : Unexpected EOF")
        XCTAssertTrue(zeroBasedErr.isNavigable)
        XCTAssertEqual(zeroBasedErr.location, LSLDiagnosticLocation(line: 1, column: 1))

        let plainLine = LSLEditorRules.parseCompileDiagnostic("Compile successful.")
        XCTAssertFalse(plainLine.isNavigable)
        XCTAssertNil(plainLine.location)
        XCTAssertEqual(plainLine.message, "Compile successful.")

        let invalidNegative = LSLEditorRules.parseCompileDiagnostic("(-1, 5) : not a valid coordinate")
        XCTAssertFalse(invalidNegative.isNavigable)
        XCTAssertNil(invalidNegative.location)

        let prefixedErr = LSLEditorRules.parseCompileDiagnostic("ERROR: (7, 3): Unexpected token")
        XCTAssertTrue(prefixedErr.isNavigable)
        XCTAssertEqual(prefixedErr.location, LSLDiagnosticLocation(line: 7, column: 3))
        XCTAssertEqual(prefixedErr.message, "Unexpected token")

        let labeledErr = LSLEditorRules.parseCompileDiagnostic("Line 9, Col 14: Missing semicolon")
        XCTAssertTrue(labeledErr.isNavigable)
        XCTAssertEqual(labeledErr.location, LSLDiagnosticLocation(line: 9, column: 14))
        XCTAssertEqual(labeledErr.message, "Missing semicolon")

        let verboseLabeledErr = LSLEditorRules.parseCompileDiagnostic("line 2, column 8 - Type mismatch")
        XCTAssertTrue(verboseLabeledErr.isNavigable)
        XCTAssertEqual(verboseLabeledErr.location, LSLDiagnosticLocation(line: 2, column: 8))
        XCTAssertEqual(verboseLabeledErr.message, "Type mismatch")

        let errorLines = LSLEditorRules.errorLineNumbers(from: [
            "(12, 5) : ERROR : Syntax error",
            "Script compilation failed.",
            "(4, 19) : ERROR : Name not defined",
            "Line 9, Col 14: Missing semicolon",
            "(12, 9) : ERROR : Secondary error on same line",
        ])
        XCTAssertEqual(errorLines, Set([4, 9, 12]))
    }

    func testLSLCursorMappingHandlesCRLFAndEmojiSurrogatePairs() {
        let source = "a\r\n🚀b\r\nc"
        XCTAssertEqual(LSLEditorRules.lineCount(in: source), 3)
        // Line 1: "a" (offset 0), "\r\n" (offsets 1, 2)
        // Line 2: "🚀" (UTF-16 offsets 3, 4), "b" (offset 5), "\r\n" (offsets 6, 7)
        // Line 3: "c" (offset 8)
        XCTAssertEqual(LSLEditorRules.utf16Offset(line: 2, column: 1, in: source), 3)
        XCTAssertEqual(LSLEditorRules.utf16Offset(line: 2, column: 3, in: source), 5)
        XCTAssertEqual(LSLEditorRules.utf16Offset(line: 3, column: 1, in: source), 8)
        XCTAssertEqual(
            LSLEditorRules.cursorPosition(atUTF16Offset: 5, in: source),
            LSLCursorPosition(line: 2, column: 3)
        )
    }

    func testLSLTokenizerHandlesUnterminatedStringsAndBlockComments() {
        let unterminatedString = "string s = \"unterminated"
        let stringTokens = LSLEditorRules.tokenizeLSL(unterminatedString)
        XCTAssertTrue(stringTokens.contains { $0.kind == .type })
        XCTAssertTrue(stringTokens.contains { $0.kind == .string })

        let unterminatedComment = "integer x = 1; /* block comment to EOF"
        let commentTokens = LSLEditorRules.tokenizeLSL(unterminatedComment)
        XCTAssertTrue(commentTokens.contains { $0.kind == .type })
        XCTAssertTrue(commentTokens.contains { $0.kind == .number })
        XCTAssertTrue(commentTokens.contains { $0.kind == .comment })
    }

    #if canImport(SwiftUI)
        func testLSLSyntaxPaletteMaintainsWCAGContrastAcrossAppearances() {
            let darkTheme = LinkpointTheme.resolve(paletteKey: "sl_dark", layoutKey: nil, highContrast: false)
            let lightTheme = LinkpointTheme.resolve(paletteKey: "sl_light", layoutKey: nil, highContrast: false)
            let highContrastTheme = LinkpointTheme.resolve(paletteKey: "sl_dark", layoutKey: nil, highContrast: true)

            for (theme, minRatio) in [
                (darkTheme, ColorContrast.wcagAAText),
                (lightTheme, ColorContrast.wcagAAText),
                (highContrastTheme, ColorContrast.wcagAAAText),
            ] {
                let palette = LSLSyntaxPalette.resolve(theme: theme)
                for kind in LSLTokenKind.allCases {
                    let ratio = ColorContrast.contrastRatio(palette.color(for: kind), palette.background)
                    XCTAssertGreaterThanOrEqual(
                        ratio,
                        minRatio - 0.01,
                        "Token kind \(kind) contrast \(ratio) below \(minRatio)"
                    )
                }
                XCTAssertGreaterThanOrEqual(
                    ColorContrast.contrastRatio(palette.gutterText, palette.gutterBackground),
                    minRatio - 0.01
                )
                XCTAssertGreaterThanOrEqual(
                    ColorContrast.contrastRatio(palette.gutterActiveLineText, palette.gutterActiveLineBackground),
                    minRatio - 0.01
                )
                XCTAssertGreaterThanOrEqual(
                    ColorContrast.contrastRatio(palette.gutterErrorText, palette.gutterErrorBackground),
                    minRatio - 0.01
                )
            }
        }
    #endif

    // MARK: - ContentsActionsPolicy Shared Workspace Logic

    func testContentsActionsPolicyCapabilitiesGateEnforcesSessionPermissionsAndCapabilities() {
        let disconnected = ContentsActionsPolicy.CapabilitiesGate.evaluate(
            hasActiveSession: false,
            canModifyObject: true,
            objectLocked: false,
            capabilities: .allLive
        )
        XCTAssertFalse(disconnected.canRead)
        XCTAssertFalse(disconnected.canCopy)
        XCTAssertFalse(disconnected.canInsert)
        XCTAssertFalse(disconnected.canCreateScript)
        XCTAssertFalse(disconnected.canRemove)
        XCTAssertFalse(disconnected.canControlScripts)
        XCTAssertNotNil(disconnected.notice)

        let locked = ContentsActionsPolicy.CapabilitiesGate.evaluate(
            hasActiveSession: true,
            canModifyObject: true,
            objectLocked: true,
            capabilities: .allLive
        )
        XCTAssertTrue(locked.canRead)
        XCTAssertTrue(locked.canCopy)
        XCTAssertFalse(locked.canInsert)
        XCTAssertFalse(locked.canCreateScript)
        XCTAssertFalse(locked.canRemove)
        XCTAssertFalse(locked.canControlScripts)
        XCTAssertTrue(locked.notice?.contains("locked") == true)

        let noModify = ContentsActionsPolicy.CapabilitiesGate.evaluate(
            hasActiveSession: true,
            canModifyObject: false,
            objectLocked: false,
            capabilities: .allLive
        )
        XCTAssertTrue(noModify.canRead)
        XCTAssertTrue(noModify.canCopy)
        XCTAssertFalse(noModify.canInsert)
        XCTAssertFalse(noModify.canCreateScript)
        XCTAssertFalse(noModify.canRemove)
        XCTAssertFalse(noModify.canControlScripts)
        XCTAssertTrue(noModify.notice?.contains("modify permission") == true)

        let readOnlyCaps = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { $0 == "requestTaskInventoryLocalId:" },
            groupInfoRespondsTo: { _ in false }
        )
        let missingScriptControl = ContentsActionsPolicy.CapabilitiesGate.evaluate(
            hasActiveSession: true,
            canModifyObject: true,
            objectLocked: false,
            capabilities: readOnlyCaps
        )
        XCTAssertTrue(missingScriptControl.canRead)
        XCTAssertFalse(missingScriptControl.canControlScripts)
        XCTAssertTrue(missingScriptControl.notice?.contains("controlling scripts") == true)

        let allLive = ContentsActionsPolicy.CapabilitiesGate.evaluate(
            hasActiveSession: true,
            canModifyObject: true,
            objectLocked: false,
            capabilities: .allLive
        )
        XCTAssertTrue(allLive.canRead)
        XCTAssertTrue(allLive.canCopy)
        XCTAssertTrue(allLive.canInsert)
        XCTAssertTrue(allLive.canCreateScript)
        XCTAssertTrue(allLive.canRemove)
        XCTAssertTrue(allLive.canControlScripts)
        XCTAssertNil(allLive.notice)
    }

    func testContentsActionsPolicyFiltersByNameAndTypeAndFormatsScriptStatuses() {
        let script = ShoppingTaskItem(
            itemId: UUID(),
            name: "Door Controller",
            assetType: 10,
            typeLabel: "Script",
            nextOwnerMask: 0x0000_8000
        )
        let notecard = ShoppingTaskItem(
            itemId: UUID(),
            name: "Config Notes",
            assetType: 7,
            typeLabel: "Notecard",
            nextOwnerMask: 0x0000_8000
        )
        let texture = ShoppingTaskItem(
            itemId: UUID(),
            name: "Wood Albedo",
            assetType: 0,
            typeLabel: "Texture",
            nextOwnerMask: 0x0000_8000
        )
        let items = [script, notecard, texture]

        XCTAssertEqual(ContentsActionsPolicy.filterItems(items, query: "   "), items)
        XCTAssertEqual(ContentsActionsPolicy.filterItems(items, query: "door"), [script])
        XCTAssertEqual(ContentsActionsPolicy.filterItems(items, query: "NOTECARD"), [notecard])
        XCTAssertEqual(ContentsActionsPolicy.filterItems(items, query: "missing"), [])
        XCTAssertEqual(ContentsActionsPolicy.scriptItems(in: items), [script])

        let allReset = ContentsActionsPolicy.resetScriptsSummary(resetCount: 2, totalCount: 2)
        XCTAssertEqual(allReset.message, "Reset 2 scripts.")
        XCTAssertFalse(allReset.isError)

        let partialReset = ContentsActionsPolicy.resetScriptsSummary(resetCount: 1, totalCount: 2)
        XCTAssertEqual(partialReset.message, "Reset 1 of 2 scripts.")
        XCTAssertTrue(partialReset.isError)

        let runningOn = ContentsActionsPolicy.scriptRunningStatus(name: "Door Controller", running: true, succeeded: true)
        XCTAssertFalse(runningOn.isError)
        XCTAssertTrue(runningOn.message.contains("running"))

        let runningFail = ContentsActionsPolicy.scriptRunningStatus(name: "Door Controller", running: false, succeeded: false)
        XCTAssertTrue(runningFail.isError)

        let singleResetOk = ContentsActionsPolicy.resetSingleScriptStatus(name: "Door Controller", succeeded: true)
        XCTAssertFalse(singleResetOk.isError)
        let singleResetFail = ContentsActionsPolicy.resetSingleScriptStatus(name: "Door Controller", succeeded: false)
        XCTAssertTrue(singleResetFail.isError)
    }
}

final class ShoppingTaskItemLocalizedTypeLabelTests: XCTestCase {
    private func item(_ assetType: Int) -> ShoppingTaskItem {
        ShoppingTaskItem(
            itemId: UUID(), name: "Thing",
            assetType: assetType, typeLabel: "English",
            nextOwnerMask: 0x0000_8000
        )
    }

    func testEnglishMatchesAndroidResolver() {
        XCTAssertEqual(item(7).localizedTypeLabel(), "Notecard")
        XCTAssertEqual(item(8).localizedTypeLabel(), "Folder")
        XCTAssertEqual(item(11).localizedTypeLabel(), "Script")
        XCTAssertEqual(item(24).localizedTypeLabel(), "Link")
        XCTAssertEqual(
            item(25).localizedTypeLabel(), "Folder link"
        )
        XCTAssertEqual(item(57).localizedTypeLabel(), "Material")
        XCTAssertEqual(
            item(99).localizedTypeLabel(), "Item (99)"
        )
    }

    func testLocalizedLabelsAndSubtitle() {
        var labels = AssetTypeLabels.english
        labels.notecard = "Note X"
        labels.itemWithCode = "Thing %1$lld"
        XCTAssertEqual(
            item(7).localizedTypeLabel(
                assetTypeLabels: labels
            ), "Note X"
        )
        XCTAssertEqual(
            item(99).localizedTypeLabel(
                assetTypeLabels: labels
            ), "Thing 99"
        )
        XCTAssertTrue(
            item(7).subtitle(assetTypeLabels: labels)
                .hasPrefix("Note X · ")
        )
        XCTAssertTrue(
            item(7).subtitle().hasPrefix("Notecard · ")
        )
    }
}

final class Mirror1006ScriptEditorLoadModeConsumerTests: XCTestCase {
    private let readable = UUID(
        uuidString: "11111111-2222-3333-4444-555555555555"
    )!

    func test1006ObjectScriptMapping() {
        // Modifiable object script, readable asset:
        // ViewerAsset fetch of the readable id.
        XCTAssertEqual(
            LSLEditorRules.loadMode(
                isObjectScript: true,
                assetId: readable,
                isModifiable: true
            ),
            .viewerAsset(readable)
        )
        // Read-only object script: restricted even with
        // a readable asset (Android precedence).
        XCTAssertEqual(
            LSLEditorRules.loadMode(
                isObjectScript: true,
                assetId: readable,
                isModifiable: false
            ),
            .taskRestrictedReadOnly
        )
        // Modifiable object script, masked/missing
        // asset: task transfer only, never ViewerAsset
        // of a sentinel and never boilerplate.
        XCTAssertEqual(
            LSLEditorRules.loadMode(
                isObjectScript: true,
                assetId: nil,
                isModifiable: true
            ),
            .taskTransfer
        )
        XCTAssertEqual(
            LSLEditorRules.loadMode(
                isObjectScript: true,
                assetId: nil,
                isModifiable: false
            ),
            .taskRestrictedReadOnly
        )
    }

    func test1006InventoryScriptMapping() {
        // Read-only inventory script with a readable
        // asset still loads for viewing.
        XCTAssertEqual(
            LSLEditorRules.loadMode(
                isObjectScript: false,
                assetId: readable,
                isModifiable: false
            ),
            .viewerAsset(readable)
        )
        // Missing/masked inventory asset fails closed
        // regardless of modifiability.
        XCTAssertEqual(
            LSLEditorRules.loadMode(
                isObjectScript: false,
                assetId: nil,
                isModifiable: true
            ),
            .missingAssetError
        )
        XCTAssertEqual(
            LSLEditorRules.loadMode(
                isObjectScript: false,
                assetId: nil,
                isModifiable: false
            ),
            .missingAssetError
        )
    }
}

/// Mirror cycle 1007: LSL include-resolver consumer
/// (Android InventoryLslIncludeResolver) -- inventory
/// matching precedence, Trash exclusion, sentinel
/// fail-closed with no fetch, per-run cache, and the
/// local-reader leg.
final class Mirror1007LSLIncludeResolverTests: XCTestCase {
    private final class FetchBox: @unchecked Sendable {
        var ids: [UUID] = []
    }

    private func folder(
        _ name: String, parent: UUID? = nil, type: Int = -1
    ) -> InventoryFolderInfo {
        InventoryFolderInfo(
            id: UUID(), parentId: parent, name: name,
            typeDefault: type, version: 1
        )
    }

    private func script(
        _ name: String, parent: UUID, assetId: UUID?,
        assetType: Int = 10
    ) -> InventoryItemInfo {
        InventoryItemInfo(
            id: UUID(), parentId: parent, name: name,
            assetType: assetType, description: "",
            assetId: assetId
        )
    }

    func test1007InventoryIncludeResolvesAndCaches()
        async throws {
        let root = folder("Inventory")
        let scripts = folder("Scripts", parent: root.id)
        let assetId = UUID()
        let item = script(
            "lib.lsl", parent: scripts.id, assetId: assetId)
        let snapshot = InventorySnapshot(
            rootId: root.id,
            folders: [root.id: root, scripts.id: scripts],
            items: [scripts.id: [item]],
            loaded: [scripts.id]
        )
        let box = FetchBox()
        let resolver = InventoryLSLIncludeResolver(
            inventoryProvider: { snapshot },
            fetchAssetText: { id in
                box.ids.append(id)
                return "// lib"
            }
        )
        // Candidate ".lsl" suffix and folder path both
        // resolve; the second run hits the per-run cache.
        let first = try await resolver.resolveInclude(
            name: "scripts/lib")
        XCTAssertEqual(
            first,
            .found(
                content: "// lib",
                resolvedLabel: "Inventory: lib.lsl"))
        let second = try await resolver.resolveInclude(
            name: "LIB.LSL")
        XCTAssertEqual(second, first)
        XCTAssertEqual(box.ids, [assetId])
        let missing = try await resolver.resolveInclude(
            name: "nope")
        XCTAssertEqual(
            missing,
            .notFound(searchedLocations: ["Inventory"]))
        let empty = try await resolver.resolveInclude(
            name: "  ")
        XCTAssertEqual(
            empty, .notFound(searchedLocations: []))
    }

    func test1007SentinelAndTrashFailClosedNoFetch()
        async throws {
        let root = folder("Inventory")
        let trash = folder("Trash", parent: root.id, type: 14)
        let masked = script(
            "masked", parent: root.id, assetId: nil)
        let trashed = script(
            "trashed", parent: trash.id, assetId: UUID())
        let snapshot = InventorySnapshot(
            rootId: root.id,
            folders: [root.id: root, trash.id: trash],
            items: [root.id: [masked], trash.id: [trashed]],
            loaded: [root.id, trash.id]
        )
        let box = FetchBox()
        let resolver = InventoryLSLIncludeResolver(
            inventoryProvider: { snapshot },
            fetchAssetText: { id in
                box.ids.append(id)
                return "never"
            },
            localIncludeReader: { _ in nil }
        )
        let refused = try await resolver.resolveInclude(
            name: "masked")
        XCTAssertEqual(
            refused,
            .error(
                "Inventory script \"masked\""
                    + " has no readable asset ID"))
        let inTrash = try await resolver.resolveInclude(
            name: "trashed")
        XCTAssertEqual(
            inTrash,
            .notFound(
                searchedLocations: ["Local folder", "Inventory"]))
        XCTAssertEqual(box.ids, [])
    }
}

// Mirror cycle 1008 stage, landed cycle 1010 (iOS).

final class Mirror1008LSLPreprocessorCodecTests: XCTestCase {

    func testEncodeDecodeRoundTripIsLossless() {
        let source = "#define ANSWER 42\ndefault { state_entry() { llSay(0, (string)ANSWER); } }\n"
        let encoded = LSLUnprocessedBlockCodec.encode(
            unprocessedSource: source,
            preprocessedCode: "default { state_entry() { llSay(0, \"42\"); } }\n"
        )
        XCTAssertTrue(encoded.hasPrefix("//start_unprocessed_text\n/*"))
        XCTAssertTrue(encoded.contains("\n//end_unprocessed_text\n//nfo_preprocessor_version 0\n//program_start\n"))
        XCTAssertTrue(LSLUnprocessedBlockCodec.hasUnprocessedBlock(encoded))
        let decoded = LSLUnprocessedBlockCodec.decode(encoded)
        XCTAssertTrue(decoded.hasUnprocessedBlock)
        XCTAssertEqual(decoded.unprocessedSource, source)
    }

    func testBlockCommentTerminatorsEscapeLosslessly() {
        let source = "string a = \"*/\"; string b = \"*\\/\"; string c = \"*\\\\/\";\n"
        let encoded = LSLUnprocessedBlockCodec.encode(
            unprocessedSource: source,
            preprocessedCode: "default {}\n"
        )
        // No literal terminator inside the embedded block: the only "*/"
        // before the end marker is the envelope's own close.
        let block = encoded.components(separatedBy: "\n//end_unprocessed_text").first ?? ""
        XCTAssertEqual(block.components(separatedBy: "*/").count - 1, 1)
        XCTAssertEqual(LSLUnprocessedBlockCodec.decode(encoded).unprocessedSource, source)
    }

    func testPerLineFirestormFormatDecodes() {
        let raw = "//start_unprocessed_text\n//*#define X 1\n//*\n//*default {}\n//end_unprocessed_text\n//program_start\ndefault {}\n"
        let decoded = LSLUnprocessedBlockCodec.decode(raw)
        XCTAssertTrue(decoded.hasUnprocessedBlock)
        XCTAssertEqual(decoded.unprocessedSource, "#define X 1\n\ndefault {}")
    }

    func testNoBlockReturnsRawUntouched() {
        let raw = "default {\r\n    state_entry() {}\r\n}\r\n"
        let decoded = LSLUnprocessedBlockCodec.decode(raw)
        XCTAssertFalse(decoded.hasUnprocessedBlock)
        XCTAssertEqual(decoded.unprocessedSource, raw)
        XCTAssertFalse(LSLUnprocessedBlockCodec.hasUnprocessedBlock(raw))
        let unterminated = "//start_unprocessed_text\n/*#define X 1*/\ndefault {}\n"
        XCTAssertFalse(LSLUnprocessedBlockCodec.decode(unterminated).hasUnprocessedBlock)
        XCTAssertEqual(LSLUnprocessedBlockCodec.decode(unterminated).unprocessedSource, unterminated)
    }

    func testConfigSanitizedClampsAndTrims() {
        var config = LSLPreprocessorConfig()
        config.localIncludeFolderUri = "  "
        config.maxIncludeDepth = 0
        config.maxOutputBytes = 12
        let clean = config.sanitized()
        XCTAssertNil(clean.localIncludeFolderUri)
        XCTAssertEqual(clean.maxIncludeDepth, 1)
        XCTAssertEqual(clean.maxOutputBytes, 1024)
        config.localIncludeFolderUri = "  folder-ref  "
        config.maxIncludeDepth = 999
        XCTAssertEqual(config.sanitized().localIncludeFolderUri, "folder-ref")
        XCTAssertEqual(config.sanitized().maxIncludeDepth, 64)
        XCTAssertEqual(LSLPreprocessorConfig.defaultMaxIncludeDepth, 16)
        XCTAssertEqual(LSLPreprocessorConfig.defaultMaxOutputBytes, 65_536)
    }

    func testDiagnosticBannerAndResultFilters() {
        let error = LSLPreprocessorDiagnostic(
            severity: .error,
            message: "include not found",
            line: 3,
            col: 0,
            file: "lib.lsl",
            code: .includeNotFound
        )
        XCTAssertEqual(
            error.formatForCompilerBanner(),
            "(3, 1) : Preprocessor error [lib.lsl]: include not found"
        )
        let warning = LSLPreprocessorDiagnostic(
            severity: .warning,
            message: "heads up",
            code: .warningDirective
        )
        XCTAssertEqual(warning.formatForCompilerBanner(), "Preprocessor warning: heads up")
        let result = LSLPreprocessorResult(
            unprocessedSource: "a",
            preprocessedCode: "b",
            encodedOutput: "c",
            diagnostics: [warning, error],
            resolvedIncludes: [],
            strippedDeclarationsCount: 0,
            outputBytes: 1,
            maxOutputBytes: 65_536
        )
        XCTAssertTrue(result.hasErrors)
        XCTAssertEqual(result.errors, [error])
        XCTAssertEqual(result.warnings, [warning])
        XCTAssertEqual(
            LSLPreprocessorDiagnosticCode.outputSizeLimitExceeded.rawValue,
            "OUTPUT_SIZE_LIMIT_EXCEEDED"
        )
    }
}

// Mirror cycle 1011 (c1010 staged policy tests).

final class Mirror1010LSLPreprocessorEditorPolicyTests: XCTestCase {

    private func result(
        diagnostics: [LSLPreprocessorDiagnostic] = [],
        encodedOutput: String = "encoded",
        outputBytes: Int = 100,
        maxOutputBytes: Int = 65_536
    ) -> LSLPreprocessorResult {
        LSLPreprocessorResult(
            unprocessedSource: "#define X 1\ndefault {}\n",
            preprocessedCode: "default {}\n",
            encodedOutput: encodedOutput,
            diagnostics: diagnostics,
            resolvedIncludes: [],
            strippedDeclarationsCount: 0,
            outputBytes: outputBytes,
            maxOutputBytes: maxOutputBytes)
    }

    private var enabled: LSLPreprocessorConfig {
        var config = LSLPreprocessorConfig()
        config.enabled = true
        return config
    }

    func testDisabledPassesEditorSourceThroughUntouched() {
        let decision = LSLPreprocessorEditorPolicy.decision(
            editorSource: "#define X 1\ndefault {}\n",
            config: LSLPreprocessorConfig(),
            result: nil)
        XCTAssertEqual(decision, .passthrough(uploadSource: "#define X 1\ndefault {}\n"))
    }

    func testEnabledWithoutEngineResultFailsClosed() {
        let decision = LSLPreprocessorEditorPolicy.decision(
            editorSource: "#include \"x.lsl\"\ndefault {}\n",
            config: enabled,
            result: nil)
        XCTAssertEqual(decision, .blocked(diagnostics: []))
    }

    func testErrorDiagnosticBlocksAndWarningsDoNot() {
        let warning = LSLPreprocessorDiagnostic(
            severity: .warning, message: "w", code: .includeNotFound)
        let error = LSLPreprocessorDiagnostic(
            severity: .error, message: "e", code: .includeNotFound)
        XCTAssertEqual(
            LSLPreprocessorEditorPolicy.decision(
                editorSource: "s", config: enabled, result: result(diagnostics: [warning])),
            .ready(uploadSource: "encoded", warnings: [warning]))
        XCTAssertEqual(
            LSLPreprocessorEditorPolicy.decision(
                editorSource: "s", config: enabled, result: result(diagnostics: [warning, error])),
            .blocked(diagnostics: [warning, error]))
    }

    func testOverBudgetBlocksEvenWithoutDiagnostic() {
        let decision = LSLPreprocessorEditorPolicy.decision(
            editorSource: "s", config: enabled,
            result: result(outputBytes: 65_537, maxOutputBytes: 65_536))
        XCTAssertEqual(decision, .blocked(diagnostics: []))
    }

    func testEmptyEncodedOutputIsReEncodedLosslessly() {
        let decision = LSLPreprocessorEditorPolicy.decision(
            editorSource: "s", config: enabled, result: result(encodedOutput: ""))
        guard case .ready(let upload, let warnings) = decision else {
            return XCTFail("expected ready, got \(decision)")
        }
        XCTAssertTrue(warnings.isEmpty)
        XCTAssertEqual(
            LSLUnprocessedBlockCodec.decode(upload).unprocessedSource,
            "#define X 1\ndefault {}\n")
    }

    func testReopenRestoresUnprocessedOriginal() {
        let stored = LSLUnprocessedBlockCodec.encode(
            unprocessedSource: "#define X 1\ndefault {}\n",
            preprocessedCode: "default {}\n")
        let decoded = LSLPreprocessorEditorPolicy.editorSourceOnOpen(storedSource: stored)
        XCTAssertTrue(decoded.hasUnprocessedBlock)
        XCTAssertEqual(decoded.unprocessedSource, "#define X 1\ndefault {}\n")
        let plain = LSLPreprocessorEditorPolicy.editorSourceOnOpen(storedSource: "default {}\n")
        XCTAssertFalse(plain.hasUnprocessedBlock)
        XCTAssertEqual(plain.unprocessedSource, "default {}\n")
    }
}
