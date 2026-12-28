// Mirror cycle 544 (iOS): Android PR #345 (merge c13261d7,
// head 03a2ce76, base 391adaa4, 15 files) "Wire semantic
// look primitives and sync canonical layout tokens",
// translated to iOS parameters: touch, single-window
// phone/tablet, safe areas owned by the shell, VoiceOver
// traits instead of TalkBack roles. Never a copy of the
// Android/macOS shell code.
//
// Android delta: ThemedCard / ThemedContentColumn consume
// ResolvedLook card/measure/listSpacing tokens; the
// segmented sub-view bar dispatches on look.seg
// (FILL/PIVOT/TEXT) instead of navChrome; chat thread
// switcher strips gate on look.chips; canonical tokens
// sync (swiss head STACK gap 16, brutalist seg TEXT chips
// off gap 4, cyberpunk gap 4, metro void background on,
// retro_os canonical alias of win95; 14 canonical + 7
// extension = 21 packs).
//
// Prior iOS credit, not duplicated: Theme.swift LayoutPack
// (17 packs, no look field), ColorContrast / LinkpointRGB,
// FocusRingPolicy (cycle 510). Code search HeadStyle /
// CardStyle / LayoutLook / ThemedCard total 0 — genuine
// gap. iOS has 10 of the 14 canonical packs; swiss,
// brutalist, skeuomorph and cyberpunk packs themselves
// are catch-up G-544-1, as is live wiring. This file is
// the pure contract the wiring will consume.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize owed G-544-2.

import Foundation

/// Android `HeadStyle` (LayoutPacks.kt), same six cases.
/// `titlebar` landed mirror cycle 919: win95 carries it
/// on Android (GeneratedCanonicalLayoutPacks) and its
/// absence here made win95 plan as sweep-desk chrome.
enum HeadStyle: String, Equatable, CaseIterable {
    case stack, sweep, pivot, rule, editorial, titlebar
}

/// Android `CardStyle` (LayoutPacks.kt), same twelve
/// cases in Android order. crt/bevel/gloss/frosted
/// landed s1767 (c919 owed): pipboy/win95/skeuomorph/
/// frutiger_aero/liquid_glass canonical cards were
/// approximated as box/soft before this.
enum CardStyle: String, Equatable, CaseIterable {
    case box, crt, flat, soft, bevel, gloss, frosted
    case rule, quiet, cap, tonal, chamfer
}

/// Android `SegStyle`, same three cases. The segmented bar
/// dispatches on this, never on NavChrome (PR #345).
enum SegStyle: String, Equatable, CaseIterable {
    case fill, pivot, text
}

/// Android `LayoutLook`: semantic tokens on every pack.
struct LayoutLook: Equatable {
    var head: HeadStyle
    var card: CardStyle
    var seg: SegStyle
    var chips: Bool
    var gap: Double
    var measure: Double?

    init(head: HeadStyle, card: CardStyle, seg: SegStyle,
         chips: Bool, gap: Double, measure: Double? = nil) {
        self.head = head
        self.card = card
        self.seg = seg
        self.chips = chips
        self.gap = gap
        self.measure = measure
    }
}

enum SemanticLookPrimitivesPolicy {
    // MARK: - Canonical token sync (PR #345)

    /// The 14 canonical packs after PR #345, look tokens
    /// verbatim from GeneratedCanonicalLayoutPacks.kt at
    /// c13261d7. Android counts: 14 canonical + 7 extension
    /// = 21. iOS ships 10 of these 14 (see missing below)
    /// plus the same 7 extension packs = 17.
    static let canonicalLooks: [(key: String, look: LayoutLook)] = [
        ("terminal", LayoutLook(head: .stack, card: .box, seg: .fill, chips: true, gap: 9)),
        ("pipboy", LayoutLook(head: .stack, card: .crt, seg: .fill, chips: true, gap: 10)),
        ("swiss", LayoutLook(head: .stack, card: .rule, seg: .text, chips: false, gap: 16)),
        ("brutalist", LayoutLook(head: .stack, card: .box, seg: .text, chips: false, gap: 4)),
        ("skeuomorph", LayoutLook(head: .stack, card: .bevel, seg: .fill, chips: true, gap: 12)),
        ("lcars", LayoutLook(head: .sweep, card: .cap, seg: .fill, chips: true, gap: 6)),
        ("metro", LayoutLook(head: .pivot, card: .flat, seg: .pivot, chips: false, gap: 2)),
        ("frutiger_aero", LayoutLook(head: .stack, card: .gloss, seg: .fill, chips: true, gap: 11)),
        ("rule_rail", LayoutLook(head: .rule, card: .rule, seg: .text, chips: false, gap: 0)),
        ("press", LayoutLook(head: .editorial, card: .quiet, seg: .text, chips: false, gap: 0, measure: 520)),
        ("liquid_glass", LayoutLook(head: .stack, card: .frosted, seg: .fill, chips: true, gap: 12)),
        ("m3_expressive", LayoutLook(head: .stack, card: .tonal, seg: .fill, chips: true, gap: 10)),
        ("cyberpunk", LayoutLook(head: .sweep, card: .chamfer, seg: .fill, chips: true, gap: 4)),
        ("win95", LayoutLook(head: .titlebar, card: .bevel, seg: .fill, chips: false, gap: 8)),
    ]

    /// Canonical packs iOS does not ship yet (G-544-1).
    static let canonicalPacksMissingOnIOS: [String] =
        ["swiss", "brutalist", "skeuomorph", "cyberpunk"]

    /// PR #345: metro now forces the pure-black void
    /// background. Theme.swift still carries false; the
    /// flip is live wiring (G-544-1), pinned here so it
    /// cannot drift silently.
    static let metroUseVoidBackground = true

    /// Canonical aliases, the full Android table
    /// (`LpLayoutPackDescriptors.ALIASES`, sourced from
    /// `CanonicalLayoutPacks.ALIASES`): the eight PR #345
    /// aliases plus the eight hyphenated forms, including
    /// `psp-xmb` / `mac-aqua` (Android 0b99ce42). Android
    /// resolveKey: blank/unknown -> nil, alias ->
    /// registered key. `LayoutPacks.byKey` consumes this
    /// table (session 1452), so a stored alias key resolves
    /// to its pack instead of falling back to the default.
    static let canonicalAliases: [String: String] = [
        "art_deco": "rule_rail",
        "modern_glass": "liquid_glass",
        "material3": "m3_expressive",
        "retro_os": "win95",
        "sweep": "lcars",
        "tiles": "metro",
        "glass": "frutiger_aero",
        "rules": "rule_rail",
        "retro-os": "win95",
        "frutiger-aero": "frutiger_aero",
        "art-deco": "rule_rail",
        "modern-glass": "liquid_glass",
        "windows-phone-metro": "metro",
        "ink-terminal-modern": "terminal",
        "psp-xmb": "psp_xmb",
        "mac-aqua": "mac_aqua",
    ]

    static func resolveCanonicalKey(_ key: String?) -> String? {
        guard let key, !key.trimmingCharacters(
            in: .whitespaces
        ).isEmpty else { return nil }
        let mapped = canonicalAliases[key] ?? key
        return canonicalLooks.contains { $0.key == mapped }
            ? mapped : nil
    }

    /// Android isCanonical: both "retro_os" and "win95"
    /// are canonical; unknown/blank are not.
    static func isCanonical(_ key: String?) -> Bool {
        resolveCanonicalKey(key) != nil
    }

    static func canonicalLook(forKey key: String?) -> LayoutLook? {
        guard let resolved = resolveCanonicalKey(key) else {
            return nil
        }
        return canonicalLooks.first { $0.key == resolved }?.look
    }

    /// Android `ShadowPolicy` (LayoutPacks.kt) per pack,
    /// verbatim from GeneratedCanonicalLayoutPacks
    /// (mirror cycle 919; pipboy corrected to none at
    /// s2031 against Android 281b38a4): bevel is
    /// win95 + winamp, none is pipboy/brutalist/lcars/
    /// metro, every other canonical pack is elevated.
    /// Aliases
    /// resolve first; an unknown key falls back to the
    /// default pack's elevated, matching Android
    /// LayoutPacks.byKey. Drives the sheet plan's
    /// bevel-frame border (LookResolver borderWidth).
    static func shadowPolicy(forKey key: String?) -> ShadowPolicy {
        let resolved = key.flatMap {
            canonicalAliases[$0] ?? $0
        }
        switch resolved {
        case "win95", "winamp":
            return .bevel
        case "pipboy", "brutalist", "lcars", "metro":
            return .none
        default:
            return .elevated
        }
    }

    /// Android list spacing by card family. Android
    /// now routes listSpacingFor through density
    /// tokens; iOS keeps the card table, with the
    /// s1767 cases folded into their Android shape
    /// families: crt with box, gloss/frosted with
    /// soft, bevel with the structured 12 group.
    static func listSpacing(for look: LayoutLook) -> Double {
        switch look.card {
        case .box, .crt:
            return min(max(look.gap + 2, 10), 12)
        case .chamfer, .cap, .rule, .bevel: return 12
        case .quiet, .flat, .tonal: return 14
        case .soft, .gloss, .frosted:
            return look.gap >= 11 ? 14 : 12
        }
    }

    // MARK: - ThemedCard

    /// Resolved card chrome. Colour tokens stay symbolic
    /// (the shell maps them to scheme colours and runs
    /// ColorContrast, cycle 510 pattern); geometry and
    /// semantics resolve here.
    struct CardChrome: Equatable {
        /// Corner radius; nil = square (FLAT, or BOX at 0).
        var cornerRadius: Double?
        /// CAP cards square the leading corners only.
        var leadingCornersSquare: Bool
        var hasBorder: Bool
        var elevation: Double
        var accentBarWidth: Double
        /// Accent sits on the leading edge, so RTL flips
        /// it automatically (Android draws at start too).
        var accentOnLeadingEdge: Bool
        var topRuleWidth: Double
        var bottomRuleWidth: Double
        /// Content inset for the accent bar. Android pads
        /// by the full bar width even when the bar colour
        /// is transparent; here a hidden bar insets 0.
        var contentLeadingInset: Double
        /// Clickable cards: >= 48 pt height (Android 48 dp;
        /// above the 44 pt HIG floor) and button trait.
        var minimumHeight: Double?
        var isButton: Bool
    }

    static func cardChrome(
        look: LayoutLook, cornerMedium: Double,
        borderWidth: Double,
        clickable: Bool, accentVisible: Bool = true,
        useDefaultBorder: Bool = true
    ) -> CardChrome {
        let accentWidth: Double
        switch look.card {
        case .cap: accentWidth = 10
        case .flat: accentWidth = 4
        default: accentWidth = 0
        }
        // Android cardBorder: FLAT/CAP/TONAL borderless,
        // sharp BEVEL borderless (isSharpBevel: a zero
        // corner; iOS sees cornerMedium only, win95 is
        // 0/0 so exact there), others bordered when
        // width > 0 (BOX/CHAMFER floor width at 1).
        let flooredBorder = (look.card == .box
            || look.card == .chamfer)
            ? max(borderWidth, 1) : borderWidth
        let bordered: Bool
        switch look.card {
        case .flat, .cap, .tonal: bordered = false
        case .bevel:
            bordered = cornerMedium > 0
                && flooredBorder > 0
        default: bordered = flooredBorder > 0
        }
        let radius: Double?
        switch look.card {
        case .flat: radius = nil
        case .box, .crt, .bevel:
            radius = cornerMedium == 0
                ? nil : cornerMedium
        case .chamfer: radius = max(cornerMedium, 6)
        default: radius = cornerMedium
        }
        // Android cardShadowElevation: FROSTED 6,
        // GLOSS/SOFT/TONAL 4, non-sharp BEVEL 2.
        let elevation: Double
        switch look.card {
        case .frosted: elevation = 6
        case .gloss, .soft, .tonal: elevation = 4
        case .bevel:
            elevation = cornerMedium > 0 ? 2 : 0
        default: elevation = 0
        }
        return CardChrome(
            cornerRadius: radius,
            leadingCornersSquare: look.card == .cap,
            hasBorder: useDefaultBorder && bordered,
            elevation: elevation,
            accentBarWidth: accentWidth,
            accentOnLeadingEdge: true,
            topRuleWidth: look.card == .rule ? 1 : 0,
            bottomRuleWidth: look.card == .quiet ? 1 : 0,
            contentLeadingInset: accentVisible ? accentWidth : 0,
            minimumHeight: clickable ? 48 : nil,
            isButton: clickable
        )
    }

    // MARK: - ThemedContentColumn

    struct ContentColumn: Equatable {
        /// Reading measure cap (press 520); nil = full width.
        var maximumWidth: Double?
        var spacing: Double
        /// Column centres in the available width; on iPhone
        /// the measure exceeds the screen and is inert, on
        /// iPad it is what keeps lines readable.
        var centered: Bool
    }

    static func contentColumn(
        look: LayoutLook, spacingOverride: Double? = nil
    ) -> ContentColumn {
        // Sanitise: a non-finite or non-positive measure
        // from a future token sync must not collapse the
        // column (Android widthIn would).
        let measure = look.measure.flatMap {
            $0.isFinite && $0 > 0 ? $0 : nil
        }
        let spacing = spacingOverride.flatMap {
            $0.isFinite && $0 >= 0 ? $0 : nil
        } ?? listSpacing(for: look)
        return ContentColumn(maximumWidth: measure,
                             spacing: spacing, centered: true)
    }

    // MARK: - Segmented sub-view bar

    struct SegmentedBar: Equatable {
        var hidden: Bool
        var outerHorizontalPadding: Double
        var outerVerticalPadding: Double
        var innerPadding: Double
        var itemSpacing: Double
        var scrollable: Bool
        var minimumItemHeight: Double
        var minimumItemWidth: Double
        /// PIVOT renders lowercase (Metro); the VoiceOver
        /// label must keep the original casing.
        var displayLowercase: Bool
        var accessibilityLabelKeepsCase: Bool
        var selectedUnderline: Bool
        var containerBordered: Bool
        var uppercaseLabels: Bool
    }

    /// Dispatch on seg style only. `hideOnLcars` survives
    /// from Android: the LCARS shell owns sub-navigation.
    static func segmentedBar(
        look: LayoutLook, isLcarsChrome: Bool,
        hideOnLcars: Bool, scrollable: Bool,
        uppercaseLabels: Bool
    ) -> SegmentedBar {
        let seg = look.seg
        return SegmentedBar(
            hidden: hideOnLcars && isLcarsChrome,
            outerHorizontalPadding: seg == .pivot ? 12 : 8,
            outerVerticalPadding: seg == .fill ? 4
                : (seg == .pivot ? 2 : 0),
            innerPadding: seg == .fill ? 4 : 0,
            itemSpacing: seg == .fill ? 4
                : (seg == .pivot ? 16 : 8),
            scrollable: scrollable || seg == .pivot,
            minimumItemHeight: 48,
            minimumItemWidth: 64,
            displayLowercase: seg == .pivot,
            accessibilityLabelKeepsCase: true,
            selectedUnderline: seg != .fill,
            containerBordered: seg == .fill,
            uppercaseLabels: seg == .pivot
                ? false : uppercaseLabels
        )
    }

    // MARK: - Chat chip strips

    enum ThreadSwitcher: Equatable {
        case chipStrip
        /// Chips off must not strand the user: Android
        /// simply hides the strip, leaving no switcher.
        /// iOS falls back to a list/menu affordance.
        case listFallback
        case hidden
    }

    static func threadSwitcher(
        look: LayoutLook, threadCount: Int
    ) -> ThreadSwitcher {
        guard threadCount > 0 else { return .hidden }
        return look.chips ? .chipStrip : .listFallback
    }
}

// Mirror cycle 917 (iOS): Android 2f3707b9..071dba0a
// (PR #3037) desktopAdaptation token schema +
// LookResolver floater chrome, translated to iOS
// parameters. iOS is single-window touch: there is no
// desktop menu bar, taskbar, or draggable floater, so
// the 24-field token contract lands verbatim as data
// (defaults from layout-variations.json via Android
// DesktopAdaptation.DEFAULT) and only the sheet-header
// derivation is expressed here -- header height and
// action size floored at the 44 pt touch target (the
// desktop 26/24 dp values never shrink a touch
// target), safe areas stay owned by the shell. The
// genuine behaviour rules carried over: isSweepDesk
// excludes CHAMFER cards (cyberpunk sweep+chamfer is
// not LCARS desk chrome), the elbow badge shows
// LCARS/SYS by active state on sweep-desk only, pill
// action buttons on sweep-desk vs outlined otherwise
// (Win95 titlebar/bevel grammar landed mirror
// cycle 919 -- see ShadowPolicy + plan below),
// and actionButtonAlpha: the minimum alpha in
// [0.85, 1] whose composited foreground meets WCAG
// AA text contrast. Per-palette desktopAdaptation
// tables (generated on Android) and sheet wiring are
// owed; no caller invented.
enum DesktopHeaderStyle: String, Equatable, CaseIterable {
    case standard, geometricStepped, rule, glass
    case terminalBar, lcarsElbow, flat, editorial
}

enum DesktopCornerStyle: String, Equatable, CaseIterable {
    case rounded, sharp, pill, quiet
}

enum DesktopTextTransform: String, Equatable, CaseIterable {
    case uppercase, none, lowercase
}

enum DesktopDockAlignment: String, Equatable, CaseIterable {
    case left, center, right
}

enum DesktopAccentBand: String, Equatable, CaseIterable {
    case primary, secondary
}

struct DesktopShadowSpec: Equatable {
    var enabled: Bool
    var offsetX: Double
    var offsetY: Double
    var blurRadius: Double
    var colorAlpha: Double
    var color: LinkpointRGB

    static let none = DesktopShadowSpec(
        enabled: false, offsetX: 0, offsetY: 0,
        blurRadius: 0, colorAlpha: 0, color: .black
    )
}

struct DesktopWindowChromeTokens: Equatable {
    var titleBarHeight: Double
    var headerStyle: DesktopHeaderStyle
    var cornerStyle: DesktopCornerStyle
    var panelRadius: Double
    var controlRadius: Double
    var borderWidth: Double
    var shadow: DesktopShadowSpec
}

struct DesktopMenuBarTokens: Equatable {
    var height: Double
    var fontSize: Double
    var letterSpacingEm: Double
    var textTransform: DesktopTextTransform
    var dropdownRadius: Double
    var dropdownShadow: DesktopShadowSpec
}

struct DesktopTaskbarTokens: Equatable {
    var height: Double
    var buttonRadius: Double
    var dockAlignment: DesktopDockAlignment
    var quickChatBorderRadius: Double
}

struct DesktopCameraHudTokens: Equatable {
    var panelRadius: Double
    var buttonRadius: Double
    var shadow: DesktopShadowSpec
}

struct DesktopSweepTokens: Equatable {
    var elbowWidth: Double
    var titleCapRadius: Double
    var accentBand: DesktopAccentBand
    var showElbowBar: Bool
}

/// Complete 24-field desktopAdaptation contract
/// (windowChrome 7 + menuBar 6 + taskbar 4 +
/// cameraHud 3 + sweep 4).
struct DesktopAdaptation: Equatable {
    var windowChrome: DesktopWindowChromeTokens
    var menuBar: DesktopMenuBarTokens
    var taskbar: DesktopTaskbarTokens
    var cameraHud: DesktopCameraHudTokens
    var sweep: DesktopSweepTokens

    static let `default` = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26, headerStyle: .standard,
            cornerStyle: .rounded, panelRadius: 10,
            controlRadius: 8, borderWidth: 1,
            shadow: DesktopShadowSpec(
                enabled: true, offsetX: 0, offsetY: 14,
                blurRadius: 36,
                colorAlpha: 128.0 / 255.0, color: .black
            )
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28, fontSize: 11,
            letterSpacingEm: 0.06,
            textTransform: .uppercase,
            dropdownRadius: 10,
            dropdownShadow: DesktopShadowSpec(
                enabled: true, offsetX: 0, offsetY: 12,
                blurRadius: 28,
                colorAlpha: 102.0 / 255.0, color: .black
            )
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40, buttonRadius: 8,
            dockAlignment: .left,
            quickChatBorderRadius: 8
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 10, buttonRadius: 8,
            shadow: DesktopShadowSpec(
                enabled: true, offsetX: 0, offsetY: 8,
                blurRadius: 20,
                colorAlpha: 77.0 / 255.0, color: .black
            )
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 30, titleCapRadius: 10,
            accentBand: .primary, showElbowBar: true
        )
    )
}

extension DesktopAdaptation {
    /// Per-palette desktopAdaptation table,
    /// verbatim from Android
    /// GeneratedCanonicalPalettes.kt at
    /// c485a5b5: 64 canonical palettes
    /// collapsing to 18 distinct variants.
    /// Android resolves palette adaptation
    /// before the layout pack's (see
    /// resolved(paletteKey:layoutKey:) below).
    static let paletteKeys: [String] = [
        "ink", "pipboy_green", "pipboy_amber", "vaporwave",
        "retro_os", "cassette", "bauhaus", "midcentury",
        "vaulttec", "lcars", "lcars_blue", "metro",
        "metro_zune", "metro_magenta", "aero", "navy",
        "paper", "deco", "noir", "emerald",
        "amber", "crimson", "nouveau", "aurora",
        "burgundy", "calm", "charcoal", "deep",
        "forest", "rose", "royalb", "royals",
        "slatec", "slateg", "solarpunk", "cobalt",
        "gold", "lcars_tng", "metro_cyan", "stargate_atlantis",
        "stargate_sg1", "material_design", "material_design_dark", "liquid_glass",
        "liquid_glass_dark", "cyberv", "phosphor", "obsidian_copper",
        "celestial", "frost", "parchment", "pipboy_blue",
        "pipboy_white", "synthwave", "cyber_ice", "lcars_picard",
        "stargate_destiny", "pipboy_manual", "liquid_sky", "winamp_classic",
        "aero_aurora", "xmb_wave", "win95_classic", "aqua_pinstripe",
    ]

    static func forPaletteKey(
        _ key: String?
    ) -> DesktopAdaptation {
        switch key {
        case "ink", "vaporwave", "vaulttec":
            return .paletteVariant0
        case "pipboy_green", "pipboy_amber":
            return .paletteVariant1
        case "retro_os":
            return .paletteVariant2
        case "cassette":
            return .paletteVariant3
        case "bauhaus":
            return .paletteVariant4
        case "midcentury":
            return .paletteVariant5
        case "lcars", "lcars_blue", "lcars_tng", "lcars_picard":
            return .paletteVariant6
        case "metro", "metro_zune", "metro_magenta", "metro_cyan":
            return .paletteVariant7
        case "aero":
            return .paletteVariant8
        case "navy", "noir", "emerald", "amber", "crimson", "aurora", "burgundy", "charcoal", "deep", "forest", "rose", "royalb", "royals", "slatec", "slateg", "cobalt", "gold", "stargate_sg1", "material_design_dark":
            return .paletteVariant9
        case "paper":
            return .paletteVariant10
        case "deco":
            return .paletteVariant11
        case "nouveau":
            return .paletteVariant12
        case "calm", "solarpunk", "material_design":
            return .paletteVariant13
        case "stargate_atlantis":
            return .paletteVariant14
        case "liquid_glass":
            return .paletteVariant15
        case "liquid_glass_dark":
            return .paletteVariant16
        case "cyberv", "phosphor", "obsidian_copper", "celestial", "frost", "parchment", "pipboy_blue", "pipboy_white", "synthwave", "cyber_ice", "stargate_destiny", "pipboy_manual", "liquid_sky", "winamp_classic", "aero_aurora", "xmb_wave", "win95_classic", "aqua_pinstripe":
            return .paletteVariant17
        default:
            return .default
        }
    }

    /// Layout-pack desktopAdaptation resolution,
    /// verified against Android
    /// GeneratedCanonicalLayoutPacks.kt at
    /// c485a5b5: all 21 canonical packs
    /// carry DEFAULT_DESKTOP_ADAPTATION, which
    /// is DesktopAdaptation.default field for
    /// field (shadow alphas 0x80/0x66/0x4D).
    /// There is no per-layout variant table to
    /// port yet; layoutKeys pins the canonical
    /// set (iOS ships 17 of the 21 packs; swiss,
    /// brutalist, skeuomorph and cyberpunk are
    /// still catch-up) so a future per-layout
    /// variant slots into forLayoutKey without
    /// touching callers.
    static let layoutKeys: [String] = [
        "terminal", "pipboy", "win95",
        "swiss", "brutalist", "skeuomorph",
        "lcars", "metro", "frutiger_aero",
        "rule_rail", "press", "liquid_glass",
        "m3_expressive", "cyberpunk", "polished",
        "orbital", "compact", "stargate",
        "winamp", "psp_xmb", "mac_aqua",
    ]

    static func forLayoutKey(
        _ key: String?
    ) -> DesktopAdaptation {
        // Every canonical pack resolves to the
        // shared default today; unknown keys
        // take Android LayoutPacks.byKey's
        // default-pack fallback, whose
        // adaptation is the same value.
        _ = key
        return .default
    }

    /// Android LookResolver.resolve precedence:
    /// paletteDesktopAdaptation ?: the layout
    /// pack's. A canonical palette key wins
    /// outright; an unknown/custom palette
    /// (Android null adaptation) falls through
    /// to the layout pack instead of the
    /// schema default. Session 1924 (Android
    /// 3cc5035a): the raw winner is then
    /// sanitized for non-LCARS layouts -- only
    /// the "lcars" pack carries
    /// NavChrome.LCARS_SPLIT_FRAME (verified in
    /// GeneratedCanonicalLayoutPacks), so every
    /// other layout (unknown/nil included, the
    /// Android default-pack fallback) drops a
    /// lcarsElbow header back to the layout's
    /// own header style (standard if that is
    /// itself lcarsElbow) and forces
    /// showElbowBar off. An LCARS palette on a
    /// terminal layout therefore keeps its
    /// other tokens but no elbow chrome; the
    /// schema default's showElbowBar true is
    /// likewise sanitized away off LCARS.
    static func resolved(
        paletteKey: String?,
        layoutKey: String?
    ) -> DesktopAdaptation {
        let raw: DesktopAdaptation
        if let paletteKey,
           paletteKeys.contains(paletteKey) {
            raw = forPaletteKey(paletteKey)
        } else {
            raw = forLayoutKey(layoutKey)
        }
        return sanitizeNonLcars(
            raw, layoutKey: layoutKey)
    }

    /// Android 3cc5035a non-LCARS sanitization,
    /// exact: LCARS layout passes through
    /// untouched; otherwise lcarsElbow header
    /// falls back as above and the elbow bar
    /// is hidden. No other field changes.
    static func sanitizeNonLcars(
        _ raw: DesktopAdaptation,
        layoutKey: String?
    ) -> DesktopAdaptation {
        guard layoutKey != "lcars" else {
            return raw
        }
        var result = raw
        if result.windowChrome.headerStyle
            == .lcarsElbow {
            let layoutStyle = forLayoutKey(layoutKey)
                .windowChrome.headerStyle
            result.windowChrome.headerStyle =
                layoutStyle == .lcarsElbow
                ? .standard : layoutStyle
        }
        result.sweep.showElbowBar = false
        return result
    }

    /// ink, vaporwave, vaulttec
    private static let paletteVariant0 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .terminalBar,
            cornerStyle: .sharp,
            panelRadius: 4,
            controlRadius: 4,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 12, blurRadius: 32, colorAlpha: 153.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.1,
            textTransform: .uppercase,
            dropdownRadius: 4,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 12, blurRadius: 30, colorAlpha: 153.0 / 255.0, color: .black)
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 4,
            dockAlignment: .left,
            quickChatBorderRadius: 4
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 4,
            buttonRadius: 4,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 128.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 28,
            titleCapRadius: 4,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// pipboy_green, pipboy_amber
    private static let paletteVariant1 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .terminalBar,
            cornerStyle: .sharp,
            panelRadius: 2,
            controlRadius: 2,
            borderWidth: 2,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 12, blurRadius: 32, colorAlpha: 153.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.1,
            textTransform: .uppercase,
            dropdownRadius: 2,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 12, blurRadius: 30, colorAlpha: 153.0 / 255.0, color: .black)
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 2,
            dockAlignment: .left,
            quickChatBorderRadius: 2
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 2,
            buttonRadius: 2,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 128.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 28,
            titleCapRadius: 2,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// retro_os
    private static let paletteVariant2 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 32,
            headerStyle: .standard,
            cornerStyle: .sharp,
            panelRadius: 0,
            controlRadius: 0,
            borderWidth: 2,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 2, offsetY: 2, blurRadius: 0, colorAlpha: 115.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.02,
            textTransform: DesktopTextTransform.none,
            dropdownRadius: 0,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 2, offsetY: 2, blurRadius: 0, colorAlpha: 115.0 / 255.0, color: .black)
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 0,
            dockAlignment: .left,
            quickChatBorderRadius: 0
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 0,
            buttonRadius: 0,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 2, offsetY: 2, blurRadius: 0, colorAlpha: 115.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 28,
            titleCapRadius: 0,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// cassette
    private static let paletteVariant3 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .standard,
            cornerStyle: .rounded,
            panelRadius: 8,
            controlRadius: 6,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 46.0 / 255.0, color: LinkpointRGB(hex: 0x2B2118))
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.06,
            textTransform: .uppercase,
            dropdownRadius: 8,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 46.0 / 255.0, color: LinkpointRGB(hex: 0x2B2118))
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 6,
            dockAlignment: .left,
            quickChatBorderRadius: 6
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 8,
            buttonRadius: 6,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 6, blurRadius: 16, colorAlpha: 41.0 / 255.0, color: LinkpointRGB(hex: 0x2B2118))
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 28,
            titleCapRadius: 8,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// bauhaus
    private static let paletteVariant4 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .rule,
            cornerStyle: .sharp,
            panelRadius: 0,
            controlRadius: 0,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: false, offsetX: 0, offsetY: 0, blurRadius: 0, colorAlpha: 0.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.08,
            textTransform: .uppercase,
            dropdownRadius: 0,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 4, blurRadius: 12, colorAlpha: 36.0 / 255.0, color: LinkpointRGB(hex: 0x141414))
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 0,
            dockAlignment: .left,
            quickChatBorderRadius: 0
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 0,
            buttonRadius: 0,
            shadow: DesktopShadowSpec(enabled: false, offsetX: 0, offsetY: 0, blurRadius: 0, colorAlpha: 0.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 26,
            titleCapRadius: 0,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// midcentury
    private static let paletteVariant5 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .standard,
            cornerStyle: .rounded,
            panelRadius: 10,
            controlRadius: 8,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 41.0 / 255.0, color: LinkpointRGB(hex: 0x2E2A24))
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.06,
            textTransform: DesktopTextTransform.none,
            dropdownRadius: 10,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 41.0 / 255.0, color: LinkpointRGB(hex: 0x2E2A24))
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
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 6, blurRadius: 16, colorAlpha: 38.0 / 255.0, color: LinkpointRGB(hex: 0x2E2A24))
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 28,
            titleCapRadius: 10,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// lcars, lcars_blue, lcars_tng, lcars_picard
    private static let paletteVariant6 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 28,
            headerStyle: .lcarsElbow,
            cornerStyle: .pill,
            panelRadius: 22,
            controlRadius: 999,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: false, offsetX: 0, offsetY: 0, blurRadius: 0, colorAlpha: 0.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.12,
            textTransform: .uppercase,
            dropdownRadius: 12,
            dropdownShadow: DesktopShadowSpec(enabled: false, offsetX: 0, offsetY: 0, blurRadius: 0, colorAlpha: 0.0 / 255.0, color: .black)
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 999,
            dockAlignment: .left,
            quickChatBorderRadius: 999
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 16,
            buttonRadius: 999,
            shadow: DesktopShadowSpec(enabled: false, offsetX: 0, offsetY: 0, blurRadius: 0, colorAlpha: 0.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 36,
            titleCapRadius: 999,
            accentBand: .primary,
            showElbowBar: true
        )
    )

    /// metro, metro_zune, metro_magenta, metro_cyan
    private static let paletteVariant7 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .flat,
            cornerStyle: .sharp,
            panelRadius: 0,
            controlRadius: 0,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: false, offsetX: 0, offsetY: 0, blurRadius: 0, colorAlpha: 0.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.02,
            textTransform: .lowercase,
            dropdownRadius: 0,
            dropdownShadow: DesktopShadowSpec(enabled: false, offsetX: 0, offsetY: 0, blurRadius: 0, colorAlpha: 0.0 / 255.0, color: .black)
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 0,
            dockAlignment: .left,
            quickChatBorderRadius: 0
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 0,
            buttonRadius: 0,
            shadow: DesktopShadowSpec(enabled: false, offsetX: 0, offsetY: 0, blurRadius: 0, colorAlpha: 0.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 26,
            titleCapRadius: 0,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// aero
    private static let paletteVariant8 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .glass,
            cornerStyle: .rounded,
            panelRadius: 16,
            controlRadius: 12,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 12, blurRadius: 32, colorAlpha: 56.0 / 255.0, color: LinkpointRGB(hex: 0x00508C))
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.06,
            textTransform: DesktopTextTransform.none,
            dropdownRadius: 12,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 10, blurRadius: 28, colorAlpha: 64.0 / 255.0, color: LinkpointRGB(hex: 0x003C78))
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 12,
            dockAlignment: .left,
            quickChatBorderRadius: 12
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 16,
            buttonRadius: 10,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 51.0 / 255.0, color: LinkpointRGB(hex: 0x003C78))
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 28,
            titleCapRadius: 18,
            accentBand: .secondary,
            showElbowBar: false
        )
    )

    /// navy, noir, emerald, amber, crimson, aurora, burgundy, charcoal, deep, forest, rose, royalb, royals, slatec, slateg, cobalt, gold, stargate_sg1, material_design_dark
    private static let paletteVariant9 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .standard,
            cornerStyle: .rounded,
            panelRadius: 10,
            controlRadius: 8,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 14, blurRadius: 36, colorAlpha: 128.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.06,
            textTransform: .uppercase,
            dropdownRadius: 10,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 12, blurRadius: 28, colorAlpha: 102.0 / 255.0, color: .black)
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
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 77.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 30,
            titleCapRadius: 10,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// paper
    private static let paletteVariant10 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .editorial,
            cornerStyle: .quiet,
            panelRadius: 3,
            controlRadius: 2,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 6, blurRadius: 16, colorAlpha: 38.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.08,
            textTransform: DesktopTextTransform.none,
            dropdownRadius: 3,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 38.0 / 255.0, color: .black)
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 2,
            dockAlignment: .left,
            quickChatBorderRadius: 2
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 3,
            buttonRadius: 2,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 4, blurRadius: 12, colorAlpha: 31.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 26,
            titleCapRadius: 3,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// deco
    private static let paletteVariant11 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .geometricStepped,
            cornerStyle: .sharp,
            panelRadius: 0,
            controlRadius: 0,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 16, blurRadius: 40, colorAlpha: 191.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.18,
            textTransform: .uppercase,
            dropdownRadius: 0,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 14, blurRadius: 30, colorAlpha: 179.0 / 255.0, color: .black)
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 0,
            dockAlignment: .left,
            quickChatBorderRadius: 0
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 0,
            buttonRadius: 0,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 24, colorAlpha: 153.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 30,
            titleCapRadius: 0,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// nouveau
    private static let paletteVariant12 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .standard,
            cornerStyle: .pill,
            panelRadius: 18,
            controlRadius: 999,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 10, blurRadius: 26, colorAlpha: 51.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.06,
            textTransform: DesktopTextTransform.none,
            dropdownRadius: 18,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 46.0 / 255.0, color: .black)
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 999,
            dockAlignment: .left,
            quickChatBorderRadius: 999
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 18,
            buttonRadius: 999,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 77.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 30,
            titleCapRadius: 999,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// calm, solarpunk, material_design
    private static let paletteVariant13 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .standard,
            cornerStyle: .rounded,
            panelRadius: 10,
            controlRadius: 8,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 10, blurRadius: 26, colorAlpha: 51.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.06,
            textTransform: DesktopTextTransform.none,
            dropdownRadius: 10,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 46.0 / 255.0, color: .black)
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
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 77.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 30,
            titleCapRadius: 10,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// stargate_atlantis
    private static let paletteVariant14 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .glass,
            cornerStyle: .rounded,
            panelRadius: 16,
            controlRadius: 14,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 14, blurRadius: 36, colorAlpha: 128.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.06,
            textTransform: .uppercase,
            dropdownRadius: 14,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 12, blurRadius: 28, colorAlpha: 102.0 / 255.0, color: .black)
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 14,
            dockAlignment: .left,
            quickChatBorderRadius: 14
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 16,
            buttonRadius: 14,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 77.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 30,
            titleCapRadius: 16,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// liquid_glass
    private static let paletteVariant15 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .glass,
            cornerStyle: .rounded,
            panelRadius: 18,
            controlRadius: 14,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 10, blurRadius: 26, colorAlpha: 51.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.06,
            textTransform: DesktopTextTransform.none,
            dropdownRadius: 14,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 46.0 / 255.0, color: .black)
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 14,
            dockAlignment: .left,
            quickChatBorderRadius: 14
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 18,
            buttonRadius: 14,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 77.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 30,
            titleCapRadius: 18,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// liquid_glass_dark
    private static let paletteVariant16 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 26,
            headerStyle: .glass,
            cornerStyle: .rounded,
            panelRadius: 18,
            controlRadius: 14,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 14, blurRadius: 36, colorAlpha: 128.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.06,
            textTransform: .uppercase,
            dropdownRadius: 14,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 12, blurRadius: 28, colorAlpha: 102.0 / 255.0, color: .black)
        ),
        taskbar: DesktopTaskbarTokens(
            height: 40,
            buttonRadius: 14,
            dockAlignment: .left,
            quickChatBorderRadius: 14
        ),
        cameraHud: DesktopCameraHudTokens(
            panelRadius: 18,
            buttonRadius: 14,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 77.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 30,
            titleCapRadius: 18,
            accentBand: .primary,
            showElbowBar: false
        )
    )

    /// cyberv, phosphor, obsidian_copper, celestial, frost, parchment, pipboy_blue, pipboy_white, synthwave, cyber_ice, stargate_destiny, pipboy_manual, liquid_sky, winamp_classic, aero_aurora, xmb_wave, win95_classic, aqua_pinstripe
    private static let paletteVariant17 = DesktopAdaptation(
        windowChrome: DesktopWindowChromeTokens(
            titleBarHeight: 28,
            headerStyle: .standard,
            cornerStyle: .rounded,
            panelRadius: 10,
            controlRadius: 8,
            borderWidth: 1,
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 12, blurRadius: 32, colorAlpha: 89.0 / 255.0, color: .black)
        ),
        menuBar: DesktopMenuBarTokens(
            height: 28,
            fontSize: 11,
            letterSpacingEm: 0.06,
            textTransform: .uppercase,
            dropdownRadius: 10,
            dropdownShadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 10, blurRadius: 24, colorAlpha: 77.0 / 255.0, color: .black)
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
            shadow: DesktopShadowSpec(enabled: true, offsetX: 0, offsetY: 8, blurRadius: 20, colorAlpha: 64.0 / 255.0, color: .black)
        ),
        sweep: DesktopSweepTokens(
            elbowWidth: 30,
            titleCapRadius: 10,
            accentBand: .primary,
            showElbowBar: false
        )
    )
}

/// Android `ShadowPolicy` (LayoutPacks.kt), same
/// three cases. Bevel frames (win95/winamp) draw the
/// 2 pt border in LookResolver.resolveFloaterChrome.
enum ShadowPolicy: String, Equatable, CaseIterable {
    case none, bevel, elevated
}

/// Android `FloaterActionButtonStyle`
/// (LookResolver.kt:349-358), same three cases in
/// Android order. bevel landed s1770: titlebar
/// (win95) sheets rendered outlined before this.
enum SheetActionButtonStyle: Equatable {
    case bevel
    case pill
    case outlined
}

/// Session 1810 (Android 02a7f0c9): panel/action
/// shape grammar. Android CutCornerShape for
/// CHAMFER cards; rectangle at zero radius/bevel/
/// titlebar; pill on sweep-desk action buttons.
enum SheetChromeShapeKind: Equatable {
    case rectangle
    case rounded
    case cutCorner
    case pill
}

struct SheetChromePlan: Equatable {
    var isSweepDesk: Bool
    var isTitlebarChrome: Bool
    var isBevelFrame: Bool
    var elbowBadgeVisible: Bool
    var elbowBadgeLabel: String
    /// Android ResolvedFloaterChrome.showElbowBar
    /// (e66cc1a9): isSweepDesk && sweep.showElbowBar,
    /// same gate as the elbow badge.
    var showElbowBar: Bool = false
    var headerHeight: Double
    var headerLeadingPadding: Double
    var panelRadius: Double
    var borderWidth: Double
    var actionButtonStyle: SheetActionButtonStyle
    var actionButtonSize: Double
    var actionButtonCornerRadius: Double
    /// Android visual size (28 titlebar, else 24);
    /// actionButtonSize stays the 44 pt touch floor.
    var actionButtonVisualSize: Double
    /// Android actionButtonBorderWidth: 0 titlebar
    /// (the bevel is the border), else 1.
    var actionButtonBorderWidth: Double
    var actionButtonUseBevel: Bool
    /// Titlebar buttons fill with the window surface;
    /// others are transparent (Android L1682).
    var actionButtonBackgroundIsWindowSurface: Bool
    /// Titlebar foreground alpha is 1; others resolve
    /// the 0.85-preferred AA search (Android L1695).
    var actionButtonAlphaIsOpaque: Bool
    var titleLetterSpacingEm: Double
    /// Android isStargateTacticalFrame (02a7f0c9):
    /// navChrome == STARGATE_COMMAND.
    var isStargateTacticalFrame: Bool = false
    var panelShapeKind: SheetChromeShapeKind = .rounded
    var actionButtonShapeKind: SheetChromeShapeKind =
        .rounded
    /// Tactical frame chamfer: shaded 4, else 6
    /// (Android FloaterWindowFrame).
    var tacticalChamferSize: Double = 6
    /// Chevrons only unshaded at width >= 240.
    var tacticalShowChevronNotches: Bool = false
    /// Accent: focused primary, else outlineVariant.
    var tacticalAccentIsPrimary: Bool = false
}

enum SheetChromeAdaptationPolicy {
    private static let touchFloor: Double = 44

    /// Android isSweepDesk (e66cc1a9 + a8e48775):
    /// LCARS split-frame nav chrome, sweep head,
    /// non-chamfer card. Editorial/Swiss/brutalist
    /// packs never carry the split frame, so the
    /// nav gate subsumes their exclusions. A nil
    /// navChrome is not the split frame.
    static func isSweepDesk(
        look: LayoutLook, navChrome: NavChrome?
    ) -> Bool {
        navChrome == .lcarsSplitFrame
            && look.head == .sweep
            && look.card != .chamfer
    }

    static func plan(
        look: LayoutLook,
        isActive: Bool,
        adaptation: DesktopAdaptation = .default,
        shadowPolicy: ShadowPolicy = .elevated,
        navChrome: NavChrome? = nil,
        isShaded: Bool = false,
        panelWidthPt: Double? = nil
    ) -> SheetChromePlan {
        let sweepDesk = isSweepDesk(
            look: look, navChrome: navChrome
        )
        let titlebar = look.head == .titlebar
        let bevel = shadowPolicy == .bevel
        let chrome = adaptation.windowChrome
        // Android 02a7f0c9: tactical frame keys on
        // navChrome; chamfer shape keys on the card.
        // iOS stargate has no canonical look yet
        // (soft fallback), so tactical also implies
        // chamfer here -- disclosed deviation.
        let tactical = navChrome == .stargateCommand
        let chamfer = look.card == .chamfer || tactical
        let panelShape: SheetChromeShapeKind =
            bevel ? .rectangle
                : sweepDesk ? .rounded
                : chrome.panelRadius == 0 ? .rectangle
                : chamfer ? .cutCorner : .rounded
        let actionShape: SheetChromeShapeKind =
            titlebar ? .rectangle
                : sweepDesk ? .pill
                : chrome.controlRadius == 0 ? .rectangle
                : chamfer ? .cutCorner : .rounded
        return SheetChromePlan(
            isSweepDesk: sweepDesk,
            isTitlebarChrome: titlebar,
            isBevelFrame: bevel,
            elbowBadgeVisible: sweepDesk
                && adaptation.sweep.showElbowBar,
            elbowBadgeLabel: isActive ? "LCARS" : "SYS",
            showElbowBar: sweepDesk
                && adaptation.sweep.showElbowBar,
            headerHeight: max(
                touchFloor, chrome.titleBarHeight
            ),
            // Android titleBarPadding start: sweep 0,
            // titlebar 8, else 9 (LookResolver L1631).
            headerLeadingPadding: sweepDesk
                ? 0 : (titlebar ? 8 : 9),
            panelRadius: chrome.panelRadius,
            // Android borderWidth: bevel frame or
            // sweep-desk 2, else 1 (L1542). The c917
            // sweep-only form under-bordered winamp.
            borderWidth: (bevel || sweepDesk) ? 2 : 1,
            // Android precedence (L1670-1704): titlebar
            // bevel first, then sweep pill, else
            // outlined; square 0 radius on titlebar.
            actionButtonStyle: titlebar
                ? .bevel
                : (sweepDesk ? .pill : .outlined),
            actionButtonSize: touchFloor,
            actionButtonCornerRadius: titlebar
                ? 0
                : (sweepDesk
                    ? 999 : chrome.controlRadius),
            actionButtonVisualSize: titlebar ? 28 : 24,
            actionButtonBorderWidth: titlebar ? 0 : 1,
            actionButtonUseBevel: titlebar,
            actionButtonBackgroundIsWindowSurface: titlebar,
            actionButtonAlphaIsOpaque: titlebar,
            // Android titleLetterSpacingEm: titlebar
            // chrome 0.04, else 0.14 (L1636).
            titleLetterSpacingEm: titlebar ? 0.04 : 0.14,
            isStargateTacticalFrame: tactical,
            panelShapeKind: panelShape,
            actionButtonShapeKind: actionShape,
            tacticalChamferSize: isShaded ? 4 : 6,
            tacticalShowChevronNotches: tactical
                && !isShaded
                && (panelWidthPt ?? 0) >= 240,
            tacticalAccentIsPrimary: isActive
        )
    }

    /// Minimum alpha in [preferredAlpha, 1] for a
    /// translucent action-button foreground composited
    /// over the header background to meet WCAG AA
    /// text contrast; preferredAlpha (0.85) is kept
    /// untouched when it already clears the floor,
    /// and 1 is returned when even opaque cannot.
    static func actionButtonAlpha(
        foreground: LinkpointRGB,
        background: LinkpointRGB,
        preferredAlpha: Double = 0.85,
        minRatio: Double = ColorContrast.wcagAAText
    ) -> Double {
        let base = min(max(preferredAlpha, 0), 1)
        func compositedContrast(_ alpha: Double) -> Double {
            ColorContrast.contrastRatio(
                ColorContrast.blend(
                    background, foreground,
                    fraction: alpha
                ),
                background
            )
        }
        if compositedContrast(base) >= minRatio {
            return base
        }
        var lo = base
        var hi = 1.0
        for _ in 0 ..< 16 {
            let mid = (lo + hi) * 0.5
            if compositedContrast(mid) >= minRatio {
                hi = mid
            } else {
                lo = mid
            }
        }
        return hi
    }
}

// Session 1768: SurfaceTreatment + PreviewCardChrome
// tables (c919/c920 owed; Android 0b0edddd orbital
// frosted chrome, verified live at bad41f07).
// Android resolves both from layout.navChrome
// (LookResolver.surfaceTreatmentFor /
// previewCardChromeFor); iOS is key-keyed over the 21
// canonical pack keys (GeneratedCanonicalLayoutPacks
// navChrome mapping), unknown/nil -> nil so callers
// never render a guessed material. Rendering (blur,
// Reduce Transparency, safe area) is the caller's.
// UNVERIFIED-ON-APPLE.

/// Android `SurfaceTreatment`, same five cases.
enum SurfaceTreatment: String, Equatable, CaseIterable {
    case standard, frosted, gloss, aquaPorcelain, bevel
}

/// Android `PreviewCardChrome`, same fifteen cases.
enum PreviewCardChrome: String, Equatable, CaseIterable {
    case standard
    case liquidGlass
    case bevel3D
    case frutigerAeroGloss
    case swissHairline
    case artDecoStepped
    case brutalistFrame
    case skeuomorphTactile
    case cyberpunkChamfer
    case stargateCommand
    case lcarsCap
    case macAquaPinstripe
    case crtTerminal
    case metroFlat
    case pspXmbFrosted
}

enum SurfaceChromePolicy {
    /// Android `surfaceTreatmentFor`, keyed by layout
    /// pack key. `orbital` is `.frosted` (ORBITAL_HUD
    /// was in the frosted group before 0b0edddd too).
    static func surfaceTreatment(
        forLayoutKey key: String?
    ) -> SurfaceTreatment? {
        switch key {
        case "polished", "liquid_glass", "orbital",
             "psp_xmb":
            return .frosted
        case "frutiger_aero":
            return .gloss
        case "mac_aqua":
            return .aquaPorcelain
        case "skeuomorph", "win95", "winamp":
            return .bevel
        case "press", "terminal", "brutalist",
             "compact", "cyberpunk", "lcars",
             "rule_rail", "m3_expressive", "pipboy",
             "stargate", "swiss", "metro":
            return .standard
        default:
            return nil
        }
    }

    /// Android `previewCardChromeFor`, keyed by layout
    /// pack key. `orbital` is `.liquidGlass` since
    /// Android 0b0edddd; it was `.standard` before.
    static func previewCardChrome(
        forLayoutKey key: String?
    ) -> PreviewCardChrome? {
        switch key {
        case "liquid_glass", "polished", "orbital":
            return .liquidGlass
        case "winamp", "win95":
            return .bevel3D
        case "frutiger_aero":
            return .frutigerAeroGloss
        case "swiss", "press", "terminal":
            return .swissHairline
        case "rule_rail":
            return .artDecoStepped
        case "brutalist":
            return .brutalistFrame
        case "skeuomorph":
            return .skeuomorphTactile
        case "cyberpunk":
            return .cyberpunkChamfer
        case "stargate":
            return .stargateCommand
        case "lcars":
            return .lcarsCap
        case "mac_aqua":
            return .macAquaPinstripe
        case "pipboy":
            return .crtTerminal
        case "metro":
            return .metroFlat
        case "psp_xmb":
            return .pspXmbFrosted
        case "compact", "m3_expressive":
            return .standard
        default:
            return nil
        }
    }
}

// Mirror cycle 921: SurfaceChrome caller resolution for
// the Appearance Studio live preview card. Android
// f4e70f8a..1bbaa5f8 is extraction/test/compile churn
// only (no new contract), so this advances the owed
// s1768 caller wiring instead. Translucency is wanted
// only where the s1768 tables say frosted/gloss/
// aqua-porcelain surface or liquid-glass/frutiger/
// psp-xmb/mac-aqua preview chrome; every other pack
// (and unknown/nil keys) stays opaque — no guessed
// material. Reduce Transparency always wins: the
// caller passes the SwiftUI environment value and an
// opaque themed surface is resolved instead. The
// theme's glass-effects switch is applied by the
// caller's translucentSurfaceStyle. UNVERIFIED-ON-APPLE.

extension SurfaceChromePolicy {
    /// Whether the preview card for `key` wants a
    /// translucent material before accessibility and
    /// glass-effects overrides are applied.
    static func previewSurfaceWantsTranslucency(
        forLayoutKey key: String?
    ) -> Bool {
        switch surfaceTreatment(forLayoutKey: key) {
        case .frosted, .gloss, .aquaPorcelain:
            return true
        case .standard, .bevel, nil:
            break
        }
        switch previewCardChrome(forLayoutKey: key) {
        case .liquidGlass, .frutigerAeroGloss,
             .pspXmbFrosted, .macAquaPinstripe:
            return true
        default:
            return false
        }
    }

    /// Effective preview-card translucency: Reduce
    /// Transparency forces the opaque themed surface
    /// even for frosted/gloss packs (orbital included).
    static func previewSurfaceIsTranslucent(
        forLayoutKey key: String?,
        reduceTransparency: Bool
    ) -> Bool {
        !reduceTransparency
            && previewSurfaceWantsTranslucency(
                forLayoutKey: key
            )
    }
}

// MARK: - Desktop chrome model (session 1775)

//
// Android b9340ec0 "feat(ui): add desktop menu bar, 40dp
// taskbar dock, and keyboard shortcut groups" (merged
// 7ae8fbd2 PR #3080, l10n/gate fix 1cd1e08b) at
// 2e1429ec, DesktopChromeModel.kt:1-723, translated to
// iOS parameters: pure value model only, no menu bar /
// taskbar view yet (DesktopAdaptation tokens above are
// the styling contract), hardware-keyboard keys as a
// value enum instead of Compose Key, shortcut labels
// verbatim Android ("Ctrl+...") until the iPad shell
// decides its modifier presentation, floater registry
// as caller-supplied definitions (Android reads
// LpLayoutModel.REGISTRY; no iOS registry equivalent
// is wired here, so DesktopChromeState.floaters
// defaults empty rather than inventing 20 panels).
// shell_desktop_* strings x11 locales (1cd1e08b) and
// the menu-bar/taskbar views + Root desktop-mode gate
// remain owed; no wire path invented.

/// Top-level desktop menu identifiers matching `FMENU`
/// in linkpoint-design (Android DesktopMenuId).
enum DesktopMenuId: String, CaseIterable, Equatable {
    case file, edit, view, world, build, help

    var label: String {
        switch self {
        case .file: return "File"
        case .edit: return "Edit"
        case .view: return "View"
        case .world: return "World"
        case .build: return "Build"
        case .help: return "Help"
        }
    }

    /// Localized menu header (Android
    /// `shell_desktop_menu_*`); `label` keeps the
    /// English fallback (s1803 pattern).
    var labelKey: L10nKey {
        switch self {
        case .file: return L10n.Shell.Desktop.menuFile
        case .edit: return L10n.Shell.Desktop.menuEdit
        case .view: return L10n.Shell.Desktop.menuView
        case .world: return L10n.Shell.Desktop.menuWorld
        case .build: return L10n.Shell.Desktop.menuBuild
        case .help: return L10n.Shell.Desktop.menuHelp
        }
    }

    var testTagKey: String { rawValue }
}

/// Keyboard-shortcut sheet groups, Android order
/// (DesktopShortcutCatalog.DesktopShortcutSheetGroup,
/// 6ae4c358: `labelRes` replaces hardcoded English).
/// iOS has no shortcut-sheet consumer yet; the group
/// model + localized titles land here so the sheet /
/// UIKeyCommand discoverability surface resolves
/// titles through `labelKey`, never hardcoded text.
/// Shortcut item labels remain a follow-up slice,
/// matching Android's disclosed remainder.
enum DesktopShortcutSheetGroup: String, CaseIterable, Equatable {
    case desktopMenu = "desktop_menu"
    case buildMode = "build_mode"
    case floatersAndWindows = "floaters_windows"

    /// English fallback title, verbatim Android en.
    var label: String {
        switch self {
        case .desktopMenu: return "Desktop Menu"
        case .buildMode: return "Build Mode"
        case .floatersAndWindows:
            return "Floaters & Windows"
        }
    }

    /// Localized title (Android `labelRes`, 6ae4c358).
    var labelKey: L10nKey {
        switch self {
        case .desktopMenu:
            return L10n.Shell.Desktop.shortcutGroupDesktopMenu
        case .buildMode:
            return L10n.Shell.Desktop.shortcutGroupBuildMode
        case .floatersAndWindows:
            return L10n.Shell.Desktop
                .shortcutGroupFloatersWindows
        }
    }
}

/// One keyboard-shortcut sheet row (Android
/// DesktopShortcutEntry sheet fields, f111e663:
/// `sheetLabelRes` localizes the sheet label,
/// falling back to `sheetLabel`). `label` keeps
/// the English sheet label verbatim; consumers
/// resolve `labelKey`. Chord display is the
/// Android KeyChord (Ctrl/Alt/Shift + key).
struct DesktopShortcutSheetItem: Equatable {
    let id: String
    let group: DesktopShortcutSheetGroup
    let label: String
    let labelKey: L10nKey
    let chordDisplay: String

    /// All sheet rows, Android catalog order.
    static let all: [DesktopShortcutSheetItem] = [
        DesktopShortcutSheetItem(id: "take_snapshot", group: .desktopMenu, label: "Take Snapshot", labelKey: L10n.Shell.Desktop.shortcutTakeSnapshot, chordDisplay: "Ctrl+Shift+S"),
        DesktopShortcutSheetItem(id: "preferences", group: .desktopMenu, label: "Preferences", labelKey: L10n.Shell.Desktop.shortcutPreferences, chordDisplay: "Ctrl+P"),
        DesktopShortcutSheetItem(id: "theme_studio", group: .desktopMenu, label: "Theme Studio", labelKey: L10n.Shell.Desktop.shortcutThemeStudio, chordDisplay: "Ctrl+Shift+T"),
        DesktopShortcutSheetItem(id: "upload_asset", group: .desktopMenu, label: "Upload Asset", labelKey: L10n.Shell.Desktop.shortcutUploadAsset, chordDisplay: "Ctrl+U"),
        DesktopShortcutSheetItem(id: "teleport_home", group: .desktopMenu, label: "Teleport Home", labelKey: L10n.Shell.Desktop.shortcutTeleportHome, chordDisplay: "Ctrl+Shift+H"),
        DesktopShortcutSheetItem(id: "world_map", group: .desktopMenu, label: "World Map", labelKey: L10n.Shell.Desktop.shortcutWorldMap, chordDisplay: "Ctrl+M"),
        DesktopShortcutSheetItem(id: "mini_map", group: .desktopMenu, label: "Mini-Map", labelKey: L10n.Shell.Desktop.shortcutMiniMap, chordDisplay: "Ctrl+Shift+M"),
        DesktopShortcutSheetItem(id: "places_landmarks", group: .desktopMenu, label: "Places & Landmarks", labelKey: L10n.Shell.Desktop.shortcutPlacesLandmarks, chordDisplay: "Ctrl+L"),
        DesktopShortcutSheetItem(id: "sit_stand", group: .desktopMenu, label: "Sit / Stand", labelKey: L10n.Shell.Desktop.shortcutSitStand, chordDisplay: "Alt+Shift+S"),
        DesktopShortcutSheetItem(id: "toggle_build_tools", group: .buildMode, label: "Toggle Build Tools", labelKey: L10n.Shell.Desktop.shortcutToggleBuildTools, chordDisplay: "Ctrl+B"),
        DesktopShortcutSheetItem(id: "build_focus", group: .buildMode, label: "Focus / Select", labelKey: L10n.Shell.Desktop.shortcutBuildFocus, chordDisplay: "Ctrl+1"),
        DesktopShortcutSheetItem(id: "build_move", group: .buildMode, label: "Move", labelKey: L10n.Shell.Desktop.shortcutBuildMove, chordDisplay: "Ctrl+2"),
        DesktopShortcutSheetItem(id: "build_rotate", group: .buildMode, label: "Rotate", labelKey: L10n.Shell.Desktop.shortcutBuildRotate, chordDisplay: "Ctrl+3"),
        DesktopShortcutSheetItem(id: "build_stretch", group: .buildMode, label: "Stretch", labelKey: L10n.Shell.Desktop.shortcutBuildStretch, chordDisplay: "Ctrl+4"),
        DesktopShortcutSheetItem(id: "nearby_chat", group: .floatersAndWindows, label: "Nearby Chat", labelKey: L10n.Shell.Desktop.shortcutNearbyChat, chordDisplay: "Ctrl+H"),
        DesktopShortcutSheetItem(id: "inventory", group: .floatersAndWindows, label: "Inventory", labelKey: L10n.Shell.Desktop.shortcutInventory, chordDisplay: "Ctrl+I"),
        DesktopShortcutSheetItem(id: "search", group: .floatersAndWindows, label: "Search", labelKey: L10n.Shell.Desktop.shortcutSearch, chordDisplay: "Ctrl+F"),
        DesktopShortcutSheetItem(id: "outfits_appearance", group: .floatersAndWindows, label: "Outfits & Appearance", labelKey: L10n.Shell.Desktop.shortcutOutfitsAppearance, chordDisplay: "Ctrl+O"),
        DesktopShortcutSheetItem(id: "friends", group: .floatersAndWindows, label: "Friends", labelKey: L10n.Shell.Desktop.shortcutFriends, chordDisplay: "Ctrl+Shift+F"),
        DesktopShortcutSheetItem(id: "groups", group: .floatersAndWindows, label: "Groups", labelKey: L10n.Shell.Desktop.shortcutGroups, chordDisplay: "Ctrl+Shift+G"),
        DesktopShortcutSheetItem(id: "radar", group: .floatersAndWindows, label: "Radar", labelKey: L10n.Shell.Desktop.shortcutRadar, chordDisplay: "Ctrl+Shift+R"),
        DesktopShortcutSheetItem(id: "objects", group: .floatersAndWindows, label: "Objects", labelKey: L10n.Shell.Desktop.shortcutObjects, chordDisplay: "Ctrl+Shift+O"),
        DesktopShortcutSheetItem(id: "teleport", group: .floatersAndWindows, label: "Teleport", labelKey: L10n.Shell.Desktop.shortcutTeleport, chordDisplay: "Ctrl+T"),
        DesktopShortcutSheetItem(id: "my_profile", group: .floatersAndWindows, label: "My Profile", labelKey: L10n.Shell.Desktop.shortcutMyProfile, chordDisplay: "Ctrl+Shift+P"),
        DesktopShortcutSheetItem(id: "diagnostics_stats", group: .floatersAndWindows, label: "Diagnostics & Stats", labelKey: L10n.Shell.Desktop.shortcutDiagnosticsStats, chordDisplay: "Ctrl+Shift+1"),
        DesktopShortcutSheetItem(id: "cycle_side_pane", group: .floatersAndWindows, label: "Cycle Side Pane", labelKey: L10n.Shell.Desktop.shortcutCycleSidePane, chordDisplay: "Ctrl+Tab"),
    ]

    /// Rows grouped Android
    /// buildKeyboardShortcutGroups order: group
    /// declaration order, empty groups omitted,
    /// catalog order within each group.
    static func sections(
        items: [DesktopShortcutSheetItem] = all
    ) -> [DesktopShortcutSheetSection] {
        DesktopShortcutSheetGroup.allCases.compactMap { group in
            let rows = items.filter { $0.group == group }
            return rows.isEmpty ? nil : DesktopShortcutSheetSection(group: group, items: rows)
        }
    }
}

/// One titled shortcut-sheet section.
struct DesktopShortcutSheetSection: Equatable {
    let group: DesktopShortcutSheetGroup
    let items: [DesktopShortcutSheetItem]
}

/// Actions dispatched by desktop menu items and desktop
/// keyboard shortcuts (Android DesktopMenuAction).
enum DesktopMenuAction: Equatable {
    case uploadAsset
    case takeSnapshot
    case openPreferences
    case openAppearance
    case logout
    case undo
    case redo
    case openMyProfile
    case openOutfits
    case openAo
    case openGestures
    case toggleFloater(String)
    case teleportHome
    case toggleWorldMap
    case toggleMiniMap
    case openPlaces
    case toggleFly
    case toggleSit
    case openEnvironment
    case openParcel
    case toggleBuildTools
    case buildModeFocus
    case buildModeMove
    case buildModeRotate
    case buildModeStretch
    case openScriptDebug
    case openAreaSearch
    case showKeyboardShortcuts
    case openDiagnostics
    case openAvatarHealth
    case openCache
    case openAbout
}

/// Single entry inside a desktop dropdown menu.
struct DesktopMenuItemSpec: Equatable {
    let id: String
    let label: String
    /// Localized static label (Android `labelRes`,
    /// bacca81e); nil for dynamic View floater titles
    /// and separators. `label` keeps the English
    /// fallback / dynamic text (Android empties it;
    /// iOS consumers/tests still read it).
    var labelKey: L10nKey?
    var shortcutLabel: String?
    var checked: Bool?
    var isSeparator: Bool = false
    var enabled: Bool = true
    var action: DesktopMenuAction?

    var isInteractive: Bool {
        !isSeparator && enabled && action != nil
    }
}

/// State of one desktop floater entry in the View menu
/// and taskbar pill strip.
struct DesktopFloaterEntry: Equatable {
    let id: String
    let title: String
    var shortcutLabel: String?
    var isOpen: Bool = false
    var isMinimized: Bool = false
    var isFocused: Bool = false

    /// Per linkpoint-design MenuBar.jsx, View checkmarks
    /// appear for floaters open and not minimized.
    var isVisibleInViewMenu: Bool {
        isOpen && !isMinimized
    }
}

/// Caller-supplied floater definition (Android reads
/// these from LpLayoutModel.REGISTRY).
struct DesktopFloaterDefinition: Equatable {
    let id: String
    let title: String
    var defaultOpen: Bool = false
    var bridgeExtra: Bool = false
}

/// Live panel flags merged over a definition (Android
/// LpLayoutState panel open/minimised).
struct DesktopFloaterPanelState: Equatable {
    var open: Bool
    var minimised: Bool = false
}

/// Full 12-item `CBTN` desktop dock button palette.
enum DesktopDockButtonId: String, CaseIterable, Equatable {
    case fly, sit, snap, mini, inv, home
    case ao, sun, build, map, radar, voice

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fly: return "FLY"
        case .sit: return "SIT"
        case .snap: return "SNAP"
        case .mini: return "MINI"
        case .inv: return "INV"
        case .home: return "HOME"
        case .ao: return "AO"
        case .sun: return "SUN"
        case .build: return "BUILD"
        case .map: return "MAP"
        case .radar: return "RADAR"
        case .voice: return "VOICE"
        }
    }

    var contentDescription: String {
        switch self {
        case .fly: return "Toggle fly"
        case .sit: return "Toggle sit or stand"
        case .snap: return "Take snapshot"
        case .mini: return "Toggle mini-map"
        case .inv: return "Toggle inventory"
        case .home: return "Teleport home"
        case .ao: return "Toggle animation override"
        case .sun: return "Open environment settings"
        case .build: return "Open build tools"
        case .map: return "Toggle world map"
        case .radar: return "Toggle radar"
        case .voice: return "Toggle voice controls"
        }
    }

    /// Localized dock label (Android `labelRes`,
    /// a3cf768b); `label` keeps English fallback.
    var labelKey: L10nKey {
        switch self {
        case .fly: return L10n.Shell.Desktop.dockFly
        case .sit: return L10n.Shell.Desktop.dockSit
        case .snap: return L10n.Shell.Desktop.dockSnap
        case .mini: return L10n.Shell.Desktop.dockMini
        case .inv: return L10n.Shell.Desktop.dockInv
        case .home: return L10n.Shell.Desktop.dockHome
        case .ao: return L10n.Shell.Desktop.dockAo
        case .sun: return L10n.Shell.Desktop.dockSun
        case .build: return L10n.Shell.Desktop.dockBuild
        case .map: return L10n.Shell.Desktop.dockMap
        case .radar: return L10n.Shell.Desktop.dockRadar
        case .voice: return L10n.Shell.Desktop.dockVoice
        }
    }

    /// Localized dock accessibility text (Android
    /// `contentDescriptionRes`, a3cf768b).
    var contentDescriptionKey: L10nKey {
        switch self {
        case .fly: return L10n.Shell.Desktop.dockFlyCd
        case .sit: return L10n.Shell.Desktop.dockSitCd
        case .snap: return L10n.Shell.Desktop.dockSnapCd
        case .mini: return L10n.Shell.Desktop.dockMiniCd
        case .inv: return L10n.Shell.Desktop.dockInvCd
        case .home: return L10n.Shell.Desktop.dockHomeCd
        case .ao: return L10n.Shell.Desktop.dockAoCd
        case .sun: return L10n.Shell.Desktop.dockSunCd
        case .build: return L10n.Shell.Desktop.dockBuildCd
        case .map: return L10n.Shell.Desktop.dockMapCd
        case .radar: return L10n.Shell.Desktop.dockRadarCd
        case .voice: return L10n.Shell.Desktop.dockVoiceCd
        }
    }

    /// 8 default `cDock` buttons.
    static let defaultDockIds: [DesktopDockButtonId] = [
        .fly, .sit, .snap, .mini, .inv, .home, .ao, .sun,
    ]
}

/// Visual state for one taskbar dock button.
struct DesktopDockButtonState: Equatable {
    let id: DesktopDockButtonId
    var active: Bool = false
    var enabled: Bool = true
}

/// Desktop chrome value state. Android also carries the
/// dispatch callbacks; those belong to the iOS view
/// wiring chunk, not this pure model.
struct DesktopChromeState: Equatable {
    var enabled: Bool = false
    var floaters: [DesktopFloaterEntry] = []
    var dockButtons: [DesktopDockButtonState] =
        DesktopChromeModel.defaultDockButtons()
    var camHudActive: Bool = false
    var clockText: String = "—"
}

/// Desktop-mode gate (mirror c927). Android contract
/// (@a968a26e): Root.kt:1291-1295 isWide =
/// classifyLinkpointWindowClass(...).useWideRail;
/// WindowPosture.kt:311,412-419 useWideRail =
/// width >= 720dp (WIDE_RAIL_MIN_WIDTH_DP =
/// LpLayoutModel.NARROW_BREAKPOINT_DP), book-posture
/// foldables below 840dp deferred (no iOS fold
/// posture, not ported). Root.kt:1330
/// desktopModeEnabled = isWide &&
/// desktopFloatersEnabled; ShellChromePrimitives.kt:
/// 1169 isDesktopMode = isWide &&
/// desktopChrome.enabled. Prefs.kt:183-191 pref
/// desktop_floaters_enabled defaults to
/// isDesktopFreeformEnvironment (ChromeOS/PC/
/// freeform, WindowPosture.kt:130-138) and is
/// opt-in otherwise; on iOS the caller supplies
/// that environment verdict, no detection invented
/// here. The floater WORKSPACE is stricter than
/// the chrome gate: WindowPosture.kt:301-303
/// DESKTOP_FLOATERS needs enabled && height >=
/// 480dp (COMPACT_HEIGHT_MIN_DP) && width >=
/// 1440dp, so menu-bar/taskbar chrome can be on
/// at 720pt while floaters stay off -- flagged,
/// Android behaviour kept, not harmonised.
/// Root.kt:1334-1340 clock refreshes every 30s
/// only while desktop mode is enabled. iOS
/// parameters: single window, width/height in
/// points from the scene, touch-first; this gate
/// only decides chrome visibility, views owed.
enum DesktopModeGate {
    private static let wideRailMinWidthPt: Double = 720
    private static let desktopFloatersMinWidthPt: Double = 1440
    private static let compactHeightMinPt: Double = 480
    static let preferenceKey = "desktop_floaters_enabled"
    static let clockRefreshSeconds: Double = 30

    /// Android safeWidth = widthDp.coerceAtLeast(0);
    /// non-finite iOS sizes fail closed.
    static func isWide(widthPt: Double) -> Bool {
        widthPt.isFinite && widthPt >= wideRailMinWidthPt
    }

    static func isDesktopMode(
        isWide: Bool, desktopFloatersEnabled: Bool
    ) -> Bool {
        isWide && desktopFloatersEnabled
    }

    static func isDesktopMode(
        widthPt: Double, desktopFloatersEnabled: Bool
    ) -> Bool {
        isDesktopMode(
            isWide: isWide(widthPt: widthPt),
            desktopFloatersEnabled: desktopFloatersEnabled
        )
    }

    /// Stricter floater-workspace eligibility
    /// (DESKTOP_FLOATERS split mode), distinct
    /// from the chrome gate above.
    static func floatersWorkspaceEligible(
        widthPt: Double, heightPt: Double,
        desktopFloatersEnabled: Bool
    ) -> Bool {
        desktopFloatersEnabled
            && widthPt.isFinite && heightPt.isFinite
            && heightPt >= compactHeightMinPt
            && widthPt >= desktopFloatersMinWidthPt
    }

    /// Pref default: on only in a desktop-class
    /// environment, opt-in otherwise.
    static func defaultEnabled(
        isDesktopClassEnvironment: Bool
    ) -> Bool {
        isDesktopClassEnvironment
    }

    static func shouldRunClock(
        isDesktopMode: Bool
    ) -> Bool {
        isDesktopMode
    }
}

/// Desktop chrome presentation seam (s1777): the
/// menu-bar / taskbar view contract the SwiftUI
/// host consumes, translated from Android
/// DesktopChrome.kt @a968a26e (DesktopWorkspaceShell
/// :85-101, DesktopMenuBar :109-138, telemetry
/// strip :350-427, DesktopTaskbar :440-692).
/// Metrics are Android dp read as iOS points;
/// testTags become accessibility identifiers
/// verbatim. Visibility is NOT re-gated here:
/// the host sets DesktopChromeState.enabled from
/// DesktopModeGate.isDesktopMode(widthPt:
/// desktopFloatersEnabled:) (Android Root.kt:1330)
/// and renders chrome iff enabled -- double-gating
/// would diverge when the pref flips mid-session.
/// SwiftUI views + host wiring still owed; this
/// seam carries every derivation the views need
/// so no view re-invents Android fallbacks.
enum DesktopChromePresentation {
    static let menuBarHeightPt: Double = 32
    static let taskbarHeightPt: Double = 40
    /// 72pt total vertical chrome (DesktopChrome.kt:81).
    static var totalChromeHeightPt: Double {
        menuBarHeightPt + taskbarHeightPt
    }

    static let dropdownMinWidthPt: Double = 216
    static let dropdownItemMinHeightPt: Double = 32
    static let chatInputMinWidthPt: Double = 260
    static let chatInputMaxWidthPt: Double = 340
    static let chatInputHeightPt: Double = 26
    static let floaterPillHeightPt: Double = 26
    static let camHudHeightPt: Double = 26
    static let dockButtonHeightPt: Double = 26
    static let regionMaxWidthPt: Double = 180
    static let menuBarHorizontalPaddingPt: Double = 6
    static let taskbarHorizontalPaddingPt: Double = 8
    static let chromeSpacingPt: Double = 8
    static let pillSpacingPt: Double = 4
    private static let borderWidthPt: Double = 1

    static let menuBarIdentifier = "desktop_menu_bar"
    static let menuButtonsRowIdentifier =
        "desktop_menu_buttons_row"
    static let statusStripIdentifier =
        "desktop_menu_status_strip"
    static let balanceIdentifier = "desktop_status_balance"
    static let regionIdentifier = "desktop_status_region"
    static let fpsIdentifier = "desktop_status_fps"
    static let clockIdentifier = "desktop_status_clock"
    static let themeTriggerIdentifier =
        "desktop_status_theme_trigger"
    static let taskbarIdentifier = "desktop_taskbar"
    static let chatFormIdentifier =
        "desktop_taskbar_chat_form"
    static let chatInputIdentifier =
        "desktop_taskbar_chat_input"
    static let chatSayIdentifier = "desktop_taskbar_chat_say"
    static let floaterPillsIdentifier =
        "desktop_taskbar_floater_pills"
    static let camHudIdentifier =
        "desktop_taskbar_cam_hud_toggle"
    static let dockButtonsIdentifier =
        "desktop_taskbar_dock_buttons"

    static func menuHeaderIdentifier(
        _ menu: DesktopMenuId
    ) -> String {
        "desktop_menu_header_\(menu.testTagKey)"
    }

    private static func menuDropdownIdentifier(
        _ menu: DesktopMenuId
    ) -> String {
        "desktop_menu_dropdown_\(menu.testTagKey)"
    }

    static func menuItemIdentifier(
        _ item: DesktopMenuItemSpec
    ) -> String {
        "desktop_menu_item_\(item.id)"
    }

    static func dockButtonIdentifier(
        _ button: DesktopDockButtonState
    ) -> String {
        "desktop_dock_btn_\(button.id.id)"
    }

    /// Android submitNearbyChat (:454-460): trims,
    /// sends only non-empty, caller clears the
    /// draft only on a send.
    static func nearbyChatSubmission(
        draft: String
    ) -> String? {
        let trimmed = draft.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Android placeholder shows iff the draft is
    /// exactly empty (:499); a whitespace-only
    /// draft hides it -- preserved, not harmonised.
    static func showsNearbyChatPlaceholder(
        draft: String
    ) -> Bool {
        draft.isEmpty
    }
}

/// Telemetry strip text (Android :354-362).
/// Fallbacks verbatim: disconnected or blank
/// region/fps collapse to em-dash forms, blank
/// balance to "L$ \u{2014}", blank clock to
/// "\u{2014}". Android quirk preserved: maturity
/// appends even when the region itself fell back
/// ("\u{2014} [M]"), and a non-blank balance/clock
/// is shown untrimmed (ifBlank, not trim).
struct DesktopTelemetryPresentation: Equatable {
    var balanceText: String
    var regionText: String
    var fpsText: String
    var clockText: String
    var themeStudioLabel: String
    var parcelStatus: ParcelStatusBarPresentation?

    init(
        balance: String,
        isConnected: Bool,
        regionName: String?,
        regionMaturity: String?,
        fps: Int?,
        clockText: String,
        labels: DesktopChromeLabels,
        parcelStatus: ParcelStatusBarPresentation? = nil
    ) {
        func trimmedNonEmpty(
            _ value: String?
        ) -> String? {
            guard let value else { return nil }
            let trimmed = value.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            return trimmed.isEmpty ? nil : trimmed
        }
        let region = isConnected
            ? trimmedNonEmpty(regionName) : nil
        let maturity = isConnected
            ? trimmedNonEmpty(regionMaturity) : nil
        let regionBase = region ?? "\u{2014}"
        regionText = maturity.map {
            "\(regionBase) [\($0)]"
        } ?? regionBase
        if isConnected, let fps, fps > 0 {
            fpsText = "\(fps) FPS"
        } else {
            fpsText = "\u{2014} FPS"
        }
        balanceText = balance.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty
            ? "L$ \u{2014}" : balance
        self.clockText = clockText.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty
            ? "\u{2014}" : clockText
        themeStudioLabel = labels.themeStudio
        self.parcelStatus = isConnected ? parcelStatus : nil
    }
}

/// One taskbar floater pill (Android :555-613).
/// Only open floaters pill; state key precedence
/// focused > minimized > unfocused (a focused
/// minimized floater reads "active" -- Android
/// when-order, preserved). Minimized titles get
/// the "\u{25AA} " prefix and italic; focused
/// titles semibold.
struct DesktopFloaterPillPresentation: Equatable {
    var floaterId: String
    var title: String
    var stateKey: String
    var isItalic: Bool
    var isSemibold: Bool
    var identifier: String

    static func pills(
        from floaters: [DesktopFloaterEntry]
    ) -> [DesktopFloaterPillPresentation] {
        floaters.filter(\.isOpen).map { floater in
            let stateKey = floater.isFocused
                ? "active"
                : (floater.isMinimized
                    ? "minimized" : "unfocused")
            return DesktopFloaterPillPresentation(
                floaterId: floater.id,
                title: floater.isMinimized
                    ? "\u{25AA} \(floater.title)"
                    : floater.title,
                stateKey: stateKey,
                isItalic: floater.isMinimized,
                isSemibold: floater.isFocused,
                identifier: "desktop_floater_pill_\(floater.id)"
                    + "_\(stateKey)"
            )
        }
    }
}

enum DesktopChromeModel {
    private static let floaterShortcutLabels: [String: String] = [
        "chat": "Ctrl+H",
        "radar": "Ctrl+Shift+R",
        "map": "Ctrl+M",
        "teleport": "Ctrl+T",
        "parcel": "Ctrl+Alt+P",
        "objects": "Ctrl+Shift+O",
        "friends": "Ctrl+Shift+F",
        "groups": "Ctrl+Shift+G",
        "inventory": "Ctrl+I",
        "outfits": "Ctrl+O",
        "profile": "Ctrl+Shift+P",
        "search": "Ctrl+F",
        "settings": "Ctrl+P",
        "diagnostics": "Ctrl+Shift+1",
    ]

    private static func formatFloaterTitle(_ rawTitle: String) -> String {
        rawTitle.lowercased()
            .split(separator: " ",
                   omittingEmptySubsequences: false)
            .map { word in
                word.prefix(1).uppercased()
                    + word.dropFirst()
            }
            .joined(separator: " ")
    }

    /// Builds floater entries from definitions (all
    /// non-`world_3d`, non-bridge-extra panels) merged
    /// with live open/minimised flags.
    static func buildFloaters(
        definitions: [DesktopFloaterDefinition],
        panelStates: [String: DesktopFloaterPanelState] = [:],
        focusedFloaterId: String? = nil
    ) -> [DesktopFloaterEntry] {
        definitions
            .filter { !$0.bridgeExtra && $0.id != "world_3d" }
            .map { def in
                let panel = panelStates[def.id]
                let isOpen = panel?.open ?? def.defaultOpen
                let isMinimized = panel?.minimised ?? false
                return DesktopFloaterEntry(
                    id: def.id,
                    title: formatFloaterTitle(def.title),
                    shortcutLabel: floaterShortcutLabels[def.id],
                    isOpen: isOpen,
                    isMinimized: isMinimized,
                    isFocused: isOpen && !isMinimized
                        && focusedFloaterId == def.id
                )
            }
    }

    static func defaultDockButtons(
        activeIds: Set<DesktopDockButtonId> = []
    ) -> [DesktopDockButtonState] {
        DesktopDockButtonId.defaultDockIds.map { id in
            DesktopDockButtonState(
                id: id, active: activeIds.contains(id)
            )
        }
    }

    private static func item(
        _ id: String, _ label: String,
        _ shortcutLabel: String? = nil,
        _ action: DesktopMenuAction,
        labelKey: L10nKey? = nil
    ) -> DesktopMenuItemSpec {
        DesktopMenuItemSpec(
            id: id, label: label, labelKey: labelKey,
            shortcutLabel: shortcutLabel, action: action
        )
    }

    private static func separator(
        _ id: String
    ) -> DesktopMenuItemSpec {
        DesktopMenuItemSpec(
            id: id, label: "", isSeparator: true
        )
    }

    /// The 6 `FMENU` dropdown item lists, View populated
    /// dynamically from the floater entries.
    static func menuItems(
        for menuId: DesktopMenuId,
        floaters: [DesktopFloaterEntry]
    ) -> [DesktopMenuItemSpec] {
        switch menuId {
        case .file:
            return [
                item("file_upload", "Upload Asset...",
                     "Ctrl+U", .uploadAsset,
                     labelKey: L10n.Shell.Desktop.menuItemFileUpload),
                item("file_snapshot", "Take Snapshot",
                     "Ctrl+Shift+S", .takeSnapshot,
                     labelKey: L10n.Shell.Desktop.menuItemFileSnapshot),
                separator("file_sep_1"),
                item("file_preferences", "Preferences...",
                     "Ctrl+P", .openPreferences,
                     labelKey: L10n.Shell.Desktop.menuItemFilePreferences),
                item("file_appearance", "Theme Studio...",
                     "Ctrl+Shift+T", .openAppearance,
                     labelKey: L10n.Shell.Desktop.menuItemFileAppearance),
                separator("file_sep_2"),
                item("file_logout", "Log Out",
                     "Ctrl+Q", .logout,
                     labelKey: L10n.Shell.Desktop.menuItemFileLogout),
            ]
        case .edit:
            return [
                item("edit_undo", "Undo",
                     "Ctrl+Z", .undo,
                     labelKey: L10n.Shell.Desktop.menuItemEditUndo),
                item("edit_redo", "Redo",
                     "Ctrl+Y", .redo,
                     labelKey: L10n.Shell.Desktop.menuItemEditRedo),
                separator("edit_sep_1"),
                item("edit_profile", "My Profile",
                     "Ctrl+Shift+P", .openMyProfile,
                     labelKey: L10n.Shell.Desktop.menuItemEditProfile),
                item("edit_outfits", "Outfits & Appearance",
                     "Ctrl+O", .openOutfits,
                     labelKey: L10n.Shell.Desktop.menuItemEditOutfits),
                item("edit_ao", "Animation Override (AO)",
                     nil, .openAo,
                     labelKey: L10n.Shell.Desktop.menuItemEditAo),
                item("edit_gestures", "Gestures",
                     "Ctrl+G", .openGestures,
                     labelKey: L10n.Shell.Desktop.menuItemEditGestures),
            ]
        case .view:
            return floaters.map { floater in
                DesktopMenuItemSpec(
                    id: "view_floater_\(floater.id)",
                    label: floater.title,
                    shortcutLabel: floater.shortcutLabel,
                    checked: floater.isVisibleInViewMenu,
                    action: .toggleFloater(floater.id)
                )
            }
        case .world:
            return [
                item("world_teleport_home", "Teleport Home",
                     "Ctrl+Shift+H", .teleportHome,
                     labelKey: L10n.Shell.Desktop.menuItemWorldTeleportHome),
                item("world_map", "World Map",
                     "Ctrl+M", .toggleWorldMap,
                     labelKey: L10n.Shell.Desktop.menuItemWorldMap),
                item("world_minimap", "Mini-Map",
                     "Ctrl+Shift+M", .toggleMiniMap,
                     labelKey: L10n.Shell.Desktop.menuItemWorldMinimap),
                item("world_places", "Places & Landmarks",
                     "Ctrl+L", .openPlaces,
                     labelKey: L10n.Shell.Desktop.menuItemWorldPlaces),
                separator("world_sep_1"),
                item("world_fly", "Fly / Stop Flying",
                     "Home", .toggleFly,
                     labelKey: L10n.Shell.Desktop.menuItemWorldFly),
                item("world_sit", "Sit / Stand",
                     "Alt+Shift+S", .toggleSit,
                     labelKey: L10n.Shell.Desktop.menuItemWorldSit),
                separator("world_sep_2"),
                item("world_environment",
                     "Environment (EEP)", nil,
                     .openEnvironment,
                     labelKey: L10n.Shell.Desktop.menuItemWorldEnvironment),
                item("world_parcel", "About Land / Parcel",
                     "Ctrl+Alt+P", .openParcel,
                     labelKey: L10n.Shell.Desktop.menuItemWorldParcel),
            ]
        case .build:
            return [
                item("build_tools", "Build Tools",
                     "Ctrl+B", .toggleBuildTools,
                     labelKey: L10n.Shell.Desktop.menuItemBuildTools),
                separator("build_sep_1"),
                item("build_focus", "Focus / Select",
                     "Ctrl+1", .buildModeFocus,
                     labelKey: L10n.Shell.Desktop.menuItemBuildFocus),
                item("build_move", "Move",
                     "Ctrl+2", .buildModeMove,
                     labelKey: L10n.Shell.Desktop.menuItemBuildMove),
                item("build_rotate", "Rotate",
                     "Ctrl+3", .buildModeRotate,
                     labelKey: L10n.Shell.Desktop.menuItemBuildRotate),
                item("build_stretch", "Stretch",
                     "Ctrl+4", .buildModeStretch,
                     labelKey: L10n.Shell.Desktop.menuItemBuildStretch),
                separator("build_sep_2"),
                item("build_script_debug",
                     "Script Debug Console", nil,
                     .openScriptDebug,
                     labelKey: L10n.Shell.Desktop.menuItemBuildScriptDebug),
                item("build_area_search", "Area Search",
                     nil, .openAreaSearch,
                     labelKey: L10n.Shell.Desktop.menuItemBuildAreaSearch),
            ]
        case .help:
            return [
                item("help_shortcuts", "Keyboard Shortcuts",
                     "Meta+/", .showKeyboardShortcuts,
                     labelKey: L10n.Shell.Desktop.menuItemHelpShortcuts),
                item("help_diagnostics",
                     "Diagnostics & Stats",
                     "Ctrl+Shift+1", .openDiagnostics,
                     labelKey: L10n.Shell.Desktop.menuItemHelpDiagnostics),
                item("help_avatar_health", "Avatar Health",
                     nil, .openAvatarHealth,
                     labelKey: L10n.Shell.Desktop.menuItemHelpAvatarHealth),
                item("help_cache", "Cache & Storage",
                     nil, .openCache,
                     labelKey: L10n.Shell.Desktop.menuItemHelpCache),
                separator("help_sep_1"),
                item("help_about", "About Linkpoint",
                     nil, .openAbout,
                     labelKey: L10n.Shell.Desktop.menuItemHelpAbout),
            ]
        }
    }
}

/// Hardware keys the desktop menubar/shortcut model
/// distinguishes (Android Compose Key subset).
enum DesktopMenuKey: Equatable {
    case directionRight, directionLeft
    case directionDown, directionUp
    case moveHome, moveEnd
    case enter, numPadEnter, spacebar, escape
    case other
}

/// WAI-ARIA menubar navigation state.
struct DesktopMenuNavigationState: Equatable {
    var focusedMenuIndex: Int = 0
    var openMenu: DesktopMenuId?
    var activeItemIndex: Int = -1
    var restoreFocusToMenuIndex: Int?
}

struct DesktopMenuKeyResult: Equatable {
    let state: DesktopMenuNavigationState
    let consumed: Bool
    var invokedAction: DesktopMenuAction?
}

/// Pure reducer for WAI-ARIA desktop menubar keyboard
/// navigation (arrows, Home, End, Enter, Space,
/// Escape, focus restoration).
enum DesktopMenuNavigationReducer {
    private static var menus: [DesktopMenuId] {
        DesktopMenuId.allCases
    }

    private static func floorMod(
        _ value: Int, _ modulus: Int
    ) -> Int {
        let rem = value % modulus
        return rem < 0 ? rem + modulus : rem
    }

    static func openMenu(
        menuIndex: Int,
        floaters: [DesktopFloaterEntry],
        focusLast: Bool = false
    ) -> DesktopMenuNavigationState {
        let safeIndex = floorMod(menuIndex, menus.count)
        let menuId = menus[safeIndex]
        let items = DesktopChromeModel.menuItems(
            for: menuId, floaters: floaters
        )
        return DesktopMenuNavigationState(
            focusedMenuIndex: safeIndex,
            openMenu: menuId,
            activeItemIndex: focusLast
                ? lastInteractiveIndex(items)
                : firstInteractiveIndex(items),
            restoreFocusToMenuIndex: nil
        )
    }

    private static func closeMenu(
        _ state: DesktopMenuNavigationState,
        restoreFocus: Bool = true
    ) -> DesktopMenuNavigationState {
        var next = state
        next.openMenu = nil
        next.activeItemIndex = -1
        next.restoreFocusToMenuIndex =
            restoreFocus ? state.focusedMenuIndex : nil
        return next
    }

    private static func clearFocusRestoration(
        _ state: DesktopMenuNavigationState
    ) -> DesktopMenuNavigationState {
        guard state.restoreFocusToMenuIndex != nil
        else { return state }
        var next = state
        next.restoreFocusToMenuIndex = nil
        return next
    }

    static func onKeyDown(
        state: DesktopMenuNavigationState,
        key: DesktopMenuKey,
        floaters: [DesktopFloaterEntry]
    ) -> DesktopMenuKeyResult {
        if let open = state.openMenu {
            return handleDropdownKeyDown(
                state: state, openMenu: open,
                key: key, floaters: floaters
            )
        }
        return handleHeaderKeyDown(
            state: state, key: key, floaters: floaters
        )
    }

    private static func handleHeaderKeyDown(
        state: DesktopMenuNavigationState,
        key: DesktopMenuKey,
        floaters: [DesktopFloaterEntry]
    ) -> DesktopMenuKeyResult {
        switch key {
        case .directionRight, .directionLeft:
            var next = state
            next.focusedMenuIndex = floorMod(
                state.focusedMenuIndex
                    + (key == .directionRight ? 1 : -1),
                menus.count
            )
            next.restoreFocusToMenuIndex = nil
            return DesktopMenuKeyResult(
                state: next, consumed: true
            )
        case .moveHome, .moveEnd:
            var next = state
            next.focusedMenuIndex =
                key == .moveHome ? 0 : menus.count - 1
            next.restoreFocusToMenuIndex = nil
            return DesktopMenuKeyResult(
                state: next, consumed: true
            )
        case .directionDown, .enter, .numPadEnter,
             .spacebar:
            return DesktopMenuKeyResult(
                state: openMenu(
                    menuIndex: state.focusedMenuIndex,
                    floaters: floaters, focusLast: false
                ),
                consumed: true
            )
        case .directionUp:
            return DesktopMenuKeyResult(
                state: openMenu(
                    menuIndex: state.focusedMenuIndex,
                    floaters: floaters, focusLast: true
                ),
                consumed: true
            )
        case .escape:
            return DesktopMenuKeyResult(
                state: closeMenu(state, restoreFocus: true),
                consumed: true
            )
        case .other:
            return DesktopMenuKeyResult(
                state: state, consumed: false
            )
        }
    }

    private static func handleDropdownKeyDown(
        state: DesktopMenuNavigationState,
        openMenu: DesktopMenuId,
        key: DesktopMenuKey,
        floaters: [DesktopFloaterEntry]
    ) -> DesktopMenuKeyResult {
        let items = DesktopChromeModel.menuItems(
            for: openMenu, floaters: floaters
        )
        switch key {
        case .directionRight, .directionLeft:
            return DesktopMenuKeyResult(
                state: self.openMenu(
                    menuIndex: state.focusedMenuIndex
                        + (key == .directionRight ? 1 : -1),
                    floaters: floaters, focusLast: false
                ),
                consumed: true
            )
        case .directionDown, .directionUp:
            var next = state
            next.activeItemIndex = nextInteractiveIndex(
                items, currentIndex: state.activeItemIndex,
                step: key == .directionDown ? 1 : -1
            )
            return DesktopMenuKeyResult(
                state: next, consumed: true
            )
        case .moveHome, .moveEnd:
            var next = state
            next.activeItemIndex = key == .moveHome
                ? firstInteractiveIndex(items)
                : lastInteractiveIndex(items)
            return DesktopMenuKeyResult(
                state: next, consumed: true
            )
        case .enter, .numPadEnter, .spacebar:
            if items.indices.contains(state.activeItemIndex),
               items[state.activeItemIndex].isInteractive {
                return DesktopMenuKeyResult(
                    state: closeMenu(
                        state, restoreFocus: true
                    ),
                    consumed: true,
                    invokedAction: items[state.activeItemIndex].action
                )
            }
            return DesktopMenuKeyResult(
                state: state, consumed: true
            )
        case .escape:
            return DesktopMenuKeyResult(
                state: closeMenu(state, restoreFocus: true),
                consumed: true
            )
        case .other:
            return DesktopMenuKeyResult(
                state: state, consumed: false
            )
        }
    }

    private static func firstInteractiveIndex(
        _ items: [DesktopMenuItemSpec]
    ) -> Int {
        items.firstIndex { $0.isInteractive } ?? -1
    }

    private static func lastInteractiveIndex(
        _ items: [DesktopMenuItemSpec]
    ) -> Int {
        items.lastIndex { $0.isInteractive } ?? -1
    }

    private static func nextInteractiveIndex(
        _ items: [DesktopMenuItemSpec],
        currentIndex: Int, step: Int
    ) -> Int {
        guard items.contains(where: { $0.isInteractive })
        else { return -1 }
        let size = items.count
        var probe: Int
        if items.indices.contains(currentIndex) {
            probe = floorMod(currentIndex + step, size)
        } else {
            probe = step > 0 ? 0 : size - 1
        }
        for _ in 0 ..< size {
            if items[probe].isInteractive { return probe }
            probe = floorMod(probe + step, size)
        }
        return -1
    }
}

/// Keys the desktop shortcut resolver distinguishes.
enum DesktopShortcutKey: Equatable {
    case s, p, h, m, t, f, g, r, o
    case u, q, b, i, l
    case one, two, three, four
    case other
}

/// Maps hardware keyboard shortcuts to menu actions.
/// Returns nil while text input is focused or a modal
/// is open, so typing is never intercepted.
func resolveDesktopShortcutAction(
    key: DesktopShortcutKey,
    isKeyDown: Bool,
    isCtrlPressed: Bool,
    isShiftPressed: Bool,
    isAltPressed: Bool,
    textInputFocused: Bool,
    hasOpenModal: Bool
) -> DesktopMenuAction? {
    if !isKeyDown || textInputFocused || hasOpenModal {
        return nil
    }
    if isAltPressed && isShiftPressed && !isCtrlPressed
        && key == .s {
        return .toggleSit
    }
    if !isCtrlPressed { return nil }
    if isAltPressed && !isShiftPressed {
        return key == .p ? .openParcel : nil
    }
    if isShiftPressed && !isAltPressed {
        switch key {
        case .s: return .takeSnapshot
        case .h: return .teleportHome
        case .m: return .toggleMiniMap
        case .t: return .openAppearance
        case .p: return .openMyProfile
        case .f: return .toggleFloater("friends")
        case .g: return .toggleFloater("groups")
        case .r: return .toggleFloater("radar")
        case .o: return .toggleFloater("objects")
        case .one: return .openDiagnostics
        default: return nil
        }
    }
    if !isShiftPressed && !isAltPressed {
        switch key {
        case .u: return .uploadAsset
        case .p: return .openPreferences
        case .q: return .logout
        case .b: return .toggleBuildTools
        case .one: return .buildModeFocus
        case .two: return .buildModeMove
        case .three: return .buildModeRotate
        case .four: return .buildModeStretch
        case .h: return .toggleFloater("chat")
        case .i: return .toggleFloater("inventory")
        case .f: return .toggleFloater("search")
        case .m: return .toggleWorldMap
        case .o: return .openOutfits
        case .t: return .toggleFloater("teleport")
        case .l: return .openPlaces
        case .g: return .openGestures
        default: return nil
        }
    }
    return nil
}

// Session 1923: themed tab-row indicator suppression
// (Android b50feb83). Android resolveThemedTabRowStyle
// sets showIndicator = !usesRetroBevelChrome() &&
// surfaceTreatment != AQUA_PORCELAIN && != GLOSS, for
// every seg style (pivot/text/default, fixed and
// scrollable rows alike): the selected tab's own
// bevel/aqua/gloss chrome carries selection, so the
// Material underline would double-mark it.
// usesRetroBevelChrome is BEVEL surface with
// WINAMP_CLASSIC or WIN95_CLASSIC nav chrome.
// Session 1935 (Android 5c1ff298): skeuomorph's
// tactile bevel now also suppresses the indicator --
// the recessed bevel alone marks the active tab.
// iOS is key-keyed like the s1768
// tables; unknown/nil keys resolve nil (no guessed
// chrome). Host tab rows consume this; rendering the
// indicator itself is the caller's. UNVERIFIED-ON-APPLE.

extension SurfaceChromePolicy {
    /// Android `usesRetroBevelChrome`, key-keyed:
    /// bevel surface on the win95/winamp packs only.
    static func usesRetroBevelChrome(
        forLayoutKey key: String?
    ) -> Bool {
        surfaceTreatment(forLayoutKey: key) == .bevel
            && (key == "win95" || key == "winamp")
    }

    /// Android `usesSkeuomorphTactileBevel`, key-keyed:
    /// bevel surface on the skeuomorph pack only
    /// (nav chrome SKEUOMORPH). Distinct from retro
    /// bevel chrome: win95/winamp are not tactile.
    static func usesSkeuomorphTactileBevel(
        forLayoutKey key: String?
    ) -> Bool {
        surfaceTreatment(forLayoutKey: key) == .bevel
            && key == "skeuomorph"
    }

    /// Android ThemedTabRowStyle.showIndicator,
    /// key-keyed. Nil for unknown/nil keys.
    static func showTabIndicator(
        forLayoutKey key: String?
    ) -> Bool? {
        guard let treatment =
            surfaceTreatment(forLayoutKey: key)
        else { return nil }
        return !usesRetroBevelChrome(forLayoutKey: key)
            && !usesSkeuomorphTactileBevel(
                forLayoutKey: key)
            && treatment != .aquaPorcelain
            && treatment != .gloss
    }
}

// Session 1950 (Android d4b29220 wave-28 +
// 6f3d6321 i18n): desktop camera-HUD density
// padding and HUD-layout preview count.
// Android resolveDesktopCameraHudMinWidth now
// takes the density textButtonHorizontalPadding
// (default 8, the old hard-coded 16 total) and
// the host hard minimum uses the same padding
// instead of 16. iOS had camera-HUD tokens only,
// no width seam. Garbage inputs sanitise to 0
// (Android propagates them); scale clamp and
// touch floor are Android's verbatim.
enum DesktopCameraHudWidthPolicy {
    static let baseWidthPt: Double = 200
    static let maxWidthPt: Double = 320
    static let defaultHorizontalPaddingPt: Double = 8
    static let minTouchTargetPt: Double = 48
    static let minClusterScale: Double = 0.75
    static let maxClusterScale: Double = 1.40
    /// Panel surface border inset (Android wave42
    /// b8c6698d): without it weighted buttons land
    /// 1pt short of the scaled touch target at
    /// 0.75x, so both width floors reserve it.
    static let panelBorderInsetPt: Double = 2

    static func clampClusterScale(
        _ value: Double
    ) -> Double {
        guard value.isFinite else { return 1 }
        return min(maxClusterScale,
                   max(minClusterScale, value))
    }

    private static func sanitised(
        _ value: Double
    ) -> Double {
        value.isFinite && value > 0 ? value : 0
    }

    /// Scaled touch target, never under 48pt
    /// (Android computeScaledTouchTargetDp).
    static func scaledTouchTargetPt(
        hudScale: Double
    ) -> Double {
        max(minTouchTargetPt,
            minTouchTargetPt
                * clampClusterScale(hudScale))
    }

    /// max(scaled 200pt base, 2*padding +
    /// 3*touch + 2*gridSpacing + 2 border inset):
    /// the 3-column
    /// grid keeps its touch width on spacious
    /// packs; standard pack at 1x stays 200.
    static func minWidthPt(
        gridSpacingPt: Double,
        hudScale: Double = 1,
        horizontalPaddingPt: Double =
            defaultHorizontalPaddingPt
    ) -> Double {
        let scale = clampClusterScale(hudScale)
        return max(
            baseWidthPt * scale,
            sanitised(horizontalPaddingPt) * 2
                + scaledTouchTargetPt(
                    hudScale: scale) * 3
                + sanitised(gridSpacingPt) * 2
                + panelBorderInsetPt)
    }

    /// Host floor with unscaled 48pt targets:
    /// 2*padding + 3*48 + 2*gridSpacing
    /// + 2 border inset.
    static func hardMinWidthPt(
        gridSpacingPt: Double,
        horizontalPaddingPt: Double =
            defaultHorizontalPaddingPt
    ) -> Double {
        sanitised(horizontalPaddingPt) * 2
            + minTouchTargetPt * 3
            + sanitised(gridSpacingPt) * 2
            + panelBorderInsetPt
    }

    /// Effective cap: a specified max width is
    /// raised to the hard minimum, never below
    /// it; unspecified/garbage max stays nil.
    static func effectiveMaxWidthPt(
        maxWidthPt: Double?,
        gridSpacingPt: Double,
        horizontalPaddingPt: Double =
            defaultHorizontalPaddingPt
    ) -> Double? {
        guard let maxWidthPt,
              maxWidthPt.isFinite, maxWidthPt > 0
        else { return nil }
        return max(maxWidthPt, hardMinWidthPt(
            gridSpacingPt: gridSpacingPt,
            horizontalPaddingPt:
                horizontalPaddingPt))
    }

    /// Panel minimum bounded by the effective
    /// cap when one is specified.
    static func boundedMinWidthPt(
        gridSpacingPt: Double,
        hudScale: Double = 1,
        horizontalPaddingPt: Double =
            defaultHorizontalPaddingPt,
        maxWidthPt: Double? = maxWidthPt
    ) -> Double {
        let scaled = minWidthPt(
            gridSpacingPt: gridSpacingPt,
            hudScale: hudScale,
            horizontalPaddingPt:
                horizontalPaddingPt)
        guard let cap = effectiveMaxWidthPt(
            maxWidthPt: maxWidthPt,
            gridSpacingPt: gridSpacingPt,
            horizontalPaddingPt:
                horizontalPaddingPt)
        else { return scaled }
        return min(scaled, cap)
    }
}

/// HUD-layout preview visible count. Android
/// d4b29220/6f3d6321: the accessibility string
/// denominator is the live cluster count
/// (Hud2dClusterId.entries.size, now 10), never
/// the old hard-coded 6, in every locale. The
/// host supplies both counts; visible clamps
/// into 0...total and a garbage total is 0/0,
/// so VoiceOver never announces 6/6 for a
/// 10-cluster layout or visible > total.
enum HudLayoutPreviewCountPolicy {
    struct Count: Equatable {
        var visible: Int
        var total: Int
    }

    static func count(
        visible: Int, totalClusters: Int
    ) -> Count {
        let total = max(0, totalClusters)
        return Count(
            visible: min(total, max(0, visible)),
            total: total)
    }
}

/// Single host consult for the desktop
/// camera-HUD panel (Android DesktopCameraHud
/// host, lines 243-314 at 1578824f): clamped
/// scale, scaled grid spacing, button floor,
/// bounded/effective widths, font-scale width
/// mode, header padding, preview count. The
/// host renders from this decision only, so
/// the s1950 width/preview policies cannot
/// drift from the panel that applies them.
enum DesktopCameraHudHostPolicy {
    struct Decision: Equatable {
        var clampedScale: Double
        var gridSpacingPt: Double
        var buttonMinSizePt: Double
        var boundedMinWidthPt: Double
        var effectiveMaxWidthPt: Double?
        /// Font scale > 1: Android switches to
        /// widthIn(min:max) + IntrinsicSize.Max;
        /// otherwise the panel width is fixed.
        var usesIntrinsicMaxWidth: Bool
        var fixedWidthPt: Double?
        var headerStartPaddingPt: Double
        var headerTopPaddingPt: Double
        var headerEndPaddingPt: Double
        var headerBottomPaddingPt: Double
        var previewCount:
            HudLayoutPreviewCountPolicy.Count
    }

    private static func sanitised(
        _ value: Double
    ) -> Double {
        value.isFinite && value > 0 ? value : 0
    }

    /// Android computeScaledHudSpacingDp with
    /// the host maxSpacing override:
    /// clamp(base * scale, 4, max(14, base)).
    static func gridSpacingPt(
        baseGridSpacingPt: Double,
        hudScale: Double
    ) -> Double {
        let base = sanitised(baseGridSpacingPt)
        let scaled = base
            * DesktopCameraHudWidthPolicy
                .clampClusterScale(hudScale)
        return min(max(14, base), max(4, scaled))
    }

    static func decision(
        baseGridSpacingPt: Double,
        hudScale: Double = 1,
        horizontalPaddingPt: Double =
            DesktopCameraHudWidthPolicy
                .defaultHorizontalPaddingPt,
        menuItemVerticalPaddingPt: Double,
        isMacAqua: Bool = false,
        maxWidthPt: Double? =
            DesktopCameraHudWidthPolicy.maxWidthPt,
        fontScale: Double = 1,
        previewVisible: Int = 0,
        previewTotalClusters: Int = 0
    ) -> Decision {
        let scale = DesktopCameraHudWidthPolicy
            .clampClusterScale(hudScale)
        let spacing = gridSpacingPt(
            baseGridSpacingPt: baseGridSpacingPt,
            hudScale: scale)
        let bounded = DesktopCameraHudWidthPolicy
            .boundedMinWidthPt(
                gridSpacingPt: spacing,
                hudScale: scale,
                horizontalPaddingPt:
                    horizontalPaddingPt,
                maxWidthPt: maxWidthPt)
        let intrinsic = fontScale.isFinite
            && fontScale > 1
        let horizontal =
            sanitised(horizontalPaddingPt)
        // Mac-aqua header pads start/top/bottom
        // 4 while the minimum still reserves the
        // density padding on both sides; the
        // asymmetry is explicit here, never
        // folded into the width policy.
        return Decision(
            clampedScale: scale,
            gridSpacingPt: spacing,
            buttonMinSizePt:
                DesktopCameraHudWidthPolicy
                    .scaledTouchTargetPt(
                        hudScale: scale),
            boundedMinWidthPt: bounded,
            effectiveMaxWidthPt:
                DesktopCameraHudWidthPolicy
                    .effectiveMaxWidthPt(
                        maxWidthPt: maxWidthPt,
                        gridSpacingPt: spacing,
                        horizontalPaddingPt:
                            horizontalPaddingPt),
            usesIntrinsicMaxWidth: intrinsic,
            fixedWidthPt: intrinsic ? nil : bounded,
            headerStartPaddingPt:
                isMacAqua ? 4 : horizontal,
            headerTopPaddingPt: isMacAqua
                ? 4
                : sanitised(
                    menuItemVerticalPaddingPt),
            headerEndPaddingPt: horizontal,
            headerBottomPaddingPt:
                isMacAqua ? 4 : 0,
            previewCount:
                HudLayoutPreviewCountPolicy.count(
                    visible: previewVisible,
                    totalClusters:
                        previewTotalClusters))
    }
}

// MARK: - HUD preview merged semantics (mirror cycle 1066)

/// Android `HudOverlayLayoutPreview`
/// (HudOverlayLayoutControls.kt): the schematic preview
/// container carries
/// `semantics(mergeDescendants = true)` with ONE
/// content description built from, in order: the
/// orientation label, the visible cluster count, the
/// global scale percent, the horizontal / top / bottom
/// padding percents, and the live cluster total
/// (`Hud2dClusterId.entries.size`, last). The canvas
/// blocks inside speak nothing of their own. The host
/// test tag is `${tagPrefix}_preview`, separate from
/// the merged description.
///
/// iOS translation (touch, single window, VoiceOver):
/// the preview container is ONE merged accessibility
/// element (`.accessibilityElement(children: .ignore)`)
/// speaking the host-localised description assembled
/// from these inputs in Android argument order; the
/// schematic blocks are hidden from VoiceOver. Counts
/// sanitise through `HudLayoutPreviewCountPolicy`, so
/// the spoken visible/total can never exceed the live
/// total or fall back to the old hard-coded 6.
/// Percents clamp at zero only: Android settings own
/// their upper bounds, and no cap is invented here.
/// A blank tag prefix yields no identifier (Android
/// would emit the bare `_preview` tag -- flagged, not
/// copied), and a blank orientation label is nil so
/// the host omits it instead of speaking whitespace.
enum HudLayoutPreviewMergedSemanticsPolicy {
    struct Plan: Equatable {
        /// Container is one merged element; children
        /// (schematic blocks) are not spoken.
        let mergedElement: Bool
        let childrenHidden: Bool
        /// Identifier on the container only; nil for
        /// a blank tag prefix.
        let previewIdentifier: String?
        /// Description inputs, Android argument order.
        let orientationLabel: String?
        let visibleCount: Int
        let globalScalePercent: Int
        let horizontalPaddingPercent: Int
        let topPaddingPercent: Int
        let bottomPaddingPercent: Int
        let totalCount: Int
    }

    static func plan(
        tagPrefix: String,
        orientationLabel: String,
        visible: Int,
        totalClusters: Int,
        globalScalePercent: Int,
        horizontalPaddingPercent: Int,
        topPaddingPercent: Int,
        bottomPaddingPercent: Int
    ) -> Plan {
        let prefix = tagPrefix.trimmingCharacters(
            in: .whitespacesAndNewlines)
        let orientation = orientationLabel
            .trimmingCharacters(
                in: .whitespacesAndNewlines)
        let count = HudLayoutPreviewCountPolicy.count(
            visible: visible,
            totalClusters: totalClusters)
        return Plan(
            mergedElement: true,
            childrenHidden: true,
            previewIdentifier: prefix.isEmpty
                ? nil : "\(prefix)_preview",
            orientationLabel: orientation.isEmpty
                ? nil : orientation,
            visibleCount: count.visible,
            globalScalePercent: max(0, globalScalePercent),
            horizontalPaddingPercent: max(
                0, horizontalPaddingPercent),
            topPaddingPercent: max(0, topPaddingPercent),
            bottomPaddingPercent: max(
                0, bottomPaddingPercent),
            totalCount: count.total)
    }
}

// Session 2031: floater drag elevation suppressed for
// bevel/flat shadow policies (Android 6d832dfa).
// Android: ThemedControlStateTokens.dragElevationDelta
// is DRAG_ELEVATION_DELTA (6 dp) only for
// ShadowPolicy.ELEVATED, 0 for BEVEL/NONE; and
// FloaterWindowFrame.resolveFloaterEffectiveElevation
// adds the delta while dragging only when ELEVATED
// (defence in depth: a stale positive delta cannot
// lift a bevel/flat floater). iOS had no dragElevation
// seam at all (code search 0). Points here; the host
// renders the shadow, this policy only resolves the
// elevation number. UNVERIFIED-ON-APPLE.

enum FloaterDragElevationPolicy {
    /// Android DRAG_ELEVATION_DELTA, in points.
    static let elevatedDragDeltaPt: Double = 6

    /// Token-side delta: 6 pt elevated, 0 bevel/none.
    static func dragElevationDeltaPt(
        shadowPolicy: ShadowPolicy
    ) -> Double {
        shadowPolicy == .elevated
            ? elevatedDragDeltaPt : 0
    }

    /// Key-keyed convenience over the canonical
    /// shadow-policy table (win95/winamp bevel,
    /// pipboy/brutalist/lcars/metro none).
    static func dragElevationDeltaPt(
        forLayoutKey key: String?
    ) -> Double {
        dragElevationDeltaPt(
            shadowPolicy:
                SemanticLookPrimitivesPolicy
                    .shadowPolicy(forKey: key))
    }

    /// Android resolveFloaterEffectiveElevation:
    /// base + delta only while dragging AND elevated;
    /// otherwise base unchanged. Non-finite inputs
    /// sanitise to 0, negative delta never lowers the
    /// floater below its base while dragging.
    static func effectiveElevationPt(
        baseElevationPt: Double,
        isDragging: Bool,
        dragElevationDeltaPt: Double,
        shadowPolicy: ShadowPolicy = .elevated
    ) -> Double {
        let base = baseElevationPt.isFinite
            ? baseElevationPt : 0
        guard isDragging, shadowPolicy == .elevated
        else { return base }
        let delta = dragElevationDeltaPt.isFinite
            ? max(dragElevationDeltaPt, 0) : 0
        return base + delta
    }
}
