import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Static accessibility audit ensuring Linkpoint's SwiftUI form inputs use
/// the shared `AccessibleLabeledField`, `AccessibleLabeledTextField`, or
/// `AccessibleLabeledSecureField` primitives so every form field displays a
/// persistent visible label and exposes a matching accessibility label per
/// WCAG 2.2 SC 3.3.2, 1.3.1, 4.1.2, and 2.5.3.
final class AccessibleTextFieldAuditTests: XCTestCase {
    // MARK: - Source tree helpers

    private static var linkpointSourceDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Linkpoint", isDirectory: true)
    }

    private func readLinkpointFile(_ fileName: String) throws -> String {
        let url = Self.linkpointSourceDirectory.appendingPathComponent(fileName)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func allLinkpointSwiftSources() throws -> [(name: String, content: String)] {
        let dir = Self.linkpointSourceDirectory
        let entries = try FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        return try entries
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { (name: $0.lastPathComponent, content: try String(contentsOf: $0, encoding: .utf8)) }
    }

    // MARK: - Scanner

    /// Explicitly allowlisted raw `TextField` usages:
    /// - Single-input search / filter bars
    /// - Single-input chat / IM / console / SLurl / reply bars
    /// - Single-field system `.alert` prompts
    /// - Custom-header fields that render persistent visible labels with custom chrome
    private static let rawFieldAllowlist: [String: [String]] = [
        // Single-input chat / IM / console composer bars
        "AppContentDispatcher.swift": [
            "L10n.Shell.Radar.messagePlaceholder.formatted(",
        ],
        "ChatScreenView.swift": [
            "TextField(placeholderText, text: $draft)",
            "TextField(L10n.Shell.Chat.channelNumberPlaceholder.key, text: $customChannelText)",
        ],
        "DockedPanelHostViews.swift": [
            "TextField(L10n.Shell.Docked.areaFilterPlaceholder.key, text: $queryText)",
            "TextField(L10n.Shell.Docked.enterConsoleCommand.key, text: $commandLine)",
        ],
        "MacroConsoleView.swift": [
            "TextField(L10n.Shell.Macro.commandPlaceholder.key, text: $commandLine)",
        ],
        "MessagesView.swift": [
            ".chatMessagesComposerPlaceholder,",
        ],
        "ScriptDialogView.swift": [
            "TextField(L10n.Shell.ScriptDialog.yourReply.key, text: $text)",
        ],
        "SharedChatComponents.swift": [
            "let field = TextField(hint, text: $text)",
        ],
        "WorldChatBar.swift": [
            "TextField(range.placeholder, text: $draftText)",
        ],
        // Single-input search / filter bars
        "ChatLogHistoryView.swift": [
            "TextField(L10n.Shell.Chat.filterByResidentChannelOr.key,",
        ],
        "FriendsScreenView.swift": [
            "TextField(L10n.Shell.Ui.filterResidents.key, text: $searchText)",
        ],
        "GroupInfoHubView.swift": [
            "L10n.Shell.Groups.searchMembersPlaceholder.key,",
        ],
        "LanguagePickerSheet.swift": [
            "L10n.Shell.Language.pickerSearchPlaceholder.key,",
        ],
        "GridSearchView.swift": [
            "TextField(selectedTab.placeholder, text: $queryText)",
        ],
        "InventoryAssetPickerSheetView.swift": [
            "TextField(L10n.Shell.Ui.searchLoadedInventory.key, text: $searchQuery)",
        ],
        "MoreHubStyle.swift": [
            "TextField(L10n.Common.search.key, text: $searchQuery)",
        ],
        // Single-field alerts and search bars
        "GraphicsSettingsView.swift": [
            "TextField(L10n.Shell.Graphics.presetNameEGClubbing.key, text: $newPresetName)",
        ],
        // Single-field rename-set system .alert prompt (s1655).
        "ClientAoSettings.swift": [
            "TextField(L10n.Shell.Ao.newSetName.key, text: $renameSetName)",
        ],
        "InventoryView.swift": [
            "TextField(L10n.Shell.Inventory.folderName.key, text: $newFolderName)",
            "TextField(L10n.Shell.Inventory.newName.key, text: $renameText)",
            "TextField(L10n.Shell.Inventory.searchLoadedFoldersItems.key, text: $filterQuery)",
            "TextField(L10n.Shell.Inventory.filterDestinationFolders.key, text: $searchQuery)",
        ],
        "OutfitsView.swift": [
            "TextField(L10n.Shell.Outfits.outfitName.key, text: $newOutfitName)",
            "TextField(L10n.Shell.Outfits.outfitName.key, text: $renameOutfitText)",
        ],
        // Localization scanner marker literal (not a SwiftUI TextField call)
        "LocalizationCatalogPolicy.swift": [
            "Array(\"TextField(\\\"\")",
        ],
        // Custom-header fields with persistent visible labels or single-input SLurl bar
        "EepEditorDrawerView.swift": [
            "\"Settings Asset Name\",",
        ],
        "MinimapView.swift": [
            "TextField(\"0–256\", text: $waypointXInput)",
            "TextField(\"0–256\", text: $waypointYInput)",
            "TextField(L10n.Shell.Minimap.region12812830Or.key, text: $slurlDestinationInput)",
        ],
        "SnapshotPreviewSheetView.swift": [
            "\"Snapshot Name\",",
            "\"Description\",",
        ],
        // Custom-header fields: persistent visible label above the input
        // plus a matching accessibility label (coordinate X/Y/Z, spend
        // limits, MCP endpoint URLs, sell-land price/buyer).
        "AbuseReportSheetView.swift": [
            "TextField(label, text: text)",
        ],
        "LindenSpendGuardrailsSettingsView.swift": [
            "text: $dailyCapInput",
            "text: $singleThresholdInput",
            "text: $duplicateWindowInput",
        ],
        "McpControlCenterView.swift": [
            "McpControlCenterPolicy.publicFieldPlaceholder,",
            "McpControlCenterPolicy.relayFieldPlaceholder,",
        ],
        "ParcelInfoView.swift": [
            "text: $priceText",
            "text: $authorizedBuyerText",
        ],
        // Single-field rename alert, single-input SLurl bar, and
        // single-input history / places search bars.
        "PlacesDrawerView.swift": [
            "TextField(L10n.Shell.WorldMap.landmarkNameA11y.key, text: $renameDraft)",
            "TextField(L10n.Shell.Automation.landmarkPlaceholder.key, text: $slurlInput)",
            "TextField(TeleportHistoryDropdownPolicy.searchPlaceholder, text: $historyQuery)",
            "TextField(GridSearchTab.places.placeholder, text: $searchQuery)",
        ],
    ]

    /// Files that define the shared primitives themselves.
    private static let excludedFiles: Set<String> = [
        "AccessibleControls.swift",
    ]

    private static let rawFieldPattern = #"\b(?:TextField|SecureField)\s*\("#

    /// Scans Swift source files for raw `TextField(` or `SecureField(` form inputs
    /// that are not wrapped in `AccessibleLabeledField(` and not explicitly allowlisted.
    static func findUnlabeledTextFieldViolations(
        sources: [(name: String, content: String)],
        allowlist: [String: [String]] = rawFieldAllowlist
    ) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: rawFieldPattern) else {
            return ["Failed to compile rawFieldPattern"]
        }

        var violations: [String] = []

        for source in sources {
            if excludedFiles.contains(source.name) { continue }
            let lines = source.content.components(separatedBy: .newlines)
            let fileAllowlist = allowlist[source.name] ?? []

            for (index, rawLine) in lines.enumerated() {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") || trimmed.hasPrefix("/*") || trimmed.hasPrefix("*") {
                    continue
                }

                let nsRange = NSRange(trimmed.startIndex ..< trimmed.endIndex, in: trimmed)
                guard regex.firstMatch(in: trimmed, range: nsRange) != nil else {
                    continue
                }

                // Skip calls wrapped directly inside `AccessibleLabeledField(...) { ... }`.
                let precedingStart = max(0, index - 8)
                let precedingWindow = lines[precedingStart ..< index].joined(separator: "\n")
                if precedingWindow.contains("AccessibleLabeledField(") {
                    continue
                }

                // Skip explicitly allowlisted single-input bars, single-field alerts, or custom-header inputs.
                let surroundingEnd = min(lines.count - 1, index + 2)
                let surroundingWindow = lines[index ... surroundingEnd].joined(separator: "\n")
                if fileAllowlist.contains(where: { surroundingWindow.contains($0) }) {
                    continue
                }

                violations.append("\(source.name):\(index + 1): \(trimmed)")
            }
        }

        return violations
    }

    // MARK: - Tests

    func testAccessibleControlsExportsLabeledFieldPrimitives() throws {
        let content = try readLinkpointFile("AccessibleControls.swift")

        guard let swiftUIGuardRange = content.range(of: "#if canImport(SwiftUI)\n\n    // MARK: - Accessible rows"),
              let sectionEndRange = content.range(
                  of: "\n#endif",
                  range: swiftUIGuardRange.upperBound ..< content.endIndex
              )
        else {
            XCTFail("AccessibleControls.swift must contain a cross-platform #if canImport(SwiftUI) Accessible rows section")
            return
        }

        let crossPlatformSwiftUISection = String(
            content[swiftUIGuardRange.lowerBound ..< sectionEndRange.lowerBound]
        )

        XCTAssertFalse(
            crossPlatformSwiftUISection.contains("canImport(UIKit)"),
            "Accessible rows section must stay cross-platform (no UIKit guard)"
        )

        XCTAssertTrue(
            crossPlatformSwiftUISection.contains("struct AccessibleLabeledField<Content: View>: View"),
            "AccessibleControls.swift must export AccessibleLabeledField inside #if canImport(SwiftUI)"
        )
        XCTAssertTrue(
            crossPlatformSwiftUISection.contains("struct AccessibleLabeledTextField: View"),
            "AccessibleControls.swift must export AccessibleLabeledTextField inside #if canImport(SwiftUI)"
        )
        XCTAssertTrue(
            crossPlatformSwiftUISection.contains("struct AccessibleLabeledSecureField: View"),
            "AccessibleControls.swift must export AccessibleLabeledSecureField inside #if canImport(SwiftUI)"
        )
        XCTAssertTrue(
            crossPlatformSwiftUISection.contains("_ label: String"),
            "Shared labeled field primitives must provide String label initializers"
        )
        XCTAssertTrue(
            crossPlatformSwiftUISection.contains("_ label: LocalizedStringKey"),
            "Shared labeled field primitives must provide LocalizedStringKey label initializers"
        )
        XCTAssertTrue(
            crossPlatformSwiftUISection.contains(".linkpointFont(.caption)"),
            "Shared labeled field primitives must style visible labels with .linkpointFont(.caption)"
        )
        XCTAssertTrue(
            crossPlatformSwiftUISection.contains(".accessibilityHidden(true)"),
            "Shared labeled field primitives must hide decorative visible labels from VoiceOver"
        )
        XCTAssertTrue(
            crossPlatformSwiftUISection.contains("AccessibleControlsDefaults.minControlRowHeight"),
            "Shared labeled field primitives must enforce the 44pt minimum touch-target height"
        )
    }

    func testAllMigratedViewsUseSharedLabeledFieldPrimitives() throws {
        let migratedFiles = [
            "AssetUploadViews.swift",
            "BuildStudioSheetView.swift",
            "CalendarEventComposerView.swift",
            "CameraView.swift",
            "ClientAoSettings.swift",
            "ContactsView.swift",
            "CrashReportPopup.swift",
            "DiagnosticsViews.swift",
            "DirectorViews.swift",
            "InventoryShoppingToolsViews.swift",
            "LindenPaymentModal.swift",
            "LinkpointApp.swift",
            "LoginView.swift",
            "MacroConsoleView.swift",
            "OmnifilterViews.swift",
            "PresenceViews.swift",
            "ShapeStudioSheet.swift",
            "TextModeView.swift",
            "WorldMapView.swift",
            "AbuseReportSheetView.swift",
            "DockedPanelHostViews.swift",
            "GestureEditorSheetView.swift",
            "GroupInfoHubView.swift",
            "PlacesDrawerView.swift",
            "RoutinesAndRulesView.swift",
        ]

        for fileName in migratedFiles {
            let content = try readLinkpointFile(fileName)
            let usesPrimitive = content.contains("AccessibleLabeledField(")
                || content.contains("AccessibleLabeledTextField(")
                || content.contains("AccessibleLabeledSecureField(")
            XCTAssertTrue(
                usesPrimitive,
                "\(fileName) must use AccessibleLabeledField, AccessibleLabeledTextField, or AccessibleLabeledSecureField"
            )
        }
    }

    func testShapeStudioSaveAsUsesSheetNotAlert() throws {
        let content = try readLinkpointFile("ShapeStudioSheet.swift")
        XCTAssertFalse(
            content.contains(".alert(\"Save Shape As\""),
            "ShapeStudioSheet.swift must replace the two-field Save Shape As .alert with a .sheet"
        )
        XCTAssertTrue(
            content.contains(".sheet(isPresented: $showingSaveAsAlert)"),
            "ShapeStudioSheet.swift must present Save Shape As in a .sheet"
        )
        XCTAssertTrue(
            content.contains("BodyShapeEditorPolicy.sanitizeSaveAsName(saveAsNameDraft)"),
            "ShapeStudioSheet.swift must preserve BodyShapeEditorPolicy.sanitizeSaveAsName validation"
        )
    }

    func testNoUnlabeledTextFieldOrSecureFieldUsagesInLinkpoint() throws {
        let sources = try allLinkpointSwiftSources()
        let violations = Self.findUnlabeledTextFieldViolations(sources: sources)
        XCTAssertTrue(
            violations.isEmpty,
            "Found raw TextField/SecureField form inputs without AccessibleLabeledField/TextField/SecureField:\n"
                + violations.joined(separator: "\n")
        )
    }

    func testScannerFlagsRawTextFieldAndSecureFieldRegressions() {
        let sample = """
        struct ExampleForm: View {
            @State var name = ""
            @State var password = ""
            @State var wrapped = ""
            @State var search = ""

            var body: some View {
                Form {
                    TextField("Unlabeled name", text: $name)
                    SecureField("Unlabeled password", text: $password)
                    AccessibleLabeledTextField("Labeled name", text: $name)
                    AccessibleLabeledSecureField("Labeled password", text: $password)
                    AccessibleLabeledField("Wrapped") {
                        TextField("Wrapped prompt", text: $wrapped)
                    }
                    TextField("Search items", text: $search)
                }
            }
        }
        """

        let violations = Self.findUnlabeledTextFieldViolations(
            sources: [(name: "ExampleForm.swift", content: sample)],
            allowlist: ["ExampleForm.swift": ["TextField(\"Search items\", text: $search)"]]
        )

        XCTAssertEqual(violations.count, 2)
        XCTAssertTrue(violations.contains { $0.contains("Unlabeled name") })
        XCTAssertTrue(violations.contains { $0.contains("Unlabeled password") })
    }
}

// Session 2004: slider numeric-editor focus return
// (Android 2f76d674).
final class SliderNumericEditorFocusPolicyTests: XCTestCase {
    private typealias Policy =
        AccessibleControlsDefaults.SliderNumericEditorFocusPolicy

    func testCloseReturnsFocusToValueChip() {
        XCTAssertEqual(
            Policy.editorCloseFocusAction(
                editorHadFocus: true,
                valueChipFocusRequestSucceeded: true
            ),
            .returnFocusToValueChip
        )
    }

    func testCloseFallsBackToClearFocus() {
        XCTAssertEqual(
            Policy.editorCloseFocusAction(
                editorHadFocus: true,
                valueChipFocusRequestSucceeded: false
            ),
            .clearFocus
        )
    }

    func testCloseWithoutEditorFocusDoesNothing() {
        for chip in [true, false] {
            XCTAssertEqual(
                Policy.editorCloseFocusAction(
                    editorHadFocus: false,
                    valueChipFocusRequestSucceeded: chip
                ),
                .none
            )
        }
    }

    func testCommitClosesBeforeClearingAndCommitsLast() {
        XCTAssertEqual(
            Policy.commitSteps(
                isEditing: true,
                hasNumericInputConfig: true,
                parsedValueIsValid: true
            ),
            [.closeEditor, .clearFocus, .commitParsedValue]
        )
        XCTAssertEqual(
            Policy.commitSteps(
                isEditing: true,
                hasNumericInputConfig: true,
                parsedValueIsValid: false
            ),
            [.closeEditor, .clearFocus]
        )
    }

    func testCommitIsNoOpWhenNotEditingOrUnconfigured() {
        XCTAssertEqual(
            Policy.commitSteps(
                isEditing: false,
                hasNumericInputConfig: true,
                parsedValueIsValid: true
            ),
            []
        )
        XCTAssertEqual(
            Policy.commitSteps(
                isEditing: true,
                hasNumericInputConfig: false,
                parsedValueIsValid: true
            ),
            []
        )
    }

    func testBlurCommitsOnlyWhileEditing() {
        XCTAssertTrue(Policy.shouldCommitOnBlur(isEditing: true))
        XCTAssertFalse(Policy.shouldCommitOnBlur(isEditing: false))
    }
}
