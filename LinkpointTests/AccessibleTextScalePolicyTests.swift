import SwiftUI
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests verifying `LinkpointAccessibleTextScalePolicy`,
/// `AccessibleAdaptiveStack`, `AccessibleFittingStack`, and
/// `.accessibleLineLimit(_:expandedLimit:)` across every `DynamicTypeSize`
/// and `AccessibilityTextScale` combination (WCAG 1.4.4 / 1.4.10).
final class AccessibleTextScalePolicyTests: XCTestCase {
    private static let standardDynamicTypeSizes: [DynamicTypeSize] = [
        .xSmall,
        .small,
        .medium,
        .large,
        .xLarge,
        .xxLarge,
        .xxxLarge,
    ]

    private static let accessibilityDynamicTypeSizes: [DynamicTypeSize] = [
        .accessibility1,
        .accessibility2,
        .accessibility3,
        .accessibility4,
        .accessibility5,
    ]

    /// Every `DynamicTypeSize` × `AccessibilityTextScale` combination must
    /// activate expanded mode iff `dynamicTypeSize.isAccessibilitySize` is
    /// true OR `textScale.multiplier >= 1.25`.
    func testIsExpandedAcrossAllDynamicTypeAndTextScaleCombinations() {
        let allKnownSizes = Self.standardDynamicTypeSizes + Self.accessibilityDynamicTypeSizes
        XCTAssertEqual(
            allKnownSizes.count,
            DynamicTypeSize.allCases.count,
            "Every DynamicTypeSize case must be covered by the matrix"
        )

        for size in DynamicTypeSize.allCases {
            for scale in AccessibilityTextScale.allCases {
                let expected = size.isAccessibilitySize || scale.multiplier >= 1.25
                XCTAssertEqual(
                    LinkpointAccessibleTextScalePolicy.isExpanded(
                        dynamicTypeSize: size,
                        textScale: scale
                    ),
                    expected,
                    "Unexpected isExpanded for \(size) + \(scale.rawValue)"
                )
                XCTAssertEqual(
                    LinkpointAccessibleTextScalePolicy.isExpanded(
                        dynamicTypeSize: size,
                        textScale: scale.multiplier
                    ),
                    expected,
                    "Numeric overload mismatch for \(size) + \(scale.multiplier)"
                )
            }
        }
    }

    /// Default `.large` Dynamic Type with 1.0x `.system` text scale must stay
    /// in compact (non-expanded) layout mode so default geometry is unchanged.
    func testStandardDynamicTypeWithSystemScaleStaysCompact() {
        for size in Self.standardDynamicTypeSizes {
            XCTAssertFalse(size.isAccessibilitySize)
            XCTAssertFalse(
                LinkpointAccessibleTextScalePolicy.isExpanded(
                    dynamicTypeSize: size,
                    textScale: .system
                )
            )
        }
    }

    /// Every Accessibility Dynamic Type category (`.accessibility1` through
    /// `.accessibility5`) must trigger expanded mode even at 1.0x `.system` scale.
    func testAccessibilityDynamicTypeAlwaysExpands() {
        for size in Self.accessibilityDynamicTypeSizes {
            XCTAssertTrue(size.isAccessibilitySize)
            XCTAssertTrue(
                LinkpointAccessibleTextScalePolicy.isExpanded(
                    dynamicTypeSize: size,
                    textScale: .system
                )
            )
            XCTAssertTrue(
                LinkpointAccessibleTextScalePolicy.isExpanded(
                    dynamicTypeSize: size,
                    textScale: 1.0
                )
            )
        }
    }

    /// Numeric `linkpointTextScale` threshold boundary checks around `1.25`.
    func testNumericScaleThresholdBoundaries() {
        XCTAssertEqual(LinkpointAccessibleTextScalePolicy.expandedScaleThreshold, 1.25)

        let compactScales: [CGFloat] = [0.0, 0.75, 1.0, 1.24, 1.2499, .nan]
        for scale in compactScales {
            XCTAssertFalse(
                LinkpointAccessibleTextScalePolicy.isExpanded(
                    dynamicTypeSize: .large,
                    textScale: scale
                ),
                "Scale \(scale) at .large should remain compact"
            )
        }

        let expandedScales: [CGFloat] = [1.25, 1.2501, 1.5, 2.0]
        for scale in expandedScales {
            XCTAssertTrue(
                LinkpointAccessibleTextScalePolicy.isExpanded(
                    dynamicTypeSize: .large,
                    textScale: scale
                ),
                "Scale \(scale) at .large should activate expanded mode"
            )
        }
    }

    /// `resolvedLineLimit` preserves `standardLimit` in compact mode and lifts
    /// it to `expandedLimit` (default `nil`) in expanded mode.
    func testResolvedLineLimitStandardAndExpanded() {
        // Compact: .large + .system (1.0x)
        XCTAssertEqual(
            LinkpointAccessibleTextScalePolicy.resolvedLineLimit(
                standardLimit: 1,
                dynamicTypeSize: .large,
                textScale: .system
            ),
            1
        )
        XCTAssertEqual(
            LinkpointAccessibleTextScalePolicy.resolvedLineLimit(
                standardLimit: 2,
                expandedLimit: 4,
                dynamicTypeSize: .xxxLarge,
                textScale: 1.0
            ),
            2
        )
        XCTAssertNil(
            LinkpointAccessibleTextScalePolicy.resolvedLineLimit(
                standardLimit: nil,
                dynamicTypeSize: .large,
                textScale: .system
            )
        )

        // Expanded via in-app text scale (1.25x and 1.5x)
        XCTAssertNil(
            LinkpointAccessibleTextScalePolicy.resolvedLineLimit(
                standardLimit: 1,
                dynamicTypeSize: .large,
                textScale: .large
            )
        )
        XCTAssertNil(
            LinkpointAccessibleTextScalePolicy.resolvedLineLimit(
                standardLimit: 1,
                dynamicTypeSize: .large,
                textScale: .extraLarge
            )
        )
        XCTAssertEqual(
            LinkpointAccessibleTextScalePolicy.resolvedLineLimit(
                standardLimit: 1,
                expandedLimit: 3,
                dynamicTypeSize: .large,
                textScale: .extraLarge
            ),
            3
        )

        // Expanded via Dynamic Type accessibility size (.accessibility2 == AX Large, .accessibility3 == AX Extra Large)
        XCTAssertNil(
            LinkpointAccessibleTextScalePolicy.resolvedLineLimit(
                standardLimit: 1,
                dynamicTypeSize: .accessibility3,
                textScale: .system
            )
        )
        XCTAssertNil(
            LinkpointAccessibleTextScalePolicy.resolvedLineLimit(
                standardLimit: 1,
                dynamicTypeSize: .accessibility3,
                textScale: .extraLarge
            )
        )
    }

    /// Adaptive layout views and `.accessibleLineLimit` modifier construct cleanly.
    func testAdaptiveLayoutPrimitivesConstructCleanly() {
        let adaptive = AccessibleAdaptiveStack(spacing: 12, verticalSpacing: 8) {
            Text("Resident Name")
                .accessibleLineLimit(1)
            Text("Online")
                .accessibleLineLimit(1, expandedLimit: 2)
        }
        let fitting = AccessibleFittingStack(spacing: 8) {
            Text("Save")
            Text("Remove")
        }
        XCTAssertNotNil(adaptive)
        XCTAssertNotNil(fitting)
    }
}
