import SwiftUI
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests for `LinkpointTextStyle` semantic font scaling math,
/// no-compounding invariants, and static lint checks against raw
/// `.font(` or fixed `.system(size:` regressions in `Linkpoint/`.
final class UiFontScaleTests: XCTestCase {
    /// Every `LinkpointTextStyle` must scale to exact 1.0x, 1.25x,
    /// and 1.50x values derived directly from Apple's HIG base sizes.
    func testSemanticTextStyleScalingMath() {
        let expected: [(LinkpointTextStyle, CGFloat, CGFloat, CGFloat)] = [
            (.largeTitle, 34.0, 42.5, 51.0),
            (.title2, 22.0, 27.5, 33.0),
            (.title3, 20.0, 25.0, 30.0),
            (.headline, 17.0, 21.25, 25.5),
            (.body, 17.0, 21.25, 25.5),
            (.callout, 16.0, 20.0, 24.0),
            (.subheadline, 15.0, 18.75, 22.5),
            (.footnote, 13.0, 16.25, 19.5),
            (.caption, 12.0, 15.0, 18.0),
            (.caption2, 11.0, 13.75, 16.5),
        ]

        XCTAssertEqual(
            expected.count,
            LinkpointTextStyle.allCases.count,
            "Every LinkpointTextStyle case must be pinned in scaling math tests"
        )

        for (style, systemPt, largePt, extraLargePt) in expected {
            XCTAssertEqual(
                style.basePointSize, systemPt, accuracy: 0.0001,
                "\(style.rawValue) basePointSize mismatch"
            )
            XCTAssertEqual(
                UiFontScale.scaledSize(for: style, scale: .system),
                systemPt,
                accuracy: 0.0001,
                "\(style.rawValue) at 1.0x mismatch"
            )
            XCTAssertEqual(
                UiFontScale.scaledSize(for: style, scale: .large),
                largePt,
                accuracy: 0.0001,
                "\(style.rawValue) at 1.25x mismatch"
            )
            XCTAssertEqual(
                UiFontScale.scaledSize(for: style, scale: .extraLarge),
                extraLargePt,
                accuracy: 0.0001,
                "\(style.rawValue) at 1.50x mismatch"
            )
        }
    }

    /// `.headline` must preserve semibold weight while all other
    /// semantic styles default to regular weight.
    func testHeadlinePreservesSemiboldWeight() {
        for style in LinkpointTextStyle.allCases {
            if style == .headline {
                XCTAssertEqual(style.defaultWeight, .semibold)
            } else {
                XCTAssertEqual(style.defaultWeight, .regular)
            }
        }
    }

    /// Repeatedly switching scales between System, Large, and Extra Large
    /// must never compound and must restore exact baseline sizes at 1.0x.
    func testNoCompoundingAcrossRepeatedScaleSwitches() {
        let sequence: [AccessibilityTextScale] = [
            .system, .large, .extraLarge, .system, .extraLarge, .large, .system,
        ]
        for style in LinkpointTextStyle.allCases {
            var lastSize: CGFloat = 0
            for scale in sequence {
                lastSize = UiFontScale.scaledSize(for: style, scale: scale)
                XCTAssertEqual(
                    lastSize,
                    style.basePointSize * scale.multiplier,
                    accuracy: 0.0001
                )
            }
            XCTAssertEqual(lastSize, style.basePointSize, accuracy: 0.0001)
        }
    }

    /// Constructing SwiftUI `Font` values for every semantic style,
    /// monospaced design, monospaced digits, and numeric basePt must succeed.
    func testFontBuildersSupportDesignAndMonospacedDigit() {
        for style in LinkpointTextStyle.allCases {
            for scale in AccessibilityTextScale.allCases {
                let standard = UiFontScale.font(style: style, scale: scale.multiplier)
                let mono = UiFontScale.font(
                    style: style,
                    scale: scale.multiplier,
                    design: .monospaced
                )
                let monoDigit = UiFontScale.font(
                    style: style,
                    scale: scale.multiplier,
                    monospacedDigit: true
                )
                XCTAssertNotNil(standard)
                XCTAssertNotNil(mono)
                XCTAssertNotNil(monoDigit)
            }
        }
        let numeric = UiFontScale.font(basePt: 15, scale: 1.25)
        let custom = UiFontScale.font(
            basePt: 14,
            scale: 1.50,
            weight: .semibold,
            design: .rounded,
            monospacedDigit: true
        )
        XCTAssertNotNil(numeric)
        XCTAssertNotNil(custom)
    }

    /// Synthetic positive and negative unit tests for `UiFontScalePolicy`.
    func testRawFontStaticLintScanner() {
        let cleanSources: [(name: String, content: String)] = [
            (
                name: "CleanView.swift",
                content: """
                Text("Hello")
                    .linkpointFont(.body)
                Text("Code")
                    .linkpointFont(.caption, design: .monospaced)
                Text("123")
                    .linkpointFont(.body, monospacedDigit: true)
                // .font(.footnote) in a comment is allowed
                /* .font(.system(size: 10)) in a block comment is allowed */
                """
            ),
            (
                name: "UiFontScale.swift",
                content: "content.font(UiFontScale.font(basePt: 12, scale: 1.0))\n"
            ),
            (
                name: "MapRadarLogoAccessibility.swift",
                content: """
                Text("LINKPOINT")
                    .font(.system(size: titleSize, weight: .heavy))
                Text("VIEWER")
                    .font(.system(size: subtitleSize, weight: .medium))
                """
            ),
        ]
        XCTAssertEqual(UiFontScalePolicy.rawFontViolations(sources: cleanSources), [])

        let dirtySources: [(name: String, content: String)] = [
            (
                name: "BadView.swift",
                content: """
                Text("Scaled")
                    .linkpointFont(.body)
                Text("Unscaled")
                    .font(.footnote)
                Text("Fixed")
                    .font(.system(size: 12, design: .monospaced))
                """
            ),
        ]
        XCTAssertEqual(
            UiFontScalePolicy.rawFontViolations(sources: dirtySources),
            ["BadView.swift:4", "BadView.swift:6"]
        )
    }

    /// Live repository lint check: zero SwiftUI files in `Linkpoint/`
    /// may contain raw `.font(` or fixed `.system(size:` calls outside
    /// `UiFontScale.swift` and the WCAG 1.4.4-exempt brand wordmark.
    func testNoRawFontRegressionsInLinkpointSources() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent() // LinkpointTests
            .deletingLastPathComponent() // repo root
        let linkpointDir = repoRoot.appendingPathComponent("Linkpoint", isDirectory: true)

        guard FileManager.default.fileExists(atPath: linkpointDir.path) else {
            throw XCTSkip("Linkpoint source directory not accessible at \(linkpointDir.path)")
        }

        let entries = try FileManager.default.contentsOfDirectory(
            at: linkpointDir,
            includingPropertiesForKeys: nil
        )
        let swiftFiles = entries
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        XCTAssertGreaterThanOrEqual(
            swiftFiles.count,
            40,
            "Expected to scan all Linkpoint Swift source files"
        )

        var sources: [(name: String, content: String)] = []
        for fileURL in swiftFiles {
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            sources.append((name: fileURL.lastPathComponent, content: content))
        }

        let violations = UiFontScalePolicy.rawFontViolations(sources: sources)
        XCTAssertEqual(
            violations,
            [],
            "Found raw .font( or fixed .system(size: regressions: \(violations.joined(separator: ", "))"
        )
    }
}
