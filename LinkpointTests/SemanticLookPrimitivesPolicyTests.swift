// XCTest goldens for SemanticLookPrimitivesPolicy.swift
// (mirror cycle 544, Android PR #345 semantic look
// primitives + canonical layout token sync).
// UNVERIFIED-ON-APPLE: no Xcode on this VM; goldens
// cross-checked by python replica.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SemanticLookPrimitivesPolicyTests: XCTestCase {
    private typealias P = SemanticLookPrimitivesPolicy

    func testCanonicalTableCountsAndMissingPacks() {
        XCTAssertEqual(P.canonicalLooks.count, 14)
        XCTAssertEqual(
            Set(P.canonicalLooks.map(\.key)).count, 14
        )
        XCTAssertEqual(P.canonicalPacksMissingOnIOS,
                       ["swiss", "brutalist",
                        "skeuomorph", "cyberpunk"])
        // 10 canonical on iOS + 7 extension = 17 shipped.
        XCTAssertEqual(LayoutPacks.all.count, 17)
        for pack in P.canonicalPacksMissingOnIOS {
            XCTAssertFalse(
                LayoutPacks.all.contains { $0.key == pack }
            )
        }
    }

    func testPr345TokenSyncValues() {
        let swiss = P.canonicalLook(forKey: "swiss")
        XCTAssertEqual(swiss?.head, .stack)
        XCTAssertEqual(swiss?.card, .rule)
        XCTAssertEqual(swiss?.seg, .text)
        XCTAssertEqual(swiss?.chips, false)
        XCTAssertEqual(swiss?.gap, 16)
        let brutalist = P.canonicalLook(forKey: "brutalist")
        XCTAssertEqual(brutalist?.seg, .text)
        XCTAssertEqual(brutalist?.chips, false)
        XCTAssertEqual(brutalist?.gap, 4)
        XCTAssertEqual(
            P.canonicalLook(forKey: "cyberpunk")?.gap, 4
        )
        XCTAssertTrue(P.metroUseVoidBackground)
        let win95 = P.canonicalLook(forKey: "win95")
        XCTAssertEqual(win95?.head, .titlebar)
        XCTAssertEqual(win95?.card, .bevel)
        XCTAssertEqual(win95?.seg, .fill)
        XCTAssertEqual(win95?.chips, false)
        XCTAssertEqual(win95?.gap, 8)
        XCTAssertEqual(
            P.canonicalLook(forKey: "press")?.measure, 520
        )
    }

    func testRetroOsAliasResolution() {
        XCTAssertEqual(P.resolveCanonicalKey("retro_os"),
                       "win95")
        XCTAssertEqual(P.canonicalLook(forKey: "retro_os"),
                       P.canonicalLook(forKey: "win95"))
        XCTAssertTrue(P.isCanonical("retro_os"))
        XCTAssertTrue(P.isCanonical("win95"))
        XCTAssertTrue(P.isCanonical("art_deco"))
        XCTAssertFalse(P.isCanonical("unknown"))
        XCTAssertFalse(P.isCanonical(nil))
        XCTAssertFalse(P.isCanonical(""))
        XCTAssertFalse(P.isCanonical("  "))
        XCTAssertNil(P.resolveCanonicalKey("polished"))
    }

    func testLayoutKeyAliasesResolveToShippedPacks() {
        // Session 1452: the full Android ALIASES table
        // (16 entries) resolves through LayoutPacks.byKey;
        // before, a stored alias fell back to polished.
        XCTAssertEqual(P.canonicalAliases.count, 16)
        let hyphenated: [String: String] = [
            "retro-os": "win95",
            "frutiger-aero": "frutiger_aero",
            "art-deco": "rule_rail",
            "modern-glass": "liquid_glass",
            "windows-phone-metro": "metro",
            "ink-terminal-modern": "terminal",
            "psp-xmb": "psp_xmb",
            "mac-aqua": "mac_aqua",
        ]
        for (alias, target) in hyphenated {
            XCTAssertEqual(P.canonicalAliases[alias], target)
            XCTAssertEqual(LayoutPacks.byKey(alias).key, target)
        }
        for (alias, target) in P.canonicalAliases {
            XCTAssertEqual(LayoutPacks.byKey(alias).key, target)
            XCTAssertTrue(
                LayoutPacks.all.contains { $0.key == target }
            )
        }
        // Direct keys, unknown, blank and nil keep the
        // existing contract.
        XCTAssertEqual(LayoutPacks.byKey("metro").key, "metro")
        XCTAssertEqual(
            LayoutPacks.byKey("unknown").key,
            LayoutPacks.default.key
        )
        XCTAssertEqual(
            LayoutPacks.byKey("").key,
            LayoutPacks.default.key
        )
        XCTAssertEqual(
            LayoutPacks.byKey(nil).key,
            LayoutPacks.default.key
        )
    }

    func testListSpacingVerbatim() {
        func spacing(_ card: CardStyle, _ gap: Double)
            -> Double {
            P.listSpacing(for: LayoutLook(
                head: .stack, card: card, seg: .fill,
                chips: true, gap: gap
            ))
        }
        XCTAssertEqual(spacing(.box, 8), 10)
        XCTAssertEqual(spacing(.box, 9), 11)
        XCTAssertEqual(spacing(.box, 16), 12)
        XCTAssertEqual(spacing(.chamfer, 4), 12)
        XCTAssertEqual(spacing(.cap, 6), 12)
        XCTAssertEqual(spacing(.rule, 16), 12)
        XCTAssertEqual(spacing(.quiet, 0), 14)
        XCTAssertEqual(spacing(.flat, 2), 14)
        XCTAssertEqual(spacing(.tonal, 10), 14)
        XCTAssertEqual(spacing(.soft, 11), 14)
        XCTAssertEqual(spacing(.soft, 10), 12)
        XCTAssertEqual(spacing(.crt, 10), 12)
        XCTAssertEqual(spacing(.bevel, 8), 12)
        XCTAssertEqual(spacing(.gloss, 11), 14)
        XCTAssertEqual(spacing(.frosted, 10), 12)
    }

    func testCardChromeAccentRulesElevation() {
        let cap = P.cardChrome(
            look: P.canonicalLook(forKey: "lcars")!,
            cornerMedium: 20, borderWidth: 0,
            clickable: false
        )
        XCTAssertEqual(cap.accentBarWidth, 10)
        XCTAssertTrue(cap.leadingCornersSquare)
        XCTAssertFalse(cap.hasBorder)
        XCTAssertEqual(cap.contentLeadingInset, 10)
        XCTAssertNil(cap.minimumHeight)
        XCTAssertFalse(cap.isButton)

        let flat = P.cardChrome(
            look: P.canonicalLook(forKey: "metro")!,
            cornerMedium: 0, borderWidth: 0,
            clickable: true
        )
        XCTAssertEqual(flat.accentBarWidth, 4)
        XCTAssertNil(flat.cornerRadius)
        XCTAssertEqual(flat.minimumHeight, 48)
        XCTAssertTrue(flat.isButton)

        let rule = P.cardChrome(
            look: P.canonicalLook(forKey: "swiss")!,
            cornerMedium: 2, borderWidth: 1,
            clickable: false
        )
        XCTAssertEqual(rule.topRuleWidth, 1)
        XCTAssertEqual(rule.bottomRuleWidth, 0)
        XCTAssertTrue(rule.hasBorder)

        let quiet = P.cardChrome(
            look: P.canonicalLook(forKey: "press")!,
            cornerMedium: 2, borderWidth: 1,
            clickable: false
        )
        XCTAssertEqual(quiet.bottomRuleWidth, 1)
        XCTAssertEqual(quiet.topRuleWidth, 0)

        // liquid_glass is FROSTED: elevation 6.
        let frosted = P.cardChrome(
            look: P.canonicalLook(forKey: "liquid_glass")!,
            cornerMedium: 22, borderWidth: 1,
            clickable: false
        )
        XCTAssertEqual(frosted.elevation, 6)
        XCTAssertTrue(frosted.hasBorder)
        // win95 is sharp BEVEL: square, flat, and
        // borderless even at the pack border width.
        let bevel = P.cardChrome(
            look: P.canonicalLook(forKey: "win95")!,
            cornerMedium: 0, borderWidth: 1.5,
            clickable: false
        )
        XCTAssertEqual(bevel.elevation, 0)
        XCTAssertFalse(bevel.hasBorder)
        XCTAssertNil(bevel.cornerRadius)
        // Non-sharp bevel (skeuomorph family) keeps
        // its border and 2 pt elevation; gloss 4.
        let roundedBevel = P.cardChrome(
            look: P.canonicalLook(forKey: "skeuomorph")!,
            cornerMedium: 12, borderWidth: 1,
            clickable: false
        )
        XCTAssertEqual(roundedBevel.elevation, 2)
        XCTAssertTrue(roundedBevel.hasBorder)
        let gloss = P.cardChrome(
            look: P.canonicalLook(forKey: "frutiger_aero")!,
            cornerMedium: 14, borderWidth: 1,
            clickable: false
        )
        XCTAssertEqual(gloss.elevation, 4)
        let crt = P.cardChrome(
            look: P.canonicalLook(forKey: "pipboy")!,
            cornerMedium: 3, borderWidth: 1.5,
            clickable: false
        )
        XCTAssertEqual(crt.cornerRadius, 3)
        XCTAssertTrue(crt.hasBorder)
        XCTAssertEqual(crt.elevation, 0)
    }

    func testCardChromeHiddenAccentInsetsZero() {
        // Defect not copied: Android pads content by the
        // bar width even when the bar is transparent.
        let hidden = P.cardChrome(
            look: P.canonicalLook(forKey: "lcars")!,
            cornerMedium: 20, borderWidth: 0,
            clickable: false, accentVisible: false
        )
        XCTAssertEqual(hidden.accentBarWidth, 10)
        XCTAssertEqual(hidden.contentLeadingInset, 0)
        let borderless = P.cardChrome(
            look: P.canonicalLook(forKey: "swiss")!,
            cornerMedium: 2, borderWidth: 1,
            clickable: false, useDefaultBorder: false
        )
        XCTAssertFalse(borderless.hasBorder)
    }

    func testContentColumnMeasureAndSpacing() {
        let press = P.contentColumn(
            look: P.canonicalLook(forKey: "press")!
        )
        XCTAssertEqual(press.maximumWidth, 520)
        XCTAssertEqual(press.spacing, 14)
        XCTAssertTrue(press.centered)
        let terminal = P.contentColumn(
            look: P.canonicalLook(forKey: "terminal")!
        )
        XCTAssertNil(terminal.maximumWidth)
        XCTAssertEqual(terminal.spacing, 11)
        let overridden = P.contentColumn(
            look: P.canonicalLook(forKey: "press")!,
            spacingOverride: 6
        )
        XCTAssertEqual(overridden.spacing, 6)
        // Sanitised overrides/measures never collapse.
        let bad = P.contentColumn(
            look: LayoutLook(head: .stack, card: .box,
                             seg: .fill, chips: true, gap: 8,
                             measure: -10),
            spacingOverride: .nan
        )
        XCTAssertNil(bad.maximumWidth)
        XCTAssertEqual(bad.spacing, 10)
    }

    func testSegmentedBarDispatchesOnSegStyle() {
        func bar(_ key: String, lcars: Bool = false,
                 hide: Bool = true) -> P.SegmentedBar {
            P.segmentedBar(
                look: P.canonicalLook(forKey: key)!,
                isLcarsChrome: lcars, hideOnLcars: hide,
                scrollable: false, uppercaseLabels: true
            )
        }
        let fill = bar("terminal")
        XCTAssertEqual(fill.outerHorizontalPadding, 8)
        XCTAssertEqual(fill.outerVerticalPadding, 4)
        XCTAssertEqual(fill.innerPadding, 4)
        XCTAssertEqual(fill.itemSpacing, 4)
        XCTAssertTrue(fill.containerBordered)
        XCTAssertFalse(fill.selectedUnderline)
        XCTAssertFalse(fill.scrollable)

        let pivot = bar("metro")
        XCTAssertEqual(pivot.outerHorizontalPadding, 12)
        XCTAssertEqual(pivot.outerVerticalPadding, 2)
        XCTAssertEqual(pivot.itemSpacing, 16)
        XCTAssertTrue(pivot.scrollable)
        XCTAssertTrue(pivot.displayLowercase)
        XCTAssertTrue(pivot.accessibilityLabelKeepsCase)
        XCTAssertTrue(pivot.selectedUnderline)
        XCTAssertFalse(pivot.uppercaseLabels)

        let text = bar("swiss")
        XCTAssertEqual(text.outerVerticalPadding, 0)
        XCTAssertEqual(text.itemSpacing, 8)
        XCTAssertTrue(text.selectedUnderline)
        XCTAssertFalse(text.containerBordered)
        XCTAssertTrue(text.uppercaseLabels)

        for style in [fill, pivot, text] {
            XCTAssertEqual(style.minimumItemHeight, 48)
            XCTAssertEqual(style.minimumItemWidth, 64)
            XCTAssertFalse(style.hidden)
        }
        XCTAssertTrue(bar("lcars", lcars: true).hidden)
        XCTAssertFalse(
            bar("lcars", lcars: true, hide: false).hidden
        )
    }

    func testThreadSwitcherChipsGating() {
        let chipsOn = P.canonicalLook(forKey: "terminal")!
        let chipsOff = P.canonicalLook(forKey: "brutalist")!
        XCTAssertEqual(
            P.threadSwitcher(look: chipsOn, threadCount: 3),
            .chipStrip
        )
        // Defect not copied: chips-off keeps a switcher.
        XCTAssertEqual(
            P.threadSwitcher(look: chipsOff, threadCount: 3),
            .listFallback
        )
        XCTAssertEqual(
            P.threadSwitcher(look: chipsOn, threadCount: 0),
            .hidden
        )
        XCTAssertEqual(
            P.threadSwitcher(look: chipsOff, threadCount: 0),
            .hidden
        )
    }
}

// Session 1744: Press reading-measure caller inputs
// (Android b604bd00). The chat modifier resolves
// theme.layout.semanticLook through contentColumn, so
// pin that exact path: Press caps at 520, other packs
// stay full width.
final class PressChatReadingMeasureTests: XCTestCase {
    private typealias P = SemanticLookPrimitivesPolicy

    func testPressPackResolves520Measure() {
        let column = P.contentColumn(
            look: LayoutPacks.press.semanticLook
        )
        XCTAssertEqual(column.maximumWidth, 520)
        XCTAssertTrue(column.centered)
    }

    func testNonPressPacksStayFullWidth() {
        for pack in [LayoutPacks.polished,
                     LayoutPacks.terminal,
                     LayoutPacks.lcars,
                     LayoutPacks.metro] {
            XCTAssertNil(
                P.contentColumn(
                    look: pack.semanticLook
                ).maximumWidth,
                pack.key
            )
        }
    }

    func testMeasureIsInertAtPhoneWidth() {
        let measure = P.contentColumn(
            look: LayoutPacks.press.semanticLook
        )
        .maximumWidth ?? 0
        XCTAssertEqual(min(390, measure), 390)
        XCTAssertEqual(min(1024, measure), 520)
        XCTAssertEqual((1024 - measure) / 2, 252)
    }
}

final class SheetChromeAdaptationPolicyTests: XCTestCase {
    private func look(
        _ head: HeadStyle, _ card: CardStyle
    ) -> LayoutLook {
        LayoutLook(head: head, card: card, seg: .fill,
                   chips: true, gap: 6)
    }

    func testDesktopAdaptationDefaultsVerbatim() {
        let d = DesktopAdaptation.default
        XCTAssertEqual(d.windowChrome.titleBarHeight, 26)
        XCTAssertEqual(d.windowChrome.headerStyle,
                       .standard)
        XCTAssertEqual(d.windowChrome.cornerStyle,
                       .rounded)
        XCTAssertEqual(d.windowChrome.panelRadius, 10)
        XCTAssertEqual(d.windowChrome.controlRadius, 8)
        XCTAssertEqual(d.windowChrome.borderWidth, 1)
        XCTAssertTrue(d.windowChrome.shadow.enabled)
        XCTAssertEqual(d.windowChrome.shadow.offsetY, 14)
        XCTAssertEqual(d.windowChrome.shadow.blurRadius,
                       36)
        XCTAssertEqual(d.menuBar.height, 28)
        XCTAssertEqual(d.menuBar.fontSize, 11)
        XCTAssertEqual(d.menuBar.letterSpacingEm, 0.06,
                       accuracy: 0.0001)
        XCTAssertEqual(d.menuBar.textTransform,
                       .uppercase)
        XCTAssertEqual(d.taskbar.height, 40)
        XCTAssertEqual(d.taskbar.dockAlignment, .left)
        XCTAssertEqual(d.cameraHud.panelRadius, 10)
        XCTAssertEqual(d.sweep.elbowWidth, 30)
        XCTAssertEqual(d.sweep.titleCapRadius, 10)
        XCTAssertEqual(d.sweep.accentBand, .primary)
        XCTAssertTrue(d.sweep.showElbowBar)
        XCTAssertEqual(
            DesktopHeaderStyle.allCases.count, 8
        )
        XCTAssertEqual(
            DesktopCornerStyle.allCases.count, 4
        )
    }

    func testSweepDeskExcludesChamfer() {
        XCTAssertTrue(SheetChromeAdaptationPolicy
            .isSweepDesk(
                look: look(.sweep, .cap),
                navChrome: .lcarsSplitFrame))
        XCTAssertFalse(SheetChromeAdaptationPolicy
            .isSweepDesk(
                look: look(.sweep, .chamfer),
                navChrome: .lcarsSplitFrame))
        XCTAssertFalse(SheetChromeAdaptationPolicy
            .isSweepDesk(
                look: look(.stack, .cap),
                navChrome: .lcarsSplitFrame))
    }

    func testSheetPlanTouchFloorsAndBadge() {
        let lcars = SheetChromeAdaptationPolicy.plan(
            look: look(.sweep, .cap), isActive: true,
            navChrome: .lcarsSplitFrame
        )
        XCTAssertTrue(lcars.isSweepDesk)
        XCTAssertTrue(lcars.elbowBadgeVisible)
        XCTAssertEqual(lcars.elbowBadgeLabel, "LCARS")
        XCTAssertEqual(lcars.headerHeight, 44)
        XCTAssertEqual(lcars.actionButtonSize, 44)
        XCTAssertEqual(lcars.actionButtonStyle, .pill)
        XCTAssertEqual(lcars.borderWidth, 2)
        XCTAssertEqual(lcars.headerLeadingPadding, 0)
        let idle = SheetChromeAdaptationPolicy.plan(
            look: look(.sweep, .cap), isActive: false,
            navChrome: .lcarsSplitFrame
        )
        XCTAssertEqual(idle.elbowBadgeLabel, "SYS")
        let cyber = SheetChromeAdaptationPolicy.plan(
            look: look(.sweep, .chamfer), isActive: true
        )
        XCTAssertFalse(cyber.elbowBadgeVisible)
        XCTAssertEqual(cyber.actionButtonStyle,
                       .outlined)
        XCTAssertEqual(cyber.actionButtonCornerRadius, 8)
        XCTAssertEqual(cyber.headerLeadingPadding, 9)
    }

    func testActionButtonAlphaKeepsPreferredWhenClear() {
        let alpha = SheetChromeAdaptationPolicy
            .actionButtonAlpha(
                foreground: .white, background: .black
            )
        XCTAssertEqual(alpha, 0.85, accuracy: 0.0001)
    }

    func testActionButtonAlphaRaisesToMeetAA() {
        let fg = LinkpointRGB(
            red: 0.45, green: 0.45, blue: 0.45
        )
        let alpha = SheetChromeAdaptationPolicy
            .actionButtonAlpha(
                foreground: fg, background: .white
            )
        XCTAssertGreaterThan(alpha, 0.85)
        XCTAssertLessThanOrEqual(alpha, 1)
        let composited = ColorContrast.blend(
            .white, fg, fraction: alpha
        )
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                composited, .white
            ),
            ColorContrast.wcagAAText - 0.01
        )
    }

    func testActionButtonAlphaOpaqueWhenImpossible() {
        let alpha = SheetChromeAdaptationPolicy
            .actionButtonAlpha(
                foreground: .white, background: .white
            )
        XCTAssertEqual(alpha, 1, accuracy: 0.0001)
    }

    func testTitlebarBevelActionGrammar1770() {
        // Android LookResolver L1670-1704 verbatim:
        // titlebar bevel 28 visual / 0 radius / 0
        // border / window-surface fill / opaque;
        // sweep pill and plain outlined stay 24 / 1.
        let win95 = SheetChromeAdaptationPolicy.plan(
            look: look(.titlebar, .bevel), isActive: true,
            shadowPolicy: .bevel
        )
        XCTAssertEqual(win95.actionButtonStyle, .bevel)
        XCTAssertEqual(win95.actionButtonVisualSize, 28)
        XCTAssertEqual(win95.actionButtonSize, 44)
        XCTAssertEqual(win95.actionButtonCornerRadius, 0)
        XCTAssertEqual(win95.actionButtonBorderWidth, 0)
        XCTAssertTrue(win95.actionButtonUseBevel)
        XCTAssertTrue(
            win95.actionButtonBackgroundIsWindowSurface
        )
        XCTAssertTrue(win95.actionButtonAlphaIsOpaque)
        let lcars = SheetChromeAdaptationPolicy.plan(
            look: look(.sweep, .cap), isActive: true,
            navChrome: .lcarsSplitFrame
        )
        XCTAssertEqual(lcars.actionButtonStyle, .pill)
        XCTAssertEqual(lcars.actionButtonVisualSize, 24)
        XCTAssertEqual(lcars.actionButtonBorderWidth, 1)
        XCTAssertFalse(lcars.actionButtonUseBevel)
        XCTAssertFalse(
            lcars.actionButtonBackgroundIsWindowSurface
        )
        XCTAssertFalse(lcars.actionButtonAlphaIsOpaque)
        let plain = SheetChromeAdaptationPolicy.plan(
            look: look(.stack, .soft), isActive: true
        )
        XCTAssertEqual(plain.actionButtonStyle, .outlined)
        XCTAssertEqual(plain.actionButtonVisualSize, 24)
        XCTAssertEqual(plain.actionButtonBorderWidth, 1)
        XCTAssertFalse(plain.actionButtonUseBevel)
    }
}

final class DesktopAdaptationPaletteTable1765Tests: XCTestCase {
    func testPaletteTableCoverage() {
        XCTAssertEqual(DesktopAdaptation.paletteKeys.count, 64)
        XCTAssertEqual(
            Set(DesktopAdaptation.paletteKeys).count, 64
        )
        XCTAssertTrue(
            DesktopAdaptation.paletteKeys.contains("lcars")
        )
        XCTAssertTrue(
            DesktopAdaptation.paletteKeys.contains("retro_os")
        )
    }

    func testLcarsVariant() {
        let a = DesktopAdaptation.forPaletteKey("lcars")
        XCTAssertEqual(a.windowChrome.headerStyle, .lcarsElbow)
        XCTAssertEqual(a.windowChrome.cornerStyle, .pill)
        XCTAssertEqual(a.windowChrome.titleBarHeight, 28)
        XCTAssertEqual(a.windowChrome.panelRadius, 22)
        XCTAssertEqual(a.windowChrome.controlRadius, 999)
        XCTAssertTrue(a.sweep.showElbowBar)
        XCTAssertEqual(a.sweep.elbowWidth, 36)
        XCTAssertEqual(
            DesktopAdaptation.forPaletteKey("lcars_blue"), a
        )
        XCTAssertEqual(
            DesktopAdaptation.forPaletteKey("lcars_picard"), a
        )
    }

    func testSpotVariants() {
        let ink = DesktopAdaptation.forPaletteKey("ink")
        XCTAssertEqual(ink.windowChrome.headerStyle, .terminalBar)
        XCTAssertEqual(ink.windowChrome.panelRadius, 4)
        XCTAssertFalse(ink.sweep.showElbowBar)
        let pip = DesktopAdaptation.forPaletteKey("pipboy_green")
        XCTAssertEqual(pip.windowChrome.panelRadius, 2)
        XCTAssertEqual(pip.windowChrome.borderWidth, 2)
        let metro = DesktopAdaptation.forPaletteKey("metro")
        XCTAssertEqual(metro.windowChrome.headerStyle, .flat)
        XCTAssertEqual(metro.windowChrome.panelRadius, 0)
        XCTAssertEqual(
            DesktopAdaptation.forPaletteKey("metro_cyan"), metro
        )
        let retro = DesktopAdaptation.forPaletteKey("retro_os")
        XCTAssertEqual(retro.windowChrome.titleBarHeight, 32)
        XCTAssertEqual(retro.windowChrome.borderWidth, 2)
        let glass = DesktopAdaptation.forPaletteKey("liquid_glass")
        XCTAssertEqual(glass.windowChrome.headerStyle, .glass)
        XCTAssertEqual(glass.windowChrome.panelRadius, 18)
    }

    func testUnknownFallsBackToDefault() {
        XCTAssertEqual(
            DesktopAdaptation.forPaletteKey(nil), .default
        )
        XCTAssertEqual(
            DesktopAdaptation.forPaletteKey("custom_user"), .default
        )
        // The 19-palette navy group keeps the elbow
        // bar off; only the lcars group turns it on.
        let navy = DesktopAdaptation.forPaletteKey("navy")
        XCTAssertFalse(navy.sweep.showElbowBar)
        XCTAssertTrue(DesktopAdaptation.default.sweep.showElbowBar)
    }
}

final class DesktopAdaptationLayoutResolution1766Tests: XCTestCase {
    func testLayoutKeysPinCanonicalSet() {
        XCTAssertEqual(DesktopAdaptation.layoutKeys.count, 21)
        XCTAssertEqual(
            Set(DesktopAdaptation.layoutKeys).count, 21
        )
        XCTAssertEqual(
            DesktopAdaptation.layoutKeys.first, "terminal"
        )
        XCTAssertEqual(
            DesktopAdaptation.layoutKeys.last, "mac_aqua"
        )
        // Packs iOS does not ship yet are tabled anyway.
        for key in ["swiss", "brutalist", "skeuomorph",
                    "cyberpunk"] {
            XCTAssertTrue(
                DesktopAdaptation.layoutKeys.contains(key)
            )
        }
    }

    func testEveryLayoutResolvesToSharedDefault() {
        // Android: all 21 packs carry
        // DEFAULT_DESKTOP_ADAPTATION == .default.
        for key in DesktopAdaptation.layoutKeys {
            XCTAssertEqual(
                DesktopAdaptation.forLayoutKey(key), .default
            )
        }
        XCTAssertEqual(
            DesktopAdaptation.forLayoutKey(nil), .default
        )
        XCTAssertEqual(
            DesktopAdaptation.forLayoutKey("nope"), .default
        )
    }

    func testPaletteWinsOverLayout() {
        // Navy palette keeps the elbow bar off even
        // though the layout default turns it on:
        // palette adaptation wins outright.
        let navy = DesktopAdaptation.resolved(
            paletteKey: "navy", layoutKey: "lcars"
        )
        XCTAssertEqual(
            navy, DesktopAdaptation.forPaletteKey("navy")
        )
        XCTAssertFalse(navy.sweep.showElbowBar)
        // Session 1924 (Android 3cc5035a): the
        // LCARS palette still wins the raw
        // tokens on a terminal layout, but its
        // elbow header/bar are sanitized away
        // off the LCARS layout.
        let lcars = DesktopAdaptation.resolved(
            paletteKey: "lcars", layoutKey: "terminal"
        )
        XCTAssertEqual(
            lcars.windowChrome.headerStyle, .standard
        )
        XCTAssertFalse(lcars.sweep.showElbowBar)
        XCTAssertEqual(lcars.sweep.elbowWidth, 36)
    }

    func testTitlebarBevelPlanHardcodes() {
        // Mirror cycle 919: Android LookResolver
        // borderWidth (bevel/sweep 2 else 1),
        // titleLetterSpacingEm (titlebar 0.04 else
        // 0.14), titleBarPadding start (0/8/9).
        let win95 = SheetChromeAdaptationPolicy.plan(
            look: look(.titlebar, .box), isActive: true,
            shadowPolicy: .bevel
        )
        XCTAssertTrue(win95.isTitlebarChrome)
        XCTAssertTrue(win95.isBevelFrame)
        XCTAssertFalse(win95.isSweepDesk)
        XCTAssertFalse(win95.elbowBadgeVisible)
        XCTAssertEqual(win95.borderWidth, 2)
        XCTAssertEqual(win95.titleLetterSpacingEm,
                       0.04, accuracy: 0.0001)
        XCTAssertEqual(win95.headerLeadingPadding, 8)
        XCTAssertEqual(win95.actionButtonStyle,
                       .bevel)
        // Winamp: stack head, bevel shadow -- the
        // border the sweep-only form missed.
        let winamp = SheetChromeAdaptationPolicy.plan(
            look: look(.stack, .box), isActive: true,
            shadowPolicy: .bevel
        )
        XCTAssertEqual(winamp.borderWidth, 2)
        XCTAssertEqual(winamp.titleLetterSpacingEm,
                       0.14, accuracy: 0.0001)
        XCTAssertEqual(winamp.headerLeadingPadding, 9)
        // Elevated/none non-sweep stays 1 pt; sweep
        // stays 2 pt with 0.14 spacing.
        let plain = SheetChromeAdaptationPolicy.plan(
            look: look(.stack, .soft), isActive: true,
            shadowPolicy: .none
        )
        XCTAssertEqual(plain.borderWidth, 1)
        let lcars = SheetChromeAdaptationPolicy.plan(
            look: look(.sweep, .cap), isActive: true,
            shadowPolicy: .none,
            navChrome: .lcarsSplitFrame
        )
        XCTAssertEqual(lcars.borderWidth, 2)
        XCTAssertEqual(lcars.titleLetterSpacingEm,
                       0.14, accuracy: 0.0001)
    }

    func testShadowPolicyTableVerbatim() {
        typealias P = SemanticLookPrimitivesPolicy
        XCTAssertEqual(P.shadowPolicy(forKey: "win95"),
                       .bevel)
        XCTAssertEqual(P.shadowPolicy(forKey: "winamp"),
                       .bevel)
        XCTAssertEqual(
            P.shadowPolicy(forKey: "retro_os"), .bevel
        )
        for key in ["brutalist", "lcars", "metro"] {
            XCTAssertEqual(P.shadowPolicy(forKey: key),
                           .none, key)
        }
        for key in ["terminal", "pipboy", "swiss",
                    "skeuomorph", "frutiger_aero",
                    "rule_rail", "press",
                    "liquid_glass", "m3_expressive",
                    "cyberpunk", "polished", "orbital",
                    "compact", "stargate", "psp_xmb",
                    "mac_aqua"] {
            XCTAssertEqual(P.shadowPolicy(forKey: key),
                           .elevated, key)
        }
        XCTAssertEqual(P.shadowPolicy(forKey: "nope"),
                       .elevated)
        XCTAssertEqual(P.shadowPolicy(forKey: nil),
                       .elevated)
        XCTAssertEqual(
            P.canonicalLook(forKey: "win95")?.head,
            .titlebar
        )
    }

    func testUnknownPaletteFallsThroughToLayout() {
        // Falls through to the layout pack, then
        // session 1924 sanitization hides the
        // default's elbow bar off LCARS.
        var expected = DesktopAdaptation
            .forLayoutKey("terminal")
        expected.sweep.showElbowBar = false
        XCTAssertEqual(
            DesktopAdaptation.resolved(
                paletteKey: "custom_user",
                layoutKey: "terminal"
            ),
            expected
        )
        XCTAssertEqual(
            DesktopAdaptation.resolved(
                paletteKey: nil, layoutKey: nil
            ),
            expected
        )
    }

    // Session 1768: SurfaceTreatment + PreviewCardChrome.
    func testOrbitalFrostedAndLiquidGlass() {
        XCTAssertEqual(
            SurfaceChromePolicy.surfaceTreatment(
                forLayoutKey: "orbital"
            ), .frosted
        )
        XCTAssertEqual(
            SurfaceChromePolicy.previewCardChrome(
                forLayoutKey: "orbital"
            ), .liquidGlass
        )
    }

    func testSurfaceTreatmentGroups() {
        for key in ["polished", "liquid_glass", "psp_xmb"] {
            XCTAssertEqual(
                SurfaceChromePolicy.surfaceTreatment(
                    forLayoutKey: key
                ), .frosted, key
            )
        }
        XCTAssertEqual(
            SurfaceChromePolicy.surfaceTreatment(
                forLayoutKey: "frutiger_aero"
            ), .gloss
        )
        XCTAssertEqual(
            SurfaceChromePolicy.surfaceTreatment(
                forLayoutKey: "mac_aqua"
            ), .aquaPorcelain
        )
        for key in ["skeuomorph", "win95", "winamp"] {
            XCTAssertEqual(
                SurfaceChromePolicy.surfaceTreatment(
                    forLayoutKey: key
                ), .bevel, key
            )
        }
        for key in ["press", "terminal", "brutalist",
                    "compact", "cyberpunk", "lcars",
                    "rule_rail", "m3_expressive",
                    "pipboy", "stargate", "swiss",
                    "metro"] {
            XCTAssertEqual(
                SurfaceChromePolicy.surfaceTreatment(
                    forLayoutKey: key
                ), .standard, key
            )
        }
    }

    func testPreviewCardChromeGroups() {
        XCTAssertEqual(
            SurfaceChromePolicy.previewCardChrome(
                forLayoutKey: "compact"
            ), .standard
        )
        XCTAssertEqual(
            SurfaceChromePolicy.previewCardChrome(
                forLayoutKey: "m3_expressive"
            ), .standard
        )
        XCTAssertEqual(
            SurfaceChromePolicy.previewCardChrome(
                forLayoutKey: "psp_xmb"
            ), .pspXmbFrosted
        )
        XCTAssertEqual(
            SurfaceChromePolicy.previewCardChrome(
                forLayoutKey: "pipboy"
            ), .crtTerminal
        )
        XCTAssertEqual(
            SurfaceChromePolicy.previewCardChrome(
                forLayoutKey: "lcars"
            ), .lcarsCap
        )
    }

    func testSurfaceChromeUnknownAndNilAreNil() {
        XCTAssertNil(SurfaceChromePolicy.surfaceTreatment(
            forLayoutKey: "nope"
        ))
        XCTAssertNil(SurfaceChromePolicy.surfaceTreatment(
            forLayoutKey: nil
        ))
        XCTAssertNil(SurfaceChromePolicy.previewCardChrome(
            forLayoutKey: "nope"
        ))
        XCTAssertNil(SurfaceChromePolicy.previewCardChrome(
            forLayoutKey: nil
        ))
    }
}

// Mirror cycle 921: SurfaceChrome preview-surface
// caller resolution (Reduce Transparency wins).
final class SurfaceChromePreviewSurfaceTests: XCTestCase {
    func testFrostedAndGlossPacksWantTranslucency() {
        for key in ["liquid_glass", "polished", "orbital",
                    "psp_xmb", "frutiger_aero", "mac_aqua"] {
            XCTAssertTrue(
                SurfaceChromePolicy
                    .previewSurfaceWantsTranslucency(
                        forLayoutKey: key
                    ), key
            )
        }
    }

    func testOpaquePacksAndUnknownStayOpaque() {
        for key in ["terminal", "pipboy", "metro", "win95",
                    "skeuomorph", "compact", "m3_expressive"] {
            XCTAssertFalse(
                SurfaceChromePolicy
                    .previewSurfaceWantsTranslucency(
                        forLayoutKey: key
                    ), key
            )
        }
        XCTAssertFalse(
            SurfaceChromePolicy
                .previewSurfaceWantsTranslucency(
                    forLayoutKey: "no_such_pack"
                )
        )
        XCTAssertFalse(
            SurfaceChromePolicy
                .previewSurfaceWantsTranslucency(
                    forLayoutKey: nil
                )
        )
    }

    func testReduceTransparencyForcesOpaque() {
        XCTAssertTrue(
            SurfaceChromePolicy.previewSurfaceIsTranslucent(
                forLayoutKey: "orbital",
                reduceTransparency: false
            )
        )
        XCTAssertFalse(
            SurfaceChromePolicy.previewSurfaceIsTranslucent(
                forLayoutKey: "orbital",
                reduceTransparency: true
            )
        )
        XCTAssertFalse(
            SurfaceChromePolicy.previewSurfaceIsTranslucent(
                forLayoutKey: "terminal",
                reduceTransparency: false
            )
        )
    }

    // Session 1775: desktop chrome model (Android
    // b9340ec0 DesktopChromeModel.kt @2e1429ec).
    func testDesktopMenuCatalog() {
        XCTAssertEqual(
            DesktopMenuId.allCases.map(\.label),
            ["File", "Edit", "View", "World", "Build",
             "Help"]
        )
        let counts = DesktopMenuId.allCases.map {
            DesktopChromeModel.menuItems(
                for: $0, floaters: []
            ).count
        }
        XCTAssertEqual(counts, [7, 7, 0, 10, 9, 6])
        let file = DesktopChromeModel.menuItems(
            for: .file, floaters: []
        )
        XCTAssertEqual(file[0].id, "file_upload")
        XCTAssertEqual(file[0].shortcutLabel, "Ctrl+U")
        XCTAssertEqual(file[0].action, .uploadAsset)
        XCTAssertTrue(file[2].isSeparator)
        XCTAssertFalse(file[2].isInteractive)
        XCTAssertEqual(file[6].action, .logout)
        let help = DesktopChromeModel.menuItems(
            for: .help, floaters: []
        )
        XCTAssertEqual(help[0].shortcutLabel, "Meta+/")
        XCTAssertNil(help[2].shortcutLabel)
    }

    func testDesktopViewMenuAndFloaters() {
        let floaters = DesktopChromeModel.buildFloaters(
            definitions: [
                DesktopFloaterDefinition(
                    id: "world_3d", title: "WORLD"
                ),
                DesktopFloaterDefinition(
                    id: "chat", title: "NEARBY CHAT",
                    defaultOpen: true
                ),
                DesktopFloaterDefinition(
                    id: "radar", title: "RADAR"
                ),
                DesktopFloaterDefinition(
                    id: "bridge", title: "BRIDGE",
                    bridgeExtra: true
                ),
            ],
            panelStates: [
                "radar": DesktopFloaterPanelState(
                    open: true, minimised: true
                ),
            ],
            focusedFloaterId: "chat"
        )
        XCTAssertEqual(floaters.map(\.id),
                       ["chat", "radar"])
        XCTAssertEqual(floaters[0].title, "Nearby Chat")
        XCTAssertEqual(floaters[0].shortcutLabel, "Ctrl+H")
        XCTAssertTrue(floaters[0].isFocused)
        XCTAssertTrue(floaters[0].isVisibleInViewMenu)
        XCTAssertFalse(floaters[1].isVisibleInViewMenu)
        let view = DesktopChromeModel.menuItems(
            for: .view, floaters: floaters
        )
        XCTAssertEqual(view[0].id, "view_floater_chat")
        XCTAssertEqual(view[0].checked, true)
        XCTAssertEqual(view[1].checked, false)
        XCTAssertEqual(view[1].action,
                       .toggleFloater("radar"))
    }

    func testDesktopDockDefaults() {
        XCTAssertEqual(DesktopDockButtonId.allCases.count,
                       12)
        let dock = DesktopChromeModel.defaultDockButtons(
            activeIds: [.fly]
        )
        XCTAssertEqual(dock.map(\.id),
                       [.fly, .sit, .snap, .mini, .inv,
                        .home, .ao, .sun])
        XCTAssertTrue(dock[0].active)
        XCTAssertFalse(dock[1].active)
        XCTAssertEqual(DesktopDockButtonId.voice.label,
                       "VOICE")
        XCTAssertEqual(
            DesktopDockButtonId.sit.contentDescription,
            "Toggle sit or stand"
        )
        let state = DesktopChromeState()
        XCTAssertFalse(state.enabled)
        XCTAssertEqual(state.dockButtons.count, 8)
        XCTAssertEqual(state.clockText, "—")
    }

    func testDesktopMenuNavigation() {
        var state = DesktopMenuNavigationState()
        var result = DesktopMenuNavigationReducer
            .onKeyDown(state: state, key: .directionLeft,
                       floaters: [])
        XCTAssertTrue(result.consumed)
        XCTAssertEqual(result.state.focusedMenuIndex, 5)
        result = DesktopMenuNavigationReducer.onKeyDown(
            state: result.state, key: .directionUp,
            floaters: []
        )
        XCTAssertEqual(result.state.openMenu, .help)
        XCTAssertEqual(result.state.activeItemIndex, 5)
        result = DesktopMenuNavigationReducer.onKeyDown(
            state: result.state, key: .directionDown,
            floaters: []
        )
        XCTAssertEqual(result.state.activeItemIndex, 0)
        result = DesktopMenuNavigationReducer.onKeyDown(
            state: result.state, key: .enter,
            floaters: []
        )
        XCTAssertEqual(result.invokedAction,
                       .showKeyboardShortcuts)
        XCTAssertNil(result.state.openMenu)
        XCTAssertEqual(
            result.state.restoreFocusToMenuIndex, 5
        )
        state = DesktopMenuNavigationReducer.openMenu(
            menuIndex: 0, floaters: []
        )
        XCTAssertEqual(state.activeItemIndex, 0)
        result = DesktopMenuNavigationReducer.onKeyDown(
            state: state, key: .directionDown,
            floaters: []
        )
        XCTAssertEqual(result.state.activeItemIndex, 1)
        result = DesktopMenuNavigationReducer.onKeyDown(
            state: result.state, key: .directionDown,
            floaters: []
        )
        XCTAssertEqual(result.state.activeItemIndex, 3)
        result = DesktopMenuNavigationReducer.onKeyDown(
            state: state, key: .other, floaters: []
        )
        XCTAssertFalse(result.consumed)
    }

    func testDesktopShortcutResolver() {
        func resolve(
            _ key: DesktopShortcutKey,
            ctrl: Bool = true, shift: Bool = false,
            alt: Bool = false, down: Bool = true,
            text: Bool = false, modal: Bool = false
        ) -> DesktopMenuAction? {
            resolveDesktopShortcutAction(
                key: key, isKeyDown: down,
                isCtrlPressed: ctrl,
                isShiftPressed: shift,
                isAltPressed: alt,
                textInputFocused: text,
                hasOpenModal: modal
            )
        }
        XCTAssertEqual(resolve(.u), .uploadAsset)
        XCTAssertEqual(resolve(.s, shift: true),
                       .takeSnapshot)
        XCTAssertEqual(resolve(.p, alt: true),
                       .openParcel)
        XCTAssertEqual(
            resolve(.s, ctrl: false, shift: true,
                    alt: true),
            .toggleSit
        )
        XCTAssertEqual(resolve(.h),
                       .toggleFloater("chat"))
        XCTAssertEqual(resolve(.one, shift: true),
                       .openDiagnostics)
        XCTAssertNil(resolve(.u, text: true))
        XCTAssertNil(resolve(.u, modal: true))
        XCTAssertNil(resolve(.u, down: false))
        XCTAssertNil(resolve(.u, ctrl: false))
        XCTAssertNil(resolve(.s, shift: true, alt: true))
    }

    func testDesktopModeGateChrome() {
        XCTAssertFalse(DesktopModeGate.isWide(widthPt: 719.9))
        XCTAssertTrue(DesktopModeGate.isWide(widthPt: 720))
        XCTAssertFalse(DesktopModeGate.isWide(widthPt: -100))
        XCTAssertFalse(DesktopModeGate.isWide(widthPt: .nan))
        XCTAssertFalse(DesktopModeGate.isWide(widthPt: .infinity))
        XCTAssertTrue(DesktopModeGate.isDesktopMode(
            widthPt: 1024, desktopFloatersEnabled: true
        ))
        XCTAssertFalse(DesktopModeGate.isDesktopMode(
            widthPt: 1024, desktopFloatersEnabled: false
        ))
        XCTAssertFalse(DesktopModeGate.isDesktopMode(
            widthPt: 390, desktopFloatersEnabled: true
        ))
        XCTAssertTrue(DesktopModeGate.isDesktopMode(
            isWide: true, desktopFloatersEnabled: true
        ))
    }

    func testDesktopModeGateFloatersWorkspace() {
        // Chrome on at 720, workspace still off.
        XCTAssertTrue(DesktopModeGate.isDesktopMode(
            widthPt: 720, desktopFloatersEnabled: true
        ))
        XCTAssertFalse(DesktopModeGate
            .floatersWorkspaceEligible(
                widthPt: 1439.9, heightPt: 900,
                desktopFloatersEnabled: true
            ))
        XCTAssertTrue(DesktopModeGate
            .floatersWorkspaceEligible(
                widthPt: 1440, heightPt: 480,
                desktopFloatersEnabled: true
            ))
        XCTAssertFalse(DesktopModeGate
            .floatersWorkspaceEligible(
                widthPt: 1440, heightPt: 479.9,
                desktopFloatersEnabled: true
            ))
        XCTAssertFalse(DesktopModeGate
            .floatersWorkspaceEligible(
                widthPt: 1440, heightPt: 900,
                desktopFloatersEnabled: false
            ))
        XCTAssertFalse(DesktopModeGate
            .floatersWorkspaceEligible(
                widthPt: .nan, heightPt: 900,
                desktopFloatersEnabled: true
            ))
    }

    func testDesktopModeGateDefaultsAndClock() {
        XCTAssertEqual(DesktopModeGate.preferenceKey,
                       "desktop_floaters_enabled")
        XCTAssertTrue(DesktopModeGate.defaultEnabled(
            isDesktopClassEnvironment: true
        ))
        XCTAssertFalse(DesktopModeGate.defaultEnabled(
            isDesktopClassEnvironment: false
        ))
        XCTAssertEqual(DesktopModeGate.clockRefreshSeconds, 30)
        XCTAssertTrue(DesktopModeGate.shouldRunClock(
            isDesktopMode: true
        ))
        XCTAssertFalse(DesktopModeGate.shouldRunClock(
            isDesktopMode: false
        ))
    }

    func testDesktopChromePresentationMetrics() {
        XCTAssertEqual(
            DesktopChromePresentation.menuBarHeightPt, 32
        )
        XCTAssertEqual(
            DesktopChromePresentation.taskbarHeightPt, 40
        )
        XCTAssertEqual(
            DesktopChromePresentation.totalChromeHeightPt, 72
        )
        XCTAssertEqual(
            DesktopChromePresentation.dropdownMinWidthPt, 216
        )
        XCTAssertEqual(
            DesktopChromePresentation.chatInputMinWidthPt, 260
        )
        XCTAssertEqual(
            DesktopChromePresentation.chatInputMaxWidthPt, 340
        )
        XCTAssertEqual(
            DesktopChromePresentation.menuBarIdentifier,
            "desktop_menu_bar"
        )
        XCTAssertEqual(
            DesktopChromePresentation.taskbarIdentifier,
            "desktop_taskbar"
        )
        XCTAssertEqual(
            DesktopChromePresentation.menuHeaderIdentifier(
                .world
            ),
            "desktop_menu_header_world"
        )
        XCTAssertEqual(
            DesktopChromePresentation.dockButtonIdentifier(
                DesktopDockButtonState(id: .fly)
            ),
            "desktop_dock_btn_fly"
        )
    }

    func testDesktopTelemetryPresentationFallbacks() {
        let labels = DesktopChromeLabels.english
        let live = DesktopTelemetryPresentation(
            balance: "L$ 1,234", isConnected: true,
            regionName: "  Linkpoint Test ",
            regionMaturity: "General", fps: 60,
            clockText: "12:30 PM", labels: labels
        )
        XCTAssertEqual(live.balanceText, "L$ 1,234")
        XCTAssertEqual(
            live.regionText, "Linkpoint Test [General]"
        )
        XCTAssertEqual(live.fpsText, "60 FPS")
        XCTAssertEqual(live.clockText, "12:30 PM")
        XCTAssertEqual(live.themeStudioLabel, "Theme Studio")
        let offline = DesktopTelemetryPresentation(
            balance: "  ", isConnected: false,
            regionName: "Linkpoint Test",
            regionMaturity: "General", fps: 60,
            clockText: "", labels: labels
        )
        XCTAssertEqual(offline.balanceText, "L$ \u{2014}")
        XCTAssertEqual(offline.regionText, "\u{2014}")
        XCTAssertEqual(offline.fpsText, "\u{2014} FPS")
        XCTAssertEqual(offline.clockText, "\u{2014}")
        // Android quirk: maturity without a region.
        let maturityOnly = DesktopTelemetryPresentation(
            balance: "L$ 5", isConnected: true,
            regionName: " ", regionMaturity: "Adult",
            fps: 0, clockText: " 1:00 ", labels: labels
        )
        XCTAssertEqual(
            maturityOnly.regionText, "\u{2014} [Adult]"
        )
        XCTAssertEqual(maturityOnly.fpsText, "\u{2014} FPS")
        XCTAssertEqual(maturityOnly.clockText, " 1:00 ")
    }

    func testDesktopFloaterPillPresentation() {
        let floaters = [
            DesktopFloaterEntry(
                id: "chat", title: "Chat", isOpen: true,
                isFocused: true
            ),
            DesktopFloaterEntry(
                id: "map", title: "Map", isOpen: true,
                isMinimized: true
            ),
            DesktopFloaterEntry(
                id: "radar", title: "Radar", isOpen: true
            ),
            DesktopFloaterEntry(
                id: "inv", title: "Inventory"
            ),
            DesktopFloaterEntry(
                id: "ao", title: "AO", isOpen: true,
                isMinimized: true, isFocused: true
            ),
        ]
        let pills = DesktopFloaterPillPresentation.pills(
            from: floaters
        )
        XCTAssertEqual(pills.map(\.floaterId),
                       ["chat", "map", "radar", "ao"])
        XCTAssertEqual(pills[0].stateKey, "active")
        XCTAssertTrue(pills[0].isSemibold)
        XCTAssertEqual(pills[1].title, "\u{25AA} Map")
        XCTAssertTrue(pills[1].isItalic)
        XCTAssertEqual(
            pills[1].identifier,
            "desktop_floater_pill_map_minimized"
        )
        XCTAssertEqual(pills[2].stateKey, "unfocused")
        // Focused beats minimized (Android when-order).
        XCTAssertEqual(pills[3].stateKey, "active")
        XCTAssertTrue(pills[3].isItalic)
    }

    func testDesktopNearbyChatSubmission() {
        XCTAssertNil(
            DesktopChromePresentation.nearbyChatSubmission(
                draft: ""
            )
        )
        XCTAssertNil(
            DesktopChromePresentation.nearbyChatSubmission(
                draft: "   "
            )
        )
        XCTAssertEqual(
            DesktopChromePresentation.nearbyChatSubmission(
                draft: "  hello grid  "
            ),
            "hello grid"
        )
        XCTAssertTrue(
            DesktopChromePresentation
                .showsNearbyChatPlaceholder(draft: "")
        )
        XCTAssertFalse(
            DesktopChromePresentation
                .showsNearbyChatPlaceholder(draft: " ")
        )
    }
}

// Session 1778: desktop floater host pure seam.
final class DesktopFloaterHostPolicyTests: XCTestCase {
    private let viewport = LpViewport(
        widthPx: 1440, heightPx: 900
    )

    func testScreenModes() {
        XCTAssertEqual(
            DesktopFloaterHostPolicy.screenMode(
                forScreenId: "world_3d"
            ), .baseWorld
        )
        XCTAssertEqual(
            DesktopFloaterHostPolicy.screenMode(
                forScreenId: " World "
            ), .baseWorld
        )
        for id in ["login", "connecting",
                   "appearance_sheet", "settings_backup"] {
            XCTAssertEqual(
                DesktopFloaterHostPolicy.screenMode(
                    forScreenId: id
                ), .modalOverlay, id
            )
        }
        XCTAssertEqual(
            DesktopFloaterHostPolicy.screenMode(
                forScreenId: "inventory"
            ), .floater
        )
        XCTAssertEqual(
            DesktopFloaterHostPolicy.screenMode(
                forScreenId: "no_such_screen"
            ), .floater
        )
    }

    func testNavDestinationPanelIds() {
        XCTAssertEqual(
            DesktopFloaterHostPolicy.floaterPanelId(
                for: .chat
            ), "chat"
        )
        XCTAssertEqual(
            DesktopFloaterHostPolicy.floaterPanelId(
                for: .muteList
            ), "mute_list"
        )
        XCTAssertNil(DesktopFloaterHostPolicy
            .floaterPanelId(for: .world))
        XCTAssertNil(DesktopFloaterHostPolicy
            .floaterPanelId(for: .more))
    }

    func testEnforceFloorsAndClamps() {
        XCTAssertEqual(
            DesktopFloaterHostPolicy.enforceFloaterRect(
                LpRect(xDp: 0, yDp: 0,
                       widthDp: 10, heightDp: 10),
                viewport: viewport
            ),
            LpRect(xDp: 0, yDp: 0,
                   widthDp: 216, heightDp: 96)
        )
        XCTAssertEqual(
            DesktopFloaterHostPolicy.enforceFloaterRect(
                LpRect(xDp: 1400, yDp: 880,
                       widthDp: 340, heightDp: 380),
                viewport: viewport
            ),
            LpRect(xDp: 1100, yDp: 520,
                   widthDp: 340, heightDp: 380)
        )
    }

    func testDefaultPlacements() {
        // polished geometry 480x360: chat height caps
        // at 320, y = 900-360-16.
        XCTAssertEqual(
            DesktopFloaterHostPolicy.resolveFloaterRect(
                panelId: "chat", persistedRect: nil,
                viewport: viewport, packKey: "polished"
            ),
            LpRect(xDp: 16, yDp: 524,
                   widthDp: 480, heightDp: 320)
        )
        XCTAssertEqual(
            DesktopFloaterHostPolicy.resolveFloaterRect(
                panelId: "radar", persistedRect: nil,
                viewport: viewport, packKey: "polished"
            ),
            LpRect(xDp: 1084, yDp: 16,
                   widthDp: 340, heightDp: 380)
        )
        XCTAssertEqual(
            DesktopFloaterHostPolicy.resolveFloaterRect(
                panelId: "map", persistedRect: nil,
                viewport: viewport, packKey: "polished"
            ),
            LpRect(xDp: 490, yDp: 40,
                   widthDp: 460, heightDp: 400)
        )
        // Persisted rect wins, still enforced.
        XCTAssertEqual(
            DesktopFloaterHostPolicy.resolveFloaterRect(
                panelId: "chat",
                persistedRect: LpRect(
                    xDp: 16, yDp: 520,
                    widthDp: 440, heightDp: 300
                ),
                viewport: viewport, packKey: "polished"
            ),
            LpRect(xDp: 16, yDp: 520,
                   widthDp: 440, heightDp: 300)
        )
    }

    // Session 1779: desktop floater composition seam.
    private func floaterDef(_ id: String) -> LpPanelDef {
        LpPanelDef(
            id: id, code: nil, title: id,
            defaultSlot: .floating,
            allowedSlots: [.floating],
            defaultOpen: false,
            minWidthDp: 0, minHeightDp: 0,
            canFloat: true, canClose: true,
            canMinimise: true, bridgeExtra: false
        )
    }

    private func floaterState(
        open: Bool = true, stackIndex: Int = 0,
        minimised: Bool = false,
        rect: LpRect? = nil
    ) -> LpPanelState {
        LpPanelState(
            open: open, slot: .floating,
            widthDp: 340, heightDp: 380,
            floatRectDp: rect,
            stackIndex: stackIndex,
            minimised: minimised
        )
    }

    private func floaterLayout(
        zen: Bool = false,
        panels: [String: LpPanelState]
    ) -> LpLayoutState {
        LpLayoutState(
            packKey: "polished", paletteKey: "ink",
            zen: zen, panels: panels,
            viewport: LpViewport(
                widthPx: 1440, heightPx: 900
            )
        )
    }

    func testFloaterCompositionOrdersAndFocuses() {
        let registry = [
            floaterDef("world_3d"), floaterDef("chat"),
            floaterDef("friends"), floaterDef("radar"),
            floaterDef("map"), floaterDef("inventory"),
        ]
        let state = floaterLayout(panels: [
            "world_3d": floaterState(stackIndex: 99),
            "chat": floaterState(stackIndex: 2),
            "friends": floaterState(stackIndex: 5),
            "radar": floaterState(
                stackIndex: 5, minimised: true
            ),
            "map": floaterState(open: false),
        ])
        let composition =
            DesktopFloaterCompositionPolicy.compose(
                state: state, registry: registry,
                shadedPanelIds: ["friends"]
            )
        XCTAssertEqual(
            composition.visible.map { $0.panelDef.id },
            ["chat", "friends"]
        )
        XCTAssertEqual(composition.topStackIndex, 5)
        XCTAssertFalse(composition.visible[0].isFocused)
        XCTAssertTrue(composition.visible[1].isFocused)
        XCTAssertTrue(composition.visible[1].shaded)
        XCTAssertFalse(composition.visible[0].shaded)
        XCTAssertNotNil(composition.visible[0].rect)
        XCTAssertEqual(
            composition.minimised.map { $0.panelDef.id },
            ["radar"]
        )
        XCTAssertNil(composition.minimised[0].rect)
        XCTAssertTrue(composition.showsMinimisedTray)
    }

    func testFloaterCompositionZenAndEmpty() {
        let registry = [floaterDef("chat")]
        let zen = DesktopFloaterCompositionPolicy
            .compose(
                state: floaterLayout(
                    zen: true,
                    panels: ["chat": floaterState()]
                ),
                registry: registry
            )
        XCTAssertTrue(zen.visible.isEmpty)
        XCTAssertTrue(zen.minimised.isEmpty)
        XCTAssertEqual(zen.topStackIndex, 0)
        XCTAssertFalse(zen.showsMinimisedTray)
        let empty = DesktopFloaterCompositionPolicy
            .compose(
                state: floaterLayout(panels: [:]),
                registry: registry
            )
        XCTAssertTrue(empty.visible.isEmpty)
        XCTAssertEqual(empty.topStackIndex, 0)
    }

    func testFloaterTitleKeysAndContentRoutes() {
        let policy = DesktopFloaterCompositionPolicy.self
        XCTAssertEqual(
            policy.titleLabelKey(panelId: "chat"),
            "tab_chat"
        )
        XCTAssertEqual(
            policy.titleLabelKey(panelId: "friends"),
            "tab_people"
        )
        XCTAssertEqual(
            policy.titleLabelKey(panelId: "search"),
            "shell_split_cockpit_pane_search"
        )
        XCTAssertNil(
            policy.titleLabelKey(panelId: "groups")
        )
        XCTAssertEqual(
            policy.contentRoute(panelId: "notices"),
            .peopleHub
        )
        XCTAssertEqual(
            policy.contentRoute(panelId: "area_search"),
            .areaSearch
        )
        XCTAssertEqual(
            policy.contentRoute(panelId: "blacklist"),
            .blockedList
        )
        XCTAssertEqual(
            policy.contentRoute(panelId: "settings"),
            .more
        )
        XCTAssertEqual(
            policy.contentRoute(panelId: "whatever"),
            .more
        )
    }

    func testFloaterModalGateAndIdentifiers() {
        let policy = DesktopFloaterCompositionPolicy.self
        XCTAssertTrue(policy.shouldShowModal(
            hasTitle: true, hasDismissHandler: true,
            hasContent: true
        ))
        XCTAssertFalse(policy.shouldShowModal(
            hasTitle: true, hasDismissHandler: true,
            hasContent: false
        ))
        XCTAssertFalse(policy.shouldShowModal(
            hasTitle: false, hasDismissHandler: true,
            hasContent: true
        ))
        XCTAssertEqual(
            policy.restoreIdentifier(panelId: "radar"),
            "desktop_restore_radar"
        )
        XCTAssertEqual(
            policy.liveViewport(widthDp: 0, heightDp: -3),
            LpViewport(widthPx: 1, heightPx: 1)
        )
        XCTAssertEqual(policy.modalMaxWidthDp, 720)
        XCTAssertEqual(policy.restoreChipMinSizeDp, 48)
    }

    func testFloaterHostEntryIsDistinctFromPillEntry() {
        // c929: the composition entry and the s1775
        // View-menu/taskbar pill entry are different
        // types; sharing one name was an invalid
        // redeclaration across the two files.
        let host = DesktopFloaterHostEntry(
            panelDef: floaterDef("chat"),
            panelState: floaterState(),
            rect: nil, isFocused: true, shaded: false
        )
        XCTAssertEqual(host.panelDef.id, "chat")
        XCTAssertTrue(host.isFocused)
        let pill = DesktopFloaterEntry(
            id: "chat", title: "Chat", isOpen: true
        )
        XCTAssertTrue(pill.isVisibleInViewMenu)
    }

    func testFloaterHostRectCommitEnforcesFloor() {
        // The host view commits drag/resize through
        // enforceFloaterRect: a shrunk/moved-off rect
        // floors at 216x96 and clamps inside.
        let viewport = LpViewport(
            widthPx: 1440, heightPx: 900
        )
        let committed = DesktopFloaterHostPolicy
            .enforceFloaterRect(
                LpRect(
                    xDp: 5000, yDp: -50,
                    widthDp: 10, heightDp: 10
                ),
                viewport: viewport
            )
        XCTAssertEqual(committed.widthDp, 216)
        XCTAssertEqual(committed.heightDp, 96)
        XCTAssertLessThanOrEqual(
            committed.xDp + committed.widthDp, 1440
        )
        XCTAssertGreaterThanOrEqual(committed.yDp, 0)
    }
}

// Session 1780: desktop modal overlay gate + metrics.
final class DesktopModalOverlayPolicyTests: XCTestCase {
    func testModalOverlayGateNeedsAllThree() {
        typealias P = DesktopFloaterCompositionPolicy
        XCTAssertTrue(P.shouldShowModal(
            hasTitle: true, hasDismissHandler: true,
            hasContent: true
        ))
        XCTAssertFalse(P.shouldShowModal(
            hasTitle: false, hasDismissHandler: true,
            hasContent: true
        ))
        XCTAssertFalse(P.shouldShowModal(
            hasTitle: true, hasDismissHandler: false,
            hasContent: true
        ))
        XCTAssertFalse(P.shouldShowModal(
            hasTitle: true, hasDismissHandler: true,
            hasContent: false
        ))
    }

    func testModalMetricsAndIdentifiersVerbatim() {
        typealias P = DesktopFloaterCompositionPolicy
        XCTAssertEqual(P.modalMaxWidthDp, 720)
        XCTAssertEqual(P.modalContentMaxHeightDp, 680)
        XCTAssertEqual(P.loginModalMinWidthDp, 420)
        XCTAssertEqual(P.loginModalMaxWidthDp, 960)
        XCTAssertEqual(P.loginModalMaxHeightDp, 760)
        XCTAssertEqual(P.loginModalPaddingDp, 24)
        XCTAssertEqual(
            P.modalIdentifier,
            "desktop_modal_overlay_dialog"
        )
        XCTAssertEqual(
            P.modalContentIdentifier,
            "desktop_modal_overlay_content"
        )
        XCTAssertEqual(
            P.loginModalBackdropIdentifier,
            "desktop_login_modal_backdrop"
        )
        XCTAssertEqual(
            P.loginModalContainerIdentifier,
            "desktop_login_modal_container"
        )
        XCTAssertEqual(
            P.modalCloseAccessibilityLabelKey,
            "desktop_floater_modal_close_cd"
        )
    }
}

// Session 1781: desktop menu bar view contract.
final class DesktopMenuBarViewTests: XCTestCase {
    func testDesktopMenuBarDispatchRouting() {
        var menuActions: [DesktopMenuAction] = []
        var toggled: [String] = []
        DesktopMenuBarView.dispatch(
            .toggleFloater("inventory"),
            onMenuAction: { menuActions.append($0) },
            onToggleFloater: { toggled.append($0) }
        )
        DesktopMenuBarView.dispatch(
            .openPreferences,
            onMenuAction: { menuActions.append($0) },
            onToggleFloater: { toggled.append($0) }
        )
        XCTAssertEqual(toggled, ["inventory"])
        XCTAssertEqual(menuActions, [.openPreferences])
    }

    func testDesktopMenuBarMetricsAndIdentifiers() {
        typealias P = DesktopChromePresentation
        XCTAssertEqual(P.menuBarHeightPt, 32)
        XCTAssertEqual(P.menuBarHorizontalPaddingPt, 6)
        XCTAssertEqual(P.dropdownMinWidthPt, 216)
        XCTAssertEqual(P.dropdownItemMinHeightPt, 32)
        XCTAssertEqual(P.regionMaxWidthPt, 180)
        XCTAssertEqual(P.menuBarIdentifier, "desktop_menu_bar")
        XCTAssertEqual(
            P.menuButtonsRowIdentifier,
            "desktop_menu_buttons_row"
        )
        XCTAssertEqual(
            P.statusStripIdentifier,
            "desktop_menu_status_strip"
        )
        XCTAssertEqual(
            DesktopMenuId.allCases.map(\.label),
            ["File", "Edit", "View", "World", "Build", "Help"]
        )
        XCTAssertEqual(
            P.menuHeaderIdentifier(.view),
            "desktop_menu_header_view"
        )
    }
}

// Mirror cycle 930: desktop taskbar view contract.
final class DesktopTaskbarViewTests: XCTestCase {
    func testDesktopTaskbarSubmitNearbyChat() {
        var sent: [String] = []
        var draft = "  hello nearby  "
        let submission = DesktopTaskbarView
            .submitNearbyChat(draft: &draft) {
                sent.append($0)
            }
        XCTAssertEqual(submission, "hello nearby")
        XCTAssertEqual(sent, ["hello nearby"])
        XCTAssertEqual(draft, "")
        // Whitespace-only: no send, draft kept
        // (Android :454-460), placeholder hidden
        // because draft is not exactly empty.
        draft = "   "
        XCTAssertNil(
            DesktopTaskbarView.submitNearbyChat(
                draft: &draft
            ) { sent.append($0) }
        )
        XCTAssertEqual(draft, "   ")
        XCTAssertEqual(sent, ["hello nearby"])
        XCTAssertFalse(
            DesktopChromePresentation
                .showsNearbyChatPlaceholder(draft: draft)
        )
        XCTAssertTrue(
            DesktopChromePresentation
                .showsNearbyChatPlaceholder(draft: "")
        )
    }

    func testDesktopTaskbarMetricsAndIdentifiers() {
        typealias P = DesktopChromePresentation
        XCTAssertEqual(P.taskbarHeightPt, 40)
        XCTAssertEqual(P.totalChromeHeightPt, 72)
        XCTAssertEqual(P.taskbarHorizontalPaddingPt, 8)
        XCTAssertEqual(P.chatInputMinWidthPt, 260)
        XCTAssertEqual(P.chatInputMaxWidthPt, 340)
        XCTAssertEqual(P.chatInputHeightPt, 26)
        XCTAssertEqual(P.floaterPillHeightPt, 26)
        XCTAssertEqual(P.camHudHeightPt, 26)
        XCTAssertEqual(P.dockButtonHeightPt, 26)
        XCTAssertEqual(P.taskbarIdentifier, "desktop_taskbar")
        XCTAssertEqual(
            P.chatFormIdentifier,
            "desktop_taskbar_chat_form"
        )
        XCTAssertEqual(
            P.chatInputIdentifier,
            "desktop_taskbar_chat_input"
        )
        XCTAssertEqual(
            P.chatSayIdentifier, "desktop_taskbar_chat_say"
        )
        XCTAssertEqual(
            P.floaterPillsIdentifier,
            "desktop_taskbar_floater_pills"
        )
        XCTAssertEqual(
            P.camHudIdentifier,
            "desktop_taskbar_cam_hud_toggle"
        )
        XCTAssertEqual(
            P.dockButtonsIdentifier,
            "desktop_taskbar_dock_buttons"
        )
        XCTAssertEqual(
            P.dockButtonIdentifier(
                DesktopDockButtonState(id: .fly)
            ),
            "desktop_dock_btn_fly"
        )
        XCTAssertEqual(
            DesktopDockButtonId.defaultDockIds
                .map(\.label),
            ["FLY", "SIT", "SNAP", "MINI",
             "INV", "HOME", "AO", "SUN"]
        )
    }

    func testDesktopTaskbarPillStates() {
        let pills = DesktopFloaterPillPresentation.pills(
            from: [
                DesktopFloaterEntry(
                    id: "chat", title: "Chat",
                    isOpen: true, isFocused: true
                ),
                DesktopFloaterEntry(
                    id: "radar", title: "Radar",
                    isOpen: true, isMinimized: true
                ),
                DesktopFloaterEntry(
                    id: "map", title: "Map",
                    isOpen: true
                ),
                DesktopFloaterEntry(
                    id: "inv", title: "Inventory"
                ),
            ]
        )
        XCTAssertEqual(
            pills.map(\.identifier),
            ["desktop_floater_pill_chat_active",
             "desktop_floater_pill_radar_minimized",
             "desktop_floater_pill_map_unfocused"]
        )
        XCTAssertTrue(pills[0].isSemibold)
        XCTAssertTrue(pills[1].isItalic)
        XCTAssertTrue(pills[1].title.hasPrefix("\u{25AA} "))
    }
}

// Session 1782: desktop chrome host wiring.
final class DesktopChromeHostViewTests: XCTestCase {
    func testDockMenuActionTableVerbatim() {
        typealias H = DesktopChromeHostView<
            EmptyView, EmptyView
        >
        XCTAssertEqual(H.dockMenuAction(for: .fly), .toggleFly)
        XCTAssertEqual(H.dockMenuAction(for: .sit), .toggleSit)
        XCTAssertEqual(
            H.dockMenuAction(for: .snap), .takeSnapshot
        )
        XCTAssertEqual(
            H.dockMenuAction(for: .mini), .toggleMiniMap
        )
        XCTAssertEqual(
            H.dockMenuAction(for: .inv),
            .toggleFloater("inventory")
        )
        XCTAssertEqual(
            H.dockMenuAction(for: .home), .teleportHome
        )
        XCTAssertEqual(H.dockMenuAction(for: .ao), .openAo)
        XCTAssertEqual(
            H.dockMenuAction(for: .sun), .openEnvironment
        )
        XCTAssertEqual(
            H.dockMenuAction(for: .build), .toggleBuildTools
        )
        XCTAssertEqual(
            H.dockMenuAction(for: .map), .toggleWorldMap
        )
        XCTAssertEqual(
            H.dockMenuAction(for: .radar),
            .toggleFloater("radar")
        )
        XCTAssertEqual(
            H.dockMenuAction(for: .voice), .openPreferences
        )
        XCTAssertEqual(
            DesktopDockButtonId.allCases.count, 12
        )
    }

    func testChromeInsetsOnlyWhileEnabled() {
        typealias H = DesktopChromeHostView<
            EmptyView, EmptyView
        >
        let on = H.chromeInsets(enabled: true)
        XCTAssertEqual(on.top, 32)
        XCTAssertEqual(on.bottom, 40)
        XCTAssertEqual(on.top + on.bottom, 72)
        let off = H.chromeInsets(enabled: false)
        XCTAssertEqual(off.top, 0)
        XCTAssertEqual(off.bottom, 0)
    }

    func testModalNeedsChromeTitleAndDismiss() {
        typealias H = DesktopChromeHostView<
            EmptyView, EmptyView
        >
        XCTAssertTrue(H.showsModal(
            enabled: true, hasTitle: true,
            hasDismissHandler: true
        ))
        XCTAssertFalse(H.showsModal(
            enabled: false, hasTitle: true,
            hasDismissHandler: true
        ))
        XCTAssertFalse(H.showsModal(
            enabled: true, hasTitle: false,
            hasDismissHandler: true
        ))
        XCTAssertFalse(H.showsModal(
            enabled: true, hasTitle: true,
            hasDismissHandler: false
        ))
    }

    // Mirror cycle 931: wizard sheet labels.
    func testStudioPlanWizardLabels931() {
        let labels = StudioPlanWizardLabels.english
        XCTAssertEqual(labels.primCount(1), "1 prim")
        XCTAssertEqual(labels.primCount(3), "3 prims")
        XCTAssertEqual(
            labels.localTextureCount(1),
            "1 local texture referenced"
        )
        XCTAssertEqual(
            labels.blockerMessage(
                .insufficientPrimCapacity(
                    required: 5, available: 2
                )
            ),
            "Not enough prim capacity: plan needs 5, "
                + "parcel has 2 remaining."
        )
        XCTAssertEqual(
            labels.parcelMessage(name: nil),
            "Parcel: —"
        )
        XCTAssertEqual(
            labels.capacityMessage(
                required: 4, remaining: nil
            ),
            "Prim capacity: 4 required / — remaining"
        )
        XCTAssertEqual(
            labels.quoteTotalMessage(price: 30),
            "Estimated upload fee: L$30"
        )
        let progress = StudioPlanRezProgress(
            phase: .rezzingPrims, currentStep: 0,
            totalSteps: 4, rezzedPrimsCount: 1,
            totalPrimsCount: 4, activeLabel: "Studio"
        )
        XCTAssertEqual(
            labels.phaseMessage(progress),
            "Rezzing prim 2 of 4: Studio"
        )
        XCTAssertEqual(
            labels.progressStepMessage(progress),
            "Step 1 of 4"
        )
        XCTAssertEqual(
            labels.completedMessage(
                rezzedCount: 1, linked: true
            ),
            "Rezzed and linked 1 prim."
        )
        let blocked = StudioPlanPreflightResult(
            parcelName: nil, canCreateObjects: false,
            remainingPrims: nil, requiredPrims: 1,
            blockers: []
        )
        XCTAssertEqual(
            labels.outcomeMessages(
                .blocked(preflight: blocked),
                failureLabels: .english
            ),
            ["This parcel does not allow you to "
                + "create objects here."]
        )
        XCTAssertEqual(
            labels.outcomeMessages(
                .completed(
                    rezzedCount: 2, linked: false,
                    uploadedTexturesCount: 1,
                    localIds: []
                ),
                failureLabels: .english
            ),
            ["Rezzed 2 prims.",
             "Uploaded 1 local texture."]
        )
    }

    func testDesktopMenuActionRouting1783() {
        typealias R = DesktopMenuActionRoutingPolicy
        XCTAssertEqual(
            R.command(for: .takeSnapshot),
            .captureSnapshot
        )
        XCTAssertEqual(
            R.command(for: .openPreferences),
            .openSettings
        )
        XCTAssertEqual(
            R.command(for: .openAo),
            .openAnimationOverrider
        )
        XCTAssertEqual(
            R.command(for: .toggleWorldMap),
            .openWorldMap
        )
        XCTAssertEqual(
            R.command(for: .toggleBuildTools),
            .openBuildStudio
        )
        XCTAssertEqual(
            R.command(for: .toggleFloater("inventory")),
            .openInventory
        )
        XCTAssertEqual(
            R.command(forFloaterId: "radar"),
            .openRadar
        )
        XCTAssertNil(R.command(forFloaterId: "chat"))
        XCTAssertNil(R.command(for: .toggleSit))
        XCTAssertEqual(
            R.command(for: .toggleSit, isSitting: false),
            .sitOnGround
        )
        XCTAssertEqual(
            R.command(for: .toggleSit, isSitting: true),
            .standUp
        )
        XCTAssertNil(R.command(for: .uploadAsset))
        XCTAssertNil(R.command(for: .logout))
        XCTAssertNil(R.command(for: .teleportHome))
        XCTAssertNil(R.command(for: .toggleFly))
    }

    func testDesktopChromeRootGate1783() {
        typealias Root = DesktopChromeRootView<EmptyView>
        XCTAssertFalse(Root.isEnabled(
            widthPt: 1024,
            desktopFloatersEnabled: false
        ))
        XCTAssertFalse(Root.isEnabled(
            widthPt: 719,
            desktopFloatersEnabled: true
        ))
        XCTAssertTrue(Root.isEnabled(
            widthPt: 720,
            desktopFloatersEnabled: true
        ))
        XCTAssertTrue(Root.shouldForwardNearbyChat(
            isConnected: true
        ))
        XCTAssertFalse(Root.shouldForwardNearbyChat(
            isConnected: false
        ))
        XCTAssertEqual(
            Root.clockText(
                date: Date(timeIntervalSince1970: 0),
                timeZone: TimeZone(
                    secondsFromGMT: 0
                )!
            ),
            "00:00"
        )
    }

    func testDesktopChromeBalanceText1784() {
        typealias Root = DesktopChromeRootView<EmptyView>
        let us = Locale(identifier: "en_US")
        XCTAssertEqual(
            Root.balanceText(
                balanceLinden: 4250,
                isPrivacyShieldActive: false,
                locale: us
            ),
            "L$ 4,250"
        )
        XCTAssertEqual(
            Root.balanceText(
                balanceLinden: 0,
                isPrivacyShieldActive: false,
                locale: us
            ),
            "L$ 0"
        )
        XCTAssertEqual(
            Root.balanceText(
                balanceLinden: nil,
                isPrivacyShieldActive: false,
                locale: us
            ),
            "L$ \u{2014}"
        )
        XCTAssertEqual(
            Root.balanceText(
                balanceLinden: 4250,
                isPrivacyShieldActive: true,
                locale: us
            ),
            "L$ \u{2022}\u{2022}\u{2022}\u{2022}"
        )
        XCTAssertEqual(
            Root.balanceText(
                balanceLinden: nil,
                isPrivacyShieldActive: true,
                locale: us
            ),
            "L$ \u{2022}\u{2022}\u{2022}\u{2022}"
        )
    }

    func testDesktopChromeFpsTelemetry1784() {
        func fpsText(
            _ fps: Int?, connected: Bool
        ) -> String {
            DesktopTelemetryPresentation(
                balance: "L$ 1",
                isConnected: connected,
                regionName: "Ahern",
                regionMaturity: nil,
                fps: fps,
                clockText: "12:00",
                labels: .english
            ).fpsText
        }
        XCTAssertEqual(fpsText(58, connected: true), "58 FPS")
        XCTAssertEqual(
            fpsText(nil, connected: true), "\u{2014} FPS"
        )
        XCTAssertEqual(
            fpsText(0, connected: true), "\u{2014} FPS"
        )
        XCTAssertEqual(
            fpsText(58, connected: false), "\u{2014} FPS"
        )
    }
}

// Session 1785: Privacy Shield state + masked balance.
final class PrivacyShieldState1785Tests: XCTestCase {
    func testIsActiveIsManualOrRecording() {
        XCTAssertFalse(PrivacyShieldState().isActive)
        XCTAssertTrue(
            PrivacyShieldState(manualEnabled: true).isActive
        )
        XCTAssertTrue(
            PrivacyShieldState(
                screenRecordingActive: true
            ).isActive
        )
        XCTAssertTrue(
            PrivacyShieldState(
                manualEnabled: true,
                screenRecordingActive: true
            ).isActive
        )
        XCTAssertEqual(
            PrivacyShieldState.manualDefaultsKey,
            "privacy_shield_manual_enabled"
        )
    }

    func testMaskedBalanceLabelDegrades() {
        typealias Labels = PrivacyShieldMaskedBalanceLabels
        XCTAssertEqual(
            Labels.english,
            "L$ \u{2022}\u{2022}\u{2022}\u{2022}"
        )
        XCTAssertEqual(
            Labels.label { _ in "" }, Labels.english
        )
        XCTAssertEqual(
            Labels.label { $0.rawValue }, Labels.english
        )
        XCTAssertEqual(
            Labels.label { _ in "privacy_shield_masked_balance" },
            Labels.english
        )
        XCTAssertEqual(
            Labels.label { _ in "  L$ \u{2022}\u{2022}  " },
            "L$ \u{2022}\u{2022}"
        )
        XCTAssertTrue(
            L10n.Shell.PrivacyShield.allKeys
                .contains(Labels.key)
        )
    }
}

final class RezStudioPlanWizardRootPolicy933Tests:
    XCTestCase {
    func testCanPresentTruthTable() {
        XCTAssertTrue(RezStudioPlanWizardRootPolicy
            .canPresent(isConnected: true,
                        isBuildSurfaceActive: true))
        XCTAssertFalse(RezStudioPlanWizardRootPolicy
            .canPresent(isConnected: false,
                        isBuildSurfaceActive: true))
        XCTAssertFalse(RezStudioPlanWizardRootPolicy
            .canPresent(isConnected: true,
                        isBuildSurfaceActive: false))
        XCTAssertFalse(RezStudioPlanWizardRootPolicy
            .canPresent(isConnected: false,
                        isBuildSurfaceActive: false))
    }

    func testBackgroundWarningOnlyWhenPresented() {
        XCTAssertTrue(RezStudioPlanWizardRootPolicy
            .shouldWarnOnBackground(
                isWizardPresented: true
            ))
        XCTAssertFalse(RezStudioPlanWizardRootPolicy
            .shouldWarnOnBackground(
                isWizardPresented: false
            ))
    }
}

// Session 1790: desktop chrome hideLocation gate.
final class DesktopChromeHideLocation1790Tests:
    XCTestCase {
    private typealias Root =
        DesktopChromeRootView<EmptyView>

    func testHideLocationSuppressesNameAndMaturity() {
        let gated = Root.regionTelemetry(
            regionName: "Ahern",
            regionMaturity: "M",
            hideLocation: true
        )
        XCTAssertNil(gated.name)
        XCTAssertNil(gated.maturity)
    }

    func testVisibleLocationPassesThrough() {
        let shown = Root.regionTelemetry(
            regionName: "Ahern",
            regionMaturity: "M",
            hideLocation: false
        )
        XCTAssertEqual(shown.name, "Ahern")
        XCTAssertEqual(shown.maturity, "M")
        let unknown = Root.regionTelemetry(
            regionName: nil,
            regionMaturity: nil,
            hideLocation: false
        )
        XCTAssertNil(unknown.name)
        XCTAssertNil(unknown.maturity)
    }

    func testGatedTelemetryRendersNoRegion() {
        let gated = Root.regionTelemetry(
            regionName: "Ahern",
            regionMaturity: "A",
            hideLocation: true
        )
        let presentation = DesktopTelemetryPresentation(
            balance: "L$ 1",
            isConnected: true,
            regionName: gated.name,
            regionMaturity: gated.maturity,
            fps: 58,
            clockText: "12:00",
            labels: .english
        )
        XCTAssertEqual(presentation.regionText, "\u{2014}")
        let shown = Root.regionTelemetry(
            regionName: "Ahern",
            regionMaturity: "A",
            hideLocation: false
        )
        XCTAssertEqual(
            DesktopTelemetryPresentation(
                balance: "L$ 1",
                isConnected: true,
                regionName: shown.name,
                regionMaturity: shown.maturity,
                fps: 58,
                clockText: "12:00",
                labels: .english
            ).regionText,
            "Ahern [A]"
        )
    }
}

/// Session 1803: desktop menu-item + dock localization
/// (Android bacca81e + a3cf768b). Static items carry
/// labelKey; View floater titles and separators do not.
final class DesktopMenuDockLocalization1803Tests: XCTestCase {
    func testStaticMenuItemsCarryLocalizedLabelKeys() {
        let menus: [DesktopMenuId] = [
            .file, .edit, .world, .build, .help,
        ]
        let items = menus.flatMap {
            DesktopChromeModel.menuItems(
                for: $0, floaters: []
            )
        }
        let staticItems = items.filter { !$0.isSeparator }
        XCTAssertEqual(staticItems.count, 31)
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: staticItems.map {
                ($0.id, $0.labelKey?.rawValue ?? "")
            }),
            [
                "file_upload": "shell.desktop.menu_item_file_upload",
                "file_snapshot": "shell.desktop.menu_item_file_snapshot",
                "file_preferences": "shell.desktop.menu_item_file_preferences",
                "file_appearance": "shell.desktop.menu_item_file_appearance",
                "file_logout": "shell.desktop.menu_item_file_logout",
                "edit_undo": "shell.desktop.menu_item_edit_undo",
                "edit_redo": "shell.desktop.menu_item_edit_redo",
                "edit_profile": "shell.desktop.menu_item_edit_profile",
                "edit_outfits": "shell.desktop.menu_item_edit_outfits",
                "edit_ao": "shell.desktop.menu_item_edit_ao",
                "edit_gestures": "shell.desktop.menu_item_edit_gestures",
                "world_teleport_home": "shell.desktop.menu_item_world_teleport_home",
                "world_map": "shell.desktop.menu_item_world_map",
                "world_minimap": "shell.desktop.menu_item_world_minimap",
                "world_places": "shell.desktop.menu_item_world_places",
                "world_fly": "shell.desktop.menu_item_world_fly",
                "world_sit": "shell.desktop.menu_item_world_sit",
                "world_environment": "shell.desktop.menu_item_world_environment",
                "world_parcel": "shell.desktop.menu_item_world_parcel",
                "build_tools": "shell.desktop.menu_item_build_tools",
                "build_focus": "shell.desktop.menu_item_build_focus",
                "build_move": "shell.desktop.menu_item_build_move",
                "build_rotate": "shell.desktop.menu_item_build_rotate",
                "build_stretch": "shell.desktop.menu_item_build_stretch",
                "build_script_debug": "shell.desktop.menu_item_build_script_debug",
                "build_area_search": "shell.desktop.menu_item_build_area_search",
                "help_shortcuts": "shell.desktop.menu_item_help_shortcuts",
                "help_diagnostics": "shell.desktop.menu_item_help_diagnostics",
                "help_avatar_health": "shell.desktop.menu_item_help_avatar_health",
                "help_cache": "shell.desktop.menu_item_help_cache",
                "help_about": "shell.desktop.menu_item_help_about",
            ]
        )
        XCTAssertTrue(
            items.filter(\.isSeparator)
                .allSatisfy { $0.labelKey == nil }
        )
        let view = DesktopChromeModel.menuItems(
            for: .view,
            floaters: [DesktopFloaterEntry(
                id: "chat", title: "Chat"
            )]
        )
        XCTAssertEqual(view.count, 1)
        XCTAssertNil(view[0].labelKey)
        XCTAssertEqual(view[0].label, "Chat")
    }

    func testDockButtonsCarryLocalizedKeys() {
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues:
                DesktopDockButtonId.allCases.map {
                    ($0.id, [
                        $0.labelKey.rawValue,
                        $0.contentDescriptionKey.rawValue,
                    ])
                }),
            [
                "fly": ["shell.desktop.dock_fly", "shell.desktop.dock_fly_cd"],
                "sit": ["shell.desktop.dock_sit", "shell.desktop.dock_sit_cd"],
                "snap": ["shell.desktop.dock_snap", "shell.desktop.dock_snap_cd"],
                "mini": ["shell.desktop.dock_mini", "shell.desktop.dock_mini_cd"],
                "inv": ["shell.desktop.dock_inv", "shell.desktop.dock_inv_cd"],
                "home": ["shell.desktop.dock_home", "shell.desktop.dock_home_cd"],
                "ao": ["shell.desktop.dock_ao", "shell.desktop.dock_ao_cd"],
                "sun": ["shell.desktop.dock_sun", "shell.desktop.dock_sun_cd"],
                "build": ["shell.desktop.dock_build", "shell.desktop.dock_build_cd"],
                "map": ["shell.desktop.dock_map", "shell.desktop.dock_map_cd"],
                "radar": ["shell.desktop.dock_radar", "shell.desktop.dock_radar_cd"],
                "voice": ["shell.desktop.dock_voice", "shell.desktop.dock_voice_cd"],
            ]
        )
    }
}

/// Mirror cycle 947: desktop menu-header + keyboard-
/// shortcut group localization (Android 6ae4c358
/// shortcut groups; menu headers s1803-owed).
final class DesktopShortcutGroupLocalization947Tests: XCTestCase {
    func testMenuHeadersCarryLocalizedLabelKeys() {
        XCTAssertEqual(
            DesktopMenuId.allCases.map(\.rawValue),
            ["file", "edit", "view", "world", "build", "help"]
        )
        XCTAssertEqual(
            DesktopMenuId.allCases.map { $0.labelKey.rawValue },
            [
                "shell.desktop.menu_file",
                "shell.desktop.menu_edit",
                "shell.desktop.menu_view",
                "shell.desktop.menu_world",
                "shell.desktop.menu_build",
                "shell.desktop.menu_help",
            ]
        )
        XCTAssertEqual(
            DesktopMenuId.allCases.map(\.label),
            ["File", "Edit", "View", "World", "Build", "Help"]
        )
    }

    func testShortcutGroupsOrderLabelsAndKeys() {
        XCTAssertEqual(
            DesktopShortcutSheetGroup.allCases.map(\.rawValue),
            ["desktop_menu", "build_mode", "floaters_windows"]
        )
        XCTAssertEqual(
            DesktopShortcutSheetGroup.allCases.map(\.label),
            ["Desktop Menu", "Build Mode", "Floaters & Windows"]
        )
        XCTAssertEqual(
            DesktopShortcutSheetGroup.allCases.map {
                $0.labelKey.rawValue
            },
            [
                "shell.desktop.shortcut_group_desktop_menu",
                "shell.desktop.shortcut_group_build_mode",
                "shell.desktop.shortcut_group_floaters_windows",
            ]
        )
    }
}

/// Session 1804: shortcut sheet item localization
/// (Android f111e663 sheetLabelRes x26).
final class DesktopShortcutItemLocalization1804Tests: XCTestCase {
    func testItemsOrderGroupsAndKeys() {
        XCTAssertEqual(DesktopShortcutSheetItem.all.count, 26)
        XCTAssertEqual(DesktopShortcutSheetItem.all.map(\.id), ["take_snapshot", "preferences", "theme_studio", "upload_asset", "teleport_home", "world_map", "mini_map", "places_landmarks", "sit_stand", "toggle_build_tools", "build_focus", "build_move", "build_rotate", "build_stretch", "nearby_chat", "inventory", "search", "outfits_appearance", "friends", "groups", "radar", "objects", "teleport", "my_profile", "diagnostics_stats", "cycle_side_pane"])
        XCTAssertEqual(DesktopShortcutSheetItem.sections().map(\.group), [.desktopMenu, .buildMode, .floatersAndWindows])
        XCTAssertEqual(DesktopShortcutSheetItem.sections().map { $0.items.count }, [9, 5, 12])
        XCTAssertEqual(DesktopShortcutSheetItem.all.map { $0.labelKey.rawValue }, DesktopShortcutSheetItem.all.map { "shell.desktop.shortcut_" + $0.id })
    }

    func testLabelsAndChordsVerbatim() {
        let byId = Dictionary(uniqueKeysWithValues: DesktopShortcutSheetItem.all.map { ($0.id, $0) })
        XCTAssertEqual(byId["take_snapshot"]?.label, "Take Snapshot")
        XCTAssertEqual(byId["take_snapshot"]?.chordDisplay, "Ctrl+Shift+S")
        XCTAssertEqual(byId["sit_stand"]?.chordDisplay, "Alt+Shift+S")
        XCTAssertEqual(byId["toggle_build_tools"]?.label, "Toggle Build Tools")
        XCTAssertEqual(byId["cycle_side_pane"]?.chordDisplay, "Ctrl+Tab")
        XCTAssertTrue(DesktopShortcutSheetItem.sections(items: []).isEmpty)
    }
}

/// Mirror cycle 948: shortcut sheet consumer.
final class DesktopShortcutSheetView948Tests: XCTestCase {
    func testPolicyConstantsAndIdentifiers() {
        XCTAssertEqual(DesktopShortcutSheetPolicy.rowMinHeight, 44)
        XCTAssertEqual(DesktopShortcutSheetPolicy.sheetIdentifier, "desktop_shortcut_sheet")
        XCTAssertEqual(DesktopShortcutSheetPolicy.rowIdentifier("take_snapshot"), "desktop_shortcut_take_snapshot")
        XCTAssertEqual(DesktopShortcutSheetPolicy.sectionIdentifier(.floatersAndWindows), "desktop_shortcut_group_floaters_windows")
    }

    func testSheetSectionsCoverAllItemsOnce() {
        let sections = DesktopShortcutSheetItem.sections()
        XCTAssertEqual(sections.flatMap { $0.items }.map(\.id), DesktopShortcutSheetItem.all.map(\.id))
        XCTAssertEqual(L10n.Shell.Desktop.menuItemHelpShortcuts.rawValue, "shell.desktop.menu_item_help_shortcuts")
    }
}

/// Session 1805: Help > Keyboard Shortcuts
/// presentation wiring for the c948 sheet.
final class DesktopShortcutSheetPresentation1805Tests: XCTestCase {
    func testOnlyShortcutsActionPresentsSheet() {
        XCTAssertTrue(DesktopShortcutSheetPolicy.presentsSheet(for: .showKeyboardShortcuts))
        XCTAssertFalse(DesktopShortcutSheetPolicy.presentsSheet(for: .openDiagnostics))
        XCTAssertFalse(DesktopShortcutSheetPolicy.presentsSheet(for: .takeSnapshot))
        XCTAssertFalse(DesktopShortcutSheetPolicy.presentsSheet(for: .toggleFloater("inventory")))
        XCTAssertFalse(DesktopShortcutSheetPolicy.presentsSheet(for: .openAbout))
    }

    func testShortcutsActionStillHasNoRouterCommand() {
        XCTAssertNil(DesktopMenuActionRoutingPolicy.command(for: .showKeyboardShortcuts))
    }
}

// Session 1810: chamfered floater shape kinds +
// Stargate tactical frame (Android 02a7f0c9).
final class SheetChromeChamfer1810Tests: XCTestCase {
    private func look(
        _ head: HeadStyle, _ card: CardStyle
    ) -> LayoutLook {
        LayoutLook(head: head, card: card, seg: .fill,
                   chips: true, gap: 4)
    }

    func testStargateTacticalFrame() {
        let plan = SheetChromeAdaptationPolicy.plan(
            look: look(.stack, .soft), isActive: true,
            navChrome: .stargateCommand,
            panelWidthPt: 360
        )
        XCTAssertTrue(plan.isStargateTacticalFrame)
        XCTAssertEqual(plan.panelShapeKind, .cutCorner)
        XCTAssertEqual(
            plan.actionButtonShapeKind, .cutCorner
        )
        XCTAssertEqual(plan.tacticalChamferSize, 6)
        XCTAssertTrue(plan.tacticalShowChevronNotches)
        XCTAssertTrue(plan.tacticalAccentIsPrimary)
        let shaded = SheetChromeAdaptationPolicy.plan(
            look: look(.stack, .soft), isActive: false,
            navChrome: .stargateCommand,
            isShaded: true, panelWidthPt: 360
        )
        XCTAssertEqual(shaded.tacticalChamferSize, 4)
        XCTAssertFalse(shaded.tacticalShowChevronNotches)
        XCTAssertFalse(shaded.tacticalAccentIsPrimary)
        let narrow = SheetChromeAdaptationPolicy.plan(
            look: look(.stack, .soft), isActive: true,
            navChrome: .stargateCommand,
            panelWidthPt: 239
        )
        XCTAssertFalse(narrow.tacticalShowChevronNotches)
    }

    func testChamferCardWithoutTactical() {
        let cyber = SheetChromeAdaptationPolicy.plan(
            look: look(.sweep, .chamfer), isActive: true
        )
        XCTAssertFalse(cyber.isStargateTacticalFrame)
        XCTAssertEqual(cyber.panelShapeKind, .cutCorner)
        XCTAssertEqual(
            cyber.actionButtonShapeKind, .cutCorner
        )
    }

    func testRoundedBevelSweepAndZeroRadius() {
        let plain = SheetChromeAdaptationPolicy.plan(
            look: look(.stack, .soft), isActive: true
        )
        XCTAssertEqual(plain.panelShapeKind, .rounded)
        XCTAssertEqual(
            plain.actionButtonShapeKind, .rounded
        )
        let bevel = SheetChromeAdaptationPolicy.plan(
            look: look(.titlebar, .bevel), isActive: true,
            shadowPolicy: .bevel
        )
        XCTAssertEqual(bevel.panelShapeKind, .rectangle)
        XCTAssertEqual(
            bevel.actionButtonShapeKind, .rectangle
        )
        let sweep = SheetChromeAdaptationPolicy.plan(
            look: look(.sweep, .cap), isActive: true,
            navChrome: .lcarsSplitFrame
        )
        XCTAssertEqual(sweep.panelShapeKind, .rounded)
        XCTAssertEqual(sweep.actionButtonShapeKind, .pill)
        var square = DesktopAdaptation.default
        square.windowChrome.panelRadius = 0
        square.windowChrome.controlRadius = 0
        let zero = SheetChromeAdaptationPolicy.plan(
            look: look(.stack, .chamfer), isActive: true,
            adaptation: square
        )
        XCTAssertEqual(zero.panelShapeKind, .rectangle)
        XCTAssertEqual(
            zero.actionButtonShapeKind, .rectangle
        )
    }
}

// Session 1923: tab-row indicator suppression
// (Android b50feb83).
final class TabIndicatorSuppression1923Tests: XCTestCase {
    func testRetroBevelAquaGlossHideIndicator() {
        for key in ["win95", "winamp", "mac_aqua",
                    "frutiger_aero"] {
            XCTAssertEqual(
                SurfaceChromePolicy.showTabIndicator(
                    forLayoutKey: key), false, key)
        }
        XCTAssertTrue(SurfaceChromePolicy
            .usesRetroBevelChrome(forLayoutKey: "win95"))
        XCTAssertTrue(SurfaceChromePolicy
            .usesRetroBevelChrome(forLayoutKey: "winamp"))
    }

    func testOthersKeepIndicator() {
        // Tactile bevel is not retro bevel chrome;
        // skeuomorph suppression is s1935 below.
        XCTAssertFalse(SurfaceChromePolicy
            .usesRetroBevelChrome(forLayoutKey: "skeuomorph"))
        for key in ["terminal", "pipboy",
                    "metro", "liquid_glass", "orbital",
                    "compact", "m3_expressive", "lcars"] {
            XCTAssertEqual(
                SurfaceChromePolicy.showTabIndicator(
                    forLayoutKey: key), true, key)
        }
    }

    func testUnknownAndNilKeysAreNil() {
        XCTAssertNil(SurfaceChromePolicy.showTabIndicator(
            forLayoutKey: "no_such_pack"))
        XCTAssertNil(SurfaceChromePolicy.showTabIndicator(
            forLayoutKey: nil))
        XCTAssertFalse(SurfaceChromePolicy
            .usesRetroBevelChrome(forLayoutKey: nil))
    }
}

// Session 1924: non-LCARS desktopAdaptation
// sanitization (Android 3cc5035a).
final class NonLcarsDesktopAdaptation1924Tests:
    XCTestCase {
    func testLcarsPaletteOnLcarsLayoutUntouched() {
        let resolved = DesktopAdaptation.resolved(
            paletteKey: "lcars", layoutKey: "lcars")
        XCTAssertEqual(
            resolved,
            DesktopAdaptation.forPaletteKey("lcars"))
        XCTAssertEqual(
            resolved.windowChrome.headerStyle,
            .lcarsElbow)
        XCTAssertTrue(resolved.sweep.showElbowBar)
    }

    func testLcarsPaletteSanitizedOnOtherLayouts() {
        for key in ["terminal", "pipboy", "metro",
                    "cyberpunk", "no_such_pack"] {
            let resolved = DesktopAdaptation.resolved(
                paletteKey: "lcars_blue",
                layoutKey: key)
            XCTAssertEqual(
                resolved.windowChrome.headerStyle,
                .standard, key)
            XCTAssertFalse(
                resolved.sweep.showElbowBar, key)
            // Non-elbow palette tokens survive.
            XCTAssertEqual(
                resolved.sweep.elbowWidth, 36, key)
        }
        let nilLayout = DesktopAdaptation.resolved(
            paletteKey: "lcars", layoutKey: nil)
        XCTAssertFalse(nilLayout.sweep.showElbowBar)
        XCTAssertEqual(
            nilLayout.windowChrome.headerStyle,
            .standard)
    }

    func testNonElbowAdaptationOnlyLosesElbowBar() {
        // Navy palette on LCARS layout: untouched.
        XCTAssertEqual(
            DesktopAdaptation.resolved(
                paletteKey: "navy", layoutKey: "lcars"),
            DesktopAdaptation.forPaletteKey("navy"))
        // Schema default off LCARS: header was
        // already standard, only the bar drops.
        var expected = DesktopAdaptation.default
        expected.sweep.showElbowBar = false
        XCTAssertEqual(
            DesktopAdaptation.resolved(
                paletteKey: nil, layoutKey: "metro"),
            expected)
        XCTAssertTrue(
            DesktopAdaptation.default.sweep.showElbowBar)
    }
}

// Session 1925: floater elbow chrome gated on
// LCARS split-frame sweep layouts (Android
// e66cc1a9 + a8e48775).
final class FloaterElbowGate1925Tests: XCTestCase {
    private func look(
        _ head: HeadStyle, _ card: CardStyle
    ) -> LayoutLook {
        LayoutLook(head: head, card: card, seg: .fill,
                   chips: true, gap: 6)
    }

    func testSweepDeskNeedsSplitFrame() {
        let sweepCap = look(.sweep, .cap)
        XCTAssertTrue(SheetChromeAdaptationPolicy
            .isSweepDesk(
                look: sweepCap,
                navChrome: .lcarsSplitFrame))
        XCTAssertFalse(SheetChromeAdaptationPolicy
            .isSweepDesk(look: sweepCap, navChrome: nil))
        XCTAssertFalse(SheetChromeAdaptationPolicy
            .isSweepDesk(
                look: sweepCap, navChrome: .bottomDock))
        XCTAssertFalse(SheetChromeAdaptationPolicy
            .isSweepDesk(
                look: look(.sweep, .chamfer),
                navChrome: .lcarsSplitFrame))
    }

    func testElbowBarAndBadgeShareGate() {
        let lcars = SheetChromeAdaptationPolicy.plan(
            look: look(.sweep, .cap), isActive: true,
            navChrome: .lcarsSplitFrame
        )
        XCTAssertTrue(lcars.showElbowBar)
        XCTAssertTrue(lcars.elbowBadgeVisible)
        // Sweep head off the split frame: no elbow
        // chrome, no pill, plain border/padding.
        let offFrame = SheetChromeAdaptationPolicy.plan(
            look: look(.sweep, .cap), isActive: true,
            navChrome: .bottomDock
        )
        XCTAssertFalse(offFrame.isSweepDesk)
        XCTAssertFalse(offFrame.showElbowBar)
        XCTAssertFalse(offFrame.elbowBadgeVisible)
        XCTAssertEqual(
            offFrame.actionButtonStyle, .outlined)
        XCTAssertEqual(offFrame.borderWidth, 1)
        XCTAssertEqual(offFrame.headerLeadingPadding, 9)
    }

    func testSweepDeskWithoutElbowBarToken() {
        var adaptation = DesktopAdaptation.default
        adaptation.sweep.showElbowBar = false
        let plan = SheetChromeAdaptationPolicy.plan(
            look: look(.sweep, .cap), isActive: true,
            adaptation: adaptation,
            navChrome: .lcarsSplitFrame
        )
        XCTAssertTrue(plan.isSweepDesk)
        XCTAssertFalse(plan.showElbowBar)
        XCTAssertFalse(plan.elbowBadgeVisible)
    }
}

// Session 1935: Skeuomorph tab indicator suppression
// (Android 5c1ff298). The recessed tactile bevel alone
// marks the active tab; the Material-style indicator
// would double-mark it, as with retro/aqua/gloss.
final class SkeuomorphTabIndicator1935Tests: XCTestCase {
    func testSkeuomorphHidesIndicator() {
        XCTAssertTrue(SurfaceChromePolicy
            .usesSkeuomorphTactileBevel(
                forLayoutKey: "skeuomorph"))
        XCTAssertEqual(
            SurfaceChromePolicy.showTabIndicator(
                forLayoutKey: "skeuomorph"), false)
    }

    func testTactileIsOnlySkeuomorph() {
        for key in ["win95", "winamp", "terminal",
                    "pipboy", "mac_aqua",
                    "frutiger_aero", "no_such_pack"] {
            XCTAssertFalse(SurfaceChromePolicy
                .usesSkeuomorphTactileBevel(
                    forLayoutKey: key), key)
        }
        XCTAssertFalse(SurfaceChromePolicy
            .usesSkeuomorphTactileBevel(forLayoutKey: nil))
        // Retro/aqua/gloss suppression unchanged.
        for key in ["win95", "winamp", "mac_aqua",
                    "frutiger_aero"] {
            XCTAssertEqual(
                SurfaceChromePolicy.showTabIndicator(
                    forLayoutKey: key), false, key)
        }
    }

    func testDesktopCameraHudWidth1950() {
        typealias P = DesktopCameraHudWidthPolicy
        // Standard pack at 1x: exact 200 base.
        XCTAssertEqual(P.minWidthPt(
            gridSpacingPt: 4), 200, accuracy: 0.001)
        // Spacious density padding + spacing
        // outgrow the base: 40 + 144 + 28 + 2
        // border inset (Android wave42 b8c6698d).
        XCTAssertEqual(P.panelBorderInsetPt, 2)
        XCTAssertEqual(P.minWidthPt(
            gridSpacingPt: 14,
            horizontalPaddingPt: 20),
            214, accuracy: 0.001)
        // Scale clamps 0.75...1.40, garbage 1.
        XCTAssertEqual(P.clampClusterScale(9), 1.4,
                       accuracy: 0.001)
        XCTAssertEqual(P.clampClusterScale(0), 0.75,
                       accuracy: 0.001)
        XCTAssertEqual(P.clampClusterScale(.nan), 1,
                       accuracy: 0.001)
        XCTAssertEqual(P.minWidthPt(
            gridSpacingPt: 4, hudScale: 1.4),
            280, accuracy: 0.001)
        // 0.75x: touch floor holds, grid wins;
        // border inset keeps buttons at target.
        XCTAssertEqual(P.minWidthPt(
            gridSpacingPt: 4, hudScale: 0.75),
            170, accuracy: 0.001)
        XCTAssertEqual(P.scaledTouchTargetPt(
            hudScale: 0.75), 48, accuracy: 0.001)
        // Garbage padding/spacing sanitise.
        XCTAssertEqual(P.minWidthPt(
            gridSpacingPt: -4,
            horizontalPaddingPt: -8),
            200, accuracy: 0.001)
        // Hard floor and cap raised to it.
        XCTAssertEqual(P.hardMinWidthPt(
            gridSpacingPt: 14,
            horizontalPaddingPt: 20),
            214, accuracy: 0.001)
        XCTAssertEqual(P.effectiveMaxWidthPt(
            maxWidthPt: 180, gridSpacingPt: 14,
            horizontalPaddingPt: 20) ?? -1,
            214, accuracy: 0.001)
        XCTAssertNil(P.effectiveMaxWidthPt(
            maxWidthPt: nil, gridSpacingPt: 4))
        XCTAssertEqual(P.boundedMinWidthPt(
            gridSpacingPt: 14,
            horizontalPaddingPt: 20,
            maxWidthPt: 180), 214, accuracy: 0.001)
    }

    func testHudLayoutPreviewCount1950() {
        typealias C = HudLayoutPreviewCountPolicy
        XCTAssertEqual(
            C.count(visible: 6, totalClusters: 10),
            C.Count(visible: 6, total: 10))
        XCTAssertEqual(
            C.count(visible: 99, totalClusters: 10),
            C.Count(visible: 10, total: 10))
        XCTAssertEqual(
            C.count(visible: -1, totalClusters: 10),
            C.Count(visible: 0, total: 10))
        XCTAssertEqual(
            C.count(visible: 3, totalClusters: 0),
            C.Count(visible: 0, total: 0))
    }

    func testDesktopCameraHudHost1951() {
        typealias H = DesktopCameraHudHostPolicy
        // Standard pack: spacing passes through,
        // fixed 200 width, density header pads.
        let standard = H.decision(
            baseGridSpacingPt: 12,
            menuItemVerticalPaddingPt: 6)
        XCTAssertEqual(standard.gridSpacingPt, 12,
                       accuracy: 0.001)
        XCTAssertEqual(standard.buttonMinSizePt, 48,
                       accuracy: 0.001)
        XCTAssertEqual(standard.boundedMinWidthPt,
                       200, accuracy: 0.001)
        XCTAssertEqual(
            standard.effectiveMaxWidthPt ?? -1, 320,
            accuracy: 0.001)
        XCTAssertFalse(standard.usesIntrinsicMaxWidth)
        XCTAssertEqual(standard.fixedWidthPt ?? -1,
                       200, accuracy: 0.001)
        XCTAssertEqual(standard.headerStartPaddingPt,
                       8, accuracy: 0.001)
        XCTAssertEqual(standard.headerTopPaddingPt, 6,
                       accuracy: 0.001)
        XCTAssertEqual(standard.headerBottomPaddingPt,
                       0, accuracy: 0.001)
        // Spacing clamps at max(14, base): 12 at
        // 1.4x stops at 14, 20 keeps its base cap.
        XCTAssertEqual(H.gridSpacingPt(
            baseGridSpacingPt: 12, hudScale: 1.4),
            14, accuracy: 0.001)
        XCTAssertEqual(H.gridSpacingPt(
            baseGridSpacingPt: 20, hudScale: 1.4),
            20, accuracy: 0.001)
        XCTAssertEqual(H.gridSpacingPt(
            baseGridSpacingPt: 2, hudScale: 1),
            4, accuracy: 0.001)
        // Mac-aqua asymmetry: header start 4,
        // minimum still reserves padding twice.
        let aqua = H.decision(
            baseGridSpacingPt: 12,
            horizontalPaddingPt: 20,
            menuItemVerticalPaddingPt: 6,
            isMacAqua: true)
        XCTAssertEqual(aqua.headerStartPaddingPt, 4,
                       accuracy: 0.001)
        XCTAssertEqual(aqua.headerEndPaddingPt, 20,
                       accuracy: 0.001)
        XCTAssertEqual(aqua.headerBottomPaddingPt, 4,
                       accuracy: 0.001)
        XCTAssertEqual(aqua.boundedMinWidthPt, 208,
                       accuracy: 0.001)
        // Font scale > 1: intrinsic width mode,
        // no fixed width; preview count live.
        let largeText = H.decision(
            baseGridSpacingPt: 12,
            menuItemVerticalPaddingPt: 6,
            fontScale: 1.3,
            previewVisible: 6,
            previewTotalClusters: 10)
        XCTAssertTrue(largeText.usesIntrinsicMaxWidth)
        XCTAssertNil(largeText.fixedWidthPt)
        XCTAssertEqual(largeText.previewCount.visible,
                       6)
        XCTAssertEqual(largeText.previewCount.total,
                       10)
        // Garbage inputs sanitise, never crash
        // or widen: scale 1, spacing floor 4,
        // pads 0, fixed width, count clamped.
        let garbage = H.decision(
            baseGridSpacingPt: .nan,
            hudScale: .nan,
            horizontalPaddingPt: -8,
            menuItemVerticalPaddingPt: -1,
            fontScale: .nan,
            previewVisible: 99,
            previewTotalClusters: 10)
        XCTAssertEqual(garbage.clampedScale, 1,
                       accuracy: 0.001)
        XCTAssertEqual(garbage.gridSpacingPt, 4,
                       accuracy: 0.001)
        XCTAssertEqual(garbage.headerStartPaddingPt,
                       0, accuracy: 0.001)
        XCTAssertEqual(garbage.fixedWidthPt ?? -1,
                       200, accuracy: 0.001)
        XCTAssertEqual(garbage.previewCount.visible,
                       10)
        // Unspecified max stays nil end to end.
        let uncapped = H.decision(
            baseGridSpacingPt: 12,
            menuItemVerticalPaddingPt: 6,
            maxWidthPt: nil)
        XCTAssertNil(uncapped.effectiveMaxWidthPt)
        XCTAssertEqual(uncapped.boundedMinWidthPt,
                       200, accuracy: 0.001)
    }

    func testHudPreviewMergedSemantics1066() {
        let plan = HudLayoutPreviewMergedSemanticsPolicy.plan(
            tagPrefix: " hud_layout ",
            orientationLabel: " Portrait ",
            visible: 6,
            totalClusters: 10,
            globalScalePercent: 110,
            horizontalPaddingPercent: 5,
            topPaddingPercent: 2,
            bottomPaddingPercent: 3)
        XCTAssertTrue(plan.mergedElement)
        XCTAssertTrue(plan.childrenHidden)
        XCTAssertEqual(
            plan.previewIdentifier, "hud_layout_preview")
        XCTAssertEqual(plan.orientationLabel, "Portrait")
        XCTAssertEqual(plan.visibleCount, 6)
        XCTAssertEqual(plan.totalCount, 10)
        XCTAssertEqual(plan.globalScalePercent, 110)
        XCTAssertEqual(plan.horizontalPaddingPercent, 5)
        XCTAssertEqual(plan.topPaddingPercent, 2)
        XCTAssertEqual(plan.bottomPaddingPercent, 3)
        // Garbage: visible clamps to the live total,
        // percents floor at zero, blank prefix and
        // orientation drop out instead of speaking
        // whitespace or a bare tag.
        let garbage = HudLayoutPreviewMergedSemanticsPolicy
            .plan(
                tagPrefix: "  ",
                orientationLabel: " ",
                visible: 99,
                totalClusters: 10,
                globalScalePercent: -5,
                horizontalPaddingPercent: -1,
                topPaddingPercent: -2,
                bottomPaddingPercent: -3)
        XCTAssertNil(garbage.previewIdentifier)
        XCTAssertNil(garbage.orientationLabel)
        XCTAssertEqual(garbage.visibleCount, 10)
        XCTAssertEqual(garbage.totalCount, 10)
        XCTAssertEqual(garbage.globalScalePercent, 0)
        XCTAssertEqual(garbage.horizontalPaddingPercent, 0)
        XCTAssertEqual(garbage.topPaddingPercent, 0)
        XCTAssertEqual(garbage.bottomPaddingPercent, 0)
        // Garbage total is 0/0, never the old 6/6.
        let empty = HudLayoutPreviewMergedSemanticsPolicy
            .plan(
                tagPrefix: "hud",
                orientationLabel: "Landscape",
                visible: 6,
                totalClusters: -4,
                globalScalePercent: 100,
                horizontalPaddingPercent: 0,
                topPaddingPercent: 0,
                bottomPaddingPercent: 0)
        XCTAssertEqual(empty.visibleCount, 0)
        XCTAssertEqual(empty.totalCount, 0)
    }
}

// Session 2031: floater drag elevation (Android
// 6d832dfa numbers verbatim).
final class FloaterDragElevationPolicyTests: XCTestCase {
    func testDragDeltaOnlyForElevated() {
        XCTAssertEqual(
            FloaterDragElevationPolicy
                .dragElevationDeltaPt(shadowPolicy: .elevated),
            6)
        XCTAssertEqual(
            FloaterDragElevationPolicy
                .dragElevationDeltaPt(shadowPolicy: .bevel),
            0)
        XCTAssertEqual(
            FloaterDragElevationPolicy
                .dragElevationDeltaPt(shadowPolicy: .none),
            0)
    }

    func testDragDeltaByLayoutKey() {
        for key in ["winamp", "win95", "pipboy",
                    "brutalist", "lcars", "metro"] {
            XCTAssertEqual(
                FloaterDragElevationPolicy
                    .dragElevationDeltaPt(forLayoutKey: key),
                0, key)
        }
        XCTAssertEqual(
            FloaterDragElevationPolicy
                .dragElevationDeltaPt(
                    forLayoutKey: "m3_expressive"),
            6)
        // Pipboy shadow policy itself is none now.
        XCTAssertEqual(
            SemanticLookPrimitivesPolicy
                .shadowPolicy(forKey: "pipboy"), .none)
    }

    func testEffectiveElevationAndroidNumbers() {
        // Bevel/none: dragging never lifts, even with a
        // stale positive delta (Android base 8, delta 6).
        for policy in [ShadowPolicy.bevel, .none] {
            XCTAssertEqual(
                FloaterDragElevationPolicy
                    .effectiveElevationPt(
                        baseElevationPt: 8,
                        isDragging: true,
                        dragElevationDeltaPt: 6,
                        shadowPolicy: policy),
                8)
        }
        // Winamp end-to-end: 0; m3_expressive: 6.
        XCTAssertEqual(
            FloaterDragElevationPolicy.effectiveElevationPt(
                baseElevationPt: 0, isDragging: true,
                dragElevationDeltaPt:
                    FloaterDragElevationPolicy
                        .dragElevationDeltaPt(
                            forLayoutKey: "winamp"),
                shadowPolicy:
                    SemanticLookPrimitivesPolicy
                        .shadowPolicy(forKey: "winamp")),
            0)
        XCTAssertEqual(
            FloaterDragElevationPolicy.effectiveElevationPt(
                baseElevationPt: 0, isDragging: true,
                dragElevationDeltaPt:
                    FloaterDragElevationPolicy
                        .dragElevationDeltaPt(
                            forLayoutKey: "m3_expressive"),
                shadowPolicy:
                    SemanticLookPrimitivesPolicy
                        .shadowPolicy(
                            forKey: "m3_expressive")),
            6)
        // Not dragging: base unchanged even elevated.
        XCTAssertEqual(
            FloaterDragElevationPolicy.effectiveElevationPt(
                baseElevationPt: 8, isDragging: false,
                dragElevationDeltaPt: 6,
                shadowPolicy: .elevated),
            8)
    }

    func testGarbageInputsSanitised() {
        XCTAssertEqual(
            FloaterDragElevationPolicy.effectiveElevationPt(
                baseElevationPt: .nan, isDragging: true,
                dragElevationDeltaPt: 6,
                shadowPolicy: .elevated),
            6)
        XCTAssertEqual(
            FloaterDragElevationPolicy.effectiveElevationPt(
                baseElevationPt: 8, isDragging: true,
                dragElevationDeltaPt: .infinity,
                shadowPolicy: .elevated),
            8)
        XCTAssertEqual(
            FloaterDragElevationPolicy.effectiveElevationPt(
                baseElevationPt: 8, isDragging: true,
                dragElevationDeltaPt: -6,
                shadowPolicy: .elevated),
            8)
    }
}
