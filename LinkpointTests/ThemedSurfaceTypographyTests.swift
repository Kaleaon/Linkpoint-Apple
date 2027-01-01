// LinkpointTests/ThemedSurfaceTypographyTests.swift
//
// Unit tests and static source-scan guardrails for Linkpoint's shared
// themed surface modifiers, semantic typography system (`UiFontScale.swift`),
// and semantic geometry tokens (`Theme.swift`).

import Foundation
import SwiftUI
import XCTest

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ThemedSurfaceTypographyTests: XCTestCase {
    // MARK: - LinkpointTextStyle semantic base sizes

    func testSemanticTextStyleBasePointSizes() {
        XCTAssertEqual(LinkpointTextStyle.largeTitle.basePointSize, 34)
        XCTAssertEqual(LinkpointTextStyle.title2.basePointSize, 22)
        XCTAssertEqual(LinkpointTextStyle.title3.basePointSize, 20)
        XCTAssertEqual(LinkpointTextStyle.headline.basePointSize, 17)
        XCTAssertEqual(LinkpointTextStyle.body.basePointSize, 17)
        XCTAssertEqual(LinkpointTextStyle.callout.basePointSize, 16)
        XCTAssertEqual(LinkpointTextStyle.subheadline.basePointSize, 15)
        XCTAssertEqual(LinkpointTextStyle.footnote.basePointSize, 13)
        XCTAssertEqual(LinkpointTextStyle.caption.basePointSize, 12)
        XCTAssertEqual(LinkpointTextStyle.caption2.basePointSize, 11)
    }

    func testSemanticTextStyleRespectsLayoutPackDesigns() {
        let terminal = LayoutPacks.terminal
        XCTAssertEqual(LinkpointTextStyle.largeTitle.design(for: terminal), terminal.displayDesign)
        XCTAssertEqual(LinkpointTextStyle.title2.design(for: terminal), terminal.displayDesign)
        XCTAssertEqual(LinkpointTextStyle.body.design(for: terminal), terminal.bodyDesign)
        XCTAssertEqual(LinkpointTextStyle.footnote.design(for: terminal), terminal.bodyDesign)

        let polished = LayoutPacks.polished
        XCTAssertEqual(LinkpointTextStyle.largeTitle.design(for: polished), polished.displayDesign)
        XCTAssertEqual(LinkpointTextStyle.body.design(for: polished), polished.bodyDesign)
        XCTAssertEqual(LinkpointTextStyle.headline.defaultWeight, .semibold)
        XCTAssertEqual(LinkpointTextStyle.body.defaultWeight, .regular)
    }

    // MARK: - Non-compounding explicit scale multipliers

    func testScaledSizeMultipliersDoNotCompoundAcrossToggles() {
        let base: CGFloat = 16
        let sequence: [(CGFloat, CGFloat)] = [
            (1.0, 16.0),
            (1.25, 20.0),
            (1.50, 24.0),
            (1.25, 20.0),
            (1.0, 16.0),
            (1.50, 24.0),
            (1.0, 16.0),
        ]
        for (multiplier, expected) in sequence {
            XCTAssertEqual(
                UiFontScale.scaledSize(base, multiplier: multiplier),
                expected,
                accuracy: 0.001
            )
        }
    }

    // MARK: - Semantic corner roles & sheet presentation chrome

    func testSemanticCornerTokensResolveAcrossLayoutPacks() {
        let polished = LayoutPacks.polished
        XCTAssertEqual(polished.cornerRadius(.small), polished.cornerSmall)
        XCTAssertEqual(polished.cornerRadius(.medium), polished.cornerMedium)
        XCTAssertEqual(polished.cornerRadius(.large), polished.cornerLarge)

        for zeroRadiusPack in [LayoutPacks.metro, LayoutPacks.win95] {
            XCTAssertEqual(zeroRadiusPack.cornerRadius(.small), 0)
            XCTAssertEqual(zeroRadiusPack.cornerRadius(.medium), 0)
            XCTAssertEqual(zeroRadiusPack.cornerRadius(.large), 0)
        }

        for sharpPack in [
            LayoutPacks.winamp,
            LayoutPacks.terminal,
            LayoutPacks.press,
            LayoutPacks.pipboy,
        ] {
            XCTAssertLessThanOrEqual(sharpPack.cornerRadius(.large), 4)
            XCTAssertLessThanOrEqual(sharpPack.cornerRadius(.small), sharpPack.cornerRadius(.medium))
            XCTAssertLessThanOrEqual(sharpPack.cornerRadius(.medium), sharpPack.cornerRadius(.large))
        }

        let metroTheme = LinkpointTheme(
            palette: Palettes.default,
            layout: LayoutPacks.metro
        )
        XCTAssertEqual(metroTheme.cornerRadius(.small), 0)
        XCTAssertEqual(metroTheme.cornerRadius(.medium), 0)
        XCTAssertEqual(metroTheme.cornerRadius(.large), 0)
    }

    func testSheetChromePresentationAppliesOnlyToModalSheets() {
        XCTAssertTrue(
            SheetChromeModifier.shouldApplyModalPresentationChrome(
                override: nil,
                environment: .modalSheet,
                embeddedInNavigationStack: false
            )
        )
        XCTAssertTrue(
            SheetChromeModifier.shouldApplyModalPresentationChrome(
                override: .modalSheet,
                environment: .dockedPanel,
                embeddedInNavigationStack: false
            )
        )
        XCTAssertFalse(
            SheetChromeModifier.shouldApplyModalPresentationChrome(
                override: nil,
                environment: .dockedPanel,
                embeddedInNavigationStack: false
            )
        )
        XCTAssertFalse(
            SheetChromeModifier.shouldApplyModalPresentationChrome(
                override: .dockedPanel,
                environment: .modalSheet,
                embeddedInNavigationStack: false
            )
        )
        XCTAssertFalse(
            SheetChromeModifier.shouldApplyModalPresentationChrome(
                override: .modalSheet,
                environment: .modalSheet,
                embeddedInNavigationStack: true
            )
        )

        XCTAssertEqual(
            SheetChromeModifier.resolvedPresentationCornerRadius(
                layout: LayoutPacks.metro,
                override: nil,
                environment: .modalSheet
            ),
            0
        )
        XCTAssertEqual(
            SheetChromeModifier.resolvedPresentationCornerRadius(
                layout: LayoutPacks.win95,
                override: nil,
                environment: .modalSheet
            ),
            0
        )
        XCTAssertEqual(
            SheetChromeModifier.resolvedPresentationCornerRadius(
                layout: LayoutPacks.polished,
                override: nil,
                environment: .modalSheet
            ),
            LayoutPacks.polished.cornerLarge
        )
        XCTAssertNil(
            SheetChromeModifier.resolvedPresentationCornerRadius(
                layout: LayoutPacks.polished,
                override: .dockedPanel,
                environment: .modalSheet
            )
        )
        XCTAssertNil(
            SheetChromeModifier.resolvedPresentationCornerRadius(
                layout: LayoutPacks.polished,
                override: nil,
                environment: .modalSheet,
                embeddedInNavigationStack: true
            )
        )
    }

    // MARK: - Semantic spacing and corner roles

    func testGeometrySpacingAndCornerRolesResolveForKeyLayoutPacks() {
        let polished = LinkpointTheme.resolve(paletteKey: nil, layoutKey: "polished")
        XCTAssertEqual(polished.spacing(.none), 0)
        XCTAssertEqual(polished.spacing(.micro), 3.5)
        XCTAssertEqual(polished.spacing(.compact), 7)
        XCTAssertEqual(polished.spacing(.cozy), 10.5)
        XCTAssertEqual(polished.spacing(.regular), 14)
        XCTAssertEqual(polished.spacing(.comfortable), 17.5)
        XCTAssertEqual(polished.spacing(.relaxed), 21)
        XCTAssertEqual(polished.spacing(.spacious), 28)
        XCTAssertEqual(polished.cornerRadius(.small), 10)
        XCTAssertEqual(polished.cornerRadius(.medium), 16)
        XCTAssertEqual(polished.cornerRadius(.large), 22)

        let compact = LinkpointTheme.resolve(paletteKey: nil, layoutKey: "compact")
        XCTAssertEqual(compact.spacing(.none), 0)
        XCTAssertEqual(compact.spacing(.micro), 2.5)
        XCTAssertEqual(compact.spacing(.compact), 5)
        XCTAssertEqual(compact.spacing(.cozy), 7.5)
        XCTAssertEqual(compact.spacing(.regular), 10)
        XCTAssertEqual(compact.spacing(.comfortable), 12.5)
        XCTAssertEqual(compact.spacing(.relaxed), 15)
        XCTAssertEqual(compact.spacing(.spacious), 20)
        XCTAssertEqual(compact.cornerRadius(.small), 6)
        XCTAssertEqual(compact.cornerRadius(.medium), 10)
        XCTAssertEqual(compact.cornerRadius(.large), 14)

        let metro = LinkpointTheme.resolve(paletteKey: nil, layoutKey: "metro")
        XCTAssertEqual(metro.spacing(.regular), 14)
        XCTAssertEqual(metro.spacing(.compact), 7)
        XCTAssertEqual(metro.cornerRadius(.small), 0)
        XCTAssertEqual(metro.cornerRadius(.medium), 0)
        XCTAssertEqual(metro.cornerRadius(.large), 0)

        let win95 = LinkpointTheme.resolve(paletteKey: nil, layoutKey: "win95")
        XCTAssertEqual(win95.spacing(.regular), 12)
        XCTAssertEqual(win95.spacing(.compact), 6)
        XCTAssertEqual(win95.cornerRadius(.small), 0)
        XCTAssertEqual(win95.cornerRadius(.medium), 0)
        XCTAssertEqual(win95.cornerRadius(.large), 0)
    }

    func testGeometrySpacingRoleClampsNonFiniteOrNegativeUnits() {
        var negativePack = LayoutPacks.compact
        negativePack.spacingUnit = -8
        XCTAssertEqual(negativePack.spacing(.regular), 0)

        var nanPack = LayoutPacks.polished
        nanPack.spacingUnit = .nan
        XCTAssertEqual(nanPack.spacing(.regular), 0)
    }

    // MARK: - Static source-scan regression guardrails

    private func scanLinkpointSwiftFiles(
        excluding excludedFiles: [String: Bool],
        visitLine: (_ fileName: String, _ lineNumber: Int, _ line: String, _ trimmed: String) -> Void
    ) throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL.deletingLastPathComponent().deletingLastPathComponent()
        let linkpointDir = repoRoot.appendingPathComponent("Linkpoint", isDirectory: true)

        guard FileManager.default.fileExists(atPath: linkpointDir.path) else {
            return
        }

        let entries = try FileManager.default.contentsOfDirectory(
            at: linkpointDir,
            includingPropertiesForKeys: nil
        )
        let swiftFiles = entries
            .filter { $0.pathExtension == "swift" && excludedFiles[$0.lastPathComponent] != true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        let optOutMarker = "linkpoint-theme-opt-out:"
        for fileURL in swiftFiles {
            let fileName = fileURL.lastPathComponent
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            let lines = content.components(separatedBy: .newlines)
            for (index, line) in lines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") || line.contains(optOutMarker) {
                    continue
                }
                visitLine(fileName, index + 1, line, trimmed)
            }
        }
    }

    func testViewsContainNoUnexemptedFixedPointFontsOrSystemBackgrounds() throws {
        let fixedFontPattern = try NSRegularExpression(
            pattern: #"\.font\(\s*\.system\s*\(\s*size:"#
        )
        let systemBgPattern = try NSRegularExpression(
            pattern: #"Color\s*\(\s*\.(?:systemBackground|secondarySystemBackground|tertiarySystemBackground)\s*\)|UIColor\.(?:systemBackground|secondarySystemBackground|tertiarySystemBackground)\b"#
        )
        let hardcodedCornerPattern = try NSRegularExpression(
            pattern: #"\bRoundedRectangle\s*\(\s*cornerRadius\s*:\s*[0-9]+(?:\.[0-9]+)?\b"#
        )
        let sheetPresentationCornerPattern = try NSRegularExpression(
            pattern: #"\.presentationCornerRadius\("#
        )
        let sheetPresentationBgPattern = try NSRegularExpression(
            pattern: #"\.presentationBackground\("#
        )
        let sheetPaneTitlePattern = try NSRegularExpression(
            pattern: #"\.linkpointSheetPaneTitle\("#
        )

        var violations: [String] = []
        var sawSheetChromeFile = false
        var sawSheetPresentationCorner = false
        var sawSheetPresentationBg = false
        var sawSheetPaneTitle = false

        try scanLinkpointSwiftFiles(excluding: ["UiFontScale.swift": true]) { fileName, lineNumber, line, trimmed in
            let nsRange = NSRange(line.startIndex ..< line.endIndex, in: line)
            if fileName == "SheetChromeModifier.swift" {
                sawSheetChromeFile = true
                if sheetPresentationCornerPattern.firstMatch(in: line, range: nsRange) != nil {
                    sawSheetPresentationCorner = true
                }
                if sheetPresentationBgPattern.firstMatch(in: line, range: nsRange) != nil {
                    sawSheetPresentationBg = true
                }
                if sheetPaneTitlePattern.firstMatch(in: line, range: nsRange) != nil {
                    sawSheetPaneTitle = true
                }
            }
            if fixedFontPattern.firstMatch(in: line, range: nsRange) != nil {
                violations.append("\(fileName):\(lineNumber): fixed-point font (\(trimmed))")
            }
            if systemBgPattern.firstMatch(in: line, range: nsRange) != nil {
                violations.append("\(fileName):\(lineNumber): system background (\(trimmed))")
            }
            let isCornerExempt = fileName == "Theme.swift"
                || fileName == "Palettes.swift"
                || fileName == "ThemedToolChrome.swift"
            if !isCornerExempt,
               hardcodedCornerPattern.firstMatch(in: line, range: nsRange) != nil {
                violations.append("\(fileName):\(lineNumber): hardcoded corner radius (\(trimmed))")
            }
        }

        if sawSheetChromeFile {
            if !sawSheetPresentationCorner {
                violations.append("SheetChromeModifier.swift: missing .presentationCornerRadius(...)")
            }
            if !sawSheetPresentationBg {
                violations.append("SheetChromeModifier.swift: missing .presentationBackground(...)")
            }
            if !sawSheetPaneTitle {
                violations.append("SheetChromeModifier.swift: missing .linkpointSheetPaneTitle(...)")
            }
        }

        XCTAssertEqual(
            violations,
            [],
            "Found un-exempted fixed-point fonts or system backgrounds in Linkpoint/*.swift:\n"
                + violations.joined(separator: "\n")
        )
    }

    /// Ratcheted per-file caps for legacy unexempted `cornerRadius:`, `spacing:`,
    /// and `.padding(...)` numeric literals in non-theme views.
    /// Any file omitted from this table (including all migrated priority views and
    /// all newly added views) has an enforced ceiling of 0.
    private static let geometryLiteralCeilings: [String: Int] = [
        "AbuseReportSheetView.swift": 10,
        "AccessibleControls.swift": 35,
        "AccountCreationView.swift": 4,
        "AdaptiveSplitCockpit.swift": 6,
        "AnimationExplorerDrawerView.swift": 20,
        "AppContentDispatcher.swift": 80,
        "AppUpdateViews.swift": 1,
        "AppearancePreview.swift": 6,
        "AppearanceViews.swift": 35,
        "AssetStreamingView.swift": 1,
        "AssetUploadViews.swift": 45,
        "AttachmentPointPickerSheet.swift": 1,
        "AvatarComplexitySummaryView.swift": 9,
        "AvatarHealthSheetView.swift": 20,
        "BackgroundSessionSettingsView.swift": 11,
        "BeaconsPanelView.swift": 2,
        "BoundedFlowActionRowPolicy.swift": 2,
        "BuildStudioSheetView.swift": 84,
        "CacheSettingsView.swift": 1,
        "CalendarEventComposerView.swift": 4,
        "CameraTextureCaptureSheetView.swift": 20,
        "CameraView.swift": 3,
        "ChangeThumbnailSheetView.swift": 8,
        "ChatAutoReplaceSettingsView.swift": 7,
        "ChatAutoReplaceUndoBanner.swift": 4,
        "ChatIntelligenceViews.swift": 24,
        "ChatLogHistoryView.swift": 9,
        "ChatModernisation.swift": 4,
        "ChatScreenView.swift": 37,
        "ClientAoSettings.swift": 3,
        "CockpitDragDropHost.swift": 5,
        "ContactSetsViews.swift": 32,
        "ContactsView.swift": 12,
        "CrashReportPopup.swift": 10,
        "CustomThemeStudioView.swift": 27,
        "DesignPackShells.swift": 132,
        "DeveloperSettingsView.swift": 2,
        "DiagnosticsSummary.swift": 8,
        "DiagnosticsViews.swift": 7,
        "DirectorViews.swift": 5,
        "DockedPanelHostViews.swift": 114,
        "DockedSessionWindow.swift": 10,
        "EepEditorDrawerView.swift": 17,
        "EventKitCalendarCoordinator.swift": 1,
        "ExperiencesViews.swift": 25,
        "FeaturedDesignCombo.swift": 8,
        "FocusRingPolicy.swift": 1,
        "FriendsScreenView.swift": 34,
        "GamepadMappingView.swift": 23,
        "GestureEditorSheetView.swift": 4,
        "GesturesSheet.swift": 7,
        "GraphicsSettingsView.swift": 10,
        "GridSearchView.swift": 39,
        "GroupInfoHubView.swift": 90,
        "GyroCameraController.swift": 1,
        "HelpAndAboutView.swift": 5,
        "HudMacroStripOverlayView.swift": 7,
        "HudPrecisionLoupeOverlayView.swift": 11,
        "InventoryAssetPickerSheetView.swift": 29,
        "InventoryItemPropertiesSheetView.swift": 28,
        "InventoryLandmarkInspectorSheet.swift": 19,
        "InventoryLinkManagerSheetView.swift": 28,
        "InventorySharePickerSheetView.swift": 3,
        "InventoryShoppingToolsViews.swift": 34,
        "LSLEditorSheetView.swift": 28,
        "LanguagePickerSheet.swift": 11,
        "LanguageSettingsView.swift": 2,
        "LindeXQuoteService.swift": 1,
        "LindenPaymentModal.swift": 32,
        "LindenSpendGuardrailsSettingsView.swift": 3,
        "LinkpointApp.swift": 50,
        "LocalTexturePickerSheetView.swift": 11,
        "LocalTextureSketchpadSheetView.swift": 11,
        "LodDebugOverlay.swift": 3,
        "LoginPackChrome.swift": 1,
        "LoginView.swift": 47,
        "MacroConsoleView.swift": 1,
        "MarketplaceListingsSheetView.swift": 37,
        "MarketplacePolicy.swift": 1,
        "McpControlCenterView.swift": 21,
        "MediaSettingsSheetView.swift": 26,
        "MessagesView.swift": 29,
        "MicSoundRecorderSheetView.swift": 12,
        "MoreHubStyle.swift": 16,
        "MotionInterpolationView.swift": 4,
        "MuteAndBlacklistView.swift": 12,
        "NarrowRowMigrationPolicy.swift": 3,
        "NotificationCenterViews.swift": 46,
        "NotificationPresentationViews.swift": 51,
        "ObjectContentsWorkspaceView.swift": 3,
        "OfflineCompanionHubView.swift": 18,
        "OfflineOutboxReviewSheet.swift": 14,
        "OmnifilterViews.swift": 6,
        "OnboardingViews.swift": 18,
        "OutfitLookbookSheetView.swift": 31,
        "OutfitsView.swift": 70,
        "PaidGroupInviteConfirmationSheet.swift": 6,
        "ParcelInfoView.swift": 75,
        "ParcelMediaFilterViews.swift": 9,
        "ParcelVideoPlayerSheetView.swift": 9,
        "PhotoToolsLookControlsView.swift": 8,
        "PresenceViews.swift": 14,
        "QuickPrefsViews.swift": 31,
        "RecentPeopleView.swift": 28,
        "RecordingConsentView.swift": 2,
        "RegionEstateView.swift": 9,
        "ReliabilityPrimitives.swift": 11,
        "ResidentProfileSheet.swift": 42,
        "ResidentSocialActionsSection.swift": 13,
        "RlvaAuditSheetView.swift": 5,
        "RoutinesAndRulesView.swift": 35,
        "SavedAccountsSheet.swift": 4,
        "ScriptDebugConsoleView.swift": 10,
        "ScriptDialogView.swift": 5,
        "ScriptInfoView.swift": 3,
        "SearchActionsViews.swift": 25,
        "SessionRecoveryBannerView646.swift": 2,
        "SettingsBackupView.swift": 3,
        "SettingsThemeStyle.swift": 2,
        "ShapeStudioSheet.swift": 27,
        "SharedChatComponents.swift": 28,
        "SharedMediaSheetView.swift": 18,
        "SheetChromeModifier.swift": 6,
        "ShoppingSheetsViews.swift": 31,
        "SnapshotPreviewSheetView.swift": 55,
        "SoundExplorerView.swift": 7,
        "SoundSettingsView.swift": 23,
        "SpotShadowView.swift": 2,
        "SystemDialogPolicy.swift": 5,
        "TeleportProgressView.swift": 12,
        "TextModeView.swift": 3,
        "ThemedToolChrome.swift": 78,
        "TranscriptSearchViews.swift": 18,
        "ViewerNoticeBannerView.swift": 5,
        "ViewerUriSheets.swift": 2,
        "ViewportParcelStatusPill.swift": 16,
        "VisualLensCropOverlayView.swift": 12,
        "VisualLensSheetView.swift": 24,
        "VoiceControlsView.swift": 3,
        "VoiceLiveCaptionOverlayView.swift": 8,
        "VoiceMixerView.swift": 16,
        "VoiceModerationView.swift": 2,
        "VoiceSharedComponents.swift": 8,
        "WorldBottomEndCluster.swift": 10,
        "WorldChatBar.swift": 17,
        "WorldCockpit.swift": 1,
        "WorldInputSettings.swift": 5,
        "WorldMapView.swift": 67,
        "WorldMovementPad.swift": 4,
        "WorldToolsMenu.swift": 11,
    ]

    func testViewsRespectGeometryLiteralRatchetAndNoRawCardRadii() throws {
        let cornerPattern = try NSRegularExpression(
            pattern: #"\bcornerRadius\s*:\s*\d+(?:\.\d+)?\b"#
        )
        let spacingPattern = try NSRegularExpression(
            pattern: #"\bspacing\s*:\s*\d+(?:\.\d+)?\b"#
        )
        let paddingPattern = try NSRegularExpression(
            pattern: #"\.padding\s*\(\s*(?:[^()\n]*,\s*)?\d+(?:\.\d+)?\s*\)"#
        )
        let rawCardSurfaceRadiusPattern = try NSRegularExpression(
            pattern: #"\.linkpointCardSurface\s*\(\s*cornerRadius\s*:\s*\d+(?:\.\d+)?\s*\)"#
        )
        let spacingUnitClampPattern = try NSRegularExpression(
            pattern: #"max\s*\(\s*(?:theme\.)?layout\.spacingUnit\s*,\s*\d+(?:\.\d+)?\s*\)"#
        )

        var countsByFile: [String: Int] = [:]
        var directViolations: [String] = []

        try scanLinkpointSwiftFiles(
            excluding: [
                "Theme.swift": true,
                "Palettes.swift": true,
                "UiFontScale.swift": true,
            ]
        ) { fileName, lineNumber, line, trimmed in
            let nsRange = NSRange(line.startIndex ..< line.endIndex, in: line)
            if rawCardSurfaceRadiusPattern.firstMatch(in: line, range: nsRange) != nil {
                directViolations.append(
                    "\(fileName):\(lineNumber): raw numeric .linkpointCardSurface(cornerRadius:) override (\(trimmed))"
                )
            }
            if spacingUnitClampPattern.firstMatch(in: line, range: nsRange) != nil {
                directViolations.append(
                    "\(fileName):\(lineNumber): clamped layout.spacingUnit (\(trimmed))"
                )
            }
            let lineHits =
                cornerPattern.numberOfMatches(in: line, range: nsRange)
                + spacingPattern.numberOfMatches(in: line, range: nsRange)
                + paddingPattern.numberOfMatches(in: line, range: nsRange)
            if lineHits > 0 {
                countsByFile[fileName, default: 0] += lineHits
            }
        }

        var ratchetViolations: [String] = directViolations
        for (fileName, actualCount) in countsByFile.sorted(by: { $0.key < $1.key }) {
            let ceiling = Self.geometryLiteralCeilings[fileName] ?? 0
            if actualCount > ceiling {
                ratchetViolations.append(
                    "\(fileName): \(actualCount) unexempted geometry literals exceed ratchet ceiling \(ceiling) — use LinkpointSpacingRole / LinkpointCornerRole helpers or add `// linkpoint-theme-opt-out: <reason>`"
                )
            }
        }

        XCTAssertEqual(
            ratchetViolations,
            [],
            "Geometry literal ratchet violations in Linkpoint/*.swift:\n"
                + ratchetViolations.joined(separator: "\n")
        )
    }
}
