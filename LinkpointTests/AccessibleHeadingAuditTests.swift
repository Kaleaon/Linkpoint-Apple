import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Static accessibility audit ensuring Linkpoint's custom SwiftUI screens
/// expose semantic heading traits (`.linkpointHeading` / `AccessibleSectionHeader`)
/// and container landmarks (`.linkpointLandmarkRegion`) per WCAG 2.2 SC 1.3.1,
/// 2.4.6, and 4.1.2.
final class AccessibleHeadingAuditTests: XCTestCase {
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

    /// Non-heading inline values, button labels, status badges, and tab labels
    /// that legitimately use `.linkpointFont(.headline)`, `.linkpointFont(.title3)`,
    /// `.font(.headline)`, or `Text(theme.header(` without introducing a visual
    /// section or panel (WCAG 2.2 SC 2.4.6 G130, Failure F43).
    private static let nonHeadingAllowlist: [String: [String]] = [
        "CalendarEventComposerView.swift": [
            "Text(reminder.effectiveTitle)",
        ],
        "DesignPackShells.swift": [
            "Text(theme.header(status.shortLabel))",
            "Text(theme.header(tab.localizedLabel(in: locale)))",
            "Text(theme.header(context.subtitle))",
        ],
        "DirectorViews.swift": [
            "AppLocalization.string(\"director.keyframe_index\"",
        ],
        "DockedPanelHostViews.swift": [
            "L10n.Shell.Docked.poserPublishLiveButton",
            "L10n.Shell.Docked.poserPublishConfirmButton",
        ],
        "DockedSessionWindow.swift": [
            "Text(title)",
        ],
        "GamepadMappingView.swift": [
            "Text(spec?.shortGlyph ?? button.displayLabel)",
        ],
        "GridSearchView.swift": [
            "Text(place.name)",
            "Text(person.displayName)",
            "Text(event.name)",
            "Text(group.name)",
            "Text(classified.name)",
            "Text(land.name)",
        ],
        "GroupInfoHubView.swift": [
            "Text(role.name)",
        ],
        "InventoryLinkManagerSheetView.swift": [
            "Text(source.displayName)",
            "Text(replacement.name)",
        ],
        "LindenPaymentModal.swift": [
            "Text(recipientName)",
            "commerceInventoryStore.lindenBalance.map",
            "LindenPaymentModalDefaults.balancePillLabel(",
            "Text(signedAmount)",
        ],
        "LindenSpendGuardrailsSettingsView.swift": [
            "ObjectBuySheetLogic.formatLinden(todayOutflowLinden)",
            "ObjectBuySheetLogic.formatLinden(remaining)",
        ],
        "LinkpointApp.swift": [
            "Text(item.title)",
        ],
        "MessagesView.swift": [
            "Text(displayPartnerName)",
        ],
        "MoreHubStyle.swift": [
            "Text(MoreHubStyle.residentTitle(",
            "Text(theme.header(tile.localizedShortTitle(in: locale)))",
        ],
        "NotificationPresentationViews.swift": [
            "Text(L10n.Shell.RegionRestart.teleportLandmark.key)",
            "Text(L10n.Shell.RegionRestart.teleportHome.key)",
            "Text(LocalizedStringKey(\"common.ok\"))",
        ],
        "ParcelInfoView.swift": [
            "Text(confirmButtonLabel)",
            "Text(L10n.Parcel.sellLandReviewButton.key)",
            "Text(\"L$ \\(salePrice)\")",
            "Text(buttonLabel)",
            "Text(LandCommerceCopy.deedToGroupTitle)",
        ],
        "ResidentProfileSheet.swift": [
            "Text(fallbackInitials)",
        ],
        "RlvaAuditSheetView.swift": [
            "L10n.Shell.Common.enabled.localized(in: locale)",
        ],
        "RoutinesAndRulesView.swift": [
            "Text(routine.name)",
            "Text(rule.name)",
        ],
        "ShoppingSheetsViews.swift": [
            "Text(ObjectBuySheetLogic.priceFormatted(",
        ],
        "TeleportProgressView.swift": [
            "Text(session.phase.displayName)",
            "Text(sheet.targetText)",
        ],
        "VoiceMixerView.swift": [
            "Text(incoming.label)",
            "voiceStore.voiceChannelLabel",
        ],
        "WorldMapView.swift": [
            "Text(destination.name)",
            "Text(entry.regionName)",
        ],
    ]

    /// Files that define the shared primitives or already attach `.isHeader`
    /// on a parent container rather than the inner `Text`.
    private static let excludedFiles: Set<String> = [
        "AccessibleControls.swift",
        "Theme.swift",
        "ThemedToolChrome.swift",
    ]

    private static let headingStylePatterns = [
        ".linkpointFont(.headline",
        ".linkpointFont(.title3",
        ".font(.headline)",
        "Text(theme.header(",
    ]

    private static let commentPrefixes = ["//", "/*", "*"]

    private static let headingPrimitivePatterns = [
        ".linkpointHeading(",
        "AccessibleSectionHeader(",
        ".accessibilityAddTraits(.isHeader)",
    ]

    private static let chainContinuationPrefixes = [".", "?", ":", ")", "&&", "||"]

    private static let chainContinuationTokens = ["theme.scheme.", "MoreHubStyle."]

    /// Scans Swift source files for `.linkpointFont(.headline`,
    /// `.linkpointFont(.title3`, `.font(.headline)`, or `Text(theme.header(`
    /// usages that do not attach `.linkpointHeading(`, `AccessibleSectionHeader(`,
    /// or `.accessibilityAddTraits(.isHeader)`.
    static func findUnannotatedHeadingViolations(
        sources: [(name: String, content: String)],
        allowlist: [String: [String]] = nonHeadingAllowlist
    ) -> [String] {
        var violations: [String] = []

        for source in sources {
            if excludedFiles.contains(source.name) { continue }
            let lines = source.content.components(separatedBy: .newlines)
            let fileAllowlist = allowlist[source.name] ?? []

            for (index, rawLine) in lines.enumerated() {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if commentPrefixes.contains(where: { trimmed.hasPrefix($0) }) {
                    continue
                }

                guard headingStylePatterns.contains(where: { trimmed.contains($0) }) else {
                    continue
                }

                // Walk backward through preceding modifiers on the same view to locate
                // the owning declaration (skipping SF Symbol Image(systemName:) sizing
                // and recognizing heading traits placed before .linkpointFont).
                var hasPrecedingHeadingPrimitive = false
                var ownerLine = trimmed
                if trimmed.hasPrefix(".") {
                    var backCursor = index - 1
                    while backCursor >= 0 {
                        let prevTrimmed = lines[backCursor].trimmingCharacters(in: .whitespaces)
                        if prevTrimmed.isEmpty || prevTrimmed.hasPrefix("//") {
                            backCursor -= 1
                            continue
                        }
                        if prevTrimmed.hasPrefix(".") {
                            if headingPrimitivePatterns.contains(where: { prevTrimmed.contains($0) }) {
                                hasPrecedingHeadingPrimitive = true
                            }
                            backCursor -= 1
                            continue
                        }
                        ownerLine = prevTrimmed
                        break
                    }
                }
                if ownerLine.contains("Image(systemName:") {
                    continue
                }

                // Inspect the owning Text(...) declaration and its modifier chain.
                let startLine = max(0, index - 6)
                let endLine = min(lines.count - 1, index + 10)

                // Check if the owning Text(...) is in the explicit non-heading allowlist.
                let precedingWindow = lines[startLine ... index].joined(separator: "\n")
                if fileAllowlist.contains(where: { precedingWindow.contains($0) }) {
                    continue
                }

                // Walk forward through the modifier chain of this Text element.
                var hasHeadingPrimitive = hasPrecedingHeadingPrimitive
                    || headingPrimitivePatterns.contains(where: { rawLine.contains($0) })
                if !hasHeadingPrimitive {
                    var cursor = index + 1
                    while cursor <= endLine {
                        let nextTrimmed = lines[cursor].trimmingCharacters(in: .whitespaces)
                        if nextTrimmed.isEmpty || nextTrimmed.hasPrefix("//") {
                            cursor += 1
                            continue
                        }
                        if headingPrimitivePatterns.contains(where: { nextTrimmed.contains($0) }) {
                            hasHeadingPrimitive = true
                            break
                        }
                        // Stop when the modifier chain ends (a sibling view or closing brace starts).
                        let continuesChain = chainContinuationPrefixes.contains(where: { nextTrimmed.hasPrefix($0) })
                            || chainContinuationTokens.contains(where: { nextTrimmed.contains($0) })
                        if !continuesChain {
                            break
                        }
                        cursor += 1
                    }
                }

                if !hasHeadingPrimitive {
                    violations.append("\(source.name):\(index + 1): \(trimmed)")
                }
            }
        }

        return violations
    }

    // MARK: - Tests

    func testAccessibleControlsExportsHeadingAndLandmarkPrimitives() throws {
        let content = try readLinkpointFile("AccessibleControls.swift")

        guard let guardRange = content.range(of: "#if canImport(SwiftUI)") else {
            XCTFail("AccessibleControls.swift must guard SwiftUI primitives")
            return
        }
        let guardedSection = String(content[guardRange.lowerBound...])

        XCTAssertTrue(
            guardedSection.contains("func linkpointHeading(_ level: AccessibilityHeadingLevel = .h2)"),
            "AccessibleControls.swift must export .linkpointHeading(_:) inside #if canImport(SwiftUI)"
        )
        XCTAssertTrue(
            guardedSection.contains(".accessibilityAddTraits(.isHeader)"),
            ".linkpointHeading must apply .accessibilityAddTraits(.isHeader)"
        )
        XCTAssertTrue(
            guardedSection.contains(".accessibilityHeading(level)"),
            ".linkpointHeading must apply .accessibilityHeading(level)"
        )
        XCTAssertTrue(
            guardedSection.contains("struct AccessibleSectionHeader: View"),
            "AccessibleControls.swift must export AccessibleSectionHeader inside #if canImport(SwiftUI)"
        )
        XCTAssertTrue(
            guardedSection.contains("func linkpointLandmarkRegion("),
            "AccessibleControls.swift must export .linkpointLandmarkRegion(_:sortPriority:) inside #if canImport(SwiftUI)"
        )
        XCTAssertTrue(
            guardedSection.contains(".accessibilityElement(children: .contain)"),
            ".linkpointLandmarkRegion must apply .accessibilityElement(children: .contain)"
        )
        XCTAssertTrue(
            guardedSection.contains(".accessibilitySortPriority(sortPriority)"),
            ".linkpointLandmarkRegion must apply .accessibilitySortPriority(sortPriority)"
        )
    }

    func testDockedSessionWindowAssignsLandmarkRegions() throws {
        let content = try readLinkpointFile("DockedSessionWindow.swift")
        let occurrences = content.components(separatedBy: ".linkpointLandmarkRegion(").count - 1
        XCTAssertGreaterThanOrEqual(
            occurrences,
            5,
            "DockedSessionWindow.swift must assign .linkpointLandmarkRegion to world view, header toolbar, docked panels, chat dock, and minimap corner"
        )
        XCTAssertTrue(content.contains("sortPriority: 5"))
        XCTAssertTrue(content.contains("sortPriority: 4"))
        XCTAssertTrue(content.contains("sortPriority: 3"))
        XCTAssertTrue(content.contains("sortPriority: 2"))
        XCTAssertTrue(content.contains("sortPriority: 1"))
    }

    func testAllAuditedViewsUseSharedHeadingPrimitives() throws {
        let requiredFiles = [
            "AppearanceViews.swift",
            "LoginView.swift",
            "LindenPaymentModal.swift",
            "AssetUploadViews.swift",
            "MinimapView.swift",
            "GroupChatView.swift",
            "InventoryView.swift",
            "LodDebugOverlay.swift",
            "DirectorViews.swift",
            "CameraView.swift",
            "TeleportProgressView.swift",
            "AssetStreamingView.swift",
            "CrashReportPopup.swift",
            "OutfitLookbookSheetView.swift",
            "RoutinesAndRulesView.swift",
            "EventKitCalendarCoordinator.swift",
            "SnapshotPreviewSheetView.swift",
            "WorldViewportHostView.swift",
            "DesignPackShells.swift",
        ]

        for fileName in requiredFiles {
            let content = try readLinkpointFile(fileName)
            let usesPrimitive = content.contains(".linkpointHeading(")
                || content.contains("AccessibleSectionHeader(")
            XCTAssertTrue(
                usesPrimitive,
                "\(fileName) must use .linkpointHeading(_:) or AccessibleSectionHeader"
            )
        }
    }

    func testNoUnannotatedHeadlineOrThemeHeaderUsagesInLinkpoint() throws {
        let sources = try allLinkpointSwiftSources()
        XCTAssertFalse(sources.isEmpty, "Expected Swift source files under Linkpoint/")

        let violations = Self.findUnannotatedHeadingViolations(sources: sources)
        XCTAssertEqual(
            violations,
            [],
            "Found custom section headers without .linkpointHeading or AccessibleSectionHeader:\n\(violations.joined(separator: "\n"))"
        )
    }

    func testScannerFlagsMissingHeadingPrimitiveAndAcceptsAnnotatedHeaders() {
        let badSnippet = """
        VStack {
            Text("Section Title")
                .font(.headline)
            Text("Body copy")
        }
        """
        let badThemeSnippet = """
        VStack {
            Text(theme.header("Settings"))
                .font(.subheadline)
            Divider()
        }
        """
        let goodModifierSnippet = """
        VStack {
            Text("Section Title")
                .font(.headline)
                .foregroundStyle(.primary)
                .linkpointHeading(.h2)
        }
        """
        let badLinkpointHeadlineSnippet = """
        VStack {
            Text("Empty State")
                .linkpointFont(.headline)
            Text("Body copy")
        }
        """
        let badLinkpointTitle3Snippet = """
        VStack {
            Label("Sheet Title", systemImage: "tshirt.fill")
                .linkpointFont(.title3, weight: .semibold)
            Divider()
        }
        """
        let goodLinkpointHeadlineSnippet = """
        VStack {
            Text("Empty State")
                .linkpointFont(.headline)
                .linkpointHeading(.h2)
        }
        """
        let goodLinkpointTitle3Snippet = """
        VStack {
            Label("Sheet Title", systemImage: "tshirt.fill")
                .linkpointFont(.title3, weight: .semibold)
                .linkpointHeading(.h1)
        }
        """
        let iconSnippet = """
        VStack {
            Image(systemName: "star.fill")
                .linkpointFont(.title3)
            Image(systemName: "exclamationmark.triangle.fill")
                .linkpointFont(.headline)
        }
        """
        let goodComponentSnippet = """
        VStack {
            AccessibleSectionHeader("Section Title", useThemeHeaderCasing: true)
        }
        """

        XCTAssertEqual(
            Self.findUnannotatedHeadingViolations(
                sources: [(name: "Bad.swift", content: badSnippet)],
                allowlist: [:]
            ).count,
            1
        )
        XCTAssertEqual(
            Self.findUnannotatedHeadingViolations(
                sources: [(name: "BadTheme.swift", content: badThemeSnippet)],
                allowlist: [:]
            ).count,
            1
        )
        XCTAssertEqual(
            Self.findUnannotatedHeadingViolations(
                sources: [(name: "BadLinkpointHeadline.swift", content: badLinkpointHeadlineSnippet)],
                allowlist: [:]
            ).count,
            1
        )
        XCTAssertEqual(
            Self.findUnannotatedHeadingViolations(
                sources: [(name: "BadLinkpointTitle3.swift", content: badLinkpointTitle3Snippet)],
                allowlist: [:]
            ).count,
            1
        )
        XCTAssertEqual(
            Self.findUnannotatedHeadingViolations(
                sources: [
                    (name: "GoodMod.swift", content: goodModifierSnippet),
                    (name: "GoodLinkpointHeadline.swift", content: goodLinkpointHeadlineSnippet),
                    (name: "GoodLinkpointTitle3.swift", content: goodLinkpointTitle3Snippet),
                    (name: "GoodIcon.swift", content: iconSnippet),
                    (name: "GoodComp.swift", content: goodComponentSnippet),
                ],
                allowlist: [:]
            ),
            []
        )
    }
}
