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

    /// Both `UiFontScale.font` overloads must accept an explicit
    /// `DynamicTypeSize` across every system category as well as `nil`.
    func testFontBuildersAcceptDynamicTypeSize() {
        for category in DynamicTypeSize.allCases {
            let semantic = UiFontScale.font(
                style: .body,
                scale: 1.0,
                dynamicTypeSize: category
            )
            let numeric = UiFontScale.font(
                basePt: 17.0,
                scale: 1.0,
                dynamicTypeSize: category
            )
            XCTAssertNotNil(semantic)
            XCTAssertNotNil(numeric)
        }
        XCTAssertNotNil(UiFontScale.font(style: .body, scale: 1.0, dynamicTypeSize: nil))
        XCTAssertNotNil(UiFontScale.font(basePt: 17.0, scale: 1.0, dynamicTypeSize: nil))
    }

    #if canImport(UIKit)
        /// Trait-based `UIFontMetrics` scaling must increase monotonically
        /// across `DynamicTypeSize` categories and scale body text to at
        /// least 200% at accessibility sizes (WCAG 2.2 SC 1.4.4).
        func testDynamicTypeMonotonicScalingAndWCAG200Percent() {
            let categories = DynamicTypeSize.allCases
            XCTAssertGreaterThanOrEqual(categories.count, 12)

            // Semantic `.body` style (17pt baseline at `.large`):
            var previousBodySize: CGFloat = 0
            for category in categories {
                let pointSize = UiFontScale.scaledUIFont(
                    style: .body,
                    scale: 1.0,
                    dynamicTypeSize: category
                ).pointSize
                XCTAssertGreaterThan(
                    pointSize,
                    previousBodySize,
                    "Body font must increase monotonically at \(category)"
                )
                previousBodySize = pointSize
            }

            let bodyLarge = UiFontScale.scaledUIFont(
                style: .body,
                scale: 1.0,
                dynamicTypeSize: .large
            ).pointSize
            let bodyAX3 = UiFontScale.scaledUIFont(
                style: .body,
                scale: 1.0,
                dynamicTypeSize: .accessibility3
            ).pointSize
            let bodyAX5 = UiFontScale.scaledUIFont(
                style: .body,
                scale: 1.0,
                dynamicTypeSize: .accessibility5
            ).pointSize
            XCTAssertEqual(bodyLarge, LinkpointTextStyle.body.basePointSize, accuracy: 0.01)
            XCTAssertGreaterThanOrEqual(
                bodyAX3,
                LinkpointTextStyle.body.basePointSize * 2.0,
                "Body text must reach >= 200% at .accessibility3 for WCAG 2.2 SC 1.4.4"
            )
            XCTAssertGreaterThanOrEqual(
                bodyAX5,
                LinkpointTextStyle.body.basePointSize * 2.0,
                "Body text must reach >= 200% at .accessibility5 for WCAG 2.2 SC 1.4.4"
            )

            // Every semantic style must be monotonically non-decreasing across categories:
            for style in LinkpointTextStyle.allCases {
                var previousSize: CGFloat = 0
                for category in categories {
                    let pointSize = UiFontScale.scaledUIFont(
                        style: style,
                        scale: 1.0,
                        dynamicTypeSize: category
                    ).pointSize
                    XCTAssertGreaterThanOrEqual(
                        pointSize,
                        previousSize,
                        "\(style.rawValue) must not shrink at \(category)"
                    )
                    previousSize = pointSize
                }
                let largeSize = UiFontScale.scaledUIFont(
                    style: style,
                    scale: 1.0,
                    dynamicTypeSize: .large
                ).pointSize
                let ax5Size = UiFontScale.scaledUIFont(
                    style: style,
                    scale: 1.0,
                    dynamicTypeSize: .accessibility5
                ).pointSize
                XCTAssertEqual(largeSize, style.basePointSize, accuracy: 0.01)
                XCTAssertGreaterThan(ax5Size, largeSize)
            }

            // Explicit numeric `basePt` via `UIFontMetrics.default`:
            var previousNumericSize: CGFloat = 0
            for category in categories {
                let pointSize = UiFontScale.scaledUIFont(
                    basePt: 17.0,
                    scale: 1.0,
                    dynamicTypeSize: category
                ).pointSize
                XCTAssertGreaterThanOrEqual(
                    pointSize,
                    previousNumericSize,
                    "Numeric basePt font must not shrink at \(category)"
                )
                previousNumericSize = pointSize
            }
            let numericLarge = UiFontScale.scaledUIFont(
                basePt: 17.0,
                scale: 1.0,
                dynamicTypeSize: .large
            ).pointSize
            let numericAX3 = UiFontScale.scaledUIFont(
                basePt: 17.0,
                scale: 1.0,
                dynamicTypeSize: .accessibility3
            ).pointSize
            let numericAX5 = UiFontScale.scaledUIFont(
                basePt: 17.0,
                scale: 1.0,
                dynamicTypeSize: .accessibility5
            ).pointSize
            XCTAssertEqual(numericLarge, 17.0, accuracy: 0.01)
            XCTAssertGreaterThanOrEqual(numericAX3, 34.0)
            XCTAssertGreaterThanOrEqual(numericAX5, 34.0)
        }

        /// In-app `linkpointTextScale` multiplies the base size before
        /// `UIFontMetrics` applies `dynamicTypeSize`, and repeated switches
        /// never compound.
        func testDynamicTypeCombinesWithShellScaleWithoutCompounding() {
            let sequence: [(AccessibilityTextScale, DynamicTypeSize)] = [
                (.system, .large),
                (.large, .accessibility3),
                (.extraLarge, .accessibility5),
                (.system, .large),
                (.extraLarge, .large),
                (.system, .accessibility3),
                (.system, .large),
            ]
            var lastBodySize: CGFloat = 0
            for (shellScale, category) in sequence {
                let expected = UiFontScale.scaledUIFont(
                    style: .body,
                    scale: shellScale.multiplier,
                    dynamicTypeSize: category
                ).pointSize
                lastBodySize = UiFontScale.scaledUIFont(
                    style: .body,
                    scale: shellScale.multiplier,
                    dynamicTypeSize: category
                ).pointSize
                XCTAssertEqual(lastBodySize, expected, accuracy: 0.0001)
            }
            XCTAssertEqual(lastBodySize, LinkpointTextStyle.body.basePointSize, accuracy: 0.01)

            let bodyLarge125 = UiFontScale.scaledUIFont(
                style: .body,
                scale: AccessibilityTextScale.large.multiplier,
                dynamicTypeSize: .large
            ).pointSize
            let bodyLarge150 = UiFontScale.scaledUIFont(
                style: .body,
                scale: AccessibilityTextScale.extraLarge.multiplier,
                dynamicTypeSize: .large
            ).pointSize
            XCTAssertEqual(bodyLarge125, 21.25, accuracy: 0.01)
            XCTAssertEqual(bodyLarge150, 25.5, accuracy: 0.01)

            let bodyAX3System = UiFontScale.scaledUIFont(
                style: .body,
                scale: AccessibilityTextScale.system.multiplier,
                dynamicTypeSize: .accessibility3
            ).pointSize
            let bodyAX3Large = UiFontScale.scaledUIFont(
                style: .body,
                scale: AccessibilityTextScale.large.multiplier,
                dynamicTypeSize: .accessibility3
            ).pointSize
            XCTAssertGreaterThan(bodyAX3Large, bodyAX3System)
        }
    #endif

    /// Static regression guard: both `LinkpointTextStyleModifier` and
    /// `LinkpointFontModifier` in `Linkpoint/UiFontScale.swift` must
    /// observe `@Environment(\.dynamicTypeSize)` and pass it into
    /// `UiFontScale.font(...)` so live iOS Dynamic Type changes re-render
    /// every view using `.linkpointFont` / `.linkpointMonospacedFont`.
    func testModifiersObserveDynamicTypeSize() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent() // LinkpointTests
            .deletingLastPathComponent() // repo root
        let uiFontScaleURL = repoRoot
            .appendingPathComponent("Linkpoint", isDirectory: true)
            .appendingPathComponent("UiFontScale.swift")

        guard FileManager.default.fileExists(atPath: uiFontScaleURL.path) else {
            throw XCTSkip("UiFontScale.swift not accessible at \(uiFontScaleURL.path)")
        }

        let source = try String(contentsOf: uiFontScaleURL, encoding: .utf8)
        let textStyleRange = try XCTUnwrap(
            source.range(of: "private struct LinkpointTextStyleModifier: ViewModifier"),
            "Expected LinkpointTextStyleModifier in UiFontScale.swift"
        )
        let fontModifierRange = try XCTUnwrap(
            source.range(of: "private struct LinkpointFontModifier: ViewModifier"),
            "Expected LinkpointFontModifier in UiFontScale.swift"
        )

        let textStyleBody = String(source[textStyleRange.lowerBound ..< fontModifierRange.lowerBound])
        let fontModifierBody = String(source[fontModifierRange.lowerBound...])

        XCTAssertTrue(
            textStyleBody.contains("@Environment(\\.dynamicTypeSize)"),
            "LinkpointTextStyleModifier must observe @Environment(\\.dynamicTypeSize)"
        )
        XCTAssertTrue(
            textStyleBody.contains("dynamicTypeSize:"),
            "LinkpointTextStyleModifier must pass dynamicTypeSize to UiFontScale.font(...)"
        )
        XCTAssertTrue(
            fontModifierBody.contains("@Environment(\\.dynamicTypeSize)"),
            "LinkpointFontModifier must observe @Environment(\\.dynamicTypeSize)"
        )
        XCTAssertTrue(
            fontModifierBody.contains("dynamicTypeSize:"),
            "LinkpointFontModifier must pass dynamicTypeSize to UiFontScale.font(...)"
        )
    }

    func testMetadataTypographyFloor1960() {
        typealias M = MetadataTypographyFloorPolicy
        // Floor off (non-terminal packs): identity pair.
        XCTAssertEqual(M.clampedFontSizePt(sizePt: 9, minMetadataPt: 0), 9)
        XCTAssertEqual(
            M.clampedLineHeightPt(fontSizePt: 9, lineHeightPt: 18, minMetadataPt: 0), 18)
        XCTAssertEqual(M.clampedFontSizePt(sizePt: 9, minMetadataPt: -3), 9)
        // Terminal floor 12: 9pt metadata raised, line height
        // scaled by 12/9 (Android AR pill: labelSmall + 18sp).
        XCTAssertEqual(M.clampedFontSizePt(sizePt: 9, minMetadataPt: 12), 12)
        XCTAssertEqual(
            M.clampedLineHeightPt(fontSizePt: 9, lineHeightPt: 18, minMetadataPt: 12), 24)
        XCTAssertEqual(
            M.clampedLineHeightPt(fontSizePt: 8, lineHeightPt: 16, minMetadataPt: 12), 24)
        // At / above floor: unchanged pair.
        XCTAssertEqual(M.clampedFontSizePt(sizePt: 12, minMetadataPt: 12), 12)
        XCTAssertEqual(M.clampedFontSizePt(sizePt: 14, minMetadataPt: 12), 14)
        XCTAssertEqual(
            M.clampedLineHeightPt(fontSizePt: 12, lineHeightPt: 18, minMetadataPt: 12), 18)
        XCTAssertEqual(
            M.clampedLineHeightPt(fontSizePt: 14, lineHeightPt: 18, minMetadataPt: 12), 18)
        // Android asymmetry: non-positive font raised to floor,
        // line height left unscaled.
        XCTAssertEqual(M.clampedFontSizePt(sizePt: 0, minMetadataPt: 12), 12)
        XCTAssertEqual(
            M.clampedLineHeightPt(fontSizePt: 0, lineHeightPt: 18, minMetadataPt: 12), 18)
        XCTAssertEqual(
            M.clampedLineHeightPt(fontSizePt: -4, lineHeightPt: 18, minMetadataPt: 12), 18)
        // Non-finite: unchanged, never NaN out.
        XCTAssertEqual(M.clampedFontSizePt(sizePt: .infinity, minMetadataPt: 12), .infinity)
        XCTAssertTrue(M.clampedFontSizePt(sizePt: .nan, minMetadataPt: 12).isNaN)
        XCTAssertEqual(
            M.clampedLineHeightPt(fontSizePt: .nan, lineHeightPt: 18, minMetadataPt: 12), 18)
        XCTAssertEqual(
            M.clampedLineHeightPt(fontSizePt: 9, lineHeightPt: .infinity, minMetadataPt: 12),
            .infinity)
    }

    func testEffectiveFontScale1961() {
        typealias E = EffectiveFontScalePolicy
        XCTAssertEqual(E.largeTypeFontScaleFloor, 1.35)
        // Large type off: identity, even above the floor.
        XCTAssertEqual(
            E.effectiveFontScale(fontScale: 1.0, largeTypeEnabled: false), 1.0)
        XCTAssertEqual(
            E.effectiveFontScale(fontScale: 2.0, largeTypeEnabled: false), 2.0)
        XCTAssertEqual(
            E.effectiveFontScale(fontScale: 0.85, largeTypeEnabled: false), 0.85)
        // Large type on: floored at 1.35, higher OS scale kept.
        XCTAssertEqual(
            E.effectiveFontScale(fontScale: 1.0, largeTypeEnabled: true), 1.35)
        XCTAssertEqual(
            E.effectiveFontScale(fontScale: 1.35, largeTypeEnabled: true), 1.35)
        XCTAssertEqual(
            E.effectiveFontScale(fontScale: 1.6, largeTypeEnabled: true), 1.6)
        // Android bare maxOf: zero/negative still floors.
        XCTAssertEqual(
            E.effectiveFontScale(fontScale: 0, largeTypeEnabled: true), 1.35)
        XCTAssertEqual(
            E.effectiveFontScale(fontScale: -1, largeTypeEnabled: true), 1.35)
        // Non-finite: unchanged, never hidden behind the floor.
        XCTAssertEqual(
            E.effectiveFontScale(fontScale: .infinity, largeTypeEnabled: true),
            .infinity)
        XCTAssertTrue(
            E.effectiveFontScale(fontScale: .nan, largeTypeEnabled: true).isNaN)
    }

    // Mirror cycle 1106: Android 9a22c0f3 effective-scale
    // breakpoints (minimap/banner/keypad) + density-token
    // chat banner padding.
    func testLargeTypeBreakpoints1106() {
        typealias P = LargeTypeBreakpointPolicy
        // Minimap input is floored, idempotently.
        XCTAssertEqual(
            P.minimapChromeFontScale(
                fontScale: 1.0, largeTypeEnabled: true),
            1.35)
        XCTAssertEqual(
            P.minimapChromeFontScale(
                fontScale: 1.35, largeTypeEnabled: true),
            1.35)
        XCTAssertEqual(
            P.minimapChromeFontScale(
                fontScale: 1.0, largeTypeEnabled: false),
            1.0)
        // Top banner: font arm, narrow arm, neither.
        XCTAssertEqual(
            P.topBannerStartPaddingPt(
                containerWidthPt: 800, fontScale: 1.5,
                largeTypeEnabled: false),
            64)
        XCTAssertEqual(
            P.topBannerStartPaddingPt(
                containerWidthPt: 339, fontScale: 1.0,
                largeTypeEnabled: false),
            64)
        XCTAssertEqual(
            P.topBannerStartPaddingPt(
                containerWidthPt: 800, fontScale: 1.0,
                largeTypeEnabled: true),
            12)
        XCTAssertEqual(
            P.topBannerStartPaddingPt(
                containerWidthPt: nil, fontScale: .nan,
                largeTypeEnabled: true),
            12)
        // Keypad axis stack: 1.35 floor alone never stacks.
        XCTAssertFalse(
            P.shouldStackKeypadAxisButtons(
                fontScale: 1.0, largeTypeEnabled: true))
        XCTAssertTrue(
            P.shouldStackKeypadAxisButtons(
                fontScale: 1.5, largeTypeEnabled: false))
        // Preset grid: floor trips 1.3, count gate, narrow.
        XCTAssertTrue(
            P.shouldUseTwoByTwoPresetGrid(
                screenWidthPt: 800, containerWidthPt: 800,
                fontScale: 1.0, largeTypeEnabled: true,
                presetCount: 4))
        XCTAssertFalse(
            P.shouldUseTwoByTwoPresetGrid(
                screenWidthPt: 300, containerWidthPt: 300,
                fontScale: 2.0, largeTypeEnabled: true,
                presetCount: 3))
        XCTAssertTrue(
            P.shouldUseTwoByTwoPresetGrid(
                screenWidthPt: 359, containerWidthPt: 800,
                fontScale: 1.0, largeTypeEnabled: false,
                presetCount: 4))
        XCTAssertFalse(
            P.shouldUseTwoByTwoPresetGrid(
                screenWidthPt: nil, containerWidthPt: nil,
                fontScale: 1.0, largeTypeEnabled: false,
                presetCount: 4))
        // Chat banner padding tokens + garbage fallback.
        XCTAssertEqual(
            P.chatBannerVerticalPaddingPt(
                .reconnecting, compactSpacingPt: 8,
                microSpacingPt: 5),
            8)
        XCTAssertEqual(
            P.chatBannerVerticalPaddingPt(
                .incomingCallFeedback,
                compactSpacingPt: 8, microSpacingPt: 5),
            5)
        XCTAssertEqual(
            P.chatBannerVerticalPaddingPt(
                .incomingCall, compactSpacingPt: .nan,
                microSpacingPt: -1),
            6)
        XCTAssertEqual(
            P.chatBannerVerticalPaddingPt(
                .incomingCallFeedback,
                compactSpacingPt: 8, microSpacingPt: -1),
            4)
    }
}

// Session 2015: chat-banner density-token consumer.
final class ChatBannerDensityTokenConsumerTests2015:
    XCTestCase {
    private typealias P = LargeTypeBreakpointPolicy

    func testResolvedPackPadding2015() {
        // Swiss: comfortable + swissGrid override.
        XCTAssertEqual(
            P.chatBannerVerticalPaddingPt(
                .reconnecting, forLayoutKey: "swiss"), 8)
        XCTAssertEqual(
            P.chatBannerVerticalPaddingPt(
                .incomingCallFeedback,
                forLayoutKey: "swiss"), 4)
        XCTAssertEqual(
            P.chatBannerHorizontalPaddingPt(
                forLayoutKey: "swiss"), 16)
        // Terminal: standard + bottomTerminal override.
        XCTAssertEqual(
            P.chatBannerVerticalPaddingPt(
                .incomingCall, forLayoutKey: "terminal"), 6)
        XCTAssertEqual(
            P.chatBannerVerticalPaddingPt(
                .incomingCallFeedback,
                forLayoutKey: "terminal"), 3)
        XCTAssertEqual(
            P.chatBannerHorizontalPaddingPt(
                forLayoutKey: "terminal"), 9)
        // Liquid glass: comfortable, no override.
        XCTAssertEqual(
            P.chatBannerVerticalPaddingPt(
                .reconnecting,
                forLayoutKey: "liquid_glass"), 8)
        XCTAssertEqual(
            P.chatBannerVerticalPaddingPt(
                .incomingCallFeedback,
                forLayoutKey: "liquid_glass"), 6)
        XCTAssertEqual(
            P.chatBannerHorizontalPaddingPt(
                forLayoutKey: "liquid_glass"), 14)
    }

    func testCompactDensityForcesCompactTier2015() {
        XCTAssertEqual(
            P.chatBannerVerticalPaddingPt(
                .reconnecting, forLayoutKey: "swiss",
                compactDensityEnabled: true), 4)
        XCTAssertEqual(
            P.chatBannerVerticalPaddingPt(
                .incomingCallFeedback,
                forLayoutKey: "swiss",
                compactDensityEnabled: true), 2)
        XCTAssertEqual(
            P.chatBannerHorizontalPaddingPt(
                forLayoutKey: "swiss",
                compactDensityEnabled: true), 6)
    }

    func testUnknownKeyFallsBackToStandard2015() {
        for key in [nil, "", "no_such_pack"] as [String?] {
            XCTAssertEqual(
                P.chatBannerVerticalPaddingPt(
                    .reconnecting, forLayoutKey: key), 6)
            XCTAssertEqual(
                P.chatBannerVerticalPaddingPt(
                    .incomingCallFeedback,
                    forLayoutKey: key), 4)
            XCTAssertEqual(
                P.chatBannerHorizontalPaddingPt(
                    forLayoutKey: key), 10)
        }
    }
}
