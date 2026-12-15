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
    /// that legitimately use `.font(.headline)` or `Text(theme.header(` without
    /// introducing a visual section or panel (WCAG 2.2 SC 2.4.6 G130).
    private static let nonHeadingAllowlist: [String: [String]] = [
        "DesignPackShells.swift": [
            "Text(theme.header(status.shortLabel))",
            "Text(theme.header(tab.localizedLabel(in: locale)))",
            "Text(theme.header(context.subtitle))",
        ],
        "DirectorViews.swift": [
            "Text(\"K\\(track.keyframes.firstIndex",
        ],
        "GamepadMappingView.swift": [
            "Text(spec?.shortGlyph ?? button.displayLabel)",
        ],
        "LindenPaymentModal.swift": [
            "Text(recipientName)",
            "Text(bridge.lindenBalance.map",
            "Text(signedAmount)",
        ],
        "MoreHubStyle.swift": [
            "Text(MoreHubStyle.residentTitle(",
            "Text(theme.header(tile.localizedShortTitle(in: locale)))",
        ],
        "ShoppingSheetsViews.swift": [
            "Text(ObjectBuySheetLogic.priceFormatted(",
        ],
        "TeleportProgressView.swift": [
            "Text(session.phase.displayName)",
        ],
        "WorldMapView.swift": [
            "Text(place.name)",
            "Text(event.name)",
            "Text(group.name)",
        ],
    ]

    /// Files that define the shared primitives or already attach `.isHeader`
    /// on a parent container rather than the inner `Text`.
    private static let excludedFiles: Set<String> = [
        "AccessibleControls.swift",
        "Theme.swift",
        "ThemedToolChrome.swift",
    ]

    /// Scans Swift source files for `.font(.headline)` or `Text(theme.header(`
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
                if trimmed.hasPrefix("//") || trimmed.hasPrefix("/*") || trimmed.hasPrefix("*") {
                    continue
                }

                let isHeadlineFont = trimmed.contains(".font(.headline)")
                let isThemeHeaderText = trimmed.contains("Text(theme.header(")
                guard isHeadlineFont || isThemeHeaderText else { continue }

                // Inspect the owning Text(...) declaration and its modifier chain.
                let startLine = max(0, index - 2)
                let endLine = min(lines.count - 1, index + 10)

                // Check if the owning Text(...) is in the explicit non-heading allowlist.
                let precedingWindow = lines[startLine ... index].joined(separator: "\n")
                if fileAllowlist.contains(where: { precedingWindow.contains($0) }) {
                    continue
                }

                // Walk forward through the modifier chain of this Text element.
                var hasHeadingPrimitive = false
                if rawLine.contains(".linkpointHeading(")
                    || rawLine.contains("AccessibleSectionHeader(")
                    || rawLine.contains(".accessibilityAddTraits(.isHeader)") {
                    hasHeadingPrimitive = true
                } else {
                    var cursor = index + 1
                    while cursor <= endLine {
                        let nextTrimmed = lines[cursor].trimmingCharacters(in: .whitespaces)
                        if nextTrimmed.isEmpty || nextTrimmed.hasPrefix("//") {
                            cursor += 1
                            continue
                        }
                        if nextTrimmed.contains(".linkpointHeading(")
                            || nextTrimmed.contains(".accessibilityAddTraits(.isHeader)") {
                            hasHeadingPrimitive = true
                            break
                        }
                        // Stop when the modifier chain ends (a sibling view or closing brace starts).
                        let continuesChain = nextTrimmed.hasPrefix(".")
                            || nextTrimmed.hasPrefix("?")
                            || nextTrimmed.hasPrefix(":")
                            || nextTrimmed.hasPrefix(")")
                            || nextTrimmed.hasPrefix("&&")
                            || nextTrimmed.hasPrefix("||")
                            || nextTrimmed.contains("theme.scheme.")
                            || nextTrimmed.contains("MoreHubStyle.")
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

        guard let guardRange = content.range(of: "#if canImport(SwiftUI) && canImport(UIKit)") else {
            XCTFail("AccessibleControls.swift must guard SwiftUI+UIKit primitives")
            return
        }
        let guardedSection = String(content[guardRange.lowerBound...])

        XCTAssertTrue(
            guardedSection.contains("func linkpointHeading(_ level: AccessibilityHeadingLevel = .h2)"),
            "AccessibleControls.swift must export .linkpointHeading(_:) inside #if canImport(SwiftUI) && canImport(UIKit)"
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
            "AccessibleControls.swift must export AccessibleSectionHeader inside #if canImport(SwiftUI) && canImport(UIKit)"
        )
        XCTAssertTrue(
            guardedSection.contains("func linkpointLandmarkRegion("),
            "AccessibleControls.swift must export .linkpointLandmarkRegion(_:sortPriority:) inside #if canImport(SwiftUI) && canImport(UIKit)"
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
                sources: [
                    (name: "GoodMod.swift", content: goodModifierSnippet),
                    (name: "GoodComp.swift", content: goodComponentSnippet),
                ],
                allowlist: [:]
            ),
            []
        )
    }
}
