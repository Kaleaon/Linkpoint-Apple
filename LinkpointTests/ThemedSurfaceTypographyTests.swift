// LinkpointTests/ThemedSurfaceTypographyTests.swift
//
// Unit tests and static source-scan guardrails for Linkpoint's shared
// themed surface modifiers and semantic typography system (`UiFontScale.swift`
// and `Theme.swift`).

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
        XCTAssertEqual(LinkpointTextStyle.title.basePointSize, 28)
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
        XCTAssertNil(LinkpointTextStyle.body.defaultWeight)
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

    // MARK: - Static source-scan regression guardrail

    func testViewsContainNoUnexemptedFixedPointFontsOrSystemBackgrounds() throws {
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
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "UiFontScale.swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        let optOutMarker = "linkpoint-theme-opt-out:"
        let fixedFontPattern = try NSRegularExpression(
            pattern: #"\.font\(\s*\.system\s*\(\s*size:"#
        )
        let systemBgPattern = try NSRegularExpression(
            pattern: #"Color\s*\(\s*\.(?:systemBackground|secondarySystemBackground|tertiarySystemBackground)\s*\)|UIColor\.(?:systemBackground|secondarySystemBackground|tertiarySystemBackground)\b"#
        )

        var violations: [String] = []
        for fileURL in swiftFiles {
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            let lines = content.components(separatedBy: .newlines)
            for (index, line) in lines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") || line.contains(optOutMarker) {
                    continue
                }
                let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
                if fixedFontPattern.firstMatch(in: line, range: nsRange) != nil {
                    violations.append("\(fileURL.lastPathComponent):\(index + 1): fixed-point font (\(trimmed))")
                }
                if systemBgPattern.firstMatch(in: line, range: nsRange) != nil {
                    violations.append("\(fileURL.lastPathComponent):\(index + 1): system background (\(trimmed))")
                }
            }
        }

        XCTAssertEqual(
            violations,
            [],
            "Found un-exempted fixed-point fonts or system backgrounds in Linkpoint/*.swift:\n"
                + violations.joined(separator: "\n")
        )
    }
}
