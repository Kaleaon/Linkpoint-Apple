import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ChatAutoReplaceTests: XCTestCase {
    private let defaultLists = DefaultAutoReplaceLists.defaults()

    // MARK: - Default Lists

    func testDefaultListsMatchFirestormAbbreviationsAndSpellingCorrections() {
        XCTAssertEqual(defaultLists.count, 2)
        XCTAssertEqual(defaultLists[0].name, "Abbreviations")
        XCTAssertEqual(defaultLists[1].name, "Spelling Corrections")
        XCTAssertEqual(defaultLists[0].entries.count, 18)
        XCTAssertEqual(defaultLists[1].entries.count, 12)
        XCTAssertEqual(defaultLists[0].entries["brb"], "be right back")
        XCTAssertEqual(defaultLists[0].entries["afk"], "away from keyboard")
        XCTAssertEqual(defaultLists[0].entries["wb"], "welcome back")
        XCTAssertEqual(defaultLists[0].entries["ty"], "thank you")
        XCTAssertEqual(defaultLists[1].entries["teh"], "the")
        XCTAssertEqual(defaultLists[1].entries["untill"], "until")
    }

    // MARK: - Priority Resolution & Case Sensitivity

    func testPriorityResolutionUsesFirstMatchingListAndUpdatesOnReorder() {
        let listA = AutoReplaceList(name: "Primary", entries: ["brb": "back in a moment"])
        let listB = AutoReplaceList(name: "Secondary", entries: ["brb": "be right back"])

        let matchA = ChatAutoReplaceEngine.replaceWord("brb", in: [listA, listB])
        XCTAssertEqual(matchA?.replacement, "back in a moment")
        XCTAssertEqual(matchA?.listName, "Primary")

        let matchB = ChatAutoReplaceEngine.replaceWord("brb", in: [listB, listA])
        XCTAssertEqual(matchB?.replacement, "be right back")
        XCTAssertEqual(matchB?.listName, "Secondary")

        // Case-sensitive exact match
        XCTAssertNil(ChatAutoReplaceEngine.replaceWord("BRB", in: [listA, listB]))
    }

    // MARK: - Live Word-Boundary Expansion

    func testLiveReplaceExpandsKeywordOnSpaceAndPreservesCursor() {
        let edit = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: "brb",
            currentText: "brb ",
            cursorPosition: 4,
            lists: defaultLists
        )
        XCTAssertEqual(edit?.text, "be right back ")
        XCTAssertEqual(edit?.cursorPosition, "be right back ".count)
        XCTAssertEqual(edit?.originalKeyword, "brb")
        XCTAssertEqual(edit?.replacementText, "be right back")
        XCTAssertEqual(edit?.originalText, "brb ")
        XCTAssertEqual(edit?.originalCursorPosition, 4)
    }

    func testLiveReplaceExpandsInMiddleOfSentenceWithoutCursorJump() {
        let cursor = ChatAutoReplaceEngine.inferredInsertionCursorPosition(
            previousText: "hi brb folks",
            currentText: "hi brb  folks"
        )
        XCTAssertEqual(cursor, 7)

        let edit = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: "hi brb folks",
            currentText: "hi brb  folks",
            cursorPosition: cursor,
            lists: defaultLists
        )
        XCTAssertEqual(edit?.text, "hi be right back  folks")
        XCTAssertEqual(edit?.cursorPosition, "hi be right back ".count)
    }

    func testLiveReplaceDoesNotExpandOnDeletion() {
        let edit = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: "brb !",
            currentText: "brb ",
            cursorPosition: 4,
            lists: defaultLists
        )
        XCTAssertNil(edit)
    }

    // MARK: - FIRE-36304 Punctuation Rules

    func testLiveReplaceHandlesPunctuationBoundariesAndWrappers() {
        let exclamation = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: "brb",
            currentText: "brb!",
            cursorPosition: 4,
            lists: defaultLists
        )
        XCTAssertEqual(exclamation?.text, "be right back!")
        XCTAssertEqual(exclamation?.cursorPosition, "be right back!".count)

        let wrapped = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: "(brb",
            currentText: "(brb)",
            cursorPosition: 5,
            lists: defaultLists
        )
        XCTAssertEqual(wrapped?.text, "(be right back)")
        XCTAssertEqual(wrapped?.cursorPosition, "(be right back)".count)
    }

    func testFire36304PunctuationContainingKeywordsMatchExactly() {
        let customLists = [
            AutoReplaceList(
                name: "Emotes",
                entries: [
                    ":)": "😊",
                    "<3": "❤️",
                    "etc.": "et cetera",
                    "w/": "with",
                ]
            ),
        ]

        let smiley = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: ":)",
            currentText: ":) ",
            cursorPosition: 3,
            lists: customLists
        )
        XCTAssertEqual(smiley?.text, "😊 ")

        let heart = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: "hi <3",
            currentText: "hi <3 ",
            cursorPosition: 6,
            lists: customLists
        )
        XCTAssertEqual(heart?.text, "hi ❤️ ")

        let abbrWithDot = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: "etc",
            currentText: "etc.",
            cursorPosition: 4,
            lists: customLists
        )
        XCTAssertEqual(abbrWithDot?.text, "et cetera")

        let withSlash = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: "w/",
            currentText: "w/ ",
            cursorPosition: 3,
            lists: customLists
        )
        XCTAssertEqual(withSlash?.text, "with ")
    }

    // MARK: - Slash Commands & CmdLinePreferences Guards

    func testSlashCommandPrefixesAreSkippedWhileMessageWordsAfterPrefixExpand() {
        let listsWithSlashCommands = [
            AutoReplaceList(
                name: "Test",
                entries: [
                    "/shout": "SCREAM",
                    "/me": "MYSELF",
                    "/12": "TWELVE",
                    "brb": "be right back",
                    "ty": "thank you",
                ]
            ),
        ]

        XCTAssertNil(
            ChatAutoReplaceEngine.tryLiveReplace(
                previousText: "/shout",
                currentText: "/shout ",
                cursorPosition: 7,
                lists: listsWithSlashCommands,
                isLocalChat: true
            )
        )
        XCTAssertNil(
            ChatAutoReplaceEngine.tryLiveReplace(
                previousText: "/me",
                currentText: "/me ",
                cursorPosition: 4,
                lists: listsWithSlashCommands,
                isLocalChat: false
            )
        )
        XCTAssertNil(
            ChatAutoReplaceEngine.tryLiveReplace(
                previousText: "/12",
                currentText: "/12 ",
                cursorPosition: 4,
                lists: listsWithSlashCommands,
                isLocalChat: true
            )
        )

        let afterShout = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: "/shout brb",
            currentText: "/shout brb ",
            cursorPosition: 11,
            lists: listsWithSlashCommands,
            isLocalChat: true
        )
        XCTAssertEqual(afterShout?.text, "/shout be right back ")

        let afterChannel = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: "/12 ty",
            currentText: "/12 ty ",
            cursorPosition: 7,
            lists: listsWithSlashCommands,
            isLocalChat: true
        )
        XCTAssertEqual(afterChannel?.text, "/12 thank you ")

        let afterMe = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: "/me brb",
            currentText: "/me brb ",
            cursorPosition: 8,
            lists: listsWithSlashCommands,
            isLocalChat: false
        )
        XCTAssertEqual(afterMe?.text, "/me be right back ")

        // Non-chat local slash commands (e.g. /tp) are skipped in local chat
        XCTAssertNil(
            ChatAutoReplaceEngine.tryLiveReplace(
                previousText: "/tp brb",
                currentText: "/tp brb ",
                cursorPosition: 8,
                lists: listsWithSlashCommands,
                isLocalChat: true
            )
        )
    }

    func testViewerCommandLineInputsAreExcludedInLocalChatButNotInIm() {
        let isCmd: (String) -> Bool = { raw in
            let first = raw.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
            return first == "tp" || ChatAutoReplaceEngine.defaultViewerCommandWords.contains(first)
        }

        XCTAssertNil(
            ChatAutoReplaceEngine.tryLiveReplace(
                previousText: "tp",
                currentText: "tp ",
                cursorPosition: 3,
                lists: defaultLists,
                isLocalChat: true,
                commandLineEnabled: true,
                isViewerCommandInput: isCmd
            )
        )

        let inIm = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: "tp",
            currentText: "tp ",
            cursorPosition: 3,
            lists: defaultLists,
            isLocalChat: false,
            commandLineEnabled: true,
            isViewerCommandInput: isCmd
        )
        XCTAssertEqual(inIm?.text, "teleport ")

        let midSentence = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: "send tp",
            currentText: "send tp ",
            cursorPosition: 8,
            lists: defaultLists,
            isLocalChat: true,
            commandLineEnabled: true,
            isViewerCommandInput: isCmd
        )
        XCTAssertEqual(midSentence?.text, "send teleport ")

        XCTAssertTrue(ChatAutoReplaceEngine.isViewerCommandLineInput("gth 500"))
        XCTAssertTrue(ChatAutoReplaceEngine.isViewerCommandLineInput("dd 128"))
        XCTAssertFalse(ChatAutoReplaceEngine.isViewerCommandLineInput("hello world"))
    }

    // MARK: - Send-Time Expansion & Suppression

    func testSendTimeExpandsTrailingKeywordWithoutTrailingSpace() {
        XCTAssertEqual(
            ChatAutoReplaceEngine.expandFinalWordOnSend(text: "hello brb", lists: defaultLists),
            "hello be right back"
        )
        XCTAssertEqual(
            ChatAutoReplaceEngine.expandFinalWordOnSend(text: "hello brb!", lists: defaultLists),
            "hello be right back!"
        )
        XCTAssertEqual(
            ChatAutoReplaceEngine.expandFinalWordOnSend(
                text: "/shout ty",
                lists: defaultLists,
                isLocalChat: true
            ),
            "/shout thank you"
        )
    }

    func testUndoSuppressionPreventsReExpandingSameTokenOnSend() {
        let suppressed = AutoReplaceSuppression(startIndex: 0, keyword: "brb")
        XCTAssertEqual(
            ChatAutoReplaceEngine.expandFinalWordOnSend(
                text: "brb ",
                lists: defaultLists,
                suppressed: suppressed
            ),
            "brb "
        )
        XCTAssertEqual(
            ChatAutoReplaceEngine.expandFinalWordOnSend(
                text: "brb ty",
                lists: defaultLists,
                suppressed: suppressed
            ),
            "brb thank you"
        )
    }

    // MARK: - LLSD XML Codec

    func testLlsdXmlRoundTripPreservesOrderAndEntries() {
        let original = [
            AutoReplaceList(
                name: "Custom Emotes",
                entries: [
                    ":)": "😊",
                    "<3": "❤️",
                    "brb": "be right back soon",
                ]
            ),
            AutoReplaceList(
                name: "Spelling Corrections",
                entries: [
                    "teh": "the",
                    "recieve": "receive",
                ]
            ),
        ]

        let xml = AutoReplaceLlsdCodec.exportToXml(original)
        let result = AutoReplaceLlsdCodec.importFromXml(xml)
        XCTAssertEqual(result, .success(original))
    }

    func testLlsdImportAcceptsSingleListAndRejectsDtdOversizedAndInvalidSchemas() {
        let singleListXml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>Name</key><string>Firestorm Custom</string>
            <key>List</key><map>
                <key>wb</key><string>welcome back</string>
            </map>
        </map></llsd>
        """
        let singleResult = AutoReplaceLlsdCodec.importFromXml(singleListXml)
        XCTAssertEqual(
            singleResult,
            .success([AutoReplaceList(name: "Firestorm Custom", entries: ["wb": "welcome back"])])
        )

        let dtdXml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE llsd [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>
        <llsd><map><key>Lists</key><map /></map></llsd>
        """
        if case .failure(let error, _, _) = AutoReplaceLlsdCodec.importFromXml(dtdXml) {
            XCTAssertEqual(error, .malformedXml)
        } else {
            XCTFail("Expected DTD payload to fail with .malformedXml")
        }

        let badSchemaXml = "<llsd><array><string>not a map</string></array></llsd>"
        if case .failure(let error, let reason, _) = AutoReplaceLlsdCodec.importFromXml(badSchemaXml) {
            XCTAssertEqual(error, .invalidSchema)
            XCTAssertEqual(reason, .rootElementNotMap)
        } else {
            XCTFail("Expected non-map root to fail with .invalidSchema")
        }

        if case .failure(let error, _, _) = AutoReplaceLlsdCodec.importFromXml("   ") {
            XCTAssertEqual(error, .emptyInput)
        } else {
            XCTFail("Expected blank input to fail with .emptyInput")
        }

        let oversized = Data(repeating: 0x20, count: AutoReplaceLlsdCodec.maxImportBytes + 1)
        if case .failure(let error, let reason, _) = AutoReplaceLlsdCodec.importFromXmlData(oversized) {
            XCTAssertEqual(error, .tooLarge)
            XCTAssertEqual(reason, .tooLarge)
        } else {
            XCTFail("Expected > 2 MiB payload to fail with .tooLarge")
        }

        XCTAssertTrue(AutoReplaceLlsdCodec.exportToXml([]).contains("<llsd>"))

        // Untrimmed keywords and replacements are preserved verbatim.
        let untrimmedXml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>Name</key><string>  Spaced  </string>
            <key>List</key><map>
                <key> brb </key><string> be right back </string>
            </map>
        </map></llsd>
        """
        XCTAssertEqual(
            AutoReplaceLlsdCodec.importFromXml(untrimmedXml),
            .success([AutoReplaceList(name: "Spaced", entries: [" brb ": " be right back "])])
        )

        // Missing <llsd> root element must fail as malformedXml.
        let noLlsdRoot = "<map><key>Name</key><string>X</string><key>List</key><map/></map>"
        if case .failure(let error, let reason, _) = AutoReplaceLlsdCodec.importFromXml(noLlsdRoot) {
            XCTAssertEqual(error, .malformedXml)
            XCTAssertEqual(reason, .malformedXml)
        } else {
            XCTFail("Expected missing <llsd> root to fail with .malformedXml")
        }
    }

    // MARK: - Store & Live Controller

    @MainActor
    func testStorePersistsChangesAndFallsBackOnCorruptData() {
        let suiteName = "ChatAutoReplaceStoreTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = ChatAutoReplaceStore(defaults: defaults)
        XCTAssertFalse(store.isEnabled)
        XCTAssertEqual(store.lists.count, 2)

        store.setEnabled(true)
        XCTAssertTrue(store.addList(named: "Custom"))
        XCTAssertFalse(store.addList(named: "custom")) // duplicate case-insensitive
        XCTAssertTrue(store.upsertEntry(inList: "Custom", keyword: "gm", replacement: "good morning"))
        store.moveList(at: 2, delta: -2) // move "Custom" to index 0

        let reloaded = ChatAutoReplaceStore(defaults: defaults)
        XCTAssertTrue(reloaded.isEnabled)
        XCTAssertEqual(reloaded.lists.first?.name, "Custom")
        XCTAssertEqual(reloaded.lists.first?.entries["gm"], "good morning")

        // Corrupt persisted XML falls back safely to defaults
        defaults.set("<not valid xml", forKey: ChatAutoReplaceStore.listsXmlDefaultsKey)
        let recovered = ChatAutoReplaceStore(defaults: defaults)
        XCTAssertEqual(recovered.lists, DefaultAutoReplaceLists.defaults())
    }

    @MainActor
    func testControllerDefersDuringImeCompositionAndSupportsUndoSuppression() {
        let suiteName = "ChatAutoReplaceControllerTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = ChatAutoReplaceStore(defaults: defaults)
        store.setEnabled(true)

        @MainActor
        final class ImeFlag {
            var active = true
        }
        let imeFlag = ImeFlag()
        let controller = ChatAutoReplaceController(
            hasMarkedTextProvider: { imeFlag.active },
            timeoutMsProvider: { 6_000 }
        )

        // Deferred while IME marked text is active
        XCTAssertNil(
            controller.handleTextChange(
                from: "brb",
                to: "brb ",
                store: store,
                isLocalChat: true
            )
        )
        XCTAssertNil(controller.pendingUndo)

        // Active when IME is inactive
        imeFlag.active = false
        controller.resetTransientState()
        let replaced = controller.handleTextChange(
            from: "brb",
            to: "brb ",
            store: store,
            isLocalChat: true
        )
        XCTAssertEqual(replaced, "be right back ")
        XCTAssertEqual(controller.pendingUndo?.originalKeyword, "brb")

        // Undo restores exact keyword and cursor position and suppresses send-time re-expansion
        let restored = controller.undo()
        XCTAssertEqual(restored, "brb ")
        XCTAssertEqual(controller.lastCursorPosition, 4)
        XCTAssertNil(controller.pendingUndo)
        XCTAssertEqual(
            controller.expandForSend("brb ", store: store, isLocalChat: true),
            "brb "
        )

        // Accessible timeout extends when assistive technologies are active
        XCTAssertEqual(ChatAutoReplaceAccessibleTimeout.resolveTimeoutMs(assistiveTechActive: false), 6_000)
        XCTAssertEqual(ChatAutoReplaceAccessibleTimeout.resolveTimeoutMs(assistiveTechActive: true), 12_000)
    }
}
