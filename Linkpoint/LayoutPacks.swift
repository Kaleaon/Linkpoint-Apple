// Generated from DesignTokens/canonical-tokens.json by
// scripts/generate_design_tokens.py — DO NOT EDIT BY HAND.
// Schema version: 6
// Source commit: d51a9027bce16e7e0d274a165305fe76c5df89b3
// Content hash: sha256:fec87e7e2312acbf08d6a2b98b1d532a6dc30c0287c8a095594bfc524e7bcb39

import Foundation
import SwiftUI

/// The 21 canonical schema v6 layout packs.
enum LayoutPacks {
    static let schemaVersion: Int = 6
    static let sourceCommit: String = "d51a9027bce16e7e0d274a165305fe76c5df89b3"
    static let contentHash: String = "sha256:fec87e7e2312acbf08d6a2b98b1d532a6dc30c0287c8a095594bfc524e7bcb39"

    static let defaultDesktopAdaptation = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .standard,
            cornerStyle: .rounded,
            panelRadius: 10,
            controlRadius: 8,
            borderWidth: 1,
            shadow: DesktopShadowSpec(
                enabled: true,
                offsetX: 0,
                offsetY: 14,
                blurRadius: 36,
                colorAlpha: 128.0 / 255.0,
                color: .black
            )
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.06,
            textTransform: .uppercase,
            dropdownRadius: 10,
            dropdownShadow: DesktopShadowSpec(
                enabled: true,
                offsetX: 0,
                offsetY: 12,
                blurRadius: 28,
                colorAlpha: 102.0 / 255.0,
                color: .black
            )
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 8,
            dockAlignment: .left,
            quickChatBorderRadius: 8
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 10,
            buttonRadius: 8,
            shadow: DesktopShadowSpec(
                enabled: true,
                offsetX: 0,
                offsetY: 8,
                blurRadius: 20,
                colorAlpha: 77.0 / 255.0,
                color: .black
            )
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 30,
            titleCapRadius: 10,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    static let terminal = LayoutPack(
        key: "terminal",
        name: "Terminal",
        subtitle: "1dp wireframes, 4dp corners, monospace telemetry, command bar",
        navChrome: .bottomTerminal,
        cornerSmall: 4, cornerMedium: 4, cornerLarge: 8,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .monospaced, bodyDesign: .monospaced,
        spacingUnit: 12,
        headerLetterSpacing: 1.2,
        headlineWeight: .bold,
        canonicalId: "terminal",
        navIndicatorRadius: CornerRadiiPt(topStart: 4, topEnd: 4, bottomEnd: 4, bottomStart: 4),
        displayFontToken: "JETBRAINS_MONO",
        bodyFontToken: "JETBRAINS_MONO",
        cornerProfile: "SHARP",
        densityProfile: "STANDARD",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .stack, card: .box, seg: .fill, chips: true, gap: 9),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let pipBoy = LayoutPack(
        key: "pipboy",
        name: "Pip-Boy",
        subtitle: "CRT wrist console, notched tabs, scanlines & telemetry bar",
        navChrome: .pipBoy,
        cornerSmall: 2, cornerMedium: 2, cornerLarge: 2,
        borderWidth: 1.5,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .monospaced, bodyDesign: .monospaced,
        spacingUnit: 12,
        headerLetterSpacing: 1.3,
        headlineWeight: .bold,
        canonicalId: "pipboy",
        navIndicatorRadius: CornerRadiiPt(topStart: 2, topEnd: 2, bottomEnd: 2, bottomStart: 2),
        displayFontToken: "SHARE_TECH_MONO",
        bodyFontToken: "SHARE_TECH_MONO",
        cornerProfile: "SHARP",
        densityProfile: "STANDARD",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .none,
        canonicalLook: LayoutLook(head: .stack, card: .crt, seg: .fill, chips: true, gap: 10),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let win95 = LayoutPack(
        key: "win95",
        name: "Windows 95",
        subtitle: "Chiseled 3D beveled frames, classic titlebars & Start taskbar",
        navChrome: .win95Classic,
        cornerSmall: 0, cornerMedium: 0, cornerLarge: 0,
        borderWidth: 1.5,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 12,
        headerLetterSpacing: 0,
        headlineWeight: .bold,
        canonicalId: "retro_os",
        navIndicatorRadius: CornerRadiiPt(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        displayFontToken: "SANS_SERIF",
        bodyFontToken: "SANS_SERIF",
        cornerProfile: "SHARP",
        densityProfile: "STANDARD",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .bevel,
        canonicalLook: LayoutLook(head: .titlebar, card: .bevel, seg: .fill, chips: true, gap: 8),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let swiss = LayoutPack(
        key: "swiss",
        name: "Swiss Grid",
        subtitle: "Strict left rail, zero corner radius, grotesque type & hairline rules",
        navChrome: .swissGrid,
        cornerSmall: 0, cornerMedium: 0, cornerLarge: 0,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 16,
        headerLetterSpacing: 0.2,
        headlineWeight: .semibold,
        canonicalId: "swiss",
        navIndicatorRadius: CornerRadiiPt(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        displayFontToken: "INTER",
        bodyFontToken: "INTER",
        cornerProfile: "SHARP",
        densityProfile: "COMFORTABLE",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .stack, card: .rule, seg: .text, chips: false, gap: 16),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let brutalist = LayoutPack(
        key: "brutalist",
        name: "Brutalist",
        subtitle: "Raw 1dp sharp grid, hard borders, mono display & exposed structure",
        navChrome: .brutalist,
        cornerSmall: 0, cornerMedium: 0, cornerLarge: 0,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .monospaced, bodyDesign: .default,
        spacingUnit: 8,
        headerLetterSpacing: 0,
        headlineWeight: .bold,
        canonicalId: "brutalist",
        navIndicatorRadius: CornerRadiiPt(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        displayFontToken: "MONOSPACE",
        bodyFontToken: "SANS_SERIF",
        cornerProfile: "SHARP",
        densityProfile: "COMPACT",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .none,
        canonicalLook: LayoutLook(head: .stack, card: .box, seg: .text, chips: false, gap: 4),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let skeuomorph = LayoutPack(
        key: "skeuomorph",
        name: "Skeuomorph",
        subtitle: "Soft tactile rounded chrome, filled segmented controls & physical depth",
        navChrome: .skeuomorph,
        cornerSmall: 10, cornerMedium: 12, cornerLarge: 18,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 12,
        headerLetterSpacing: 0.1,
        headlineWeight: .semibold,
        canonicalId: "skeuomorph",
        navIndicatorRadius: CornerRadiiPt(topStart: 8, topEnd: 8, bottomEnd: 8, bottomStart: 8),
        displayFontToken: "SANS_SERIF",
        bodyFontToken: "SANS_SERIF",
        cornerProfile: "ROUNDED",
        densityProfile: "STANDARD",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .stack, card: .bevel, seg: .fill, chips: true, gap: 8),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let lcars = LayoutPack(
        key: "lcars",
        name: "LCARS",
        subtitle: "LCARS split-frame elbow rail on pure-black void",
        navChrome: .lcarsSplitFrame,
        cornerSmall: 999, cornerMedium: 22, cornerLarge: 28,
        borderWidth: 0,
        useVoidBackground: true,
        uppercaseHeaders: true,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 10,
        headerLetterSpacing: 1.5,
        headlineWeight: .bold,
        canonicalId: "lcars",
        navIndicatorRadius: CornerRadiiPt(topStart: 0, topEnd: 999, bottomEnd: 999, bottomStart: 0),
        displayFontToken: "ANTONIO",
        bodyFontToken: "NUNITO_SANS",
        cornerProfile: "PILLED",
        densityProfile: "COMPACT",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .none,
        canonicalLook: LayoutLook(head: .sweep, card: .cap, seg: .fill, chips: true, gap: 6),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let metro = LayoutPack(
        key: "metro",
        name: "Metro",
        subtitle: "Flat 0dp tiles, oversized typography, top pivot strip",
        navChrome: .topPivot,
        cornerSmall: 0, cornerMedium: 0, cornerLarge: 0,
        borderWidth: 0,
        useVoidBackground: true,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 14,
        headerLetterSpacing: -0.25,
        headlineWeight: .light,
        canonicalId: "metro",
        navIndicatorRadius: CornerRadiiPt(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        displayFontToken: "OPEN_SANS",
        bodyFontToken: "OPEN_SANS",
        cornerProfile: "SHARP",
        densityProfile: "COMPACT",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .none,
        canonicalLook: LayoutLook(head: .pivot, card: .flat, seg: .pivot, chips: false, gap: 2),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let frutigerAero = LayoutPack(
        key: "frutiger_aero",
        name: "Frutiger Aero",
        subtitle: "Glossy wet-glass sheen, aurora glow & Vista/7 luminous dock",
        navChrome: .frutigerAero,
        cornerSmall: 12, cornerMedium: 16, cornerLarge: 18,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 14,
        headerLetterSpacing: 0.96,
        headlineWeight: .semibold,
        canonicalId: "frutiger_aero",
        navIndicatorRadius: CornerRadiiPt(topStart: 12, topEnd: 12, bottomEnd: 12, bottomStart: 12),
        displayFontToken: "NUNITO_SANS",
        bodyFontToken: "NUNITO_SANS",
        cornerProfile: "ROUNDED",
        densityProfile: "COMFORTABLE",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .stack, card: .gloss, seg: .fill, chips: true, gap: 11),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let ruleRail = LayoutPack(
        key: "rule_rail",
        name: "Art Deco",
        subtitle: "Architectural side rail, fine hairline rules, sharp 0dp corners",
        navChrome: .leftRail,
        cornerSmall: 0, cornerMedium: 0, cornerLarge: 0,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 11,
        headerLetterSpacing: 1.4,
        headlineWeight: .semibold,
        canonicalId: "art_deco",
        navIndicatorRadius: CornerRadiiPt(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        displayFontToken: "JOST",
        bodyFontToken: "JOST",
        cornerProfile: "SHARP",
        densityProfile: "COMPACT",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .rule, card: .rule, seg: .text, chips: false, gap: 0),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let press = LayoutPack(
        key: "press",
        name: "Press",
        subtitle: "Editorial serif body, ink hairlines, ruled index bar",
        navChrome: .bottomEditorial,
        cornerSmall: 2, cornerMedium: 3, cornerLarge: 6,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .serif,
        spacingUnit: 14,
        headerLetterSpacing: 0.4,
        headlineWeight: .semibold,
        canonicalId: "press",
        navIndicatorRadius: CornerRadiiPt(topStart: 2, topEnd: 2, bottomEnd: 2, bottomStart: 2),
        displayFontToken: "JOST",
        bodyFontToken: "SOURCE_SERIF_4",
        cornerProfile: "SHARP",
        densityProfile: "COMPACT",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .editorial, card: .quiet, seg: .text, chips: false, gap: 0, measure: 520),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let liquidGlass = LayoutPack(
        key: "liquid_glass",
        name: "Liquid Glass",
        subtitle: "Frosted refractive AGSL glass capsules, specular rims & HUD lenses",
        navChrome: .liquidGlass,
        cornerSmall: 14, cornerMedium: 18, cornerLarge: 22,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 14,
        headerLetterSpacing: 0.64,
        headlineWeight: .semibold,
        canonicalId: "modern_glass",
        navIndicatorRadius: CornerRadiiPt(topStart: 999, topEnd: 999, bottomEnd: 999, bottomStart: 999),
        displayFontToken: "SANS_SERIF",
        bodyFontToken: "SANS_SERIF",
        cornerProfile: "ROUNDED",
        densityProfile: "COMFORTABLE",
        motionProfile: "EXPRESSIVE",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .stack, card: .frosted, seg: .fill, chips: true, gap: 12),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let m3Expressive = LayoutPack(
        key: "m3_expressive",
        name: "Material 3 Expressive",
        subtitle: "Bold pill indicators, expressive type & tactile M3 depth",
        navChrome: .m3Expressive,
        cornerSmall: 12, cornerMedium: 16, cornerLarge: 24,
        borderWidth: 0,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 14,
        headerLetterSpacing: 0,
        headlineWeight: .bold,
        canonicalId: "material3",
        navIndicatorRadius: CornerRadiiPt(topStart: 999, topEnd: 999, bottomEnd: 999, bottomStart: 999),
        displayFontToken: "ROBOTO",
        bodyFontToken: "ROBOTO",
        cornerProfile: "ROUNDED",
        densityProfile: "COMFORTABLE",
        motionProfile: "EXPRESSIVE",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .stack, card: .tonal, seg: .fill, chips: true, gap: 10),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let cyberpunk = LayoutPack(
        key: "cyberpunk",
        name: "Cyberpunk",
        subtitle: "Wireframe borders, chamfered cuts & HUD telemetry rail",
        navChrome: .cyberpunk,
        cornerSmall: 0, cornerMedium: 0, cornerLarge: 0,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .monospaced, bodyDesign: .monospaced,
        spacingUnit: 10,
        headerLetterSpacing: 1.2,
        headlineWeight: .bold,
        canonicalId: "cyberpunk",
        navIndicatorRadius: CornerRadiiPt(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        displayFontToken: "JETBRAINS_MONO",
        bodyFontToken: "JETBRAINS_MONO",
        cornerProfile: "SHARP",
        densityProfile: "COMPACT",
        motionProfile: "EXPRESSIVE",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .sweep, card: .chamfer, seg: .fill, chips: true, gap: 4),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let polished = LayoutPack(
        key: "polished",
        name: "Polished / Glass",
        subtitle: "Rounded glass dock, soft surfaces, and airy comfortable spacing",
        navChrome: .bottomDock,
        cornerSmall: 10, cornerMedium: 16, cornerLarge: 22,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 14,
        headerLetterSpacing: 0.2,
        headlineWeight: .semibold,
        canonicalId: "polished",
        navIndicatorRadius: CornerRadiiPt(topStart: 12, topEnd: 12, bottomEnd: 12, bottomStart: 12),
        displayFontToken: "INTER",
        bodyFontToken: "INTER",
        cornerProfile: "ROUNDED",
        densityProfile: "COMFORTABLE",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .stack, card: .soft, seg: .fill, chips: true, gap: 12),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let orbital = LayoutPack(
        key: "orbital",
        name: "Orbital HUD",
        subtitle: "Floating translucent canopy, capsule chips, and wide 3D viewport",
        navChrome: .orbitalHud,
        cornerSmall: 14, cornerMedium: 20, cornerLarge: 26,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 12,
        headerLetterSpacing: 0.8,
        headlineWeight: .bold,
        canonicalId: "orbital",
        navIndicatorRadius: CornerRadiiPt(topStart: 999, topEnd: 999, bottomEnd: 999, bottomStart: 999),
        displayFontToken: "INTER",
        bodyFontToken: "INTER",
        cornerProfile: "PILLED",
        densityProfile: "STANDARD",
        motionProfile: "EXPRESSIVE",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .stack, card: .soft, seg: .fill, chips: true, gap: 10),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let compact = LayoutPack(
        key: "compact",
        name: "Compact Dock",
        subtitle: "Ultra-slim spatial dock and rail with tight chrome for maximum world area",
        navChrome: .compactDock,
        cornerSmall: 6, cornerMedium: 10, cornerLarge: 14,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 10,
        headerLetterSpacing: 0.2,
        headlineWeight: .semibold,
        canonicalId: "compact",
        navIndicatorRadius: CornerRadiiPt(topStart: 6, topEnd: 6, bottomEnd: 6, bottomStart: 6),
        displayFontToken: "INTER",
        bodyFontToken: "INTER",
        cornerProfile: "ROUNDED",
        densityProfile: "COMPACT",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .stack, card: .box, seg: .fill, chips: true, gap: 8),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let stargate = LayoutPack(
        key: "stargate",
        name: "Stargate Command",
        subtitle: "7-chevron telemetry strip, angular chamfered frames, and tactical sweep dock",
        navChrome: .stargateCommand,
        cornerSmall: 4, cornerMedium: 6, cornerLarge: 10,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 10,
        headerLetterSpacing: 1.2,
        headlineWeight: .bold,
        canonicalId: "stargate",
        navIndicatorRadius: CornerRadiiPt(topStart: 4, topEnd: 4, bottomEnd: 4, bottomStart: 4),
        displayFontToken: "INTER",
        bodyFontToken: "INTER",
        cornerProfile: "SHARP",
        densityProfile: "COMPACT",
        motionProfile: "EXPRESSIVE",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .sweep, card: .chamfer, seg: .fill, chips: true, gap: 8),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let winamp = LayoutPack(
        key: "winamp",
        name: "Winamp Classic",
        subtitle: "3D beveled audio chassis with compact monospaced readout and transport dock",
        navChrome: .winampClassic,
        cornerSmall: 0, cornerMedium: 1, cornerLarge: 2,
        borderWidth: 1.5,
        useVoidBackground: false,
        uppercaseHeaders: true,
        displayDesign: .monospaced, bodyDesign: .monospaced,
        spacingUnit: 8,
        headerLetterSpacing: 0.9,
        headlineWeight: .bold,
        canonicalId: "winamp",
        navIndicatorRadius: CornerRadiiPt(topStart: 0, topEnd: 0, bottomEnd: 0, bottomStart: 0),
        displayFontToken: "JETBRAINS_MONO",
        bodyFontToken: "JETBRAINS_MONO",
        cornerProfile: "SHARP",
        densityProfile: "COMPACT",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .bevel,
        canonicalLook: LayoutLook(head: .stack, card: .bevel, seg: .fill, chips: true, gap: 8),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let pspXmb = LayoutPack(
        key: "psp_xmb",
        name: "PSP XMB",
        subtitle: "Cross-Media icon bar floating over serene wave ribbons with pivot headers",
        navChrome: .pspXmb,
        cornerSmall: 8, cornerMedium: 12, cornerLarge: 16,
        borderWidth: 0,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 12,
        headerLetterSpacing: 0.4,
        headlineWeight: .light,
        canonicalId: "psp_xmb",
        navIndicatorRadius: CornerRadiiPt(topStart: 8, topEnd: 8, bottomEnd: 8, bottomStart: 8),
        displayFontToken: "INTER",
        bodyFontToken: "INTER",
        cornerProfile: "ROUNDED",
        densityProfile: "STANDARD",
        motionProfile: "EXPRESSIVE",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .pivot, card: .soft, seg: .text, chips: false, gap: 10),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let macAqua = LayoutPack(
        key: "mac_aqua",
        name: "Mac OS Aqua",
        subtitle: "Brushed pinstripe chrome, liquid-gel controls, and floating glass dock",
        navChrome: .macAqua,
        cornerSmall: 8, cornerMedium: 12, cornerLarge: 16,
        borderWidth: 1,
        useVoidBackground: false,
        uppercaseHeaders: false,
        displayDesign: .default, bodyDesign: .default,
        spacingUnit: 12,
        headerLetterSpacing: 0.1,
        headlineWeight: .semibold,
        canonicalId: "mac_aqua",
        navIndicatorRadius: CornerRadiiPt(topStart: 10, topEnd: 10, bottomEnd: 10, bottomStart: 10),
        displayFontToken: "SANS_SERIF",
        bodyFontToken: "SANS_SERIF",
        cornerProfile: "ROUNDED",
        densityProfile: "STANDARD",
        motionProfile: "STANDARD",
        canonicalShadowPolicy: .elevated,
        canonicalLook: LayoutLook(head: .stack, card: .soft, seg: .fill, chips: true, gap: 10),
        desktopAdaptation: defaultDesktopAdaptation
    )

    static let all: [LayoutPack] = [
        terminal,
        pipBoy,
        win95,
        swiss,
        brutalist,
        skeuomorph,
        lcars,
        metro,
        frutigerAero,
        ruleRail,
        press,
        liquidGlass,
        m3Expressive,
        cyberpunk,
        polished,
        orbital,
        compact,
        stargate,
        winamp,
        pspXmb,
        macAqua,
    ]

    static let `default`: LayoutPack = polished

    static let layoutAliases: [String: String] = [
        "art-deco": "rule_rail",
        "art_deco": "rule_rail",
        "frutiger-aero": "frutiger_aero",
        "glass": "frutiger_aero",
        "ink-terminal-modern": "terminal",
        "mac-aqua": "mac_aqua",
        "material3": "m3_expressive",
        "modern-glass": "liquid_glass",
        "modern_glass": "liquid_glass",
        "psp-xmb": "psp_xmb",
        "retro-os": "win95",
        "retro_os": "win95",
        "rules": "rule_rail",
        "sweep": "lcars",
        "tiles": "metro",
        "windows-phone-metro": "metro",
    ]

    static func resolveKey(_ key: String?) -> String? {
        guard let key else { return nil }
        let trimmed = key.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let mapped = layoutAliases[trimmed] ?? trimmed
        return all.contains { $0.key == mapped } ? mapped : nil
    }

    static func byKey(_ key: String?) -> LayoutPack {
        guard let resolved = resolveKey(key) else { return `default` }
        return all.first { $0.key == resolved } ?? `default`
    }
}
