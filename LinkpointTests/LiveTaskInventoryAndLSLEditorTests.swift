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

    // MARK: - LSL Syntax Tokenizer

    func testLSLSyntaxTokenizerClassifiesAllTokenKindsAndUTF16Ranges() {
        let source = """
        // Header comment 🚀
        /* Block
           comment */
        integer channel = 0x1A;
        float rate = 3.14e-2;
        default
        {
            state_entry()
            {
                string msg = "Hello \\"LSL\\"";
                llSay(PUBLIC_CHANNEL, msg);
                if (TRUE) return;
            }
        }
        """

        let tokens = LSLSyntaxTokenizer.tokenize(source)
        let nsSource = source as NSString
        func tokensOfKind(_ kind: LSLTokenKind) -> [String] {
            tokens
                .filter { $0.kind == kind }
                .map { nsSource.substring(with: $0.range.nsRange) }
        }

        XCTAssertEqual(tokensOfKind(.comment), ["// Header comment 🚀", "/* Block\n   comment */"])
        XCTAssertEqual(tokensOfKind(.type), ["integer", "float", "string"])
        XCTAssertEqual(tokensOfKind(.keyword), ["default", "if", "return"])
        XCTAssertEqual(tokensOfKind(.event), ["state_entry"])
        XCTAssertEqual(tokensOfKind(.builtinFunction), ["llSay"])
        XCTAssertEqual(tokensOfKind(.constant), ["PUBLIC_CHANNEL", "TRUE"])
        XCTAssertEqual(tokensOfKind(.string), ["\"Hello \\\"LSL\\\"\""])
        XCTAssertEqual(tokensOfKind(.number), ["0x1A", "3.14e-2"])

        // Local variables starting with "ll" + lowercase or single-letter uppercase are not misclassified
        XCTAssertNil(LSLSyntaxTokenizer.classifyIdentifier("llama"))
        XCTAssertNil(LSLSyntaxTokenizer.classifyIdentifier("ll_channel"))
        XCTAssertNil(LSLSyntaxTokenizer.classifyIdentifier("X"))
        XCTAssertEqual(LSLSyntaxTokenizer.classifyIdentifier("llHTTPRequest"), .builtinFunction)
        XCTAssertEqual(LSLSyntaxTokenizer.classifyIdentifier("ZERO_VECTOR"), .constant)

        // Unterminated strings and block comments are safely tokenized to end of line / EOF
        let unterminated = "string s = \"open\n/* still open"
        let unterminatedTokens = LSLSyntaxTokenizer.tokenize(unterminated)
        XCTAssertTrue(unterminatedTokens.contains { $0.kind == .string })
        XCTAssertTrue(unterminatedTokens.contains { $0.kind == .comment })
    }

    // MARK: - UTF-16 Line/Column Mapper

    func testLSLTextPositionMapperUTF16LineAndColumnConversion() {
        let source = "default\n{\n    // 🚀\n    llSay(0, \"Hi\");\n}"

        XCTAssertEqual(LSLTextPositionMapper.lineCount(in: ""), 1)
        XCTAssertEqual(LSLTextPositionMapper.lineCount(in: source), 5)

        // Start of document
        XCTAssertEqual(LSLTextPositionMapper.lineAndColumn(atUTF16Offset: 0, in: source), LSLCursorPosition(line: 1, column: 1))
        XCTAssertEqual(LSLTextPositionMapper.utf16Offset(forLine: 1, column: 1, in: source), 0)

        // Line 2, col 1 is '{' right after "default\n" (8 UTF-16 units)
        XCTAssertEqual(LSLTextPositionMapper.utf16Offset(forLine: 2, column: 1, in: source), 8)
        XCTAssertEqual(LSLTextPositionMapper.lineAndColumn(atUTF16Offset: 8, in: source), LSLCursorPosition(line: 2, column: 1))

        // Line 3 contains emoji 🚀 (2 UTF-16 surrogate code units)
        let line3Range = LSLTextPositionMapper.lineUTF16Range(forLine: 3, in: source)
        let nsSource = source as NSString
        XCTAssertEqual(nsSource.substring(with: line3Range.nsRange), "    // 🚀")
        XCTAssertEqual(line3Range.length, 9) // 4 spaces + "// " (3) + 🚀 (2 UTF-16 units)

        // Line 4 col 5 points to 'l' in "llSay"
        let line4Col5 = LSLTextPositionMapper.utf16Offset(forLine: 4, column: 5, in: source)
        XCTAssertEqual(nsSource.substring(with: NSRange(location: line4Col5, length: 5)), "llSay")
        XCTAssertEqual(
            LSLTextPositionMapper.lineAndColumn(atUTF16Offset: line4Col5, in: source),
            LSLCursorPosition(line: 4, column: 5)
        )

        // CRLF handling and out-of-bounds clamping
        let crlf = "line1\r\nline2"
        let crlfLine1 = LSLTextPositionMapper.lineUTF16Range(forLine: 1, in: crlf)
        XCTAssertEqual((crlf as NSString).substring(with: crlfLine1.nsRange), "line1")
        XCTAssertEqual(LSLTextPositionMapper.utf16Offset(forLine: 99, column: 99, in: crlf), crlf.utf16.count)
        XCTAssertEqual(LSLTextPositionMapper.utf16Offset(forLine: 0, column: 0, in: crlf), 0)
    }

    // MARK: - Find & Replace Engine

    func testLSLSearchEngineMatchesNavigationAndReplace() {
        let source = "integer chan = 42;\nllListen(CHAN, \"\", NULL_KEY, \"\");\nllSay(chan, \"ok\");"

        // Case-insensitive search finds all 3 occurrences
        let insensitive = LSLSearchEngine.findMatches(in: source, query: "chan", caseSensitive: false)
        XCTAssertEqual(insensitive.count, 3)

        // Case-sensitive search finds only lowercase occurrences
        let sensitive = LSLSearchEngine.findMatches(in: source, query: "chan", caseSensitive: true)
        XCTAssertEqual(sensitive.count, 2)

        // Empty query produces zero matches
        XCTAssertTrue(LSLSearchEngine.findMatches(in: source, query: "", caseSensitive: false).isEmpty)

        // Wrap-around next/previous navigation & summary formatting
        XCTAssertEqual(LSLSearchEngine.nextMatchIndex(current: nil, matchCount: 3), 0)
        XCTAssertEqual(LSLSearchEngine.nextMatchIndex(current: 0, matchCount: 3), 1)
        XCTAssertEqual(LSLSearchEngine.nextMatchIndex(current: 2, matchCount: 3), 0)
        XCTAssertEqual(LSLSearchEngine.previousMatchIndex(current: 0, matchCount: 3), 2)
        XCTAssertEqual(LSLSearchEngine.previousMatchIndex(current: nil, matchCount: 3), 2)
        XCTAssertNil(LSLSearchEngine.nextMatchIndex(current: 0, matchCount: 0))
        XCTAssertEqual(LSLSearchEngine.matchSummary(currentIndex: 1, totalCount: 3), "2/3")
        XCTAssertEqual(LSLSearchEngine.matchSummary(currentIndex: nil, totalCount: 0), "0/0")

        // Single replace marks script dirty and returns updated cursor offset
        let firstMatch = insensitive[0]
        let singleResult = LSLSearchEngine.replacingMatch(in: source, at: firstMatch, with: "chatChannel")
        XCTAssertTrue(LSLEditorRules.isDirty(source: singleResult.text, initialSource: source))
        XCTAssertTrue(singleResult.text.hasPrefix("integer chatChannel = 42;"))
        XCTAssertEqual(singleResult.newCursorUTF16Offset, firstMatch.location + "chatChannel".utf16.count)

        // Replace all updates every occurrence and returns replacement count
        let allResult = LSLSearchEngine.replacingAllMatches(
            in: source,
            query: "chan",
            replacement: "chatChannel",
            caseSensitive: false
        )
        XCTAssertEqual(allResult.replacedCount, 3)
        XCTAssertTrue(LSLEditorRules.isDirty(source: allResult.text, initialSource: source))
        XCTAssertEqual(
            LSLSearchEngine.findMatches(in: allResult.text, query: "chatChannel", caseSensitive: true).count,
            3
        )
    }

    // MARK: - Simulator Compiler Error Coordinate Parser

    func testLSLEditorCompileErrorParserExtractsCoordinatesAndUTF16Offsets() {
        let source = """
        default
        {
            state_entry()
            {
                llSay(0, "Missing semicolon")
            }
        }
        """

        // Standard Second Life simulator format
        let std = LSLEditorRules.parseCompileErrorLine("(5, 38) : ERROR : Syntax error")
        XCTAssertEqual(std?.line, 5)
        XCTAssertEqual(std?.column, 38)
        XCTAssertEqual(std?.message, "ERROR : Syntax error")

        // Compact format without spaces
        let compact = LSLEditorRules.parseCompileErrorLine("(3,12): Name not defined within scope")
        XCTAssertEqual(compact?.line, 3)
        XCTAssertEqual(compact?.column, 12)
        XCTAssertEqual(compact?.message, "Name not defined within scope")

        // Zero-based simulator report clamps safely to (1, 1)
        let zeroBased = LSLEditorRules.parseCompileErrorLine("(0, 0) : ERROR : Bytecode error")
        XCTAssertEqual(zeroBased?.line, 1)
        XCTAssertEqual(zeroBased?.column, 1)

        // Human-readable "Line X, Col Y:" format
        let labeled = LSLEditorRules.parseCompileErrorLine("Line 4, Col 5: Unexpected token")
        XCTAssertEqual(labeled?.line, 4)
        XCTAssertEqual(labeled?.column, 5)
        XCTAssertEqual(labeled?.message, "Unexpected token")

        // Non-error status lines return nil
        XCTAssertNil(LSLEditorRules.parseCompileErrorLine("Compile successful."))
        XCTAssertNil(LSLEditorRules.parseCompileErrorLine(""))

        // LSLCompileResult.parsedErrors filters and converts coordinates to UTF-16 offsets
        let result = LSLCompileResult.compileErrors(logLines: [
            "Compilation failed:",
            "(5, 9) : ERROR : Syntax error",
        ])
        XCTAssertEqual(result.parsedErrors.count, 1)
        if let firstError = result.parsedErrors.first {
            let offset = firstError.utf16Offset(in: source)
            XCTAssertEqual((source as NSString).substring(with: NSRange(location: offset, length: 5)), "llSay")
            let lineRange = firstError.lineUTF16Range(in: source)
            XCTAssertTrue((source as NSString).substring(with: lineRange.nsRange).contains("Missing semicolon"))
        } else {
            XCTFail("Expected parsed compiler error coordinate")
        }
    }
}
