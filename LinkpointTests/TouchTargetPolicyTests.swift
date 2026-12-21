import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Static accessibility policy gate ensuring Linkpoint's interactive SwiftUI
/// controls honour the 44pt iOS touch-target floor (Apple HIG, WCAG 2.2
/// SC 2.5.8 Target Size Minimum and SC 2.5.5 Target Size Enhanced).
final class TouchTargetPolicyTests: XCTestCase {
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

    // MARK: - Policy constants and allowlists

    /// Minimum iOS touch-target floor in points (D90.1 / Apple HIG / WCAG 2.2 SC 2.5.5).
    static let minimumTouchTargetPoints: Double = 44.0

    /// Non-interactive SwiftUI views that legitimately apply `.controlSize(.small)`.
    static let nonInteractiveControlMarkers: [String] = [
        "ProgressView",
    ]

    /// Shared accessible components that already enforce a >= 44pt touch target internally.
    static let inherentlyCompliantControlMarkers: [String] = [
        "AccessibleCopyButton",
        "TimedCopyButton",
    ]

    /// Explicit allowlist for sub-44pt `.frame(minHeight:)` usages that are
    /// decorative elements inside a larger button
    /// (such as `LayoutWireframePreview` in `AppearanceViews.swift`).
    static let sub44MinHeightAllowlist: [String: [String]] = [
        "AppearanceViews.swift": [
            "LayoutWireframePreview",
        ],
    ]

    // MARK: - Scanners

    /// Extracts the numeric literal immediately following `minHeight:` on a single line, if any.
    static func extractMinHeightLiteral(from line: String) -> Double? {
        guard let range = line.range(of: "minHeight:") else {
            return nil
        }
        var cursor = range.upperBound
        while cursor < line.endIndex && line[cursor].isWhitespace {
            cursor = line.index(after: cursor)
        }
        let start = cursor
        var seenDecimal = false
        while cursor < line.endIndex {
            let ch = line[cursor]
            if ch.isNumber {
                cursor = line.index(after: cursor)
            } else if ch == "." && !seenDecimal {
                seenDecimal = true
                cursor = line.index(after: cursor)
            } else {
                break
            }
        }
        guard start < cursor else { return nil }
        return Double(line[start ..< cursor])
    }

    /// Returns true if a single line establishes a >= 44pt touch-target floor.
    private static func lineEstablishesTouchTargetFloor(_ line: String) -> Bool {
        let floorMarkers = [
            ".linkpointTouchTarget(",
            "AccessibleControlsDefaults.minControlRowHeight",
            "minimumTouchTarget",
            "minTouchTarget",
        ]
        if floorMarkers.contains(where: { line.contains($0) }) {
            return true
        }
        if let literal = extractMinHeightLiteral(from: line), literal >= minimumTouchTargetPoints {
            return true
        }
        return false
    }

    /// Returns true if the line begins a new SwiftUI control declaration or sibling container.
    private static func lineStartsControlBoundary(_ trimmed: String) -> Bool {
        trimmed.hasPrefix("Button(")
            || trimmed.hasPrefix("Button {")
            || trimmed.hasPrefix("ShareLink(")
            || trimmed.hasPrefix("Menu(")
            || trimmed.hasPrefix("Menu {")
            || trimmed.hasPrefix("AccessibleCopyButton(")
            || trimmed.hasPrefix("TimedCopyButton(")
            || trimmed.hasPrefix("ProgressView(")
            || trimmed.hasPrefix("ProgressView()")
            || trimmed.hasPrefix("ForEach(")
            || trimmed.hasPrefix("HStack")
            || trimmed.hasPrefix("VStack")
    }

    /// Scans Swift source files for interactive `.controlSize(.small)` controls
    /// that lack a >= 44pt touch-target floor (`.linkpointTouchTarget()`,
    /// `.frame(minHeight: >= 44)`, or an inherently compliant accessible wrapper).
    static func findCompactControlViolations(
        sources: [(name: String, content: String)],
        nonInteractiveMarkers: [String] = nonInteractiveControlMarkers,
        inherentlyCompliantMarkers: [String] = inherentlyCompliantControlMarkers
    ) -> [String] {
        var violations: [String] = []

        for source in sources {
            let lines = source.content.components(separatedBy: .newlines)

            for (index, rawLine) in lines.enumerated() {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") || trimmed.hasPrefix("/*") || trimmed.hasPrefix("*") {
                    continue
                }
                guard trimmed.contains(".controlSize(.small)") else { continue }

                // Check inline floor on the same line.
                if lineEstablishesTouchTargetFloor(rawLine) {
                    continue
                }

                // Check if this `.controlSize(.small)` is attached to a non-interactive
                // view (e.g. ProgressView) or an inherently compliant wrapper
                // (e.g. AccessibleCopyButton), or has a >= 44pt floor inside its label
                // closure — stopping at the owning control boundary so sibling controls
                // cannot mask a missing floor.
                var isNonInteractive = nonInteractiveMarkers.contains(where: { rawLine.contains($0) })
                var hasFloor = false
                if !isNonInteractive {
                    let backLimit = max(0, index - 12)
                    var cursor = index - 1
                    while cursor >= backLimit {
                        let prevTrimmed = lines[cursor].trimmingCharacters(in: .whitespaces)
                        if prevTrimmed.isEmpty || prevTrimmed.hasPrefix("//") {
                            cursor -= 1
                            continue
                        }
                        if prevTrimmed.contains(".controlSize(") {
                            break
                        }
                        if nonInteractiveMarkers.contains(where: { prevTrimmed.contains($0) }) {
                            isNonInteractive = true
                            break
                        }
                        if inherentlyCompliantMarkers.contains(where: { prevTrimmed.contains($0) }) {
                            hasFloor = true
                            break
                        }
                        if lineEstablishesTouchTargetFloor(prevTrimmed) {
                            hasFloor = true
                            break
                        }
                        if lineStartsControlBoundary(prevTrimmed) {
                            break
                        }
                        cursor -= 1
                    }
                }

                if isNonInteractive || hasFloor {
                    continue
                }

                // Walk forward through the modifier chain of this control.
                let forwardLimit = min(lines.count - 1, index + 12)
                var cursor = index + 1
                while cursor <= forwardLimit {
                    let nextTrimmed = lines[cursor].trimmingCharacters(in: .whitespaces)
                    if nextTrimmed.isEmpty || nextTrimmed.hasPrefix("//") {
                        cursor += 1
                        continue
                    }
                    if lineEstablishesTouchTargetFloor(nextTrimmed) {
                        hasFloor = true
                        break
                    }
                    let continuesChain = nextTrimmed.hasPrefix(".")
                        || nextTrimmed.hasPrefix("?")
                        || nextTrimmed.hasPrefix(":")
                        || nextTrimmed.hasPrefix(")")
                        || nextTrimmed.hasPrefix("&&")
                        || nextTrimmed.hasPrefix("||")
                    if !continuesChain {
                        break
                    }
                    cursor += 1
                }

                if !hasFloor {
                    violations.append("\(source.name):\(index + 1): \(trimmed)")
                }
            }
        }

        return violations
    }

    /// Scans Swift source files for `.frame(...minHeight: <N>...)` literals below
    /// 44pt outside the explicit allowlist.
    static func findSub44MinHeightViolations(
        sources: [(name: String, content: String)],
        allowlist: [String: [String]] = sub44MinHeightAllowlist
    ) -> [String] {
        var violations: [String] = []

        for source in sources {
            let lines = source.content.components(separatedBy: .newlines)
            let fileAllowlist = allowlist[source.name] ?? []

            for (index, rawLine) in lines.enumerated() {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") || trimmed.hasPrefix("/*") || trimmed.hasPrefix("*") {
                    continue
                }
                guard let literal = extractMinHeightLiteral(from: trimmed),
                      literal < minimumTouchTargetPoints else {
                    continue
                }

                let startLine = max(0, index - 6)
                let contextWindow = lines[startLine ... index].joined(separator: "\n")
                if fileAllowlist.contains(where: { contextWindow.contains($0) }) {
                    continue
                }

                violations.append("\(source.name):\(index + 1): \(trimmed)")
            }
        }

        return violations
    }

    // MARK: - Tests

    func testAccessibleControlsExportsLinkpointTouchTargetModifier() throws {
        let content = try readLinkpointFile("AccessibleControls.swift")

        guard let swiftUIRange = content.range(of: "#if canImport(SwiftUI)") else {
            XCTFail("AccessibleControls.swift must define #if canImport(SwiftUI) section")
            return
        }
        let swiftUISection = String(content[swiftUIRange.lowerBound...])

        XCTAssertTrue(
            swiftUISection.contains("func linkpointTouchTarget("),
            "AccessibleControls.swift must export View.linkpointTouchTarget(minWidth:minHeight:)"
        )
        XCTAssertTrue(
            swiftUISection.contains("minWidth: CGFloat = AccessibleControlsDefaults.minControlRowHeight"),
            "linkpointTouchTarget must default minWidth to AccessibleControlsDefaults.minControlRowHeight (44pt)"
        )
        XCTAssertTrue(
            swiftUISection.contains("minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight"),
            "linkpointTouchTarget must default minHeight to AccessibleControlsDefaults.minControlRowHeight (44pt)"
        )
        XCTAssertTrue(
            swiftUISection.contains(".contentShape(Rectangle())"),
            "linkpointTouchTarget must attach .contentShape(Rectangle()) so the full 44pt area receives taps"
        )
        XCTAssertEqual(AccessibleControlsDefaults.minControlRowHeight, 44)
    }

    func testNoCompactInteractiveControlOmitsTouchTargetFloor() throws {
        let sources = try allLinkpointSwiftSources()
        XCTAssertFalse(sources.isEmpty, "Expected Swift source files under Linkpoint/")

        let violations = Self.findCompactControlViolations(sources: sources)
        XCTAssertEqual(
            violations,
            [],
            "Found interactive .controlSize(.small) controls without a >= 44pt touch-target floor:\n\(violations.joined(separator: "\n"))"
        )
    }

    func testNoInteractiveControlSpecifiesSub44MinHeight() throws {
        let sources = try allLinkpointSwiftSources()
        XCTAssertFalse(sources.isEmpty, "Expected Swift source files under Linkpoint/")

        let violations = Self.findSub44MinHeightViolations(sources: sources)
        XCTAssertEqual(
            violations,
            [],
            "Found interactive controls with .frame(minHeight:) below 44pt:\n\(violations.joined(separator: "\n"))"
        )
    }

    func testSiblingCompliantControlsPassPolicyWithoutRegressions() throws {
        let voiceShared = try readLinkpointFile("VoiceSharedComponents.swift")
        let assetUpload = try readLinkpointFile("AssetUploadViews.swift")
        let siblingSources = [
            (name: "VoiceSharedComponents.swift", content: voiceShared),
            (name: "AssetUploadViews.swift", content: assetUpload),
        ]

        XCTAssertEqual(Self.findCompactControlViolations(sources: siblingSources), [])
        XCTAssertEqual(Self.findSub44MinHeightViolations(sources: siblingSources), [])
    }

    func testScannerFlagsViolationsAndAcceptsCompliantAndAllowlistedFixtures() {
        let badCompactButton = """
        Button("Preset") {
            applyPreset()
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityIdentifier("preset_button")
        """
        let badCompactAfterCompliantSibling = """
        Button("First") {
            first()
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .linkpointTouchTarget()
        Button("Second") {
            second()
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        """
        let badSub44Button = """
        Button("Manual UUID") {
            toggle()
        }
        .buttonStyle(.plain)
        .frame(minHeight: 36)
        """
        let badSub44Chip = """
        ThemedHudChip(label: "Region", accessibilityId: "chip", onTap: {})
            .frame(maxWidth: .infinity, minHeight: 40)
        """

        let goodTouchTargetButton = """
        Button("Preset") {
            applyPreset()
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .linkpointTouchTarget()
        """
        let goodExplicit44Button = """
        Button("Mute") {
            mute()
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
        """
        let goodProgressView = """
        ProgressView()
            .controlSize(.small)
        """
        let goodAccessibleCopyButton = """
        AccessibleCopyButton(
            title: "Copy UUID",
            subject: "UUID",
            valueToCopy: "00000000-0000-0000-0000-000000000000"
        )
        .controlSize(.small)
        """
        let goodDecorativeFrameInButton = """
        Button(action: onTap) {
            VStack {
                LayoutWireframePreview(chrome: pack.navChrome, selected: selected)
                    .frame(width: 48, height: 32)
                    .accessibilityHidden(true)
                Text(pack.name)
            }
        }
        """

        XCTAssertEqual(
            Self.findCompactControlViolations(
                sources: [(name: "BadCompact.swift", content: badCompactButton)]
            ).count,
            1
        )
        XCTAssertEqual(
            Self.findCompactControlViolations(
                sources: [(name: "BadSibling.swift", content: badCompactAfterCompliantSibling)]
            ).count,
            1
        )
        XCTAssertEqual(
            Self.findSub44MinHeightViolations(
                sources: [(name: "Bad36.swift", content: badSub44Button)],
                allowlist: [:]
            ).count,
            1
        )
        XCTAssertEqual(
            Self.findSub44MinHeightViolations(
                sources: [(name: "Bad40.swift", content: badSub44Chip)],
                allowlist: [:]
            ).count,
            1
        )

        let compliantFixtures = [
            (name: "GoodModifier.swift", content: goodTouchTargetButton),
            (name: "GoodExplicit.swift", content: goodExplicit44Button),
            (name: "GoodProgress.swift", content: goodProgressView),
            (name: "GoodCopyButton.swift", content: goodAccessibleCopyButton),
            (name: "AppearanceViews.swift", content: goodDecorativeFrameInButton),
        ]
        XCTAssertEqual(Self.findCompactControlViolations(sources: compliantFixtures), [])
        XCTAssertEqual(Self.findSub44MinHeightViolations(sources: compliantFixtures), [])
    }

    // Session 1677: Android 1318afbb moved the chip floor into
    // ThemedHudChip itself; iOS chip label must default both
    // axes to the 44pt floor and resolve callers against it.
    func testHudChipLabelEnforcesBothAxisFloor() throws {
        let chrome = try readLinkpointFile("ThemedToolChrome.swift")
        let controls = try readLinkpointFile("AccessibleControls.swift")
        let expectations: [(file: String, source: String, needle: String, expected: Bool)] = [
            ("ThemedToolChrome.swift", chrome, "var minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight", true),
            ("ThemedToolChrome.swift", chrome, "var minWidth: CGFloat = AccessibleControlsDefaults.minControlRowHeight", true),
            ("ThemedToolChrome.swift", chrome, "AccessibleControlsDefaults.resolvedControlMinHeight(minWidth)", true),
            ("ThemedToolChrome.swift", chrome, "var minHeight: CGFloat = 36", false),
            ("AccessibleControls.swift", controls, "minWidth: AccessibleControlsDefaults.minControlRowHeight,", true),
        ]
        for check in expectations {
            XCTAssertEqual(
                check.source.contains(check.needle),
                check.expected,
                "\(check.file) expectation failed for \(check.needle)"
            )
        }
    }
}
