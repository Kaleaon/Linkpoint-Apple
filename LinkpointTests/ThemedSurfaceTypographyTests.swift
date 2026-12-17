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

        let fixedFontPattern = try NSRegularExpression(
            pattern: #"\.font\(\s*\.system\s*\(\s*size:"#
        )
        let systemBgPattern = try NSRegularExpression(
            pattern: #"Color\s*\(\s*\.(?:systemBackground|secondarySystemBackground|tertiarySystemBackground)\s*\)|UIColor\.(?:systemBackground|secondarySystemBackground|tertiarySystemBackground)\b"#
        )

        var violations: [String] = []
        for fileURL in swiftFiles {
            let lines = try sourceLines(at: fileURL)
            for (index, line) in lines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if isCommentLine(trimmed, includeBlockContinuation: false) || hasOptOutMarker(line) {
                    continue
                }
                if matches(fixedFontPattern, in: line) {
                    violations.append("\(fileURL.lastPathComponent):\(index + 1): fixed-point font (\(trimmed))")
                }
                if matches(systemBgPattern, in: line) {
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

    func testViewsContainNoUnexemptedRawUIColors() throws {
        let swiftFiles = try linkpointSwiftFiles()
        let exemptFiles: [String: Bool] = [
            "Theme.swift": true,
            "Palettes.swift": true,
            "AppearanceViews.swift": true,
            "CustomThemeStudioView.swift": true,
        ]
        let rawColorPattern = try NSRegularExpression(
            pattern: #"\bColor\.(?:red|green|orange|black|white)\b"#
        )

        var violations: [String] = []
        for fileURL in swiftFiles where exemptFiles[fileURL.lastPathComponent] != true {
            let lines = try sourceLines(at: fileURL)
            for (index, line) in lines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if isCommentLine(trimmed, includeBlockContinuation: true) || isOptedOut(lines: lines, index: index) {
                    continue
                }
                if matches(rawColorPattern, in: line) {
                    violations.append("\(fileURL.lastPathComponent):\(index + 1): raw UI Color literal (\(trimmed))")
                }
            }
        }

        XCTAssertEqual(
            violations,
            [],
            "Found un-exempted raw UI Color.* literals in Linkpoint/*.swift:\n"
                + violations.joined(separator: "\n")
        )
    }

    func testFormAndListViewsApplyThemedFormSurface() throws {
        let swiftFiles = try linkpointSwiftFiles()
        let formOrListPattern = try NSRegularExpression(
            pattern: #"\b(?:Form|List)\s*[\(\{]"#
        )
        let themedSurfacePattern = try NSRegularExpression(
            pattern: #"linkpointFormSurface\(|scrollContentBackground\(\.hidden\)|linkpoint-theme-opt-out:"#
        )

        var violations: [String] = []
        for fileURL in swiftFiles {
            let content = try readSource(at: fileURL)
            let lines = splitLines(content)
            var hasFormOrList = false
            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if isCommentLine(trimmed, includeBlockContinuation: true) {
                    continue
                }
                if matches(formOrListPattern, in: line) {
                    hasFormOrList = true
                    break
                }
            }
            guard hasFormOrList else { continue }

            if !matches(themedSurfacePattern, in: content) {
                violations.append("\(fileURL.lastPathComponent): Form/List missing .linkpointFormSurface()")
            }
        }

        XCTAssertEqual(
            violations,
            [],
            "Found unthemed Form/List views in Linkpoint/*.swift:\n"
                + violations.joined(separator: "\n")
        )
    }

    func testSheetsUseSharedSheetChromeModifierInsteadOfAdHocNavigationStack() throws {
        let swiftFiles = try linkpointSwiftFiles()
        let navStackPattern = try NSRegularExpression(
            pattern: #"\bNavigationStack\s*[\(\{]"#
        )

        var violations: [String] = []
        for fileURL in swiftFiles where fileURL.lastPathComponent != "SheetChromeModifier.swift" {
            let lines = try sourceLines(at: fileURL)
            for (index, line) in lines.enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if isCommentLine(trimmed, includeBlockContinuation: true) || isOptedOut(lines: lines, index: index) {
                    continue
                }
                if matches(navStackPattern, in: line) {
                    violations.append("\(fileURL.lastPathComponent):\(index + 1): ad-hoc NavigationStack (\(trimmed))")
                }
            }
        }

        XCTAssertEqual(
            violations,
            [],
            "Found un-exempted ad-hoc NavigationStack sheets in Linkpoint/*.swift:\n"
                + violations.joined(separator: "\n")
        )
    }

    func testSheetChromeModifierAppliesThemeEnvironmentAndScreenSurface() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL.deletingLastPathComponent().deletingLastPathComponent()
        let modifierURL = repoRoot
            .appendingPathComponent("Linkpoint", isDirectory: true)
            .appendingPathComponent("SheetChromeModifier.swift")

        guard FileManager.default.fileExists(atPath: modifierURL.path) else {
            return
        }

        let content = try readSource(at: modifierURL)
        let themeEnvPattern = try NSRegularExpression(
            pattern: #"@Environment\(\\\.linkpointTheme\)"#
        )
        let screenSurfacePattern = try NSRegularExpression(
            pattern: #"linkpointScreenSurface\(\)"#
        )
        XCTAssertTrue(
            matches(themeEnvPattern, in: content),
            "SheetChromeModifier must read @Environment(\\.linkpointTheme)"
        )
        XCTAssertTrue(
            matches(screenSurfacePattern, in: content),
            "SheetChromeModifier must apply linkpointScreenSurface()"
        )
    }

    // MARK: - Helpers

    private func linkpointSwiftFiles() throws -> [URL] {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL.deletingLastPathComponent().deletingLastPathComponent()
        let linkpointDir = repoRoot.appendingPathComponent("Linkpoint", isDirectory: true)

        guard FileManager.default.fileExists(atPath: linkpointDir.path) else {
            return []
        }

        return try FileManager.default.contentsOfDirectory(
            at: linkpointDir,
            includingPropertiesForKeys: nil
        )
        .filter { $0.pathExtension == "swift" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func readSource(at fileURL: URL) throws -> String {
        try String(contentsOf: fileURL, encoding: .utf8)
    }

    private func splitLines(_ content: String) -> [String] {
        content.components(separatedBy: .newlines)
    }

    private func sourceLines(at fileURL: URL) throws -> [String] {
        try splitLines(readSource(at: fileURL))
    }

    private func matches(_ pattern: NSRegularExpression, in text: String) -> Bool {
        let nsRange = NSRange(text.startIndex ..< text.endIndex, in: text)
        return pattern.firstMatch(in: text, range: nsRange) != nil
    }

    private func isCommentLine(_ trimmed: String, includeBlockContinuation: Bool) -> Bool {
        if trimmed.hasPrefix("//") {
            return true
        }
        return includeBlockContinuation && trimmed.first == "*"
    }

    private func hasOptOutMarker(_ line: String) -> Bool {
        line.contains("linkpoint-theme-opt-out:")
    }

    private func isOptedOut(lines: [String], index: Int) -> Bool {
        if hasOptOutMarker(lines[index]) {
            return true
        }
        if index > 0, hasOptOutMarker(lines[index - 1]) {
            return true
        }
        return false
    }
}
