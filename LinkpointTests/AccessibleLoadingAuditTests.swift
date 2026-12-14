import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests for pure-Swift determinate progress helpers in
/// `AccessibleControlsDefaults` and static accessibility audit ensuring
/// SwiftUI views outside `Linkpoint/AccessibleControls.swift` do not
/// introduce unapproved raw `ProgressView(` calls (WCAG 2.2 SC 4.1.2,
/// SC 4.1.3).
final class AccessibleLoadingAuditTests: XCTestCase {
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

    // MARK: - Static ProgressView scanner

    private static let excludedFiles: Set<String> = [
        "AccessibleControls.swift",
    ]

    /// Replaces Swift line comments, nested block comments, and string
    /// literals with spaces while preserving line numbers (mirroring
    /// `scripts/check-accessible-controls.sh`).
    static func stripCommentsAndStrings(_ source: String) -> String {
        let chars = Array(source)
        let count = chars.count
        var out: [Character] = []
        out.reserveCapacity(count)

        var index = 0
        var blockDepth = 0
        var inString = false

        while index < count {
            let ch = chars[index]
            let next: Character? = (index + 1 < count) ? chars[index + 1] : nil

            if blockDepth > 0 {
                if ch == "/", next == "*" {
                    blockDepth += 1
                    out.append(" ")
                    out.append(" ")
                    index += 2
                } else if ch == "*", next == "/" {
                    blockDepth -= 1
                    out.append(" ")
                    out.append(" ")
                    index += 2
                } else if ch == "\n" {
                    out.append("\n")
                    index += 1
                } else {
                    out.append(" ")
                    index += 1
                }
                continue
            }

            if inString {
                if ch == "\\", index + 1 < count {
                    out.append(" ")
                    out.append(" ")
                    index += 2
                } else if ch == "\"" {
                    inString = false
                    out.append(" ")
                    index += 1
                } else if ch == "\n" {
                    out.append("\n")
                    index += 1
                } else {
                    out.append(" ")
                    index += 1
                }
                continue
            }

            if ch == "/", next == "/" {
                while index < count, chars[index] != "\n" {
                    out.append(" ")
                    index += 1
                }
                continue
            }

            if ch == "/", next == "*" {
                blockDepth = 1
                out.append(" ")
                out.append(" ")
                index += 2
                continue
            }

            if ch == "\"" {
                inString = true
                out.append(" ")
                index += 1
                continue
            }

            out.append(ch)
            index += 1
        }

        return String(out)
    }

    /// Scans Swift source files outside `Linkpoint/AccessibleControls.swift`
    /// for raw `ProgressView(` calls that are not explicitly approved:
    /// 1. Decorative spinners hidden with `.accessibilityHidden(true)` inside
    ///    a view that announces status via `.linkpointPoliteStatus(` or
    ///    `.linkpointLoadingStatus(`.
    /// 2. Standalone indeterminate spinners attaching `.linkpointLoadingStatus(`.
    /// 3. Determinate `ProgressView(value:` bars with explicit
    ///    `.accessibilityLabel(` and `.accessibilityValue(`.
    static func findUnapprovedProgressViewViolations(
        sources: [(name: String, content: String)]
    ) -> [String] {
        var violations: [String] = []
        guard let progressRegex = try? NSRegularExpression(pattern: #"\bProgressView\s*\("#) else {
            return violations
        }

        for source in sources {
            if excludedFiles.contains(source.name) { continue }

            let cleaned = stripCommentsAndStrings(source.content)
            let cleanLines = cleaned.components(separatedBy: .newlines)
            let rawLines = source.content.components(separatedBy: .newlines)
            let fileHasLiveStatus = cleaned.contains(".linkpointPoliteStatus(")
                || cleaned.contains(".linkpointLoadingStatus(")

            for (index, cleanLine) in cleanLines.enumerated() {
                let nsRange = NSRange(cleanLine.startIndex ..< cleanLine.endIndex, in: cleanLine)
                guard progressRegex.firstMatch(in: cleanLine, range: nsRange) != nil else {
                    continue
                }

                // Collect the ProgressView(...) declaration and its modifier chain.
                var chainLines: [String] = [cleanLine]
                let maxLookahead = min(cleanLines.count - 1, index + 14)
                if index + 1 <= maxLookahead {
                    for cursor in (index + 1) ... maxLookahead {
                        let nextTrimmed = cleanLines[cursor].trimmingCharacters(in: .whitespaces)
                        if nextTrimmed.isEmpty {
                            continue
                        }
                        let continuesChain = nextTrimmed.hasPrefix(".")
                            || nextTrimmed.hasPrefix(")")
                            || nextTrimmed.hasPrefix("?")
                            || nextTrimmed.hasPrefix(":")
                        if !continuesChain {
                            break
                        }
                        chainLines.append(cleanLines[cursor])
                    }
                }

                let chain = chainLines.joined(separator: "\n")
                let isHiddenDecorative = chain.contains(".accessibilityHidden(true)") && fileHasLiveStatus
                let isLoadingStatus = chain.contains(".linkpointLoadingStatus(")
                let isAnnotatedDeterminate = cleanLine.contains("value:")
                    && chain.contains(".accessibilityLabel(")
                    && chain.contains(".accessibilityValue(")

                if !(isHiddenDecorative || isLoadingStatus || isAnnotatedDeterminate) {
                    let snippet = rawLines[index].trimmingCharacters(in: .whitespaces)
                    violations.append("\(source.name):\(index + 1): unapproved raw ProgressView( — \(snippet)")
                }
            }
        }

        return violations
    }

    // MARK: - Pure-Swift helper unit tests

    func testDeterminateProgressFractionAndPercentFormatting() {
        XCTAssertEqual(
            AccessibleControlsDefaults.determinateProgressFraction(value: 0, total: 10),
            0.0,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.determinateProgressFraction(value: 5, total: 10),
            0.5,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.determinateProgressFraction(value: 15, total: 10),
            1.0,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.determinateProgressFraction(value: -3, total: 10),
            0.0,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.determinateProgressFraction(value: 5, total: 0),
            0.0,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.determinateProgressFraction(value: .nan, total: 10),
            0.0,
            accuracy: 1e-6
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.determinateProgressFraction(value: 5, total: .infinity),
            0.0,
            accuracy: 1e-6
        )

        XCTAssertEqual(AccessibleControlsDefaults.determinateProgressPercent(value: 3, total: 4), 75)
        XCTAssertEqual(AccessibleControlsDefaults.formatDeterminateProgressPercent(value: 0, total: 10), "0%")
        XCTAssertEqual(AccessibleControlsDefaults.formatDeterminateProgressPercent(value: 1, total: 3), "33%")
        XCTAssertEqual(AccessibleControlsDefaults.formatDeterminateProgressPercent(value: 2, total: 3), "67%")
        XCTAssertEqual(AccessibleControlsDefaults.formatDeterminateProgressPercent(value: 12, total: 10), "100%")
        XCTAssertEqual(AccessibleControlsDefaults.formatDeterminateProgressPercent(percent: -5), "0%")
        XCTAssertEqual(AccessibleControlsDefaults.formatDeterminateProgressPercent(percent: 42), "42%")
        XCTAssertEqual(AccessibleControlsDefaults.formatDeterminateProgressPercent(percent: 120), "100%")
    }

    func testThrottledProgressAnnouncementEmitsStartMilestonesAndCompletionOnly() {
        var bucket: Int?
        var announcements: [String] = []

        for completed in 0 ... 10 {
            let resolution = AccessibleControlsDefaults.resolveProgressAnnouncement(
                label: "Searching unloaded folders",
                completed: completed,
                total: 10,
                stepPercent: 25,
                valueDescription: "\(completed) of 10 folders",
                lastAnnouncedBucket: bucket
            )
            bucket = resolution.nextBucket
            if let text = resolution.announcement {
                announcements.append(text)
            }
        }

        XCTAssertEqual(
            announcements,
            [
                "Searching unloaded folders, 0 of 10 folders",
                "Searching unloaded folders, 3 of 10 folders",
                "Searching unloaded folders, 5 of 10 folders",
                "Searching unloaded folders, 8 of 10 folders",
                "Searching unloaded folders, 10 of 10 folders",
            ]
        )
        XCTAssertEqual(bucket, 100)

        // Repeating completion does not emit a duplicate announcement.
        let duplicate = AccessibleControlsDefaults.resolveProgressAnnouncement(
            label: "Searching unloaded folders",
            completed: 10,
            total: 10,
            stepPercent: 25,
            valueDescription: "10 of 10 folders",
            lastAnnouncedBucket: bucket
        )
        XCTAssertNil(duplicate.announcement)
        XCTAssertEqual(duplicate.nextBucket, 100)
    }

    func testThrottledProgressAnnouncementHandlesBlankLabelAndZeroTotal() {
        let blank = AccessibleControlsDefaults.resolveProgressAnnouncement(
            label: "   \n ",
            completed: 1,
            total: 5,
            lastAnnouncedBucket: nil
        )
        XCTAssertNil(blank.announcement)
        XCTAssertNil(blank.nextBucket)

        let zeroTotalFirst = AccessibleControlsDefaults.resolveProgressAnnouncement(
            label: "Searching unloaded folders",
            completed: 0,
            total: 0,
            lastAnnouncedBucket: nil
        )
        XCTAssertEqual(zeroTotalFirst.announcement, "Searching unloaded folders")
        XCTAssertEqual(zeroTotalFirst.nextBucket, 0)

        let zeroTotalSecond = AccessibleControlsDefaults.resolveProgressAnnouncement(
            label: "Searching unloaded folders",
            completed: 0,
            total: 0,
            lastAnnouncedBucket: zeroTotalFirst.nextBucket
        )
        XCTAssertNil(zeroTotalSecond.announcement)
        XCTAssertEqual(zeroTotalSecond.nextBucket, 0)

        let defaultPercent = AccessibleControlsDefaults.resolveProgressAnnouncement(
            label: "Syncing",
            value: 0.5,
            total: 1.0,
            lastAnnouncedBucket: 25
        )
        XCTAssertEqual(defaultPercent.announcement, "Syncing, 50%")
        XCTAssertEqual(defaultPercent.nextBucket, 50)
    }

    // MARK: - Shared primitive export & adoption tests

    func testAccessibleControlsExportsLoadingPrimitivesInsideUIKitGuard() throws {
        let content = try readLinkpointFile("AccessibleControls.swift")

        guard let guardRange = content.range(of: "#if canImport(SwiftUI) && canImport(UIKit)") else {
            XCTFail("AccessibleControls.swift must guard SwiftUI+UIKit loading primitives")
            return
        }
        let guardedSection = String(content[guardRange.lowerBound...])

        XCTAssertTrue(
            guardedSection.contains("struct AccessibleLoadingRow: View"),
            "AccessibleControls.swift must export AccessibleLoadingRow inside #if canImport(SwiftUI) && canImport(UIKit)"
        )
        XCTAssertTrue(
            guardedSection.contains("struct AccessibleLoadingStateView: View"),
            "AccessibleControls.swift must export AccessibleLoadingStateView inside #if canImport(SwiftUI) && canImport(UIKit)"
        )
        XCTAssertTrue(
            guardedSection.contains("struct AccessibleDeterminateProgressView: View"),
            "AccessibleControls.swift must export AccessibleDeterminateProgressView inside #if canImport(SwiftUI) && canImport(UIKit)"
        )
        XCTAssertTrue(
            guardedSection.contains("func linkpointLoadingStatus("),
            "AccessibleControls.swift must export .linkpointLoadingStatus(_:) inside #if canImport(SwiftUI) && canImport(UIKit)"
        )
        XCTAssertTrue(
            guardedSection.contains("func linkpointPoliteStatus("),
            "AccessibleControls.swift must export .linkpointPoliteStatus(_:) inside #if canImport(SwiftUI) && canImport(UIKit)"
        )
    }

    func testAllAuditedViewsAdoptAccessibleLoadingPrimitives() throws {
        let inlineRowViews = [
            "SnapshotPreviewSheetView.swift",
            "ShapeStudioSheet.swift",
            "LocalRegionView.swift",
            "ShoppingSheetsViews.swift",
            "EepEditorDrawerView.swift",
            "InventoryAssetPickerSheetView.swift",
        ]
        for fileName in inlineRowViews {
            let content = try readLinkpointFile(fileName)
            XCTAssertTrue(
                content.contains("AccessibleLoadingRow("),
                "\(fileName) must use AccessibleLoadingRow for inline spinner-plus-text rows"
            )
        }

        let centeredStateViews = [
            "GridSearchView.swift",
            "ChatLogHistoryView.swift",
            "InventoryShoppingToolsViews.swift",
        ]
        for fileName in centeredStateViews {
            let content = try readLinkpointFile(fileName)
            XCTAssertTrue(
                content.contains("AccessibleLoadingStateView("),
                "\(fileName) must use AccessibleLoadingStateView for centered titled spinners"
            )
        }

        let voiceShared = try readLinkpointFile("VoiceSharedComponents.swift")
        XCTAssertTrue(
            voiceShared.contains("AccessibleDeterminateProgressView("),
            "VoiceSharedComponents.swift must use AccessibleDeterminateProgressView for the speaking level meter"
        )
        XCTAssertTrue(
            voiceShared.contains("announce: false"),
            "VoiceSharedComponents.swift must disable live announcements on high-frequency audio level updates"
        )

        let inventoryView = try readLinkpointFile("InventoryView.swift")
        XCTAssertTrue(
            inventoryView.contains("AccessibleDeterminateProgressView("),
            "InventoryView.swift must use AccessibleDeterminateProgressView for deep search progress"
        )
        XCTAssertTrue(
            inventoryView.contains("announce: true"),
            "InventoryView.swift must enable throttled milestone announcements for deep search progress"
        )

        let outfitsView = try readLinkpointFile("OutfitsView.swift")
        XCTAssertTrue(
            outfitsView.contains(".linkpointLoadingStatus("),
            "OutfitsView.swift must attach .linkpointLoadingStatus to the toolbar busy spinner"
        )
    }

    func testNoUnapprovedRawProgressViewsInLinkpoint() throws {
        let sources = try allLinkpointSwiftSources()
        XCTAssertFalse(sources.isEmpty, "Expected Swift source files under Linkpoint/")

        let violations = Self.findUnapprovedProgressViewViolations(sources: sources)
        XCTAssertEqual(
            violations,
            [],
            "Found unapproved raw ProgressView( calls outside Linkpoint/AccessibleControls.swift:\n\(violations.joined(separator: "\n"))"
        )
    }

    func testScannerFlagsUnapprovedRawProgressViewsAndAcceptsCompliantPatterns() {
        let bareSpinner = """
        HStack {
            ProgressView()
            Text("Saving…")
        }
        """
        let titledSpinner = """
        VStack {
            ProgressView("Loading…")
        }
        """
        let unlabeledDeterminate = """
        VStack {
            ProgressView(value: 0.5, total: 1.0)
        }
        """
        let labeledWithoutAnnouncement = """
        ToolbarItem {
            ProgressView()
                .accessibilityLabel("Updating outfit")
        }
        """
        let hiddenWithoutLiveRegion = """
        HStack {
            ProgressView()
                .accessibilityHidden(true)
            Text("Working…")
        }
        """
        let compliantDecorative = """
        VStack {
            ProgressView()
                .controlSize(.small)
                .accessibilityHidden(true)
            Button("Cancel") {}
        }
        .linkpointPoliteStatus("Reconnecting")
        """
        let compliantStandalone = """
        ProgressView()
            .linkpointLoadingStatus("Updating outfit")
        """
        let compliantSharedPrimitives = """
        VStack {
            AccessibleLoadingRow("Saving…")
            AccessibleLoadingStateView("Searching…")
            AccessibleDeterminateProgressView(label: "Level", value: 0.5, announce: false)
        }
        """

        for (name, snippet) in [
            ("Bare.swift", bareSpinner),
            ("Titled.swift", titledSpinner),
            ("Determinate.swift", unlabeledDeterminate),
            ("NoLive.swift", labeledWithoutAnnouncement),
            ("HiddenNoLive.swift", hiddenWithoutLiveRegion),
        ] {
            XCTAssertEqual(
                Self.findUnapprovedProgressViewViolations(sources: [(name: name, content: snippet)]).count,
                1,
                "Expected scanner to flag \(name)"
            )
        }

        XCTAssertEqual(
            Self.findUnapprovedProgressViewViolations(sources: [
                (name: "Decorative.swift", content: compliantDecorative),
                (name: "Standalone.swift", content: compliantStandalone),
                (name: "Shared.swift", content: compliantSharedPrimitives),
            ]),
            []
        )
    }
}
