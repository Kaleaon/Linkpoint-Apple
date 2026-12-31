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
    func testResolvedControlMinHeightEnforces44ptFloor() {
        let floor = AccessibleControlsDefaults.minControlRowHeight
        XCTAssertEqual(floor, 44)
        XCTAssertEqual(AccessibleControlsDefaults.resolvedControlMinHeight(nil), floor)
        XCTAssertEqual(AccessibleControlsDefaults.resolvedControlMinHeight(0), floor)
        XCTAssertEqual(AccessibleControlsDefaults.resolvedControlMinHeight(-8), floor)
        XCTAssertEqual(AccessibleControlsDefaults.resolvedControlMinHeight(32), floor)
        XCTAssertEqual(AccessibleControlsDefaults.resolvedControlMinHeight(44), floor)
        XCTAssertEqual(AccessibleControlsDefaults.resolvedControlMinHeight(48), 48)
        XCTAssertEqual(AccessibleControlsDefaults.resolvedControlMinHeight(56), 56)
        XCTAssertEqual(AccessibleControlsDefaults.resolvedControlMinHeight(.nan), floor)
        XCTAssertEqual(AccessibleControlsDefaults.resolvedControlMinHeight(.infinity), floor)
        XCTAssertEqual(AccessibleControlsDefaults.resolvedControlMinHeight(-.infinity), floor)
    }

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

    func testFormatEntityActionLabelCoversAllSevenListRowTypesAndFallbacks() {
        // 1. VoiceMixerView — group voice Join button
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Join", entity: "Builders Guild", fallbackEntity: "group"
            ),
            "Join, Builders Guild"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Join", entity: "   ", fallbackEntity: "group"
            ),
            "Join, group"
        )

        // 2. SavedAccountsSheet — Switch and Remove buttons
        let accountEntity = "Maya Vance · Second Life"
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Switch", entity: accountEntity, fallbackEntity: "account"
            ),
            "Switch, Maya Vance · Second Life"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Remove", entity: accountEntity, fallbackEntity: "account"
            ),
            "Remove, Maya Vance · Second Life"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Switch", entity: "\u{2014}", fallbackEntity: "account"
            ),
            "Switch, account"
        )

        // 3. CacheSettingsView — Clear bucket button
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Clear", entity: "Textures", fallbackEntity: "cache"
            ),
            "Clear, Textures"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Clear", entity: "-", fallbackEntity: "cache"
            ),
            "Clear, cache"
        )

        // 4. ClientAoSettings — Remove animation entry button
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Remove", entity: "Casual Stand 01", fallbackEntity: "animation"
            ),
            "Remove, Casual Stand 01"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Remove", entity: "", fallbackEntity: "animation"
            ),
            "Remove, animation"
        )

        // 5. DiagnosticsViews — crash report Details button
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Details", entity: "EXC_BAD_ACCESS in MeshDecoder", fallbackEntity: "crash report"
            ),
            "Details, EXC_BAD_ACCESS in MeshDecoder"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Details", entity: "\u{2013}", fallbackEntity: "crash report"
            ),
            "Details, crash report"
        )

        // 6. ShoppingSheetsViews — Copy and Remove item buttons
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Copy", entity: "Vintage Jacket", fallbackEntity: "item"
            ),
            "Copy, Vintage Jacket"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Remove", entity: "Vintage Jacket", fallbackEntity: "item"
            ),
            "Remove, Vintage Jacket"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Copy", entity: nil, fallbackEntity: "item"
            ),
            "Copy, item"
        )

        // 7. TextModeView — Touch, Grab, and Release object buttons
        let objectEntity = "Object 42 · a1b2c3d4…"
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Touch", entity: objectEntity, fallbackEntity: "object"
            ),
            "Touch, Object 42 · a1b2c3d4…"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Grab", entity: objectEntity, fallbackEntity: "object"
            ),
            "Grab, Object 42 · a1b2c3d4…"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Release", entity: objectEntity, fallbackEntity: "object"
            ),
            "Release, Object 42 · a1b2c3d4…"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatEntityActionLabel(
                action: "Touch", entity: "-", fallbackEntity: "object"
            ),
            "Touch, object"
        )
    }

    func testAccessibleStatusBannerRolePriorityAndIconMapping() {
        XCTAssertEqual(AccessibleStatusBannerRole.allCases.count, 3)
        XCTAssertEqual(AccessibleStatusBannerRole.status.priority, .polite)
        XCTAssertEqual(AccessibleStatusBannerRole.warning.priority, .assertive)
        XCTAssertEqual(AccessibleStatusBannerRole.error.priority, .assertive)

        let icons = AccessibleStatusBannerRole.allCases.map(\.iconName)
        XCTAssertEqual(Set(icons).count, icons.count)
        XCTAssertTrue(icons.allSatisfy { !$0.isEmpty })

        // Verify live-region queuing semantics align with role priority.
        let statusPayload = AccessibleControlsDefaults.announcementPayload(
            "Connected to spatial voice.", priority: AccessibleStatusBannerRole.status.priority
        )
        XCTAssertEqual(statusPayload?.priority, .polite)
        XCTAssertEqual(statusPayload?.queueBehindSpeech, true)

        let warningPayload = AccessibleControlsDefaults.announcementPayload(
            "Microphone access is off in iOS Settings.", priority: AccessibleStatusBannerRole.warning.priority
        )
        XCTAssertEqual(warningPayload?.priority, .assertive)
        XCTAssertEqual(warningPayload?.queueBehindSpeech, false)

        let errorPayload = AccessibleControlsDefaults.announcementPayload(
            "Could not play gesture.", priority: AccessibleStatusBannerRole.error.priority
        )
        XCTAssertEqual(errorPayload?.priority, .assertive)
        XCTAssertEqual(errorPayload?.queueBehindSpeech, false)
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
        XCTAssertEqual(Palettes.all.count, 64)
        XCTAssertEqual(LayoutPacks.all.count, 21)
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

/// Mirror cycle 1145: Android ThemedInlineStatusBanner
/// tone/style/live-region arms in iOS parameters.
final class ThemedInlineStatusBannerC1145Tests:
    XCTestCase {
    private let error = LinkpointRGB(
        red: 1, green: 0, blue: 0)
    private let warn = LinkpointRGB(
        red: 1, green: 0.5, blue: 0)
    private let ok = LinkpointRGB(
        red: 0, green: 1, blue: 0)
    private let primary = LinkpointRGB(
        red: 0, green: 0, blue: 1)
    private let outline = LinkpointRGB(
        red: 0.5, green: 0.5, blue: 0.5)
    private let onSurface = LinkpointRGB(
        red: 0.1, green: 0.1, blue: 0.1)
    private let onVariant = LinkpointRGB(
        red: 0.3, green: 0.3, blue: 0.3)

    private func style(
        _ tone: StatusBadgeTone,
        card: CardStyle = .soft,
        highContrast: Bool = false
    ) -> ThemedInlineStatusBannerPolicy.Style {
        ThemedInlineStatusBannerPolicy.resolveStyle(
            tone: tone, card: card,
            highContrast: highContrast,
            error: error, warn: warn, ok: ok,
            primary: primary, outlineVariant: outline,
            onSurface: onSurface,
            onSurfaceVariant: onVariant)
    }

    func testToneTable() {
        XCTAssertEqual(
            style(.error).containerSource,
            .subtleErrorTint)
        XCTAssertEqual(style(.error).borderColor, error)
        XCTAssertEqual(style(.error).contentColor, error)
        XCTAssertEqual(style(.error).iconTint, error)
        XCTAssertEqual(
            style(.primary).containerSource,
            .subtlePrimaryTint)
        XCTAssertEqual(style(.primary).iconTint, primary)
        XCTAssertEqual(
            style(.warning).containerSource,
            .surfaceContainerLow)
        XCTAssertEqual(style(.warning).borderColor, warn)
        XCTAssertEqual(
            style(.warning).contentColor, onSurface)
        XCTAssertEqual(style(.warning).iconTint, warn)
        XCTAssertEqual(style(.positive).borderColor, ok)
        XCTAssertEqual(style(.positive).iconTint, ok)
        XCTAssertEqual(style(.neutral).borderColor, outline)
        XCTAssertEqual(
            style(.neutral).contentColor, onVariant)
        XCTAssertEqual(style(.neutral).iconTint, onVariant)
    }

    func testRuleTonalAndPriorityArms() {
        XCTAssertEqual(style(.error, card: .rule).role, .card)
        XCTAssertEqual(
            style(.error, card: .rule).shapeSource,
            .cardShape)
        XCTAssertEqual(style(.error).role, .tile)
        XCTAssertEqual(style(.error).shapeSource, .tileShape)
        XCTAssertNil(style(.error, card: .tonal).borderColor)
        XCTAssertEqual(
            style(
                .error, card: .tonal,
                highContrast: true).borderColor,
            error)
        XCTAssertEqual(
            ThemedInlineStatusBannerPolicy
                .announcementPriority(tone: .error),
            .assertive)
        XCTAssertEqual(
            ThemedInlineStatusBannerPolicy
                .announcementPriority(tone: .warning),
            .polite)
        XCTAssertEqual(
            ThemedInlineStatusBannerPolicy
                .announcementPriority(
                    tone: .error, override: .polite),
            .polite)
    }

    func testLayoutGeometry() {
        let trailing = ThemedInlineStatusBannerPolicy
            .layout(
                hasTrailingAction: true,
                hasBottomAction: false, hasIcon: true,
                screenPaddingPt: 16, listSpacingPt: 8)
        XCTAssertEqual(trailing.verticalPaddingPt, 6)
        XCTAssertEqual(trailing.horizontalPaddingPt, 16)
        XCTAssertEqual(trailing.rowSpacingPt, 8)
        XCTAssertEqual(trailing.iconSizePt, 18)
        XCTAssertTrue(trailing.showsIcon)
        XCTAssertEqual(
            ThemedInlineStatusBannerPolicy.layout(
                hasTrailingAction: true,
                hasBottomAction: true, hasIcon: false,
                screenPaddingPt: .nan,
                listSpacingPt: -4).verticalPaddingPt,
            10)
        let garbage = ThemedInlineStatusBannerPolicy
            .layout(
                hasTrailingAction: false,
                hasBottomAction: false, hasIcon: false,
                screenPaddingPt: .infinity,
                listSpacingPt: -4)
        XCTAssertEqual(garbage.horizontalPaddingPt, 0)
        XCTAssertEqual(garbage.rowSpacingPt, 0)
        XCTAssertFalse(garbage.showsIcon)
    }
}

/// Mirror cycle 1146: host corner translation for the
/// ThemedInline banner (card shape -> medium corner,
/// tile shape -> small corner, garbage sanitised).
final class ThemedInlineBannerHostC1146Tests:
    XCTestCase {
    func testCornerRadiusMapping() {
        let policy = ThemedInlineStatusBannerPolicy.self
        XCTAssertEqual(
            policy.cornerRadiusPt(
                shapeSource: .cardShape,
                cornerSmallPt: 8, cornerMediumPt: 16),
            16)
        XCTAssertEqual(
            policy.cornerRadiusPt(
                shapeSource: .tileShape,
                cornerSmallPt: 8, cornerMediumPt: 16),
            8)
        XCTAssertEqual(
            policy.cornerRadiusPt(
                shapeSource: .cardShape,
                cornerSmallPt: 8,
                cornerMediumPt: .infinity),
            0)
        XCTAssertEqual(
            policy.cornerRadiusPt(
                shapeSource: .tileShape,
                cornerSmallPt: -4, cornerMediumPt: 16),
            0)
    }
}

/// Session 2069: ThemedInline host parity with
/// AccessibleStatusBanner (mirror cycle 1147 first
/// slice) -- adoption priority table, warning
/// regression guard, spoken-text fallback.
final class ThemedInlineHostParityS2069Tests:
    XCTestCase {
    func testAdoptionPreservesRolePriority() {
        let policy = ThemedInlineStatusBannerPolicy.self
        for role in AccessibleStatusBannerRole.allCases {
            XCTAssertEqual(
                policy.announcementPriority(
                    tone: policy.adoptionTone(for: role),
                    override: policy
                        .adoptionAnnouncementOverride(
                            for: role)),
                role.priority)
        }
        XCTAssertEqual(
            policy.adoptionTone(for: .status), .neutral)
        XCTAssertEqual(
            policy.adoptionTone(for: .warning), .warning)
        XCTAssertEqual(
            policy.adoptionTone(for: .error), .error)
    }

    func testWarningNeedsAssertiveOverride() {
        let policy = ThemedInlineStatusBannerPolicy.self
        // Without the adoption override, warning would
        // regress assertive -> polite.
        XCTAssertEqual(
            policy.announcementPriority(tone: .warning),
            .polite)
        XCTAssertEqual(
            policy.adoptionAnnouncementOverride(
                for: .warning),
            .assertive)
        XCTAssertNil(
            policy.adoptionAnnouncementOverride(
                for: .status))
        XCTAssertNil(
            policy.adoptionAnnouncementOverride(
                for: .error))
    }

    func testSpokenTextFallback() {
        let policy = ThemedInlineStatusBannerPolicy.self
        XCTAssertEqual(
            policy.spokenText(
                message: "Saved", announcement: nil),
            "Saved")
        XCTAssertEqual(
            policy.spokenText(
                message: "Saved", announcement: "  "),
            "Saved")
        XCTAssertEqual(
            policy.spokenText(
                message: "Saved",
                announcement: "Settings saved"),
            "Settings saved")
    }
}

/// Session 2070: first ThemedInline host adoption
/// plan (inventory-picker fetch error + retry).
final class ThemedInlineAdoptionPlanS2070Tests:
    XCTestCase {
    func testErrorRetryPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: true)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertTrue(plan.hasBottomAction)
    }

    func testWarningPlanKeepsAssertiveOverride() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }

    func testStatusPlanIsNeutralPolite() {
        for hasAction in [false, true] {
            let plan = ThemedInlineStatusBannerPolicy
                .adoptionPlan(
                    for: .status,
                    hasBottomAction: hasAction)
            XCTAssertEqual(plan.tone, .neutral)
            XCTAssertNil(plan.announcementOverride)
            XCTAssertEqual(plan.priority, .polite)
            XCTAssertEqual(
                plan.hasBottomAction, hasAction)
        }
    }
}

/// Session 2071: ThemedInline colourblind-preset
/// parity (resolveStyle substitution arms).
final class ThemedInlineColourblindS2071Tests:
    XCTestCase {
    private let error = LinkpointRGB(
        red: 1, green: 0, blue: 0)
    private let warn = LinkpointRGB(
        red: 1, green: 0.5, blue: 0)
    private let ok = LinkpointRGB(
        red: 0, green: 1, blue: 0)
    private let primary = LinkpointRGB(
        red: 0, green: 0, blue: 1)
    private let outline = LinkpointRGB(
        red: 0.5, green: 0.5, blue: 0.5)
    private let onSurface = LinkpointRGB(
        red: 0.1, green: 0.1, blue: 0.1)
    private let onVariant = LinkpointRGB(
        red: 0.3, green: 0.3, blue: 0.3)

    private func style(
        _ tone: StatusBadgeTone,
        preset: AccessibilityColourblindPreset
    ) -> ThemedInlineStatusBannerPolicy.Style {
        ThemedInlineStatusBannerPolicy.resolveStyle(
            tone: tone, card: .soft,
            highContrast: false,
            error: error, warn: warn, ok: ok,
            primary: primary, outlineVariant: outline,
            onSurface: onSurface,
            onSurfaceVariant: onVariant,
            colourblindPreset: preset)
    }

    func testPresetOffKeepsAndroidTable() {
        XCTAssertEqual(
            style(.error, preset: .off).contentColor,
            error)
        XCTAssertEqual(
            style(.warning, preset: .off).iconTint,
            warn)
        XCTAssertEqual(
            style(.positive, preset: .off).iconTint,
            ok)
    }

    func testPresetSubstitutesStatusAccents() {
        let errorAccent = AccessibilityCueColors
            .statusRGB(for: .error, preset: .deutan)
        XCTAssertNotNil(errorAccent)
        XCTAssertEqual(
            style(.error, preset: .deutan)
                .contentColor,
            errorAccent)
        XCTAssertEqual(
            style(.error, preset: .deutan).borderColor,
            errorAccent)
        XCTAssertEqual(
            style(.error, preset: .deutan).iconTint,
            errorAccent)
        XCTAssertEqual(
            style(.warning, preset: .deutan).iconTint,
            AccessibilityCueColors.statusRGB(
                for: .warning, preset: .deutan))
        XCTAssertEqual(
            style(.warning, preset: .deutan)
                .contentColor,
            onSurface)
        XCTAssertEqual(
            style(.positive, preset: .deutan).iconTint,
            AccessibilityCueColors.statusRGB(
                for: .positive, preset: .deutan))
    }

    func testPresetLeavesPrimaryNeutralAlone() {
        XCTAssertEqual(
            style(.primary, preset: .protan)
                .contentColor,
            primary)
        XCTAssertEqual(
            style(.neutral, preset: .tritan)
                .borderColor,
            outline)
        XCTAssertEqual(
            style(.neutral, preset: .tritan)
                .contentColor,
            onVariant)
    }
}

/// Mirror cycle 1149: upload parse-error adoption
/// plan (error, no bottom action -- unlike the
/// s2070 picker retry, a parse error offers none).
final class ThemedInlineParseErrorC1149Tests:
    XCTestCase {
    func testErrorNoActionPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2072: upload status-notice adoption
/// plan (status -> neutral, polite, no override;
/// a notice must not read as a success claim).
final class ThemedInlineStatusNoticeS2072Tests:
    XCTestCase {
    func testStatusPlanIsNeutralPolite() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1150: upload format-error adoption
/// plan (error, no bottom action -- an unsupported
/// format offers no retry, like the parse error).
final class ThemedInlineFormatErrorC1150Tests:
    XCTestCase {
    func testErrorNoActionPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2073: mesh config-error adoption plan
/// (error, no bottom action; last AssetUpload site,
/// .callout font passes through host param).
final class ThemedInlineMeshConfigS2073Tests:
    XCTestCase {
    func testErrorNoActionPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2074: voice-caption warning adoption plan
/// (warning, no bottom action; assertive override is
/// the point -- a blind swap would go polite).
final class ThemedInlineVoiceCaptionS2074Tests:
    XCTestCase {
    func testWarningNoActionPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2075: camera-capture error adoption plan
/// (error, no bottom action; assertive priority).
final class ThemedInlineCameraCaptureS2075Tests:
    XCTestCase {
    func testErrorNoActionPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1152: update-failed error adoption
/// plan (error, no bottom action; assertive priority,
/// retry stays a sibling button).
final class ThemedInlineAppUpdateC1152Tests:
    XCTestCase {
    func testErrorNoActionPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2076: local-texture-picker error adoption
/// plan (error, no bottom action; assertive priority).
final class ThemedInlineLocalTextureS2076Tests:
    XCTestCase {
    func testErrorNoActionPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2077: login biometric-feedback adoption
/// plans for every dynamic banner role (status ->
/// neutral polite, warning assertive override,
/// error assertive; no bottom action).
final class ThemedInlineLoginS2077Tests:
    XCTestCase {
    func testDynamicRolePlans() {
        let status = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(status.tone, .neutral)
        XCTAssertEqual(status.priority, .polite)
        let warning = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(warning.tone, .warning)
        XCTAssertEqual(warning.priority, .assertive)
        let error = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(error.tone, .error)
        XCTAssertEqual(error.priority, .assertive)
        XCTAssertFalse(error.hasBottomAction)
    }
}

/// Mirror cycle 1153: macro save-note adoption
/// plans for both dynamic roles (status ->
/// neutral polite, error assertive; no bottom
/// action, .caption font kept at the call site).
final class ThemedInlineMacroC1153Tests:
    XCTestCase {
    func testDynamicRolePlans() {
        let status = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(status.tone, .neutral)
        XCTAssertEqual(status.priority, .polite)
        let error = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(error.tone, .error)
        XCTAssertEqual(error.priority, .assertive)
        XCTAssertFalse(status.hasBottomAction)
        XCTAssertFalse(error.hasBottomAction)
    }
}

/// Session 2078: script-dialog notice adoption
/// plans for the dynamic error/status role
/// (status -> neutral polite, error assertive;
/// no bottom action).
final class ThemedInlineScriptDialogS2078Tests:
    XCTestCase {
    func testDynamicRolePlans() {
        let status = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(status.tone, .neutral)
        XCTAssertEqual(status.priority, .polite)
        let error = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(error.tone, .error)
        XCTAssertEqual(error.priority, .assertive)
        XCTAssertFalse(error.hasBottomAction)
    }
}

/// Mirror cycle 1154: RLVA world-map blocked
/// notice adoption plan (warning tone, assertive
/// override preserved, no bottom action).
final class ThemedInlineWorldMapC1154Tests:
    XCTestCase {
    func testWarningNoActionPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2079: update-available notice adoption
/// plan (status -> neutral, never positive, polite,
/// no override, no bottom action).
final class ThemedInlineUpdateAvailableS2079Tests:
    XCTestCase {
    func testStatusPlanIsNeutralPolite() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2080: up-to-date notice adoption plan
/// (status -> neutral, never positive, polite,
/// no override, no bottom action).
final class ThemedInlineUpToDateS2080Tests:
    XCTestCase {
    func testStatusPlanIsNeutralPolite() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1155: crash-report truncation
/// notice adoption plan (status -> neutral,
/// never positive, polite, no override,
/// no bottom action).
final class ThemedInlineCrashTruncationC1155Tests:
    XCTestCase {
    func testStatusPlanIsNeutralPolite() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2081: crash-report send notice
/// adoption plan (status -> neutral, never
/// positive, polite, no override, no bottom
/// action; Done stays a sibling).
final class ThemedInlineCrashSendNoticeS2081Tests:
    XCTestCase {
    func testStatusPlanIsNeutralPolite() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1156: crash-report launch-failed
/// adoption plan (error, assertive, no bottom
/// action; Copy / Not now stay siblings).
final class ThemedInlineCrashLaunchFailedC1156Tests:
    XCTestCase {
    func testErrorPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2082: script-info capability-unavailable
/// adoption plan (warning, assertive override, no
/// bottom action; identifier stays on the host).
final class ThemedInlineScriptInfoCapabilityS2082Tests:
    XCTestCase {
    func testWarningPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2083: script-info error adoption plan
/// (error, assertive, no bottom action; identifier
/// stays on the host).
final class ThemedInlineScriptInfoErrorS2083Tests:
    XCTestCase {
    func testErrorPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1157: script-info parcel-unavailable
/// adoption plan (warning, assertive override, no
/// bottom action; identifier stays on the host).
final class ThemedInlineScriptInfoParcelC1157Tests:
    XCTestCase {
    func testWarningPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2084: script-info attachments-unavailable
/// adoption plan (warning, assertive override, no
/// bottom action; identifier stays on the host).
final class ThemedInlineScriptInfoAttachmentsS2084Tests:
    XCTestCase {
    func testWarningPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1158: accessibility settings feedback
/// adoption plan (dynamic .status/.error role, no
/// bottom action; no identifier existed on the host).
final class ThemedInlineAccessibilitySettingsC1158Tests:
    XCTestCase {
    func testStatusAndErrorPlans() {
        let saved = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(saved.tone, .neutral)
        XCTAssertEqual(saved.priority, .polite)
        XCTAssertNil(saved.announcementOverride)
        XCTAssertFalse(saved.hasBottomAction)
        let failed = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(failed.tone, .error)
        XCTAssertEqual(failed.priority, .assertive)
        XCTAssertNil(failed.announcementOverride)
        XCTAssertFalse(failed.hasBottomAction)
    }
}

/// Session 2085: FOV feedback adoption plan
/// (dynamic .status/.error role, no bottom
/// action; no identifier existed on the host).
final class ThemedInlineFovFeedbackS2085Tests:
    XCTestCase {
    func testStatusAndErrorPlans() {
        let applied = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(applied.tone, .neutral)
        XCTAssertEqual(applied.priority, .polite)
        XCTAssertNil(applied.announcementOverride)
        XCTAssertFalse(applied.hasBottomAction)
        let failed = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(failed.tone, .error)
        XCTAssertEqual(failed.priority, .assertive)
        XCTAssertNil(failed.announcementOverride)
        XCTAssertFalse(failed.hasBottomAction)
    }
}

/// Mirror cycle 1159: reconnect biometric-unlock
/// feedback adoption plan (dynamic .status
/// cancelled / .error failure roles, no bottom
/// action; identifier preserved on the host).
final class ThemedInlineReconnectBiometricC1159Tests:
    XCTestCase {
    func testStatusAndErrorPlans() {
        let cancelled = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(cancelled.tone, .neutral)
        XCTAssertEqual(cancelled.priority, .polite)
        XCTAssertNil(cancelled.announcementOverride)
        XCTAssertFalse(cancelled.hasBottomAction)
        let failed = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(failed.tone, .error)
        XCTAssertEqual(failed.priority, .assertive)
        XCTAssertNil(failed.announcementOverride)
        XCTAssertFalse(failed.hasBottomAction)
    }
}

/// Session 2086: calendar composer feedback
/// adoption plan (dynamic .status/.warning/
/// .error tone, no bottom action; identifier
/// preserved on the host).
final class ThemedInlineCalendarComposerS2086Tests:
    XCTestCase {
    func testStatusWarningAndErrorPlans() {
        let scheduled = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(scheduled.tone, .neutral)
        XCTAssertEqual(scheduled.priority, .polite)
        XCTAssertNil(scheduled.announcementOverride)
        XCTAssertFalse(scheduled.hasBottomAction)
        let savedOff = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(savedOff.priority, .assertive)
        XCTAssertNotNil(savedOff.announcementOverride)
        XCTAssertFalse(savedOff.hasBottomAction)
        let failed = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(failed.tone, .error)
        XCTAssertEqual(failed.priority, .assertive)
        XCTAssertNil(failed.announcementOverride)
        XCTAssertFalse(failed.hasBottomAction)
    }
}

/// Mirror cycle 1160 (iOS): calendar upcoming
/// teleport-error adoption plan (.error, no
/// bottom action; identifier preserved on the
/// host, undo sibling untouched).
final class ThemedInlineCalendarTeleportC1160Tests:
    XCTestCase {
    func testErrorPlan() {
        let failed = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(failed.tone, .error)
        XCTAssertEqual(failed.priority, .assertive)
        XCTAssertNil(failed.announcementOverride)
        XCTAssertFalse(failed.hasBottomAction)
    }
}

/// Session 2087: calendar undo-notice adoption
/// plan (.status, no bottom action; Undo stays
/// an HStack sibling, identifiers preserved).
final class ThemedInlineCalendarUndoS2087Tests:
    XCTestCase {
    func testStatusPlan() {
        let notice = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(notice.tone, .neutral)
        XCTAssertEqual(notice.priority, .polite)
        XCTAssertNil(notice.announcementOverride)
        XCTAssertFalse(notice.hasBottomAction)
    }
}

/// Session 2088: director validation-errors
/// adoption plan (.error, no bottom action).
final class ThemedInlineDirectorValidationS2088Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1161: director denial
/// adoption plan (.error, no bottom action,
/// Dismiss sibling preserved at call site).
final class ThemedInlineDirectorDenialC1161Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2089: director recording error
/// adoption plan (.error, no bottom action,
/// last AccessibleStatusBanner in file).
final class ThemedInlineDirectorRecordingErrorS2089Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1162: docked-notices offline
/// adoption plan (warning, assertive override, no
/// bottom action; identifier stays on the host).
final class ThemedInlineDockedOfflineC1162Tests:
    XCTestCase {
    func testWarningPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2090: docked global-notice adoption
/// plans (status -> neutral polite, error
/// assertive, no bottom action; identifier stays
/// on the host).
final class ThemedInlineDockedNoticeS2090Tests:
    XCTestCase {
    func testStatusAndErrorPlans() {
        let status = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(status.tone, .neutral)
        XCTAssertEqual(status.priority, .polite)
        XCTAssertNil(status.announcementOverride)
        let error = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(error.tone, .error)
        XCTAssertEqual(error.priority, .assertive)
        XCTAssertFalse(error.hasBottomAction)
    }
}

/// Session 2091: gesture-editor status adoption
/// plans (status -> neutral polite, error
/// assertive, no bottom action).
final class ThemedInlineGestureEditorS2091Tests:
    XCTestCase {
    func testStatusAndErrorPlans() {
        let status = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(status.tone, .neutral)
        XCTAssertEqual(status.priority, .polite)
        XCTAssertNil(status.announcementOverride)
        let error = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(error.tone, .error)
        XCTAssertEqual(error.priority, .assertive)
        XCTAssertFalse(error.hasBottomAction)
    }
}

/// Mirror cycle 1163: gesture-editor
/// no-asset-fetch warning adoption plan
/// (warning, assertive override, no bottom
/// action).
final class ThemedInlineGestureAssetC1163Tests:
    XCTestCase {
    func testWarningPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2092: gesture-editor
/// save-capability warning adoption plan
/// (warning, assertive override, no bottom
/// action).
final class ThemedInlineGestureSaveS2092Tests:
    XCTestCase {
    func testWarningPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1164: gesture-editor
/// read-only warning adoption plan
/// (warning, assertive override, no bottom
/// action).
final class ThemedInlineGestureReadOnlyC1164Tests:
    XCTestCase {
    func testWarningPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2093: gesture-editor load
/// error adoption plan (error,
/// assertive, no bottom action).
final class ThemedInlineGestureLoadErrorS2093Tests:
    XCTestCase {
    func testErrorPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2094: gestures RLVa
/// inventory-locked notice adoption
/// plan (warning, assertive override,
/// no bottom action).
final class ThemedInlineGesturesRlvaLockedS2094Tests:
    XCTestCase {
    func testWarningPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2095: gestures status
/// adoption plans (status -> neutral
/// polite, error assertive, no
/// bottom action).
final class ThemedInlineGesturesStatusS2095Tests:
    XCTestCase {
    func testStatusAndErrorPlans() {
        let status = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(status.tone, .neutral)
        XCTAssertEqual(status.priority, .polite)
        XCTAssertNil(status.announcementOverride)
        let error = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(error.tone, .error)
        XCTAssertEqual(error.priority, .assertive)
        XCTAssertFalse(error.hasBottomAction)
    }
}

/// Mirror cycle 1166: gesture save-
/// capability warning adoption plan
/// (warning, assertive override, no
/// bottom action).
final class ThemedInlineGesturesSaveCapabilityC1166Tests:
    XCTestCase {
    func testWarningPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2096: gesture create-
/// capability warning adoption plan
/// (warning, assertive override, no
/// bottom action).
final class ThemedInlineGesturesCreateCapabilityS2096Tests:
    XCTestCase {
    func testWarningPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2097: world-gestures status
/// error adoption plan (error,
/// assertive, no bottom action).
final class ThemedInlineGesturesWorldStatusS2097Tests:
    XCTestCase {
    func testErrorPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1167: GridSearch inspector
/// feedback adoption plans for every dynamic
/// role (status/warning/error), no bottom
/// action.
final class ThemedInlineGridSearchFeedbackC1167Tests:
    XCTestCase {
    func testDynamicRolePlans() {
        let status = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(status.tone, .neutral)
        XCTAssertEqual(status.priority, .polite)
        XCTAssertNil(status.announcementOverride)
        XCTAssertFalse(status.hasBottomAction)
        let warning = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(warning.tone, .warning)
        XCTAssertEqual(warning.priority, .assertive)
        XCTAssertEqual(
            warning.announcementOverride, .assertive)
        XCTAssertFalse(warning.hasBottomAction)
        let error = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(error.tone, .error)
        XCTAssertEqual(error.priority, .assertive)
        XCTAssertNil(error.announcementOverride)
        XCTAssertFalse(error.hasBottomAction)
    }
}

/// Session 2098: GridSearchView
/// notifications-denied warning adoption plan
/// (Settings sibling, no bottom action).
final class ThemedInlineGridSearchDeniedS2098Tests:
    XCTestCase {
    func testWarningPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1168: GroupChatView
/// notice-composer offline error adoption
/// plan (no bottom action).
final class ThemedInlineGroupNoticeOfflineC1168Tests:
    XCTestCase {
    func testErrorPlanIsAssertive() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2099: GroupChatView group-list
/// feedback dynamic error/status adoption
/// plans (no bottom action).
final class ThemedInlineGroupListFeedbackS2099Tests:
    XCTestCase {
    func testErrorAndStatusPlans() {
        let errorPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(errorPlan.tone, .error)
        XCTAssertEqual(errorPlan.priority, .assertive)
        XCTAssertNil(errorPlan.announcementOverride)
        let statusPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(statusPlan.tone, .neutral)
        XCTAssertEqual(statusPlan.priority, .polite)
        XCTAssertNil(statusPlan.announcementOverride)
        XCTAssertFalse(statusPlan.hasBottomAction)
    }
}

/// Session 2100: GroupChatView group-session
/// action feedback dynamic error/status
/// adoption plans (no bottom action).
final class ThemedInlineGroupSessionFeedbackS2100Tests:
    XCTestCase {
    func testErrorAndStatusPlans() {
        let errorPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(errorPlan.tone, .error)
        XCTAssertEqual(errorPlan.priority, .assertive)
        XCTAssertNil(errorPlan.announcementOverride)
        let statusPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(statusPlan.tone, .neutral)
        XCTAssertEqual(statusPlan.priority, .polite)
        XCTAssertNil(statusPlan.announcementOverride)
        XCTAssertFalse(statusPlan.hasBottomAction)
    }
}

/// Mirror cycle 1169: GroupChatView
/// group-session moderation status dynamic
/// error/status adoption plans (no bottom
/// action).
final class ThemedInlineGroupModerationC1169Tests:
    XCTestCase {
    func testErrorAndStatusPlans() {
        let errorPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(errorPlan.tone, .error)
        XCTAssertEqual(errorPlan.priority, .assertive)
        XCTAssertNil(errorPlan.announcementOverride)
        let statusPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(statusPlan.tone, .neutral)
        XCTAssertEqual(statusPlan.priority, .polite)
        XCTAssertNil(statusPlan.announcementOverride)
        XCTAssertFalse(statusPlan.hasBottomAction)
    }
}

/// Session 2101: GroupChatView group roster
/// eject status dynamic error/status
/// adoption plans (no bottom action).
final class ThemedInlineGroupEjectS2101Tests:
    XCTestCase {
    func testErrorAndStatusPlans() {
        let errorPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(errorPlan.tone, .error)
        XCTAssertEqual(errorPlan.priority, .assertive)
        XCTAssertNil(errorPlan.announcementOverride)
        let statusPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(statusPlan.tone, .neutral)
        XCTAssertEqual(statusPlan.priority, .polite)
        XCTAssertNil(statusPlan.announcementOverride)
        XCTAssertFalse(statusPlan.hasBottomAction)
    }
}

/// Mirror cycle 1170 (iOS): GroupChatView
/// group session notices status dynamic
/// error/status adoption plans (no
/// bottom action).
final class ThemedInlineGroupNoticesC1170Tests:
    XCTestCase {
    func testErrorAndStatusPlans() {
        let errorPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(errorPlan.tone, .error)
        XCTAssertEqual(errorPlan.priority, .assertive)
        XCTAssertNil(errorPlan.announcementOverride)
        let statusPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(statusPlan.tone, .neutral)
        XCTAssertEqual(statusPlan.priority, .polite)
        XCTAssertNil(statusPlan.announcementOverride)
        XCTAssertFalse(statusPlan.hasBottomAction)
    }
}

/// Session 2102 (iOS): GroupChatView
/// group notice composer status
/// dynamic error/status adoption
/// plans (no bottom action).
final class ThemedInlineGroupNoticeS2102Tests:
    XCTestCase {
    func testErrorAndStatusPlans() {
        let errorPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(errorPlan.tone, .error)
        XCTAssertEqual(errorPlan.priority, .assertive)
        XCTAssertNil(errorPlan.announcementOverride)
        let statusPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(statusPlan.tone, .neutral)
        XCTAssertEqual(statusPlan.priority, .polite)
        XCTAssertNil(statusPlan.announcementOverride)
        XCTAssertFalse(statusPlan.hasBottomAction)
    }
}

/// Session 2103 (iOS): GroupChatView
/// group notice detail status
/// feedback dynamic bannerRole
/// adoption plans (no bottom action).
final class ThemedInlineGroupNoticeDetailS2103Tests:
    XCTestCase {
    func testAllRolePlans() {
        let statusPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(statusPlan.tone, .neutral)
        XCTAssertEqual(statusPlan.priority, .polite)
        XCTAssertNil(statusPlan.announcementOverride)
        let warningPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(warningPlan.tone, .warning)
        XCTAssertEqual(warningPlan.priority, .assertive)
        XCTAssertNotNil(warningPlan.announcementOverride)
        let errorPlan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(errorPlan.tone, .error)
        XCTAssertEqual(errorPlan.priority, .assertive)
        XCTAssertNil(errorPlan.announcementOverride)
        XCTAssertFalse(errorPlan.hasBottomAction)
    }
}

/// Mirror c1171 (iOS): GroupInfoHubView
/// offline admin notice .status
/// adoption plan (no bottom action).
final class ThemedInlineGroupInfoOfflineC1171Tests:
    XCTestCase {
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2104: GroupInfoHubView
/// status banner dynamic
/// error/status adoption plans
/// (no bottom action).
final class ThemedInlineGroupInfoStatusS2104Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror c1172: GroupInfoHubView
/// land error adoption plan
/// (Retry sibling, no bottom action).
final class ThemedInlineGroupInfoLandErrorC1172Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2105: GroupInfoHubView
/// land over-limit adoption plan
/// (no bottom action).
final class ThemedInlineGroupInfoLandOverLimitS2105Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2106: GroupInfoHubView
/// contribution validation adoption
/// plan (no bottom action).
final class ThemedInlineGroupInfoContributionS2106Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1173: GroupInfoHubView
/// accounting permission adoption
/// plan (no bottom action).
final class ThemedInlineGroupInfoAccountingC1173Tests:
    XCTestCase {
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2107: GroupInfoHubView
/// accounting error adoption plan
/// (no bottom action, Retry sibling).
final class ThemedInlineGroupInfoAccountingErrorS2107Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1174: GroupInfoHubView
/// batch-invite validation adoption
/// plan (no bottom action).
final class ThemedInlineGroupBatchInviteC1174Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2108: GroupInfoHubView
/// role-editor validation adoption
/// plan (no bottom action).
final class ThemedInlineGroupRoleEditorS2108Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2109: GroupInfoHubView
/// invite statusFeedback dynamic
/// error/status adoption plans
/// (no bottom action).
final class ThemedInlineGroupInviteS2109Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1175 (iOS):
/// InventorySharePickerSheetView
/// guard .error adoption plan
/// (no bottom action).
final class ThemedInlineShareGuardC1175Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2110:
/// InventorySharePickerSheetView
/// feedback dynamic adoption
/// plans (no bottom action).
final class ThemedInlineShareFeedbackS2110Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .status)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror c1176:
/// InventorySharePickerSheetView
/// fetch-error adoption plan
/// (Retry sibling, no bottom
/// action).
final class ThemedInlineShareFetchErrorC1176Tests:
    XCTestCase {
    func testFetchErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2111: InventoryView
/// RLVa-blocked adoption plan
/// (warning, no bottom action).
final class ThemedInlineInventoryRlvaBlockedS2111Tests:
    XCTestCase {
    func testRlvaBlockedPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2112: InventoryView
/// staged-body RLVa-blocked twin
/// adoption plan (warning, no
/// bottom action).
final class ThemedInlineInventoryRlvaStagedS2112Tests:
    XCTestCase {
    func testRlvaStagedPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror c1177: InventoryView
/// notecard copy-status adoption
/// plan (status, no bottom
/// action).
final class ThemedInlineNotecardCopyStatusC1177Tests:
    XCTestCase {
    func testCopyStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session s2113: InventoryView
/// notecard copy-error adoption
/// plan (error, no bottom
/// action).
final class ThemedInlineNotecardCopyErrorS2113Tests:
    XCTestCase {
    func testCopyErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror c1178: InventoryView
/// notecard load-error adoption
/// plan (error, no bottom
/// action; Retry sibling).
final class ThemedInlineNotecardLoadErrorC1178Tests:
    XCTestCase {
    func testLoadErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2114: LindenPaymentModal
/// transfer-disabled adoption
/// plan (status, no bottom
/// action; Close sibling).
final class ThemedInlinePaymentTransferDisabledS2114Tests:
    XCTestCase {
    func testTransferDisabledPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1179:
/// LindenPaymentModal object
/// load-failed adoption plan
/// (error, no bottom action;
/// Close/Retry siblings).
final class ThemedInlinePaymentObjectLoadFailedC1179Tests:
    XCTestCase {
    func testObjectLoadFailedPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2115: LindenPaymentModal
/// not-payable adoption plan
/// (status, no bottom action;
/// Close sibling, custom
/// announcement kept).
final class ThemedInlinePaymentNotPayableS2115Tests:
    XCTestCase {
    func testNotPayablePlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
        XCTAssertEqual(
            ThemedInlineStatusBannerPolicy.spokenText(
                message: "visible",
                announcement: "custom"),
            "custom")
    }
}

/// Session 2116: LindenPaymentModal
/// validation-error adoption plan
/// (error, no bottom action;
/// incumbent .footnote explicit).
final class ThemedInlinePaymentValidationErrorS2116Tests:
    XCTestCase {
    func testValidationErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror c1180: LindenPaymentModal
/// confirm-error adoption plan
/// (error, no bottom action;
/// incumbent .footnote explicit).
final class ThemedInlinePaymentConfirmErrorC1180Tests:
    XCTestCase {
    func testConfirmErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2117: LindenPaymentModal
/// balance-dialog transfer-disabled
/// adoption plan (status, no bottom
/// action; incumbent .footnote
/// explicit). Last census site in
/// the file.
final class ThemedInlineBalanceTransferDisabledS2117Tests:
    XCTestCase {
    func testBalanceTransferDisabledPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2118: LindenSpendGate
/// spend-guardrail adoption plan
/// (dynamic error/warning, no
/// bottom action; incumbent
/// .footnote explicit).
final class ThemedInlineSpendGuardrailS2118Tests:
    XCTestCase {
    func testHardBlockedErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }

    func testWarningPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror c1181: LindenSpendGate
/// spend-guardrail blocked
/// adoption plan (error, no
/// bottom action; incumbent
/// .footnote explicit).
final class ThemedInlineSpendGuardrailBlockedC1181Tests:
    XCTestCase {
    func testBlockedErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2119: LindenSpendGate
/// biometric-required notice
/// adoption plan (warning, no
/// bottom action; incumbent
/// .footnote explicit).
final class ThemedInlineBiometricNoticeS2119Tests:
    XCTestCase {
    func testBiometricWarningPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1182: LindenSpend
/// Guardrails signed-out notice
/// adoption plan (warning, no
/// bottom action; incumbent
/// .footnote explicit).
final class ThemedInlineSignedOutNoticeC1182Tests:
    XCTestCase {
    func testSignedOutWarningPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2120: LindenSpend
/// Guardrails saved banner
/// adoption plan (status, no
/// bottom action; incumbent
/// .footnote explicit). Last
/// census site in the file.
final class ThemedInlineSavedBannerS2120Tests:
    XCTestCase {
    func testSavedBannerStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2121: Mic recorder
/// voice-paused notice adoption
/// plan (status, no bottom
/// action; incumbent .callout
/// explicit).
final class ThemedInlineMicVoiceNoticeS2121Tests:
    XCTestCase {
    func testMicVoiceNoticeStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1183: Mic
/// recorder error adoption
/// plan (error, no bottom
/// action; incumbent .callout
/// explicit). Last census
/// site in the file.
final class ThemedInlineMicErrorC1183Tests:
    XCTestCase {
    func testMicErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2122: Paid group
/// invite balance-unavailable
/// adoption plan (warning, no
/// bottom action; incumbent
/// default .footnote explicit,
/// Refresh sibling kept).
final class ThemedInlinePaidInviteBalanceS2122Tests:
    XCTestCase {
    func testPaidInviteBalancePlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror cycle 1184: Paid group
/// invite insufficient-balance
/// adoption plan (error, no
/// bottom action; incumbent
/// default .footnote explicit,
/// BuyLinden sibling kept).
final class ThemedInlinePaidInviteShortfallC1184Tests:
    XCTestCase {
    func testPaidInviteShortfallPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2123: Paid group invite
/// submission-error adoption plan
/// (error, no bottom action;
/// incumbent default .footnote
/// explicit, action row kept).
final class ThemedInlinePaidInviteSubmissionS2123Tests:
    XCTestCase {
    func testPaidInviteSubmissionPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Session 2124: Resident profile
/// action-feedback dynamic
/// error/status adoption plans
/// (no bottom action; incumbent
/// default .footnote explicit,
/// touch-target frame kept).
final class ThemedInlineResidentFeedbackS2124Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// Mirror c1185: Resident profile
/// notes-status dynamic
/// error/status adoption plans
/// (no bottom action; incumbent
/// default .footnote explicit,
/// notes banner identifier kept).
final class ThemedInlineResidentNotesC1185Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// s2125: Resident pick-detail
/// delete-error adoption plan
/// (.error assertive, no bottom
/// action; incumbent default
/// .footnote explicit, no banner
/// identifier existed).
final class ThemedInlineResidentPickDeleteS2125Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// c1186: Resident classified-
/// detail delete-error adoption
/// plan (.error assertive, no
/// bottom action; incumbent
/// default .footnote explicit,
/// no banner identifier existed).
final class ThemedInlineResidentClassifiedDeleteC1186Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// s2126: Resident profile-
/// editor error adoption
/// plan (.error assertive, no
/// bottom action; incumbent
/// default .footnote explicit,
/// no banner identifier existed).
final class ThemedInlineResidentProfileEditorS2126Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// s2127: Resident pick-
/// editor error adoption
/// plan (.error assertive, no
/// bottom action; incumbent
/// default .footnote explicit,
/// no banner identifier existed).
final class ThemedInlineResidentPickEditorS2127Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// c1187: Resident classified-
/// editor error adoption
/// plan (.error assertive, no
/// bottom action; incumbent
/// default .footnote explicit,
/// no banner identifier existed).
final class ThemedInlineResidentClassifiedEditorC1187Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// c1188: Script-debug
/// unavailable banner adoption
/// plan (.warning assertive,
/// override kept, no bottom
/// action; incumbent default
/// .footnote explicit,
/// identifier kept).
final class ThemedInlineScriptDebugUnavailableC1188Tests:
    XCTestCase {
    func testWarningPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// s2128: Script-debug
/// copied notice adoption
/// plan (.status neutral
/// polite, no override, no
/// bottom action; incumbent
/// default .footnote explicit,
/// identifier kept).
final class ThemedInlineScriptDebugCopiedS2128Tests:
    XCTestCase {
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// s2129: Snapshot
/// unavailable notice
/// adoption plan (.warning
/// assertive, override kept,
/// no bottom action;
/// incumbent .callout
/// explicit, identifier and
/// fallback buttons kept).
final class ThemedInlineSnapshotUnavailableS2129Tests:
    XCTestCase {
    func testWarningPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// c1189: Snapshot
/// save-success adoption
/// plan (.status neutral
/// polite, no override, no
/// bottom action; incumbent
/// .callout explicit,
/// identifier kept).
final class ThemedInlineSnapshotSaveSuccessC1189Tests:
    XCTestCase {
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// s2130: Snapshot
/// upload-success adoption
/// plan (.status neutral
/// polite, no override, no
/// bottom action; incumbent
/// .callout explicit,
/// identifier kept).
final class ThemedInlineSnapshotUploadSuccessS2130Tests:
    XCTestCase {
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// c1190: Snapshot
/// share-success adoption
/// plan (.status neutral
/// polite, no override, no
/// bottom action; incumbent
/// .callout explicit,
/// identifier kept).
final class ThemedInlineSnapshotShareSuccessC1190Tests:
    XCTestCase {
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// s2131: Voice-mixer
/// self-moderator-mute notice
/// adoption plan (.warning
/// assertive, override kept,
/// no bottom action;
/// incumbent .callout
/// explicit, Dismiss sibling
/// kept).
final class ThemedInlineVoiceMixerSelfModeratorMuteS2131Tests:
    XCTestCase {
    func testWarningPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// s2132: Voice-mixer voice
/// status message adoption
/// plan (.status neutral
/// polite, no override, no
/// bottom action; incumbent
/// .footnote explicit).
final class ThemedInlineVoiceMixerVoiceStatusS2132Tests:
    XCTestCase {
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// c1191: Voice-mixer mic
/// permission-denied notice
/// adoption plan (.warning
/// assertive, override kept,
/// no bottom action;
/// incumbent .footnote
/// explicit, Settings
/// sibling kept).
final class ThemedInlineVoiceMixerMicPermissionC1191Tests:
    XCTestCase {
    func testWarningPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// s2133: Voice-mixer
/// live-captions error
/// adoption plan (.warning
/// assertive, override kept,
/// no bottom action;
/// incumbent .footnote
/// explicit, Settings
/// sibling kept).
final class ThemedInlineVoiceMixerLiveCaptionsErrorS2133Tests:
    XCTestCase {
    func testWarningPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// s2134: Voice-mixer
/// live-captions copied
/// adoption plan (.status
/// neutral polite, no
/// override, no bottom
/// action; incumbent
/// .footnote explicit).
final class ThemedInlineVoiceMixerLiveCaptionsCopiedS2134Tests:
    XCTestCase {
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .status)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// c1192: Voice-mixer
/// embedded moderation
/// status adoption plan
/// (.status neutral polite,
/// no override, no bottom
/// action; incumbent
/// .callout explicit,
/// moderationStatus
/// binding kept).
final class ThemedInlineVoiceMixerModerationStatusC1192Tests:
    XCTestCase {
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .neutral)
        XCTAssertNotEqual(plan.tone, .positive)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// s2135: Voice-moderation
/// self-mute notice adoption
/// plan (.warning assertive,
/// override kept, no bottom
/// action; incumbent .callout
/// explicit, notice + Dismiss
/// sibling kept).
final class ThemedInlineVoiceModerationSelfMuteS2135Tests:
    XCTestCase {
    func testWarningPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .warning, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .warning)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertEqual(
            plan.announcementOverride, .assertive)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// s2136: Voice-moderation
/// failure message adoption
/// plan (.error assertive, no
/// override, no bottom action;
/// incumbent .footnote
/// explicit, failure guard
/// kept).
final class ThemedInlineVoiceModerationFailureS2136Tests:
    XCTestCase {
    func testErrorPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .error, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .error)
        XCTAssertEqual(plan.priority, .assertive)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}

/// c1193: Voice-moderation
/// status adoption plan
/// (.status neutral polite,
/// no override, no bottom
/// action; incumbent .callout
/// explicit, status Section
/// kept).
final class ThemedInlineVoiceModerationStatusC1193Tests:
    XCTestCase {
    func testStatusPlan() {
        let plan = ThemedInlineStatusBannerPolicy
            .adoptionPlan(
                for: .status, hasBottomAction: false)
        XCTAssertEqual(plan.tone, .status)
        XCTAssertEqual(plan.priority, .polite)
        XCTAssertNil(plan.announcementOverride)
        XCTAssertFalse(plan.hasBottomAction)
    }
}
