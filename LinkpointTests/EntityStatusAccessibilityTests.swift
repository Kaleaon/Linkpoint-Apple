// EntityStatusAccessibilityTests.swift — mirror cycle 477 (iOS).
//
// Android PR #182 (merge 97ce9b90, feature 87e497d6, HEAD form at
// d92d55df): inline entity-qualified controls, non-colour status
// badges, geometric radar markers. The label/semantics/badge
// vectors below mirror Android's AccessibleControlsTest additions;
// the badge contrast sweep re-measures all 56 palettes x 17 layout
// packs = 952 combinations on iOS schemes (never carried from the
// trunk's claim). Radar marker/summary assertions are UIKit-guarded
// because MapRadarLogoAccessibility.swift is SwiftPM-excluded
// (app-only); they run in the Xcode simulator test target.
//
// Defects in the Android original deliberately NOT copied (pinned
// here): bare-suffix dedup ("Remove Alice" + "ice"), em-dash-only
// placeholder handling, and the feature commit's list-interpolated
// radar role suffix. Android HEAD also pins Palettes.ALL = 56 in
// the badge test while sibling tests pin 62 after PR #235 — iOS
// still has 56 palettes, so 952 is the honest iOS count today.
//
// UNVERIFIED-ON-APPLE: no Xcode/swift on the writing VM; first
// Appetize/SwiftPM run is the verdict.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class EntityStatusAccessibilityTests: XCTestCase {
    func testFormatEntityActionLabelPreservesVisibleLabelPrefixAndHandlesFallbacks() {
        // Exact visible label prefix (WCAG 2.5.3 Label in Name).
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Teleport", entity: "Maya Vance"
            ),
            "Teleport, Maya Vance"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "  Offer TP ", entity: "  Alex Resident "
            ),
            "Offer TP, Alex Resident"
        )
        // Placeholder entity falls back cleanly (all dash forms).
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Pay L$", entity: "\u{2014}", fallbackEntity: "resident"
            ),
            "Pay L$, resident"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Pay L$", entity: "-", fallbackEntity: "resident"
            ),
            "Pay L$, resident"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Copy UUID", entity: "   "
            ),
            "Copy UUID"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Copy UUID", entity: nil
            ),
            "Copy UUID"
        )
        // Dedup only at a word boundary (Android bare-suffix defect).
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Remove Alice", entity: "Alice"
            ),
            "Remove Alice"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Remove Alice", entity: "ice"
            ),
            "Remove Alice, ice"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "", entity: "Maya Vance"
            ),
            "Maya Vance"
        )
    }

    func testStatusSemanticsExposesNameAndStateSeparately() {
        let semantics = AccessibleControlsDefaults.statusSemantics(
            label: "Mesh health", state: "Flagged"
        )
        XCTAssertEqual(semantics.label, "Mesh health")
        XCTAssertEqual(semantics.value, "Flagged")
        let blank = AccessibleControlsDefaults.statusSemantics(
            label: "  ", state: " Online "
        )
        XCTAssertNil(blank.label)
        XCTAssertEqual(blank.value, "Online")
    }

    func testStatusBadgeTonesCarryNonColourIconCues() {
        XCTAssertEqual(StatusBadgeTone.allCases.count, 5)
        let images = StatusBadgeTone.allCases.map(\.systemImage)
        XCTAssertEqual(Set(images).count, images.count)
        XCTAssertTrue(images.allSatisfy { !$0.isEmpty })
    }

    func testStatusBadgeColorsMeetWcagContrastAcrossAll952PaletteByLayoutCombinations() {
        XCTAssertEqual(Palettes.all.count, 56)
        XCTAssertEqual(LayoutPacks.all.count, 17)
        for palette in Palettes.all {
            for layout in LayoutPacks.all {
                let scheme = buildLinkpointScheme(palette: palette, layout: layout)
                let extra = buildLinkpointExtraColors(palette: palette, layout: layout)
                for tone in StatusBadgeTone.allCases {
                    let tag = "\(palette.key)x\(layout.key) (tone=\(tone))"
                    let colors = AccessibleControlsDefaults.resolveStatusBadgeColors(
                        tone: tone,
                        surface: scheme.surface,
                        surfaceVariant: scheme.surfaceVariant,
                        onSurface: scheme.onSurface,
                        onSurfaceVariant: scheme.onSurfaceVariant,
                        primary: scheme.primary,
                        error: scheme.error,
                        ok: extra.ok,
                        warn: extra.warn,
                        outlineVariant: scheme.outlineVariant
                    )
                    let textRatio = ColorContrast.contrastRatio(
                        colors.textTint, colors.effectiveBackground
                    )
                    let iconRatio = ColorContrast.contrastRatio(
                        colors.iconTint, colors.effectiveBackground
                    )
                    let borderSurfaceRatio = ColorContrast.contrastRatio(
                        colors.borderColor, scheme.surface
                    )
                    let borderInnerRatio = ColorContrast.contrastRatio(
                        colors.borderColor, colors.effectiveBackground
                    )
                    XCTAssertGreaterThanOrEqual(textRatio, 4.45, "\(tag) text \(textRatio)")
                    XCTAssertGreaterThanOrEqual(iconRatio, 2.95, "\(tag) icon \(iconRatio)")
                    XCTAssertGreaterThanOrEqual(
                        borderSurfaceRatio, 2.95, "\(tag) border/surface \(borderSurfaceRatio)"
                    )
                    XCTAssertGreaterThanOrEqual(
                        borderInnerRatio, 2.95, "\(tag) border/inner \(borderInnerRatio)"
                    )
                }
            }
        }
    }

    #if canImport(UIKit)
        func testRadarMarkerClassificationAndSummaryExposeFriendAndBlockedStatus() {
            let friendId = UUID()
            let blockedId = UUID()
            let residentId = UUID()
            let bothId = UUID()
            let friends: Set<UUID> = [friendId, bothId]
            let muted: Set<UUID> = [blockedId, bothId]

            XCTAssertEqual(
                RadarAccessibility.resolveMarkerKind(
                    avatarId: friendId, friendIds: friends, mutedIds: muted
                ),
                .friend
            )
            XCTAssertEqual(
                RadarAccessibility.resolveMarkerKind(
                    avatarId: blockedId, friendIds: friends, mutedIds: muted
                ),
                .blocked
            )
            XCTAssertEqual(
                RadarAccessibility.resolveMarkerKind(
                    avatarId: residentId, friendIds: friends, mutedIds: muted
                ),
                .resident
            )
            // Blocked takes precedence over friend.
            XCTAssertEqual(
                RadarAccessibility.resolveMarkerKind(
                    avatarId: bothId, friendIds: friends, mutedIds: muted
                ),
                .blocked
            )
            XCTAssertEqual(RadarMarkerKind.friend.shapeName, "Diamond")
            XCTAssertEqual(RadarMarkerKind.resident.shapeName, "Circle")
            XCTAssertEqual(RadarMarkerKind.blocked.shapeName, "Crossed square")
            XCTAssertTrue(RadarAccessibility.shapeLegendLabel.contains("Diamond is Friend"))

            let avatars = [
                RadarAvatar(x: 128, y: 140, z: 25, distance: nil, id: friendId),
                RadarAvatar(x: 148, y: 128, z: 25, distance: nil, id: blockedId),
                RadarAvatar(x: 128, y: 98, z: 25, distance: nil, id: residentId),
            ]
            let summary = RadarAccessibility.summarizeRadar(
                avatars: avatars,
                selfPosition: (x: 128, y: 128, z: 25),
                friendIds: friends,
                mutedIds: muted
            )
            XCTAssertTrue(summary.contains("1 friend"), summary)
            XCTAssertTrue(summary.contains("1 blocked"), summary)
            XCTAssertTrue(summary.contains("nearest 12 meters North"), summary)
            XCTAssertFalse(summary.contains("["), summary)
        }
    #endif
}
